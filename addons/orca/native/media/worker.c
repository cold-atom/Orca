/* Orca's single-operation media decoder. See DEVELOPMENT.md for OMD1. */
#define _GNU_SOURCE
#include <errno.h>
#include <inttypes.h>
#include <linux/audit.h>
#include <linux/filter.h>
#include <linux/seccomp.h>
#include <math.h>
#include <signal.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/prctl.h>
#include <sys/resource.h>
#include <sys/syscall.h>
#include <unistd.h>

#include <libavcodec/avcodec.h>
#include <libavformat/avformat.h>
#include <libavutil/intreadwrite.h>
#include <libswresample/swresample.h>
#include <libswscale/swscale.h>

#define MAX_SOURCE (16 * 1024 * 1024)
#define MAX_IMAGE (1024 * 1024)
#define MAX_STREAMS 8
#define MAX_MS 120000
#define MAX_INDEXED_VIDEO_MS 300000
#define MAX_LEVEL_MS 10000
#define MAX_CHANNELS 8
#define MAX_RATE 192000
#define MIN_RATE 8000
#define MAX_SAMPLES_PER_FRAME 65536
#define MAX_PACKETS 24000
#define MAX_INDEX_SEEK_BYTES (2 * 1024 * 1024)
#define MAX_INDEX_SEEK_CALLS 256
#define MAX_PIXELS (1920 * 1080)
/* FFmpeg also checks coded dimensions and stride padding against max_pixels. */
#define MAX_DECODER_PIXELS (2048 * 1152)
#define EDGE 800

enum { INFO = 1, FRAME, LEVELS };
enum { MP4 = 1, MOV, WEBM, OGV, WAV, MP3, OGG, FLAC };

typedef struct {
    uint8_t *bytes;
    int64_t size, offset;
    int seeking, seek_limit_hit, seek_bytes, seek_calls;
} Snapshot;

typedef struct {
    unsigned operation, container, stream, start_ms, end_ms;
} Request;

static unsigned duration_limit_ms(const Request *request) {
    if (request->operation != LEVELS && (request->container == MP4 || request->container == WEBM))
        return MAX_INDEXED_VIDEO_MS;
    return MAX_MS;
}

/* No open, stat, socket, clone, exec, ioctl, file mapping, or new descriptors.
 * Runtime startup and descriptor cleanup finish before accepting any input. */
#define ALLOW(call) BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, SYS_##call, 0, 1), \
                    BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_ALLOW)

static int isolate(void) {
    const struct rlimit memory = {384 * 1024 * 1024, 384 * 1024 * 1024};
    const struct rlimit cpu = {6, 6};
    const struct rlimit core = {0, 0};
    struct sock_filter rules[] = {
        BPF_STMT(BPF_LD | BPF_W | BPF_ABS, offsetof(struct seccomp_data, arch)),
        BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, AUDIT_ARCH_X86_64, 1, 0),
        BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_KILL_PROCESS),
        BPF_STMT(BPF_LD | BPF_W | BPF_ABS, offsetof(struct seccomp_data, nr)),
        ALLOW(read), ALLOW(write), ALLOW(exit), ALLOW(exit_group),
        ALLOW(brk), ALLOW(munmap), ALLOW(mremap), ALLOW(madvise),
        ALLOW(futex), ALLOW(clock_gettime), ALLOW(getrandom), ALLOW(rt_sigreturn), ALLOW(rt_sigprocmask),
        BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, SYS_mmap, 0, 4),
        BPF_STMT(BPF_LD | BPF_W | BPF_ABS, offsetof(struct seccomp_data, args[3])),
        BPF_JUMP(BPF_JMP | BPF_JSET | BPF_K, MAP_ANONYMOUS, 0, 2),
        BPF_STMT(BPF_LD | BPF_W | BPF_ABS, offsetof(struct seccomp_data, args[2])),
        BPF_JUMP(BPF_JMP | BPF_JSET | BPF_K, PROT_EXEC, 0, 1),
        BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_KILL_PROCESS),
        BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_ALLOW),
    };
    const struct sock_fprog filter = {sizeof(rules) / sizeof(*rules), rules};
    sigset_t alarms;
    sigemptyset(&alarms);
    sigaddset(&alarms, SIGALRM);
    for (char **entry = environ; entry && *entry; entry++)
        explicit_bzero(*entry, strlen(*entry));
    if (clearenv() || setrlimit(RLIMIT_AS, &memory) || setrlimit(RLIMIT_CPU, &cpu) ||
        setrlimit(RLIMIT_CORE, &core) || syscall(SYS_close_range, 2u, ~0u, 0u) ||
        signal(SIGALRM, SIG_DFL) == SIG_ERR || sigprocmask(SIG_UNBLOCK, &alarms, NULL) ||
        prctl(PR_SET_NO_NEW_PRIVS, 1, 0, 0, 0))
        return -1;
    alarm(8);
    return prctl(PR_SET_SECCOMP, SECCOMP_MODE_FILTER, &filter);
}

