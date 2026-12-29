@tool
extends PanelContainer

signal run_decision_requested(approval_id: String, turn_id: int, approved: bool)

const IsolatedJob = preload("res://addons/orca/scripts/isolated_job_proposal.gd")
const Localization = preload("res://addons/orca/scripts/localization.gd")
const UiMetrics = preload("res://addons/orca/scripts/ui_metrics.gd")
const CardFooter = preload("res://addons/orca/scripts/card_footer.gd")
const Utf8 = preload("res://addons/orca/scripts/mcp_stdio_client.gd")

var _approval_id := ""
var _turn_id := 0
var _review_content: VBoxContainer
var _title: Label
var _disclosure: Label
var _program_title: Label
var _details: TextEdit
var _program: TextEdit
var _escape_note: Label
var _run: Button
var _cancel: Button
var _status: Label
var _local_preview: TextEdit
var _preview_image: TextureRect
var _resource_review := false


func _enter_tree() -> void:
	Localization.attach(self)


func _ready() -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.09, 0.105, 0.12)
	style.border_color = Color(0.35, 0.56, 0.7)
	style.set_border_width_all(UiMetrics.scaled_int(1))
	style.set_corner_radius_all(UiMetrics.scaled_int(7))
	style.set_content_margin_all(UiMetrics.scaled(8))
	add_theme_stylebox_override("panel", style)

	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", UiMetrics.scaled_int(6))
	add_child(content)
	_title = Label.new()
	_title.text = "Review isolated job"
	_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_child(_title)
	_review_content = VBoxContainer.new()
	content.add_child(_review_content)
	_disclosure = Label.new()
	_disclosure.text = "The model receives only the job status. Input bytes, logs and output stay local."
	_disclosure.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_review_content.add_child(_disclosure)
	_details = _add_preview(_review_content, 150)
	Localization.bind(_details, &"accessibility_name", "Isolated job details")
	_program_title = Label.new()
	_program_title.text = "Proposed program"
	_program_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_review_content.add_child(_program_title)
	_program = _add_preview(_review_content, 110)
	Localization.bind(_program, &"accessibility_name", "Proposed program")
	_program.draw_tabs = true
	_program.draw_spaces = true
	_preview_image = TextureRect.new()
	_preview_image.custom_minimum_size.y = UiMetrics.scaled(64)
	_preview_image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_preview_image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_preview_image.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_preview_image.hide()
	_escape_note = Label.new()
	_escape_note.text = "In escaped text, \\u{…} marks a Unicode code point and \\\\ marks a literal backslash."
	_escape_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_escape_note.hide()
	_review_content.add_child(_escape_note)
	var footer := CardFooter.new()
	_review_content.add_child(footer)
	_cancel = Button.new()
	_cancel.text = "Cancel"
	_cancel.pressed.connect(_choose.bind(false))
	footer.actions.add_child(_cancel)
	_run = Button.new()
	_run.text = "Run once"
	_run.pressed.connect(_choose.bind(true))
	footer.actions.add_child(_run)
	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.hide()
	content.add_child(_status)
	_local_preview = _add_preview(content, 110)
	Localization.bind(_local_preview, &"accessibility_name", "Local isolated job result")
	_local_preview.hide()
	content.add_child(_preview_image)


func _add_preview(parent: Control, height: float) -> TextEdit:
	var preview := TextEdit.new()
	preview.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	preview.text_direction = Control.TEXT_DIRECTION_LTR
	preview.editable = false
	preview.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	preview.custom_minimum_size.y = UiMetrics.scaled(height)
	parent.add_child(preview)
	return preview


