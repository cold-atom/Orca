@tool
extends "res://tests/editor_test_case.gd"

const Harness = preload("res://tests/startup_verification_editor_test.gd")
const Placement = preload("res://tests/scene_instance_editor_test.gd")
const Tools = preload("res://addons/orca/scripts/tools.gd")
const Store = preload("res://addons/orca/scripts/session_store.gd")
const Journal = preload("res://addons/orca/scripts/project_change_journal.gd")
const Config = preload("res://addons/orca/scripts/config.gd")
const SceneCard = preload("res://addons/orca/scripts/scene_change_card.gd")
const InputCard = preload("res://addons/orca/scripts/input_map_change_card.gd")
const SettingsCard = preload("res://addons/orca/scripts/project_settings_change_card.gd")
const MainCard = preload("res://addons/orca/scripts/main_scene_change_card.gd")
const CheckCard = preload("res://addons/orca/scripts/startup_check_card.gd")
const Localization = preload("res://addons/orca/scripts/localization.gd")
const GAME := "res://instance_game.tscn"
const COIN := "res://instance_coin.tscn"
const CLOSED := "res://automatic_scene.tscn"
const ATTACH := "res://automatic_attach.tscn"
const RECOVERY := "res://automatic_recovery.tscn"
const SCRIPT := "res://automatic_script.gd"
const NOTES := "res://automatic_notes.md"

class StopPreparation extends RefCounted:
	var owner_controller
	func get_tool_definitions(edit: bool, switch: bool) -> Array: return Tools.get_tool_definitions(edit, switch)
	func prepare_reviewed_change(name: String, id: String, args: Dictionary, textures: bool = true, instances: bool = true) -> Dictionary: return Tools.prepare_reviewed_change(name, id, args, textures, instances)
	func promote_scene_instance_trust(proposal: Dictionary, authorization: Callable) -> Dictionary:
		var result := Tools.promote_scene_instance_trust(proposal, authorization)
		owner_controller.cancel_current_request()
		return result

var failures := PackedStringArray()
var controller: Harness.TestController
var api: Harness.TestApi
var store
var session := {}
var behavior := ""
var prepared_count := 0
var cards := {}
var scene: Node2D
var service: Harness.HeadlessService
var usage_metrics: Array[String] = []


func _init() -> void: call_deferred("_run")


func _run() -> void:
	await _settle()
	_write(GAME, Placement.GAME_SOURCE)
	_write(COIN, Placement.COIN_SOURCE)
	_write("res://instance_platform.tscn", '[gd_scene format=3]\n[node name="Platform" type="AnimatableBody2D"]\n[node name="Visual" type="Node2D" parent="."]\n')
	_write("res://instance_manager.gd", "extends Node\nvar score := 0\nfunc add_point() -> void:\n\tscore += 1\n")
	_write("res://instance_coin.gd", "extends Area2D\n@onready var game_manager: Node = %GameManager\n@onready var animation_player: AnimationPlayer = $AnimationPlayer\nfunc _on_body_entered(_body) -> void:\n\tgame_manager.add_point()\n\tanimation_player.play(\"pickup\")\n")
	_write(SCRIPT, "extends Node2D\nconst VALUE = 1\n")
	_write(NOTES, "# Original notes\n")
	var image := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	image.fill(Color.GOLD)
	_expect(image.save_png("res://instance_coin.png") == OK, "native image fixture must save")
	var sound := AudioStreamWAV.new()
	sound.format = AudioStreamWAV.FORMAT_8_BITS
	sound.mix_rate = 22050
	var data := PackedByteArray()
	data.resize(128)
	data.fill(128)
	sound.data = data
	_expect(sound.save_to_wav("res://instance_coin.wav") == OK, "native audio fixture must save")
	EditorInterface.get_resource_filesystem().scan()
	await _settle()
	store = Store.new("user://project_auto_apply_editor")
	session = store.create_session(1, "openai", "synthetic")
	controller = Harness.TestController.new()
	root.add_child(controller)
	(get_parent() as EditorPlugin).scene_saved.connect(controller.record_editor_scene_save)
	api = Harness.TestApi.new()
	controller.set_api_client_for_testing(api)
	controller.script_change_writer = _checkpoint
	controller.project_change_writer = _checkpoint
	controller.edit_proposed.connect(_review)
	controller.usage_operation.connect(func(_turn: int, metric: String): usage_metrics.append(metric))
	controller.edit_resolved.connect(func(id, status, message):
		if cards.has(id): cards[id].set_status(status, message))
	service = Harness.HeadlessService.new()
	root.add_child(service)
	controller.game_process_service = service
	await _project_operations()
	await _native_operations()
	await _other_native_operations()
	await _failure_paths()
	await _historical_recovery()
	for card in cards.values(): card.queue_free()
	cards.clear()
	controller.queue_free()
	service.queue_free()
	await _settle()
	store.delete_all_sessions()
	for failure in failures: printerr("project_auto_apply_editor_test: ", failure)
	print("project_auto_apply_editor_test: %d failures" % failures.size())
	quit(0 if failures.is_empty() else 1)


