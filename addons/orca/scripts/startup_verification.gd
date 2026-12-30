@tool
extends RefCounted

## Turn-local evidence, never permission or a persisted execution checkpoint.
const SavedScene = preload("res://addons/orca/scripts/saved_scene_transform.gd")
const Images = preload("res://addons/orca/scripts/image_attachments.gd")
const SpriteTransaction = preload("res://addons/orca/scripts/editor_sprite_texture_transaction.gd")
const SpriteAddition = preload("res://addons/orca/scripts/editor_sprite_addition.gd")
const MAX_FILES := 32
const MAX_FILE_BYTES := 2 * 1024 * 1024
const MAX_TOTAL_BYTES := 8 * 1024 * 1024
const BINDING_TIMEOUT_MS := 250
const HARMLESS_SOURCE_CHARS := 64 * 1024
const HARMLESS_SCAN_MS := 25
const RUNTIME_EXTENSIONS := ["gd", "tscn", "tres", "res", "godot", "gdshader", "gdshaderinc"]
const TEXT_EXTENSIONS := ["gd", "tscn", "tres", "godot", "gdshader", "gdshaderinc"]
const IMAGE_EXTENSIONS := ["png", "jpg", "jpeg", "webp"]
const STATUSES := ["pending", "running", "passed", "failed", "inconclusive", "blocked", "skipped", "cancelled"]
const DEFAULT_CRITERIA := {"kind": "clean_startup", "minimum_runtime_ms": 1500, "require_no_runtime_errors": true}

var revision := 0
var changed_paths: Dictionary = {}
var status := "pending"
var reason := ""
var reason_code := ""
var scene_path := ""
var _enabled := true
var _explicit_no_run := false
var _blocked_change := ""
var _evidence: Dictionary = {}
var _expected_image_imports := {}
var _image_import_limit_reached := false
var editor_save_matches: Callable


func reset(user_text: String = "", enabled: bool = true, no_run: bool = false) -> void:
	revision = 0
	changed_paths.clear()
	status = "pending"
	reason = ""
	reason_code = ""
	scene_path = ""
	_blocked_change = ""
	_evidence.clear()
	_expected_image_imports.clear()
	_image_import_limit_reached = false
	_explicit_no_run = no_run or explicitly_skips_run(user_text)
	_enabled = enabled and not _explicit_no_run


func record_change(proposal: Dictionary, outcome: String) -> bool:
	if proposal.get("kind") == "project_files":
		if outcome not in ["applied", "applied_recovery", "apply_recovery_required"]: return false
		var files: Dictionary = proposal.get("file_evidence", {})
		var imports: Dictionary = proposal.get("expected_reimports", {})
		_record_image_imports(files, imports)
		if outcome != "apply_recovery_required" and not files.keys().any(func(file): return file.get_extension().to_lower() in RUNTIME_EXTENSIONS or changed_paths.has(file)): return false
		revision += 1
		_evidence.clear()
		scene_path = ""
		set_disposition("pending" if _enabled else "skipped", "" if _enabled else "Execution was disabled for this turn.")
		if outcome != "applied": _blocked_change = "Check file recovery before running a startup test."
		if proposal.has("cleanup_level"):
			# Absence of the deleted files alone does not prove we started the
			# level from which the instance was removed in the previous turn.
			changed_paths[proposal.cleanup_level] = {"text_hash": proposal.cleanup_level_hash}
		for file in files:
			if changed_paths.size() >= MAX_FILES and not changed_paths.has(file):
				_blocked_change = "The changed-source binding exceeds its 32-file limit."
				break
			changed_paths[file] = {"absent": true} if files[file] == "" else {"binary_hash": files[file]}
			if imports.has(file):
				changed_paths[file]["import_hash"] = imports[file]
		return true
	var path := str(proposal.get("filepath", ""))
	if path.get_extension().to_lower() not in RUNTIME_EXTENSIONS or outcome not in ["applied", "applied_recovery", "applied_editor", "saved_editor", "apply_recovery_required"] or proposal.get("no_changes", false):
		return false
	if outcome == "applied" and path.get_extension().to_lower() == "gd" and _record_comment_only_change(proposal, path):
		return false
	revision += 1
	_evidence.clear()
	scene_path = ""
	status = "pending" if _enabled else "skipped"
	reason = "" if _enabled else "Execution was disabled for this turn."
	reason_code = ""
	var sprite_assignment: bool = proposal.get("scene_validation") in ["live_sprite_texture", SpriteAddition.VALIDATION] and outcome in ["applied_editor", "saved_editor"]
	if changed_paths.size() >= MAX_FILES and not changed_paths.has(path):
		_blocked_change = "The changed-source binding exceeds its 32-file limit."
	else:
		var expected := {}
		var assignments: Dictionary = changed_paths.get(path, {}).get("sprite_assignments", {})
		if sprite_assignment:
			var transaction = proposal.get("_editor_transaction")
			var target: int = transaction.applied_texture_target_id() if transaction is SpriteTransaction or transaction is SpriteAddition else 0
			if target == 0:
				_blocked_change = "The applied Sprite2D identity could not be retained for startup."
			elif not assignments.has(target) and assignments.size() >= MAX_FILES:
				_blocked_change = "The scene exceeds the startup evidence limit for Sprite2D assignments."
			else:
				var image: String = proposal["operations"][0]["texture_path"]
				assignments[target] = {"id": proposal["id"], "image": image, "source_hash": proposal["reference_hashes"][image]}
		elif outcome in ["applied_editor", "saved_editor"]:
			expected["editor_change_id"] = str(proposal.get("id", ""))
		else:
			expected["text_hash"] = str(proposal.get("new_content", "")).sha256_text()
		if not assignments.is_empty(): expected["sprite_assignments"] = assignments
		changed_paths[path] = expected
	# Removed prefabs are Undo provenance, not changes that must be reached
	# at startup. The editor transaction still verifies their reviewed hashes.
	if not sprite_assignment and proposal.get("editor_validation") != "instance_removal":
		for reference in proposal.get("reference_hashes", {}):
			if changed_paths.size() >= MAX_FILES and not changed_paths.has(reference):
				_blocked_change = "The changed-source binding exceeds its 32-file limit."
				break
			changed_paths[reference] = {"binary_hash": proposal["reference_hashes"][reference]}
			if proposal.get("tool_name") == "propose_sprite_texture_change":
				changed_paths[reference]["sprite_image"] = true
	if outcome in ["applied_recovery", "apply_recovery_required"]:
		_blocked_change = "Check change recovery before running a startup test."
	return true


