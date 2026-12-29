@tool
extends "res://tests/editor_test_case.gd"

const ChatScene = preload("res://addons/orca/scenes/chat_window.tscn")
const Attachments = preload("res://addons/orca/scripts/image_attachments.gd")
const Controller = preload("res://addons/orca/scripts/agent_controller.gd")
const FileReferences = preload("res://addons/orca/scripts/file_references.gd")
const Manager = preload("res://addons/orca/scripts/attachment_manager.gd")

class FixtureChat extends "res://addons/orca/scripts/chat_window.gd":
	var capability := "supported"
	var intake_error := ""
	var pdf_preparations := 0
	func _ready() -> void:
		_setup_image_attachments()
		_sync_send_availability()
	func _selected_image_capability() -> String:
		return capability
	func _show_image_intake_error(message: String) -> void:
		intake_error = message
	func _prepare_pdf_worker(_retry: bool = false) -> void:
		pdf_preparations += 1

var _directory := OS.get_environment("ORCA_IMAGE_DROP_TEST_DIR")
var _view
var _source: String
var _failures := PackedStringArray()


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	for frame in 60:
		await process_frame
	while EditorInterface.get_resource_filesystem().is_scanning():
		await process_frame
	if DisplayServer.get_name() == "headless":
		root.size = Vector2i(1280, 800)
		await process_frame
	var listeners := root.files_dropped.get_connections()
	_expect(not listeners.is_empty(), "the actual Godot import listener must be present")
	_view = ChatScene.instantiate()
	_view.set_script(FixtureChat)
	_view.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	_view.size = Vector2(300, 600)
	root.add_child(_view)
	_view.agent_controller = preload("res://addons/orca/scripts/agent_controller.gd").new()
	_view.add_child(_view.agent_controller)
	_view._session = {"id": "picker_fixture", "events": []}
	_view.prompt_input.text = "Keep the prompt"
	_source = ProjectSettings.globalize_path("user://orca picker fixture.png")
	var image := Image.create(32, 32, false, Image.FORMAT_RGBA8)
	image.fill(Color.SKY_BLUE)
	_expect(image.save_png(_source) == OK, "create a synthetic image outside res://")
	if _directory.is_empty():
		await _test_embedded_picker()
	else:
		await _test_x11_picker()
	_expect(_view.prompt_input.text == "Keep the prompt", "picker preserves the draft")
	_expect(not FileAccess.file_exists("res://" + _source.get_file()), "selection must not create a project copy")
	_view.queue_free()
	await process_frame
	_expect(root.files_dropped.get_connections() == listeners, "the editor keeps all original drop listeners")
	DirAccess.remove_absolute(_source)
	if _failures.is_empty():
		print("image_picker_editor_test: PASS")
		quit()
	else:
		for failure in _failures:
			printerr("image_picker_editor_test: ", failure)
		quit(1)


func _open_picker() -> FileDialog:
	_view.image_button.pressed.emit()
	for frame in 6:
		await process_frame
	var picker: FileDialog = _view._image_picker
	if picker == null or not picker.visible:
		_expect(false, "one press should open the Godot browser when OS pickers are unavailable")
		return null
	_expect(picker.get_parent() == _view and picker.use_native_dialog, "picker belongs directly to the chat and prefers the OS browser")
	# Window clamps popups to their minimum on a headless 0x0 screen.
	if DisplayServer.get_name() != "headless":
		_expect(picker.size.x > _view.size.x and picker.size.y > 300, "browser %s must fit editor %s independently of dock %s" % [picker.size, root.get_visible_rect(), _view.size])
	for control in [picker.get_line_edit(), picker.get_cancel_button(), picker.get_ok_button()]:
		_expect(picker.get_visible_rect().encloses(control.get_global_rect()), "file name and actions must fit the browser")
	return picker