func _project_operations() -> void:
	_expect(controller.set_auto_apply_enabled(true) and not controller.project_auto_apply_enabled(), "legacy script permission must never silently expand")
	controller.send_user_message("Create a scene. Do not run the game.")
	_call("upgrade", "propose_scene_changes", {"scene_path": CLOSED, "base_hash": "", "operations": [{"operation": "create_scene", "root_type": "Node2D", "root_name": "Automatic"}]})
	_expect(controller._pending_change_id == "upgrade" and not FileAccess.file_exists(CLOSED), "legacy permission still waits for scene review")
	_expect(Config.set_project_edit_default(true), "a new user decision writes the exact versioned project preference")
	_expect(controller.authorize_pending_project_edits("upgrade", controller._active_turn_id, controller._edit_permission_revision, true), "one current-proposal user choice upgrades project automation")
	_expect(controller.project_auto_apply_enabled() and FileAccess.file_exists(CLOSED) and _results("upgrade") == 1, "upgrading applies the pending scene without a second Apply")
	_call("script", "apply_patch", {"filepath": SCRIPT, "base_hash": _hash(SCRIPT), "edits": [{"start_line": 2, "end_line": 2, "replacement": "const VALUE = 2"}]})
	_expect(FileAccess.get_file_as_string(SCRIPT).contains("VALUE = 2"), "the unified grant includes standalone script edits")
	_call("notes", "apply_patch", {"filepath": NOTES, "base_hash": _hash(NOTES), "edits": [{"start_line": 1, "end_line": 1, "replacement": "# Automatic notes"}]})
	_expect(FileAccess.get_file_as_string(NOTES).contains("Automatic notes"), "the same grant includes bounded project text")
	_scene("sprite", CLOSED, {"operation": "add_node", "parent_path": ".", "node_type": "Sprite2D", "node_name": "Sprite"})
	_call("texture", "propose_sprite_texture_change", {"scene_path": CLOSED, "base_hash": _hash(CLOSED), "node_path": "./Sprite", "texture_path": "res://instance_coin.png"})
	_scene("camera", CLOSED, {"operation": "add_node", "parent_path": ".", "node_type": "Camera2D", "node_name": "Camera"})
	_expect(FileAccess.get_file_as_string(CLOSED).contains("Camera") and FileAccess.get_file_as_string(CLOSED).contains("instance_coin.png"), "native creation and resource references apply without extra approvals")
	_call("attach_scene", "propose_scene_changes", {"scene_path": ATTACH, "base_hash": "", "operations": [{"operation": "create_scene", "root_type": "Node2D", "root_name": "Scripted"}]})
	_scene("attach", ATTACH, {"operation": "attach_script", "node_path": ".", "script_path": SCRIPT, "script_hash": _hash(SCRIPT)})
	_expect(FileAccess.get_file_as_string(ATTACH).contains("automatic_script.gd") and _results("attach") == 1, "non-tool script preparation and attachment complete under the same grant")
	_scene("detach", ATTACH, {"operation": "detach_script", "node_path": ".", "script_path": SCRIPT, "script_hash": _hash(SCRIPT)})
	_call("input", "propose_input_map_changes", {"base_hash": _hash("res://project.godot"), "changes": [{"operation": "upsert", "action": "automatic_jump", "events": [{"type": "key", "physical_keycode": 32, "device": -1}]}]})
	_expect(InputMap.has_action("automatic_jump") and InputMap.action_get_events("automatic_jump")[0].physical_keycode == 32, "JSON integer Input Map events apply and synchronize")
	_call("settings", "propose_project_settings_changes", {"base_hash": _hash("res://project.godot"), "changes": [{"setting_path": "display/window/size/viewport_width", "value": 1600}]})
	_expect(ProjectSettings.get_setting("display/window/size/viewport_width") == 1600, "typed JSON project settings apply and synchronize")
	_call("main", "propose_main_scene_change", {"base_hash": _hash("res://project.godot"), "scene_path": CLOSED})
	_expect(preload("res://addons/orca/scripts/main_scene_proposal.gd").resolve_setting_value(ProjectSettings.get_setting("application/run/main_scene")) == CLOSED, "main scene changes use the unified grant")
	await _finish_turn()
	_expect(controller.project_auto_apply_enabled() and session.get("project_changes", []).size() >= 10 and session.get("script_changes", []).size() == 1, "automatic operations retain durable independent checkpoints")
	_expect(controller._pending_change_id.is_empty(), "all supported operations continued without waiting for Apply")
	_expect(usage_metrics.count("auto_script_edits") == 2 and usage_metrics.count("auto_settings_edits") == 3 and usage_metrics.has("auto_scene_edits"), "analytics distinguishes confirmed automatic text/scene/settings transactions")
	for card in cards.values():
		_expect(not card._apply_button.visible and not card._reject_button.visible, "automatic cards contain no approval buttons")
		for locale in Localization.LOCALES:
			Localization.select_language(locale)
			card.size.x = 220
			await process_frame
			await process_frame
			_expect(card.get_combined_minimum_size().x <= 221, "compact automatic cards fit translated narrow docks")
	Localization.select_language("en")