func configure(review: Dictionary, turn_id: int) -> void:
	_approval_id = review["approval_id"]
	_turn_id = turn_id
	var job: Dictionary = review["job"]
	var runner: Dictionary = review["runner"]
	var limits := IsolatedJob.limits_for(runner["runtime_id"])
	var python_job: bool = runner["runtime_id"] == IsolatedJob.Preview.PYTHON_RUNTIME_ID
	var inputs: Array = review.get("inputs", [])
	var details := []
	if python_job and inputs.size() > 1:
		var total_bytes := 0
		for index in inputs.size():
			var input: Dictionary = inputs[index]
			total_bytes += input["bytes"]
			var local_path := ProjectSettings.globalize_path(input["local_path"])
			details.append(["Read-only input: %s\nFrozen file: %s (%d bytes)\nRevision: %s\n\n",
				["/inputs/%d" % index, _exact_preview(JSON.stringify(local_path)), input["bytes"], _exact_preview(input["revision"])]])
		details.push_front(["Frozen files: %d · Total: %d bytes (limit: %d MiB)\n\n",
			[inputs.size(), total_bytes, int(IsolatedJob.MAX_INPUT_BYTES / (1024.0 * 1024.0))]])
	else:
		details.append(["Frozen input: %s (%d bytes)\nRevision: %s\nRead-only input: %s\n",
			[_exact_preview(JSON.stringify(review["input_path"])), review["input_bytes"], review["input_revision"], IsolatedJob.INPUT_PATH]])
	details.append_array([
		["Runtime: %s · Runner version: %s\nRunner SHA-256: %s\n", [runner["runtime_id"], runner["version"], runner["sha256"]]],
		["Arguments: %s\nProgram SHA-256: %s\n", [_exact_preview(JSON.stringify(job["arguments"])), job["program_sha256"]]],
	])
	if review.get("temporary_program", false):
		details.append(["Read-only program: %s\n", [IsolatedJob.PROGRAM_PATH]])
		_disclosure.text = "The model receives job status and a temporary ID. Output requires separate Share approval."
	if python_job:
		_disclosure.text = "Run this Python program once with read-only access to the frozen inputs and no network. The model receives the job status and a temporary ID. Sharing the output requires separate approval."
		details.append(["Private working area: %s · Network: off\nRequired JSON output: %s (up to %d KiB)\nJSON fields: %s, %s\n",
			[IsolatedJob.WORK_DIRECTORY, IsolatedJob.OUTPUT_PATH, limits["artifact_kib"], "coverage", "data"]])
		if job["output_kind"] == "png":
			details.append(["Preview: %s (RGB PNG, up to %d × %d and %d KiB)\n", [IsolatedJob.Preview.PATH,
				IsolatedJob.Preview.PYTHON_MAX_EDGE, IsolatedJob.Preview.PYTHON_MAX_EDGE, int(IsolatedJob.Preview.PYTHON_MAX_BYTES / 1024.0)]])
	else:
		details.append(["Private working area: %s · Network: off\nDeclared output: %s (%s, up to %d KiB)\n",
			[IsolatedJob.WORK_DIRECTORY, IsolatedJob.OUTPUT_PATH, "json", limits["artifact_kib"]]])
		if job["output_kind"] == "png":
			details.append(["Preview: %s (RGB PNG, up to %d × %d and %d bytes)\n", [IsolatedJob.Preview.PATH,
				IsolatedJob.Preview.MAX_EDGE, IsolatedJob.Preview.MAX_EDGE, IsolatedJob.Preview.MAX_BYTES]])
	if review.get("portable", false):
		details.append(["WebAssembly · Wall time: %d s · Guest memory: %d MiB · Single thread\n",
			[limits["wall_seconds"], limits["memory_mib"]]])
	else:
		details.append(["Wall time: %d s · CPU: %d ms per 100 ms (burst: %d ms) · Memory: %d MiB (swap: %d MiB) · Tasks: %d\n", [limits["wall_seconds"], limits["cpu_time_per_100_ms"], limits["cpu_burst_ms"], limits["memory_mib"], limits["swap_mib"], limits["tasks"]]])
	details.append_array([
		["Scratch: %d MiB / %d inodes · Combined logs: %d KiB total, %d KiB retained · Cleanup target: %d s\n", [limits["scratch_mib"], limits["scratch_inodes"], limits["output_kib"], limits["retained_output_kib"], limits["cleanup_seconds"]]],
		["Concurrent jobs: %d · Approved attempts per turn: %d\n", [limits["concurrent_jobs"], limits["attempts_per_turn"]]],
		["Status recipient: %s\nEndpoint: %s", [_exact_preview(review["model"]), _exact_preview(review["endpoint"])]],
	])
	var dependency: Dictionary = review.get("dependency", {})
	if not dependency.is_empty():
		details.append(["\nRead-only dependency: %s %s at %s\nSHA-256: %s",
			[dependency["id"], dependency["version"], dependency["mount"], dependency["sha256"]]])
	Localization.bind_parts(_details, &"text", details)
	_program.text = _exact_preview(job["program"])


