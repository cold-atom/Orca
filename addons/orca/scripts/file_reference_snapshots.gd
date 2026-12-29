@tool
extends Node

signal lost

const Helper = preload("res://addons/orca/scripts/native_helper_service.gd")
const PYTHON := "/usr/bin/python3"
const BROKER := "res://addons/orca/native/file_reference_snapshots.py"
const BROKER_SHA256 := "8248801d3a13127e541763d53e15dca1b019aa03d4d1738a43a59280a36d75c8"
const MAX_COMMAND := 256 * 1024
const REVIEW_OPERATIONS := ["review_job", "review_resource"]
const REVIEW_TIMEOUT_MS := 25000

var _pipes := {}
var _out := PackedByteArray()
var _in := PackedByteArray()
var _drop := {}
var _frozen := {}
var _serial := 0
var _active := 0
var _deadline := 0
var _operation := ""
var _status := ""
var _progress := Callable()
var _cancelled := false
var _manifest := {}
var _runtime_issue := ""
var _probing := false
var _probe_bytes_pending := -1
var _authorized := Callable()
var _next_gate := 0
var _pending_gate := 0
var _helper: Helper
var _download_guard := Callable()


func _ready() -> void:
	set_process(false)
	if Engine.is_editor_hint():
		_helper = Helper.new(false, true)
		add_child(_helper)


static func supported() -> bool:
	if not Engine.is_editor_hint():
		return false
	if _linux_broker_available():
		return true
	var catalog := Helper.normalize_catalog(Helper.Package.read_json(Helper.CATALOG, 8192), Helper._installed_version())
	return not Helper._platform_entry(catalog, Helper.ANALYSIS_PREFIX).is_empty()


static func _linux_broker_available() -> bool:
	return OS.get_name() == "Linux" and FileAccess.file_exists(PYTHON) and FileAccess.file_exists(BROKER)


func portable_available() -> bool:
	return is_instance_valid(_helper) and not _helper.entry.is_empty()


func portable_needs_download() -> bool:
	# Presence is enough for UI disclosure. Every launch verifies the actual
	# cached bytes and fails closed if they have been replaced or damaged.
	return portable_available() and not FileAccess.file_exists(_helper._target())


func portable_size_bytes() -> int:
	return int(_helper.entry["size"]) if portable_available() else 0


func download_worker(authorized: Callable) -> bool:
	if busy() or probing() or not portable_needs_download() or not authorized.is_valid() or not authorized.call():
		return false
	_runtime_issue = "download"
	if not _helper.automatic_downloads_enabled():
		return false
	_download_guard = authorized
	set_process(true)
	var installed := await _helper.prepare(authorized)
	_download_guard = Callable()
	set_process(false)
	return installed


func busy() -> bool:
	return _active != 0 or not _download_guard.is_null()


func probing() -> bool:
	return _probing


func check_alive() -> void:
	if not _pipes.is_empty() and not OS.is_process_running(int(_pipes["pid"])):
		close(false)
		lost.emit()


func observe(entries: Array) -> String:
	return await _exchange({"op": "select", "entries": entries}, 5000)


func freeze(token: String, progress: Callable) -> String:
	var result := await _exchange({"op": "freeze", "token": token}, 31000, progress)
	if result == "ok":
		_frozen[token] = true
	return result


func has_frozen_revision(token: String) -> bool:
	return is_inside_tree() and not is_queued_for_deletion() and _frozen.has(token) \
		and not _pipes.is_empty() and OS.is_process_running(int(_pipes["pid"]))


func runtime_manifest() -> Dictionary:
	if _manifest.is_empty() or _pipes.is_empty() or not is_inside_tree() or is_queued_for_deletion() \
			or not OS.is_process_running(int(_pipes["pid"])):
		return {}
	return _manifest


func runtime_issue() -> String:
	return _runtime_issue


func check_runtime() -> bool:
	if _probing or busy() or not supported() or (not portable_available() and not OS.has_feature("x86_64")):
		return false
	if portable_available() and portable_needs_download():
		_runtime_issue = "download"
		return false
	_probing = true
	_manifest = {}
	_runtime_issue = ""
	_probe_bytes_pending = -1
	var status := await _exchange({"op": "probe"}, REVIEW_TIMEOUT_MS)
	# A lost reply after the complete command was written may leave the
	# supervisor's cleanup unconfirmed. Keep malformed replies fail-closed.
	_runtime_issue = "cleanup" if _probe_bytes_pending == 0 else "self_test"
	if portable_available() and status == "unavailable" and _probe_bytes_pending < 0:
		_runtime_issue = "worker"
	_probing = false
	var parser := JSON.new()
	if not status.begins_with("{") or parser.parse(status) != OK or not parser.data is Dictionary:
		return false
	var proof: Dictionary = parser.data
	if proof.has("issue"):
		if proof.size() == 1 and proof["issue"] is String and proof["issue"] in ["packages", "controls", "self_test", "cleanup"]:
			_runtime_issue = proof["issue"]
		return false
	if not proof.get("tools") is Array or "python3" not in proof["tools"] \
			or not proof.get("version") is String or not proof.get("sha256") is String:
		return false
	if portable_available() and proof["sha256"] != _helper.entry["sha256"]:
		_runtime_issue = "worker"
		return false
	var runner := {"runtime_id": "python3", "version": proof["version"], "sha256": proof["sha256"]}
	var versions := {}
	for name in proof["tools"]:
		if not name is String:
			return false
		versions[name] = proof["version"]
	runner.make_read_only()
	versions.make_read_only()
	proof["tools"].make_read_only()
	_manifest = {"runner": runner, "tools": proof["tools"], "versions": versions}
	_manifest.make_read_only()
	_runtime_issue = ""
	return true


