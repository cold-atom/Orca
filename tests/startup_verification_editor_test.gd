@tool
extends "res://tests/editor_test_case.gd"

const Controller = preload("res://addons/orca/scripts/agent_controller.gd")
const Tools = preload("res://addons/orca/scripts/tools.gd")
const GameService = preload("res://addons/orca/scripts/game_process_service.gd")
const CheckCard = preload("res://addons/orca/scripts/startup_check_card.gd")
const Localization = preload("res://addons/orca/scripts/localization.gd")
const SCRIPT_PATH := "res://tests/fixtures/startup_check_game.gd"
const SCENE_PATH := "res://tests/fixtures/startup_check_game.tscn"
const MENU_PATH := "res://tests/fixtures/startup_check_menu.tscn"
const SPRITE_SCENE := "res://startup_sprites.tscn"
const FIRST_TEXTURE := "res://startup_first.png"
const SECOND_TEXTURE := "res://startup_second.png"
const REPLACEMENT_TEXTURE := "res://startup_replacement.png"

class TestController extends Controller:
	func _capture_provider_config() -> Dictionary:
		return {"provider": "openai", "api_key": "synthetic", "model": "gpt-4o", "base_url": "https://api.openai.com/v1"}

class TestApi extends Node:
	signal request_completed(id: int, response: Dictionary)
	signal request_failed(id: int, error: Dictionary)
	signal request_cancelled(id: int)
	signal stream_started(id: int)
	signal stream_delta(id: int, content: String)
	var requests: Array = []
	var busy := false
	func send_chat_completion(messages: Array, tools: Array, config: Dictionary, options: Dictionary) -> void:
		requests.append({"messages": messages.duplicate(true), "tools": tools.duplicate(true), "config": config.duplicate(true), "id": options["lifecycle_request_id"]})
		busy = true
	func is_requesting() -> bool: return busy
	func cancel_request() -> void:
		busy = false
		request_cancelled.emit(requests[-1]["id"])
	func last_request_may_have_usage() -> bool: return false
	func complete(message: Dictionary) -> void:
		busy = false
		request_completed.emit(requests[-1]["id"], {"choices": [{"message": message}]})

class HeadlessService extends GameService:
	var launches := 0
	func _launch_process(executable: String, arguments: PackedStringArray) -> Dictionary:
		launches += 1
		var headless := PackedStringArray(["--headless"])
		headless.append_array(arguments)
		return OS.execute_with_pipe(executable, headless, false)


static func orca_plugin(root_node: Node) -> EditorPlugin:
	for plugin in root_node.find_children("*", "EditorPlugin", true, false):
		var script: Script = plugin.get_script()
		if script != null and script.resource_path == "res://addons/orca/orca.gd":
			return plugin
	return null


