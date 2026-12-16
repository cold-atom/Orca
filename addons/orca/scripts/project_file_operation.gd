@tool
extends RefCounted

const Paths = preload("res://addons/orca/scripts/tools.gd")
const Diagnostics = preload("res://addons/orca/scripts/diagnostics_service.gd")
const References = preload("res://addons/orca/scripts/project_file_references.gd")
const NAME := "propose_file_operation"
const OPERATIONS := ["create_folder", "move", "rename", "duplicate", "delete"]
const IMPORTED := ["png", "jpg", "jpeg", "webp", "wav", "ogg", "mp3", "ttf", "otf", "svg"]
const SOURCE := ["tscn", "tres", "gd", "gdshader", "gdshaderinc", "txt", "md", "json", "cfg"]
const MAX_ITEMS := 64
const MAX_BYTES := 16 * 1024 * 1024
const MAX_MS := 1200
const FOLDER := "folder"

## The retained transaction is private to the live controller. State maps contain
## exact bytes, FOLDER or null (required absence). Only hashes survive Apply.
var _operation: String
var _prepared := false
var _source: String
var _destination: String
var _before := {}
var _after := {}
var _mapping := {}
var _uids := {}
var _review := PackedStringArray()
var _backup := ""
var _original_hashes := {}
var _applied_hashes := {}
var _reimport_hashes := {}
var _import_count := 0
var _remaining := MAX_BYTES
var _deadline: int
var _project := ProjectSettings.globalize_path("res://")
var _reviewed_references := {}
var _recovery_id := ""


static func definition() -> Dictionary:
	return {"type": "function", "function": {
		"name": NAME,
		"description": "Propose one reviewed project file operation. Use exact res:// paths without trailing slash. create_folder creates missing parents. move/rename files or folders; duplicate files only. Give a full new destination only for move/rename/duplicate. Delete requires explicit review. Closed saved files only; supported scene/resource links follow moves. Dynamic paths cannot be verified.",
		"parameters": {"type": "object", "properties": {
			"operation": {"type": "string", "enum": OPERATIONS},
			"path": {"type": "string", "maxLength": 512},
			"destination": {"type": "string", "maxLength": 512},
		}, "required": ["operation", "path"], "additionalProperties": false},
	}}


func prepare(id: String, arguments: Dictionary) -> Dictionary:
	if not _operation.is_empty() or arguments.keys().any(func(key): return key not in ["operation", "path", "destination"] or typeof(arguments[key]) != TYPE_STRING) or arguments.get("operation", "") not in OPERATIONS:
		return {"error": "Invalid project file operation."}
	_operation = arguments.operation
	_source = arguments.get("path", "")
	_destination = arguments.get("destination", "")
	_deadline = Time.get_ticks_msec() + MAX_MS
	var needs_target := _operation in ["move", "rename", "duplicate"]
	if needs_target != arguments.has("destination") or not _safe(_source) or (needs_target and not _safe(_destination)):
		return {"error": "Use canonical, unprotected res:// paths and a destination only for move, rename or duplicate."}
	if needs_target:
		if not _matches(_destination, ""): return {"error": "Destination already exists: " + _destination}
		if _source.to_lower() == _destination.to_lower() or _destination.to_lower().begins_with(_source.to_lower() + "/") or not DirAccess.dir_exists_absolute(_destination.get_base_dir()):
			return {"error": "Choose a new path in an existing folder, outside the source."}
		if _operation == "rename" and _source.get_base_dir() != _destination.get_base_dir(): return {"error": "Use move to change folders."}
	var error := _plan()
	if error.is_empty(): error = _check(_before, _after)
	if not error.is_empty(): return {"error": error}
	_prepared = true
	var summary := _operation + ": " + _source + (" → " + _destination if needs_target else "")
	return {"success": true, "kind": "project_files", "tool_name": NAME, "id": id, "filepath": _source,
		"operation": _operation, "destination": _destination, "summary": summary, "review": _review.duplicate(),
		"validation": {"valid": true}, "_file_transaction": self}