func run_reviewed_job(launch: Dictionary, authorized: Callable, progress: Callable) -> Dictionary:
	var job: Dictionary = launch["job"]
	var command := {"op": "review_job", "runner": launch["runner"]["sha256"],
		"program": job["program"], "program_sha256": job["program_sha256"],
		"arguments": job["arguments"], "output_kind": job["output_kind"]}
	if launch.has("input_revisions"):
		command["revisions"] = launch["input_revisions"]
	else:
		command["revision"] = launch["input_revision"]
	if launch.has("dependency"):
		command["library"] = launch["dependency"]["library"]
	return await _reviewed_exchange(command, authorized, progress)


func fetch_reviewed_resource(record: Dictionary, authorized: Callable, progress: Callable) -> Dictionary:
	if runtime_manifest().is_empty():
		return {"status": "stale"}
	var command := {"op": "review_resource", "runner": _manifest["runner"]["sha256"],
		"kind": "documentation" if record.has("topic") else "dependency", "key": record.get("topic", record.get("id"))}
	return await _reviewed_exchange(command, authorized, progress)


func _reviewed_exchange(command: Dictionary, authorized: Callable, progress: Callable) -> Dictionary:
	if busy() or runtime_manifest().is_empty() or not authorized.is_valid() or not authorized.call():
		return {"status": "rejected", "reason": "stale"}
	_authorized = authorized
	_next_gate = 1
	_pending_gate = 0
	var status := await _exchange(command, REVIEW_TIMEOUT_MS, progress)
	_authorized = Callable()
	_pending_gate = 0
	var report: Variant = JSON.parse_string(status) if status.begins_with("{") else null
	if report is Dictionary:
		return report
	return {"status": "unconfirmed" if command["op"] == "review_job" else "invalid_response"}


func _review_gate(stage: int) -> void:
	if not busy() or _cancelled:
		return
	if not _authorized.is_valid() or not _authorized.call():
		_cancelled = true
		_pending_gate = 0
		if not _queue({"op": "review_stop", "serial": _active}):
			close()
			lost.emit()
	elif stage == _next_gate:
		_pending_gate = stage


func _exchange(command: Dictionary, timeout: int, progress := Callable()) -> String:
	if busy() or not _start():
		return "unavailable"
	_flush_drops()
	_serial += 1
	var serial := _serial
	command["serial"] = serial
	if not _queue(command):
		return "unavailable"
	_active = serial
	_operation = command["op"]
	if _operation == "probe":
		_probe_bytes_pending = _out.size()
	_progress = progress
	_status = ""
	_cancelled = false
	_deadline = Time.get_ticks_msec() + timeout
	while is_inside_tree() and _active == serial and _status.is_empty():
		await get_tree().process_frame
	if _active != serial:
		return "unavailable"
	var result := _status
	# If the last chunk beat Cancel, discard that just-completed snapshot.
	# The caller never treats a cancelled operation as newly ready.
	if _cancelled and _operation == "freeze" and result == "ok":
		forget([command["token"]])
		result = "discarded"
	_active = 0
	_progress = Callable()
	_flush_drops()
	return result


func forget(tokens: Array) -> void:
	if _pipes.is_empty():
		return
	for token in tokens:
		if token is String and not token.is_empty():
			_frozen.erase(token)
			_drop[token] = true
	if not busy() or _operation == "freeze" or _operation in REVIEW_OPERATIONS:
		_flush_drops()


func _flush_drops() -> void:
	if not _drop.is_empty() and _queue({"op": "drop", "serial": 0, "tokens": _drop.keys()}):
		_drop.clear()


func cancel_freeze() -> void:
	if busy() and _operation == "freeze" and not _cancelled:
		_cancelled = true
		_queue({"op": "cancel", "serial": _active})


func _storage_directory() -> String:
	return ProjectSettings.globalize_path("user://").trim_suffix("/")


func _start() -> bool:
	if not _pipes.is_empty():
		return true
	if not supported():
		return false
	if portable_available():
		var executable := _helper.executable()
		if executable.is_empty():
			return false
		_pipes = OS.execute_with_pipe(executable, PackedStringArray(), false)
	elif _linux_broker_available():
		_pipes = _launch_linux_broker()
	if _pipes.is_empty():
		return false
	if _queue({"version": 1, "project": ProjectSettings.globalize_path("res://").trim_suffix("/"), "storage": _storage_directory()}):
		return true
	close()
	return false


