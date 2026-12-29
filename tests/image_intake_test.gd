extends SceneTree

const ChatScene = preload("res://addons/orca/scenes/chat_window.tscn")
const Attachments = preload("res://addons/orca/scripts/image_attachments.gd")
const APIClient = preload("res://addons/orca/scripts/api_client.gd")
const SessionStore = preload("res://addons/orca/scripts/session_store.gd")
const PDF_MARKER := "UNSHARED_PDF_PAYLOAD"

class FakeChat extends "res://addons/orca/scripts/chat_window.gd":
	var capability := "supported"
	var has_clipboard_image := false
	var clipboard_image: Image
	var clipboard_reads := 0
	var file_reads := 0
	var errors: Array[String] = []
	func _selected_image_capability() -> String:
		return capability
	func _clipboard_has_image() -> bool:
		return has_clipboard_image
	func _clipboard_image() -> Image:
		clipboard_reads += 1
		return clipboard_image
	func _show_image_intake_error(message: String) -> void:
		errors.append(message)
	func _prepare_image_file(path: String) -> Dictionary:
		file_reads += 1
		return super._prepare_image_file(path)

class FakeInput extends "res://addons/orca/scripts/composer_input.gd":
	var clipboard_text := ""
	func _clipboard_text() -> String:
		return clipboard_text