var failures := PackedStringArray()


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	await process_frame
	while EditorInterface.get_resource_filesystem().is_scanning(): await process_frame
	await get_tree().create_timer(0.5).timeout
	print("startup_verification_editor_test: begin")
	var original_main = ProjectSettings.get_setting("application/run/main_scene", null)
	ProjectSettings.set_setting("application/run/main_scene", MENU_PATH)
	var controller := TestController.new()
	root.add_child(controller)
	(get_parent() as EditorPlugin).scene_saved.connect(controller.record_editor_scene_save)
	var api := TestApi.new()
	controller.set_api_client_for_testing(api)
	var service := HeadlessService.new()
	root.add_child(service)
	controller.game_process_service = service
	controller.edit_proposed.connect(func(_turn, proposal): controller.resolve_edit(proposal["id"], controller._active_turn_id, true))
	var cards := []
	controller.startup_check_updated.connect(func(_turn, check):
		if cards.is_empty():
			var card := CheckCard.new()
			root.add_child(card)
			card.position = Vector2(20, 20)
			card.size.x = 220
			cards.append(card)
		cards[0].configure(check))
	EditorInterface.open_scene_from_path(MENU_PATH)
	await process_frame
	controller.send_user_message("Update the player level script, then start the menu")
	_send_patch(api, "menu_only", "extends Node\n# Player only\n")
	var menu_call := {"id": "menu", "function": {"name": "run_main_scene", "arguments": '{"verification":{"kind":"clean_startup"}}'}}
	var ran: Dictionary = await controller._execute_tool_call(menu_call, controller._active_turn_id)
	_expect(ran["outcome"] == "completed", "an explicit menu launch remains available")
	await _wait_for_smoke(service)
	var menu_id: int = ran["execution"]["data"].get("run_id", 0)
	var menu_verdict: Dictionary = await controller._execute_tool_call({"id": "menu_verify", "function": {"name": "verify_game_run", "arguments": JSON.stringify({"run_id": menu_id})}}, controller._active_turn_id)
	_expect(menu_verdict["execution"].get("data", {}).get("status") == "passed" and str(menu_verdict["result"]).contains(SCRIPT_PATH), "tell the model that the menu passed but the changed player script was not covered")
	api.complete({"content": "The menu started."})
	_expect(await _wait_idle(controller) and controller._startup_check.status == "blocked" and controller._startup_check.reason.contains(SCRIPT_PATH) and controller._startup_check.reason.contains(MENU_PATH), "a passing menu must name and exclude the untested player script")
	_expect(service.launches == 1 and service.is_running(), "the menu-only turn must not relaunch or stop the explicit run")
	service.stop_game()
	EditorInterface.open_scene_from_path(SCENE_PATH)
	await process_frame
	var initial_requests := api.requests.size()
	_expect(controller.send_user_message("Implement a startup feature"), "Work turn should start")
	var bad_source := "extends Node\nfunc _ready() -> void:\n\tget_node(\"MissingFeatureNode\").set(\"visible\", true)\n"
	_send_patch(api, "bad", bad_source)
	print("startup_verification_editor_test: reviewed runtime-error patch")
	_expect(await _wait_requests(api, initial_requests + 2), "approved script patch should continue normally")
	_expect(FileAccess.get_file_as_string(SCRIPT_PATH) == bad_source, "real reviewed patch must have been applied")
	api.complete({"content": "Implemented feature."})
	print("startup_verification_editor_test: testing runtime-error version")
	_expect(await _wait_requests(api, initial_requests + 3), "real startup failure should return to agent assessment")
	_expect(controller._startup_check.status == "failed" and service.launches == 2 and service.get_snapshot().get("scene_path") == SCENE_PATH, "the final check must choose the open player level and catch its runtime error")
	_expect(str(api.requests[-1]["messages"]).contains("MissingFeatureNode"), "actual child-process runtime diagnostics must reach the assessment request")
	_expect(not service.is_running(), "failed smoke process must be stopped")
	var fixed_source := "extends Node\nfunc _ready() -> void:\n\tpass\n"
	_send_patch(api, "fixed", fixed_source)
	print("startup_verification_editor_test: reviewed fix")
	_expect(await _wait_requests(api, initial_requests + 4), "reviewed fix should continue")
	api.complete({"content": "Fixed feature."})
	print("startup_verification_editor_test: testing fixed version")
	_expect(await _wait_idle(controller), "final successful smoke should complete the turn")
	_expect(controller._startup_check.status == "passed" and service.launches == 3 and not service.is_running(), "fixed saved player level must pass without leaving a test process")
	_expect(str(controller.message_history[-1]["content"]).contains("Startup smoke passed"), "completion must visibly qualify the startup result")
	_expect(controller._startup_context_message_index == -1, "failure evidence must leave request-scoped context at completion")
	if not cards.is_empty():
		for locale in Localization.LOCALES:
			Localization.select_language(locale)
			for width in [220, 300, 700]:
				cards[0].size.x = width
				await process_frame
				await process_frame
				_expect(cards[0].get_combined_minimum_size().x <= width + 1, "startup card must not widen a narrow localized dock")
		cards[0].queue_free()
		cards.clear()
	Localization.select_language("en")

	# A real dirty editor scene must block, and the native edit must stay intact.
	EditorInterface.open_scene_from_path(MENU_PATH)
	for frame in 4: await process_frame
	var scene := EditorInterface.get_edited_scene_root() as Node2D
	if scene != null:
		controller.send_user_message("Move the menu root")
		_move_root(api, "undo_move", 13)
		var history := EditorInterface.get_editor_undo_redo().get_history_undo_redo(EditorInterface.get_editor_undo_redo().get_object_history_id(scene))
		_expect(scene.position == Vector2(13, 0), "reviewed move should change the live scene: " + str(controller.message_history[-1]))
		if history.has_undo(): history.undo()
		EditorInterface.save_scene_as(MENU_PATH, false)
		await process_frame
		api.complete({"content": "Moved the root."})
		_expect(await _wait_idle(controller) and controller._startup_check.status == "blocked" and service.launches == 3 and scene.position == Vector2.ZERO, "Undo and save before completion must never credit the old scene")
		var manager := EditorInterface.get_editor_undo_redo()
		manager.create_action("Earlier unsaved tint", UndoRedo.MERGE_DISABLE, scene)
		manager.add_do_property(scene, "modulate", Color.RED)
		manager.add_undo_property(scene, "modulate", scene.modulate)
		manager.commit_action()
		controller.send_user_message("Move the menu root again")
		_move_root(api, "save_move", 29)
		EditorInterface.save_scene_as(MENU_PATH, false)
		await process_frame
		api.complete({"content": "Moved the root."})
		_expect(await _wait_idle(controller) and controller._startup_check.status == "passed" and service.launches == 4 and scene.position == Vector2(29, 0) and scene.modulate == Color.RED, "the reviewed move saved with earlier unsaved edits should be credited: " + controller._startup_check.summary())
		EditorInterface.open_scene_from_path(SCENE_PATH)
		for frame in 4: await process_frame
		scene = EditorInterface.get_edited_scene_root() as Node2D
		controller.send_user_message("Update and check the player script")
		_send_patch(api, "reuse", fixed_source + "const VERIFIED_PLAYER := true\n")
		var current_call := {"id": "player_smoke", "type": "function", "function": {"name": "run_current_scene", "arguments": '{"verification":{"kind":"clean_startup","minimum_runtime_ms":1500}}'}}
		var followup := api.requests.size() + 1
		api.complete({"content": "", "tool_calls": [current_call]})
		_expect(await _wait_requests(api, followup) and service.get_snapshot().get("verification_status") == "passed", "bounded observation waits for an applicable startup criterion, not just initial stdout")
		var run_id := int(service.get_snapshot()["run_id"])
		var verdict: Dictionary = await controller._execute_tool_call({"id": "verify", "function": {"name": "verify_game_run", "arguments": JSON.stringify({"run_id": run_id})}}, controller._active_turn_id)
		_expect(verdict["execution"].get("data", {}).get("status") == "passed" and controller._startup_check.status == "passed", "a wire-format numeric run ID must retrieve and credit the real normalized verdict")
		await controller._execute_tool_call({"id": "stop", "function": {"name": "stop_game", "arguments": "{}"}}, controller._active_turn_id)
		_expect(service.verify_run(run_id)["verification"]["status"] == "passed", "stopping a verified explicit run must not tell the model that startup failed")
		api.complete({"content": "Tested startup."})
		_expect(await _wait_idle(controller) and controller._startup_check.status == "passed" and service.launches == 5, "a deliberately stopped, already-passed native run with default error checks must count exactly once")
		var undo := EditorInterface.get_editor_undo_redo()
		undo.create_action("Startup fixture unsaved transform", UndoRedo.MERGE_DISABLE, scene)
		undo.add_do_property(scene, "position", Vector2(19, 23))
		undo.add_undo_property(scene, "position", scene.position)
		undo.commit_action()
		controller.send_user_message("Adjust feature")
		controller._complete_edit_resolution("editor", {"filepath": SCENE_PATH, "new_content": FileAccess.get_file_as_string(SCENE_PATH)}, "applied_editor", "Applied in editor", true)
		api.complete({"content": "Adjusted feature."})
		_expect(await _wait_idle(controller), "dirty scene completion should settle")
		_expect(controller._startup_check.status == "blocked" and service.launches == 5 and scene.position == Vector2(19, 23), "unsaved edits must block runs and remain untouched")
		# Explicit fixture cleanup makes the saved level available for the next task.
		var player_history := undo.get_history_undo_redo(undo.get_object_history_id(scene))
		if player_history.has_undo(): player_history.undo()
		EditorInterface.save_scene_as(SCENE_PATH, false)
		await process_frame
		controller.send_user_message("Implement and test another player feature")
		_send_patch(api, "agent_bad", bad_source)
		var requested := api.requests.size() + 1
		api.complete({"content": "", "tool_calls": [{"id": "agent_failed_run", "type": "function", "function": {"name": "run_current_scene", "arguments": "{}"}}]})
		_expect(await _wait_requests(api, requested) and controller._startup_check.status == "failed" and service.launches == 6, "an agent-requested player run must observe the actual startup error")
		requested = api.requests.size() + 1
		api.complete({"content": "", "tool_calls": [{"id": "agent_stop", "type": "function", "function": {"name": "stop_game", "arguments": "{}"}}]})
		_expect(await _wait_requests(api, requested) and not service.is_running(), "the agent can stop its failed diagnostic run")
		requested = api.requests.size() + 1
		api.complete({"content": "Implemented feature."})
		_expect(await _wait_requests(api, requested) and controller.is_busy() and controller._startup_check.status == "failed" and service.launches == 6, "completion must return a failed agent-requested test to repair without launching unchanged source")
		_expect(str(api.requests[-1]["messages"]).contains("MissingFeatureNode"), "the shared repair request retains actual stopped-run diagnostics")
		_send_patch(api, "agent_fix", fixed_source)
		api.complete({"content": "Fixed feature."})
		_expect(await _wait_idle(controller) and controller._startup_check.status == "passed" and service.launches == 7 and not service.is_running(), "the corrected saved version must pass before completing the agent-requested failure workflow")
		var commented := "# Explain the player startup\n\n" + fixed_source.replace("pass", "pass # No startup work required")
		controller.send_user_message("Add explanatory comments to the player script")
		_send_patch(api, "comments", commented)
		api.complete({"content": "Added comments."})
		_expect(await _wait_idle(controller) and service.launches == 7 and not controller._startup_check.has_changes() and FileAccess.get_file_as_string(SCRIPT_PATH) == commented, "real reviewed comment-only edits complete without launching the game")
	else: failures.append("The disposable scene could not be opened")
	await _test_multiple_sprite_assignments(controller, api)
	await _test_background_save_all(controller, api)
	await _test_texture_metadata(controller, api)
	ProjectSettings.set_setting("application/run/main_scene", original_main)
	for card in cards: card.queue_free()
	cards.clear()
	controller.queue_free()
	service.queue_free()
	for _frame in 3: await process_frame
	for failure in failures: printerr("startup_verification_editor_test: ", failure)
	print("startup_verification_editor_test: %d failures" % failures.size())
	quit(0 if failures.is_empty() else 1)