func _native_operations() -> void:
	EditorInterface.open_scene_from_path(GAME)
	await _settle()
	scene = EditorInterface.get_edited_scene_root() as Node2D
	EditorInterface.save_scene_as(GAME, false)
	await _settle()
	controller.send_user_message("Add an asset above the moving platform and adjust the platform.")
	var before_metrics := usage_metrics.count("auto_scene_edits")
	_scene("place", GAME, _placement("AddedCoin"))
	await _settle()
	_expect(usage_metrics.count("auto_scene_edits") == before_metrics + 1, "live placement plus automatic saving reports one committed scene edit")
	_expect(scene.has_node("Platforms/Moving/AddedCoin"), "scripted resource-bearing placement must happen without Trust/Apply clicks")
	var placement_results: Array = controller.message_history.filter(func(message): return message.get("tool_call_id") == "place" and message.get("role") == "tool")
	_expect(controller._proposals.get("place", {}).get("status") == "saved_editor", "an initially clean native level must save automatically: " + str(placement_results))
	_expect(not (GAME in EditorInterface.get_unsaved_scenes()), "automatic saving must leave the level clean")
	_scene("move", GAME, {"operation": "set_property", "node_path": "./Platforms/Moving", "property_name": "position", "value": {"type": "Vector2", "x": 100, "y": 120}})
	await _settle()
	_expect(usage_metrics.count("auto_scene_edits") == before_metrics + 2, "native transform and save count once without receipt double-counting")
	_expect(scene.get_node("Platforms/Moving").position == Vector2(100, 120) and controller._proposals.get("move", {}).get("status") == "saved_editor", "native transforms share autonomous application and saving")
	await _finish_turn()
	_expect(controller._startup_check.status == "passed" and service.launches == 1 and not service.is_running(), "saved automatic editor changes receive one applicable final startup check: " + controller._startup_check.summary())
	_expect(cards["place"]._revert_button.text == "Undo" and not cards["place"]._validation_label.visible, "native results use compact details and Undo")
	controller.revert_edit("move")
	await _settle()
	_expect(scene.get_node("Platforms/Moving").position == Vector2(90, 110), "explicit inverse Undo preserves the added asset")
	EditorInterface.save_scene_as(GAME, false)
	await _settle()
	var coin := scene.get_node("Coins/Coin")
	var added := scene.get_node("Platforms/Moving/AddedCoin")
	controller.send_user_message("Remove the added coin, keep the original. Do not run the game.")
	_scene("remove_shared", GAME, {"operation": "remove_node", "node_path": "./Platforms/Moving/AddedCoin"})
	await _settle()
	_expect(controller._proposals.get("remove_shared", {}).get("status") == "saved_editor"
		and scene.get_node("Coins/Coin") == coin and not scene.has_node("Platforms/Moving/AddedCoin")
		and FileAccess.get_file_as_string(GAME).contains(COIN) and not cards.remove_shared._cleanup_button.visible,
		"removal saves shared resources still reachable through the other instance")
	await _finish_turn()
	controller.revert_edit("remove_shared")
	await _settle()
	_expect(scene.get_node_or_null("Platforms/Moving/AddedCoin") == added and GAME in EditorInterface.get_unsaved_scenes(),
		"the inverse restores the native instance without auto-saving")
	EditorInterface.save_scene_as(GAME, false)
	await _settle()
	var original := _hash(GAME)
	var manager := EditorInterface.get_editor_undo_redo()
	manager.create_action("Earlier user tint", UndoRedo.MERGE_DISABLE, scene)
	manager.add_do_property(scene, "modulate", Color(0.5, 0.8, 1))
	manager.add_undo_property(scene, "modulate", scene.modulate)
	manager.commit_action()
	controller.send_user_message("Place another asset on the platform.")
	_scene("dirty", GAME, _placement("SecondAsset"))
	await _finish_turn()
	_expect(scene.has_node("Platforms/Moving/SecondAsset") and scene.modulate == Color(0.5, 0.8, 1) and _hash(GAME) == original, "earlier dirty work is preserved and never automatically saved")
	_expect(controller._startup_check.status == "blocked" and controller._startup_check.reason_code == "unsaved_editor_state" and service.launches == 1, "dirty scenes wait for save without a false startup pass")
	var check := CheckCard.new()
	root.add_child(check)
	check.configure(controller._startup_check.snapshot())
	_expect(check._badge.text == "Waiting for save", "save-related blocking uses the softer truthful qualification")
	check.queue_free()
	controller.revert_edit("dirty")
	await _settle()
	_expect(not scene.has_node("Platforms/Moving/SecondAsset") and scene.modulate == Color(0.5, 0.8, 1), "Undo removes only the automatic addition, keeping the user's tint")