var _failures: Array[String] = []

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	get_root().size = Vector2i(300, 800)
	var editor_connections := get_root().files_dropped.get_connections()
	var view = ChatScene.instantiate()
	view.set_script(FakeChat)
	get_root().add_child(view)
	await process_frame
	view._setup_image_attachments()
	view._session = {"id": "session_intake_fixture", "events": []}
	for frame in range(4):
		await process_frame
	var image := Image.create(32, 24, false, Image.FORMAT_RGBA8)
	image.fill(Color.RED)
	view.clipboard_image = image
	view.has_clipboard_image = true
	view.prompt_input.text = "Keep my text"
	view.prompt_input.select_all()
	var input := FakeInput.new()
	get_root().add_child(input)
	input.image_paste_handler = view._try_paste_image
	input.text = "selected text"
	input.select_all()
	var conversation_rect: Rect2 = view.chat_scroll.get_global_rect()
	input.paste()
	_expect(view._draft_images.size() == 1 and view.clipboard_reads == 1, "explicit Paste must prepare clipboard pixels once")
	_expect(input.text == "selected text" and input.has_selection(), "image paste must preserve selected text and caret")
	_expect(view.prompt_input.text == "Keep my text", "image paste must preserve composer draft")
	input.menu_option(TextEdit.MENU_PASTE)
	_expect(view._draft_images.size() == 2 and view.clipboard_reads == 2, "native context-menu Paste must share image intake")
	view._remove_draft_image(1)
	view.has_clipboard_image = false
	input.clipboard_text = "pasted\r\ntext"
	input.paste()
	_expect(input.text == "pasted\ntext", "ordinary text Paste must replace selection and normalize newlines")
	input.undo()
	_expect(input.text == "selected text", "text paste must retain undo")
	view.has_clipboard_image = true
	view.capability = "unsupported"
	var count: int = view._draft_images.size()
	view._sync_model_ui()
	_expect(not view.image_button.disabled and not view._image_intake_error(1).is_empty(), "text-only models must keep the file picker but reject images")
	view._on_image_button_pressed()
	_expect(view._image_picker != null and view._image_picker.filters.size() == 5 and view._image_picker.filters[0].contains("*.md") \
		and view._image_picker.filters[1].begins_with("*.pdf") and view._image_picker.filters[2].begins_with("*.mp4") \
		and view._image_picker.filters[3].begins_with("*.wav") and view._image_picker.filters[4].begins_with("*.glb") \
		and view.image_button.tooltip_text.contains("does not support"), "text-only picker offers all non-image attachment formats")
	view._image_picker.canceled.emit()
	input.paste()
	_expect(view._draft_images.size() == count and view.clipboard_reads == 2 and not view.errors.is_empty(), "unsupported profile must reject image before clipboard decoding")
	view.capability = "supported"
	view._sync_model_ui()
	_expect(not view.image_button.disabled and view.image_icon_view.self_modulate.a == 1.0, "switching back to a vision model must restore the image action")
	_expect(view.image_button.tooltip_text.contains("FileSystem") and view.image_button.tooltip_text.contains("imports") and view.image_button.tooltip_text.contains("overwrite"), "tooltip must distinguish project images from desktop imports and warn about overwrites")
	view._session_resumable = false
	view.image_button.pressed.emit()
	_expect(view._image_picker == null, "view-only session must deny the picker even for a manually emitted action")
	input.paste()
	_expect(view.clipboard_reads == 2, "view-only session must reject image paste")
	view.has_clipboard_image = false
	view.capability = "unsupported"
	input.clipboard_text = "Text still works"
	input.select_all()
	input.paste()
	_expect(input.text == "Text still works", "text paste must remain available on text-only models")
	input.editable = false
	input.clipboard_text = "Blocked"
	input.paste()
	_expect(input.text == "Text still works", "read-only input must retain text")
	input.editable = true
	view.has_clipboard_image = true
	view.capability = "supported"
	view._session_resumable = true
	view._set_request_active(true)
	input.paste()
	_expect(view._draft_images.size() == 2, "busy turn should accept next-message image draft")
	view._set_request_active(false)
	view.clipboard_image = Image.new()
	input.paste()
	_expect(view._draft_images.size() == 2, "invalid clipboard image must preserve accepted draft")
	var path := "res://.orca_image_intake_%d.png" % Time.get_ticks_usec()
	_expect(image.save_png(path) == OK, "test image should save")
	var absolute := ProjectSettings.globalize_path(path)
	var data := {"type": "files", "files": PackedStringArray([path])}
	_expect(not view._can_drop_image_data(Vector2.ZERO, {"type": "files", "files": [absolute]}, view.prompt_input), "internal drag payloads cannot stand in for external file picker consent")
	_expect(view._can_drop_image_data(Vector2.ZERO, data, view.prompt_input), "image file payload should be accepted without decoding")
	_expect(view.file_reads == 0, "hover must never read image files")
	_expect(view._image_drop_cue.visible, "accepted internal drag should show temporary cue")
	view._drop_image_data(Vector2.ZERO, data, view.prompt_input)
	_expect(view._draft_images.size() == 3 and not view._image_drop_cue.visible, "drop must add to shared floating tray and clear cue")
	_expect(not view._can_drop_image_data(Vector2.ZERO, {"type": "files", "files": [absolute, "/invalid.pdf"]}, view.prompt_input), "mixed image/document drag must reject atomically")
	_expect(not view._can_drop_image_data(Vector2.ZERO, {"type": "resource", "resource": image}, view.prompt_input), "resource objects must not be loaded as file attachments")
	_expect(not view._can_drop_image_data(Vector2.ZERO, "ordinary dragged text", view.prompt_input), "text drags must stay on native TextEdit path")
	view._attach_files(PackedStringArray([absolute, absolute]), true)
	_expect(view._draft_images.size() == 3 and view.file_reads == 1, "count overflow must preserve prior draft before reading files")
	view._attach_files(PackedStringArray([absolute, "/invalid.pdf"]), true)
	_expect(view._draft_images.size() == 3 and view.file_reads == 1, "invalid selection must not partially add images or read files")
	view._drop_image_data(Vector2.ZERO, data, view.prompt_input)
	_expect(view._draft_images.size() == 4, "fourth image should fit")
	view.clipboard_image = image
	var reads: int = view.clipboard_reads
	input.paste()
	_expect(view._draft_images.size() == 4 and view.clipboard_reads == reads, "full tray must reject paste before decoding")
	view.image_button.pressed.emit()
	_expect(view._image_picker != null and view._image_picker.filters.size() == 5 and view._image_picker.filters[1].begins_with("*.pdf"),
		"full image tray still allows non-image attachments")
	view._image_picker.canceled.emit()
	view._remove_draft_image(3)
	view._can_drop_image_data(Vector2.ZERO, data, view.prompt_input)
	view._notification(Control.NOTIFICATION_DRAG_END)
	_expect(not view._image_drop_cue.visible, "cancelled drag must clear cue")
	await _test_picker(view, absolute)
	for frame in range(4):
		await process_frame
	_expect(view.chat_scroll.get_global_rect().is_equal_approx(conversation_rect), "paste/drop/cue must never reserve conversation space")
	await _test_drop_targets(view, data)
	_expect(get_root().files_dropped.get_connections() == editor_connections, "Orca must never add or remove main-editor desktop drop listeners")
	view.image_button.pressed.emit()
	var pending: FileDialog = view._image_picker
	_expect(pending != null, "teardown fixture should have an outstanding selection")
	view.queue_free()
	input.queue_free()
	DirAccess.remove_absolute(absolute)
	await process_frame
	_expect(not is_instance_valid(pending), "plugin teardown must dispose of the active picker")
	_expect(get_root().files_dropped.get_connections() == editor_connections, "teardown must preserve main editor listeners")
	if _failures.is_empty():
		print("image_intake_test: PASS")
		quit(0)
	else:
		for failure in _failures:
			printerr("image_intake_test: ", failure)
		quit(1)