func _test_multiple_sprite_assignments(controller: TestController, api: TestApi) -> void:
	await _settle_editor()
	var file := FileAccess.open(SPRITE_SCENE, FileAccess.WRITE)
	file.store_string('[gd_scene format=3]\n[node name="Sprites" type="Node2D"]\n'
		+ '[node name="First" type="Sprite2D" parent="."]\n[node name="Second" type="Sprite2D" parent="."]\n')
	file.close()
	var image := Image.create(8, 8, false, Image.FORMAT_RGB8)
	for path in [FIRST_TEXTURE, SECOND_TEXTURE, REPLACEMENT_TEXTURE]:
		image.fill(Color.SKY_BLUE if path == FIRST_TEXTURE else Color.ORANGE if path == SECOND_TEXTURE else Color.VIOLET)
		_expect(image.save_png(path) == OK, "create the texture fixture " + path)
	EditorInterface.get_resource_filesystem().scan()
	await _settle_editor()
	EditorInterface.open_scene_from_path(SPRITE_SCENE)
	await _settle_editor()
	var scene := EditorInterface.get_edited_scene_root()
	var first := scene.get_node_or_null("First") as Sprite2D
	_expect(first != null and scene.scene_file_path == SPRITE_SCENE, "open the saved two-sprite fixture")
	if first == null: return

	controller.send_user_message("Assign both sprite textures without running the game.")
	_assign_texture(api, "first_art", "./First", FIRST_TEXTURE)
	_assign_texture(api, "second_art", "./Second", SECOND_TEXTURE)
	_expect(controller._proposals.has("first_art") and controller._proposals.has("second_art"), "both Sprite2D assignments apply")
	EditorInterface.save_scene_as(SPRITE_SCENE, false)
	await _settle_editor()
	var binding := controller._capture_startup_binding(SPRITE_SCENE)
	_expect(binding.get("success", false), "two saved assignments to different sprites are both eligible for startup")

	var metadata := FIRST_TEXTURE + ".import"
	var original := FileAccess.get_file_as_string(metadata)
	file = FileAccess.open(metadata, FileAccess.WRITE)
	file.store_string(original + "\n")
	file.close()
	_expect(not controller._capture_startup_binding(SPRITE_SCENE).get("success", false),
		"changing the first sprite's import revision blocks startup even when the latest assignment still matches")
	file = FileAccess.open(metadata, FileAccess.WRITE)
	file.store_string(original)
	file.close()

	var undo := EditorInterface.get_editor_undo_redo()
	undo.create_action("Clear first sprite texture", UndoRedo.MERGE_DISABLE, scene)
	undo.add_do_property(first, "texture", null)
	undo.add_undo_property(first, "texture", first.texture)
	undo.commit_action()
	EditorInterface.save_scene_as(SPRITE_SCENE, false)
	await _settle_editor()
	var cleared := controller._capture_startup_binding(SPRITE_SCENE)
	_expect(first.texture == null and not cleared.get("success", false),
		"removing the first reviewed assignment and saving invalidates startup despite an intact second sprite")
	_assign_texture(api, "replace_first_art", "./First", REPLACEMENT_TEXTURE)
	_expect(first.texture != null and first.texture.resource_path == REPLACEMENT_TEXTURE,
		"replacement texture applies: " + str(controller.message_history.back().get("content", "")))
	EditorInterface.save_scene_as(SPRITE_SCENE, false)
	await _settle_editor()
	var old_image := FileAccess.get_file_as_bytes(FIRST_TEXTURE)
	image.fill(Color.RED)
	_expect(image.save_png(FIRST_TEXTURE) == OK, "change the superseded source independently")
	_expect(controller._capture_startup_binding(SPRITE_SCENE).get("success", false),
		"a newer assignment to the same sprite supersedes only that sprite's earlier source and import obligation")
	file = FileAccess.open(FIRST_TEXTURE, FileAccess.WRITE)
	file.store_buffer(old_image)
	file.close()
	api.complete({"content": "Assigned textures."})
	_expect(await _wait_idle(controller), "multiple-assignment turn settles")