func _failure_paths() -> void:
	var revoke := func(_turn, proposal):
		if proposal["id"] == "revoked" and proposal.get("_auto_apply", false): controller.set_auto_apply_enabled(false)
	controller.edit_proposed.connect(revoke)
	controller.send_user_message("Add an asset. Do not run the game.")
	_scene("revoked", GAME, _placement("RevokedAsset"))
	_expect(controller._pending_change_id == "revoked" and not scene.has_node("Platforms/Moving/RevokedAsset"), "revocation from UI callbacks cannot load/apply a scripted asset")
	controller.resolve_edit("revoked", controller._active_turn_id, false)
	await _finish_turn()
	controller.edit_proposed.disconnect(revoke)
	_expect(controller.set_project_auto_apply_enabled(true), "a fresh explicit user action can enable the session grant")
	var stop := StopPreparation.new()
	stop.owner_controller = controller
	controller.tools_script = stop
	controller.send_user_message("Add an asset. Do not run the game.")
	_scene("stop", GAME, _placement("StoppedAsset"))
	await _settle()
	_expect(not controller.is_busy() and not scene.has_node("Platforms/Moving/StoppedAsset") and str(controller.message_history.back().get("content", "")).count("- propose_scene_changes: cancelled") == 1, "Stop after script preparation disposes candidates and checkpoints one cancellation")
	controller.tools_script = Tools
	for failure_behavior in ["fail_prepared", "cancel_prepared", "revoke_prepared", "independent_prepared"]:
		if not controller.project_auto_apply_enabled(): controller.set_project_auto_apply_enabled(true)
		behavior = failure_behavior
		var old := FileAccess.get_file_as_string(NOTES)
		controller.send_user_message("Edit the notes. Do not run the game.")
		_call(failure_behavior, "apply_patch", {"filepath": NOTES, "base_hash": old.sha256_text(), "edits": [{"start_line": 1, "end_line": 1, "replacement": "# Candidate"}]})
		await _settle()
		var receipt_count := str(controller.message_history.back().get("content", "")).count("- apply_patch: cancelled") if failure_behavior == "cancel_prepared" else _results(failure_behavior)
		_expect(receipt_count == 1 and not FileAccess.get_file_as_string(NOTES).contains("Candidate"), "pre-write failure/cancel/revoke/conflict preserves one outcome: " + failure_behavior)
		if controller.is_busy(): await _finish_turn()
		_expect(not controller._proposals.has(failure_behavior) and controller._pending_change_id.is_empty(), "cancelled/failed proposals never regain edit authority")
	behavior = ""
	if not controller.project_auto_apply_enabled(): controller.set_project_auto_apply_enabled(true)
	var before_stop := FileAccess.get_file_as_string(NOTES)
	behavior = "cancel_after"
	controller.send_user_message("Edit and stop after committing. Do not run the game.")
	_call("cancel_after", "apply_patch", {"filepath": NOTES, "base_hash": before_stop.sha256_text(), "edits": [{"start_line": 1, "end_line": 1, "replacement": "# Committed before Stop"}]})
	await _settle()
	var stopped_checkpoint := str(controller.message_history.back().get("content", ""))
	_expect(not controller.is_busy() and FileAccess.get_file_as_string(NOTES).contains("Committed before Stop") and stopped_checkpoint.count("- apply_patch: applied") == 1, "Stop during final checkpoint persistence retains the true committed outcome exactly once")
	behavior = ""
	controller.set_mode(0)
	_expect(not controller.set_project_auto_apply_enabled(true), "Plan cannot acquire the project grant")
	controller.send_user_message("Read only")
	_scene("plan", GAME, _placement("PlanAsset"))
	await _finish_turn()
	_expect(not scene.has_node("Platforms/Moving/PlanAsset") and _results("plan") == 1, "direct Plan mutation stays denied")
	controller.set_mode(1)
	_expect(prepared_count >= 10, "actual pre-write persistence was exercised")


