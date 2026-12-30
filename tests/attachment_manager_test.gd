extends SceneTree

const Manager = preload("res://addons/orca/scripts/attachment_manager.gd")
const Text = preload("res://addons/orca/scripts/text_attachments.gd")
const Store = preload("res://addons/orca/scripts/session_store.gd")
const Budget = preload("res://addons/orca/scripts/context_budget.gd")
const Images = preload("res://addons/orca/scripts/image_attachments.gd")
const PdfWorker = preload("res://addons/orca/scripts/pdf_attachment_worker.gd")
const MediaWorker = preload("res://addons/orca/scripts/media_attachment_worker.gd")
const Job = preload("res://addons/orca/scripts/isolated_job_proposal.gd")
const Tools = preload("res://addons/orca/scripts/tools.gd")
const Controller = preload("res://addons/orca/scripts/agent_controller.gd")
const NativeAudio = preload("res://addons/orca/scripts/native_audio_input.gd")

class CaptureClient extends "res://addons/orca/scripts/api_client.gd":
	var bodies: Array[Dictionary] = []
	func _perform_request(_id: int, _endpoint: Dictionary, _headers: PackedStringArray, body: Dictionary, _retry: bool, _retries: int) -> void:
		bodies.append(body)
		_is_requesting = false

var failures := PackedStringArray()
var manager := Manager.new()
var path := ""


func _init() -> void:
	call_deferred("_run")


func check(condition: bool, label: String) -> void:
	if not condition: failures.append(label)


