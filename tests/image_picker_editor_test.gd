@tool
extends "res://tests/editor_test_case.gd"

const ChatScene = preload("res://addons/orca/scenes/chat_window.tscn")
const Attachments = preload("res://addons/orca/scripts/image_attachments.gd")

class FixtureChat extends "res://addons/orca/scripts/chat_window.gd":
	var capability := "supported"
	var intake_error := ""
	func _ready() -> void:
		_setup_image_attachments()
		_sync_send_availability()
	func _selected_image_capability() -> String:
		return capability
	func _show_image_intake_error(message: String) -> void:
		intake_error = message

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
