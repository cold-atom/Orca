@tool
extends RefCounted

# Explicit Windows updater only. This script and its two dependencies can also
# run in the private installer project. Never initialize a credential service.
const Helper = preload("native_helper_service.gd")
const Package = preload("update_package.gd")
const START_MS := 5000


static func _start(pid: int, catalog: Dictionary, version: String, watch: bool) -> Dictionary:
	if OS.get_name() != "Windows" or pid <= 0 or pid > 2147483647:
		return {}
	var checked := Helper.normalize_catalog(catalog, version)
	for entry in checked.get("helpers", []):
		if entry.platform != "windows" or entry.architecture != Engine.get_architecture_name(): continue
		var exe := OS.get_data_dir().path_join("Orca/native").path_join(entry.sha256).path_join(entry.asset)
		if not Helper.verify_file(exe, entry): return {}
		return OS.execute_with_pipe(exe, ["--watch-update-pid" if watch else "--update-pid", str(pid)], false)
	return {}


static func close(child: Dictionary) -> void:
	if child.is_empty(): return
	if OS.is_process_running(child.pid): OS.kill(child.pid) # Only our own observer.
	child.stdio.close()
	child.stderr.close()
	child.clear()


static func _wait(child: Dictionary, timeout: int) -> Package.ProcessState:
	if child.is_empty(): return Package.ProcessState.UNKNOWN
	var deadline := Time.get_ticks_msec() + timeout
	while OS.is_process_running(child.pid) and Time.get_ticks_msec() < deadline:
		await Engine.get_main_loop().process_frame
	var code := OS.get_process_exit_code(child.pid)
	# A killed/failed observer's exit status alone is never evidence of exit.
	var receipt: PackedByteArray = child.stdio.get_buffer(32) if code in [41, 42] else PackedByteArray()
	close(child)
	if code == 41 and receipt == "RUNNING\n".to_ascii_buffer(): return Package.ProcessState.RUNNING
	if code == 42 and receipt == "EXITED\n".to_ascii_buffer(): return Package.ProcessState.EXITED
	return Package.ProcessState.UNKNOWN


static func state(pid: int, catalog: Dictionary, version: String) -> Package.ProcessState:
	return await _wait(_start(pid, catalog, version, false), START_MS)


static func watch_parent(pid: int, catalog: Dictionary, version: String) -> Dictionary:
	var child := _start(pid, catalog, version, true)
	if child.is_empty(): return {}
	var deadline := Time.get_ticks_msec() + START_MS
	var output := PackedByteArray()
	while OS.is_process_running(child.pid) and Time.get_ticks_msec() < deadline:
		output.append_array(child.stdio.get_buffer(32))
		if output == "WATCHING\n".to_ascii_buffer(): return child
		if output.size() >= 9: break
		await Engine.get_main_loop().process_frame
	close(child)
	return {}


static func confirmed_exit(watch: Dictionary) -> bool:
	return await _wait(watch, 60000) == Package.ProcessState.EXITED
