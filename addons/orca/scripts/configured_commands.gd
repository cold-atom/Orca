@tool
extends RefCounted

const Paths = preload("res://addons/orca/scripts/update_package.gd")
const Assets = preload("res://addons/orca/scripts/local_asset_import.gd")
const References = preload("res://addons/orca/scripts/asset_reference_folders.gd")
const Utf8 = preload("res://addons/orca/scripts/mcp_stdio_client.gd")
const NAME := "run_configured_command"
const MAX_COMMANDS := 8
const MAX_ARGS := 32
const MAX_OUTPUT := 48 * 1024
const DEFAULT_TIMEOUT := 120
const TIMEOUT_MIN := 5
const TIMEOUT_MAX := 300
const SHELLS := ["sh", "ash", "bash", "dash", "fish", "zsh", "csh", "tcsh", "ksh", "busybox", "cmd", "powershell", "pwsh", "wsl"]


static func definition(snapshot: Dictionary) -> Dictionary:
	var ids := snapshot.keys()
	ids.sort()
	return {"type": "function", "function": {
		"name": NAME,
		"description": "Send alone in Work for a user-configured local build, test or conversion by exact saved ID. Wait for per-run approval and report the actual exit status. Output stays local.",
		"parameters": {"type": "object", "properties": {
			"command_id": {"type": "string", "maxLength": 32, "enum": ids},
		}, "required": ["command_id"], "additionalProperties": false},
	}}


static func records() -> Dictionary:
	if not Engine.is_editor_hint(): return {}
	var path := _store_path()
	var lock := path + ".lock"
	if not Paths.no_links(lock) or DirAccess.dir_exists_absolute(lock) or FileAccess.file_exists(lock):
		return {}
	return _read(path)


static func _store_path() -> String:
	return OS.get_data_dir().path_join("Orca/configured-commands").path_join(Assets.project_root().sha256_text() + ".json")


static func _read(path: String) -> Dictionary:
	var raw := Paths.read_json(path, 384 * 1024)
	if raw.get("project") != Assets.project_root() or not raw.get("commands") is Dictionary or raw["commands"].size() > MAX_COMMANDS:
		return {}
	var result := {}
	for id in raw["commands"]:
		var item = raw["commands"][id]
		if typeof(id) != TYPE_STRING or not item is Dictionary or item.size() != 5:
			continue
		var revision = item.get("revision")
		if typeof(revision) != TYPE_STRING or revision.length() != 32 or not revision.is_valid_hex_number(false):
			continue
		if _record_error(id, item).is_empty():
			result[id] = item.duplicate(true)
	return result


static func save(id: String, executable: String, directory: String, arguments: PackedStringArray, seconds: int, expected_revision: String = "") -> String:
	if OS.get_name() == "Windows":
		executable = executable.replace("\\", "/")
		directory = directory.replace("\\", "/")
	var without_trailing_slashes := directory.rstrip("/")
	var root_prefix_length := 3 if OS.get_name() == "Windows" else 1
	if without_trailing_slashes.length() >= root_prefix_length: directory = without_trailing_slashes
	var record := {"executable": executable, "directory": directory,
		"arguments": Array(arguments), "timeout": seconds, "revision": Crypto.new().generate_random_bytes(16).hex_encode()}
	var error := _record_error(id, record)
	if not error.is_empty(): return error
	error = _path_error(record)
	if not error.is_empty(): return error
	return _change(id, record, expected_revision)


static func remove(id: String, expected_revision: String) -> String:
	if not References.valid_alias(id) or expected_revision.is_empty(): return "The configured command is no longer available."
	return _change(id, {}, expected_revision)


static func _change(id: String, record: Dictionary, expected_revision: String) -> String:
	if not Engine.is_editor_hint(): return "Configured commands are available only in the editor."
	var path := _store_path()
	var lock := path + ".lock"
	if not Paths.no_links(lock) or DirAccess.make_dir_recursive_absolute(path.get_base_dir()) != OK or DirAccess.make_dir_absolute(lock) != OK:
		return "Command settings are unavailable or another editor is changing them."
	var current := _read(path)
	var error := ""
	if current.get(id, {}).get("revision", "") != expected_revision:
		error = "That command already exists or changed in another editor."
	elif record.is_empty():
		current.erase(id)
	elif current.size() >= MAX_COMMANDS and not current.has(id):
		error = "This project already has eight configured commands."
	else:
		current[id] = record
	if error.is_empty() and not Paths.write_json(path, {"project": Assets.project_root(), "commands": current}):
		error = "Could not save the command settings."
	DirAccess.remove_absolute(lock)
	return error


