extends SceneTree

# Executed using the current Godot binary in a private minimal project. The
# updater copies this trusted installer and update_package.gd before handoff.
# It has no addon/editor/account dependencies and never executes staged code.
const COMMIT_TIMEOUT_MS := 15000
const MAX_INTENT_BYTES := 32 * 1024
var package


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	package = load(get_script().resource_path.get_base_dir().path_join("update_package.gd"))
	var arguments := OS.get_cmdline_user_args()
	var manual := arguments.size() == 2 and arguments[0] == "--recover"
	var intent = {"project": arguments[1], "parent_pid": 0, "headless": false, "operation": "recover", "old_hash": "", "new_hash": ""} if manual else _read_intent()
	if typeof(intent) != TYPE_DICTIONARY or intent.size() != 6 or typeof(intent.get("project")) != TYPE_STRING or intent["project"].length() > 4096 or typeof(intent.get("parent_pid")) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(float(intent["parent_pid"])) or (intent["parent_pid"] <= 0 and not manual) or intent["parent_pid"] > 2147483647 or intent["parent_pid"] != floorf(intent["parent_pid"]) or typeof(intent.get("headless")) != TYPE_BOOL or intent.get("operation") not in ["install", "recover"] or typeof(intent.get("old_hash")) != TYPE_STRING or typeof(intent.get("new_hash")) != TYPE_STRING:
		quit(1)
		return
	var project: String = intent["project"]
	var owned: Dictionary = package.owned_workspace(project)
	if not owned.get("success", false):
		quit(1)
		return
	var root: String = owned["root"]
	var windows_guard
	var catalog := {}
	var version := ""
	var probe := Callable()
	if OS.get_name() == "Windows":
		windows_guard = load(get_script().resource_path.get_base_dir().path_join("windows_update_guard.gd"))
		if windows_guard == null:
			quit(1)
			return
		catalog = package.read_json("res://native_helpers.json", 8192)
		version = str(ProjectSettings.get_setting("application/config/version", ""))
		probe = Callable(windows_guard, "state").bind(catalog, version)
	var parent_pid := int(intent["parent_pid"])
	if manual:
		var locked: Dictionary = await package.acquire_lock(project, OS.get_process_id(), probe)
		if not locked.get("success", false):
			quit(1)
			return
	elif package.inspect_lock(root).get("pid", -1) != parent_pid:
		quit(1)
		return
	var ready := true
	if intent["operation"] == "install":
		ready = package.inspect_tree(project.path_join("addons/orca"), intent["old_hash"]).get("success", false) and package.inspect_tree(root.path_join("staged"), intent["new_hash"]).get("success", false)
	else:
		var transaction: Dictionary = package.read_json(root.path_join("transaction.json"), 4096)
		ready = transaction.get("format") == package.FORMAT and (package.inspect_tree(root.path_join("backup"), str(transaction.get("old_hash", "invalid"))).get("success", false) or package.inspect_tree(project.path_join("addons/orca"), str(transaction.get("old_hash", "invalid"))).get("success", false))
	var windows_watch := {}
	if ready and not manual and windows_guard != null:
		windows_watch = await windows_guard.watch_parent(parent_pid, catalog, version)
		ready = not windows_watch.is_empty()
	var previous_pid := OS.get_process_id() if manual else parent_pid
	if not ready or package.inspect_lock(root).get("pid", -1) != previous_pid \
			or not package.write_json(root.path_join("worker.json"), {"pid": OS.get_process_id(), "state": "waiting"}) \
			or not package.write_json(root.path_join("lock/owner.json"), {"pid": OS.get_process_id()}):
		if not windows_watch.is_empty():
			windows_guard.close(windows_watch)
		if manual:
			package.release_lock(root, OS.get_process_id())
		quit(1)
		return
	print("READY")
	# The live editor sends this only after its final state and History checks.
	if not manual and not await _receive_commit(root, windows_guard, windows_watch):
		quit(1)
		return
	# The editor can now close its private pipe. Report through the local result.
	var parent_exited := true
	if not windows_watch.is_empty():
		parent_exited = await windows_guard.confirmed_exit(windows_watch)
	elif not manual:
		var deadline := Time.get_ticks_msec() + 60000
		while package.process_alive(parent_pid):
			if Time.get_ticks_msec() >= deadline:
				parent_exited = false
				break
			await create_timer(0.25).timeout
	if package.inspect_lock(root).get("pid", -1) != OS.get_process_id():
		quit(1) # A different lock owner may have taken over.
		return
	if not parent_exited:
		_cancel_owned(root, "Could not confirm that the editor exited in time. The addon was not replaced.")
		quit(1)
		return
	var result: Dictionary = package.install(project, intent["old_hash"], intent["new_hash"]) if intent["operation"] == "install" else package.recover(project)
	if not result.get("success", false):
		# A crash/IO failure between directory moves may still have a recoverable
		# original. Recovery refuses unknown/modified current or backup bytes.
		var restored: Dictionary = package.recover(project)
		if restored.get("success", false):
			result["restored"] = true
	package.write_json(root.path_join("result.json"), result)
	package.write_json(root.path_join("worker.json"), {"pid": 0, "state": "finished"})
	package.release_lock(root, OS.get_process_id())
	if DirAccess.dir_exists_absolute(project.path_join("addons/orca")):
		var args := PackedStringArray(["--editor", "--path", project])
		if intent["headless"]:
			args.append("--headless")
		var pid := 0
		if OS.get_name() in ["Linux", "macOS"]:
			# The reopened editor must not inherit the installer's closed private
			# stdout/stderr pipes. This fixed shell program does no payload eval;
			# executable/project are separate quoted positional arguments.
			var command := "exec \"$1\" --editor --path \"$2\" </dev/null >/dev/null 2>&1"
			if intent["headless"]:
				command = "exec \"$1\" --headless --editor --path \"$2\" </dev/null >/dev/null 2>&1"
			pid = OS.create_process("/bin/sh", PackedStringArray(["-c", command, "orca-reopen", OS.get_executable_path(), project]))
		else:
			pid = OS.create_process(OS.get_executable_path(), args)
		if pid <= 0:
			package.write_json(root.path_join("result.json"), package.failure("Update completed, but Godot could not reopen the project. Reopen it manually."))
	quit(0 if result.get("success", false) else 1)