func _record_image_imports(files: Dictionary, imports: Dictionary) -> void:
	# Asset-only changes do not warrant a launch. Retain their import
	# expectations in case a subsequent runtime edit depends on the asset.
	for path in files:
		if path.get_extension().to_lower() not in IMAGE_EXTENSIONS: continue
		if files[path].is_empty():
			_expected_image_imports.erase(path)
		elif imports.has(path + ".import"):
			if _expected_image_imports.size() >= MAX_FILES and not _expected_image_imports.has(path):
				_image_import_limit_reached = true
				continue
			_expected_image_imports[path] = {"source": files[path], "import_settings": imports[path + ".import"]}


func _record_comment_only_change(proposal: Dictionary, path: String) -> bool:
	# Only derive this exemption from the validated original/candidate source.
	# Missing source, new scripts and uncertain/recovery writes still need testing.
	if proposal.get("kind") != "file_patch" or proposal.get("tool_name") != "apply_patch" or proposal.get("existed") != true or typeof(proposal.get("validation")) != TYPE_DICTIONARY or proposal["validation"].get("valid") != true:
		return false
	var deadline := Time.get_ticks_msec() + HARMLESS_SCAN_MS
	for field in ["old_content", "new_content"]:
		if typeof(proposal.get(field)) != TYPE_STRING or proposal[field].length() > HARMLESS_SOURCE_CHARS or proposal[field].to_utf8_buffer().has(0):
			return false
	var old: String = proposal["old_content"]
	var candidate: String = proposal["new_content"]
	var old_hash := old.sha256_text()
	var new_hash := candidate.sha256_text()
	if proposal.get("old_hash") != old_hash or proposal.get("new_hash") != new_hash:
		return false
	var previous: Dictionary = changed_paths.get(path, {})
	if not previous.is_empty() and previous.get("text_hash") != old_hash:
		return false
	var before := _script_code_lines(old, deadline)
	if not before.get("success", false): return false
	var after := _script_code_lines(candidate, deadline)
	if not after.get("success", false) or before["lines"] != after["lines"]: return false
	# A comment edit never erases an earlier runtime obligation or creates a new
	# failed revision. Preserve measured evidence only for its exact old bytes.
	if not previous.is_empty(): previous["text_hash"] = new_hash
	if _evidence.get("hashes", {}).get(path) == old_hash:
		_evidence["hashes"][path] = new_hash
	return true