func _write(content: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(content)
	file.close()


func _run() -> void:
	var directory := ProjectSettings.globalize_path("user://large_%d" % Time.get_ticks_usec())
	DirAccess.make_dir_recursive_absolute(directory)
	path = directory.path_join("trace.log")
	_test_bounds()
	_test_queries()
	_test_pdf_batch_projection()
	_test_pdf_text_reply_ranges()
	_test_media_limits_and_projection()
	_test_job_preview_projection()
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(directory)
	for failure in failures: push_error(failure)
	if failures.is_empty(): print("attachment_manager_test: PASS")
	quit(int(not failures.is_empty()))


func _test_bounds() -> void:
	_write("a".repeat(Text.MAX_BYTES))
	check(Text.prepare_file(path, manager)["file"].has("content"), "exactly 64 KiB stays inline")
	_write("a".repeat(Text.MAX_BYTES + 1))
	check(Text.prepare_file(path, manager).has("error"), "overlong line")
	_write("\n".repeat(Manager.MAX_LINES + 1))
	check(Text.prepare_file(path, manager).has("error"), "too many lines")
	_write("line\n".repeat(15000) + "\u0001")
	check(Text.prepare_file(path, manager).has("error"), "binary control")
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string("line\n".repeat(15000))
	file.store_8(255)
	file.close()
	check(Text.prepare_file(path, manager).has("error"), "malformed UTF-8")
	_write("abcdefg\n".repeat(131072))
	var time := Time.get_ticks_msec()
	var result := Text.prepare_file(path, manager)
	print("1 MiB, 131072 lines captured in ", Time.get_ticks_msec() - time, " ms")
	check(result.has("file"), "exact byte and line limits")
	if not result.has("file"): return
	var files := [result["file"], result["file"]]
	check(Text.validate(Manager.receipts(files)).is_empty(), "2 MiB allowed")
	check(not Text.validate(Manager.receipts(files) + [{"name":"a.txt","content":"x"}]).is_empty(), "combined limit")
	check(Text.prepare_file(path, manager, 123).has("error"), "remaining draft space enforced")
	_write("x".repeat(Manager.MAX_SOURCE + 1))
	check(Text.prepare_file(path, manager).has("error"), "source too large")


func _result(args: Dictionary) -> Dictionary:
	var result := manager.inspect(7, args)
	check(result.has("content"), "expected page for " + str(args))
	if not result.has("content"): return {}
	check(result["content"].to_utf8_buffer().size() <= Manager.MAX_RESULT, "result bytes bounded")
	return JSON.parse_string(result["content"])


func _test_queries() -> void:
	var long_line := "🐳".repeat(1000) + "字[.*]" + "猫".repeat(200)
	_write("\uFEFF" + "normal log message\r\n".repeat(15000) + long_line + "\r\nnext\r")
	var draft: Dictionary = Text.prepare_file(path, manager)["file"]
	_write("replacement\n".repeat(6000))
	var second: Dictionary = Text.prepare_file(path, manager)["file"]
	DirAccess.remove_absolute(path)
	var files := [draft, second]
	var receipts := Manager.receipts(files)
	_test_history(receipts)
	check(manager.draft_error(files).is_empty() and not Manager.new().draft_error(files).is_empty(), "session isolation")
	check(not manager.draft_error(receipts).is_empty(), "receipts do not grant access")
	check(Text.validate(receipts).is_empty() and not Text.validate(files).is_empty(), "only receipts may persist")
	for bad in [{"lines":true}, {"bytes":2}, {"lines":1.5}, {"path":path}, {"id":"a"}, {"name":"../bad.log"}, {"content":"x"}]:
		check(not Text.validate([receipts[0].merged(bad, true)]).is_empty(), "invalid receipt " + str(bad))
	manager.begin(7, files)
	var listed := _result({"action":"list"})
	var id: String = listed["files"][0]["id"]
	var other: String = listed["files"][1]["id"]
	check(id != other and listed["files"][0]["name"] == "trace.log" and listed["files"][1]["name"] == "trace.log", "duplicate basenames keep distinct IDs")
	check(_result({"action":"info","id":id})["lines"] == 15002, "normalized line count")
	for args in [{"id":id}, {"action":"list","path":path}, {"action":"read","id":path}, {"action":"info","id":true}, {"action":"read","id":id,"limit":65}, {"action":"read","id":id,"column":500}, {"action":"read","id":id,"start_line":0}, {"action":"read","id":id,"start_line":15003}, {"action":"read","id":id,"start_line":1.2}, {"action":"search","id":id,"query":""}, {"action":"search","id":id,"query":"a\nb"}, {"action":"search","id":id,"query":"a".repeat(129)}, {"action":"search","id":id,"query":"x","regex":true}]:
		check(manager.inspect(7, args).has("error"), "invalid args " + str(args))
	var scan := {"action":"search","id":id,"query":"字[.*]"}
	var page := _result(scan)
	check(page["truncated"] and page["rows"].is_empty(), "bounded search reports incomplete coverage")
	while page["truncated"] and page["rows"].is_empty():
		check(page["next_line"] == page["through_line"] + 1, "no skipped search lines")
		scan["start_line"] = page["next_line"]
		page = _result(scan)
	check(page["rows"][0]["line"] == 15001 and page["rows"][0]["match_column"] == 1001 and page["rows"][0]["text"].contains("字[.*]"), "literal Unicode search near end")
	var read := {"action":"read","id":id,"start_line":15001}
	page = _result(read)
	var first: String = page["rows"][0]["text"]
	check(page["next_line"] == 15001 and page["next_column"] == 769, "partial long line has a cursor")
	page = _result(read.merged({"column":page["next_column"]}))
	check(first + page["rows"][0]["text"] == long_line and page["rows"][1]["text"] == "next" and not page["truncated"], "reconstruct exact normalized line")
	check(_result({"action":"read","id":other,"limit":1})["rows"][0]["text"] == "replacement", "second revision distinct")
	check(manager.inspect(8, read).has("error"), "turn mismatch")
	for index in 64:
		if manager.inspect(7, read).has("error"): break
	check(manager.inspect(7, read).has("error"), "total result budget")
	manager.clear()
	check(manager.inspect(7, read).has("error"), "expired turn")
	manager.begin(8, files)
	check(manager.inspect(8, read).has("error"), "old ID even on explicit reattachment")
	var name := "🐳".repeat(508) + ".log"
	var named: Dictionary = manager.capture(name, "event\n".repeat(12000), 72000)["file"]
	manager.begin(7, [named, named, named, named])
	var entry: Dictionary = _result({"action":"list"}).files[0]
	check(entry.name_truncated and _result({"action":"info","id":entry.id}).name == name, "bounded list retains access to full Unicode names")


func _test_history(receipts: Array) -> void:
	var store := Store.new("user://attachment_history_%d" % Time.get_ticks_usec())
	var session := store.create_session(0, "local", "test")
	var legacy_handle := "a".repeat(24)
	var user := {"role":"user", "content":"Check the log", "text_attachments":receipts}
	session["continuation"] = [user]
	session["events"] = [
		{"type":"message", "kind":"user", "text":"Check the log", "text_attachments":receipts},
		{"type":"tool", "name":Manager.NAME, "id":legacy_handle, "arguments":{"action":"archive_entry","query":"sensitive","id":"secret"},
			"summary":"sensitive", "open_path":"res://forged.txt", "open_line":3}
	]
	check(store.save_session(session).success, "valid metadata history")
	var saved := store.load_session(session.id)
	check(not saved.truncated and saved.continuation[0].text_attachments == receipts and saved.events[0].text_attachments == receipts, "numeric metadata round-trips without source")
	var raw := FileAccess.get_file_as_string(store._session_path(session.id))
	check(raw.length() < 4096 and not raw.contains("secret") and not raw.contains("sensitive") and not raw.contains("forged"), "small fixed receipt and no historical navigation")
	check(not raw.contains(legacy_handle) and not JSON.stringify(saved).contains(legacy_handle), "legacy attachment activity IDs are sanitized on save and reload")
	check(saved.events[1].arguments.is_empty(), "live-only operation arguments are not restored with the receipt")
	var controller := Controller.new()
	root.add_child(controller)
	check(controller.restore_session_state(0, saved.continuation, {}) and controller.snapshot_session_state().continuation == saved.continuation,
		"the controller can resume legitimate metadata-only receipts")
	check(not controller.attachments.draft_error(saved.continuation[0].text_attachments).is_empty()
		and controller.attachments.inspect(7, {"action": "list"}).has("error"), "restored metadata does not grant access to snapshots")
	for field in [Manager.PAGE_FIELD, Manager.FRAME_FIELD, NativeAudio.FIELD]:
		var injected: Array = saved.continuation.duplicate(true)
		injected[0][field] = null
		check(not controller.restore_session_state(0, injected, {}), "direct restoration rejects private field: " + field)
	controller.free()
	var forged := saved.duplicate(true)
	forged.events[0].text_attachments[0]["id"] = "stale"
	check(not store.save_session(forged).success and store._sanitize_session(forged).truncated, "forged metadata is view-only")
	var pressure := saved.duplicate(true)
	for index in Store.MAX_EVENTS:
		pressure.events.append({"type":"message", "kind":"user", "text":"log", "text_attachments":receipts})
	var fitted := store._sanitize_session(pressure)
	check(fitted.truncated and fitted.events.size() == Store.MAX_EVENTS, "event retention applies to receipts")
	var compact := Budget.prepare([{"role":"system","content":"system"}, user, {"role":"assistant","content":"x".repeat(20000)}, {"role":"user","content":"next"}], [], 4096)
	check(compact.success and compact.compacted and JSON.stringify(compact.messages).contains("trace.log") and not JSON.stringify(compact.messages).contains("text_attachments"), "prior large receipts compact to omission note")
	check(store.delete_session(session.id).committed and not FileAccess.file_exists(store._session_path(session.id)), "history deletion removes file receipts")
	store.delete_all_sessions()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(store.storage_root() + "/index.json"))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(store.storage_root()))