func _other_native_operations() -> void:
	# The permission belongs to supported project operations, not a coin type.
	EditorInterface.save_scene_as(GAME, false)
	await _settle()
	var native_path := "res://automatic_marker.tscn"
	_write(native_path, '[gd_scene format=3]\n[node name="MarkerAsset" type="Node2D"]\n[node name="Marker" type="Marker2D" parent="."]\n')
	controller.send_user_message("Place a marker asset. Do not run the game.")
	var operation := _placement("MarkerAsset")
	operation["child_scene_path"] = native_path
	operation["child_hash"] = _hash(native_path)
	_scene("marker", GAME, operation)
	await _finish_turn()
	_expect(scene.get_node_or_null("Platforms/Moving/MarkerAsset/Marker") is Marker2D and controller._proposals.get("marker", {}).get("status") == "saved_editor", "native assets share the same automatic placement/save policy")
	EditorInterface.open_scene_from_path(ATTACH)
	await _settle()
	EditorInterface.save_scene_as(ATTACH, false)
	controller.send_user_message("Attach a script in the editor. Do not run the game.")
	_scene("live_attach", ATTACH, {"operation": "attach_script", "node_path": ".", "script_path": SCRIPT, "script_hash": _hash(SCRIPT)})
	await _finish_turn()
	_expect(EditorInterface.get_edited_scene_root().get_script() is GDScript and controller._proposals.get("live_attach", {}).get("status") == "saved_editor", "live script attachment prepares, applies and saves without a second permission")
	controller.send_user_message("Detach that script. Do not run the game.")
	_scene("live_detach", ATTACH, {"operation": "detach_script", "node_path": ".", "script_path": SCRIPT, "script_hash": _hash(SCRIPT)})
	await _finish_turn()
	_expect(EditorInterface.get_edited_scene_root().get_script() == null and controller._proposals.get("live_detach", {}).get("status") == "saved_editor", "live script detachment follows the same policy")
	var control_path := "res://automatic_control.tscn"
	_write(control_path, '[gd_scene format=3]\n[node name="UI" type="Node2D"]\n[node name="Canvas" type="Control" parent="."]\nlayout_mode = 0\noffset_right = 800.0\noffset_bottom = 600.0\n[node name="Panel" type="Control" parent="Canvas"]\nlayout_mode = 1\nanchors_preset = 15\nanchor_right = 1.0\nanchor_bottom = 1.0\noffset_left = 20.0\noffset_top = 30.0\noffset_right = -20.0\noffset_bottom = -30.0\ngrow_horizontal = 2\ngrow_vertical = 2\n')
	EditorInterface.open_scene_from_path(control_path)
	await _settle()
	EditorInterface.save_scene_as(control_path, false)
	controller.send_user_message("Adjust the UI layout. Do not run the game.")
	_scene("control", control_path, {"operation": "set_property", "node_path": "./Canvas/Panel", "property_name": "anchor_left", "value": {"type": "float", "value": 0.25}})
	await _finish_turn()
	var control_results: Array = controller.message_history.filter(func(message): return message.get("tool_call_id") == "control" and message.get("role") == "tool")
	_expect(EditorInterface.get_edited_scene_root().get_node("Canvas/Panel").anchor_left == 0.25 and controller._proposals.get("control", {}).get("status") == "saved_editor", "supported Control layout shares automatic Undo and clean saving: " + str(control_results))
	EditorInterface.open_scene_from_path(GAME)
	await _settle()
	scene = EditorInterface.get_edited_scene_root() as Node2D
	EditorInterface.save_scene_as(GAME, false)
	await _settle()
	var before := _hash(GAME)
	controller.send_user_message("Add an asset with a failed save checkpoint. Do not run the game.")
	behavior = "fail_editor_save"
	_scene("save_checkpoint", GAME, _placement("SavePendingAsset"))
	await _finish_turn()
	_expect(scene.has_node("Platforms/Moving/SavePendingAsset") and _hash(GAME) == before and not controller.auto_apply_enabled(), "a failed pre-save checkpoint preserves the completed native edit but authorizes no disk save")
	controller.revert_edit("save_checkpoint")
	await _settle()
	behavior = ""
	controller.set_project_auto_apply_enabled(true)
	controller.send_user_message("Prepare an unopened recovery fixture. Do not run the game.")
	_call("recovery_scene", "propose_scene_changes", {"scene_path": RECOVERY, "base_hash": "", "operations": [{"operation": "create_scene", "root_type": "Node2D", "root_name": "Recovery"}]})
	_scene("recovery_attach", RECOVERY, {"operation": "attach_script", "node_path": ".", "script_path": SCRIPT, "script_hash": _hash(SCRIPT)})
	_scene("recovery_detach", RECOVERY, {"operation": "detach_script", "node_path": ".", "script_path": SCRIPT, "script_hash": _hash(SCRIPT)})
	await _finish_turn()


