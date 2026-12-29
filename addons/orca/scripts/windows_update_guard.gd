@tool
extends RefCounted

# Explicit Windows updater only. The private runner can use the verified cache
# without initializing a credential service or starting any downloads.
const Helper = preload("native_helper_service.gd")
const Package = preload("update_package.gd")
const START_MS := 5000
const WATCH_MS := 60000


static func _start(pid: int, catalog: Dictionary, version: String, watch: bool) -> Dictionary:
	if OS.get_name() != "Windows" or pid <= 0 or pid > 2147483647:
		return {}
	var entry := Helper._platform_entry(Helper.normalize_catalog(catalog, version), Helper.CREDENTIAL_PREFIX)
	var executable := Helper._verified_executable(Helper._entry_path(Helper._default_cache_root(), entry), entry)
	return OS.execute_with_pipe(executable, ["--watch-update-pid" if watch else "--update-pid", str(pid)], false) \
		if not executable.is_empty() else {}


static func close(child: Dictionary) -> void:
	if child.is_empty():
		return
	if OS.is_process_running(child.pid):
		OS.kill(child.pid) # Only the observer we started.
	child.stdio.close()
	child.stderr.close()
	child.clear()


static func _wait(child: Dictionary, timeout: int) -> Package.ProcessState:
	if child.is_empty():
		return Package.ProcessState.UNKNOWN
	var deadline := Time.get_ticks_msec() + timeout
	while OS.is_process_running(child.pid) and Time.get_ticks_msec() < deadline:
		await Engine.get_main_loop().process_frame
	var code := OS.get_process_exit_code(child.pid)
	# Losing or killing the observer is not evidence of editor exit.
	var receipt: PackedByteArray = child.stdio.get_buffer(32) if code in [41, 42] else PackedByteArray()
	close(child)
	if code == 41 and receipt == "RUNNING\n".to_ascii_buffer():
		return Package.ProcessState.RUNNING
	if code == 42 and receipt == "EXITED\n".to_ascii_buffer():
		return Package.ProcessState.EXITED
	return Package.ProcessState.UNKNOWN


static func state(pid: int, catalog: Dictionary, version: String) -> Package.ProcessState:
	return await _wait(_start(pid, catalog, version, false), START_MS)


static func watch_parent(pid: int, catalog: Dictionary, version: String) -> Dictionary:
	var child := _start(pid, catalog, version, true)
	if child.is_empty():
		return {}
	var deadline := Time.get_ticks_msec() + START_MS
	var output := PackedByteArray()
	while OS.is_process_running(child.pid) and Time.get_ticks_msec() < deadline:
		output.append_array(child.stdio.get_buffer(32))
		if output == "WATCHING\n".to_ascii_buffer():
			return child
		if output.size() >= 9:
			break
		await Engine.get_main_loop().process_frame
	close(child)
	return {}


static func confirmed_exit(watch: Dictionary) -> bool:
	return await _wait(watch, WATCH_MS) == Package.ProcessState.EXITED
