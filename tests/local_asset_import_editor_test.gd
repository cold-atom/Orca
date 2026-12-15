@tool
extends "res://tests/editor_test_case.gd"

const Chat = preload("res://addons/orca/scenes/chat_window.tscn")
const Config = preload("res://addons/orca/scripts/config.gd")
const Controller = preload("res://addons/orca/scripts/agent_controller.gd")
const Import = preload("res://addons/orca/scripts/local_asset_import.gd")
const References = preload("res://addons/orca/scripts/asset_reference_folders.gd")
const ReferencePanel = preload("res://addons/orca/scripts/asset_reference_panel.gd")
const Harness = preload("res://tests/startup_verification_editor_test.gd")
const Localization = preload("res://addons/orca/scripts/localization.gd")
const FOLDER := "res://assets/images/"
const SCENE := "res://asset_import_fixture.tscn"
var failures := PackedStringArray()
var view
var controller
var api: Harness.TestApi
var source_folder: String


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
	scene.store_string('[gd_scene format=3]\n\n[node name="Root" type="Node2D"]\n\n[node name="Sprite" type="Sprite2D" parent="."]\n')
	scene.close()
	var settings := EditorInterface.get_editor_settings()
	settings.set_setting(Config.SETTING_PROVIDER, "openai")
	settings.set_setting("orca/providers/openai/api_key", "synthetic-not-a-real-key")
	settings.set_setting("orca/providers/openai/model", "gpt-4o-mini")
	view = Chat.instantiate()
	root.add_child(view)
	controller = view.agent_controller
	api = Harness.TestApi.new()
	controller.set_api_client_for_testing(api)
	view._on_new_session_pressed()
	_expect(not controller._asset_helper_executable().is_empty(), "the test uses the hash-verified, cached release-style helper")
	var jpeg := source_folder.path_join("test.jpg")

	controller.set_mode(Controller.AgentMode.PLAN)
	_send("Please plan to import " + jpeg)
	_expect(not _offered(), "Plan omits the import schema")
	_call("plan", {"destination": FOLDER, "source_path": jpeg})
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
	_expect(Import.destination_error("res://addons/ORCA/sprite.png") != "", "protected addon matching is case-insensitive")
	_expect(Import.destination_error("res://.godot/image.png") != "", "hidden project settings/cache paths are blocked")
	_expect(Import.destination_error("res://assets/../sprite.png") != "", "noncanonical project paths are blocked")
	_expect(Import.source_error(ProjectSettings.globalize_path("res://addons/orca/assets/image.png")) != "", "external intake cannot bypass protected project reads")
	view.queue_free()
	for frame in 4: await process_frame
	for failure in failures: print("FAIL: ", failure)
	print("local_asset_import_editor_test: " + ("PASS" if failures.is_empty() else "FAIL"))
	quit(0 if failures.is_empty() else 1)


func _test_reference_workflows() -> void:
	var panel := ReferencePanel.new()
	root.add_child(panel)
	panel._name_input.text = "art-library"
	panel._choose_folder()
	var chooser := panel._picker
	chooser.hide()
	chooser.dir_selected.emit(source_folder)
	_expect(References.records().has("art-library") and panel._rows.get_child_count() == 1, "a user can add a named reference through Settings")
	_expect(References.add("invalid", Import.project_root()) != "", "an active project cannot be reused as an external reference")

	var library := source_folder.path_join("library")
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
	_expect(DirAccess.open(source_folder).create_link(library, "linked") == OK, "the fixture has a linked subfolder to exclude")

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
	_expect(References.remove("art-library").is_empty() and References.add("art-library", source_folder).is_empty(), "removing and readding creates a fresh grant")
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
	await _finish_turn()

	var partial_folder := "res://assets/partial/"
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
	await _finish_turn()
	panel._remove_folder("art-library")
	_expect(References.records().is_empty(), "removing via Settings clears the remembered folder")
	panel.queue_free()


func _send(text: String) -> void:
	view.prompt_input.text = text
	view._on_send_button_pressed()


func _call(id: String, arguments: Dictionary, tool: String = Import.NAME) -> void:
	api.complete({"content": "", "tool_calls": [
		{"id": id, "type": "function", "function": {"name": tool, "arguments": JSON.stringify(arguments)}},
	]})


func _offered() -> bool:
	return api.requests[-1]["tools"].any(func(tool): return tool["function"]["name"] == Import.NAME)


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


func _finish_turn() -> void:
	if api.busy:
		api.complete({"content": "Fixture complete."})
	for frame in 4: await process_frame


func _expect(condition: bool, text: String) -> void:
	if not condition: failures.append(text)