func _test_background_save_all(controller: TestController, api: TestApi) -> void:
	var scene := EditorInterface.get_edited_scene_root()
	if scene == null or scene.scene_file_path != SPRITE_SCENE: return
	var first := scene.get_node("First") as Sprite2D
	for intervening_edit in [false, true]:
		var id := "save_all_" + str(intervening_edit)
		controller.send_user_message("Change the first sprite texture without running the game.")
		var previous := first.texture
		_assign_texture(api, id, "./First", FIRST_TEXTURE)
		if first.texture == previous or first.texture == null or first.texture.resource_path != FIRST_TEXTURE:
			failures.append("apply the reviewed live texture before changing tabs: " + str(controller.message_history.back().get("content", "")))
			api.complete({"content": "Could not assign the texture."})
			return
		EditorInterface.open_scene_from_path(MENU_PATH)
		await _settle_editor()
		_expect(EditorInterface.get_edited_scene_root() != scene, "sprite scene is a background tab at Save All")
		EditorInterface.save_all_scenes()
		await _settle_editor()
		_expect(FileAccess.get_file_as_string(SPRITE_SCENE).contains(FIRST_TEXTURE), "Save All writes the reviewed texture on the background tab")
		EditorInterface.open_scene_from_path(SPRITE_SCENE)
		await _settle_editor()
		var bound := controller._capture_startup_binding(SPRITE_SCENE)
		_expect(bound.get("success", false), "Save All from another tab retains verifiable texture save evidence: " + str(bound.get("error", "")))
		api.complete({"content": "Changed the sprite."})
		_expect(await _wait_idle(controller), "Save All turn settles")
		if intervening_edit:
			var undo := EditorInterface.get_editor_undo_redo()
			undo.create_action("Move sprite independently", UndoRedo.MERGE_DISABLE, scene)
			undo.add_do_property(first, "position", Vector2(20, 30))
			undo.add_undo_property(first, "position", first.position)
			undo.commit_action()
		controller.revert_edit(id)
		if intervening_edit:
			_expect(first.position == Vector2(20, 30) and first.texture != null and first.texture.resource_path == FIRST_TEXTURE
				and controller._proposals.get(id, {}).get("status") == "conflict", "observed background save cannot authorize inverse across a newer Undo action")
		else:
			_expect(first.texture == previous and not controller._proposals.has(id), "the exact Save All receipt permits a guarded Revert in editor")
			if first.texture != previous:
				# Restore the fixture for the independent-Undo negative control.
				var undo := EditorInterface.get_editor_undo_redo()
				undo.create_action("Restore fixture texture", UndoRedo.MERGE_DISABLE, scene)
				undo.add_do_property(first, "texture", previous)
				undo.add_undo_property(first, "texture", first.texture)
				undo.commit_action()
			EditorInterface.save_scene_as(SPRITE_SCENE, false)
			await _settle_editor()