static func _safe(path: String) -> bool:
	if not path.begins_with("res://") or path.length() > 512 or path == "res://" or path.contains("\\"): return false
	var parts := path.trim_prefix("res://").split("/")
	if parts.size() > 20 or parts[0].to_lower() in ["addons", "project.godot", "override.cfg", "export_presets.cfg", "agents.md"]: return false
	for part in parts:
		if part.is_empty() or part.begins_with(".") or part.ends_with(".") or part.strip_edges() != part or not part.is_valid_filename(): return false
		for index in part.length():
			var code := part.unicode_at(index)
			if code < 32 or code == 127 or (code >= 0x202a and code <= 0x202e) or (code >= 0x2066 and code <= 0x2069): return false
	return Paths._validate_path(path, true).is_empty()


func _plan() -> String:
	if _operation == "create_folder":
		var path := "res://"
		for part in _source.trim_prefix("res://").split("/"):
			path = path.path_join(part)
			if DirAccess.dir_exists_absolute(path): continue
			_before[path] = null
			_after[path] = FOLDER
			_review.append("+ " + path + "/")
		return "That folder already exists." if _before.is_empty() else ""
	var error := _collect(_source)
	if not error.is_empty(): return error
	var references := References.new()
	error = references.scan(_mapping, _uids, _deadline, _operation == "duplicate")
	if not error.is_empty(): return error
	if _operation == "duplicate" and not references.replacements.is_empty(): return "Duplicating self-referencing resources is unsupported."
	for path: String in references.originals:
		if _before.has(path) and _before[path] == null: return "Destination already exists: " + path
		_before[path] = references.originals[path]
		_after[_mapping.get(path, path)] = references.replacements[path]
	_reviewed_references = references.replacements
	_review.append_array(references.review)
	return ""


