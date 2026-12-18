@tool
extends RefCounted

const AssetTransfer = preload("res://addons/orca/scripts/local_asset_import.gd")
const NAME := "save_external_text"
const MAX_BYTES := 32 * 1024
const MAX_PATH_BYTES := 1024
const CHUNK_BYTES := 2048
const TIMEOUT_MS := 10000


static func definition() -> Dictionary:
	return {"type": "function", "function": {
		"name": NAME,
		"description": "Propose saving one new UTF-8 text or Markdown file outside the project. Send alone, only when the user asks for an external save. Give the exact user-stated absolute or ~/ destination if present; otherwise omit it for Save As. Supports .txt, .md, and extensionless names such as .handover. Send exact text, up to 32 KiB. Wait for explicit approval; no overwrite or folder creation.",
		"parameters": {"type": "object", "additionalProperties": false, "required": ["text"], "properties": {
			"text": {"type": "string", "maxLength": MAX_BYTES},
			"destination": {"type": "string", "maxLength": MAX_PATH_BYTES},
		}},
	}}


static func prepare(id: String, arguments: Dictionary, user_text: String) -> Dictionary:
	if arguments.keys().any(func(key): return key not in ["text", "destination"]) or typeof(arguments.get("text")) != TYPE_STRING or typeof(arguments.get("destination", "")) != TYPE_STRING:
		return {"error": "An external text save requires exact text and an optional destination."}
	var text: String = arguments["text"]
	if text.length() > MAX_BYTES or text.to_utf8_buffer().size() > MAX_BYTES or AssetTransfer._has_controls(text.replace("\n", "").replace("\r", "").replace("\t", "")):
		return {"error": "Use at most 32 KiB of plain UTF-8 text without hidden control characters."}
	var hint: String = arguments.get("destination", "")
	var project_root := AssetTransfer.project_root()
	var path := ""
	if not hint.is_empty() and hint.length() <= MAX_PATH_BYTES and AssetTransfer._has_path_token(user_text.left(65536), hint):
		path = normalize_destination(hint)
		var error := destination_error(path, project_root)
		if not error.is_empty(): return {"error": error}
	return {
		"success": true, "id": id, "kind": "external_text", "tool_name": NAME, "status": "pending",
		"text": text, "destination_path": path, "project_root": project_root,
	}


static func normalize_destination(path: String) -> String:
	if OS.get_name() == "Windows": path = path.replace("\\", "/")
	if path.begins_with("~/"):
		var home := OS.get_environment("USERPROFILE").replace("\\", "/") if OS.get_name() == "Windows" else OS.get_environment("HOME")
		if home.is_empty(): return ""
		return home.path_join(path.substr(2))
	return path


static func destination_error(path: String, project_root: String) -> String:
	var prefix := 1
	var windows := OS.get_name() == "Windows"
	if windows:
		prefix = 3
		if path.length() <= prefix or not path[0].to_lower() in "abcdefghijklmnopqrstuvwxyz" or path.substr(1, 2) != ":/":
			return "Choose a file on an absolute local drive path."
	elif not path.begins_with("/") or path.length() <= prefix:
		return "Choose an absolute local file path."
	if path.to_utf8_buffer().size() > MAX_PATH_BYTES or AssetTransfer._has_controls(path):
		return "The destination path is too long or contains unsupported characters."
	for part in path.substr(prefix).split("/"):
		if part in ["", ".", ".."] or not part.is_valid_filename() or (windows and (part.ends_with(" ") or part.ends_with("."))):
			return "Choose a canonical file path without aliases, traversal, or special characters."
	var name := path.get_file().to_lower()
	if name.trim_prefix(".").contains(".") and name.get_extension() not in ["md", "txt"]:
		return "Choose a new .md, .txt, or extensionless file."
	var folded := path.to_lower()
	var project := project_root.to_lower()
	if folded == project or folded.begins_with(project + "/"):
		return "Use an ordinary project edit for a file inside res://."
	return ""


static func apply(proposal: Dictionary, executable: String, tree: SceneTree, authorized: Callable) -> Dictionary:
	var path: String = proposal["destination_path"]
	if not authorized.call() or proposal["project_root"] != AssetTransfer.project_root():
		return _result("cancelled", "The text save was cancelled before writing.")
	var error := destination_error(path, proposal["project_root"])
	if not error.is_empty(): return _result("failed", error)
	if executable.is_empty(): return _result("failed", "The matching Orca native helper is unavailable.")
	var process := OS.execute_with_pipe(executable, ["--save-text-v1"], false)
	if process.is_empty(): return _result("failed", "The Orca text-save helper could not start.")
	var pipe: FileAccess = process["stdio"]
	var pid: int = process["pid"]
	var bytes: PackedByteArray = proposal["text"].to_utf8_buffer()
	var deadline := Time.get_ticks_msec() + TIMEOUT_MS
	var token := Crypto.new().generate_random_bytes(16).hex_encode()
	var project_root: String = proposal["project_root"]
	var sent := pipe.store_string("%s\n%s\n%s\n%d\n" % [path, project_root, token, bytes.size()])
	var reply := await AssetTransfer._read_line(pipe, tree, pid, deadline, authorized) if sent else ""
	var uploaded := reply == "READY"
	if uploaded:
		for offset in range(0, bytes.size(), CHUNK_BYTES):
			if not authorized.call() or not pipe.store_buffer(bytes.slice(offset, offset + CHUNK_BYTES)):
				uploaded = false
				break
			reply = await AssetTransfer._read_line(pipe, tree, pid, deadline, authorized)
			uploaded = reply == "NEXT"
			if not uploaded: break
	if not uploaded or not authorized.call() or Time.get_ticks_msec() >= deadline:
		AssetTransfer._close(process, true)
		if not authorized.call(): return _result("cancelled", "The text save was cancelled before writing.")
		if reply == "DESTINATION": return _result("failed", "Choose an existing local folder without links.")
		if reply == "PROJECT": return _result("failed", "The helper could not verify the active project folder. Nothing was saved.")
		return _result("failed", "The matching text-save helper did not accept the reviewed file. No text was saved.")
	if not pipe.store_string("commit\n"):
		AssetTransfer._close(process, true)
		return _result("apply_recovery_required", "The save could not be confirmed. Check the chosen destination.")
	# Stop after the commit cannot establish that the destination is absent.
	reply = await AssetTransfer._read_line(pipe, tree, pid, Time.get_ticks_msec() + TIMEOUT_MS)
	AssetTransfer._close(process, false)
	match reply:
		"OK": return _result("applied", "Saved the reviewed text outside the project.")
		"OK_CLEANUP": return _result("applied_recovery", "The file was saved. A hidden temporary file may remain in the chosen folder.")
		"COLLISION": return _result("failed", "A file already exists at the chosen destination. Nothing was overwritten.")
		"DESTINATION": return _result("failed", "The chosen folder changed or is unavailable. Nothing was saved.")
		"CLEANUP": return _result("apply_recovery_required", "The destination was not created. A hidden temporary file may remain in the chosen folder.")
		"WRITE": return _result("failed", "The chosen folder does not support this write. Nothing was saved.")
	return _result("apply_recovery_required", "The save could not be confirmed. Check the chosen destination.")


static func _result(status: String, message: String) -> Dictionary:
	return {"status": status, "message": message}
