@tool
extends "res://tests/editor_test_case.gd"

const Harness = preload("res://tests/startup_verification_editor_test.gd")
const Tools = preload("res://addons/orca/scripts/tools.gd")
const Reader = preload("res://addons/orca/scripts/saved_scene_transform.gd")
const SceneCard = preload("res://addons/orca/scripts/scene_change_card.gd")
const Localization = preload("res://addons/orca/scripts/localization.gd")
const GAME := "res://instance_game.tscn"
const COIN := "res://instance_coin.tscn"
const OTHER := "res://instance_other.tscn"
const COIN_SOURCE := '''[gd_scene load_steps=10 format=3]
[ext_resource type="Script" path="res://instance_coin.gd" id="script"]
[ext_resource type="Texture2D" path="res://instance_coin.png" id="image"]
[ext_resource type="AudioStream" path="res://instance_coin.wav" id="sound"]
[sub_resource type="AtlasTexture" id="atlas"]
atlas = ExtResource("image")
region = Rect2(0, 0, 16, 16)
[sub_resource type="SpriteFrames" id="frames"]
animations = [{"frames": [{"duration": 1.0, "texture": SubResource("atlas")}], "loop": true, "name": &"default", "speed": 10.0}]
[sub_resource type="CircleShape2D" id="shape"]
radius = 5.0
[sub_resource type="Animation" id="reset"]
length = 0.001
tracks/0/type = "value"
tracks/0/path = NodePath("AnimatedSprite2D:visible")
tracks/0/keys = {"times": PackedFloat32Array(0), "transitions": PackedFloat32Array(1), "update": 1, "values": [true]}
[sub_resource type="Animation" id="pickup"]
length = 0.2
tracks/0/type = "value"
tracks/0/path = NodePath("PickupSound:playing")
tracks/0/keys = {"times": PackedFloat32Array(0), "transitions": PackedFloat32Array(1), "update": 1, "values": [true]}
tracks/1/type = "method"
tracks/1/path = NodePath(".")
tracks/1/keys = {"times": PackedFloat32Array(0.1), "transitions": PackedFloat32Array(1), "values": [{"args": [], "method": &"queue_free"}]}
[sub_resource type="AnimationLibrary" id="library"]
_data = {"RESET": SubResource("reset"), "pickup": SubResource("pickup")}
[node name="Coin" type="Area2D"]
collision_mask = 2
script = ExtResource("script")
[node name="AnimatedSprite2D" type="AnimatedSprite2D" parent="."]
sprite_frames = SubResource("frames")
autoplay = "default"
[node name="CollisionShape2D" type="CollisionShape2D" parent="."]
shape = SubResource("shape")
[node name="PickupSound" type="AudioStreamPlayer2D" parent="."]
stream = ExtResource("sound")
[node name="AnimationPlayer" type="AnimationPlayer" parent="."]
libraries = {"": SubResource("library")}
[connection signal="body_entered" from="." to="." method="_on_body_entered"]
'''
const GAME_SOURCE := '''[gd_scene format=3]
[ext_resource type="PackedScene" path="res://instance_coin.tscn" id="coin"]
[ext_resource type="PackedScene" path="res://instance_platform.tscn" id="platform"]
[ext_resource type="Script" path="res://instance_manager.gd" id="manager"]
[sub_resource type="TileSet" id="tiles"]
tile_size = Vector2i(16, 16)
[node name="Game" type="Node2D"]
[node name="GameManager" type="Node" parent="."]
unique_name_in_owner = true
script = ExtResource("manager")
[node name="Tiles" type="TileMapLayer" parent="."]
tile_set = SubResource("tiles")
[node name="Coins" type="Node" parent="."]
[node name="Coin" parent="Coins" instance=ExtResource("coin")]
position = Vector2(30, 40)
[node name="Platforms" type="Node" parent="."]
[node name="Moving" parent="Platforms" instance=ExtResource("platform")]
position = Vector2(90, 110)
[node name="ExistingCoin" parent="Platforms/Moving" instance=ExtResource("coin")]
position = Vector2(-1, -11)
[node name="Slime" type="Node2D" parent="Platforms/Moving"]
position = Vector2(25, -10)
'''
var failures := PackedStringArray()
var controller: Harness.TestController
var api: Harness.TestApi
var cards := {}
var reviews: Array = []


func _init() -> void: call_deferred("_run")