func _settle_editor() -> void:
	var filesystem := EditorInterface.get_resource_filesystem()
	var idle := 0
	while idle < 6:
		await process_frame
		idle = 0 if filesystem.is_scanning() or filesystem.is_importing() else idle + 1


func _test_texture_metadata(controller: TestController, api: TestApi) -> void:
	var paths := ["res://tile [12].png", "res://crlf_texture.png"]
	var image := Image.create(8, 8, false, Image.FORMAT_RGB8)
	image.fill(Color.BROWN)
	for path in paths: _expect(image.save_png(path) == OK, "write imported texture " + path)
	EditorInterface.get_resource_filesystem().scan()
	await _settle_editor()
	var scene := EditorInterface.get_edited_scene_root()
	if scene == null or scene.scene_file_path != SPRITE_SCENE: return
	var second := scene.get_node("Second") as Sprite2D
	var metadata: String = paths[1] + ".import"
	var original := FileAccess.get_file_as_string(metadata)
	var file := FileAccess.open(metadata, FileAccess.WRITE)
	file.store_string(original.replace("\r\n", "\n").replace("\n", "\r\n"))
	file.close()
	controller.send_user_message("Use both imported textures without running the game.")
	for index in paths.size():
		var path: String = paths[index]
		var loaded := ResourceLoader.load(path, "Texture2D", ResourceLoader.CACHE_MODE_IGNORE) as Texture2D
		_expect(loaded != null and loaded.get_size() == Vector2(8, 8), "Godot accepts native metadata for " + path)
		_assign_texture(api, "metadata_" + str(index), "./Second", path)
		_expect(second.texture != null and second.texture.resource_path == path,
			"texture with valid bracketed filename or CRLF metadata can be reviewed and applied: " + str(controller.message_history.back().get("content", "")))
	file = FileAccess.open(metadata, FileAccess.WRITE)
	file.store_string(original)
	file.close()
	var before := second.texture
	var proposal := Tools.prepare_reviewed_change("propose_sprite_texture_change", "metadata_drift", {
		"scene_path": SPRITE_SCENE, "base_hash": FileAccess.get_sha256(SPRITE_SCENE), "node_path": "./Second", "texture_path": paths[0]})
	_expect(proposal.get("success", false) and not proposal.get("no_changes", true), "review before meaningful texture parameter drift")
	if proposal.get("success", false) and not proposal.get("no_changes", true):
		metadata = paths[0] + ".import"
		original = FileAccess.get_file_as_string(metadata)
		var changed := original.replace("mipmaps/generate=false", "mipmaps/generate=true")
		_expect(changed != original, "the texture metadata contains the tested mipmap parameter")
		file = FileAccess.open(metadata, FileAccess.WRITE)
		file.store_string(changed)
		file.close()
		proposal["_editor_authorization"] = func(): return true
		var result := Tools.apply_reviewed_change(proposal)
		_expect(result.contains("import changed") and second.texture == before, "a meaningful import parameter edit still invalidates live Apply")
		proposal["_editor_transaction"].dispose_pending()
		file = FileAccess.open(metadata, FileAccess.WRITE)
		file.store_string(original)
		file.close()
	api.complete({"content": "Assigned the imported textures."})
	_expect(await _wait_idle(controller), "metadata turn settles")