static int transfer(int fd, uint8_t *bytes, size_t count) {
    while (count) {
        ssize_t size = fd == STDIN_FILENO ? read(fd, bytes, count) : write(fd, bytes, count);
        if (size < 0 && errno == EINTR) continue;
        if (size <= 0) return -1;
        bytes += size;
        count -= size;
    }
    return 0;
}

static void response(char *json, AVPacket *png) {
    uint8_t header[12] = "OMD1";
    unsigned image_size = png ? png->size : 0;
    size_t length = strlen(json);
    AV_WL32(header + 4, length);
    AV_WL32(header + 8, image_size);
    if (transfer(STDOUT_FILENO, header, sizeof(header)) ||
        transfer(STDOUT_FILENO, (uint8_t *)json, length) ||
        (image_size && transfer(STDOUT_FILENO, png->data, image_size)))
        _exit(1);
}

static int allow_seek_io(Snapshot *source, int bytes) {
    if (!source->seeking) return 1;
    if (source->seek_limit_hit || source->seek_calls >= MAX_INDEX_SEEK_CALLS ||
        bytes > MAX_INDEX_SEEK_BYTES - source->seek_bytes) {
        source->seek_limit_hit = 1;
        return 0;
    }
    source->seek_calls++;
    source->seek_bytes += bytes;
    return 1;
}

static int read_bytes(void *opaque, uint8_t *buffer, int count) {
    Snapshot *source = opaque;
    int64_t remaining = source->size - source->offset;
    if (count > remaining) count = (int)remaining;
    if (!allow_seek_io(source, count)) return AVERROR(EIO);
    if (!remaining) return AVERROR_EOF;
    memcpy(buffer, source->bytes + source->offset, count);
    source->offset += count;
    return count;
}

static int64_t seek_bytes(void *opaque, int64_t offset, int whence) {
    Snapshot *source = opaque;
    if (!allow_seek_io(source, 0)) return AVERROR(EIO);
    whence &= ~AVSEEK_FORCE;
    if (whence == AVSEEK_SIZE) return source->size;
    int64_t base = whence == SEEK_SET ? 0 : whence == SEEK_CUR ? source->offset :
                   whence == SEEK_END ? source->size : -1;
    if (base < 0 || offset < -base || offset > source->size - base) return AVERROR(EINVAL);
    return source->offset = base + offset;
}

static int deny_open(AVFormatContext *format, AVIOContext **io, const char *url,
                     int flags, AVDictionary **options) {
    (void)format; (void)io; (void)url; (void)flags; (void)options;
    return AVERROR(EPERM);
}

static const char *demuxer(const Snapshot *source, unsigned container) {
    const uint8_t *b = source->bytes;
    switch (container) {
        case MP4: case MOV:
            if (!memcmp(b + 4, "ftyp", 4)) return "mov";
            if (container == MOV && (!memcmp(b + 4, "wide", 4) ||
                !memcmp(b + 4, "mdat", 4) || !memcmp(b + 4, "moov", 4))) return "mov";
            break;
        case WEBM: if (AV_RB32(b) == 0x1a45dfa3) return "matroska"; break;
        case OGV: case OGG: if (!memcmp(b, "OggS", 4)) return "ogg"; break;
        case WAV: if (!memcmp(b, "RIFF", 4) && !memcmp(b + 8, "WAVE", 4)) return "wav"; break;
        case MP3:
            if (!memcmp(b, "ID3", 3) || (b[0] == 0xff && (b[1] & 0xe0) == 0xe0)) return "mp3";
            break;
        case FLAC: if (!memcmp(b, "fLaC", 4)) return "flac"; break;
    }
    return NULL;
}

static int is_video(enum AVMediaType type, const AVStream *stream) {
    return type == AVMEDIA_TYPE_VIDEO && !(stream->disposition & AV_DISPOSITION_ATTACHED_PIC);
}

static int video_size_allowed(int width, int height) {
    return width > 0 && height > 0 && (int64_t)width * height <= MAX_PIXELS;
}