static func _script_code_lines(source: String, deadline: int) -> Dictionary:
	var lines := PackedStringArray()
	for line in source.split("\n"):
		if Time.get_ticks_msec() >= deadline: return {"success": false}
		var cursor := 0
		var quote := ""
		while cursor < line.length():
			if cursor % 256 == 0 and Time.get_ticks_msec() >= deadline: return {"success": false}
			var character := line.substr(cursor, 1)
			if not quote.is_empty():
				if character == "\\":
					cursor += 2
					continue
				if character == quote: quote = ""
			elif character == "#":
				break
			elif character in ["\"", "'"]:
				# Multiline strings and explicit continuations are deliberately
				# outside this small exemption, including their blank/# lines.
				if line.substr(cursor, 3) == character.repeat(3): return {"success": false}
				quote = character
			elif character == "\\" or (character == "\r" and cursor != line.length() - 1):
				return {"success": false}
			cursor += 1
		if not quote.is_empty(): return {"success": false}
		var code := line.left(cursor).rstrip(" \t\r")
		if not code.is_empty(): lines.append(code) # Keep executable indentation and strings exact.
	return {"success": Time.get_ticks_msec() < deadline, "lines": lines}


func has_changes() -> bool:
	return revision > 0


func enabled() -> bool:
	return _enabled


func explicitly_forbids_run() -> bool:
	return _explicit_no_run


func forbid_run() -> void:
	_explicit_no_run = true
	_enabled = false


