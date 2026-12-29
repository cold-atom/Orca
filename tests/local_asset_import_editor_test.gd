@tool
extends "res://tests/editor_test_case.gd"

const Chat = preload("res://addons/orca/scenes/chat_window.tscn")
const Config = preload("res://addons/orca/scripts/config.gd")
const Controller = preload("res://addons/orca/scripts/agent_controller.gd")
const Import = preload("res://addons/orca/scripts/local_asset_import.gd")
const ProjectFiles = preload("res://addons/orca/scripts/project_file_operation.gd")
const TextSave = preload("res://addons/orca/scripts/external_text_save.gd")
const References = preload("res://addons/orca/scripts/asset_reference_folders.gd")
const ReferencePanel = preload("res://addons/orca/scripts/asset_reference_panel.gd")
const Harness = preload("res://tests/startup_verification_editor_test.gd")
const Localization = preload("res://addons/orca/scripts/localization.gd")
const NativeHelper = preload("res://addons/orca/scripts/native_helper_service.gd")
const FOLDER := "res://assets/images/"
const SCENE := "res://asset_import_fixture.tscn"
var failures := PackedStringArray()
var view
var controller
var api: Harness.TestApi
var source_folder: String

class FixtureHelper extends NativeHelper:
	var path := ""
	func _ready() -> void: pass
	func executable() -> String: return path


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	while EditorInterface.get_resource_filesystem().is_scanning(): await process_frame
	DirAccess.make_dir_recursive_absolute(FOLDER)
	source_folder = Import.project_root().get_base_dir().path_join("Downloads with spaces")
	var image := Image.create(8, 8, false, Image.FORMAT_RGB8)
	image.fill(Color.CORNFLOWER_BLUE)
	_expect(image.save_jpg(source_folder.path_join("test.jpg")) == OK, "the Downloads JPEG fixture was written")
	_expect(image.save_png(source_folder.path_join("test.png")) == OK, "the PNG fixture was written")
	_expect(image.save_webp(source_folder.path_join("test.webp")) == OK, "the WebP fixture was written")
	var scene := FileAccess.open(SCENE, FileAccess.WRITE)
	scene.store_string('[gd_scene format=3]\n\n[node name="Root" type="Node2D"]\n\n[node name="Sprite" type="Sprite2D" parent="."]\n\n[node name="SharedSprite" type="Sprite2D" parent="."]\n')
	scene.close()
	var settings := EditorInterface.get_editor_settings()
	settings.set_setting(Config.SETTING_PROVIDER, "openai")
	settings.set_setting("orca/providers/openai/api_key", "synthetic-not-a-real-key")
	settings.set_setting("orca/providers/openai/model", "gpt-4o-mini")
	view = Chat.instantiate()
	root.add_child(view)
	controller = view.agent_controller
	(get_parent() as EditorPlugin).scene_saved.connect(controller.record_editor_scene_save)
	api = Harness.TestApi.new()
	controller.set_api_client_for_testing(api)
	view._on_new_session_pressed()
	_expect(not controller._asset_helper_executable().is_empty(), "the test uses the hash-verified, cached release-style helper")
	var jpeg := source_folder.path_join("test.jpg")

	controller.set_mode(Controller.AgentMode.PLAN)
	_pick_attachments([jpeg])
	_send("Please plan to import the attached image.")
	_expect(not _offered(), "Plan omits the import schema")
	_call("plan", {"destination": FOLDER})
	_expect(not view._change_cards.has("plan") and not FileAccess.file_exists(FOLDER + "test.jpg"), "a direct Plan call cannot open a review or write")
	_expect(_tool_result("plan").contains("Plan mode"), "Plan denial returns the matching tool result")
	await _finish_turn()

	controller.set_mode(Controller.AgentMode.BUILD)
	_expect(controller.set_project_auto_apply_enabled(true), "enable Auto apply for the independence check")
	_send(source_folder + "\nCan you bring test.jpg into our assets images folder, and use it on Sprite? Do not run the game.")
	_expect(_offered(), "Work offers the import schema to a tool-ready model")
	_call("jpeg", {"destination": FOLDER, "source_path": jpeg})
	var card = view._change_cards.get("jpeg")
	_expect(is_instance_valid(card) and card._proposal["source_path"] == jpeg, "the exact directory plus filename in the user turn match a one-click review")
	_expect(not FileAccess.file_exists(FOLDER + "test.jpg"), "Auto apply cannot run an import without the exact review")
	if is_instance_valid(card):
		for locale in Localization.LOCALES:
			Localization.select_language(locale)
			card.size.x = 220
			await process_frame
			_expect(card.get_combined_minimum_size().x <= 221, "review fits the narrow dock in " + locale)
		Localization.select_language("en")
		card._approve.pressed.emit()
	await _await_result("jpeg")
	_check_import("jpeg", jpeg, FOLDER + "test.jpg", "Texture2D")
	_call("sprite", {"scene_path": SCENE, "node_path": "./Sprite", "base_hash": FileAccess.get_sha256(SCENE),
		"texture_path": FOLDER + "test.jpg"}, "propose_sprite_texture_change")
	await _await_result("sprite")
	var packed := ResourceLoader.load(SCENE, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
	var instance := packed.instantiate()
	var sprite := instance.get_node("Sprite") as Sprite2D
	_expect(sprite.texture != null and sprite.texture.resource_path == FOLDER + "test.jpg", "a dependent scene edit can use the imported image in the same turn")
	instance.free()
	await _finish_turn()
	var pixels := PackedByteArray()
	pixels.resize(1024 * 1024 * 3)
	var random := RandomNumberGenerator.new()
	random.seed = 1130
	for index in pixels.size(): pixels[index] = random.randi() & 255
	var large := source_folder.path_join("large.png")
	_expect(Image.create_from_data(1024, 1024, false, Image.FORMAT_RGB8, pixels).save_png(large) == OK \
		and FileAccess.get_size(large) > 2 * 1024 * 1024, "source image exceeds the earlier 2 MiB limit")
	pixels.clear()
	await _test_live_sprite(large)
	await _test_external_save()
	view._start_new_session()
	await _test_attached_image_import()

	for fixture in [
		["png", "test.png", "Texture2D"], ["webp", "test.webp", "Texture2D"],
		["wav", "fixture.wav", "AudioStreamWAV"], ["ogg", "fixture.ogg", "AudioStreamOggVorbis"],
		["mp3", "fixture.mp3", "AudioStreamMP3"],
	]:
		var id: String = fixture[0]
		var source := source_folder.path_join(fixture[1])
		_send("Import the selected local asset.")
		_call(id, {"destination": FOLDER, "source_path": source})
		card = view._change_cards.get(id)
		_expect(is_instance_valid(card) and card._proposal.get("source_path") == "", "model-suggested path without current user provenance must require the picker")
		if is_instance_valid(card):
			card._approve.pressed.emit()
			_expect(view._asset_picker_change_id == id, "the native picker is bound to the exact pending call")
			view._asset_import_picker.hide()
			view._asset_import_picker.file_selected.emit(source)
			_expect(not controller._committing_edit and card._approve.visible and not card._approve.disabled and card._destination.text.contains(FOLDER + str(fixture[1])),
				"selecting one file for a folder must show the exact destination before Import")
			if not card._approve.disabled: card._approve.pressed.emit()
		await _await_result(id)
		_check_import(id, source, FOLDER + str(fixture[1]), fixture[2])
		_expect(not JSON.stringify(api.requests[-1]["messages"].filter(func(message): return message.get("role") == "tool")).contains(source), "the picker path is absent from tool results")
		var event: Dictionary = view._session["events"].filter(func(record): return record.get("type") == "change" and record.get("id") == id).back()
		_expect(event["filepath"] == FOLDER + str(fixture[1]) and not JSON.stringify(event).contains(source), "history retains only the project destination and outcome")
		await _finish_turn()

	_send("Import " + jpeg)
	_call("reject", {"destination": FOLDER + "reject.jpg", "source_path": jpeg})
	view._change_cards["reject"]._reject.pressed.emit()
	await _await_result("reject")
	_expect(_tool_result("reject").contains("rejected") and not FileAccess.file_exists(FOLDER + "reject.jpg"), "Reject leaves the project untouched")
	await _finish_turn()

	_send("Import " + jpeg)
	_call("conflict", {"destination": FOLDER + "conflict.jpg", "source_path": jpeg})
	image.fill(Color.GREEN)
	image.save_jpg(FOLDER + "conflict.jpg")
	var competing_hash := FileAccess.get_sha256(FOLDER + "conflict.jpg")
	view._change_cards["conflict"]._approve.pressed.emit()
	await _await_result("conflict")
	_expect(_tool_result("conflict").contains("already exist") and FileAccess.get_sha256(FOLDER + "conflict.jpg") == competing_hash, "a collision after review preserves existing bytes")
	await _finish_turn()

	var invalid_path := source_folder.path_join("invalid.jpg")
	var invalid := FileAccess.open(invalid_path, FileAccess.WRITE)
	invalid.store_string("This is not a JPEG.")
	invalid.close()
	_send("Import " + invalid_path)
	_call("invalid", {"destination": FOLDER, "source_path": invalid_path})
	view._change_cards["invalid"]._approve.pressed.emit()
	await _await_result("invalid")
	_expect(_tool_result("invalid").contains("format and size") and not FileAccess.file_exists(FOLDER + "invalid.jpg"), "invalid bytes never reach Godot's importer")
	await _finish_turn()

	var ignored_folder := "res://assets/ignored/"
	DirAccess.make_dir_recursive_absolute(ignored_folder)
	FileAccess.open(ignored_folder + ".gdignore", FileAccess.WRITE).close()
	_send("Import " + jpeg)
	_call("unverified", {"destination": ignored_folder, "source_path": jpeg})
	view._change_cards["unverified"]._approve.pressed.emit()
	await _await_result("unverified")
	_expect(_tool_result("unverified").contains("Copied; Godot import was not verified") and FileAccess.file_exists(ignored_folder + "test.jpg"),
		"an exact copy outside Godot's import scan is not reported as an import")
	await _finish_turn()
	_expect(not view._change_cards["unverified"]._reveal.visible,
		"L02: an unindexed copy must not offer FileSystem navigation")
	_check_import_history("unverified", "asset_copied", "import was not verified")
	await _test_asset_cleanup(jpeg)

	_send("Import a song")
	_call("stop", {"destination": FOLDER + "stopped.mp3"})
	view._change_cards["stop"]._approve.pressed.emit()
	var stale_picker: FileDialog = view._asset_import_picker
	stale_picker.hide()
	controller.cancel_current_request()
	_expect(not controller.is_busy() and not FileAccess.file_exists(FOLDER + "stopped.mp3"), "Stop invalidates a pending picker and ignores stale file selections")
	for event in view._session["events"]:
		if event.get("type") == "tool" and event.get("name") == Import.NAME:
			_expect(event["arguments"].is_empty(), "activity history omits all external path hints")
	view._start_new_session()
	_send("Import the new selection")
	_call("new_picker", {"destination": FOLDER + "new.mp3"})
	var new_card = view._change_cards.get("new_picker")
	_expect(is_instance_valid(new_card), "a new session opens an independent import review")
	if is_instance_valid(new_card):
		new_card._approve.pressed.emit()
		stale_picker.file_selected.emit(source_folder.path_join("fixture.mp3"))
		_expect(view._asset_picker_change_id == "new_picker" and not FileAccess.file_exists(FOLDER + "new.mp3"),
			"a delayed picker selection cannot approve a different review")
		new_card._reject.pressed.emit()
	await _finish_turn()
	await _test_reference_workflows()
	_test_stale_reference_settings()
	_expect(Import.destination_error("res://addons/ORCA/sprite.png") != "", "protected addon matching is case-insensitive")
	_expect(Import.destination_error("res://.godot/image.png") != "", "hidden project settings/cache paths are blocked")
	_expect(Import.destination_error("res://assets/../sprite.png") != "", "noncanonical project paths are blocked")
	_expect(Import.source_error(ProjectSettings.globalize_path("res://addons/orca/assets/image.png")) != "", "external intake cannot bypass protected project reads")
	for quote in ['"', "'", "`", "“", "‘"]:
		var closing: String = {"“": "”", "‘": "’"}.get(quote, quote)
		_expect(not Import._user_named_source("Import " + quote + jpeg + " revised.jpg" + closing, jpeg)
			and Import._user_named_source("Import " + quote + jpeg + closing + " please.", jpeg),
			"a quoted path must match the exact full name: " + quote)
	await _test_cjk_path_reviews(image)
	await _test_stop_after_commit()
	await _test_disable_during_native_transfer()
	view.queue_free()
	for frame in 4: await process_frame
	for failure in failures: print("FAIL: ", failure)
	print("local_asset_import_editor_test: " + ("PASS" if failures.is_empty() else "FAIL"))
	quit(0 if failures.is_empty() else 1)


func _test_attached_image_import() -> void:
	var project_folder := FOLDER.path_join("attached")
	var source := source_folder.path_join("attached panorama.jpg")
	var destination := project_folder.path_join(source.get_file())
	var image := Image.create(2560, 32, false, Image.FORMAT_RGB8)
	image.fill(Color.CORNFLOWER_BLUE)
	_expect(image.save_jpg(source) == OK, "write a JPEG large enough to resize in chat")
	var original_hash := FileAccess.get_sha256(source)
	_pick_attachments([source])
	_expect(view._draft_images.size() == 1 and view._draft_images[0]["resized"], "the paperclip attaches a resized preview")
	_send("Can you import this image to our assets folder, in the attached subfolder?")
	var ids: Array = controller._turn_image_sources.keys()
	var request := JSON.stringify(api.requests[-1]["messages"])
	_expect(ids.size() == 1 and request.contains(str(ids[0])) and request.contains(source.get_file())
		and not request.contains(source_folder) and not request.contains(original_hash),
		"the model gets the attachment identity and filename without the external path or hash")
	_call("attachment_folder", {"operation": "create_folder", "path": project_folder}, ProjectFiles.NAME)
	var folder_card = view._change_cards.get("attachment_folder")
	_expect(is_instance_valid(folder_card) and not DirAccess.dir_exists_absolute(project_folder), "creating the requested subfolder has its own review")
	if is_instance_valid(folder_card):
		folder_card._apply.pressed.emit()
	await _await_result("attachment_folder")
	_call("attachment_import", {"destination": project_folder + "/"})
	var card = view._change_cards.get("attachment_import")
	_expect(is_instance_valid(card) and card._source.text.contains(source) and card._destination.text.contains(destination)
		and card._approve.text == "Import" and view._asset_import_picker == null and not FileAccess.file_exists(destination),
		"an attachment goes straight to an exact From/To review before copying")
	if is_instance_valid(card):
		card._approve.pressed.emit()
	await _await_result("attachment_import")
	_check_import("attachment_import", source, destination, "Texture2D")
	_expect(FileAccess.get_sha256(source) == original_hash and FileAccess.get_sha256(destination) == original_hash,
		"the original full-quality JPEG is copied byte for byte and left in Downloads")
	_expect(not JSON.stringify(api.requests[-1]["messages"]).contains(source_folder)
		and not JSON.stringify(view.session_store.load_session(view._session["id"])).contains(source_folder),
		"the original attachment path stays out of follow-up requests and persisted History")
	await _finish_turn()
	_expect(controller._turn_image_sources.is_empty(), "a finished turn releases attachment sources")

	# Select the project copy with its absolute filename (the project root has a colon).
	_pick_attachments([ProjectSettings.globalize_path(destination)])
	_send("Import this image into the folder that already contains it.")
	var digest := FileAccess.get_sha256(destination + ".import")
	var before_count: int = view._session.get("changed_file_count", 0)
	_expect(JSON.stringify(api.requests[-1]["messages"]).contains(destination), "a project attachment exposes its exact res:// path")
	_call("attachment_already_there", {"destination": destination, "source_path": destination})
	await _await_result("attachment_already_there")
	_expect(not view._change_cards.has("attachment_already_there") and _tool_result("attachment_already_there").contains("Already at the requested destination: " + destination)
		and FileAccess.get_sha256(destination + ".import") == digest and view._session.get("changed_file_count", 0) == before_count,
		"same-file import needs no review, copy or Godot metadata change")
	var activity = view._tool_cards.get("attachment_already_there")
	_expect(is_instance_valid(activity) and activity._validation_note.visible and activity._validation_note.text.contains(destination),
		"the no-copy outcome shows the existing asset path in the chat")
	_check_import_history("attachment_already_there", "no_changes", "Already at the requested destination")
	await _finish_turn()
	await _test_attached_project_image(destination, project_folder)
	await _test_attached_image_batch(destination, project_folder)
	await _test_stale_attachment(source, project_folder, image, original_hash)


func _test_stale_attachment(source: String, folder: String, image: Image, original_hash: String) -> void:
	_pick_attachments([source])
	_send("Import the attached file as stale.jpg.")
	var stale_id: String = controller._turn_image_sources.keys()[0]
	var stale_target := folder.path_join("stale.jpg")
	_call("attachment_stale", {"destination": stale_target, "source_path": stale_id})
	var card = view._change_cards.get("attachment_stale")
	image.fill(Color.FIREBRICK)
	image.save_jpg(source)
	_expect(is_instance_valid(card) and FileAccess.get_sha256(source) != original_hash, "the attached file changed after review")
	if is_instance_valid(card):
		card._approve.pressed.emit()
	await _await_result("attachment_stale")
	_expect(_tool_result("attachment_stale").contains(Import.ATTACHED_IMAGE_CHANGED) and not FileAccess.file_exists(stale_target),
		"changed original bytes cannot be imported through an earlier attachment")
	api.complete({"content": "Import skipped for " + stale_id + "."})
	await process_frame
	_expect(not JSON.stringify(view.session_store.load_session(view._session["id"])).contains(stale_id),
		"an identity echoed by the model does not persist in History")
	_send("Try that old attachment again.")
	_expect(not JSON.stringify(api.requests[-1]["messages"]).contains(stale_id),
		"settled tool pairs no longer expose the old identity on later requests")
	_call("attachment_expired", {"destination": stale_target, "source_path": stale_id})
	await _await_result("attachment_expired")
	_expect(_tool_result("attachment_expired").contains("No matching file-backed image") and not view._change_cards.has("attachment_expired"),
		"a historical image identity cannot open a review or fall back to the picker")
	await _finish_turn()
	_pick_attachments([source])
	_send("Import the attached image pending my approval.")
	_call("attachment_stop", {"destination": stale_target})
	_expect(view._change_cards.has("attachment_stop"), "a fresh attachment opens a reviewed import")
	controller.cancel_current_request()
	_expect(controller._turn_image_sources.is_empty() and not FileAccess.file_exists(stale_target),
		"Stop retires the attachment without publishing it")


func _test_attached_project_image(source: String, folder: String) -> void:
	var copy_path := folder.path_join("project image.jpg")
	_expect(view._attach_files([source]), "a Godot FileSystem image drop retains project identity")
	_send("Copy the attached project image with a different name.")
	_call("attachment_duplicate", {"destination": copy_path})
	var card = view._change_cards.get("attachment_duplicate")
	_expect(is_instance_valid(card) and card._paths.text.contains(source) and card._paths.text.contains(copy_path),
		"an attached project image is copied through the reviewed project file operation")
	if is_instance_valid(card):
		card._apply.pressed.emit()
	await _await_result("attachment_duplicate")
	await _finish_turn()
	var hash := FileAccess.get_sha256(source)
	await _wait_for_texture(copy_path, hash)
	var uid := ResourceLoader.get_resource_uid(copy_path)
	_expect(FileAccess.get_sha256(copy_path) == hash and uid != -1 and uid != ResourceLoader.get_resource_uid(source),
		"the project copy retains the source bytes and has its own Godot UID")

	var consumer := folder.path_join("consumer.tscn")
	var saved := '[gd_scene format=3]\n\n[ext_resource type="Texture2D" path="%s" id="1"]\n\n[node name="Art" type="Sprite2D"]\ntexture = ExtResource("1")\n' % copy_path
	FileAccess.open(consumer, FileAccess.WRITE).store_string(saved)
	_expect(view._attach_files([copy_path]), "attach the project copy to move it")
	_send("Move the attached project image into the main assets images folder.")
	var move_target := FOLDER.path_join(copy_path.get_file())
	_call("attachment_move", {"operation": "move", "path": copy_path, "destination": move_target}, ProjectFiles.NAME)
	card = view._change_cards.get("attachment_move")
	_expect(is_instance_valid(card) and FileAccess.get_file_as_string(consumer) == saved, "moving the project image waits for review before changing saved references")
	if is_instance_valid(card):
		card._apply.pressed.emit()
	await _await_result("attachment_move")
	await _finish_turn()
	await _wait_for_texture(move_target, hash)
	_expect(not FileAccess.file_exists(copy_path) and FileAccess.get_sha256(move_target) == hash
		and ResourceLoader.get_resource_uid(move_target) == uid and FileAccess.get_file_as_string(consumer) == saved.replace(copy_path, move_target),
		"the move preserves exact bytes, UID and the dependent scene reference")


func _test_attached_image_batch(project_image: String, folder: String) -> void:
	var first := source_folder.path_join("attachment A.png")
	var second := source_folder.path_join("attachment B.png")
	var removed := source_folder.path_join("attachment removed.png")
	for path in [first, second, removed]:
		_expect(DirAccess.copy_absolute(source_folder.path_join("test.png"), path) == OK, "write a batch source with identical preview pixels")
	_pick_attachments([first, removed, ProjectSettings.globalize_path(project_image), second])
	view._remove_draft_image(1)
	_send("Import all three attached images into the same folder.")
	_call("attachment_ambiguous", {"destination": folder + "/"})
	await _await_result("attachment_ambiguous")
	_expect(not view._change_cards.has("attachment_ambiguous") and _tool_result("attachment_ambiguous").contains("Use a listed attachment:// image ID"),
		"an unspecified source cannot guess among multiple images or open a redundant picker")
	_call("attachment_batch", {"destination": folder + "/", "source_path": Import.ALL_ATTACHED_IMAGES})
	var card = view._change_cards.get("attachment_batch")
	_expect(is_instance_valid(card) and card._proposal.get("asset_selection", []).size() == 2 \
		and card._source.text.contains(first) and card._source.text.contains(second)
		and not card._source.text.contains(removed) and card._detail.text.contains(project_image),
		"the batch lists only the retained originals to copy and shows the project image already there")
	if is_instance_valid(card):
		card._approve.pressed.emit()
	await _await_result("attachment_batch")
	for path in [first, second]:
		_check_import("attachment_batch", path, folder.path_join(path.get_file()), "Texture2D")
	_expect(_tool_result("attachment_batch").contains("Already at the requested destination: " + project_image)
		and not FileAccess.file_exists(folder.path_join(removed.get_file())), "the receipt distinguishes existing assets and copies; removed drafts stay excluded")
	await _finish_turn()


func _pick_attachments(paths: PackedStringArray) -> void:
	view.image_button.pressed.emit()
	var picker: FileDialog = view._image_picker
	_expect(is_instance_valid(picker), "open the composer attachment picker")
	if is_instance_valid(picker):
		picker.hide()
		picker.files_selected.emit(paths)
	_expect(view._draft_images.size() == paths.size(), "the composer accepted all selected images")


func _wait_for_texture(path: String, hash: String) -> void:
	var filesystem := EditorInterface.get_resource_filesystem()
	var deadline := Time.get_ticks_msec() + 5000
	while Time.get_ticks_msec() < deadline:
		if not filesystem.is_scanning() and not filesystem.is_importing() \
				and Import._verified_import(path, hash, FileAccess.get_size(path)):
			return
		await process_frame
	_expect(false, "Godot imported " + path)


func _test_asset_cleanup(source: String) -> void:
	var helper := FixtureHelper.new()
	helper.path = source_folder.path_join(".text_save_helper_fixture")
	root.add_child(helper)
	var original = controller.account_service.native_helper
	controller.account_service.native_helper = helper
	var destination := FOLDER + "asset-cleanup.jpg"
	OS.set_environment("ORCA_TEST_ASSET_CLEANUP", "1")
	_send("Import " + source)
	_call("asset_cleanup", {"destination": destination, "source_path": source})
	view._change_cards["asset_cleanup"]._approve.pressed.emit()
	await _await_result("asset_cleanup")
	OS.unset_environment("ORCA_TEST_ASSET_CLEANUP")
	controller.account_service.native_helper = original
	helper.queue_free()
	_check_import("asset_cleanup", source, destination, "Texture2D")
	_expect(_tool_result("asset_cleanup").contains("staging file needs cleanup"), "the confirmed import retains its cleanup qualification")
	await _finish_turn()
	_check_import_history("asset_cleanup", "applied_recovery", "cleanup")


func _test_cjk_path_reviews(image: Image) -> void:
	var asset := source_folder.path_join("场景图.png")
	_expect(image.save_png(asset) == OK, "save the named PNG fixture")
	var note := source_folder.path_join("笔记.md")
	for quotes: String in ["“”", "‘’", '""', "``"]:
		for entry in [[asset, Import._user_named_source], [note, TextSave._user_named_destination]]:
			var path: String = entry[0]
			var matches: Callable = entry[1]
			var prefix := "请使用" + quotes[0] + path
			_expect(matches.call(prefix + quotes[1] + "。", path), "L03: match a complete CJK-quoted path: " + quotes)
			_expect(not matches.call(prefix + ".old" + quotes[1] + "。", path)
				and not matches.call(prefix + quotes[1] + ".old", path)
				and not matches.call(prefix + quotes[1] + "备份" + quotes[1] + "。", path),
				"a quoted path cannot authorize a shorter prefix: " + quotes)
	_send("请导入“" + asset + "”。")
	_call("cjk_asset", {"destination": FOLDER + "cjk.png", "source_path": asset})
	var card = view._change_cards["cjk_asset"]
	_expect(card._proposal["source_path"] == asset and not FileAccess.file_exists(FOLDER + "cjk.png"),
		"L03: the real import card preselects the exact source and still waits for approval")
	card._reject.pressed.emit()
	await _finish_turn()
	_send("请保存到“" + note + "”。")
	_call("cjk_note", {"destination": note, "text": "笔记"}, TextSave.NAME)
	card = view._change_cards["cjk_note"]
	_expect(card._save.visible and card._destination.text.contains(note) and not FileAccess.file_exists(note),
		"L03: the real Save As review shows the quoted destination and still waits for approval")
	card._cancel.pressed.emit()
	await _finish_turn()


func _test_live_sprite(source: String) -> void:
	EditorInterface.open_scene_from_path(SCENE)
	for frame in 4: await process_frame
	var scene := EditorInterface.get_edited_scene_root() as Node2D
	_expect(is_instance_valid(scene) and scene.scene_file_path == SCENE, "the import fixture is the current scene")
	if scene == null: return
	var sprite := scene.get_node("Sprite") as Sprite2D
	EditorInterface.get_selection().clear()
	EditorInterface.get_selection().add_node(sprite)
	EditorInterface.edit_node(sprite)
	await process_frame
	var previous := sprite.texture
	var manager := EditorInterface.get_editor_undo_redo()
	manager.create_action("Earlier user move", UndoRedo.MERGE_DISABLE, scene)
	manager.add_do_property(scene, "position", Vector2(23, 17))
	manager.add_undo_property(scene, "position", scene.position)
	manager.commit_action()
	var original := FileAccess.get_sha256(SCENE)
	var imported := FOLDER + "live.png"
	var arguments := {"scene_path": SCENE, "node_path": "./Sprite", "base_hash": original, "texture_path": imported}
	_send("Import " + source + " and use it on the Sprite in my open scene. Do not run the game.")
	_call("live_import", {"destination": imported, "source_path": source})
	view._change_cards["live_import"]._approve.pressed.emit()
	await _await_result("live_import")
	_check_import("live_import", source, imported, "Texture2D")
	var shared := scene.get_node("SharedSprite") as Sprite2D
	var shared_texture := ResourceLoader.load(imported, "Texture2D") as Texture2D
	manager.create_action("Share the imported texture", UndoRedo.MERGE_DISABLE, scene)
	manager.add_do_property(shared, "texture", shared_texture)
	manager.add_undo_property(shared, "texture", null)
	manager.commit_action()
	_call("stale_sprite", arguments, "propose_sprite_texture_change")
	var review = view._change_cards.get("stale_sprite")
	_expect(is_instance_valid(review), "the current sprite opens an exact review")
	if not is_instance_valid(review): return
	manager.create_action("Intervening Undo branch", UndoRedo.MERGE_DISABLE, scene)
	manager.add_do_property(scene, "rotation", 1.0)
	manager.add_undo_property(scene, "rotation", scene.rotation)
	manager.commit_action()
	var history := manager.get_history_undo_redo(manager.get_object_history_id(scene))
	history.undo()
	review._apply_button.pressed.emit()
	await _await_result("stale_sprite")
	_expect(_tool_result("stale_sprite").contains("Undo history changed") and sprite.texture == previous and history.has_redo(), "stale review cannot overwrite an intervening Undo branch")
	_call("live_sprite", arguments, "propose_sprite_texture_change")
	var card = view._change_cards.get("live_sprite")
	_expect(is_instance_valid(card) and card._apply_button.visible and sprite.texture == previous, "live texture assignment requires review even under project Auto apply: " + _tool_result("live_sprite"))
	if is_instance_valid(card): card._apply_button.pressed.emit()
	await _await_result("live_sprite")
	_expect(sprite.texture != null and sprite.texture.resource_path == imported and FileAccess.get_sha256(SCENE) == original, "assignment changes the live sprite and does not save")
	var transaction = controller._proposals.get("live_sprite", {}).get("_editor_transaction")
	_expect(transaction != null and transaction._before_value == null and transaction._after_value == null,
		"only the scene and native Undo retain the live texture after Apply")
	_expect(history.has_undo() and history.undo() and sprite.texture == previous and scene.position == Vector2(23, 17), "native Undo restores the exact old texture and keeps the earlier unsaved move")
	_expect(history.has_redo() and history.redo() and sprite.texture != null and sprite.texture.resource_path == imported, "native Redo reapplies the imported texture")
	_call("sprite_noop", arguments, "propose_sprite_texture_change")
	await _await_result("sprite_noop")
	_expect(_tool_result("sprite_noop").contains("No changes") and not view._change_cards.has("sprite_noop"), "assigning the same verified imported texture does not add an Undo action")
	await _finish_turn()

	var old_texture := sprite.texture
	var old_size := old_texture.get_size()
	var prior_count := history.get_history_count()
	var prior_version := history.get_version()
	var requests := api.requests.size()
	var filesystem := EditorInterface.get_resource_filesystem()
	filesystem.reimport_files(PackedStringArray([imported]))
	for frame in 8: await process_frame
	var refresh: Button = card.find_child("ReviewTextureRefresh", true, false)
	_expect(refresh == null or not refresh.visible, "an identical reimport does not make the assigned texture stale")
	var image := Image.create(8, 8, false, Image.FORMAT_RGB8)
	image.fill(Color.GOLD)
	_expect(image.save_png(imported) == OK, "changed pixels were saved to the same source path")
	filesystem.reimport_files(PackedStringArray([imported]))
	for frame in 12: await process_frame
	_expect(shared.texture == shared_texture and shared.texture.get_size() == Vector2(8, 8)
		and sprite.texture == old_texture and sprite.texture.get_size() == old_size and old_size != Vector2(8, 8),
		"the shared import updates while the separately assigned texture retains its earlier pixels")
	_expect(history.get_history_count() == prior_count and history.get_version() == prior_version,
		"reimport creates no new Orca Undo action")
	_expect(refresh != null and refresh.visible and not refresh.disabled,
		"L09: the original card visibly offers a reviewed refresh after the import changes")
	var refresh_id := "sprite_reimport"
	if refresh != null and refresh.visible:
		refresh_id = await _test_reviewed_refresh(refresh, sprite, shared, history, imported, original, prior_count, requests)
	else:
		# Keep the downstream save control usable against the pre-fix addon.
		_send("Review a refresh of the same image. Do not run the game.")
		_call("sprite_reimport", arguments, "propose_sprite_texture_change")
		review = view._change_cards.get("sprite_reimport")
		if is_instance_valid(review): review._apply_button.pressed.emit()
		await _await_result("sprite_reimport")
		await _finish_turn()
	_expect(sprite.texture != null and sprite.texture != old_texture and sprite.texture.resource_path == imported, "refresh assigns the new native texture")

	manager.create_action("Unrelated edit after assignment", UndoRedo.MERGE_DISABLE, scene)
	manager.add_do_property(scene, "rotation", 0.5)
	manager.add_undo_property(scene, "rotation", scene.rotation)
	manager.commit_action()
	var note := source_folder.path_join("while-saving.md")
	_send("Save a note outside the project to `" + note + "`.")
	_call("text_concurrent", {"text": "Receipt fixture.", "destination": note}, TextSave.NAME)
	var save_card = view._change_cards.get("text_concurrent")
	_expect(is_instance_valid(save_card) and save_card._save.visible, "the external save is ready for review")
	if not is_instance_valid(save_card):
		await _finish_turn()
		return
	save_card._save.pressed.emit()
	_expect(controller._committing_edit, "the scene save occurs while the external helper is active")
	EditorInterface.save_scene_as(SCENE, false)
	await _await_result("text_concurrent")
	await _finish_turn()
	var deadline := Time.get_ticks_msec() + 2000
	while controller._proposals.get(refresh_id, {}).get("status") != "saved_editor" and Time.get_ticks_msec() < deadline:
		await process_frame
	var saved := FileAccess.get_file_as_string(SCENE)
	_expect(saved.contains(imported) and not saved.contains(".godot/imported/"), "normal saving serializes the project image reference")
	var refreshed: Dictionary = controller._proposals.get(refresh_id, {})
	_expect(refreshed.get("status") == "saved_editor", "the save receipt survives unrelated Undo and concurrent helper I/O")
	if refreshed.has("_editor_transaction"):
		transaction = refreshed["_editor_transaction"]
		_expect(transaction.matches_saved_startup(saved, controller._editor_save_receipts.get(SCENE, {})), "the exact saved reference can bind startup evidence")
		_expect(not transaction._history_matches(), "saved reference evidence does not restore Revert eligibility")
	EditorInterface.reload_scene_from_path(SCENE)
	for frame in 4: await process_frame
	var reopened := EditorInterface.get_edited_scene_root() as Node2D
	var reopened_sprite := reopened.get_node("Sprite") as Sprite2D
	_expect(reopened.scene_file_path == SCENE and reopened.position == Vector2(23, 17) and reopened.rotation == 0.5 and reopened_sprite.texture != null
		and reopened_sprite.texture.resource_path == imported, "reopening the saved scene resolves the imported texture and preserves the earlier move")


func _test_reviewed_refresh(button: Button, sprite: Sprite2D, shared: Sprite2D, history: UndoRedo,
		path: String, scene_hash: String, prior_count: int, requests: int) -> String:
	var old := sprite.texture
	var shared_texture := shared.texture
	var card_count: int = view._change_cards.size()
	controller.set_mode(Controller.AgentMode.PLAN)
	_expect(button.disabled, "the refresh control is disabled in Plan")
	button.pressed.emit()
	_expect(view._change_cards.size() == card_count and history.get_history_count() == prior_count
		and sprite.texture == old, "direct Plan activation cannot open a review or change the scene")
	controller.set_mode(Controller.AgentMode.BUILD)
	_expect(controller.set_project_auto_apply_enabled(true), "enable project Auto apply independently of the local refresh review")
	button.pressed.emit()
	var review = view._change_cards.values().back()
	_expect(review.has_method("set_status") and review._apply_button.visible and review._title_label.text.contains("Refresh")
		and sprite.texture == old and api.requests.size() == requests,
		"one user click opens an explicit local refresh review without provider inference or texture changes")
	if not review._apply_button.visible: return ""
	review._reject_button.pressed.emit()
	_expect(controller._pending_texture_refresh.is_empty() and history.get_history_count() == prior_count and sprite.texture == old,
		"Reject leaves the original action and stale texture intact")
	button.pressed.emit()
	review = view._change_cards.values().back()
	controller.set_mode(Controller.AgentMode.PLAN)
	controller.set_mode(Controller.AgentMode.BUILD)
	review._apply_button.pressed.emit()
	_expect(controller._pending_texture_refresh.is_empty() and history.get_history_count() == prior_count and sprite.texture == old,
		"a mode change discards the review and its old Apply cannot commit")
	button.pressed.emit()
	review = view._change_cards.values().back()
	var image := Image.create(9, 9, false, Image.FORMAT_RGB8)
	image.fill(Color.TOMATO)
	_expect(image.save_png(path) == OK, "change import evidence during the review")
	EditorInterface.get_resource_filesystem().reimport_files(PackedStringArray([path]))
	for frame in 8: await process_frame
	review._apply_button.pressed.emit()
	_expect(review._proposal.get("status") == "failed" and history.get_history_count() == prior_count and sprite.texture == old,
		"a second reimport invalidates the exact pending refresh")
	button.pressed.emit()
	review = view._change_cards.values().back()
	review._apply_button.pressed.emit()
	for frame in 12: await process_frame
	var updated := sprite.texture
	_expect(updated != null and updated != old and updated.get_size() == Vector2(9, 9) and shared.texture == shared_texture
		and shared.texture.get_size() == Vector2(9, 9) and FileAccess.get_sha256(SCENE) == scene_hash
		and history.get_history_count() == prior_count + 1 and not button.visible,
		"Apply makes one native action for the current sprite, without saving or replacing the shared resource")
	_expect(history.undo() and sprite.texture == old and shared.texture == shared_texture,
		"Godot Undo restores the exact earlier local texture without touching the shared resource")
	_expect(history.redo() and sprite.texture == updated and shared.texture == shared_texture,
		"Godot Redo restores the refreshed texture without branching the previous history")
	_expect(api.requests.size() == requests, "the refresh workflow makes no provider requests")
	return review._proposal["id"]


func _test_external_save() -> void:
	var notes_folder := source_folder.path_join("Music: 2025")
	DirAccess.make_dir_absolute(notes_folder)
	var target := notes_folder.path_join(".handover")
	var text := "# Handover\r\n\tCafé 木 — unchanged bytes.\n".repeat(190)
	controller.set_mode(Controller.AgentMode.PLAN)
	_send("Plan a note at " + target)
	_expect(not _offered(TextSave.NAME), "Plan omits external text saving")
	_call("text_plan", {"text": "note", "destination": target}, TextSave.NAME)
	_expect(_tool_result("text_plan").contains("Plan mode") and not FileAccess.file_exists(target), "direct Plan dispatch cannot create a review or write")
	await _finish_turn()

	controller.set_mode(Controller.AgentMode.BUILD)
	_expect(controller.set_project_auto_apply_enabled(true), "project Auto apply is enabled during external-save review")
	var home := OS.get_environment("HOME")
	var hint := "~/" + target.get_file()
	_send("Write the handover and save it to `" + hint + "`.")
	_expect(_offered(TextSave.NAME), "Work offers external saving with the matching native helper")
	OS.set_environment("HOME", notes_folder)
	_call("text_exact", {"text": text, "destination": hint}, TextSave.NAME)
	OS.set_environment("HOME", home)
	var card = view._change_cards.get("text_exact")
	_expect(is_instance_valid(card), "the exact path opens an external text review")
	if not is_instance_valid(card): return
	_expect(card._save.visible and card._destination.text.contains(target) and card._preview.text.contains("Handover\\r\n")
		and not FileAccess.file_exists(target), "the card shows the resolved dotfile and contents; Auto apply cannot save it")
	for locale in Localization.LOCALES:
		Localization.select_language(locale)
		await process_frame
		_expect(card.get_combined_minimum_size().x <= 221, "the save review fits a narrow dock in " + locale)
	Localization.select_language("en")
	card._save.pressed.emit()
	await _await_result("text_exact")
	_expect(FileAccess.get_file_as_bytes(target) == text.to_utf8_buffer() and _tool_result("text_exact").contains("Saved"),
		"the helper publishes exact multi-chunk UTF-8 and mixed line endings")
	_expect(not controller._proposals.has("text_exact"), "a completed save has no retained edit or revert authority")
	_expect(not controller._work_had_project_action, "a standalone external save cannot trigger the extra project-edit completion request")
	await _finish_turn()

	var picked := source_folder.path_join("chosen note.md")
	var prefix := source_folder.path_join("chosen")
	_send('Save a note outside the project to "' + picked + '".')
	_call("text_picked", {"text": "picker-only payload", "destination": prefix}, TextSave.NAME)
	card = view._change_cards["text_picked"]
	_expect(not card._save.visible, "a prefix of the user's quoted path cannot prefill the review")
	_expect(TextSave.prepare("exact", {"text": "note", "destination": picked}, 'Save to "' + picked + '".').get("destination_path") == picked,
		"the complete quoted path with spaces can prefill the review")
	card._choose.pressed.emit()
	var picker: FileDialog = view._external_text_picker
	_expect(picker.use_native_dialog and picker.file_mode == FileDialog.FILE_MODE_SAVE_FILE, "the picker uses native Save As when available")
	picker.canceled.emit()
	_expect(view._external_text_picker == null and not card._save.visible, "cancelling the picker leaves the review unapproved")
	card._choose.pressed.emit()
	view._external_text_picker.file_selected.emit(picked)
	_expect(card._save.visible and card._destination.text.contains(picked) and not FileAccess.file_exists(picked), "picker selection updates review without writing")
	card._save.pressed.emit()
	await _await_result("text_picked")
	var receipt := _tool_result("text_picked")
	_expect(FileAccess.get_file_as_string(picked) == "picker-only payload" and not receipt.contains(picked) and not receipt.contains("picker-only"), "result confirms saving without disclosing picker path or text")
	for event in view._session["events"]:
		if event.get("id") == "text_picked":
			_expect(not JSON.stringify(event).contains(picked) and not JSON.stringify(event).contains("picker-only"), "external save events exclude private picker details and body")
	await _finish_turn()

	var collision := source_folder.path_join("collision.txt")
	_send("Save the note to " + collision)
	_call("text_collision", {"text": "replacement", "destination": collision}, TextSave.NAME)
	var existing := FileAccess.open(collision, FileAccess.WRITE)
	existing.store_string("already present")
	existing.close()
	view._change_cards["text_collision"]._save.pressed.emit()
	await _await_result("text_collision")
	_expect(_tool_result("text_collision").contains("already exists") and FileAccess.get_file_as_string(collision) == "already present", "a file created during review wins the collision")
	await _finish_turn()

	_send("Save outside the project.")
	_call("text_stop", {"text": text}, TextSave.NAME)
	view._change_cards["text_stop"]._choose.pressed.emit()
	var stale_picker: FileDialog = view._external_text_picker
	controller.cancel_current_request()
	var stopped := source_folder.path_join("stopped.md")
	stale_picker.file_selected.emit(stopped)
	_expect(view._external_text_picker == null and not FileAccess.file_exists(stopped), "Stop dismisses the picker and invalidates a late selection")
	_send("Save a new note to " + stopped)
	_call("text_stop_upload", {"text": text, "destination": stopped}, TextSave.NAME)
	view._change_cards["text_stop_upload"]._save.pressed.emit()
	controller.cancel_current_request()
	var deadline := Time.get_ticks_msec() + 12000
	while controller.is_busy() and Time.get_ticks_msec() < deadline: await process_frame
	_expect(not controller.is_busy() and not FileAccess.file_exists(stopped), "Stop before commit leaves no file")


func _test_stop_after_commit() -> void:
	var helper := FixtureHelper.new()
	helper.path = source_folder.path_join(".text_save_helper_fixture")
	root.add_child(helper)
	var original = controller.account_service.native_helper
	controller.account_service.native_helper = helper
	var cancellation := {"recovery": -1}
	var observed := func(_turn: int, recovery: int): cancellation["recovery"] = recovery
	controller.request_cancelled.connect(observed)
	var healthy_session := ""
	for id in ["confirmed", "no_receipt", "no_receipt_failure"]:
		if not view._session_resumable: view._start_new_session()
		_expect(Config.set_project_edit_default(true) and controller.set_project_auto_apply_enabled(true, true)
			and controller.set_blender_auto_apply_enabled(true), "interruption fixture starts with active project and workspace grants")
		var provider_failure: bool = id.ends_with("_failure")
		var target := source_folder.path_join(id + ".md")
		_send("Save an external note to `" + target + "`.")
		_call(id, {"text": "Exact committed text.", "destination": target}, TextSave.NAME)
		view._change_cards[id]._save.pressed.emit()
		var deadline := Time.get_ticks_msec() + 5000
		while not FileAccess.file_exists(target) and Time.get_ticks_msec() < deadline: await process_frame
		_expect(FileAccess.file_exists(target) and controller.is_busy(), "the helper committed and is waiting to send its terminal reply")
		if not provider_failure: controller.cancel_current_request()
		FileAccess.open(target + ".release", FileAccess.WRITE).close()
		if provider_failure:
			await _await_result(id)
			api.busy = false
			api.request_failed.emit(api.requests[-1]["id"], {"category": "network", "phase": "body", "message": "Fixture provider disconnected."})
		while controller.is_busy() and Time.get_ticks_msec() < deadline: await process_frame
		_expect(not controller.is_busy() and FileAccess.get_file_as_string(target) == "Exact committed text.", "Stop after commit preserves the already published file")
		var confirmed: bool = id == "confirmed"
		var events: Array = view._session["events"].filter(func(event): return event.get("type") == "change" and event.get("id") == id)
		var expected_status := "applied" if confirmed else "apply_recovery_required"
		var expected_recovery := Controller.CancellationRecovery.CHECKPOINTED if confirmed else Controller.CancellationRecovery.UNSAFE
		_expect(not events.is_empty() and events[-1]["status"] == expected_status and (provider_failure or cancellation["recovery"] == expected_recovery),
			"Stop distinguishes a fast terminal reply from an unconfirmed commit: " + id)
		controller.apply_project_edit_default()
		if confirmed:
			_expect(view._session_resumable and controller.project_auto_apply_enabled() and view.mcp_service.live_work_allowed.call(),
				"a safe Stop retains authorized Work access")
			healthy_session = view._session["id"]
			view._start_new_session()
		else:
			_expect(not view._session_resumable and not view.prompt_input.editable and not controller.project_auto_apply_enabled()
				and not controller.blender_auto_apply_enabled() and not view.mcp_service.live_work_allowed.call()
				and not controller.set_project_auto_apply_enabled(true), "unsafe Stop/provider failure disables every runtime edit scope: " + id)
			_expect(Config.project_edit_preference()["enabled"], "becoming view-only preserves the user's saved preference")
			_expect(view.mode_button.disabled, "view-only interruption locks the mode selector")
			if provider_failure:
				view.history_button.pressed.emit()
				_expect(view.history_view.visible, "open the real History view")
				view.history_view.session_requested.emit(healthy_session)
				_expect(view._session["id"] == healthy_session and not view.history_view.visible, "History restored the saved healthy session")
			else:
				view.new_session_button.pressed.emit()
				_expect(view._new_session_dialog.visible, "New Session opens its confirmation")
				view._new_session_dialog.hide()
				view._new_session_dialog.confirmed.emit()
			await _check_composer_mode_after_interruption(id)
	Config.set_project_edit_default(false)
	controller.request_cancelled.disconnect(observed)
	controller.account_service.native_helper = original
	helper.queue_free()


func _check_composer_mode_after_interruption(phase: String) -> void:
	await process_frame
	_expect(view.prompt_input.editable and not view.mode_button.disabled,
		"L01: the composer and mode selector unlock before the first message: " + phase)
	if not view.mode_button.disabled:
		view.mode_button.pressed.emit()
		_expect(view.mode_overlay.visible, "the mode selector opens after " + phase)
		view.plan_mode_button.pressed.emit()
		_expect(controller.get_mode() == Controller.AgentMode.PLAN, "the menu can select Plan after " + phase)
	else:
		controller.set_mode(Controller.AgentMode.PLAN)
	view.prompt_input.grab_focus()
	var tab := InputEventKey.new()
	tab.keycode = KEY_TAB
	tab.physical_keycode = KEY_TAB
	tab.unicode = 9
	tab.pressed = true
	root.push_input(tab, true)
	tab.pressed = false
	root.push_input(tab, true)
	_expect(controller.get_mode() == Controller.AgentMode.BUILD and view.prompt_input.has_focus(),
		"L01: focused Tab can select Work before sending a message: " + phase)
	controller.set_mode(Controller.AgentMode.BUILD)


func _test_disable_during_native_transfer() -> void:
	var filesystem := EditorInterface.get_resource_filesystem()
	var text := "Fixture text during transfer. ".repeat(250)
	var wave := source_folder.path_join("fixture.wav")
	var texture := source_folder.path_join("test.png")
	var external := source_folder.path_join("unload_text.md")
	var published := source_folder.path_join("unload_confirmed.md")
	var published_asset := FOLDER + "unload_copied.png"
	_expect(References.add("unload-library", source_folder).is_empty(), "approve a reference folder for the unload fixture")
	for stage in ["reference", "wave", "text", "committed_text", "committed_asset"]:
		if not EditorInterface.is_plugin_enabled("orca"): EditorInterface.set_plugin_enabled("orca", true)
		for _frame in 8: await process_frame
		var plugin = Harness.orca_plugin(root)
		_expect(is_instance_valid(plugin) and is_instance_valid(plugin.chat_window), "the real dock is enabled before " + stage)
		if not is_instance_valid(plugin) or not is_instance_valid(plugin.chat_window): return
		var dock = plugin.chat_window
		dock._start_new_session()
		var owner = dock.agent_controller
		var helper := FixtureHelper.new()
		helper.path = source_folder.path_join(".text_save_helper_fixture")
		dock.add_child(helper)
		owner.account_service.native_helper = helper
		var transport := Harness.TestApi.new()
		owner.set_api_client_for_testing(transport)
		var marker := source_folder.path_join("unload_" + stage + ".pid")
		var destination := ""
		var name := ""
		var args := {}
		var import_observers := filesystem.resources_reimported.get_connections().size()
		match stage:
			"reference":
				name = References.NAME
				args = {"reference": "unload-library", "query": ".png"}
			"wave", "committed_asset":
				name = Import.NAME
				destination = FOLDER + "unload_wave.wav" if stage == "wave" else published_asset
				args = {"destination": destination, "source_path": wave if stage == "wave" else texture}
			_:
				name = TextSave.NAME
				destination = external if stage == "text" else published
				args = {"text": text, "destination": destination}
		OS.set_environment("ORCA_TEST_HELPER_UNLOAD_MARKER", marker)
		var user_text: String = str(args.get("source_path", destination))
		owner.send_user_message("Handle the reviewed fixture `" + user_text + "`.")
		transport.complete({"content": "", "tool_calls": [{"id": stage, "type": "function",
			"function": {"name": name, "arguments": JSON.stringify(args)}}]})
		if stage != "reference": owner.resolve_edit(stage, owner._active_turn_id, true)
		var deadline := Time.get_ticks_msec() + 5000
		while not FileAccess.file_exists(marker) and Time.get_ticks_msec() < deadline: await process_frame
		var pid := int(FileAccess.get_file_as_string(marker)) if FileAccess.file_exists(marker) else 0
		_expect(_fixture_process_running(pid) and owner.is_busy(),
			"helper reached the owned %s boundary: %s" % [stage, str(owner.message_history.back().get("content", "")).left(256)])
		if stage == "committed_asset":
			_expect(filesystem.resources_reimported.get_connections().size() == import_observers + 1, "the committing asset copy holds one scoped import observer")
		EditorInterface.set_plugin_enabled("orca", false)
		var remaining_observers := filesystem.resources_reimported.get_connections().size()
		_expect(not is_instance_valid(owner), "disabling Orca frees the owner during " + stage)
		var committed: bool = stage in ["committed_text", "committed_asset"]
		if committed: FileAccess.open(marker + ".release", FileAccess.WRITE).close()
		OS.unset_environment("ORCA_TEST_HELPER_UNLOAD_MARKER")
		var settling := Time.get_ticks_msec() + 2000
		while _fixture_process_running(pid) and Time.get_ticks_msec() < settling: await process_frame
		for _frame in 8: await process_frame
		_expect(not _fixture_process_running(pid), "the helper exits during " + stage)
		if committed:
			_expect(FileAccess.file_exists(marker + ".eof"), "the private helper pipe closes during " + stage)
		if stage in ["wave", "text"]: _expect(not FileAccess.file_exists(destination), "disable before commit leaves no destination")
		if stage == "committed_text": _expect(FileAccess.get_file_as_string(published) == text, "disable after commit preserves the exact external text")
		if stage == "committed_asset":
			_expect(FileAccess.get_file_as_bytes(published_asset) == FileAccess.get_file_as_bytes(texture), "disable after commit preserves the exact copied asset")
			_expect(filesystem.resources_reimported.get_connections().size() == remaining_observers - 1,
				"the completed copy releases its import observer")


func _test_stale_reference_settings() -> void:
	var a := source_folder.path_join("First approval")
	var b := source_folder.path_join("Second approval")
	DirAccess.make_dir_absolute(a)
	DirAccess.make_dir_absolute(b)
	var alias := "stale-settings"
	_expect(References.add(alias, a).is_empty(), "create the displayed folder approval")
	var panel := ReferencePanel.new()
	root.add_child(panel)
	var rows := panel._rows.get_children().filter(func(row): return row.get_child(0).text.begins_with(alias + " "))
	_expect(rows.size() == 1, "the original folder is displayed by Settings")
	if rows.is_empty():
		panel.queue_free()
		return
	var old_button := rows[0].get_child(1) as Button
	_expect(References.remove(alias, References.records()[alias]["grant"]).is_empty() and References.add(alias, b).is_empty(), "a second settings writer replaces the same alias")
	var new_record: Dictionary = References.records().get(alias, {})
	old_button.pressed.emit()
	_expect(References.records().get(alias, {}) == new_record, "clicking stale Remove must preserve the replacement grant")
	if not References.records().has(alias): References.add(alias, b)
	panel.hide()
	_expect(References.remove(alias, References.records()[alias]["grant"]).is_empty() and References.add(alias, a).is_empty(), "a hidden panel's records change independently")
	panel.show()
	rows = panel._rows.get_children().filter(func(row): return row.get_child(0).text.begins_with(alias + " "))
	_expect(rows.size() == 1 and rows[0].get_child(0).text.contains(a), "returning to Settings refreshes the displayed grant")
	if rows.size() == 1: rows[0].get_child(1).pressed.emit()
	_expect(not References.records().has(alias), "a current row can still remove its own grant")
	panel.queue_free()


func _fixture_process_running(pid: int) -> bool:
	if pid <= 0: return false
	# Inspect the fixture without reaping it. Linux reports zero length for
	# procfs, so only a stream read sees the Z state of an exited child.
	var stat := FileAccess.open("/proc/%d/stat" % pid, FileAccess.READ)
	return stat != null and not stat.get_line().get_slice(") ", 1).begins_with("Z ")


func _test_reference_workflows() -> void:
	var panel := ReferencePanel.new()
	root.add_child(panel)
	var reference_root := source_folder.path_join("Art: 2025")
	DirAccess.make_dir_absolute(reference_root)
	panel._name_input.text = "art-library"
	panel._choose_folder()
	var chooser := panel._picker
	chooser.hide()
	chooser.dir_selected.emit(reference_root)
	_expect(References.records().has("art-library") and panel._rows.get_child_count() == 1, "a user can add a named reference through Settings")
	_expect(References.add("invalid", Import.project_root()) != "", "an active project cannot be reused as an external reference")

	var library := reference_root.path_join("library")
	DirAccess.make_dir_absolute(library)
	DirAccess.copy_absolute(source_folder.path_join("test.jpg"), library.path_join("icon.jpg"))
	DirAccess.copy_absolute(source_folder.path_join("test.jpg"), library.path_join(".hidden.jpg"))
	FileAccess.open(library.path_join("notes.txt"), FileAccess.WRITE).close()
	var model := Node3D.new()
	model.name = "AssetFixture"
	var mesh := MeshInstance3D.new()
	mesh.name = "Box"
	mesh.mesh = BoxMesh.new()
	model.add_child(mesh)
	mesh.owner = model
	var gltf := GLTFDocument.new()
	var state := GLTFState.new()
	_expect(gltf.append_from_scene(model, state) == OK and gltf.write_to_filesystem(state, source_folder.path_join("fixture.glb")) == OK, "the real GLB fixture was exported")
	model.free()
	_expect(DirAccess.open(reference_root).create_link(library, "linked") == OK, "the fixture has a linked subfolder to exclude")

	controller.set_mode(Controller.AgentMode.PLAN)
	_send("Find icon assets in art-library.")
	_call("reference_find", {"reference": "art-library", "query": ".jpg"}, References.NAME)
	await _await_result("reference_find")
	var found := _tool_result("reference_find")
	_expect(found.contains("reference://art-library/library/icon.jpg") and not found.contains(source_folder)
		and not found.contains("linked/") and not found.contains(".hidden.jpg"), "Plan sees only approved, relative, nonlinked asset filenames")
	_expect(References.resolve("reference://art-library/../test.jpg", References.records()).is_empty(), "reference traversal cannot resolve a source")
	await _finish_turn()

	controller.set_mode(Controller.AgentMode.BUILD)
	_send("Bring the art-library icon into the project.")
	_call("reference_copy", {"destination": FOLDER + "reference.jpg", "source_path": "reference://art-library/library/icon.jpg"})
	var card = view._change_cards.get("reference_copy")
	_expect(is_instance_valid(card) and card._proposal["source_path"] == "reference://art-library/library/icon.jpg", "reference copy reviews the portable identity")
	if is_instance_valid(card): card._approve.pressed.emit()
	await _await_result("reference_copy")
	_check_import("reference_copy", library.path_join("icon.jpg"), FOLDER + "reference.jpg", "Texture2D")
	await _finish_turn()

	_send("Bring in another art-library image.")
	_call("revoked", {"destination": FOLDER + "revoked.jpg", "source_path": "reference://art-library/library/icon.jpg"})
	var previous := References.records()
	_expect(References.remove("art-library", References.records()["art-library"]["grant"]).is_empty()
		and References.add("art-library", reference_root).is_empty(), "removing and readding creates a fresh grant")
	_expect(References.records()["art-library"]["grant"] != previous["art-library"]["grant"], "new grant cannot revive an old review")
	card = view._change_cards.get("revoked")
	if is_instance_valid(card): card._approve.pressed.emit()
	await _await_result("revoked")
	_expect(_tool_result("revoked").contains("approval is no longer valid") and not FileAccess.file_exists(FOLDER + "revoked.jpg"), "revocation after review prevents writing")
	await _finish_turn()

	_send("Import the selected font and model assets.")
	_call("batch", {"destination": FOLDER})
	card = view._change_cards.get("batch")
	if is_instance_valid(card):
		card._approve.pressed.emit()
		var dialog: FileDialog = view._asset_import_picker
		_expect(dialog.file_mode == FileDialog.FILE_MODE_OPEN_FILES, "folder destinations support multi-selection")
		dialog.hide()
		dialog.files_selected.emit(PackedStringArray([
			source_folder.path_join("library.ttf"), source_folder.path_join("library.otf"), source_folder.path_join("fixture.glb")]))
		_expect(card._proposal.get("asset_selection", []).size() == 3 and not FileAccess.file_exists(FOLDER + "library.ttf"),
			"a multi-file selection must show each exact destination before any write")
		card._approve.pressed.emit()
	await _await_result("batch")
	_check_import("batch", source_folder.path_join("library.ttf"), FOLDER + "library.ttf", "FontFile")
	_check_import("batch", source_folder.path_join("library.otf"), FOLDER + "library.otf", "FontFile")
	_check_import("batch", source_folder.path_join("fixture.glb"), FOLDER + "fixture.glb", "PackedScene")
	var batch_event: Dictionary = view._session["events"].filter(func(event): return event.get("id") == "batch" and event.get("type") == "change").back()
	_expect(batch_event.get("changed_file_paths") == [FOLDER + "library.ttf", FOLDER + "library.otf", FOLDER + "fixture.glb"],
		"batch history counts each confirmed file separately")
	await _finish_turn()

	var partial_folder := "res://assets/" + "a".repeat(124) + "/" + "b".repeat(124) + "/"
	DirAccess.make_dir_recursive_absolute(partial_folder)
	_send("Import these two selected images.")
	_call("partial_batch", {"destination": partial_folder})
	card = view._change_cards.get("partial_batch")
	if is_instance_valid(card):
		card._approve.pressed.emit()
		var dialog: FileDialog = view._asset_import_picker
		dialog.hide()
		dialog.files_selected.emit(PackedStringArray([source_folder.path_join("test.jpg"), source_folder.path_join("invalid.jpg")]))
		card._approve.pressed.emit()
	await _await_result("partial_batch")
	_expect(_tool_result("partial_batch").contains("Godot imported " + partial_folder + "test.jpg") \
		and _tool_result("partial_batch").contains("did not pass the supported asset") \
		and not FileAccess.file_exists(partial_folder + "invalid.jpg"),
		"batch reports the successful import and failed copy independently")
	var partial_event: Dictionary = view._session["events"].filter(func(event): return event.get("id") == "partial_batch" and event.get("type") == "change").back()
	_expect(partial_event.get("changed_file_paths") == [partial_folder + "test.jpg"]
		and str(partial_event.get("resolution_message", "")).contains(partial_folder + "invalid.jpg"),
		"History keeps each long batch outcome and counts only the confirmed copy")
	await _finish_turn()
	_check_import_history("partial_batch", "asset_partial", "Some selected assets were not copied")
	EditorInterface.select_file(FOLDER + "test.jpg")
	await process_frame
	_expect(card._reveal.visible, "an indexed result in a partial batch offers navigation")
	card._reveal.pressed.emit()
	await process_frame
	_expect(partial_folder + "test.jpg" in EditorInterface.get_selected_paths(),
		"L02: navigation selects an exact indexed copy from the partial batch")
	panel._remove_folder("art-library", References.records()["art-library"]["grant"])
	_expect(References.records().is_empty(), "removing via Settings clears the remembered folder")
	panel.queue_free()


func _send(text: String) -> void:
	view.prompt_input.text = text
	view._on_send_button_pressed()


func _call(id: String, arguments: Dictionary, tool: String = Import.NAME) -> void:
	api.complete({"content": "", "tool_calls": [
		{"id": id, "type": "function", "function": {"name": tool, "arguments": JSON.stringify(arguments)}},
	]})


func _offered(name: String = Import.NAME) -> bool:
	return api.requests[-1]["tools"].any(func(tool): return tool["function"]["name"] == name)


func _tool_result(id: String) -> String:
	var matches: Array = api.requests[-1]["messages"].filter(func(message): return message.get("role") == "tool" and message.get("tool_call_id") == id)
	return str(matches[0]["content"]) if matches.size() == 1 else ""


func _await_result(id: String) -> void:
	var deadline := Time.get_ticks_msec() + 12000
	while _tool_result(id).is_empty() and Time.get_ticks_msec() < deadline:
		await process_frame
	_expect(not _tool_result(id).is_empty(), "exactly one matching continuation for " + id)


func _check_import(id: String, source: String, destination: String, type: String) -> void:
	_expect(_tool_result(id).contains("Godot imported " + destination), id + " reports observed Godot import: " + _tool_result(id))
	_expect(FileAccess.file_exists(destination) and FileAccess.get_sha256(destination) == FileAccess.get_sha256(source), id + " retains exact source bytes")
	_expect(ResourceLoader.exists(destination, type) and ResourceLoader.load(destination, type).is_class(type), id + " must be immediately usable in Godot")


func _check_import_history(id: String, outcome: String, summary: String) -> void:
	var saved: Dictionary = view.session_store.load_session(view._session["id"])
	var history: Array = saved.get("events", []).filter(func(event): return event.get("id") == id and event.get("type") == "tool")
	var receipt: Dictionary = history[0] if history.size() == 1 else {}
	_expect(receipt.get("outcome") == outcome and str(receipt.get("summary", "")).contains(summary),
		"L02: persisted import activity distinguishes %s (%s)" % [id, receipt.get("summary", "<missing>")])


func _finish_turn() -> void:
	if api.busy:
		api.complete({"content": "Fixture complete."})
	for frame in 4: await process_frame


func _expect(condition: bool, text: String) -> void:
	if not condition: failures.append(text)