static int seek_video(AVFormatContext *format, Snapshot *source, unsigned stream, int64_t timestamp, int extended) {
    source->seeking = extended;
    int status = av_seek_frame(format, stream, timestamp, AVSEEK_FLAG_BACKWARD);
    source->seeking = 0;
    return source->seek_limit_hit ? AVERROR(EIO) : status;
}

static int usable_video_index(AVFormatContext *format, Snapshot *source, const Request *request,
                              int64_t origin, int64_t duration) {
    unsigned first = request->operation == FRAME ? request->stream : 0;
    unsigned stop = request->operation == FRAME ? first + 1 : format->nb_streams;
    int load_cues = request->container == WEBM;
    for (unsigned i = first; i < stop; i++) {
        AVStream *stream = format->streams[i];
        AVRational base = stream->time_base;
        if (!is_video(stream->codecpar->codec_type, stream) || base.num <= 0 || base.den <= 0) continue;
        if (load_cues) {
            /* The demuxer loads deferred WebM cues on its first seek. Ask at
             * the start, rather than letting it scan toward a late request. */
            seek_video(format, source, i, av_rescale_q(origin, AV_TIME_BASE_Q, base), 1);
            if (source->seek_limit_hit) return 0;
            load_cues = 0;
        }
        /* An early key from probing alone is not enough to qualify a long clip. */
        int64_t mid = av_rescale_q_rnd(origin + duration / 2, AV_TIME_BASE_Q, base, AV_ROUND_UP);
        int64_t end = av_rescale_q_rnd(origin + duration, AV_TIME_BASE_Q, base, AV_ROUND_UP);
        const AVIndexEntry *entry = avformat_index_get_entry_from_timestamp(stream, mid, 0);
        if (entry && entry->timestamp < end && entry->pos >= 0 && entry->pos < source->size)
            return 1;
    }
    return 0;
}

static int info(AVFormatContext *format, char *json, size_t size, int64_t duration) {
    int used = snprintf(json, size, "{\"duration_us\":%" PRId64 ",\"streams\":[", duration);
    for (unsigned i = 0; i < format->nb_streams; i++) {
        const AVStream *stream = format->streams[i];
        const AVCodecParameters *p = stream->codecpar;
        const char *type = is_video(p->codec_type, stream) ? "video" :
                           p->codec_type == AVMEDIA_TYPE_AUDIO ? "audio" : "other";
        if (used < 0 || (size_t)used >= size) return -1;
        int added = snprintf(json + used, size - (size_t)used,
            "%s{\"index\":%u,\"type\":\"%s\",\"codec\":\"%s\",\"decodable\":%s,"
            "\"width\":%d,\"height\":%d,\"channels\":%d,\"sample_rate\":%d}",
            i ? "," : "", i, type, avcodec_get_name(p->codec_id),
            strcmp(type, "other") && avcodec_find_decoder(p->codec_id) ? "true" : "false",
            p->width, p->height, p->ch_layout.nb_channels, p->sample_rate);
        if (added < 0 || (size_t)added >= size - (size_t)used) return -1;
        used += added;
    }
    return snprintf(json + used, size - (size_t)used, "]}") == 2 ? 0 : -1;
}

typedef int (*FrameVisitor)(const AVFrame *, void *);

typedef struct {
    unsigned packets, frames;
} DecodeBudget;

/* Visit decoded frames in presentation order, draining reordered frames at EOF.
 * The visitor can stop early. Retries share the original packet and frame budget. */
static int decode_bounded(AVFormatContext *format, AVCodecContext *codec, unsigned index,
                          FrameVisitor visit, void *opaque, DecodeBudget *used) {
    AVPacket *packet = av_packet_alloc();
    AVFrame *frame = av_frame_alloc();
    int result = -1;
    if (!packet || !frame) goto end;
    while (used->packets < MAX_PACKETS) {
        used->packets++;
        int read_status = av_read_frame(format, packet);
        if (read_status < 0 && read_status != AVERROR_EOF) break;
        if (read_status >= 0 && (unsigned)packet->stream_index != index) {
            av_packet_unref(packet);
            continue;
        }
        // A zero-byte Theora packet repeats the preceding picture. libavcodec
        // rejects an empty input packet, so keep the last decoded frame and PTS.
        if (read_status >= 0 && codec->codec_id == AV_CODEC_ID_THEORA && !packet->size &&
            !packet->side_data_elems && !(packet->flags & AV_PKT_FLAG_CORRUPT)) {
            av_packet_unref(packet);
            continue;
        }
        int status = avcodec_send_packet(codec, read_status == AVERROR_EOF ? NULL : packet);
        av_packet_unref(packet);
        if (status < 0) break;
        while ((status = avcodec_receive_frame(codec, frame)) >= 0) {
            if (++used->frames > MAX_PACKETS) goto end;
            int done = visit(frame, opaque);
            av_frame_unref(frame);
            if (done) {
                result = done > 0 ? 0 : -1;
                goto end;
            }
        }
        if (status == AVERROR_EOF && read_status == AVERROR_EOF) {
            result = 0;
            break;
        }
        if (status != AVERROR(EAGAIN)) break;
    }
end:
    av_frame_free(&frame);
    av_packet_free(&packet);
    return result;
}