func _historical_recovery() -> void:
	Config.set_project_edit_default(false)
	controller.set_auto_apply_enabled(false)
	var stored: Dictionary = store.load_session(session["id"])
	_expect(controller.start_new_session() and controller.restore_script_changes(stored.get("script_changes", [])) and controller.restore_project_changes(stored.get("project_changes", [])), "old and project checkpoints restore independently")
	_expect(not controller.auto_apply_enabled(), "history records never restore permission")
	var detached := {}
	for record in stored["project_changes"]:
		if record["filepath"] == RECOVERY and record["kind"] == "scene": detached = record
	if detached.is_empty():
		_expect(false, "the attachment recovery record must exist")
		return
	controller.inspect_script_change(detached["id"])
	controller.revert_edit(detached["id"])
	_expect(FileAccess.get_file_as_string(RECOVERY).contains("automatic_script.gd"), "historical scene recovery restores exact original bytes without loading scripts")
	var main := {}
	for record in stored["project_changes"]:
		if record["kind"] == "main_scene": main = record
	if not main.is_empty():
		controller.inspect_script_change(main["id"])
		controller.revert_edit(main["id"])
		_expect(_hash("res://project.godot") == main["old_hash"], "historical configuration recovery restores exact bytes and live state")
	await _stacked_settings_recovery()