func _collect(path: String) -> String:
	if Time.get_ticks_msec() >= _deadline or _before.size() >= MAX_ITEMS or not _safe(path): return "Unsupported path or project operation limit reached: " + path
	var target := "" if _destination.is_empty() else _destination + path.trim_prefix(_source)
	if not target.is_empty() and not _safe(target): return "Invalid destination: " + target
	var folder := DirAccess.dir_exists_absolute(path)
	if folder:
		if _operation == "duplicate": return "Only individual files can be duplicated."
		_mapping[path] = target
		_record(path, target, FOLDER, FOLDER)
		var directory := DirAccess.open(path)
		if directory == null: return "Cannot read " + path
		directory.include_hidden = true
		if directory.list_dir_begin() != OK: return "Cannot enumerate " + path
		var name := directory.get_next()
		var count := 0
		while not name.is_empty():
			count += 1
			var child := path.path_join(name)
			if count > MAX_ITEMS or directory.is_link(name) or name.begins_with("."): return "Folder has hidden, linked or too many entries."
			if name.get_extension() in ["uid", "import"]:
				if directory.current_is_dir() or not _safe(child.get_basename()): return "Invalid sidecar: " + child
				if not FileAccess.file_exists(child.get_basename()) or _companion(child.get_basename()) != child: return "Unpaired sidecar: " + child
			else:
				var error := _collect(child)
				if not error.is_empty(): return error
			name = directory.get_next()
		return ""
	var ext := path.get_extension().to_lower()
	if (ext not in SOURCE and ext not in IMPORTED) or (not target.is_empty() and target.get_extension().to_lower() != ext): return "Unsupported file type or extension change: " + path
	var bytes = _read(path, _remaining)
	if bytes == null: return "Missing or oversized project file: " + path
	_remaining -= bytes.size()
	var candidate: PackedByteArray = bytes
	var uid := ""
	if ext in ["tscn", "tres"]:
		var text: String = bytes.get_string_from_utf8()
		if text.to_utf8_buffer() != bytes or not text.begins_with("[gd_scene " if ext == "tscn" else "[gd_resource "): return "Invalid resource header: " + path
		uid = _uid(text.get_slice("\n", 0))
		if _operation == "duplicate" and not uid.is_empty():
			var header := text.get_slice("\n", 0)
			candidate = (header.replace(uid, _fresh_uid()) + text.substr(header.length())).to_utf8_buffer()
	if ext == "gd":
		if bytes.size() > References.MAX_TEXT: return "Script exceeds the 2 MiB limit."
		var script_text: String = bytes.get_string_from_utf8()
		if script_text.to_utf8_buffer() != bytes or script_text.contains("@tool") or script_text.contains("_static_init") or script_text.contains("static var"): return "Only non-tool scripts without static initialization are supported."
		if _operation in ["duplicate", "delete"] and script_text.contains("class_name"): return "Cannot safely duplicate or delete a registered global class."
	_record(path, target, bytes, candidate)
	_mapping[path] = target
	var companion := _companion(path)
	for suffix in [".uid", ".import"]:
		var side: String = path + suffix
		if not _safe(side) or (not target.is_empty() and not _safe(target + suffix)): return "Unsafe sidecar path."
		if not FileAccess.file_exists(side):
			if side == companion: return "Wait for Godot to finish importing " + path
			if not target.is_empty() and (FileAccess.file_exists(target + suffix) or DirAccess.dir_exists_absolute(target + suffix)): return "Destination sidecar exists."
			continue
		if side != companion: return "Unexpected companion: " + side
		var data = _read(side, mini(256 * 1024, _remaining))
		if data == null: return "Cannot read sidecar: " + side
		_remaining -= data.size()
		var content: String = data.get_string_from_utf8()
		uid = content.strip_edges() if suffix == ".uid" else _uid(content)
		if uid.is_empty() or content.to_utf8_buffer() != data: return "Cannot preserve sidecar identity: " + side
		if _operation == "duplicate": content = content.replace(uid, _fresh_uid())
		if suffix == ".import":
			_import_count += 1
			if _import_count > 4: return "Organize at most four imported assets at once."
			# Godot regenerates the path-derived cache names on import. Bind the
			# expected new metadata now, without accepting arbitrary later edits.
			var marker := 'source_file="' + path + '"'
			var importer := content.get_slice('importer="', 1).get_slice('"', 0)
			if importer not in ["texture", "wav", "oggvorbisstr", "mp3", "font_data_dynamic"] or content.count(marker) != 1 or not content.contains(_cache_prefix(path)) or content.contains("import_script/"):
				return "Unsupported or stale import metadata: " + side
			if not target.is_empty():
				# Preserve the usable remap until the scan generates the new artifact.
				var imported := content.replace(marker, 'source_file="' + target + '"').replace(_cache_prefix(path), _cache_prefix(target))
				_reimport_hashes[target + suffix] = imported.sha256_text()
		_record(side, "" if target.is_empty() else target + suffix, data, content.to_utf8_buffer())
	if not uid.is_empty():
		var number := ResourceUID.text_to_id(uid)
		if number == ResourceUID.INVALID_ID or _uids.has(uid) or (ResourceUID.has_id(number) and ResourceUID.get_id_path(number) != path): return "Ambiguous resource UID: " + path
		_uids[uid] = path
		if _operation == "duplicate": _review.append(uid + " → " + _identity(target, _after))
	return ""


static func _cache_prefix(path: String) -> String:
	return "res://.godot/imported/" + path.get_file() + "-" + path.md5_text() + "."


static func _companion(path: String) -> String:
	var ext := path.get_extension().to_lower()
	if ext in IMPORTED: return path + ".import"
	if ext in ["gd", "gdshader", "gdshaderinc"]: return path + ".uid"
	return ""


static func _identity(path: String, state: Dictionary) -> String:
	var side := _companion(path)
	if not side.is_empty():
		var text: String = state[side].get_string_from_utf8()
		return text.strip_edges() if side.ends_with(".uid") else _uid(text)
	if path.get_extension().to_lower() in ["tscn", "tres"]:
		return _uid(state[path].get_string_from_utf8().get_slice("\n", 0))
	return ""


static func _uid(text: String) -> String:
	var pattern := RegEx.new()
	pattern.compile('\\buid="(uid://[a-z0-9]+)"')
	var found := pattern.search(text)
	return found.get_string(1) if found != null else ""


static func _fresh_uid() -> String:
	return ResourceUID.id_to_text(ResourceUID.create_id())


func _record(path: String, target: String, original, candidate) -> void:
	_before[path] = original
	_after[path] = original if _operation == "duplicate" else null
	if not target.is_empty():
		_before[target] = null
		_after[target] = candidate
	_review.append(path + (" → " + target if not target.is_empty() else ""))