static func _record_error(id: String, record: Dictionary) -> String:
	if not References.valid_alias(id):
		return "Use 1–32 lowercase letters, digits, hyphens or underscores for the command name."
	for field in ["executable", "directory"]:
		if typeof(record.get(field)) != TYPE_STRING or not _absolute_path(record[field]):
			return "Use an absolute local path for the executable and working directory."
	var executable: String = record["executable"]
	var extension := executable.get_extension().to_lower()
	if executable.get_file().to_lower().trim_suffix(".exe") in SHELLS or extension in ["bat", "cmd", "ps1", "sh", "bash", "zsh", "fish"] \
		or (OS.get_name() == "Windows" and extension != "exe"):
		return "Choose a direct executable rather than a shell or shell script."
	var seconds = record.get("timeout")
	if typeof(seconds) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(float(seconds)) or seconds != floorf(float(seconds)) or seconds < TIMEOUT_MIN or seconds > TIMEOUT_MAX:
		return "The command time limit must be between 5 and 300 seconds."
	var arguments = record.get("arguments")
	if not arguments is Array or arguments.size() > MAX_ARGS:
		return "Configure at most 32 literal arguments."
	var size := 0
	for arg in arguments:
		if typeof(arg) != TYPE_STRING or Assets._has_controls(arg) or arg.to_utf8_buffer().size() > 2048:
			return "Each argument must be one line of at most 2048 bytes."
		size += arg.to_utf8_buffer().size()
	if size > 8192: return "The combined arguments must be at most 8192 bytes."
	return ""


static func _absolute_path(path: String) -> bool:
	if path.is_empty() or path.to_utf8_buffer().size() > 4096 or Assets._has_controls(path) or "\\" in path \
		or path.begins_with("//") or path.simplify_path() != path:
		return false
	return (path.length() >= 3 and path.substr(1, 2) == ":/") if OS.get_name() == "Windows" else path.begins_with("/")


static func _path_error(record: Dictionary) -> String:
	var exe: String = record["executable"]
	var directory: String = record["directory"]
	if not Paths.no_links(exe) or not FileAccess.file_exists(exe):
		return "The configured executable is missing or uses a linked path."
	if not Paths.no_links(directory) or not DirAccess.dir_exists_absolute(directory):
		return "The working directory is missing or uses a linked path."
	return ""


static func run(record: Dictionary, helper: String, tree: SceneTree, authorized: Callable) -> Dictionary:
	if not authorized.call(): return result("rejected", "The command approval is no longer valid.")
	var error := _path_error(record)
	if not error.is_empty(): return result("failed", error)
	if helper.is_empty(): return result("failed", "Running configured commands requires the matching verified Orca native helper.")
	var process := OS.execute_with_pipe(helper, ["--configured-command-v1"], false)
	if process.is_empty(): return result("failed", "The configured command helper could not start.")
	var pipe: FileAccess = process["stdio"]
	var pid: int = process["pid"]
	var arguments: Array = record["arguments"]
	var lines := PackedStringArray([record["directory"], record["executable"], str(int(record["timeout"])), str(arguments.size())])
	lines.append_array(PackedStringArray(arguments))
	var stagger_input := "\n".join(lines).to_utf8_buffer().size() >= 4096
	for line in lines:
		if not Assets._still_authorized(authorized):
			Assets._close(process, false)
			return result("cancelled", "The command was stopped before launch.")
		pipe.store_string(line + "\n")
		if pipe.get_error() != OK:
			Assets._close(process, false)
			return result("failed", "The command configuration could not be sent completely.")
		if stagger_input: await tree.process_frame
	var expected_deadline := Time.get_ticks_msec() + int(record["timeout"]) * 1000 + 5000
	var output := PackedByteArray()
	var header := PackedStringArray()
	var cancelled := false
	var deadline := expected_deadline
	while Time.get_ticks_msec() < deadline:
		if not authorized.is_valid(): break # EOF asks the supervisor to stop its owned group.
		# A helper can write its final result and exit just after an empty read.
		var exited := not OS.is_process_running(pid)
		if not exited and not cancelled and not Assets._still_authorized(authorized):
			cancelled = true
			pipe.store_string("stop\n")
			deadline = mini(deadline, Time.get_ticks_msec() + 4000)
		var drained := false
		for batch in range(8):
			var chunk := pipe.get_buffer(4096)
			if chunk.is_empty():
				drained = true
				break
			output.append_array(chunk)
			if output.size() > MAX_OUTPUT + 128: break
		if output.size() > MAX_OUTPUT + 128: break
		if header.is_empty():
			var newline := output.find(10)
			if newline >= 0 and newline <= 128:
				header = output.slice(0, newline).get_string_from_ascii().split(" ", false)
				output = output.slice(newline + 1)
				if not _valid_header(header): break
			elif output.size() > 128:
				break
		if _valid_header(header) and output.size() == int(header[3]):
			Assets._close(process, false)
			return _from_native(header, output)
		if drained and exited: break
		await tree.process_frame
	# Closing the private control pipe asks a still-running helper to terminate
	# its group. Do not kill the supervisor before it can clean up.
	Assets._close(process, false)
	return _unconfirmed_result()