func capture(path: String, validate_path: Callable) -> Dictionary:
	if not _blocked_change.is_empty():
		return {"success": false, "error": _blocked_change}
	if path.is_empty():
		return {"success": false, "error": "No saved current or main scene is available for startup testing."}
	var sources := changed_paths.duplicate(true)
	for source in changed_paths:
		for assignment in changed_paths[source].get("sprite_assignments", {}).values():
			var image: String = assignment["image"]
			var expected: Dictionary = sources.get(image, {})
			if sources.size() >= MAX_FILES and not sources.has(image):
				return {"success": false, "error": "The changed-source binding exceeds its 32-file limit."}
			var image_hash: String = assignment["source_hash"]
			if expected.get("absent", false) or expected.get("binary_hash", image_hash) != image_hash:
				return {"success": false, "error": "Reviewed Sprite2D source identities do not match: " + image}
			expected.merge({"binary_hash": image_hash, "sprite_image": true}, true)
			sources[image] = expected
	var pending: Array = sources.keys()
	for required in [path, "res://project.godot"]:
		if required not in pending: pending.append(required)
	pending.sort()
	var hashes := {}
	var import_identities := {}
	var edited_sprite_scenes := {}
	var startup_edges := {}
	var literal_reference := RegEx.new()
	literal_reference.compile('(?:path\\s*=\\s*|(?:preload|load)\\s*\\(\\s*)"(res://[^"\\n\\r]+)"')
	var total_bytes := 0
	var image_bytes := 0
	var deadline := Time.get_ticks_msec() + BINDING_TIMEOUT_MS
	var cursor := 0
	while cursor < pending.size():
		if hashes.size() >= MAX_FILES or Time.get_ticks_msec() >= deadline:
			return {"success": false, "error": "The saved-source binding exceeds its file/time limit."}
		var source: String = pending[cursor]
		cursor += 1
		var expected: Dictionary = sources.get(source, {})
		if expected.get("absent", false):
			if source == path or not validate_path.is_valid() or not str(validate_path.call(source, false)).is_empty() or FileAccess.file_exists(source) or DirAccess.dir_exists_absolute(source):
				return {"success": false, "error": "A removed project path cannot be confirmed absent: " + source}
			hashes[source] = "absent"
			continue
		var expected_import: Dictionary = _expected_image_imports.get(source, {})
		var sprite_image: bool = not expected_import.is_empty() or expected.get("sprite_image", false)
		var byte_limit := Images.MAX_SOURCE_BYTES - image_bytes if sprite_image else mini(MAX_FILE_BYTES, MAX_TOTAL_BYTES - total_bytes)
		var read := _read_source(source, validate_path, byte_limit, not expected_import.is_empty())
		if not read.get("success", false): return read
		if sprite_image: image_bytes += int(read["byte_count"])
		else: total_bytes += int(read["byte_count"])
		hashes[source] = read["sha256"]
		if not expected_import.is_empty():
			var identity := SpriteTransaction._import_identity(source, read) if Engine.is_editor_hint() else {}
			if identity.is_empty() or identity["import_settings"] != expected_import["import_settings"] or read["sha256"] != expected_import["source"]:
				return {"success": false, "error": "Godot has not confirmed the expected image import for " + source}
			import_identities[source] = identity
		if not expected.is_empty():
			if expected.has("editor_change_id"):
				if not editor_save_matches.is_valid() or not editor_save_matches.call(source, expected["editor_change_id"], read["text"]):
					return {"success": false, "error": "The reviewed editor change is not confirmed in the saved scene (unsaved, undone, discarded or changed): " + source}
			elif expected.has("import_hash"):
				if read["sha256"] != expected["import_hash"]:
					return {"success": false, "error": "Godot has not written the expected import metadata for " + source}
			elif (expected.has("binary_hash") and read["sha256"] != expected["binary_hash"]) or (expected.has("text_hash") and str(read["text_hash"]) != expected["text_hash"]):
				return {"success": false, "error": "A changed saved file no longer matches the applied version: " + source}
			if expected.has("sprite_assignments"): edited_sprite_scenes[source] = read["text"]
		# Text-only identity traversal. This binds literal saved references, not
		# semantic dependencies or evidence that any particular function executed.
		if source.get_extension().to_lower() in TEXT_EXTENSIONS:
			var deps := {}
			var text: String = read["text"]
			if source.get_extension() == "tscn":
				startup_edges[source] = _startup_scene_edges(text, deadline)
				for dep in startup_edges[source]: deps[dep] = true
			var found := literal_reference.search(text)
			while found != null:
				if Time.get_ticks_msec() >= deadline: return {"success": false, "error": "The saved-source binding exceeds its time limit."}
				var dependency := found.get_string(1)
				if dependency.get_extension().to_lower() in TEXT_EXTENSIONS or _expected_image_imports.has(dependency): deps[dependency] = true
				elif _image_import_limit_reached and dependency.get_extension().to_lower() in IMAGE_EXTENSIONS:
					return {"success": false, "error": "Changed image import evidence exceeds its 32-image limit."}
				if deps.size() > MAX_FILES: return {"success": false, "error": "The literal saved-reference binding exceeds its 32-file limit."}
				found = literal_reference.search(text, found.get_end())
			for dependency in deps:
				if dependency.get_extension().to_lower() not in TEXT_EXTENSIONS and not _expected_image_imports.has(dependency): continue
				if dependency in pending: continue
				if pending.size() >= MAX_FILES:
					return {"success": false, "error": "The literal saved-reference binding exceeds its 32-file limit."}
				pending.append(dependency)
	for source in edited_sprite_scenes:
		for assignment in changed_paths[source]["sprite_assignments"].values():
			if Time.get_ticks_msec() >= deadline:
				return {"success": false, "error": "The Sprite2D save binding exceeds its time limit."}
			if not editor_save_matches.is_valid() or not editor_save_matches.call(source, assignment["id"], edited_sprite_scenes[source]):
				return {"success": false, "error": "A reviewed Sprite2D texture or its import is not confirmed in the saved scene: " + source}
	var reachable := {path: true}
	var queue := [path]
	for index in range(MAX_FILES):
		if index >= queue.size(): break
		for dependency in startup_edges.get(queue[index], []):
			if not reachable.has(dependency):
				reachable[dependency] = true
				queue.append(dependency)
	if Time.get_ticks_msec() >= deadline: return {"success": false, "error": "The saved-source binding exceeds its time limit."}
	for changed in changed_paths:
		if changed_paths[changed].has("absent"): continue
		if str(changed).get_extension().to_lower() in ["tscn", "gd"] and not reachable.has(changed):
			return {"success": false, "uncovered": true, "revision": revision, "scene_path": path, "error": "Startup of %s does not establish coverage of %s. Open the saved level that instances the scene or attaches the script." % [path, changed]}
	return {"success": true, "revision": revision, "scene_path": path, "hashes": hashes,
		"image_imports": import_identities, "byte_count": total_bytes + image_bytes}


static func _startup_scene_edges(text: String, deadline: int) -> Array:
	# Merely preloading a level (or mentioning it in a comment) does not enter it.
	# Follow only serialized node instances and attached scripts; no resource loading.
	var parsed := SavedScene.parse_source(text, deadline)
	var edges := {}
	var nodes: Dictionary = parsed.get("nodes", {})
	var instances := {}
	var overridden := {}
	for path: String in nodes:
		if Time.get_ticks_msec() >= deadline: break
		var node: Dictionary = nodes[path]
		# A root or internal instance override may replace/detach an attached
		# script. Do not claim the entire base scene's original attachments.
		if not node["fields"].has("type") and node["properties"].has("script"):
			var ancestor := path
			while not ancestor.is_empty():
				overridden[ancestor] = true
				if ancestor == ".": break
				ancestor = ancestor.get_base_dir()
		for pair in [[node["fields"].get("instance", ""), "PackedScene"], [node["properties"].get("script", ""), "Script"]]:
			if str(pair[0]).is_empty(): continue
			var ref := SavedScene._external(pair[0], parsed)
			if ref.get("success", false) and ref["reference"]["type"] == pair[1]:
				if pair[1] == "PackedScene": instances[path] = ref["reference"]["path"]
				else: edges[ref["reference"]["path"]] = true
	for path in instances:
		if not overridden.has(path): edges[instances[path]] = true
	return edges.keys()