func _test_pdf_batch_projection() -> void:
	var attachment := "c".repeat(24)
	var red := _page_result("render", attachment, 2, Color.RED)
	var blue := _page_result("second", attachment, 4, Color.BLUE)
	var green := _page_result("render", attachment, 5, Color.GREEN)
	var error_call := {"id": "other", "type": "function", "function": {"name": "read_file", "arguments": "{}"}}
	var error_result := {"role": "tool", "tool_call_id": "other", "content": "Error: Unavailable"}
	var batch := [
		{"role": "user", "content": "Inspect these pages"},
		{"role": "assistant", "content": "", "tool_calls": [red.call, error_call, blue.call]},
		red.result, error_result, blue.result,
	]
	var complete := batch + [{"role": "assistant", "content": "", "tool_calls": [green.call]}, green.result]
	var projected := Manager.project_visual_evidence(complete)
	var messages: Array = projected.get("messages", [])
	check(messages.size() == 9 and messages[2].tool_call_id == "render" and messages[3] == error_result and messages[4].tool_call_id == "second", "projection retains matching successes and error results together")
	if messages.size() == 9:
		check(messages[5].images == [red.image, blue.image] and messages[5].content.find("page 2") < messages[5].content.find("page 4") and messages[8].images == [green.image], "page images follow each complete batch in result order and later batches can reuse call IDs")
		check(not messages[2].has(Manager.PAGE_FIELD) and complete[2].has(Manager.PAGE_FIELD), "private page records are removed only from outgoing copies")
	var client := CaptureClient.new()
	var config := {"provider": "openai", "base_url": "https://api.openai.com/v1", "model": "gpt-4o", "api_key": "synthetic"}
	var failed: Array[Dictionary] = []
	client.request_failed.connect(func(_id: int, error: Dictionary): failed.append(error))
	client.send_chat_completion(complete, [], config)
	check(client.bodies.size() == 1 and failed.is_empty(), "Chat accepts this complete ordered projection")
	var variants := {
		"duplicate after last result": batch + [error_result],
		"duplicate inside the batch": batch.slice(0, 4) + [error_result, blue.result],
		"orphan before first call": [batch[0], error_result] + batch.slice(1),
		"orphan after last result": batch + [error_result.merged({"tool_call_id": "unknown"}, true)],
		"missing result": [batch[0], batch[1], red.result, blue.result],
		"interleaved system": batch.slice(0, 3) + [{"role": "system", "content": "Interrupted"}] + batch.slice(3),
		"non-string result": batch.slice(0, 3) + [error_result.merged({"content": {}}, true), blue.result],
	}
	for label in variants:
		check(Manager.project_visual_evidence(variants[label]).has("error"), "page projection rejects " + label)
		client.send_chat_completion(variants[label], [], config)
	check(client.bodies.size() == 1 and failed.size() == variants.size(), "malformed batches never reach Chat request dispatch")
	client.free()