static int decode(AVFormatContext *format, AVCodecContext *codec, unsigned index,
                  FrameVisitor visit, void *opaque) {
    DecodeBudget used = {0};
    return decode_bounded(format, codec, index, visit, opaque, &used);
}

typedef struct {
    AVRational time_base;
    int64_t origin, target, target_ts, pts, end, duration_limit;
    AVFrame *selected;
    int saw_next;
} Video;

static int64_t relative_time(const AVFrame *frame, AVRational base, int64_t origin) {
    if (frame->best_effort_timestamp == AV_NOPTS_VALUE) return AV_NOPTS_VALUE;
    int64_t timestamp = av_rescale_q(frame->best_effort_timestamp, base, AV_TIME_BASE_Q);
    if (timestamp < -INT64_C(3600) * AV_TIME_BASE || timestamp > INT64_C(3600) * AV_TIME_BASE)
        return AV_NOPTS_VALUE;
    return timestamp - origin;
}

static int select_frame(const AVFrame *frame, void *opaque) {
    Video *video = opaque;
    if (!video_size_allowed(frame->width, frame->height)) return -1;
    int64_t pts = relative_time(frame, video->time_base, video->origin);
    if (pts == AV_NOPTS_VALUE || (video->selected->buf[0] && pts < video->pts)) return -1;
    if (frame->best_effort_timestamp > video->target_ts) {
        video->saw_next = 1;
        return 1;
    }
    if (pts < 0) return 0;
    av_frame_unref(video->selected);
    if (av_frame_ref(video->selected, frame) < 0) return -1;
    video->pts = pts;
    int64_t length = av_rescale_q(frame->duration, video->time_base, AV_TIME_BASE_Q);
    video->end = (length > 0 && length <= video->duration_limit) ? pts + length : 0;
    return 0;
}

static int make_png(const AVFrame *frame, AVPacket *png, int *width, int *height) {
    int status = -1;
    AVFrame *rgb = av_frame_alloc();
    AVCodecContext *encoder = avcodec_alloc_context3(avcodec_find_encoder(AV_CODEC_ID_PNG));
    struct SwsContext *scale = NULL;
    if (!rgb || !encoder) goto end;
    int longest = FFMAX(frame->width, frame->height);
    int factor = FFMIN(longest, EDGE);
    rgb->width = FFMAX(1, frame->width * factor / longest);
    rgb->height = FFMAX(1, frame->height * factor / longest);
    rgb->format = AV_PIX_FMT_RGB24;
    if (av_frame_get_buffer(rgb, 32) < 0) goto end;
    scale = sws_getContext(frame->width, frame->height, frame->format,
                          rgb->width, rgb->height, rgb->format, SWS_BILINEAR, NULL, NULL, NULL);
    if (!scale || sws_scale(scale, (const uint8_t *const *)frame->data, frame->linesize,
                           0, frame->height, rgb->data, rgb->linesize) != rgb->height) goto end;
    encoder->width = rgb->width;
    encoder->height = rgb->height;
    encoder->pix_fmt = rgb->format;
    encoder->time_base = (AVRational){1, 1000};
    encoder->thread_count = 1;
    encoder->compression_level = 1;
    if (avcodec_open2(encoder, NULL, NULL) < 0 || avcodec_send_frame(encoder, rgb) < 0 ||
        avcodec_receive_packet(encoder, png) < 0 || png->size <= 0 || png->size > MAX_IMAGE) goto end;
    *width = rgb->width;
    *height = rgb->height;
    status = 0;
end:
    sws_freeContext(scale);
    avcodec_free_context(&encoder);
    av_frame_free(&rgb);
    return status;
}

enum { VIDEO_RESCAN = 1 };
typedef enum { SCAN_FROM_START, TRY_INDEX, REQUIRE_INDEX } SeekMode;