func _run() -> void:
	await _settle()
	_write(COIN, COIN_SOURCE)
	_write(GAME, GAME_SOURCE)
	_write(OTHER, '[gd_scene format=3]\n[node name="Other" type="Node2D"]\n')
	_write("res://instance_platform.tscn", '[gd_scene format=3]\n[node name="Platform" type="AnimatableBody2D"]\n[node name="Visual" type="Node2D" parent="."]\n')
	_write("res://instance_manager.gd", "extends Node\nvar score := 0\nfunc add_point() -> void:\n\tscore += 1\n")
	_write("res://instance_coin.gd", "extends Area2D\n@onready var game_manager: Node = %GameManager\n@onready var animation_player: AnimationPlayer = $AnimationPlayer\nfunc _on_body_entered(_body) -> void:\n\tgame_manager.add_point()\n\tanimation_player.play(\"pickup\")\n")
	var image := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	image.fill(Color.GOLD)
	_expect(image.save_png("res://instance_coin.png") == OK, "native PNG fixture must be created")
	var sound := AudioStreamWAV.new()
	sound.format = AudioStreamWAV.FORMAT_8_BITS
	sound.mix_rate = 22050
	var samples := PackedByteArray()
	samples.resize(128)
	samples.fill(128)
	sound.data = samples
	_expect(sound.save_to_wav("res://instance_coin.wav") == OK, "native WAV fixture must be created")
	EditorInterface.get_resource_filesystem().scan()
	await _settle()
	_test_saved_lifecycle()
	await _test_rapid_revert_during_scan()
	EditorInterface.open_scene_from_path(GAME)
	await _settle()
	var scene := EditorInterface.get_edited_scene_root() as Node2D
	_expect(scene != null and scene.get_node_or_null("Platforms/Moving/ExistingCoin") is Area2D, "real coin/level resources must load in Godot")
	if scene == null:
		_finish()
		return
	EditorInterface.save_scene_as(GAME, false)
	await _settle()
	var original := FileAccess.get_file_as_string(GAME)
	var coin_bytes := FileAccess.get_file_as_string(COIN)
	var previous := scene.get_node("Coins/Coin") as Node2D
	var manager := EditorInterface.get_editor_undo_redo()
	manager.create_action("Earlier unsaved game work", UndoRedo.MERGE_DISABLE, scene)
	manager.add_do_property(previous, "position", Vector2(35, 45))
	manager.add_undo_property(previous, "position", previous.position)
	manager.add_do_property(scene, "modulate", Color(0.7, 0.8, 0.9, 1))
	manager.add_undo_property(scene, "modulate", scene.modulate)
	manager.commit_action()
	await _settle()
	controller = Harness.TestController.new()
	root.add_child(controller)
	(get_parent() as EditorPlugin).scene_saved.connect(controller.record_editor_scene_save)
	api = Harness.TestApi.new()
	controller.set_api_client_for_testing(api)
	controller.edit_proposed.connect(_on_proposal)
	controller.edit_resolved.connect(func(id, status, message):
		if cards.has(id): cards[id].set_status(status, message))
	controller.set_mode(0)
	controller.send_user_message("Inspect the coin placement")
	_call("plan", _arguments("PlanCoin"))
	_expect(not cards.has("plan") and not scene.has_node("Platforms/Moving/PlanCoin"), "Plan must deny instance placement")
	api.complete({"content": "Read only."})
	await _settle()
	controller.set_mode(1)
	controller.set_auto_apply_enabled(true)
	EditorInterface.open_scene_from_path(OTHER)
	await _settle()
	var other_scene := EditorInterface.get_edited_scene_root() as Node2D
	manager.create_action("Earlier unsaved other tab", UndoRedo.MERGE_DISABLE, other_scene)
	manager.add_do_property(other_scene, "position", Vector2(8, 9))
	manager.add_undo_property(other_scene, "position", Vector2.ZERO)
	manager.commit_action()
	_test_preflight_does_not_focus(other_scene)
	controller.send_user_message("Add a matching coin over the moving platform. Do not run the game.")
	_call("place", _arguments("AddedCoin"))
	await _settle()
	_expect(EditorInterface.get_edited_scene_root() == scene and other_scene.position == Vector2(8, 9), "placement must focus the existing Game tab without losing background unsaved work")
	_expect(cards.has("place") and cards["place"]._apply_button.text == "Trust and Prepare", "script Auto apply must still wait for explicit instance Trust")
	_expect(not scene.has_node("Platforms/Moving/AddedCoin") and FileAccess.get_file_as_string(GAME) == original, "preliminary Trust review must not attach or save anything")
	if not cards.has("place"):
		api.complete({"content": "Placement failed."})
		_finish()
		return
	for locale in Localization.LOCALES:
		Localization.select_language(locale)
		for width in [220, 300, 700]:
			cards["place"].size.x = width
			await process_frame
			await process_frame
			_expect(cards["place"].get_combined_minimum_size().x <= width + 1, "instance trust review must fit narrow translated docks")
	Localization.select_language("en")
	cards["place"]._apply_button.pressed.emit()
	await _settle()
	_expect(cards["place"]._apply_button.text == "Apply in editor" and not scene.has_node("Platforms/Moving/AddedCoin"), "Trust must prepare off-tree and then wait for separate Apply")
	_expect(reviews.size() >= 2 and not reviews[-1].has("_editor_transaction") and not reviews[-1].has("reference_hashes") and not reviews[-1].has("trust_binding"), "review copies must not contain live objects or dependency/trust authority")
	cards["place"]._apply_button.pressed.emit()
	await _settle()
	var added := scene.get_node_or_null("Platforms/Moving/AddedCoin") as Area2D
	_expect(added != null, "Apply must add the real linked coin instance: " + str(controller.message_history))
	if added == null:
		api.complete({"content": "Placement failed."})
		_finish()
		return
	_expect(added.position == Vector2(0, -11) and added.owner == scene and added.get_node("AnimatedSprite2D").owner == added, "placement must retain local position, level ownership and internal prefab ownership")
	_expect(added.scene_file_path == COIN and added.get_node("AnimatedSprite2D").sprite_frames is SpriteFrames and added.get_node("CollisionShape2D").shape is CircleShape2D and added.get_node("PickupSound").stream is AudioStreamWAV, "animation/image/collision/audio resources must remain native and linked")
	_expect(added.get_node("AnimationPlayer").has_animation("pickup") and added.get_signal_connection_list("body_entered").size() == 1, "pickup animation and persistent self-signal must survive placement")
	_expect(previous.position == Vector2(35, 45) and scene.modulate == Color(0.7, 0.8, 0.9, 1) and scene.has_node("Platforms/Moving/Slime"), "earlier unsaved edits and other platform children must remain intact")
	_expect(FileAccess.get_file_as_string(GAME) == original and FileAccess.get_file_as_string(COIN) == coin_bytes and GAME in EditorInterface.get_unsaved_scenes(), "editor Apply must not save the level or modify the source coin")
	var history := manager.get_history_undo_redo(manager.get_object_history_id(scene))
	history.undo()
	await _settle()
	_expect(not scene.has_node("Platforms/Moving/AddedCoin") and previous.position == Vector2(35, 45), "native Undo removes only the new instance")
	history.redo()
	await _settle()
	_expect(scene.get_node_or_null("Platforms/Moving/AddedCoin") == added and added.owner == scene and added.get_node("AnimatedSprite2D").owner == added, "native Redo restores the same linked subtree and ownership")
	api.complete({"content": "Added in editor; save pending."})
	await _settle()
	_expect(not controller.is_busy() and controller._startup_check.status == "skipped", "no-run instance completion must remain explicitly untested")
	EditorInterface.save_scene_as(GAME, false)
	await _settle()
	var transaction = controller._proposals.get("place", {}).get("_editor_transaction")
	_expect(transaction != null and not transaction._observed_saved_hash.is_empty(), "public save signal must bind the actual linked-instance serialization")
	if transaction != null:
		_expect(transaction.matches_saved_startup(FileAccess.get_file_as_string(GAME), controller._editor_save_receipts.get(GAME, {})), "a saved live placement must supply source-bound startup evidence")
	_run_runtime_check()
	controller.revert_edit("place")
	await _settle()
	_expect(not scene.has_node("Platforms/Moving/AddedCoin") and previous.position == Vector2(35, 45), "Revert after saving must remove only the added coin and preserve earlier work")
	history.undo()
	await _settle()
	_expect(scene.get_node_or_null("Platforms/Moving/AddedCoin") == added and added.owner == scene, "inverse action must itself support native Undo")
	history.redo()
	await _settle()
	EditorInterface.save_scene_as(GAME, false)
	await _settle()
	await _test_review_conflicts(scene)
	await _test_cancel_and_reject(scene)
	_test_native_only(scene)
	for card in cards.values(): card.queue_free()
	cards.clear()
	controller.queue_free()
	controller = null
	await _settle()
	_finish()