func _test_picker(view, absolute: String) -> void:
	var selected := PackedStringArray([absolute])
	var reads: int = view.file_reads
	var draft: Array = view._draft_images.duplicate()
	view.image_button.pressed.emit()
	var first: FileDialog = view._image_picker
	_expect(first != null and first.visible and first.get_parent() == view, "one click opens the fallback browser directly in the chat's window")
	if first == null:
		return
	_expect(first.use_native_dialog and first.access == FileDialog.ACCESS_FILESYSTEM and first.file_mode == FileDialog.FILE_MODE_OPEN_FILES, "request the OS multi-file picker with filesystem access")
	_expect(first.filters.size() == 6 and first.filters[0].contains("*.gd") and first.filters[1].begins_with("*.pdf") \
		and first.filters[2].begins_with("*.mp4") and first.filters[3].begins_with("*.wav") \
		and first.filters[4].begins_with("*.glb") and first.filters[5].begins_with("*.png,*.jpg,*.jpeg,*.webp"),
		"vision picker advertises the same files plus still images")
	view.image_button.pressed.emit()
	_expect(view._image_picker == first and not view._can_drop_image_data(Vector2.ZERO, {"type": "files", "files": selected}, view.prompt_input), "a pending chooser blocks duplicate openings and competing drops")
	first.canceled.emit()
	_expect(view._image_picker == null and first.is_queued_for_deletion() and not first.visible and view._draft_images == draft, "cancel closes the browser and preserves the draft")
	view.image_button.pressed.emit()
	var current: FileDialog = view._image_picker
	first.files_selected.emit(selected)
	_expect(current != first and view._image_picker == current and view.file_reads == reads, "late selection after reopening the same session must not close or populate the new picker")
	view._session.id = "session_other"
	current.files_selected.emit(selected)
	view._session.id = "session_intake_fixture"
	_expect(view._image_picker == null and view.file_reads == reads, "a stale session must not read selected files")
	view.image_button.pressed.emit()
	current = view._image_picker
	view.capability = "unsupported"
	current.files_selected.emit(selected)
	_expect(view.file_reads == reads and view._draft_images == draft, "capability drift must reject before decoding")
	view.capability = "supported"
	view.image_button.pressed.emit()
	current = view._image_picker
	view._sync_model_ui()
	current.files_selected.emit(selected)
	_expect(view._image_picker == null and view.file_reads == reads, "switching between vision profiles invalidates the old picker")
	view.image_button.pressed.emit()
	current = view._image_picker
	view.main_content.hide()
	current.files_selected.emit(selected)
	view.image_button.pressed.emit()
	_expect(view._image_picker == null and not current.visible and view.file_reads == reads, "hidden Settings/History view must close the picker and ignore late selection")
	view.main_content.show()
	view.image_button.pressed.emit()
	view._image_picker.files_selected.emit(PackedStringArray([absolute, absolute]))
	_expect(view._draft_images == draft and view.file_reads == reads, "over-limit multi-selection must be rejected as a batch before reads")
	view._remove_draft_image(2)
	view._set_request_active(true)
	view.image_button.pressed.emit()
	current = view._image_picker
	# Godot hides its fallback before emitting files_selected. OS pickers never
	# mark the FileDialog visible.
	current.hide()
	current.files_selected.emit(PackedStringArray([absolute, absolute]))
	current.files_selected.emit(selected)
	_expect(view._image_picker == null and view._draft_images.size() == 4 and view.file_reads == reads + 2, "multi-selection during a turn attaches each image exactly once for the next message")
	_expect(view.prompt_input.text == "Keep my text" and view.prompt_input.has_selection(), "picker must preserve draft text and selection")
	_expect(Attachments.valid_record(view._draft_images.back()) and not JSON.stringify(view._draft_images).contains(absolute), "draft stores normalized pixels without source paths")
	view._set_request_active(false)
	await process_frame


