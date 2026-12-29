@tool
extends "res://addons/orca/scripts/attachment_worker_pipe.gd"

const Images = preload("res://addons/orca/scripts/image_attachments.gd")
const Utf8 = preload("res://addons/orca/scripts/mcp_stdio_client.gd")
const Numbers = preload("res://addons/orca/scripts/pdf_attachment_worker.gd")
const MAX_SOURCE := 16 * 1024 * 1024
const MAX_TOTAL := 24 * 1024 * 1024
const MAX_MS := 120000
const MAX_INDEXED_VIDEO_MS := 300000
const MAX_STREAMS := 8
const MAX_EDGE := 800
const MAX_JSON := 3072
const MAX_LEVEL_MS := 10000
const MAX_CHANNELS := 8
const MIN_SAMPLE_RATE := 8000
const MAX_SAMPLE_RATE := 192000
const MAX_LEVEL_PPM := 16000000
const OPERATIONS := {"info": 1, "frame": 2, "levels": 3}
const VIDEO := ["mp4", "mov", "webm", "ogv"]
const AUDIO := ["wav", "mp3", "ogg", "flac"]
const CONTAINERS := VIDEO + AUDIO
const INDEXED_VIDEO := ["mp4", "webm"]
const FILE_ERROR := "Choose a readable video or audio file up to 16 MiB."
const LIMIT_ERROR := "Media attachments allow up to 16 MiB per file and 24 MiB per message."
const MISSING_ERROR := "Media inspection needs Orca’s verified Linux media worker. Your draft has been kept."
const CANCELLED := "Media inspection was stopped."
const FAILED := "Media processing failed or reached its time or memory limit. No evidence was returned."
const ERRORS := {
	"invalid_media": "The selected media is damaged or unsupported.",
	"duration": "Media inspection needs a known positive duration of at most 120 seconds.",
	"video_duration": "MP4 or WebM video inspection needs a known positive duration of at most 300 seconds.",
	"video_index": "Videos longer than 120 seconds need a usable MP4 or WebM seek index.",
	"range": "Select a stream and timestamp or range within the reported media duration.",
	"stream": "The selected stream or codec is unsupported for this operation.",
	"decode": "No usable decoded evidence was found at the requested position.",
	"result_limit": "Media evidence exceeded its output limit.",
}


static func kind(extension: String) -> String:
	if extension in VIDEO: return "video"
	if extension in AUDIO: return "audio"
	return ""


static func video_limit_ms(container: String) -> int:
	return MAX_INDEXED_VIDEO_MS if container in INDEXED_VIDEO else MAX_MS


func run(source: PackedByteArray, args: Dictionary, executable: String, tree: SceneTree, authorized: Callable) -> Dictionary:
	if executable.is_empty(): return {"error": MISSING_ERROR}
	var packet := PackedByteArray()
	packet.resize(12)
	packet[0] = OPERATIONS[args["action"]]
	packet[1] = CONTAINERS.find(args["container"]) + 1
	packet[2] = args.get("stream_index", 0)
	packet.encode_u32(4, args.get("time_ms", args.get("start_ms", 0)))
	packet.encode_u32(8, args.get("end_ms", 0))
	var reply := await exchange(source, packet, executable, "--inspect-media-v1", "OMD1", MAX_JSON,
		Images.MAX_IMAGE_BYTES, 8500, tree, authorized)
	if reply.has("cancelled"): return {"error": CANCELLED}
	return _validate_reply(reply, args)