func _test_embedded_picker() -> void:
	# Reproduce #26: the editor embeds subwindows, and the old 360x240
	# intermediate window used to constrain the browser.
	var picker := await _open_picker()
	if picker == null:
		return
	_expect(picker.is_embedded() and picker.get_parent().get_viewport() == root, "single-window picker uses the editor viewport")
	picker.files_dropped.emit(PackedStringArray([_source]))
	await process_frame
	_expect(_view._draft_images.is_empty(), "embedded picker must not claim native desktop drops")
	picker.files_selected.emit(PackedStringArray([_source]))
	_expect(_view._image_picker == null and _view._draft_images.size() == 1 and Attachments.valid_record(_view._draft_images[0]), "selection prepares one validated image and closes the picker")
	picker = await _open_picker()
	if picker != null:
		picker.get_cancel_button().pressed.emit()
		await process_frame
		_expect(_view._image_picker == null and _view._draft_images.size() == 1, "Cancel leaves the previous attachment intact")
	var note := ProjectSettings.globalize_path("user://external document.md")
	var file := FileAccess.open(note, FileAccess.WRITE)
	file.store_string("Inventory slots: 12\n")
	file.close()
	picker = await _open_picker()
	if picker != null:
		picker.files_selected.emit(PackedStringArray([note, _source]))
		_expect(_view._draft_files == [{"name": "external document.md", "content": "Inventory slots: 12\n"}] and _view._draft_images.size() == 2, "pick an external document and an image together")
		_expect(not FileAccess.file_exists("res://external document.md"), "external text must not become a project asset")
		await process_frame
		if not _view._draft_files.is_empty():
			var chip: Button = _view._script_reference_tray._grid.get_child(0).get_child(0)
			_expect(chip.text == "external document.md" and chip.icon != null, "text attachment must display a file chip")
			chip.pressed.emit()
			await process_frame
			_expect(_view._preview_text.is_visible_in_tree() and _view._preview_text.text == "Inventory slots: 12\n", "open the exact text snapshot in the editor")
			_view._image_preview.hide()
			_view._show_image_preview(_view._draft_images[0])
			_expect(_view._preview_texture.visible and not _view._preview_text.visible and _view._preview_text.text.is_empty(), "switching to an image preview releases text")
			_view._image_preview.hide()
	file = FileAccess.open(note, FileAccess.WRITE)
	file.store_string("Large revision\n".repeat(6000))
	file.close()
	picker = await _open_picker()
	if picker != null:
		picker.files_selected.emit(PackedStringArray([note]))
		_expect(_view._draft_files.size() == 2 and _view._draft_files[1].has("snapshot"), "picker accepts a larger revision with the same basename")
	DirAccess.remove_absolute(note)
	if _view._draft_files.size() == 2:
		await process_frame
		var large: Button = _view._script_reference_tray._grid.get_child(1).get_child(0)
		large.pressed.emit()
		await process_frame
		_expect(_view._preview_text.text.begins_with("Large revision") and _view._preview_text.text.ends_with("…"), "bounded preview after deletion")
		_view._image_preview.hide()
		_expect(_view._script_reference_tray.size.x <= _view.composer.size.x and not FileAccess.file_exists("res://external document.md"), "large file fits narrow tray with no project copy")
		_view._remove_script_reference(1)
		_expect(_view._draft_files.size() == 1 and _view._draft_files[0].has("content"), "remove only the large revision")
	await _test_reference_only_selection()
	await _test_mislabeled_pdf_picker()