static func _read(path: String, limit: int):
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null: return null
	var size := file.get_length()
	if size > limit: return null
	var bytes := file.get_buffer(size)
	return bytes if bytes.size() == size and file.get_length() == size else null


static func _digest(value) -> String:
	if value == null: return ""
	if value is String: return FOLDER
	var hash := HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	if not value.is_empty(): hash.update(value)
	return hash.finish().hex_encode()


static func _hashes(state: Dictionary) -> Dictionary:
	var hashes := {}
	for path in state: hashes[path] = _digest(state[path])
	return hashes


static func _matches(path: String, expected: String) -> bool:
	if not _safe(path): return false
	if expected.is_empty(): return not FileAccess.file_exists(path) and not DirAccess.dir_exists_absolute(path)
	if expected == FOLDER: return DirAccess.dir_exists_absolute(path)
	var bytes = _read(path, MAX_BYTES)
	return bytes != null and _digest(bytes) == expected


func _check(current: Dictionary, desired: Dictionary) -> String:
	if not Engine.is_editor_hint() or _project != ProjectSettings.globalize_path("res://"): return "A matching editor project is required."
	var fs := EditorInterface.get_resource_filesystem()
	if fs.is_scanning() or fs.is_importing(): return "Wait for the editor filesystem to settle."
	var editor := EditorInterface.get_script_editor()
	if not editor.get_unsaved_files().is_empty() or not EditorInterface.get_unsaved_scenes().is_empty(): return "Save unsaved scripts and scenes before organizing project files."
	var open := Array(EditorInterface.get_open_scenes())
	for script in editor.get_open_scripts(): open.append(script.resource_path)
	var total := 0
	var output := 0
	for path: String in current:
		if current[path] is PackedByteArray: total += current[path].size()
		if desired[path] is PackedByteArray: output += desired[path].size()
		if maxi(total, output) > MAX_BYTES or current.size() > MAX_ITEMS or Time.get_ticks_msec() >= _deadline: return "Project file operation exceeded its byte, item or time bound."
		if path in open: return "Close the open resource first: " + path
		if ResourceLoader.has_cached(path):
			# The graphical editor caches scripts for documentation even when
			# no tab is open. Only a byte-identical, closed GDScript may follow.
			var cached := ResourceLoader.get_cached_ref(path)
			if not cached is GDScript or not current[path] is PackedByteArray or cached.source_code.to_utf8_buffer() != current[path]:
				return "Resource is still loaded by the editor: " + path
		if path.get_extension() not in ["uid", "import"]:
			for suffix in [".uid", ".import"]:
				if not current.has(path + suffix) and not _matches(path + suffix, ""): return "Unexpected sidecar: " + path + suffix
		if not _matches(path, _digest(current[path])): return "Path changed, is unsafe or already exists: " + path
		if current[path] is String:
			var folder := DirAccess.open(path)
			if folder == null: return "Cannot inspect " + path
			folder.include_hidden = true
			if folder.list_dir_begin() != OK: return "Cannot inspect " + path
			var child := folder.get_next()
			while not child.is_empty():
				if current.get(path.path_join(child)) == null or folder.is_link(child): return "Folder contents changed: " + path
				child = folder.get_next()
		if path.get_extension().to_lower() == "gd" and desired[path] is PackedByteArray:
			var text: String = desired[path].get_string_from_utf8()
			if text.to_utf8_buffer() != desired[path] or text.contains("@tool") or text.contains("_static_init") or not Diagnostics.validate_source(path, text).valid: return "Unsupported or invalid GDScript: " + path
	for path: String in _mapping:
		for resource: String in [path, _mapping[path]]:
			if resource.is_empty() or not desired[resource] is PackedByteArray: continue
			var uid := _identity(resource, desired)
			if uid.is_empty(): continue
			var number := ResourceUID.text_to_id(uid)
			if not ResourceUID.has_id(number): continue
			var existing := ResourceUID.get_id_path(number)
			if existing == resource and (current[resource] != null or _operation != "duplicate"): continue
			if _operation != "duplicate" and existing in [path, _mapping[path]] and current[existing] != null: continue
			return "Resource UID now belongs to another file: " + resource
	return ""


