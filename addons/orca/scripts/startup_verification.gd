@tool
extends RefCounted

## Turn-local evidence, never permission or a persisted execution checkpoint.
const MAX_FILES := 32
const MAX_FILE_BYTES := 2 * 1024 * 1024
const MAX_TOTAL_BYTES := 8 * 1024 * 1024
const BINDING_TIMEOUT_MS := 250
const RUNTIME_EXTENSIONS := ["gd", "tscn", "tres", "res", "godot", "gdshader", "gdshaderinc"]
const TEXT_EXTENSIONS := ["gd", "tscn", "tres", "godot", "gdshader", "gdshaderinc"]
const STATUSES := ["pending", "running", "passed", "failed", "inconclusive", "blocked", "skipped", "cancelled"]
const DEFAULT_CRITERIA := {"kind": "clean_startup", "minimum_runtime_ms": 1500, "require_no_runtime_errors": true}

var revision := 0
var changed_paths: Dictionary = {}
var status := "pending"
var reason := ""
var scene_path := ""
var _enabled := true
var _explicit_no_run := false
var _blocked_change := ""
var _evidence: Dictionary = {}


func reset(user_text: String = "", enabled: bool = true) -> void:
	revision = 0
	changed_paths.clear()
	status = "pending"
	reason = ""
	scene_path = ""
	_blocked_change = ""
	_evidence.clear()
	_explicit_no_run = explicitly_skips_run(user_text)
	_enabled = enabled and not _explicit_no_run


func record_change(proposal: Dictionary, outcome: String) -> bool:
	var path := str(proposal.get("filepath", ""))
	if path.get_extension().to_lower() not in RUNTIME_EXTENSIONS or outcome not in ["applied", "applied_recovery", "applied_editor", "apply_recovery_required"] or proposal.get("no_changes", false):
		return false
	revision += 1
	_evidence.clear()
	status = "pending" if _enabled else "skipped"
	reason = "" if _enabled else "Execution was disabled for this turn."
	if changed_paths.size() >= MAX_FILES and not changed_paths.has(path):
		_blocked_change = "The changed-source binding exceeds its 32-file limit."
	else:
		# Keep the latest expected saved text identity, not an edit/revert authority.
		changed_paths[path] = {"text_hash": str(proposal.get("new_content", "")).sha256_text(), "editor_only": outcome == "applied_editor"}
	for reference in proposal.get("reference_hashes", {}):
		if changed_paths.size() >= MAX_FILES and not changed_paths.has(reference):
			_blocked_change = "The changed-source binding exceeds its 32-file limit."
			break
		changed_paths[reference] = {"binary_hash": proposal["reference_hashes"][reference], "editor_only": false}
	if outcome in ["applied_recovery", "apply_recovery_required"]:
		_blocked_change = "Check change recovery before running a startup test."
	return true


func has_changes() -> bool:
	return revision > 0


func enabled() -> bool:
	return _enabled


func explicitly_forbids_run() -> bool:
	return _explicit_no_run


func capture(path: String, validate_path: Callable) -> Dictionary:
	if not _blocked_change.is_empty():
		return {"success": false, "error": _blocked_change}
	if path.is_empty():
		return {"success": false, "error": "No saved current or main scene is available for startup testing."}
	var pending: Array = changed_paths.keys()
	for required in [path, "res://project.godot"]:
		if required not in pending: pending.append(required)
	pending.sort()
	var hashes := {}
	var references := {}
	var total_bytes := 0
	var deadline := Time.get_ticks_msec() + BINDING_TIMEOUT_MS
	var cursor := 0
	while cursor < pending.size():
		if hashes.size() >= MAX_FILES or Time.get_ticks_msec() >= deadline:
			return {"success": false, "error": "The saved-source binding exceeds its file/time limit."}
		var source: String = pending[cursor]
		cursor += 1
		var read := _read_source(source, validate_path, MAX_TOTAL_BYTES - total_bytes)
		if not read.get("success", false): return read
		total_bytes += int(read["byte_count"])
		hashes[source] = read["sha256"]
		if changed_paths.has(source) and not changed_paths[source]["editor_only"]:
			var expected: Dictionary = changed_paths[source]
			if (expected.has("binary_hash") and read["sha256"] != expected["binary_hash"]) or (expected.has("text_hash") and str(read["text_hash"]) != expected["text_hash"]):
				return {"success": false, "error": "A changed saved file no longer matches the applied version: " + source}
		# Text-only identity traversal. This binds literal saved references, not
		# semantic dependencies or evidence that any particular function executed.
		if source.get_extension().to_lower() in TEXT_EXTENSIONS:
			references[source] = []
			var expression := RegEx.new()
			expression.compile('(?:path\\s*=\\s*|(?:preload|load)\\s*\\(\\s*)"(res://[^"\\n\\r]+)"')
			for match_record in expression.search_all(str(read["text"])):
				var dependency := match_record.get_string(1)
				if dependency.get_extension().to_lower() not in TEXT_EXTENSIONS: continue
				references[source].append(dependency)
				if dependency in pending: continue
				if pending.size() >= MAX_FILES:
					return {"success": false, "error": "The literal saved-reference binding exceeds its 32-file limit."}
				pending.append(dependency)
	var reachable := {path: true}
	var queue := [path]
	for index in range(MAX_FILES):
		if index >= queue.size(): break
		for dependency in references.get(queue[index], []):
			if not reachable.has(dependency):
				reachable[dependency] = true
				queue.append(dependency)
	for changed in changed_paths:
		if str(changed).get_extension().to_lower() == "tscn" and not reachable.has(changed):
			return {"success": false, "error": "The launch scene does not reference a changed scene: %s. Open the relevant saved scene or configure its launch target before testing." % changed}
	return {"success": true, "revision": revision, "scene_path": path, "hashes": hashes, "byte_count": total_bytes}