static int decode_video(AVFormatContext *format, AVCodecContext *codec, Snapshot *source,
                        unsigned index, Video *video, DecodeBudget *used, SeekMode mode) {
    AVStream *stream = format->streams[index];
    if (mode == SCAN_FROM_START || (mode == TRY_INDEX && (!video->target || !avformat_index_get_entries_count(stream))))
        return decode_bounded(format, codec, index, select_frame, video, used);

    int64_t timestamp = video->target_ts;
    for (int attempt = 0; attempt < 2; attempt++) {
        if (seek_video(format, source, index, timestamp, mode == REQUIRE_INDEX) < 0) break;
        avcodec_flush_buffers(codec);
        video->saw_next = 0;
        int status = decode_bounded(format, codec, index, select_frame, video, used);
        if (video->selected->buf[0]) return status;
        if (used->packets >= MAX_PACKETS || used->frames >= MAX_PACKETS) return -1;
        if (!video->saw_next) break;

        /* A backward seek can land on a keyframe whose DTS precedes the
         * request but whose presentation time follows it. Try an older key. */
        const AVIndexEntry *entry = avformat_index_get_entry_from_timestamp(stream, timestamp, AVSEEK_FLAG_BACKWARD);
        if (!entry || entry->timestamp == AV_NOPTS_VALUE) break;
        timestamp = entry->timestamp - 1;
    }
    return mode == REQUIRE_INDEX ? -1 : VIDEO_RESCAN;
}

static int video_frame(AVFormatContext *format, AVCodecContext *codec, Snapshot *source, int64_t origin,
                       const Request *request, char *json, size_t size, AVPacket *png,
                       DecodeBudget *used, SeekMode mode) {
    AVStream *stream = format->streams[request->stream];
    Video video = {.time_base = stream->time_base, .origin = origin,
                   .target = request->start_ms * INT64_C(1000), .selected = av_frame_alloc(),
                   .duration_limit = (mode == REQUIRE_INDEX ? MAX_INDEXED_VIDEO_MS : MAX_MS) * INT64_C(1000)};
    int width, height, status = -1;
    if (!video.selected) goto end;
    video.target_ts = av_rescale_q_rnd(origin + video.target, AV_TIME_BASE_Q, video.time_base, AV_ROUND_DOWN);
    status = decode_video(format, codec, source, request->stream, &video, used, mode);
    if (status != 0) goto end;
    status = -1;
    if (!video.selected->buf[0]) goto end;
    /* When the decoder hit EOF, don't extend a short video over trailing
     * audio. A decoded successor, on the other hand, defines a VFR hold. */
    if (!video.saw_next && video.target >= video.end) {
        int64_t duration = av_rescale_q(stream->duration, stream->time_base, AV_TIME_BASE_Q);
        int64_t start = stream->start_time == AV_NOPTS_VALUE ? 0 :
                        av_rescale_q(stream->start_time, stream->time_base, AV_TIME_BASE_Q) - origin;
        if (duration > 0 && duration <= video.duration_limit && video.target >= start + duration) goto end;
        if (stream->duration == AV_NOPTS_VALUE && video.target - FFMAX(video.pts, video.end) > 1000) goto end;
    }
    if (make_png(video.selected, png, &width, &height)) goto end;
    int written = snprintf(json, size, "{\"stream_index\":%u,\"requested_ms\":%u,"
        "\"actual_us\":%" PRId64 ",\"width\":%d,\"height\":%d}", request->stream,
        request->start_ms, video.pts, width, height);
    if (written > 0 && (size_t)written < size) status = 0;
end:
    av_frame_free(&video.selected);
    return status;
}

typedef struct {
    AVRational time_base;
    int64_t origin, start, end, first, next, count;
    int64_t clock_pts, clock_samples, frame_end, min_clock_offset, max_clock_offset;
    int rate, channels, sample_format;
    double peak[MAX_CHANNELS], squares[MAX_CHANNELS];
    SwrContext *convert;
    AVChannelLayout layout;
} Levels;

static int normalize_audio(Levels *levels, const AVFrame *frame) {
    if (levels->convert)
        return levels->sample_format == frame->format &&
               !av_channel_layout_compare(&levels->layout, &frame->ch_layout);
    levels->sample_format = frame->format;
    if (av_channel_layout_copy(&levels->layout, &frame->ch_layout) < 0) return 0;
    AVChannelLayout layout = levels->layout;
    if (layout.order == AV_CHANNEL_ORDER_UNSPEC)
        av_channel_layout_default(&layout, levels->channels);
    int status = swr_alloc_set_opts2(&levels->convert, &layout, AV_SAMPLE_FMT_FLT, levels->rate,
                                    &layout, frame->format, levels->rate, 0, NULL);
    if (levels->layout.order == AV_CHANNEL_ORDER_UNSPEC) av_channel_layout_uninit(&layout);
    return status >= 0 && swr_init(levels->convert) >= 0;
}

