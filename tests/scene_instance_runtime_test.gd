extends SceneTree

var scene: Node


func _init() -> void: call_deferred("_run")


func _run() -> void:
	var packed := ResourceLoader.load("res://instance_game.tscn", "PackedScene") as PackedScene
	if packed == null:
		quit(1)
		return
	scene = packed.instantiate()
	root.add_child(scene)
	await process_frame
	var coin := scene.get_node_or_null("Platforms/Moving/AddedCoin") as Area2D
	var manager := scene.get_node("GameManager")
	if coin == null or coin.scene_file_path != "res://instance_coin.tscn" or coin.get_node("CollisionShape2D").shape is not CircleShape2D or coin.get_signal_connection_list("body_entered").size() != 1 or manager.get("score") != 0:
		await _finish(false)
		return
	var body := Node2D.new()
	coin.call("_on_body_entered", body)
	body.free()
	var passed: bool = manager.get("score") == 1 and coin.get_node("AnimationPlayer").is_playing()
	await create_timer(0.4).timeout
	passed = passed and not is_instance_valid(coin) and scene.has_node("Platforms/Moving/ExistingCoin") and scene.has_node("Coins/Coin")
	await _finish(passed)


func _finish(passed: bool) -> void:
	if is_instance_valid(scene): scene.queue_free()
	await process_frame
	print("scene_instance_runtime_test: PASS" if passed else "scene_instance_runtime_test: FAIL")
	quit(0 if passed else 1)