func _test_saved_lifecycle() -> void:
	var original := FileAccess.get_file_as_string(GAME)
	var proposal := Tools.prepare_reviewed_change("propose_scene_changes", "saved", _arguments("SavedCoin"))
	_expect(proposal.get("success", false) and proposal.get("scene_validation") == "scene_instance" and not proposal.has("application_strategy"), "a scripted/resource-bearing closed level must prepare without loading it: " + str(proposal.get("error", "")))
	if not proposal.get("success", false): return
	_expect(FileAccess.get_file_as_string(GAME) == original, "saved preparation must preserve original bytes")
	_expect(Tools.apply_reviewed_change(proposal).begins_with("Applied"), "saved instance insertion must apply")
	var saved := Reader.parse_source(FileAccess.get_file_as_string(GAME))
	_expect(saved.get("success", false) and saved["nodes"].has("./Platforms/Moving/SavedCoin"), "the saved child must remain a real instance beneath the existing platform root")
	_write(COIN, COIN_SOURCE + "\n; later child-only change\n")
	_expect(Tools.revert_reviewed_change(proposal).begins_with("Reverted") and FileAccess.get_file_as_string(GAME) == original, "exact saved Revert must not depend on unchanged child assets")
	_write(COIN, COIN_SOURCE)
	var stale := Tools.prepare_reviewed_change("propose_scene_changes", "stale", _arguments("StaleCoin"))
	_write(COIN, COIN_SOURCE + "\n; stale\n")
	_expect(Tools.apply_reviewed_change(stale).begins_with("Error:") and FileAccess.get_file_as_string(GAME) == original, "child drift must fail before any level write")
	_write(COIN, COIN_SOURCE)
	var crlf_path := "res://instance_crlf.tscn"
	_write(crlf_path, GAME_SOURCE.replace("\n", "\r\n"))
	var arguments := _arguments("CrLfCoin")
	arguments["scene_path"] = crlf_path
	arguments["base_hash"] = FileAccess.get_file_as_string(crlf_path).sha256_text()
	var crlf := Tools.prepare_reviewed_change("propose_scene_changes", "crlf", arguments)
	_expect(crlf.get("success", false) and not str(crlf.get("new_content", "")).replace("\r\n", "").contains("\n"), "saved insertion must preserve CRLF consistently")
	_expect(not Tools.prepare_reviewed_change("propose_scene_changes", "legacy", _arguments("LegacyCoin"), true, false).get("success", true), "a legacy Cloud contract must deny new placement parameters at runtime")