func apply(authorized: Callable) -> String:
	if not _prepared or not authorized.is_valid() or not authorized.call(): return "Error: File review is no longer active."
	_prepared = false
	_deadline = Time.get_ticks_msec() + MAX_MS
	var error := _check(_before, _after)
	if not error.is_empty(): return "Conflict: " + error
	if _operation in ["move", "rename", "delete"]:
		var references := References.new()
		error = references.scan(_mapping, _uids, _deadline)
		if not error.is_empty(): return "Conflict: " + error
		if references.replacements != _reviewed_references: return "Conflict: The reviewed dependency edits changed."
	_original_hashes = _hashes(_before)
	if not _save_originals(): return "Error: Could not verify the recovery copy. No project files changed."
	var result := _commit(_before, _after, authorized)
	if result.is_empty():
		_applied_hashes = _hashes(_after)
		_applied_hashes.merge(_reimport_hashes, true)
		result = "Applied %s: %s%s." % [_operation, _source, " → " + _destination if not _destination.is_empty() else ""]
		if not _reviewed_references.is_empty(): result += " Updated references in %d saved files." % _reviewed_references.size()
		if _operation != "create_folder": result += " Dynamic paths are not verified."
		if not _reimport_hashes.is_empty(): result += " Godot import requested; wait for it to finish."
	_before.clear()
	_after.clear()
	_reviewed_references.clear()
	return result


func evidence() -> Dictionary:
	var paths := {}
	for path in _applied_hashes:
		if _applied_hashes[path] != _original_hashes[path] and _applied_hashes[path] != FOLDER and _original_hashes[path] != FOLDER:
			paths[path] = _applied_hashes[path]
	return paths


func recovery_location() -> String:
	if _backup.is_empty() or not _valid_backup_path(_backup) or not DirAccess.dir_exists_absolute(_backup): return ""
	return "Orca/file-recovery/" + _recovery_id


func revert(authorized: Callable) -> String:
	if not authorized.is_valid() or not authorized.call() or _applied_hashes.is_empty(): return "Error: No live file recovery is available."
	_deadline = Time.get_ticks_msec() + MAX_MS
	var current := {}
	var original := {}
	var budget := MAX_BYTES * 2
	for path: String in _applied_hashes:
		if not _safe(path): return "Conflict: The project path is now unsafe."
		for restoring in [false, true]:
			var expected: String = _original_hashes[path] if restoring else _applied_hashes[path]
			var state := original if restoring else current
			if restoring and _original_hashes[path] == _applied_hashes[path]:
				original[path] = current[path]
				continue
			if expected in ["", FOLDER]:
				state[path] = null if expected.is_empty() else FOLDER
				continue
			var source := _backup_path(path) if restoring else path
			if restoring and not _valid_backup_path(source): return "Error: Invalid recovery location."
			var bytes = _read(source, budget)
			if bytes == null or _digest(bytes) != expected: return "Error: File or recovery data changed: " + path
			budget -= bytes.size()
			state[path] = bytes
	var error := _check(current, original)
	if not error.is_empty(): return "Error: " + error
	# Do not undo a move or remove a duplicate beneath a new dependent.
	if not _destination.is_empty():
		var inverse := {}
		var ids := {}
		for path in _mapping:
			var target: String = _mapping[path]
			inverse[target] = "" if _operation == "duplicate" else path
			if current[target] is String: continue
			var uid := _identity(target, current)
			if not uid.is_empty(): ids[uid] = target
		var references := References.new()
		error = references.scan(inverse, ids, _deadline)
		if not error.is_empty(): return "Error: " + error
		for path in references.replacements:
			if original.get(inverse.get(path, path)) != references.replacements[path]: return "Error: A new dependency prevents Revert: " + path
	var result := _commit(current, original, authorized)
	if not result.is_empty(): return result
	_applied_hashes.clear()
	return "Reverted %s: %s" % [_operation, _source]


func _backup_path(path: String) -> String:
	return _backup.path_join(path.trim_prefix("res://"))


func _valid_backup_path(path: String) -> bool:
	var root := OS.get_data_dir()
	return path.begins_with(root + "/") and not Paths._path_contains_symlink(root, path.trim_prefix(root + "/"))