func _page_result(call_id: String, attachment: String, number: int, color: Color) -> Dictionary:
	var picture := Image.create(4, 4, false, Image.FORMAT_RGBA8)
	picture.fill(color)
	var image: Dictionary = Images.prepare_image(picture)["image"]
	var args := {"action": "render", "id": attachment, "start_page": number}
	return {
		"call": {"id": call_id, "type": "function", "function": {"name": Manager.NAME, "arguments": JSON.stringify(args)}},
		"result": {"role": "tool", "tool_call_id": call_id, "content": "Image follows",
			Manager.PAGE_FIELD: {"id": attachment, "page": number, "image": image}},
		"image": image,
	}


func _test_job_preview_projection() -> void:
	var bytes := "89504e470d0a1a0a0000000d4948445200000002000000020802000000fdd49a7300000019494441547801010e00f1ff007fffd47fffd4007fffd47fffd43fb20949585bdb210000000049454e44ae426082".hex_decode()
	var image := Job.Preview.checked_image(Marshalls.raw_to_base64(bytes), Tools._disk_bytes_hash(bytes))
	check(not image.is_empty(), "validate a small exact preview before projection")
	var job_id := "orca_job_" + "1".repeat(32)
	var share := {"id": "preview", "type": "function", "function": {"name": Job.INSPECT,
		"arguments": JSON.stringify({"action": "share", "job_id": job_id})}}
	var payload := {"job_id": job_id, "status": "shared", "image_follows_tool_batch": true,
		"excerpt": JSON.stringify({"kind": "grid", "source_width": 2, "source_height": 2})}
	var result := {"role": "tool", "tool_call_id": "preview", "content": JSON.stringify(payload),
		Job.Preview.FIELD: {"job_id": job_id, "image": image}}
	var user := {"role": "user", "content": "Inspect preview"}
	var assistant := {"role": "assistant", "content": "", "tool_calls": [share]}
	var batch := [user, assistant, result]
	var projected := Manager.project_visual_evidence(batch)
	var messages: Array = projected.get("messages", [])
	check(messages.size() == 4 and projected.get("has_isolated_preview") == true and messages[3]["images"] == [image]
		and not messages[2].has(Job.Preview.FIELD) and result.has(Job.Preview.FIELD), "exact preview projects after one result without altering history")
	var mismatched := result.merged({"content": JSON.stringify(payload.merged({"job_id": "other"}, true))}, true)
	check(Manager.project_visual_evidence([user, assistant, mismatched]).has("error"), "reject mismatched preview result")
	var read := {"id": "read", "type": "function", "function": {"name": "read_file", "arguments": "{}"}}
	var mixed := [user, assistant.merged({"tool_calls": [read, share]}, true),
		{"role": "tool", "tool_call_id": "read", "content": "No file."}, result]
	check(Manager.project_visual_evidence(mixed).has("error"), "reject a preview even at the end of a completed mixed batch")
	var client := CaptureClient.new()
	var failures_seen: Array[Dictionary] = []
	client.request_failed.connect(func(_id: int, error: Dictionary): failures_seen.append(error))
	client.send_chat_completion(batch, [], {"provider": "openai", "base_url": "https://api.openai.com/v1", "model": "gpt-4o", "api_key": "synthetic"})
	check(client.bodies.is_empty() and failures_seen.size() == 1, "even well-formed preview bytes need a live Share guard before dispatch")
	client.free()
	var store := Store.new()
	var session := store.create_session(1, "local_openai", "synthetic")
	session["continuation"] = batch
	check(not store.save_session(session).get("success", false), "saved History cannot contain the private preview record")