func _launch_linux_broker() -> Dictionary:
	# Source installations without a portable companion retain the original
	# pinned broker. Never switch away from a failed portable launch.
	var file := FileAccess.open(BROKER, FileAccess.READ)
	if file == null or file.get_length() > 24 * 1024:
		return {}
	var code := file.get_buffer(24 * 1024)
	file.close()
	var digest := HashingContext.new()
	digest.start(HashingContext.HASH_SHA256)
	digest.update(code)
	if digest.finish().hex_encode() != BROKER_SHA256:
		return {}
	# Execute the verified bytes directly; there is no second path open, PATH
	# lookup, shell, project module, or selected input in the process arguments.
	return _launch(code.get_string_from_utf8())


func _launch(code: String) -> Dictionary:
	return OS.execute_with_pipe(PYTHON, ["-I", "-S", "-B", "-u", "-c", code, str(OS.get_process_id())], false)


func _queue(command: Dictionary) -> bool:
	var data := (JSON.stringify(command) + "\n").to_utf8_buffer()
	if _out.size() + data.size() > MAX_COMMAND:
		return false
	_out.append_array(data)
	set_process(true)
	return true


func _process(_delta: float) -> void:
	if not _download_guard.is_null():
		if not _download_guard.is_valid() or not _download_guard.call():
			_helper.cancel()
		return
	var alive := OS.is_process_running(int(_pipes["pid"]))
	var failed := not alive
	if not failed:
		var pipe: FileAccess = _pipes["stdio"]
		if not _write_pending(pipe):
			return
		# A full-size approved PNG spans many pipe buffers. Drain at most
		# 32 KiB per editor tick, stopping as soon as the pipe would block.
		for chunk in 8:
			var data := pipe.get_buffer(4096)
			_in.append_array(data)
			if data.size() < 4096:
				break
		failed = not _read_replies()
	if failed or (busy() and _status.is_empty() and Time.get_ticks_msec() >= _deadline):
		if not _pipes.is_empty():
			close(alive)
			lost.emit()
	elif not busy() and _out.is_empty() and _in.is_empty():
		set_process(false)


func _write_pending(pipe: FileAccess) -> bool:
	var reviewing := busy() and _operation in REVIEW_OPERATIONS and _status.is_empty()
	if reviewing:
		_review_gate(0)
		if not busy():
			return false
	# Preserve framing: send complete earlier commands (including drops)
	# before a commit. Keep each write small for nonblocking editor pipes.
	if not _out.is_empty():
		var written := 0
		for chunk in 8:
			var end := mini(written + 1024, _out.size())
			if not pipe.store_buffer(_out.slice(written, end)):
				break
			written = end
			if written == _out.size():
				break
		if written > 0:
			_out = _out.slice(written)
			if _operation == "probe" and _probe_bytes_pending > 0:
				_probe_bytes_pending = maxi(0, _probe_bytes_pending - written)
		return true
	if reviewing and _pending_gate != 0 and Time.get_ticks_msec() < _deadline:
		# Keep the commit out of the byte queue. Retry a full pipe only after
		# rechecking authorization, so Stop can discard an unsent commit.
		var commit := (JSON.stringify({"op": "review_commit", "serial": _active}) + "\n").to_utf8_buffer()
		if pipe.store_buffer(commit):
			_next_gate = 2 if _pending_gate == 1 and _operation == "review_resource" else -1
			_pending_gate = 0
	return true


func _read_replies() -> bool:
	# Only an explicitly approved operation can return a base64 preview
	# (96 KiB PNG) or a bounded dependency over this private pipe.
	if _in.size() > (192 * 1024 if _operation in REVIEW_OPERATIONS else 8192):
		return false
	var newline := _in.find(10)
	while newline >= 0:
		var reply: Variant = JSON.parse_string(_in.slice(0, newline).get_string_from_utf8())
		_in = _in.slice(newline + 1)
		if not reply is Dictionary or not reply.has("serial"):
			return false
		if reply["serial"] != 0:
			if reply["serial"] != _active:
				return false
			if reply.get("status") is String:
				_status = reply["status"]
			elif reply.get("progress") is float and not _cancelled:
				var stage := int(reply["progress"])
				if _progress.is_valid():
					_progress.call(stage)
				if _operation in REVIEW_OPERATIONS:
					_review_gate(stage)
					if not busy():
						return false
		newline = _in.find(10)
	return true


func close(kill_process: bool = true) -> void:
	if not _download_guard.is_null() and is_instance_valid(_helper):
		_helper.cancel()
	if not _pipes.is_empty():
		var pid: int = _pipes["pid"]
		if kill_process and OS.is_process_running(pid):
			OS.kill(pid)
		for channel in ["stdio", "stderr"]:
			_pipes[channel].close()
	_pipes.clear()
	_in.clear()
	_out.clear()
	_drop.clear()
	_frozen.clear()
	_manifest = {}
	_authorized = Callable()
	_pending_gate = 0
	_serial += 1
	_active = 0
	_progress = Callable()
	set_process(false)


func _exit_tree() -> void:
	close()