func _test_reference_only_selection() -> void:
	const PROJECT_FILE := "res://tests/events.orcarec"
	var reference := ProjectSettings.globalize_path("user://events.orcarec")
	var file := FileAccess.open(reference, FileAccess.WRITE)
	file.store_buffer("ORCA".to_ascii_buffer())
	file.store_16(3)
	for entry in [Vector2i(12, 4), Vector2i(17, 9), Vector2i(21, 3)]:
		file.store_32(entry.x)
		file.store_16(entry.y)
	file.close()
	_expect(_view.agent_controller.set_mode(Controller.AgentMode.PLAN), "select file references in Plan")
	_view.capability = "unsupported" # The picker still accepts file references without vision.
	if OS.get_name() == "Linux":
		_expect(FileAccess.set_unix_permissions(reference, 0) == OK, "make the source unreadable to the fixture user")
	var local := DirAccess.open("user://")
	local.include_hidden = true
	var picker := await _open_picker()
	if picker != null:
		var files_before := local.get_files()
		var directories_before := local.get_directories()
		picker.files_selected.emit(PackedStringArray([reference, reference]))
		var files_after := local.get_files()
		var directories_after := local.get_directories()
		await process_frame
		var grid: GridContainer = _view._script_reference_tray._grid
		_expect(grid.get_child_count() == 2 and grid.get_child(1).get_child(0).text.begins_with("events.orcarec") \
			and grid.get_child(1).get_child(0).tooltip_text.contains("24 bytes") \
			and grid.get_child(1).get_child(0).tooltip_text.contains("Reference only"),
			"Plan paperclip accepts the 24-byte unknown format as one reference-only chip")
		_expect(not FileAccess.file_exists("res://events.orcarec") and not FileAccess.file_exists(PROJECT_FILE) \
			and files_after == files_before and directories_after == directories_before,
			"reference selection creates no copy or staging file (files: %s → %s; directories: %s → %s)" \
			% [files_before, files_after, directories_before, directories_after])
		if grid.get_child_count() == 2:
			grid.get_child(1).get_child(0).pressed.emit()
			_expect(_view._image_preview.visible and _view._preview_text.text.contains("24 bytes") \
				and not _view._preview_text.text.contains("ORCA"), "reference preview shows size without reading or rendering content")
			_view._image_preview.hide()

	# Exact paths deduplicate; distinct files with the same basename do not.
	var project_source := FileAccess.open(PROJECT_FILE, FileAccess.WRITE)
	project_source.store_string("different source")
	project_source.close()
	_expect(_view.agent_controller.set_mode(Controller.AgentMode.BUILD), "select file references in Work")
	var drag := {"type": "files", "files": PackedStringArray([PROJECT_FILE])}
	_expect(_view._can_drop_image_data(Vector2.ZERO, drag, _view.prompt_input), "the internal file drag accepts an unknown format")
	_view._drop_image_data(Vector2.ZERO, drag, _view.prompt_input)
	_expect(FileReferences.receipts(_view._draft_file_references.values()) == [
		{"kind": FileReferences.KIND, "name": "events.orcarec", "bytes": 24},
		{"kind": FileReferences.KIND, "name": "events.orcarec", "bytes": 16},
	], "same-basename project and external selections store only local metadata")

	# The active picker is the only way to approve an external path. A late
	# callback or an arbitrary drag cannot add it, even when the file exists.
	_view._remove_script_reference(1)
	picker = await _open_picker()
	if picker != null:
		_view._cancel_attachment_intake()
		picker.files_selected.emit(PackedStringArray([reference]))
	_expect(not _view._attach_files([reference]) and _view._draft_file_references.size() == 1,
		"stale picker callback and external drop are denied")

	var malformed := ProjectSettings.globalize_path("user://malformed.txt")
	file = FileAccess.open(malformed, FileAccess.WRITE)
	file.store_8(0)
	file.close()
	picker = await _open_picker()
	if picker != null:
		picker.files_selected.emit(PackedStringArray([reference, malformed]))
		_expect(_view._draft_file_references.size() == 1 and _view._draft_files.size() == 1 \
			and _view.intake_error == "Choose a nonempty UTF-8 text file up to 1 MiB.",
			"a malformed known format is not demoted to a reference and rejects the entire mixed batch")
	DirAccess.remove_absolute(malformed)
	picker = await _open_picker()
	if picker != null:
		picker.files_selected.emit(PackedStringArray([reference, _source]))
		_expect(_view._draft_file_references.size() == 1 and _view._draft_images.size() == 2 \
			and _view.intake_error == "This model does not support image input.",
			"an unsupported vision route still denies a mixed batch")
	var fifo := OS.get_environment("ORCA_PICKER_REFERENCE_FIFO")
	if not fifo.is_empty():
		picker = await _open_picker()
		if picker != null:
			picker.files_selected.emit(PackedStringArray([fifo]))
			_expect(_view._draft_file_references.size() == 1 and _view.intake_error == FileReferences.FILE_ERROR,
				"a FIFO is not a regular reference source")

	for path in ["res://addons/orca/private.orcarec", "res://.orca-update/private.orcarec",
			"res://.godot/private.orcarec", "res://tests/events.orcarec.uid", "res://tests/events.orcarec.import"]:
		var protected_drag := {"type": "files", "files": [path]}
		_expect(not _view._can_drop_image_data(Vector2.ZERO, protected_drag, _view.prompt_input) and not _view._attach_files([path]),
			"reserve protected and sidecar paths even before querying file existence: " + path)
	_expect(FileReferences.prepare(ProjectSettings.globalize_path(PROJECT_FILE)).has("error"),
		"an absolute path within the project must use project intake checks")
	_expect(not _view._attach_files(["res://tests"]) and _view.intake_error == FileReferences.FOLDER_ERROR,
		"a folder gets filename-discovery guidance with no files attached")
	var directory := DirAccess.open("res://tests")
	if OS.get_name() == "Linux":
		_expect(directory.create_link(reference, "linked.orcarec") == OK, "create disposable leaf symlink fixture")
		_expect(not _view._attach_files(["res://tests/linked.orcarec"]), "reference intake rejects a leaf symlink")
		directory.remove("linked.orcarec")
		_expect(directory.create_link(ProjectSettings.globalize_path("user://"), "linked-folder") == OK, "create disposable parent symlink fixture")
		_expect(not _view._attach_files(["res://tests/linked-folder/events.orcarec"]), "reference intake rejects a symlinked parent")
		directory.remove("linked-folder")
	_view._script_reference_tray._grid.get_child(1).get_child(1).pressed.emit()
	_expect(_view._draft_file_references.is_empty() and _view._draft_files.size() == 1,
		"the normal Remove button removes the reference without removing existing text")
	_view._draft_files.append({"name": "earlier.pdf", "kind": "pdf", "bytes": 8})
	_expect(_view._attach_files([PROJECT_FILE]) and _view.pdf_preparations == 0,
		"adding a local reference does not prepare a worker for an existing attachment")
	_view._remove_script_reference(2)
	_view._remove_script_reference(1)
	DirAccess.remove_absolute(PROJECT_FILE)
	DirAccess.remove_absolute(reference)