func _receive_commit(root: String, windows_guard, windows_watch: Dictionary) -> bool:
	var reader := Thread.new()
	var started := reader.start(_read_commit) == OK
	var deadline := Time.get_ticks_msec() + COMMIT_TIMEOUT_MS
	while started and reader.is_alive() and Time.get_ticks_msec() < deadline:
		await process_frame
	var stalled := started and reader.is_alive()
	if started and not stalled and reader.wait_to_finish() == true:
		return true
	if not windows_watch.is_empty():
		windows_guard.close(windows_watch)
	_cancel_owned(root, "The editor did not commit the updater handoff. The addon was not replaced.")
	if stalled:
		# Public stdin reads are blocking. End only this installer rather than
		# joining a pipe reader whose owner has stopped responding.
		OS.kill(OS.get_process_id())
	return false


static func _read_commit() -> bool:
	# Windows may return a short read padded to the requested buffer length.
	for expected in "COMMIT\n".to_ascii_buffer():
		var byte := OS.read_buffer_from_stdin(1)
		if byte.is_empty() or byte[0] != expected:
			return false
	return true


static func _read_intent() -> Variant:
	var line := PackedByteArray()
	for index in MAX_INTENT_BYTES:
		var byte := OS.read_buffer_from_stdin(1)
		if byte.is_empty():
			return null
		if byte[0] == 10:
			var text := line.get_string_from_utf8()
			var parser := JSON.new()
			return parser.data if text.to_utf8_buffer() == line and parser.parse(text) == OK else null
		line.append(byte[0])
	return null


func _cancel_owned(root: String, message: String) -> void:
	if package.inspect_lock(root).get("pid", -1) != OS.get_process_id():
		return
	package.write_json(root.path_join("result.json"), package.failure(message))
	package.write_json(root.path_join("worker.json"), {"pid": 0, "state": "cancelled"})
	package.release_lock(root, OS.get_process_id())