static int measure_frame(const AVFrame *frame, void *opaque) {
    Levels *levels = opaque;
    int64_t pts = relative_time(frame, levels->time_base, levels->origin);
    if (pts == AV_NOPTS_VALUE || frame->sample_rate != levels->rate ||
        frame->ch_layout.nb_channels != levels->channels || frame->nb_samples <= 0 ||
        frame->nb_samples > MAX_SAMPLES_PER_FRAME) return -1;

    /* Compare PTS and elapsed samples in common integer units. The one-hour
     * PTS bound and decoded frame/sample limits keep this within int64_t. */
    int64_t tick = (int64_t)levels->time_base.num * levels->rate;
    int64_t timestamp = frame->best_effort_timestamp;
    int64_t offset = 0;
    if (levels->clock_pts != AV_NOPTS_VALUE)
        offset = (timestamp - levels->clock_pts) * tick -
                 levels->clock_samples * levels->time_base.den;

    /* One rounding phase can explain a continuous run only if its timestamp
     * offsets span less than a tick. Keep the entire run's bounds so a
     * detectable gap cannot be absorbed by treating every frame separately. */
    int64_t first = levels->frame_end;
    if (levels->clock_pts == AV_NOPTS_VALUE ||
        offset <= levels->max_clock_offset - tick || offset >= levels->min_clock_offset + tick) {
        first = av_rescale(pts, levels->rate, AV_TIME_BASE);
        levels->clock_pts = timestamp;
        levels->clock_samples = 0;
        levels->min_clock_offset = 0;
        levels->max_clock_offset = 0;
        offset = 0;
    }
    levels->clock_samples += frame->nb_samples;
    levels->min_clock_offset = FFMIN(levels->min_clock_offset, offset);
    levels->max_clock_offset = FFMAX(levels->max_clock_offset, offset);
    levels->frame_end = first + frame->nb_samples;
    if (first >= levels->end) return 1;
    int64_t from = FFMAX(first, FFMAX(levels->start, levels->next));
    int64_t to = FFMIN(levels->frame_end, levels->end);
    if (to <= from) return 0;
    if (!normalize_audio(levels, frame)) return -1;
    float *samples = av_malloc_array((size_t)frame->nb_samples * levels->channels, sizeof(*samples));
    if (!samples) return -1;
    uint8_t *packed = (uint8_t *)samples;
    int converted = swr_convert(levels->convert, &packed, frame->nb_samples,
                                (const uint8_t *const *)frame->extended_data, frame->nb_samples);
    int ok = converted == frame->nb_samples;
    for (int64_t i = from - first; ok && i < to - first; i++) {
        for (int ch = 0; ch < levels->channels; ch++) {
            double value = fabs(samples[i * levels->channels + ch]);
            if (!isfinite(value) || value > 16.0) {
                ok = 0;
                break;
            }
            levels->peak[ch] = FFMAX(levels->peak[ch], value);
            levels->squares[ch] += value * value;
        }
    }
    av_free(samples);
    if (!ok) return -1;
    if (!levels->count) levels->first = from;
    levels->next = to;
    levels->count += to - from;
    return to == levels->end;
}

