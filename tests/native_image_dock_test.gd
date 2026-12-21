@tool
extends "res://tests/editor_test_case.gd"

## Driven exclusively by native_image_drop_test.py in a disposable X11 editor.
const Config = preload("res://addons/orca/scripts/config.gd")
const Attachments = preload("res://addons/orca/scripts/image_attachments.gd")
const PROMPT := "Keep this draft"
var _directory := OS.get_environment("ORCA_IMAGE_DROP_TEST_DIR")
var _view
var _signals := 0
var _step := 0


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	if DisplayServer.get_name() != "X11" or _directory.is_empty() or not FileAccess.file_exists("res://addons/editor_fixture/plugin.cfg"):
		quit(2)
		return
	for frame in 60:
		await process_frame
	# Bare Xvfb has no window manager to honor the editor's maximize request.
	root.mode = Window.MODE_WINDOWED
	root.position = Vector2i(16, 16)
	root.size = Vector2i(1568, 968)
	await _settle()
	if root.files_dropped.get_connections().is_empty() or not Config.save_provider_config("openai", "synthetic", "gpt-4o", ""):
		quit(2)
		return
	# A passive counter, independent of both the draft and the disk evidence.
	root.files_dropped.connect(func(_files): _signals += 1)
	var plugin = _find_plugin(root)
	plugin._set_chat_window_open(true)
	_view = plugin.chat_window
	_view._sync_model_ui()
	_view.prompt_input.text = PROMPT
	await _settle()
	if _view.get_window() != root or _view._connection_overlay.visible or not _view._attachment_input_available() or _view._selected_image_capability() != "supported":
		push_error("Expected an active, unobstructed vision-enabled dock in the editor window")
		quit(2)
		return
	var outside := root.get_visible_rect().get_center()
	if _view.get_global_rect().has_point(outside):
		push_error("Control point must be outside Orca")
		quit(2)
		return
	await _drop("outside", outside, 0, true)
	await _drop("cancel", _center(_view.chat_scroll), 0)
	await _drop("empty", _center(_view.chat_scroll), 1)
	var message: RichTextLabel = _view._add_message("User", "Existing message", Color.WHITE, "user")
	await _settle()
	await _drop("message", _center(message), 1)
	await _drop("prompt", _center(_view.prompt_input), 1)
	await _drop("multiple", _center(_view.prompt_input), 2)
	await _drop("release_inside", _center(_view.prompt_input), 1, false, outside)
	await _drop("release_outside", outside, 0, true, _center(_view.prompt_input))
	await _drop("mixed", _center(_view.chat_scroll), 0)
	# A stock editor tries to decode every imported PNG. Only send intentionally
	# damaged data once we have a working way to consume rejected batches.
	if _signals == 0:
		await _drop("corrupt", _center(_view.prompt_input), 0)
	else:
		print("Skipping corrupt PNG: rejected batch reached the editor importer")
	await _drop("text_file", _center(_view.prompt_input), 0)
	_view._session_resumable = false
	_view._sync_composer_availability()
	await _drop("view_only", _center(_view.prompt_input), 0)
	_view._session_resumable = true
	_view._sync_composer_availability()
	Config.save_provider_config("deepseek", "synthetic", "deepseek-v4-pro", "")
	_view._sync_model_ui()
	if _view._selected_image_capability() != "unsupported":
		push_error("Expected a text-only profile")
	await _drop("text_model", _center(_view.chat_scroll), 0)
	Config.save_provider_config("openai", "synthetic", "gpt-4o", "")
	_view._sync_model_ui()
	var seed := _directory.path_join("drop empty 0.png")
	if not _view._attach_image_files(PackedStringArray([seed, seed, seed, seed])):
		push_error("Cannot fill the tray")
	await _settle()
	await _drop("full", _center(_view.prompt_input), 0)
	for action in ["new_session", "profile_change", "navigate"]:
		await _drop(action, _center(_view.prompt_input), 0)
	_view._on_settings_done()
	await _settle()
	await _drop("header", _center(_view.history_button), 0, true)
	_view.settings_button.pressed.emit()
	await _settle()
	await _drop("settings", _center(_view.settings_view), 0, true)
	_view._on_settings_done()
	_view.history_button.pressed.emit()
	await _settle()
	await _drop("history", _center(_view.history_view), 0, true)
	_view._on_history_done()
	await _settle()
	EditorInterface.set_plugin_enabled("orca", false)
	await _settle()
	if is_instance_valid(_view):
		push_error("Orca failed to unload")
		quit(2)
		return
	await _drop("unloaded", outside, 0, true)
	_write("ready", {"finished": true})
	print("native_image_dock_test: complete")
	quit()