func _test_mislabeled_pdf_picker() -> void:
	const PDF_SOURCE := "%PDF-1.7\n% Printable PDF signature fixture\n"
	var disguised_pdf := ProjectSettings.globalize_path("user://renamed large PDF.txt")
	var file := FileAccess.open(disguised_pdf, FileAccess.WRITE)
	file.store_string("\uFEFF%PDF-1.7\n" + "% Printable PDF signature fixture\n".repeat(2500))
	file.close()
	var note := ProjectSettings.globalize_path("user://mixed selection control.md")
	var note_content := "Ordinary picker text"
	file = FileAccess.open(note, FileAccess.WRITE)
	file.store_string(note_content)
	file.close()
	var draft_files: Array = _view._draft_files.duplicate(true)
	var picker := await _open_picker()
	if picker != null:
		_view.intake_error = ""
		picker.files_selected.emit(PackedStringArray([note, disguised_pdf]))
		_expect(_view._image_picker == null and _view.intake_error.contains(".pdf"),
			"picker rejects a large .txt with a BOM and PDF signature with .pdf guidance")
		_expect(_view._draft_files == draft_files and _view._draft_file_references.is_empty() and _view.pdf_preparations == 0,
			"mixed picker rejection leaves the previous draft intact and starts no PDF worker")
		while _view._draft_files.size() > draft_files.size():
			_view._remove_script_reference(_view._draft_files.size() - 1)
	picker = await _open_picker()
	if picker != null:
		picker.files_selected.emit(PackedStringArray([note]))
		_expect(_view._draft_files == draft_files + [{"name": note.get_file(), "content": note_content}],
			"ordinary text from the rejected batch remains selectable on its own")
	var correctly_named := disguised_pdf.get_basename() + ".pdf"
	file = FileAccess.open(correctly_named, FileAccess.WRITE)
	file.store_string(PDF_SOURCE)
	file.close()
	picker = await _open_picker()
	if picker != null:
		picker.files_selected.emit(PackedStringArray([correctly_named]))
		var draft: Dictionary = _view._draft_files.back()
		_expect(_view.pdf_preparations == 1 and Manager.receipts([draft]) \
			== [{"name": correctly_named.get_file(), "kind": "pdf", "bytes": PDF_SOURCE.length()}],
			"a correctly named PDF uses the existing snapshot and PDF worker route")
		for profile: Dictionary in [{"provider": "orca_cloud", "hosted_text_attachments": true},
				{"provider": "local_openai", "base_url": "http://127.0.0.1:18473/v1", "model": "picker-fixture"}]:
			_expect(_view.agent_controller._submission_error([], [], [draft], profile) == Manager.PDF_PROFILE_ERROR,
				"the PDF picker does not enable submission on " + profile["provider"])
	DirAccess.remove_absolute(correctly_named)
	DirAccess.remove_absolute(note)
	DirAccess.remove_absolute(disguised_pdf)


func _test_x11_picker() -> void:
	# native_image_drop_test.py supplies a real XDND transfer for each opening.
	var note := _directory.path_join("design notes.md")
	var file := FileAccess.open(note, FileAccess.WRITE)
	file.store_string("Mixed transfer")
	file.close()
	for step in ["ready", "reject_ready"]:
		var picker := await _open_picker()
		if picker == null:
			return
		if DisplayServer.get_name() != "X11" or picker.is_embedded() or picker.get_window_id() == root.get_window_id():
			_expect(false, "fixture requires a standalone X11 file browser")
			return
		if step == "reject_ready":
			_view.capability = "unsupported"
		var handle := DisplayServer.window_get_native_handle(DisplayServer.WINDOW_HANDLE, picker.get_window_id())
		var ready := FileAccess.open(_directory.path_join(step + ".json"), FileAccess.WRITE)
		ready.store_string(JSON.stringify({"window": handle, "source": _source, "note": note}))
		ready.close()
		var deadline := Time.get_ticks_msec() + 12000
		while _view._image_picker != null and Time.get_ticks_msec() < deadline:
			await process_frame
		_expect(_view._image_picker == null and _view._draft_images.size() == 1 and Attachments.valid_record(_view._draft_images[0]), "standalone picker must accept exactly one valid image across both drops")
		_expect(_view._draft_files == [{"name": "design notes.md", "content": "Mixed transfer"}], "standalone picker must accept the document once and reject the second mixed drop as a unit")
	_expect(_view.intake_error.contains("does not support"), "capability loss must reject the second drop")


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