static int audio_levels(AVFormatContext *format, AVCodecContext *codec, int64_t origin,
                        const Request *request, char *json, size_t size) {
    Levels levels = {.time_base = format->streams[request->stream]->time_base, .origin = origin,
                     .clock_pts = AV_NOPTS_VALUE,
                     .rate = codec->sample_rate, .channels = codec->ch_layout.nb_channels};
    if (levels.time_base.num <= 0 || levels.time_base.den <= 0 ||
        levels.rate < MIN_RATE || levels.rate > MAX_RATE ||
        levels.channels < 1 || levels.channels > MAX_CHANNELS) return -1;
    levels.start = av_rescale_rnd(request->start_ms, levels.rate, 1000, AV_ROUND_UP);
    levels.end = av_rescale_rnd(request->end_ms, levels.rate, 1000, AV_ROUND_UP);
    int status = decode(format, codec, request->stream, measure_frame, &levels);
    swr_free(&levels.convert);
    av_channel_layout_uninit(&levels.layout);
    if (status || !levels.count) return -1;
    int64_t first_us = av_rescale_rnd(levels.first, AV_TIME_BASE, levels.rate, AV_ROUND_DOWN);
    int64_t end_us = FFMIN(request->end_ms * INT64_C(1000),
                          av_rescale_rnd(levels.next, AV_TIME_BASE, levels.rate, AV_ROUND_UP));
    int used = snprintf(json, size,
        "{\"stream_index\":%u,\"start_ms\":%u,\"end_ms\":%u,\"first_us\":%" PRId64
        ",\"end_us\":%" PRId64 ",\"sample_count\":%" PRId64 ",\"sample_rate\":%d,"
        "\"complete\":%s,\"channels\":[", request->stream, request->start_ms, request->end_ms,
        first_us, end_us, levels.count, levels.rate,
        levels.count == levels.end - levels.start ? "true" : "false");
    for (int i = 0; i < levels.channels; i++) {
        if (used < 0 || (size_t)used >= size) return -1;
        int written = snprintf(json + used, size - (size_t)used,
            "%s{\"index\":%d,\"peak_ppm\":%ld,\"rms_ppm\":%ld}", i ? "," : "", i,
            lround(levels.peak[i] * 1000000), lround(sqrt(levels.squares[i] / levels.count) * 1000000));
        if (written < 0 || (size_t)written >= size - (size_t)used) return -1;
        used += written;
    }
    return snprintf(json + used, size - (size_t)used, "]}") == 2 ? 0 : -1;
}

static const char *inspect(Snapshot *source, const Request *request, char *json, size_t size, AVPacket *png) {
    const char *name = demuxer(source, request->container);
    const char *error = "invalid_media";
    AVFormatContext *format = NULL;
    AVIOContext *io = NULL;
    AVCodecContext *codec = NULL;
    DecodeBudget video_budget = {0};
    SeekMode mode = TRY_INDEX;
    int rescan = 0;
reopen:
    if (!name) goto end;
    const AVInputFormat *input = av_find_input_format(name);
    if (!input) goto end;
    format = avformat_alloc_context();
    uint8_t *buffer = av_malloc(32768);
    if (buffer) io = avio_alloc_context(buffer, 32768, 0, source, read_bytes, NULL, seek_bytes);
    if (!io) av_free(buffer);
    if (!format || !io) goto end;
    format->pb = io;
    format->io_open = deny_open;
    format->flags |= AVFMT_FLAG_CUSTOM_IO;
    format->max_streams = MAX_STREAMS;
    format->max_probe_packets = 512;
    format->max_analyze_duration = 2 * AV_TIME_BASE;
    format->probesize = 1024 * 1024;
    if (avformat_open_input(&format, "", input, NULL) < 0 || format->nb_streams > MAX_STREAMS) goto end;
    unsigned initial_streams = format->nb_streams;
    AVDictionary *limits[MAX_STREAMS] = {0};
    for (unsigned i = 0; i < initial_streams; i++) {
        av_dict_set_int(&limits[i], "max_pixels", MAX_DECODER_PIXELS, 0);
        av_dict_set(&limits[i], "threads", "1", 0);
    }
    int probed = avformat_find_stream_info(format, limits);
    for (unsigned i = 0; i < initial_streams; i++) av_dict_free(&limits[i]);
    if (probed < 0 || format->nb_streams > MAX_STREAMS) goto end;
    int present = 0;
    for (unsigned i = 0; i < format->nb_streams; i++) {
        const AVStream *stream = format->streams[i];
        present |= request->container <= OGV ? is_video(stream->codecpar->codec_type, stream) :
                   stream->codecpar->codec_type == AVMEDIA_TYPE_AUDIO;
    }
    if (!present) goto end;
    int64_t duration = format->duration;
    int64_t origin = format->start_time == AV_NOPTS_VALUE ? 0 : format->start_time;
    error = "duration";
    if (duration <= 0 ||
        origin < -INT64_C(3600) * AV_TIME_BASE || origin > INT64_C(3600) * AV_TIME_BASE) goto end;
    int extended = duration > MAX_MS * INT64_C(1000);
    if (extended) {
        unsigned limit = duration_limit_ms(request);
        if (limit == MAX_MS) goto end;
        error = "video_duration";
        if (duration > limit * INT64_C(1000) || format->duration_estimation_method == AVFMT_DURATION_FROM_BITRATE)
            goto end;
        mode = REQUIRE_INDEX;
    }
    if (request->operation == INFO) {
        if (extended && !usable_video_index(format, source, request, origin, duration))
            error = "video_index";
        else
            error = info(format, json, size, duration) == 0 ? NULL : "result_limit";
        goto end;
    }
    error = "range";
    if (request->stream >= format->nb_streams || request->start_ms * INT64_C(1000) >= duration ||
        (request->operation == LEVELS && request->end_ms * INT64_C(1000) > duration)) goto end;
    const AVStream *stream = format->streams[request->stream];
    const AVCodecParameters *p = stream->codecpar;
    error = "stream";
    if (request->operation == FRAME) {
        if (request->container > OGV || !is_video(p->codec_type, stream) ||
            !video_size_allowed(p->width, p->height)) goto end;
    } else if (p->codec_type != AVMEDIA_TYPE_AUDIO || p->ch_layout.nb_channels < 1 ||
               p->ch_layout.nb_channels > MAX_CHANNELS || p->sample_rate < MIN_RATE || p->sample_rate > MAX_RATE) {
        goto end;
    }
    const AVCodec *decoder = avcodec_find_decoder(p->codec_id);
    if (!decoder) goto end;
    if (extended && !usable_video_index(format, source, request, origin, duration)) {
        error = "video_index";
        goto end;
    }
    codec = avcodec_alloc_context3(decoder);
    if (!codec || avcodec_parameters_to_context(codec, p) < 0) goto end;
    codec->max_pixels = request->operation == FRAME ? MAX_DECODER_PIXELS : MAX_PIXELS;
    codec->thread_count = 1;
    codec->err_recognition = AV_EF_EXPLODE;
    /* The decoder uses the packet time base to advance PTS past priming. */
    if (request->operation == LEVELS) codec->pkt_timebase = stream->time_base;
    if (avcodec_open2(codec, decoder, NULL) < 0) goto end;
    int decoded = request->operation == FRAME ? video_frame(format, codec, source, origin, request, json, size, png,
                                                            &video_budget, mode) :
                  audio_levels(format, codec, origin, request, json, size);
    rescan = request->operation == FRAME && decoded == VIDEO_RESCAN;
    error = decoded == 0 ? NULL : "decode";
end:
    avcodec_free_context(&codec);
    avformat_close_input(&format);
    if (io) av_freep(&io->buffer);
    avio_context_free(&io);
    if (rescan && mode == TRY_INDEX) {
        /* A failed seek may have consumed the probe's queued packets. */
        mode = SCAN_FROM_START;
        source->offset = 0;
        error = "invalid_media";
        goto reopen;
    }
    return error;
}