func _test_preflight_does_not_focus(other: Node) -> void:
	var bad := "res://instance_bad.tscn"
	_write(bad, COIN_SOURCE.replace('type="CircleShape2D"', 'type="GDScript"'))
	var arguments := _arguments("BadCoin")
	arguments["operations"][0]["child_scene_path"] = bad
	arguments["operations"][0]["child_hash"] = FileAccess.get_file_as_string(bad).sha256_text()
	var proposal := Tools.prepare_reviewed_change("propose_scene_changes", "bad", arguments)
	_expect(not proposal.get("success", true) and not str(proposal.get("error", "")).contains("close") and EditorInterface.get_edited_scene_root() == other, "full child preflight must identify unsupported resources before requesting/changing tabs")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(bad))


func _test_rapid_revert_during_scan() -> void:
	await _settle()
	var scan_controller := Harness.TestController.new()
	root.add_child(scan_controller)
	var scan_api := Harness.TestApi.new()
	scan_controller.set_api_client_for_testing(scan_api)
	scan_controller.edit_proposed.connect(func(turn, proposal): scan_controller.resolve_edit(proposal["id"], turn, true))
	var filesystem := EditorInterface.get_resource_filesystem()
	var original := FileAccess.get_file_as_string(GAME)
	for index in 3:
		var id := "scan_" + str(index)
		scan_controller.send_user_message("Place a saved fixture coin without running the game.")
		scan_api.complete({"content": "", "tool_calls": [_wire_call(id, _arguments("ScannedCoin"))]})
		scan_api.complete({"content": "Placed the coin."})
		var active := FileAccess.get_file_as_string(GAME)
		_expect(active.contains("ScannedCoin") and not scan_controller.is_busy(), "the reviewed saved placement commits before the rapid Revert")
		if not filesystem.is_scanning(): filesystem.scan()
		_expect(filesystem.is_scanning(), "the rapid Revert overlaps a real Godot editor scan")
		scan_controller.revert_edit(id)
		_expect(FileAccess.get_file_as_string(GAME) == active and scan_controller._proposals.get(id, {}).get("status") == "revert_failed",
			"a user Revert during a scan preserves the applied bytes and remains retryable")
		await _settle()
		if index == 2:
			var independent := active + "\n; saved independently during the wait\n"
			_write(GAME, independent)
			scan_controller.revert_edit(id)
			_expect(FileAccess.get_file_as_string(GAME) == independent,
				"Revert rechecks the saved bytes after a scan and preserves an independent save")
			_write(GAME, active)
			break
		if scan_controller._proposals.has(id): scan_controller.revert_edit(id)
		_expect(FileAccess.get_file_as_string(GAME) == original and not scan_controller._proposals.has(id),
			"an explicit retry refreshes the file checks and restores the original bytes after the scan")
		await _settle()
	_write(GAME, original)
	scan_controller.queue_free()


