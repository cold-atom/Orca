@tool
extends RefCounted

const Images = preload("res://addons/orca/scripts/image_attachments.gd")
const Utf8 = preload("res://addons/orca/scripts/mcp_stdio_client.gd")
const MAX_SOURCE := 8 * 1024 * 1024
const MAX_TOTAL := 2 * MAX_SOURCE
const MAX_PAGES := 500
const MAX_OFFSET := 16384
const MAX_SCAN_PAGES := 16
const READ_EXCERPT_CHARS := 384
const SEARCH_EXCERPT_CHARS := 192
const SEARCH_LEAD_CHARS := 40
const TEXT_COVERAGE_FIELDS := ["no_text_pages", "text_limit_pages", "unreadable_pages"]
const MAX_JSON := 3584
const MAX_EDGE := 1200
const DEADLINE_MS := 10500
const MISSING_ERROR := "PDF support needs Orca’s verified PDF worker. Your draft has been kept."
const LIMIT_ERROR := "PDF attachments allow up to 8 MiB per file and 16 MiB per message."
const FILE_ERROR := "Choose a readable PDF file. PDF attachments allow up to 8 MiB per file."
const CANCELLED := "PDF inspection was stopped."
const FAILED := "PDF processing failed or reached its time or memory limit. No page evidence was returned."
const ERRORS := {
	"invalid_pdf": "The selected PDF is damaged or unsupported.",
	"encrypted": "Encrypted or password-protected PDFs are unsupported.",
	"page_limit": "The PDF has no readable page count or exceeds the 500-page limit.",
	"page_range": "Select a valid one-based page range within the document.",
	"offset": "The requested offset is outside the extracted page text.",
	"render": "The selected PDF page could not be rendered.",
	"result_limit": "The PDF result exceeded its output limit.",
}

var _process := {}
var _thread: Thread


func run(source: PackedByteArray, args: Dictionary, executable: String, tree: SceneTree, authorized: Callable) -> Dictionary:
	if not authorized.is_valid() or not authorized.call():
		return {"error": CANCELLED}
	if executable.is_empty():
		return {"error": MISSING_ERROR}
	if _thread != null:
		return {"error": FAILED}
	# Only the small, fixed launch happens on the main thread. Blocking pipe
	# IO is owned by the thread, so it cannot stall drawing or the Stop action.
	_process = OS.execute_with_pipe(executable, ["--inspect-pdf-v1"], true)
	if _process.is_empty(): return {"error": FAILED}
	_thread = Thread.new()
	if _thread.start(_exchange.bind(_process["stdio"], source, JSON.stringify(args).to_utf8_buffer())) != OK:
		stop()
		return {"error": FAILED}
	var deadline := Time.get_ticks_msec() + DEADLINE_MS
	var exit_code := -1
	while _thread != null and authorized.is_valid() and authorized.call() and Time.get_ticks_msec() < deadline:
		if not _thread.is_alive():
			exit_code = OS.get_process_exit_code(_process["pid"])
			if exit_code != -1: break
		await tree.process_frame
	if _thread == null or not authorized.is_valid() or not authorized.call():
		stop()
		return {"error": CANCELLED}
	if exit_code != 0:
		stop()
		return {"error": FAILED}
	var reply: Dictionary = _thread.wait_to_finish()
	_thread = null
	_close_process()
	return _validate_reply(reply, args)


func stop() -> void:
	# Kill only the exact process we launched, which has no children. Closing
	# the other end releases blocking IO before joining or closing our pipes.
	var pid: int = _process.get("pid", 0)
	if pid > 0 and OS.is_process_running(pid):
		OS.kill(pid)
	if _thread != null:
		if _thread.is_started(): _thread.wait_to_finish()
		_thread = null
	_close_process()


func _close_process() -> void:
	for key in ["stdio", "stderr"]:
		var pipe = _process.get(key)
		if pipe is FileAccess and pipe.is_open(): pipe.close()
	_process.clear()


static func _exchange(pipe: FileAccess, source: PackedByteArray, args: PackedByteArray) -> Dictionary:
	var header := "OPD1".to_ascii_buffer()
	header.resize(12)
	header.encode_u32(4, args.size())
	header.encode_u32(8, source.size())
	if not pipe.store_buffer(header) or not pipe.store_buffer(args):
		return {}
	for offset in range(0, source.size(), 65536):
		if not pipe.store_buffer(source.slice(offset, offset + 65536)):
			return {}
	header = _read_exact(pipe, 12)
	if header.size() != 12 or header.slice(0, 4).get_string_from_ascii() != "OPD1": return {}
	var json_size := header.decode_u32(4)
	var image_size := header.decode_u32(8)
	if json_size < 2 or json_size > MAX_JSON or image_size > Images.MAX_IMAGE_BYTES: return {}
	var json := _read_exact(pipe, json_size)
	var image := _read_exact(pipe, image_size)
	if json.size() != json_size or image.size() != image_size or not pipe.get_buffer(1).is_empty(): return {}
	return {"json": json, "png": image}