static func _valid_header(header: PackedStringArray) -> bool:
	return header.size() == 5 and header[0] == "RESULT" and header[1] in ["exited", "failed", "stopped", "timeout", "signalled", "unconfirmed"] \
		and header[2].is_valid_int() and header[3].is_valid_int() and int(header[3]) >= 0 and int(header[3]) <= MAX_OUTPUT \
		and header[4].is_valid_int() and int(header[4]) >= 0


static func _from_native(header: PackedStringArray, output: PackedByteArray) -> Dictionary:
	var state := header[1]
	var code := int(header[2])
	var receipt: Dictionary
	match state:
		"exited":
			receipt = result("completed" if code == 0 else "failed", "The configured command exited with code %d." % code)
			receipt["data"]["exit_code"] = code
		"stopped": receipt = result("cancelled", "The configured command was stopped.")
		"timeout": receipt = result("failed", "The configured command reached its time limit and was stopped.")
		"signalled": receipt = result("failed", "The configured command terminated without an exit code.")
		"unconfirmed": receipt = _unconfirmed_result()
		_: receipt = result("failed", "The configured command could not be started.")
	var dropped := int(header[4])
	# The native tail is bounded by bytes. Skip a partial first code point
	# so it cannot force otherwise valid UTF-8 through the ASCII fallback.
	if dropped > 0:
		var skip := 0
		while skip < mini(3, output.size()) and (output[skip] & 0xc0) == 0x80:
			skip += 1
		if skip > 0:
			output = output.slice(skip)
			dropped += skip
	receipt["local_output"] = _display_output(output)
	receipt["output_dropped"] = dropped
	return receipt


static func _unconfirmed_result() -> Dictionary:
	var receipt := result("failed", "Orca could not confirm the command outcome or process cleanup.")
	receipt["data"]["uncertain"] = true
	return receipt


static func _display_output(bytes: PackedByteArray) -> String:
	# Render separators before either decoder can treat a NUL as end of text.
	if bytes.has(0):
		var escaped := PackedByteArray()
		for byte in bytes:
			if byte == 0:
				escaped.append(92) # Backslash
				escaped.append(48) # 0
			else:
				escaped.append(byte)
		bytes = escaped
	var text := bytes.get_string_from_utf8() if Utf8._valid_utf8(bytes) else bytes.get_string_from_ascii()
	text = text.replace("\r\n", "\n").replace("\r", "\n")
	var parts := PackedStringArray()
	var start := 0
	for index in range(text.length()):
		var code := text.unicode_at(index)
		if (code < 32 and code not in [9, 10]) or (code >= 127 and code <= 159) or (code >= 0x202a and code <= 0x202e) or (code >= 0x2066 and code <= 0x2069):
			parts.append(text.substr(start, index - start))
			start = index + 1
	parts.append(text.substr(start))
	return "".join(parts)


static func result(outcome: String, message: String) -> Dictionary:
	return {"success": outcome == "completed", "content": message, "outcome": outcome, "data": {}}