func _find_plugin(node: Node) -> Node:
	if node.get_script() == preload("res://addons/orca/orca.gd"):
		return node
	for child in node.get_children():
		var plugin := _find_plugin(child)
		if plugin:
			return plugin
	return null


func _center(control: Control) -> Vector2:
	if not control.is_visible_in_tree() or not control.get_global_rect().has_area():
		push_error("Expected a visible drop target: " + control.name)
	return control.get_global_rect().get_center()


func _settle() -> void:
	var fs := EditorInterface.get_resource_filesystem()
	for frame in 6:
		await process_frame
	while fs.is_scanning() or fs.is_importing():
		await process_frame


func _write(stage: String, data: Dictionary) -> void:
	var path := _directory.path_join("%d-%s" % [_step, stage])
	var file := FileAccess.open(path + ".tmp", FileAccess.WRITE)
	file.store_string(JSON.stringify(data))
	file.close()
	if DirAccess.rename_absolute(path + ".tmp", path) != OK:
		push_error("Cannot publish fixture state")


func _screen(point: Vector2) -> Array:
	var pos := root.position + Vector2i(root.get_final_transform() * point)
	return [pos.x, pos.y]


func _drop(label: String, point: Vector2, expected: int, imports := false, move_to := Vector2.INF) -> void:
	var files := PackedStringArray()
	for i in range(2 if label == "mixed" else maxi(1, expected)):
		var image := Image.create(32, 32, false, Image.FORMAT_RGBA8)
		image.fill(Color.SKY_BLUE if i == 0 else Color.ORANGE)
		var path := _directory.path_join("drop %s %d.png" % [label, i])
		if label == "text_file" or (label == "mixed" and i == 1) or label == "corrupt":
			if label != "corrupt":
				path = path.get_basename() + ".txt"
			var file := FileAccess.open(path, FileAccess.WRITE)
			file.store_string("Synthetic plain text")
			file.close()
		elif image.save_png(path) != OK:
			push_error("Cannot create fixture image")
		files.append(path)
	if is_instance_valid(_view) and _view._image_picker != null:
		push_error("Dock transfer requires a closed picker")
	var initial: Array = _view._draft_images.duplicate(true) if is_instance_valid(_view) else []
	var change_view := label in ["new_session", "profile_change", "navigate"]
	_signals = 0
	_write("ready", {
		"label": label, "files": files, "expected": expected, "imports": imports,
		"window": DisplayServer.window_get_native_handle(DisplayServer.WINDOW_HANDLE, root.get_window_id()),
		"point": _screen(point), "move_to": _screen(move_to) if move_to != Vector2.INF else [],
		"change_view": change_view,
	})
	if change_view:
		while not FileAccess.file_exists(_directory.path_join("%d-released" % _step)):
			await process_frame
		match label:
			"new_session":
				var previous: String = _view._session.id
				_view._start_new_session()
				if previous == _view._session.id:
					push_error("Session did not change")
				_view.prompt_input.text = PROMPT
			"profile_change":
				Config.save_provider_config("openai", "synthetic", "gpt-4o-mini", "")
				_view._sync_model_ui()
			"navigate":
				_view.settings_button.pressed.emit()
		await _settle()
		_write("changed", {})
	while not FileAccess.file_exists(_directory.path_join("%d-delivered" % _step)):
		await process_frame
	await _settle()
	# A fast sequence of drops can share a directory modification timestamp.
	# Let a full scan catch up before the next transfer's disk snapshot.
	if _signals > 0:
		EditorInterface.get_resource_filesystem().scan()
		await _settle()
	var names := PackedStringArray()
	if is_instance_valid(_view):
		if _view._draft_images.slice(0, initial.size()) != initial:
			push_error("Drop replaced prior images")
		for record in _view._draft_images:
			if not Attachments.valid_record(record) or JSON.stringify(record).contains(_directory):
				push_error("Invalid or path-bearing draft image")
			names.append(record.name)
		if _view.prompt_input.text != PROMPT:
			push_error("Drop modified the prompt")
		# Exercise the real remove buttons between independent transfers.
		for index in names.size():
			var tray = _view._attachment_tray
			var remove: Button = tray._row.get_child(0).get_child(1)
			if not remove.is_visible_in_tree() or remove.disabled:
				push_error("Expected a removable thumbnail")
			remove.pressed.emit()
		if not _view._draft_images.is_empty():
			push_error("Removal left an attachment behind")
	_write("result", {"names": names.slice(initial.size()), "signals": _signals})
	while not FileAccess.file_exists(_directory.path_join("%d-checked" % _step)):
		await process_frame
	_step += 1
	await _settle()