func _test_drop_targets(view, data: Dictionary) -> void:
	view._draft_images.clear()
	view._refresh_attachment_tray()
	var drag_source := Control.new()
	drag_source.size = Vector2(10, 10)
	get_root().add_child(drag_source)
	for frame in 4:
		await process_frame
	var reads: int = view.file_reads
	var middle: Vector2 = view.chat_scroll.get_global_rect().get_center()
	await _hover(drag_source, data, middle)
	_expect(view._image_drop_cue.visible and view._image_drop_cue.get_global_rect().encloses(view.chat_scroll.get_global_rect()) and view._image_drop_cue.get_global_rect().encloses(view.composer.get_global_rect()), "hover should highlight the full conversation and prompt")
	_expect(not view._image_drop_cue.get_global_rect().intersects(view.header.get_global_rect()) and view.file_reads == reads, "hover must leave the header clear and read no files")
	get_root().gui_cancel_drag()
	_expect(not view._image_drop_target.visible and not view._image_drop_cue.visible, "cancellation must restore all chat controls")
	await _hover(drag_source, data, middle)
	view.capability = "unsupported"
	await _release(middle)
	_expect(view._draft_images.is_empty() and view.file_reads == reads, "profile changed after hover must deny drop")
	view.capability = "supported"
	await _hover(drag_source, data, middle)
	await _release(middle)
	_expect(view._draft_images.size() == 1 and view.file_reads == reads + 1, "a drop on empty conversation content must attach once")
	view.empty_state.hide()
	var card := Button.new()
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	view.chat_feed.add_child(card)
	for frame in 4:
		await process_frame
	var point := card.get_global_rect().get_center()
	await _hover(drag_source, {"type": "files_and_dirs", "files": data.files}, point)
	await _release(point)
	_expect(view._draft_images.size() == 2 and not view._image_drop_target.visible, "a nested clickable message card accepts images without keeping the drag surface")
	var header: Vector2 = view.history_button.get_global_rect().get_center()
	await _hover(drag_source, data, header)
	await _release(header)
	_expect(view._draft_images.size() == 2, "header actions are outside the chat target")
	await _hover(drag_source, data, middle)
	view.main_content.hide()
	await _release(middle)
	_expect(view._draft_images.size() == 2 and not view._image_drop_target.visible and not view._image_drop_cue.visible, "navigation during a drag clears both target and feedback")
	view.main_content.show()
	view._draft_images.clear()
	view._refresh_attachment_tray()
	var prompt: Vector2 = view.prompt_input.get_global_rect().get_center()
	await _hover(drag_source, data, prompt)
	await _release(prompt)
	_expect(view._draft_images.size() == 1 and view.prompt_input.text == "Keep my text", "real Control drag over TextEdit must attach without inserting paths")
	await _hover(drag_source, "dragged text", prompt)
	_expect(not view._image_drop_target.visible, "ordinary text drags should not activate the image target")
	await _release(prompt)
	_expect(view.prompt_input.text.contains("dragged text") and view._draft_images.size() == 1, "normal native text drag must still insert text without image intake")
	var absolute: String = data.files[0]
	view._attach_files(PackedStringArray([absolute, absolute + "missing.png"]))
	_expect(view._draft_images.size() == 1, "second-file decoding failure must not accept first prepared image")
	var note := "res://orca_drop_%d.txt" % Time.get_ticks_usec()
	var mixed := {"type": "files", "files": [absolute, note]}
	_expect(view._can_drop_image_data(Vector2.ZERO, mixed, view.prompt_input), "hover checks formats without opening a missing text file")
	var file := FileAccess.open(note, FileAccess.WRITE)
	file.store_string("First line\r\nSecond line mentions %PDF-")
	file.close()
	await _hover(drag_source, mixed, middle)
	await _release(middle)
	_expect(view._draft_images.size() == 2 and view._draft_files == [{"name": note, "content": "First line\nSecond line mentions %PDF-"}],
		"real mixed project drag attaches image and ordinary text containing a non-leading PDF marker")
	_expect(not view._attach_files([note, absolute + "missing.png"]) and view._draft_files.size() == 1 and view._draft_images.size() == 2, "late image failure must preserve the entire previous draft")
	_expect(not view._attach_files([absolute, note, "res://addons/orca/README.md"]) and view._draft_files.size() == 1 and view._draft_images.size() == 2, "protected file must reject the entire selection")
	var disguised_pdf := "res://orca_renamed_pdf_%d.txt" % Time.get_ticks_usec()
	file = FileAccess.open(disguised_pdf, FileAccess.WRITE)
	file.store_string("%PDF-1.7\n% " + PDF_MARKER)
	file.close()
	var draft_files: Array = view._draft_files.duplicate(true)
	var draft_images: Array = view._draft_images.duplicate(true)
	var errors: int = view.errors.size()
	await _hover(drag_source, {"type": "files", "files": [note, absolute, disguised_pdf]}, middle)
	_expect(view._image_drop_cue.visible and view.errors.size() == errors, "hover must leave PDF signature detection to the actual drop")
	await _release(middle)
	_expect(view.errors.size() == errors + 1 and view.errors.back().contains(".pdf"),
		"a PDF with a .txt extension must be rejected at project drop with .pdf guidance")
	_expect(view._draft_files == draft_files and view._draft_images == draft_images,
		"a misnamed PDF must reject the whole mixed drop and preserve the existing draft")
	_test_pdf_drop_disclosure(view._draft_files, disguised_pdf)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(disguised_pdf))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(note))
	drag_source.queue_free()


