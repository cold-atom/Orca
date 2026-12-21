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


func _test_x11_picker() -> void:
	# native_image_drop_test.py supplies a real XDND transfer for each opening.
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
		ready.store_string(JSON.stringify({"window": handle, "source": _source}))
		ready.close()
		var deadline := Time.get_ticks_msec() + 12000
		while _view._image_picker != null and Time.get_ticks_msec() < deadline:
			await process_frame
		_expect(_view._image_picker == null and _view._draft_images.size() == 1 and Attachments.valid_record(_view._draft_images[0]), "standalone picker must accept exactly one valid image across both drops")
	_expect(_view.intake_error.contains("does not support"), "capability loss must reject the second drop")


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