func configure_share(review: Dictionary, turn_id: int) -> void:
	_approval_id = review["approval_id"]
	_turn_id = turn_id
	_title.text = "Share isolated job output?"
	_disclosure.text = "One approval covers repeated sends of this exact JSON excerpt to the selected model during this turn only. The model may quote the result in its reply."
	_program_title.text = "Exact excerpt"
	Localization.bind(_program, &"accessibility_name", "Exact excerpt")
	_run.text = "Share for this turn"
	var excerpt: String = review["excerpt"]
	_program.text = excerpt
	var details := [
		["Recipient: %s\nEndpoint: %s", [_exact_preview(review["model"]), _exact_preview(review["endpoint"])]],
		["\nJSON excerpt: %d bytes (UTF-8)", [excerpt.to_utf8_buffer().size()]],
	]
	var preview: Dictionary = review.get("preview", {})
	if not preview.is_empty():
		_disclosure.text = "One approval covers repeated sends of this exact JSON excerpt and preview image to the selected model during this turn only. The model may quote the result in its reply."
		var preview_bytes := Marshalls.base64_to_raw(preview["data"]).size()
		details.append(["\nPNG: %d × %d · %d bytes\nSHA-256: %s", [preview["width"], preview["height"], preview_bytes, preview["id"]]])
		_preview_image.reparent(_review_content)
		_review_content.move_child(_preview_image, _program.get_index() + 1)
		_show_preview(preview)
	Localization.bind_parts(_details, &"text", details)


func configure_resource(review: Dictionary, turn_id: int) -> void:
	_approval_id = review["approval_id"]
	_turn_id = turn_id
	_resource_review = true
	_program_title.hide()
	_program.hide()
	var record: Dictionary = review["resource"]
	var source: String = record["url"]
	var details: Array
	if review["kind"] == IsolatedJob.Resources.PREPARE:
		_title.text = "Prepare isolated dependency?"
		_run.text = "Prepare once"
		details = [
			["Dependency: %s %s · License: %s\nRequires: %s %s\n", [record["id"], record["version"], record["license"], record["requires"], record["requires_version"]]],
		]
		if record.has("archive_bytes") and record.has("archive_sha256"):
			_disclosure.text = "Only the pinned archive is requested. Private inputs stay local. A separate Run is required."
			details.append(["Source: %s\nArchive: %d bytes · SHA-256: %s\n", [_exact_preview(source), record["archive_bytes"], record["archive_sha256"]]])
			details.append(["Verified member: %d bytes · SHA-256: %s\nRead-only destination during Run: %s\n", [record["bytes"], record["sha256"], record["mount"]]])
		else:
			_disclosure.text = "Only the pinned Python file is requested. Private inputs stay local. A separate Run is required."
			details.append(["Source: %s\nPinned file: %d bytes · SHA-256: %s\nRead-only destination during Run: %s\n",
				[_exact_preview(source), record["bytes"], record["sha256"], record["mount"]]])
		details.append(["Memory-only for this turn. Stop or turn completion discards it.", []])
	else:
		_title.text = "Look up isolated documentation?"
		_run.text = "Look up once"
		details = [
			["Excerpt recipient: %s\nEndpoint: %s", [_exact_preview(review["model"]), _exact_preview(review["endpoint"])]],
		]
		if source.begins_with("https://"):
			_disclosure.text = "Request only this exact URL. Return bounded untrusted text to the selected model."
			details.push_front(["Exact URL: %s\nDownload: up to %d KiB\nExcerpt to model: up to %d bytes of plain text\n",
				[_exact_preview(source), IsolatedJob.Resources.Catalog.MAX_DOWNLOAD_KIB, record["max_bytes"]]])
		else:
			_disclosure.text = "Send only this fixed query. Return bounded untrusted text to the selected model."
			details.push_front(["Lookup destination: %s\nExact query: %s\nMaximum response: %d bytes of plain text\n",
				[_exact_preview(source), "topic=" + record["topic"], record["max_bytes"]]])
	Localization.bind_parts(_details, &"text", details)