int main(int argc, char **argv) {
    if (argc != 2 || strcmp(argv[1], "--inspect-media-v1") || isolate()) return 1;
    av_log_set_level(AV_LOG_QUIET);
    uint8_t header[12], args[12];
    if (transfer(STDIN_FILENO, header, sizeof(header)) || memcmp(header, "OMD1", 4) ||
        AV_RL32(header + 4) != sizeof(args)) return 1;
    unsigned size = AV_RL32(header + 8);
    if (size < 12 || size > MAX_SOURCE || transfer(STDIN_FILENO, args, sizeof(args))) return 1;
    Request request = {args[0], args[1], args[2], AV_RL32(args + 4), AV_RL32(args + 8)};
    unsigned limit = duration_limit_ms(&request);
    if (request.operation < INFO || request.operation > LEVELS ||
        request.container < MP4 || request.container > FLAC || request.stream >= MAX_STREAMS ||
        request.start_ms >= limit || request.end_ms > limit || args[3] ||
        (request.operation == INFO && (request.stream || request.start_ms || request.end_ms)) ||
        (request.operation == FRAME && request.end_ms) ||
        (request.operation == LEVELS && (request.end_ms <= request.start_ms ||
                                         request.end_ms - request.start_ms > MAX_LEVEL_MS))) return 1;
    Snapshot source = {.bytes = av_malloc(size), .size = size};
    if (!source.bytes || transfer(STDIN_FILENO, source.bytes, size)) return 1;
    char json[3072];
    AVPacket *png = av_packet_alloc();
    if (!png) return 1;
    const char *error = inspect(&source, &request, json, sizeof(json), png);
    av_free(source.bytes);
    if (error) snprintf(json, sizeof(json), "{\"error\":\"%s\"}", error);
    response(json, error || request.operation != FRAME ? NULL : png);
    av_packet_free(&png);
    return 0;
}
