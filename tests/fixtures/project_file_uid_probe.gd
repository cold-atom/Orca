extends SceneTree


func _initialize() -> void:
	var arguments := OS.get_cmdline_user_args()
	if arguments.size() == 2 and ResourceUID.get_id_path(ResourceUID.text_to_id(arguments[0])) == arguments[1]:
		print("UID cache: PASS")
		quit()
	else:
		quit(1)
