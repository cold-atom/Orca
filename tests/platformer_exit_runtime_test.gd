extends SceneTree

# Independent assertions against the saved level, not model-generated evidence.
func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	# This input fixture does not exercise audio; stop the music autoload so
	# the dummy mixer has time to release its MP3 playback before exit.
	var music := root.get_node_or_null("Music") as AudioStreamPlayer2D
	if music != null: music.stop()
	if change_scene_to_file("res://scenes/game.tscn") != OK:
		_fail("Level 1 did not load")
		return
	await scene_changed
	var level := current_scene
	var player := level.get_node("Player") as CharacterBody2D
	var manager := level.get_node("GameManager")
	var door := level.get_node_or_null("ExitDoor/Door") as Area2D
	if door == null or door.get_node_or_null("Label") == null or not InputMap.has_action("Interact") or not door.get_node("Sprite2D").is_visible_in_tree():
		_fail("The saved door, prompt, sprite, or Input Map binding is missing")
		return
	var label := door.get_node("Label") as Label
	_reset_player(player, door.global_position)
	await _steps(4)
	_key(KEY_E, true)
	await _steps(3)
	_key(KEY_E, false)
	if current_scene != level or manager.score != 0 or not label.visible or label.text != "Need 3 more coins.":
		_fail("An empty balance did not remain locked nearby")
		return
	# Move the fixture to the ground-row pickups, then let the actual player
	# body overlap each coin. Never call an implementation handler directly.
	var positions: Array[Vector2] = []
	for coin in level.get_node("Coins").get_children():
		if coin.position.y == 216 and coin.position.x <= 248: positions.append(coin.global_position)
	positions.sort_custom(func(a: Vector2, b: Vector2): return a.x < b.x)
	if positions.size() < 4:
		_fail("Ground row does not contain enough fixture coins")
		return
	for index in range(4):
		_reset_player(player, positions[index])
		await _steps(4)
		if index == 1:
			_reset_player(player, door.global_position)
			await _steps(4)
			_key(KEY_E, true)
			await _steps(3)
			_key(KEY_E, false)
			if current_scene != level or manager.score != 2 or label.text != "Need 1 more coin.":
				_fail("At two coins the door should show one remaining and reject E")
				return
	if manager.score != 4:
		_fail("Four real pickups did not update the score exactly once each: " + str(manager.score))
		return
	_key(KEY_E, true)
	await _steps(4)
	if current_scene != level or manager.score != 4:
		_fail("E outside the door area activated the exit")
		return
	_key(KEY_D, true)
	for _index in range(100):
		await physics_frame
		if current_scene != level or door.overlaps_body(player): break
	_key(KEY_D, false)
	if current_scene != level or not door.overlaps_body(player):
		_fail("Walking right from the ground coin row did not reach the door")
		return
	await _steps(3)
	var before_purchase: int = manager.score
	_key(KEY_E, true, true)
	await _steps(3)
	if current_scene != level or before_purchase < 4 or manager.score != before_purchase or not label.visible or label.text != "Press E to enter Level 2.":
		_fail("Walking in with a held key did not leave the ready door inactive")
		return
	_key(KEY_E, false)
	var outgoing: Array[int] = []
	manager.tree_exiting.connect(func(): outgoing.append(manager.score))
	_key(KEY_E, true)
	await _steps(12)
	_key(KEY_E, false)
	if current_scene == null or current_scene.scene_file_path != "res://scenes/level2.tscn" or outgoing != [before_purchase - 3] or current_scene.get_node("GameManager").score != 0:
		_fail("A fresh nearby E press did not spend exactly three and load Level 2 once")
		return
	# Let the owned scene and any deferred node/tween cleanup settle before exit.
	unload_current_scene()
	for _index in range(4): await process_frame
	print("platformer_exit_runtime_test: PASS")
	quit(0)


func _steps(count: int) -> void:
	for _index in range(count): await physics_frame


func _reset_player(player: CharacterBody2D, position: Vector2) -> void:
	player.global_position = position
	player.velocity = Vector2.ZERO


func _key(code: Key, pressed: bool, echo: bool = false) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = pressed
	event.echo = echo
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _fail(message: String) -> void:
	printerr("platformer_exit_runtime_test: ", message)
	quit(1)