func _stacked_settings_recovery() -> void:
	var path := "res://project.godot"
	var setting := "display/window/size/viewport_width"
	var original := FileAccess.get_file_as_bytes(path)
	var width: int = ProjectSettings.get_setting(setting)
	_expect(controller.set_project_auto_apply_enabled(true), "authorize the two independent settings checkpoints")
	var checkpoints: Array[String] = []
	for increment in [131, 151]:
		var id := "viewport_" + str(increment)
		controller.send_user_message("Review the next viewport width. Do not run the game.")
		_call(id, "propose_project_settings_changes", {"base_hash": _hash(path),
			"changes": [{"setting_path": setting, "value": width + increment}]})
		await _finish_turn()
		_expect(ProjectSettings.get_setting(setting) == width + increment, "the staged viewport edit synchronizes live state")
		checkpoints.append(controller._proposals.get(id, {}).get("_checkpoint_id", ""))
	var stored: Dictionary = store.load_session(session["id"])
	_expect(controller.start_new_session() and controller.restore_project_changes(stored["project_changes"]), "restore both settings checkpoints from actual saved History")
	if checkpoints.any(func(id): return id.is_empty()): return
	var after_first: PackedByteArray = str(controller._project_change_records[checkpoints[0]]["new_content"]).to_utf8_buffer()
	_expect(not controller.recovered_script_change(checkpoints[0]).get("exact_applied_state", true), "the older checkpoint was initially ineligible")
	controller.revert_edit(checkpoints[0])
	_expect(ProjectSettings.get_setting(setting) == width + 151, "the older checkpoint cannot rewind the newer setting")
	controller.revert_edit(checkpoints[1])
	_expect(ProjectSettings.get_setting(setting) == width + 131 and FileAccess.get_file_as_bytes(path) == after_first,
		"reverting the latest checkpoint exposes the earlier exact applied state")
	ProjectSettings.set_setting(setting, width + 121)
	controller.revert_edit(checkpoints[0])
	_expect(ProjectSettings.get_setting(setting) == width + 121 and FileAccess.get_file_as_bytes(path) == after_first,
		"fresh recovery eligibility still preserves an independently changed live setting")
	ProjectSettings.set_setting(setting, width + 131)
	controller.revert_edit(checkpoints[0])
	_expect(ProjectSettings.get_setting(setting) == width and FileAccess.get_file_as_bytes(path) == original,
		"the next explicit Revert refreshes eligibility and restores the original live setting and bytes")


