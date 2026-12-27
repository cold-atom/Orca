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
#define MAX_LEVEL_MS 10000
#define MAX_CHANNELS 8
#define MAX_RATE 192000
#define MIN_RATE 8000
#define MAX_SAMPLES_PER_FRAME 65536
#define MAX_PACKETS 24000
#define MAX_PIXELS (1920 * 1080)
#define EDGE 800

enum { INFO = 1, FRAME, LEVELS };
enum { MP4 = 1, MOV, WEBM, OGV, WAV, MP3, OGG, FLAC };

typedef struct {
    uint8_t *bytes;
    int64_t size, offset;
} Snapshot;

typedef struct {
    unsigned operation, container, stream, start_ms, end_ms;
} Request;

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

static int read_bytes(void *opaque, uint8_t *buffer, int count) {
    Snapshot *source = opaque;
    int64_t remaining = source->size - source->offset;
    if (!remaining) return AVERROR_EOF;
    if (count > remaining) count = (int)remaining;
    memcpy(buffer, source->bytes + source->offset, count);
    source->offset += count;
    return count;
}

static int64_t seek_bytes(void *opaque, int64_t offset, int whence) {
    Snapshot *source = opaque;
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

/* Visit decoded frames in presentation order, draining reordered frames at EOF.
 * The visitor can stop early. Decoder output is still subject to worker bounds. */
static int decode(AVFormatContext *format, AVCodecContext *codec, unsigned index,
                  FrameVisitor visit, void *opaque) {
    AVPacket *packet = av_packet_alloc();
    AVFrame *frame = av_frame_alloc();
    int result = -1;
    unsigned frames = 0;
    if (!packet || !frame) goto end;
    for (unsigned packets = 0; packets < MAX_PACKETS; packets++) {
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
            if (++frames > MAX_PACKETS) goto end;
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

typedef struct {
    AVRational time_base;
    int64_t origin, target, pts, end;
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
    int64_t pts = relative_time(frame, video->time_base, video->origin);
    if (pts == AV_NOPTS_VALUE || (video->selected->buf[0] && pts < video->pts)) return -1;
    if (pts > video->target) {
        video->saw_next = 1;
        return 1;
    }
    if (pts < 0) return 0;
    av_frame_unref(video->selected);
    if (av_frame_ref(video->selected, frame) < 0) return -1;
    video->pts = pts;
    int64_t length = av_rescale_q(frame->duration, video->time_base, AV_TIME_BASE_Q);
    video->end = (length > 0 && length <= MAX_MS * INT64_C(1000)) ? pts + length : 0;
    return 0;
}

static int make_png(const AVFrame *frame, AVPacket *png, int *width, int *height) {
    int status = -1;
    AVFrame *rgb = av_frame_alloc();
    AVCodecContext *encoder = avcodec_alloc_context3(avcodec_find_encoder(AV_CODEC_ID_PNG));
    struct SwsContext *scale = NULL;
    if (!rgb || !encoder || frame->width <= 0 || frame->height <= 0 ||
        (int64_t)frame->width * frame->height > MAX_PIXELS) goto end;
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

static int video_frame(AVFormatContext *format, AVCodecContext *codec, int64_t origin,
                       const Request *request, char *json, size_t size, AVPacket *png) {
    AVStream *stream = format->streams[request->stream];
    Video video = {.time_base = stream->time_base, .origin = origin,
                   .target = request->start_ms * INT64_C(1000), .selected = av_frame_alloc()};
    int width, height, status = -1;
    if (!video.selected || decode(format, codec, request->stream, select_frame, &video) ||
        !video.selected->buf[0]) goto end;
    /* When the decoder hit EOF, don't extend a short video over trailing
     * audio. A decoded successor, on the other hand, defines a VFR hold. */
    if (!video.saw_next && video.target >= video.end) {
        int64_t duration = av_rescale_q(stream->duration, stream->time_base, AV_TIME_BASE_Q);
        int64_t start = stream->start_time == AV_NOPTS_VALUE ? 0 :
                        av_rescale_q(stream->start_time, stream->time_base, AV_TIME_BASE_Q) - origin;
        if (duration > 0 && duration <= MAX_MS * INT64_C(1000) && video.target >= start + duration) goto end;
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
    int64_t first = av_rescale(pts, levels->rate, AV_TIME_BASE);
    if (first >= levels->end) return 1;
    int64_t from = FFMAX(first, FFMAX(levels->start, levels->next));
    int64_t to = FFMIN(first + frame->nb_samples, levels->end);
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
                     .rate = codec->sample_rate, .channels = codec->ch_layout.nb_channels};
    if (levels.rate < MIN_RATE || levels.rate > MAX_RATE ||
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
        av_dict_set_int(&limits[i], "max_pixels", MAX_PIXELS, 0);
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
    if (duration <= 0 || duration > MAX_MS * INT64_C(1000) ||
        origin < -INT64_C(3600) * AV_TIME_BASE || origin > INT64_C(3600) * AV_TIME_BASE) goto end;
    if (request->operation == INFO) {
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
        if (request->container > OGV || !is_video(p->codec_type, stream) || p->width <= 0 ||
            p->height <= 0 || (int64_t)p->width * p->height > MAX_PIXELS) goto end;
    } else if (p->codec_type != AVMEDIA_TYPE_AUDIO || p->ch_layout.nb_channels < 1 ||
               p->ch_layout.nb_channels > MAX_CHANNELS || p->sample_rate < MIN_RATE || p->sample_rate > MAX_RATE) {
        goto end;
    }
    const AVCodec *decoder = avcodec_find_decoder(p->codec_id);
    if (!decoder) goto end;
    codec = avcodec_alloc_context3(decoder);
    if (!codec || avcodec_parameters_to_context(codec, p) < 0) goto end;
    codec->max_pixels = MAX_PIXELS;
    codec->thread_count = 1;
    codec->err_recognition = AV_EF_EXPLODE;
    if (avcodec_open2(codec, decoder, NULL) < 0) goto end;
    int decoded = request->operation == FRAME ? video_frame(format, codec, origin, request, json, size, png) :
                  audio_levels(format, codec, origin, request, json, size);
    error = decoded == 0 ? NULL : "decode";
end:
    avcodec_free_context(&codec);
    avformat_close_input(&format);
    if (io) av_freep(&io->buffer);
    avio_context_free(&io);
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
    if (request.operation < INFO || request.operation > LEVELS ||
        request.container < MP4 || request.container > FLAC || request.stream >= MAX_STREAMS ||
        request.start_ms >= MAX_MS || request.end_ms > MAX_MS || args[3] ||
        (request.operation == INFO && (request.stream || request.start_ms || request.end_ms)) ||
        (request.operation == FRAME && request.end_ms) ||
        (request.operation == LEVELS && (request.end_ms <= request.start_ms ||
                                         request.end_ms - request.start_ms > MAX_LEVEL_MS))) return 1;
    Snapshot source = {av_malloc(size), size, 0};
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