static func _read_exact(pipe: FileAccess, count: int) -> PackedByteArray:
	var result := PackedByteArray()
	while result.size() < count:
		var chunk := pipe.get_buffer(mini(count - result.size(), 65536))
		if chunk.is_empty(): return PackedByteArray()
		result.append_array(chunk)
	return result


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
	if not integer(report.get("page_count"), MAX_PAGES):
		return {"error": FAILED}
	match args["action"]:
		"info":
			if not png.is_empty() or report.keys().any(func(key): return key not in ["page_count", "metadata", "pdf_version", "metadata_truncated"]):
				return {"error": FAILED}
		"read", "search":
			if not png.is_empty() or not _valid_text_report(report, args):
				return {"error": FAILED}
		"render":
			if png.is_empty() or report.size() != 5 or not integer(report.get("page"), int(report["page_count"])) or report["page"] != args["start_page"] \
					or not integer(report.get("width"), MAX_EDGE) or not integer(report.get("height"), MAX_EDGE) or not report.get("reduced") is bool:
				return {"error": FAILED}
			var hash := HashingContext.new()
			hash.start(HashingContext.HASH_SHA256)
			hash.update(png)
			var image := {"id": hash.finish().hex_encode(), "name": "PDF page %d" % int(report["page"]),
				"width": int(report["width"]), "height": int(report["height"]), "resized": report["reduced"], "data": Marshalls.raw_to_base64(png)}
			if not Images.valid_record(image): return {"error": FAILED}
			return {"report": report, "image": image}
	return {"report": report}


static func _valid_text_report(report: Dictionary, args: Dictionary) -> bool:
	var fields := ["page_count", "start_page", "end_page", "through_page", "ocr_available", "rows", "incomplete", "next_offset", "next_page"] + TEXT_COVERAGE_FIELDS
	if report.keys().any(func(key): return key not in fields) or not report.get("ocr_available") is bool \
			or report["ocr_available"] or not report.get("incomplete") is bool:
		return false
	var searching: bool = args["action"] == "search"
	var first: int = args.get("start_page", 1)
	var last: int = args.get("end_page", int(report["page_count"]) if searching else first)
	if first < 1 or last < first or last > int(report["page_count"]) \
			or not integer(report.get("start_page"), first, first) or not integer(report.get("end_page"), last, last):
		return false
	var scan_end := mini(last, first + MAX_SCAN_PAGES - 1)
	if not integer(report.get("through_page"), scan_end, first - 1):
		return false
	var through := int(report["through_page"])
	var has_more := through < last
	if report.has("next_page") != has_more or (has_more and not integer(report["next_page"], through + 1, through + 1)):
		return false
	# A split page was inspected but has not yet been completely returned.
	var split := report.has("next_offset")
	if split and (searching or not has_more or through + 1 > scan_end or not integer(report["next_offset"], MAX_OFFSET)):
		return false
	if through < first and not split:
		return false
	var covered := {}
	for field in TEXT_COVERAGE_FIELDS:
		var pages = report.get(field)
		if not pages is Array or pages.size() > MAX_SCAN_PAGES:
			return false
		# The worker can reach the next page's text limit before discovering
		# that its row will not fit. Blank/unreadable pages always advance.
		var coverage_end := mini(scan_end, through + 1) if field == "text_limit_pages" else through
		var previous := first - 1
		for page in pages:
			if not integer(page, coverage_end, previous + 1) or covered.has(int(page)):
				return false
			previous = int(page)
			covered[previous] = field
	if report["incomplete"] != (has_more or not covered.is_empty()):
		return false

	var rows = report.get("rows")
	if not rows is Array or rows.size() > MAX_SCAN_PAGES:
		return false
	var previous_page := first - 1
	for row in rows:
		if not row is Dictionary or not integer(row.get("page"), through + int(split), previous_page + 1):
			return false
		var page := int(row["page"])
		if covered.get(page, "text_limit_pages") != "text_limit_pages":
			return false
		if not row.get("text") is String:
			return false
		var text: String = row["text"]
		if text.is_empty() or text.length() > (SEARCH_EXCERPT_CHARS if searching else READ_EXCERPT_CHARS) \
				or not integer(row.get("offset"), MAX_OFFSET - text.length() + 1):
			return false
		var offset := int(row["offset"])
		var split_row := split and page == through + 1
		if searching:
			if row.size() != 4 or not integer(row.get("match_offset"), offset + text.length() - 1, offset):
				return false
			var hit := int(row["match_offset"])
			if offset != maxi(1, hit - SEARCH_LEAD_CHARS) or text.find(args["query"]) != hit - offset:
				return false
		else:
			var requested_offset: int = args.get("offset", 1) if page == first else 1
			if row.size() != 3 + int(split_row) or offset != requested_offset:
				return false
			if split_row:
				var next_offset := offset + text.length()
				if text.length() != READ_EXCERPT_CHARS or not integer(row.get("next_offset"), next_offset, next_offset) or report["next_offset"] != next_offset:
					return false
		covered[page] = "row"
		previous_page = page
	if split and previous_page != through + 1:
		return false
	if not searching:
		for page in range(first, through + 1):
			if not covered.has(page):
				return false
	return true


static func integer(value, maximum: int, minimum: int = 1) -> bool:
	return typeof(value) in [TYPE_INT, TYPE_FLOAT] and value >= minimum and value <= maximum and value == floorf(value)