func _checkpoint(record: Dictionary) -> bool:
	if record["status"] == "prepared" and behavior == "fail_prepared": return false
	if record["status"] == "prepared" and record.get("kind") == "editor_save" and behavior == "fail_editor_save": return false
	var collection := "project_changes" if Journal.valid_id(record["id"]) else "script_changes"
	var records: Array = session.get(collection, []).duplicate(true)
	var replaced := false
	for index in records.size():
		if records[index]["id"] == record["id"]:
			records[index] = record
			replaced = true
			break
	if not replaced: records.append(record)
	var candidate := session.duplicate(true)
	candidate[collection] = records
	candidate["clean"] = false
	var result: Dictionary = store.save_session(candidate)
	if not result.get("success", false): return false
	session = result["session"]
	if record["status"] == "applied" and behavior == "cancel_after": controller.cancel_current_request()
	if record["status"] == "prepared":
		prepared_count += 1
		var durable: Dictionary = store.load_session(session["id"])
		_expect(durable[collection][-1]["old_content"] == record["old_content"] and _hash(record["filepath"]) == record["old_hash"] if record["existed"] else not FileAccess.file_exists(record["filepath"]), "the checkpoint must be durable before any disk write")
		if behavior == "cancel_prepared": controller.cancel_current_request()
		elif behavior == "revoke_prepared": controller.set_auto_apply_enabled(false)
		elif behavior == "independent_prepared": _write(record["filepath"], "# Independent owner work\n")
	return true


func _review(turn: int, proposal: Dictionary) -> void:
	if proposal["kind"] == "file_patch": return
	if not cards.has(proposal["id"]):
		var card
		match str(proposal["kind"]):
			"input_map": card = InputCard.new()
			"project_settings": card = SettingsCard.new()
			"main_scene": card = MainCard.new()
			_: card = SceneCard.new()
		root.add_child(card)
		card.position = Vector2(20, 20)
		card.size.x = 300
		card.action_requested.connect(func(id, action):
			if action == "revert": controller.revert_edit(id)
			else: controller.resolve_edit(id, turn, action == "apply"))
		cards[proposal["id"]] = card
	cards[proposal["id"]].configure(proposal)


func _scene(id: String, path: String, operation: Dictionary) -> void:
	_call(id, "propose_scene_changes", {"scene_path": path, "base_hash": _hash(path), "operations": [operation]})


func _placement(name: String) -> Dictionary:
	return {"operation": "instantiate_child_scene", "parent_path": "./Platforms/Moving", "node_name": name, "child_scene_path": COIN, "child_hash": _hash(COIN), "position": {"type": "Vector2", "x": 0, "y": -11}}


func _call(id: String, name: String, args: Dictionary) -> void:
	api.complete({"content": "", "tool_calls": [{"id": id, "type": "function", "function": {"name": name, "arguments": JSON.stringify(args)}}]})


func _finish_turn() -> void:
	if not controller.is_busy(): return
	var preparation_deadline := Time.get_ticks_msec() + 10000
	while not controller._pending_change_id.is_empty() and controller._proposals.get(controller._pending_change_id, {}).get("_auto_apply", false) and Time.get_ticks_msec() < preparation_deadline: await process_frame
	if not controller._pending_change_id.is_empty():
		_expect(false, "automatic operation unexpectedly requires review: " + controller._pending_change_id)
		controller.resolve_edit(controller._pending_change_id, controller._active_turn_id, false)
	api.complete({"content": "Done."})
	var deadline := Time.get_ticks_msec() + 10000
	while controller.is_busy() and Time.get_ticks_msec() < deadline: await process_frame
	_expect(not controller.is_busy(), "the synthetic turn must complete within its bound")
	await _settle()


func _results(id: String) -> int:
	return controller.message_history.filter(func(message): return message.get("role") == "tool" and message.get("tool_call_id") == id).size()


func _hash(path: String) -> String: return FileAccess.get_file_as_string(path).sha256_text() if FileAccess.file_exists(path) else ""


func _write(path: String, content: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(content)
	file.close()


func _settle() -> void:
	for frame in 12: await process_frame
	while EditorInterface.get_resource_filesystem().is_scanning(): await process_frame
	for frame in 4: await process_frame


func _expect(value: bool, message: String) -> void:
	if not value: failures.append(message)