func _save_originals() -> bool:
	if _operation in ["create_folder", "duplicate"]: return true
	_recovery_id = _project.sha256_text().left(16) + "/" + Crypto.new().generate_random_bytes(16).hex_encode()
	_backup = OS.get_data_dir().path_join("Orca/file-recovery").path_join(_recovery_id)
	if _backup.begins_with(_project) or not _valid_backup_path(_backup) or DirAccess.dir_exists_absolute(_backup): return false
	for path in _before:
		if _before[path] == null: continue
		var location := _backup_path(path)
		if not _valid_backup_path(location): return false
		var directory := location if _before[path] is String else location.get_base_dir()
		if DirAccess.make_dir_recursive_absolute(directory) != OK: return false
		if _before[path] is PackedByteArray and not _store(location, _before[path]): return false
	return true


static func _store(path: String, bytes: PackedByteArray) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null: return false
	file.store_buffer(bytes)
	file.flush()
	file.close()
	return _read(path, bytes.size()) == bytes


func _commit(current: Dictionary, desired: Dictionary, authorized: Callable) -> String:
	# Publish parents and candidates before removing sources. Recheck every path
	# at the write boundary; undo only steps whose exact outputs still match.
	var create := []
	var write := []
	var remove := []
	var folders := []
	for path in desired:
		if current[path] == desired[path]: continue
		if desired[path] is String: create.append(path)
		elif desired[path] is PackedByteArray: write.append(path)
		elif current[path] is String: folders.append(path)
		else: remove.append(path)
	create.sort()
	folders.sort()
	folders.reverse()
	var completed := []
	var failure := ""
	for path in create + write + remove + folders:
		if Time.get_ticks_msec() >= _deadline or not authorized.call() or not _replace(path, current[path], desired[path]):
			failure = path
			break
		completed.append(path)
	if failure.is_empty():
		for path in desired:
			if not _matches(path, _digest(desired[path])):
				failure = path
				break
	var restored := true
	if not failure.is_empty():
		completed.reverse()
		for path in completed:
			if not _replace(path, desired[path], current[path]): restored = false
		for path in current:
			if not _matches(path, _digest(current[path])): restored = false
	if failure.is_empty(): _sync_editor_paths(current, desired)
	EditorInterface.get_resource_filesystem().scan()
	if not restored: return "Recovery required: Check the project files before continuing."
	if not failure.is_empty(): return "Error: Operation stopped and rolled back at " + failure
	return ""


func _sync_editor_paths(current: Dictionary, desired: Dictionary) -> void:
	# A filesystem scan alone can leave a deleted UID mapped to a missing path.
	# Update only the reviewed identities, after verifying every disk write.
	for source: String in _mapping:
		for path: String in [source, _mapping[source]]:
			if path.is_empty() or current[path] is String or desired[path] is String or current[path] == desired[path]: continue
			if desired[path] == null and path.get_extension().to_lower() == "gd":
				var cached := ResourceLoader.get_cached_ref(path)
				if cached is GDScript and cached.source_code.to_utf8_buffer() == current[path]:
					var moved_to: String = _mapping[source] if path == source else source
					cached.resource_path = "" if _operation == "duplicate" else moved_to
			var uid := _identity(path, current if desired[path] == null else desired)
			if uid.is_empty(): continue
			var number := ResourceUID.text_to_id(uid)
			if desired[path] == null:
				if ResourceUID.has_id(number) and ResourceUID.get_id_path(number) == path: ResourceUID.remove_id(number)
			elif not ResourceUID.has_id(number):
				ResourceUID.add_id(number, path)
			elif ResourceUID.get_id_path(number) in [source, _mapping[source]]:
				ResourceUID.set_id(number, path)


static func _replace(path: String, original, candidate) -> bool:
	var expected := _digest(original)
	if not _matches(path, expected): return false
	if candidate == null: return DirAccess.remove_absolute(path) == OK
	if candidate is String: return DirAccess.make_dir_absolute(path) == OK
	var temporary := path.get_base_dir().path_join(".orca_tmp_" + Crypto.new().generate_random_bytes(16).hex_encode())
	if not _store(temporary, candidate) or not _matches(path, expected) or DirAccess.rename_absolute(temporary, path) != OK:
		if FileAccess.file_exists(temporary): DirAccess.remove_absolute(temporary)
		return false
	return true