static func _validate_reply(reply: Dictionary, args: Dictionary) -> Dictionary:
	if reply.is_empty() or not Utf8._valid_utf8(reply["json"]) or reply["json"].has(0):
		return {"error": FAILED}
	var parser := JSON.new()
	if parser.parse(reply["json"].get_string_from_utf8()) != OK or not parser.data is Dictionary:
		return {"error": FAILED}
	var report: Dictionary = parser.data
	var png: PackedByteArray = reply["png"]
	if report.has("error"):
		return {"error": ERRORS.get(report["error"], FAILED)} if report.size() == 1 and report["error"] is String and png.is_empty() else {"error": FAILED}
	if args["action"] == "info":
		return {"report": report} if png.is_empty() and _valid_info(report, args["container"]) else {"error": FAILED}
	if args["action"] == "levels":
		return {"report": report} if png.is_empty() and _valid_levels(report, args) else {"error": FAILED}
	if report.size() != 5 or png.is_empty() \
			or not Numbers.integer(report.get("stream_index"), args["stream_index"], args["stream_index"]) \
			or not Numbers.integer(report.get("requested_ms"), args["time_ms"], args["time_ms"]) \
			or not Numbers.integer(report.get("actual_us"), int(args["time_ms"]) * 1000, 0) \
			or not Numbers.integer(report.get("width"), MAX_EDGE) or not Numbers.integer(report.get("height"), MAX_EDGE):
		return {"error": FAILED}
	var hash := HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	hash.update(png)
	var image := {"id": hash.finish().hex_encode(), "name": "Video frame", "width": int(report["width"]),
		"height": int(report["height"]), "resized": false, "data": Marshalls.raw_to_base64(png)}
	if not Images.valid_record(image): return {"error": FAILED}
	return {"report": report, "image": image}


static func _valid_info(report: Dictionary, container: String) -> bool:
	var streams = report.get("streams")
	if report.size() != 2 or not Numbers.integer(report.get("duration_us"), video_limit_ms(container) * 1000) \
			or not streams is Array or streams.is_empty() or streams.size() > MAX_STREAMS:
		return false
	var expected_kind := kind(container)
	var present := false
	for index in streams.size():
		var stream = streams[index]
		if not stream is Dictionary or stream.size() != 8 or not Numbers.integer(stream.get("index"), index, index) \
				or stream.get("type") not in ["video", "audio", "other"] or not stream.get("decodable") is bool:
			return false
		var codec = stream.get("codec")
		if not codec is String or codec.is_empty() or codec.length() > 48 or not codec.is_valid_ascii_identifier():
			return false
		for field in ["width", "height", "channels", "sample_rate"]:
			if not Numbers.integer(stream.get(field), 1000000, 0):
				return false
		present = present or stream["type"] == expected_kind
	return present


static func _valid_levels(report: Dictionary, request: Dictionary) -> bool:
	if report.size() != 9 or not report.get("complete") is bool \
			or not Numbers.integer(report.get("sample_rate"), MAX_SAMPLE_RATE, MIN_SAMPLE_RATE):
		return false
	for key in ["stream_index", "start_ms", "end_ms"]:
		if not Numbers.integer(report.get(key), request[key], request[key]): return false
	var start: int = request["start_ms"] * 1000
	var end: int = request["end_ms"] * 1000
	if not Numbers.integer(report.get("first_us"), end - 1, start) \
			or not Numbers.integer(report.get("end_us"), end, int(report["first_us"]) + 1):
		return false
	var rate: int = int(report["sample_rate"])
	var expected := ceili(end * rate / 1000000.0) - ceili(start * rate / 1000000.0)
	if not Numbers.integer(report.get("sample_count"), expected) or report["complete"] != (report["sample_count"] == expected):
		return false
	var first_sample := ceili(report["first_us"] * rate / 1000000.0)
	var end_sample := ceili(end * rate / 1000000.0) if report["end_us"] == end else floori(report["end_us"] * rate / 1000000.0)
	if report["sample_count"] > end_sample - first_sample:
		return false
	var channels = report.get("channels")
	if not channels is Array or channels.is_empty() or channels.size() > MAX_CHANNELS:
		return false
	for index in channels.size():
		var ch = channels[index]
		if not ch is Dictionary or ch.size() != 3 or not Numbers.integer(ch.get("index"), index, index) \
				or not Numbers.integer(ch.get("peak_ppm"), MAX_LEVEL_PPM, 0) \
				or not Numbers.integer(ch.get("rms_ppm"), int(ch["peak_ppm"]), 0):
			return false
	return true