func is_fresh(binding: Dictionary, validate_path: Callable) -> bool:
	if not binding.get("success", false) or int(binding.get("revision", -1)) != revision or typeof(binding.get("hashes")) != TYPE_DICTIONARY or binding["hashes"].size() > MAX_FILES:
		return false
	var current := capture(str(binding.get("scene_path", "")), validate_path)
	return current.get("success", false) and current.get("hashes") == binding["hashes"]


func accept(binding: Dictionary, verdict: Dictionary, validate_path: Callable) -> bool:
	if not is_fresh(binding, validate_path) or str(verdict.get("scene_path", "")) != str(binding.get("scene_path", "")):
		set_disposition("blocked", "Saved source changed or could not be bound; this run does not verify the latest version.")
		return false
	var spec: Dictionary = verdict.get("criteria", {})
	if spec.get("kind") != "clean_startup" or spec.get("require_no_runtime_errors") != true:
		set_disposition("blocked", "The run did not declare a clean-startup criterion with runtime-error checks.")
		return false
	var result := str(verdict.get("status", "unverified"))
	if result not in ["passed", "failed", "inconclusive"]: return false
	_evidence = binding.duplicate(true)
	_evidence["run_id"] = int(verdict.get("run_id", 0))
	scene_path = str(binding["scene_path"])
	set_disposition(result, "Startup only; gameplay and unexercised paths are not verified.")
	return true


func has_fresh_result(validate_path: Callable) -> bool:
	return status in ["passed", "failed", "inconclusive"] and is_fresh(_evidence, validate_path)


func evidence_run_id() -> int:
	return int(_evidence.get("run_id", 0))


func set_disposition(value: String, explanation: String = "") -> void:
	status = value if value in STATUSES else "inconclusive"
	reason = explanation.left(512)


func snapshot() -> Dictionary:
	return {"status": status, "reason": reason, "scene_path": scene_path, "changed_file_count": changed_paths.size(), "scope": "startup_only"}


func summary() -> String:
	if not has_changes(): return ""
	var title := {"pending": "Not runtime-tested", "running": "Startup check running", "passed": "Startup smoke passed", "failed": "Startup smoke failed", "inconclusive": "Startup check inconclusive", "blocked": "Startup test blocked", "skipped": "Not runtime-tested", "cancelled": "Startup test cancelled"}.get(status, "Not runtime-tested")
	return "Orca verification: %s%s. %s" % [title, " (%s)" % scene_path if not scene_path.is_empty() else "", reason]


static func explicitly_skips_run(text: String) -> bool:
	# A conservative explicit user-intent shortcut; the local System preference
	# is the unambiguous opt-out. Quoted/code lines are not interpreted as intent.
	var in_code := false
	var expression := RegEx.new()
	expression.compile("(?i)(?:do not|don't|don’t|never)\\s+(?:run|launch|execute)(?:\\s+(?:the\\s+)?(?:game|project|scene|it|anything)\\b|(?=\\s*(?:[.!;,]|$)))|(?:不要|无需)运行(?:游戏|项目|场景)?|no (?:ejecutes|inicies) (?:el juego|el proyecto)|(?:ゲーム|プロジェクト)を実行しない|(?:게임|프로젝트)을 실행하지")
	for line in text.left(32768).split("\n"):
		var trimmed := str(line).strip_edges()
		if trimmed.begins_with("```"):
			in_code = not in_code
			continue
		if not in_code and not trimmed.begins_with(">") and expression.search(trimmed) != null: return true
	return false


static func _read_source(path: String, validate_path: Callable, remaining_bytes: int) -> Dictionary:
	if not path.begins_with("res://") or path.length() > 512 or not validate_path.is_valid() or not str(validate_path.call(path, false)).is_empty():
		return {"success": false, "error": "Startup source is outside the permitted saved project paths."}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null: return {"success": false, "error": "Startup source is unavailable: " + path}
	var size := file.get_length()
	if size > MAX_FILE_BYTES or size > remaining_bytes:
		file.close()
		return {"success": false, "error": "Startup source exceeds the bounded read budget: " + path}
	var bytes := file.get_buffer(size)
	var complete := bytes.size() == size and file.get_length() == size
	file.close()
	if not complete: return {"success": false, "error": "Startup source changed while reading: " + path}
	var text := bytes.get_string_from_utf8() if path.get_extension().to_lower() in TEXT_EXTENSIONS else ""
	if path.get_extension().to_lower() in TEXT_EXTENSIONS and (bytes.has(0) or text.to_utf8_buffer() != bytes):
		return {"success": false, "error": "Startup text source is not complete UTF-8: " + path}
	var hash := HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	hash.update(bytes)
	return {"success": true, "sha256": hash.finish().hex_encode(), "text_hash": text.sha256_text(), "text": text, "byte_count": size}