func show_progress(stage: int) -> void:
	_review_content.hide()
	if _resource_review:
		_status.text = "Retrieving reviewed resource…"
	else:
		_status.text = "Preparing isolated job…" if stage == 1 else "Running isolated job…" if stage == 2 else "Receiving local job output…"
	_status.show()


func _exact_preview(text: String) -> String:
	# Preserve tabs, newlines and ordinary code as written. Escape other
	# characters losslessly so controls or bidi text cannot disguise a review.
	var parts := PackedStringArray()
	var escaped := false
	for character in text:
		var point: int = character.unicode_at(0)
		if point in [9, 10] or (point >= 32 and point <= 126):
			parts.append("\\\\" if character == "\\" else character)
		else:
			parts.append("\\u{%X}" % point)
			escaped = true
	if escaped:
		_escape_note.show()
		return "".join(parts)
	return text


func _choose(approved: bool) -> void:
	if _approval_id.is_empty() or not is_visible_in_tree():
		return
	var id := _approval_id
	_approval_id = ""
	_run.disabled = true
	_cancel.disabled = true
	run_decision_requested.emit(id, _turn_id, approved)


func complete(execution: Dictionary, _duration_ms: int) -> void:
	_approval_id = ""
	_review_content.hide()
	Localization.clear(_details, &"text")
	_details.text = ""
	_program.text = ""
	_show_preview({})
	var status := [[str(execution["content"]), []]]
	var result: Dictionary = execution.get("local_job", {})
	if not result.is_empty():
		if result["exit_code"] != null:
			status.append(["\nExit code: %d", [result["exit_code"]]])
		if not result.has("excerpt"):
			status.append(["\nNo complete result.", []])
		var tail: PackedByteArray = result["log_tail"]
		if not tail.is_empty():
			status.append(["\nLocal log preview: %d of %d observed bytes.", [tail.size(), result["seen"]]])
		if tail.size() < result["seen"]:
			status.append(["\nThe log preview is truncated.", []])
		var preview: String = result.get("excerpt", "")
		if not tail.is_empty():
			var raw := tail.get_string_from_utf8() if not tail.has(0) and Utf8._valid_utf8(tail) else "0x" + tail.hex_encode()
			preview += ("\n\n" if not preview.is_empty() else "") + _exact_preview(raw)
		_local_preview.text = preview
		_local_preview.visible = not preview.is_empty()
		_show_preview(result.get("preview", {}))
	elif execution.has("local_documentation"):
		_local_preview.text = execution["local_documentation"]
		_local_preview.show()
	Localization.bind_parts(_status, &"text", status)
	_status.show()


func retire() -> void:
	_local_preview.hide()
	_local_preview.text = ""
	_show_preview({})


func _show_preview(image: Dictionary) -> void:
	_preview_image.texture = null if image.is_empty() else IsolatedJob.Preview.Images.texture(image)
	_preview_image.visible = _preview_image.texture != null
	if _preview_image.visible:
		_preview_image.custom_minimum_size.y = UiMetrics.scaled(clampi(int(image["height"]), 64, IsolatedJob.Preview.PYTHON_MAX_EDGE))
