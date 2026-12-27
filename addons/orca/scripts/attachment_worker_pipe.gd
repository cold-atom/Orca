@tool
extends RefCounted

var _process := {}
var _thread: Thread
var _generation := 0


func exchange(source: PackedByteArray, args: PackedByteArray, executable: String, flag: String,
		magic: String, max_json: int, max_png: int, deadline_ms: int, tree: SceneTree, authorized: Callable) -> Dictionary:
	if not authorized.is_valid() or not authorized.call():
		return {"cancelled": true}
	if _thread != null:
		return {}
	# Blocking pipe IO belongs to this thread. The companion is a single
	# offline process with its own watchdog and no subprocesses.
	_process = OS.execute_with_pipe(executable, [flag], true)
	if _process.is_empty(): return {}
	_thread = Thread.new()
	if _thread.start(_transfer.bind(_process["stdio"], source, args, magic, max_json, max_png)) != OK:
		stop()
		return {}
	var generation := _generation
	var deadline := Time.get_ticks_msec() + deadline_ms
	var exit_code := -1
	while generation == _generation and authorized.is_valid() and authorized.call() and Time.get_ticks_msec() < deadline:
		if not _thread.is_alive():
			exit_code = OS.get_process_exit_code(_process["pid"])
			if exit_code != -1: break
		await tree.process_frame
	if generation != _generation: return {"cancelled": true}
	if not authorized.is_valid() or not authorized.call():
		stop()
		return {"cancelled": true}
	if exit_code != 0:
		stop()
		return {}
	var reply: Dictionary = _thread.wait_to_finish()
	_thread = null
	_close_process()
	return reply


func stop() -> void:
	_generation += 1
	# Kill only the exact process we launched. Its exit releases blocking IO
	# before joining the thread or closing our end of either pipe.
	var pid: int = _process.get("pid", 0)
	if pid > 0 and OS.is_process_running(pid):
		OS.kill(pid)
	if _thread != null:
		if _thread.is_started(): _thread.wait_to_finish()
		_thread = null
	_close_process()


func _close_process() -> void:
	for key in ["stdio", "stderr"]:
		var pipe = _process.get(key)
		if pipe is FileAccess and pipe.is_open(): pipe.close()
	_process.clear()


static func _transfer(pipe: FileAccess, source: PackedByteArray, args: PackedByteArray,
		magic: String, max_json: int, max_png: int) -> Dictionary:
	var header := magic.to_ascii_buffer()
	header.resize(12)
	header.encode_u32(4, args.size())
	header.encode_u32(8, source.size())
	if not pipe.store_buffer(header) or not pipe.store_buffer(args):
		return {}
	for offset in range(0, source.size(), 65536):
		if not pipe.store_buffer(source.slice(offset, offset + 65536)):
			return {}
	header = _read_exact(pipe, 12)
	if header.size() != 12 or header.slice(0, 4).get_string_from_ascii() != magic: return {}
	var json_size := header.decode_u32(4)
	var image_size := header.decode_u32(8)
	if json_size < 2 or json_size > max_json or image_size > max_png: return {}
	var json := _read_exact(pipe, json_size)
	var image := _read_exact(pipe, image_size)
	if json.size() != json_size or image.size() != image_size or not pipe.get_buffer(1).is_empty(): return {}
	return {"json": json, "png": image}


static func _read_exact(pipe: FileAccess, count: int) -> PackedByteArray:
	var result := PackedByteArray()
	while result.size() < count:
		var chunk := pipe.get_buffer(mini(count - result.size(), 65536))
		if chunk.is_empty(): return PackedByteArray()
		result.append_array(chunk)
	return result