func _assign_texture(api: TestApi, id: String, node_path: String, texture_path: String) -> void:
	var arguments := {"scene_path": SPRITE_SCENE, "base_hash": FileAccess.get_sha256(SPRITE_SCENE),
		"node_path": node_path, "texture_path": texture_path}
	api.complete({"content": "", "tool_calls": [{"id": id, "type": "function",
		"function": {"name": "propose_sprite_texture_change", "arguments": JSON.stringify(arguments)}}]})


func _wait_for_smoke(service: GameService) -> void:
	var deadline := Time.get_ticks_msec() + 6000
	while service.get_snapshot().get("verification_status") == "pending" and Time.get_ticks_msec() < deadline: await process_frame
	_expect(service.get_snapshot().get("verification_status") == "passed", "the explicitly launched scene must actually pass startup")


func _move_root(api: TestApi, id: String, x: int) -> void:
	var arguments := {"scene_path": MENU_PATH, "base_hash": FileAccess.get_file_as_string(MENU_PATH).sha256_text(), "operations": [{"operation": "set_property", "node_path": ".", "property_name": "position", "value": {"type": "Vector2", "x": x, "y": 0}}]}
	api.complete({"content": "", "tool_calls": [{"id": id, "type": "function", "function": {"name": "propose_scene_changes", "arguments": JSON.stringify(arguments)}}]})


func _send_patch(api: TestApi, id: String, content: String) -> void:
	var current := FileAccess.get_file_as_string(SCRIPT_PATH)
	var count := current.trim_suffix("\n").split("\n").size()
	api.complete({"content": "", "tool_calls": [{"id": id, "type": "function", "function": {"name": "apply_patch", "arguments": JSON.stringify({"filepath": SCRIPT_PATH, "base_hash": current.sha256_text(), "edits": [{"start_line": 1, "end_line": count, "replacement": content.trim_suffix("\n")}]})}}]})


func _wait_requests(api: TestApi, count: int) -> bool:
	var deadline := Time.get_ticks_msec() + 10000
	while api.requests.size() < count and Time.get_ticks_msec() < deadline: await process_frame
	return api.requests.size() >= count


func _wait_idle(controller: TestController) -> bool:
	var deadline := Time.get_ticks_msec() + 10000
	while controller.is_busy() and Time.get_ticks_msec() < deadline: await process_frame
	return not controller.is_busy()


func _expect(condition: bool, message: String) -> void:
	if not condition: failures.append(message)