func _test_review_conflicts(scene: Node2D) -> void:
	var proposal := Tools.prepare_reviewed_change("propose_scene_changes", "conflict", _arguments("ConflictCoin"))
	_expect(proposal.get("success", false), "conflict review must prepare")
	if not proposal.get("success", false): return
	var manager := EditorInterface.get_editor_undo_redo()
	manager.create_action("Intervening branch", UndoRedo.MERGE_DISABLE, scene)
	manager.add_do_property(scene, "position", Vector2(1, 2))
	manager.add_undo_property(scene, "position", scene.position)
	manager.commit_action()
	var history := manager.get_history_undo_redo(manager.get_object_history_id(scene))
	history.undo()
	var promoted := Tools.promote_scene_instance_trust(proposal, func(): return true)
	_expect(not promoted.get("success", true) and not scene.has_node("Platforms/Moving/ConflictCoin"), "Undo cannot revive a stale structural review or discard a replaced redo branch")
	proposal["_editor_transaction"].dispose_pending()
	EditorInterface.save_scene_as(GAME, false)
	await _settle()
	var candidate := Tools.prepare_reviewed_change("propose_scene_changes", "drift", _arguments("DriftCoin"))
	if not candidate.get("success", false):
		_expect(false, "source-drift review must prepare")
		return
	var ready := Tools.promote_scene_instance_trust(candidate, func(): return true)
	_expect(ready.get("success", false), "trusted source-drift fixture must prepare")
	if ready.get("success", false):
		_write(COIN, COIN_SOURCE + "\n; external drift\n")
		ready["_editor_authorization"] = func(): return true
		_expect(Tools.apply_reviewed_change(ready).begins_with("Conflict:") and not scene.has_node("Platforms/Moving/DriftCoin"), "source drift after Trust must invalidate exact Apply")
		_write(COIN, COIN_SOURCE)
		ready["_editor_transaction"].dispose_pending()


func _test_cancel_and_reject(scene: Node) -> void:
	for stage in ["trust", "candidate"]:
		controller.send_user_message("Add a coin. Do not run the game.")
		var id: String = "reject_" + stage
		_call(id, _arguments("Rejected" + stage))
		await _settle()
		if cards.has(id):
			if stage == "candidate": cards[id]._apply_button.pressed.emit()
			cards[id]._reject_button.pressed.emit()
			await _settle()
		_expect(not scene.has_node("Platforms/Moving/Rejected" + stage) and _tool_results(id) == 1, "Reject at either stage must leave the level intact and settle one matching tool result")
		api.complete({"content": "Rejected."})
		await _settle()
	controller.send_user_message("Add a coin and read the script. Do not run the game.")
	api.complete({"content": "", "tool_calls": [_wire_call("invalid_batch", _arguments("InvalidBatchCoin")), {"id": "batch_read", "type": "function", "function": {"name": "read_file", "arguments": '{"filepath":"res://instance_coin.gd"}'}}]})
	await _settle()
	_expect(not cards.has("invalid_batch") and not scene.has_node("Platforms/Moving/InvalidBatchCoin"), "a mutation/read batch must retain the standalone-mutation guard")
	_call("cancel_instance", _arguments("CancelledCoin"))
	await _settle()
	if cards.has("cancel_instance"): cards["cancel_instance"]._apply_button.pressed.emit()
	controller.cancel_current_request()
	await _settle()
	_expect(not controller.is_busy() and not scene.has_node("Platforms/Moving/CancelledCoin") and str(controller.message_history.back().get("content", "")).count("- propose_scene_changes: cancelled") == 1, "Stop after Trust must release the off-tree candidate and checkpoint the cancellation once")