func _test_media_limits_and_projection() -> void:
	var receipt := {"name": "clip.WEBM", "kind": "video", "bytes": MediaWorker.MAX_SOURCE}
	check(Text.validate([receipt]).is_empty() and Text.validate([receipt, receipt]) == MediaWorker.LIMIT_ERROR, "media size budget is separate and combined")
	check(not Text.validate([receipt.merged({"kind": "audio"}, true)]).is_empty(), "media history kind matches the extension")
	var attachment := "d".repeat(24)
	var pdf := _page_result("pdf1", attachment, 2, Color.RED)
	var calls := [pdf.call]
	var results := [pdf.result]
	var ordered := [pdf.image]
	for index in range(1, 6):
		var image: Dictionary = _page_result("unused", attachment, 2, Color(index / 6.0, 0.5, 0.5)).image
		var id := "frame%d" % index
		var args := {"action": "frame", "id": attachment, "stream_index": 0, "time_ms": index * 10}
		var report := {"action": "frame", "id": attachment, "stream_index": 0, "requested_ms": index * 10,
			"actual_us": index * 9900, "image_follows_tool_batch": true}
		var evidence := {"id": attachment, "stream_index": 0, "requested_ms": index * 10, "actual_us": index * 9900, "image": image}
		calls.append({"id": id, "type": "function", "function": {"name": Manager.NAME, "arguments": JSON.stringify(args)}})
		results.append({"role": "tool", "tool_call_id": id, "content": JSON.stringify(report), Manager.FRAME_FIELD: evidence})
		ordered.append(image)
	var batch := [{"role": "user", "content": "Mixed evidence"}, {"role": "assistant", "content": "", "tool_calls": calls}] + results
	var messages: Array = Manager.project_visual_evidence(batch).get("messages", [])
	check(messages.size() == batch.size() + 2 and messages[-3].get("tool_call_id") == "frame5" \
		and messages[-2].images == ordered.slice(0, 4) and messages[-1].images == ordered.slice(4),
		"mixed PDF and video evidence is chunked after the entire batch, in order")
	var report := {"stream_index": 0, "start_ms": 100, "end_ms": 200, "first_us": 100000, "end_us": 200000,
		"sample_count": 4800, "sample_rate": 48000, "complete": true, "channels": [{"index": 0, "peak_ppm": 500000, "rms_ppm": 300000}]}
	var request := {"action": "levels", "container": "wav", "stream_index": 0, "start_ms": 100, "end_ms": 200}
	check(MediaWorker._valid_levels(report, request), "admit exactly matching audio evidence")
	for changed in [{"start_ms": 99}, {"sample_count": 4801}, {"complete": false}, {"first_us": 99999}, {"first_us": 101000},
			{"channels": [{"index": 0, "peak_ppm": 500000, "rms_ppm": 600000}]}]:
		check(not MediaWorker._valid_levels(report.merged(changed, true), request), "reject invalid level coverage or amplitudes: " + str(changed))