func _test_pdf_drop_disclosure(files: Array, disguised_pdf: String) -> void:
	var prompt := "Read the selected text"
	var user := {"role": "user", "content": prompt, "text_attachments": files}
	var profile := {"provider": "local_openai", "model": "intake-fixture"}
	var rendered := APIClient.build_request_body([user], [], profile, false, 0)
	var body: Dictionary = rendered.get("body", {})
	var wire := JSON.stringify(body)
	_expect(rendered.get("success", false) and not body.has("tools") and wire.contains("Second line mentions %PDF-")
		and not wire.contains(PDF_MARKER) and not wire.contains(disguised_pdf),
		"the Chat-only body includes the ordinary draft but no rejected PDF bytes or filename")

	var store := SessionStore.new("user://orca_intake_history_%d" % Time.get_ticks_usec())
	var session := store.create_session(0, profile["provider"], profile["model"])
	session["events"] = [{"type": "message", "kind": "user", "text": prompt, "text_attachments": files}]
	session["continuation"] = [user, {"role": "assistant", "content": "Read."}]
	var saved := store.save_session(session)
	_expect(saved.get("success", false), "the ordinary draft can be saved in History")
	if saved.get("success", false):
		var raw := FileAccess.get_file_as_string(store._session_path(session["id"]))
		_expect(raw.contains("Second line mentions %PDF-") and not raw.contains(PDF_MARKER) and not raw.contains(disguised_pdf),
			"saved History and continuation include ordinary text but no rejected PDF bytes or filename")
		store.delete_all_sessions()
		DirAccess.remove_absolute(store.storage_root().path_join("index.json"))
		DirAccess.remove_absolute(store.storage_root())


func _hover(source: Control, data, point: Vector2) -> void:
	var move := InputEventMouseMotion.new()
	move.position = point
	get_root().push_input(move)
	source.force_drag(data, null)
	get_root().push_input(move)
	await process_frame


func _release(point: Vector2) -> void:
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.position = point
	get_root().push_input(release)
	await process_frame

func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