func is_fresh(binding: Dictionary, validate_path: Callable) -> bool:
	if not binding.get("success", false) or int(binding.get("revision", -1)) != revision or typeof(binding.get("hashes")) != TYPE_DICTIONARY or binding["hashes"].size() > MAX_FILES:
		return false
	var current := capture(str(binding.get("scene_path", "")), validate_path)
	return current.get("success", false) and current.get("hashes") == binding["hashes"] \
		and current.get("image_imports") == binding.get("image_imports")


func accept(binding: Dictionary, verdict: Dictionary, validate_path: Callable) -> bool:
	if binding.get("uncovered", false) and binding.get("revision") == revision and binding.get("scene_path") == verdict.get("scene_path"):
		scene_path = binding["scene_path"]
		set_disposition("blocked", binding["error"])
		return false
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


func evidence_source_hash(path: String) -> String:
	return _evidence.get("hashes", {}).get(path, "")


func set_disposition(value: String, explanation: String = "", cause: String = "") -> void:
	status = value if value in STATUSES else "inconclusive"
	reason = explanation.left(512)
	reason_code = cause if cause == "unsaved_editor_state" and status == "blocked" else ""


func snapshot() -> Dictionary:
	return {"status": status, "reason": reason, "reason_code": reason_code, "scene_path": scene_path, "changed_file_count": changed_paths.size(), "scope": "startup_only"}


func summary() -> String:
	if not has_changes(): return ""
	if status == "blocked" and reason_code == "unsaved_editor_state": return "Orca verification: Save pending; startup has not run."
	var title := {"pending": "Not runtime-tested", "running": "Startup check running", "passed": "Startup smoke passed", "failed": "Startup smoke failed", "inconclusive": "Startup check inconclusive", "blocked": "Startup test blocked", "skipped": "Not runtime-tested", "cancelled": "Startup test cancelled"}.get(status, "Not runtime-tested")
	return "Orca verification: %s%s. %s" % [title, " (%s)" % scene_path if not scene_path.is_empty() else "", reason]


static func explicitly_skips_run(text: String) -> bool:
	# A conservative explicit user-intent shortcut; the local System preference
	# is the unambiguous opt-out. Quoted/code lines are not interpreted as intent.
	var in_code := false
	var expression := RegEx.new()
	expression.compile("(?i)\\b(?:(?:do not|don't|don’t|never)\\s+(?:run|launch|execute)|without\\s+(?:running|launching|executing))(?:\\s+(?:(?:the|this)\\s+)?(?:game|project|scene|it|anything)\\b|(?=\\s*(?:[.!;,]|$)))|(?:不要|无需)运行(?:游戏|项目|场景)?|no (?:ejecutes|inicies) (?:el juego|el proyecto)|(?:ゲーム|プロジェクト)を実行しない|(?:게임|프로젝트)을 실행하지")
	for line in text.left(32768).split("\n"):
		var trimmed := str(line).strip_edges()
		if trimmed.begins_with("```"):
			in_code = not in_code
			continue
		if not in_code and not trimmed.begins_with(">") and expression.search(trimmed) != null: return true
	return false


static func _read_source(path: String, validate_path: Callable, remaining_bytes: int, include_md5: bool = false) -> Dictionary:
	if not path.begins_with("res://") or path.length() > 512 or not validate_path.is_valid() or not str(validate_path.call(path, false)).is_empty():
		return {"success": false, "error": "Startup source is outside the permitted saved project paths."}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null: return {"success": false, "error": "Startup source is unavailable: " + path}
	var size := file.get_length()
	if size > remaining_bytes:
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
	if not bytes.is_empty(): hash.update(bytes)
	var result := {"success": true, "sha256": hash.finish().hex_encode(), "text_hash": text.sha256_text(), "text": text, "byte_count": size}
	if include_md5:
		hash.start(HashingContext.HASH_MD5)
		if not bytes.is_empty(): hash.update(bytes)
		result["md5"] = hash.finish().hex_encode()
	return result