func _test_pdf_text_reply_ranges() -> void:
	var first := {
		"page_count": 2, "start_page": 1, "end_page": 1, "through_page": 1,
		"rows": [{"page": 1, "offset": 1, "text": "Page one"}], "ocr_available": false,
		"no_text_pages": [], "text_limit_pages": [], "unreadable_pages": [], "incomplete": false,
	}
	check(_parse_pdf_reply(first, {"action": "read"}).has("report"), "default read covers only page 1")
	for field in first:
		var missing := first.duplicate()
		missing.erase(field)
		check(_parse_pdf_reply(missing, {"action": "read"}) == {"error": PdfWorker.FAILED}, "missing PDF reply field fails locally: " + field)
	var bad_read := [
		{"start_page": true}, {"end_page": 2}, {"through_page": 1.5}, {"through_page": 2},
		{"ocr_available": 0}, {"incomplete": "false"}, {"rows": []},
		{"rows": [{"page": 2, "offset": 1, "text": "Out of range"}]},
		{"rows": [{"page": 1, "offset": 2, "text": "Wrong one-based offset"}]},
		{"rows": [{"page": 1, "offset": 1, "text": "a".repeat(PdfWorker.MAX_JSON)}]},
		{"no_text_pages": [1], "incomplete": true}, {"unreadable_pages": [2], "incomplete": true},
		{"text_limit_pages": [1, 1], "incomplete": true}, {"no_text_pages": "none"},
		{"next_page": 2}, {"rows": [], "unreadable_pages": [1]}, {"rows": [], "no_text_pages": [1], "unreadable_pages": [1], "incomplete": true},
	]
	for change in bad_read:
		check(_parse_pdf_reply(first.merged(change, true), {"action": "read"}) == {"error": PdfWorker.FAILED}, "inconsistent read reply fails without evidence: " + str(change.keys()))
	var split := first.merged({
		"page_count": 20, "start_page": 3, "end_page": 5, "through_page": 4, "no_text_pages": [4], "text_limit_pages": [5],
		"rows": [{"page": 3, "offset": 17, "text": "End of earlier fragment"}, {"page": 5, "offset": 1, "text": "試".repeat(720), "next_offset": 721}],
		"next_page": 5, "next_offset": 721, "incomplete": true,
	}, true)
	var read_args := {"action": "read", "start_page": 3, "end_page": 5, "offset": 17}
	check(_parse_pdf_reply(split, read_args).has("report"), "split read reports preceding completed page, then the split page and its exact Unicode cursor")
	for change in [{"next_page": 4}, {"next_offset": 722}, {"through_page": 5}, {"no_text_pages": [5]}, {"text_limit_pages": [6]}]:
		check(_parse_pdf_reply(split.merged(change, true), read_args) == {"error": PdfWorker.FAILED}, "invalid split reply fails without evidence: " + str(change.keys()))
	var search := first.merged({
		"page_count": 20, "start_page": 2, "end_page": 20, "through_page": 17, "next_page": 18,
		"rows": [{"page": 10, "offset": 1, "match_offset": 3, "text": "é dé"}], "incomplete": true,
	}, true)
	var search_args := {"action": "search", "start_page": 2, "query": "dé"}
	check(_parse_pdf_reply(search, search_args).has("report"), "default search includes the rest of the document and reports its 16-page scan bound")
	for change in [
		{"end_page": 17}, {"through_page": 18, "next_page": 19},
		{"rows": [{"page": 18, "offset": 1, "match_offset": 3, "text": "é dé"}]},
		{"rows": [{"page": 10, "offset": 1, "match_offset": 1, "text": "é dé"}]},
		{"rows": [{"page": 10, "offset": 1, "text": "é dé"}]},
		{"next_offset": 4}, {"incomplete": false},
	]:
		check(_parse_pdf_reply(search.merged(change, true), search_args) == {"error": PdfWorker.FAILED}, "invalid search coverage fails without evidence: " + str(change.keys()))
	var outside := {"action": "read", "start_page": 1, "end_page": 5}
	var range_error := {"error": "page_range", "page_count": 4}
	check(_parse_pdf_reply(range_error, outside) == PdfWorker.page_range_error(4), "a native range rejection can report the exact page count")
	check(_parse_pdf_reply({"error": "page_range"}, outside) == {"error": PdfWorker.ERRORS["page_range"]}, "a previously packaged PDF worker remains readable")
	for bad_count in [true, 0, 5, 501, 2.5]:
		check(_parse_pdf_reply(range_error.merged({"page_count": bad_count}, true), outside) == {"error": PdfWorker.FAILED},
			"reject a malformed or inconsistent range error")


func _parse_pdf_reply(report: Dictionary, args: Dictionary) -> Dictionary:
	return PdfWorker._validate_reply({"json": JSON.stringify(report).to_utf8_buffer(), "png": PackedByteArray()}, args)