func _run_runtime_check() -> void:
	var output: Array = []
	var code := OS.execute(OS.get_executable_path(), PackedStringArray(["--headless", "--path", ProjectSettings.globalize_path("res://"), "--script", "res://tests/scene_instance_runtime_test.gd", "--quit-after", "300"]), output, true)
	_expect(code == 0 and str(output).contains("scene_instance_runtime_test: PASS") and not str(output).contains("SCRIPT ERROR:") and not str(output).contains("ERROR:") and not str(output).contains("WARNING:"), "saved coin must actually initialize, award a point and execute pickup removal: " + str(output))


func _test_native_only(scene: Node) -> void:
	var asset := "res://instance_native.tscn"
	_write(asset, '[gd_scene format=3]\n[node name="Native" type="Node2D"]\n[node name="Marker" type="Marker2D" parent="."]\n')
	var arguments := _arguments("NativeAsset")
	arguments["operations"][0]["child_scene_path"] = asset
	arguments["operations"][0]["child_hash"] = FileAccess.get_file_as_string(asset).sha256_text()
	var proposal := Tools.prepare_reviewed_change("propose_scene_changes", "native_only", arguments)
	_expect(proposal.get("success", false) and proposal.get("approval_stage") == "candidate", "a native-only live child must prepare without script trust")
	if not proposal.get("success", false): return
	_expect(Tools.apply_reviewed_change(proposal).begins_with("Error:"), "native-only placement still requires exact Apply authorization")
	proposal["_editor_authorization"] = func(): return true
	_expect(Tools.apply_reviewed_change(proposal).begins_with("Applied in editor:") and scene.get_node_or_null("Platforms/Moving/NativeAsset/Marker") is Marker2D, "native-only placement must retain its linked subtree")
	_expect(Tools.revert_reviewed_change(proposal).begins_with("Reverted in editor:") and not scene.has_node("Platforms/Moving/NativeAsset"), "native-only inverse must remove only the reviewed addition")


func _on_proposal(turn: int, proposal: Dictionary) -> void:
	reviews.append(proposal.duplicate(true))
	if not cards.has(proposal["id"]):
		var card := SceneCard.new()
		root.add_child(card)
		card.position = Vector2(20, 20)
		card.size.x = 300
		card.action_requested.connect(func(id, action): controller.resolve_edit(id, turn, action == "apply"))
		cards[proposal["id"]] = card
	cards[proposal["id"]].configure(proposal)


func _arguments(name: String) -> Dictionary:
	return {"scene_path": GAME, "base_hash": FileAccess.get_file_as_string(GAME).sha256_text(), "operations": [{"operation": "instantiate_child_scene", "parent_path": "./Platforms/Moving", "node_name": name, "child_scene_path": COIN, "child_hash": FileAccess.get_file_as_string(COIN).sha256_text(), "position": {"type": "Vector2", "x": 0, "y": -11}}]}


func _wire_call(id: String, arguments: Dictionary) -> Dictionary:
	return {"id": id, "type": "function", "function": {"name": "propose_scene_changes", "arguments": JSON.stringify(arguments)}}


func _call(id: String, arguments: Dictionary) -> void:
	api.complete({"content": "", "tool_calls": [_wire_call(id, arguments)]})


func _tool_results(id: String) -> int:
	return controller.message_history.filter(func(message): return message.get("role") == "tool" and message.get("tool_call_id") == id).size()


func _settle() -> void:
	for frame in 12: await process_frame
	var deadline := Time.get_ticks_msec() + 10000
	while EditorInterface.get_resource_filesystem().is_scanning() and Time.get_ticks_msec() < deadline: await process_frame
	for frame in 4: await process_frame


func _write(path: String, content: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(content)
	file.close()


func _expect(value: bool, message: String) -> void:
	if not value: failures.append(message)


func _finish() -> void:
	for failure in failures: printerr("scene_instance_editor_test: ", failure)
	print("scene_instance_editor_test: %d failures" % failures.size())
	quit(0 if failures.is_empty() else 1)
