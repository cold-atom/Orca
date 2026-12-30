@tool
extends RefCounted

const Paths = preload("res://addons/orca/scripts/tools.gd")
const Diagnostics = preload("res://addons/orca/scripts/diagnostics_service.gd")
const EditorContext = preload("res://addons/orca/scripts/editor_context.gd")
const References = preload("res://addons/orca/scripts/project_file_references.gd")
const SpriteTransaction = preload("res://addons/orca/scripts/editor_sprite_texture_transaction.gd")
const InstanceRemoval = preload("res://addons/orca/scripts/editor_instance_removal.gd")
const LocalAssetImport = preload("res://addons/orca/scripts/local_asset_import.gd")
const JobPreview = preload("res://addons/orca/scripts/isolated_job_preview.gd")
const NAME := "propose_file_operation"
const IMPORT_PREVIEW := "import_preview"
const OPERATIONS := ["create_folder", "move", "rename", "duplicate", "delete"]
const IMPORTED := ["png", "jpg", "jpeg", "webp", "wav", "ogg", "mp3", "ttf", "otf", "svg"]
const SOURCE := ["tscn", "tres", "gd", "gdshader", "gdshaderinc", "txt", "md", "json", "cfg"]
const MAX_RELATED_PATHS := 3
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
var _related_paths := PackedStringArray()
var _restore_order := PackedStringArray()
var _group_dependencies := {}
var _group_external_dependencies := {}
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
var revert_conflict := false


static func definition() -> Dictionary:
	return {"type": "function", "function": {
		"name": NAME,
		"description": "Send alone. Review saved res:// paths. create_folder includes parents. Move, rename and duplicate take a full destination; duplicate files only. Delete needs approval. Resolve any reported blocker before retrying.",
		"parameters": {"type": "object", "properties": {
			"operation": {"type": "string", "enum": OPERATIONS},
			"path": {"type": "string", "maxLength": 512},
			"destination": {"type": "string", "maxLength": 512},
			"related_paths": {"type": "array", "minItems": 1, "maxItems": MAX_RELATED_PATHS,
				"items": {"type": "string", "maxLength": 512},
				"description": "Delete only. Distinct requested files, no folders or sidecars. No dependents are added automatically."},
		}, "required": ["operation", "path"], "additionalProperties": false},
	}}


func prepare(id: String, arguments: Dictionary, expected_source_hash: String = "", expected_related_hashes: Dictionary = {}) -> Dictionary:
	if not _operation.is_empty() or arguments.get("operation", "") not in OPERATIONS:
		return {"error": "Invalid project file operation."}
	for key in arguments:
		if key == "related_paths": continue
		if key not in ["operation", "path", "destination"] or typeof(arguments[key]) != TYPE_STRING:
			return {"error": "Invalid project file operation."}
	_operation = arguments.operation
	_source = arguments.get("path", "")
	_destination = arguments.get("destination", "")
	_deadline = Time.get_ticks_msec() + MAX_MS
	var needs_target := _operation in ["move", "rename", "duplicate"]
	if needs_target != arguments.has("destination") or not _safe(_source) or (needs_target and not _safe(_destination)):
		return {"error": "Use canonical, unprotected res:// paths and a destination only for move, rename or duplicate."}
	if arguments.has("related_paths"):
		var selection_error := _select_related_paths(arguments["related_paths"])
		if not selection_error.is_empty(): return {"error": selection_error}
	if expected_related_hashes.size() > _related_paths.size():
		return {"error": LocalAssetImport.ATTACHED_IMAGE_CHANGED}
	if needs_target:
		if not _matches(_destination, ""): return {"error": "Destination already exists: " + _destination}
		if _source.to_lower() == _destination.to_lower() or _destination.to_lower().begins_with(_source.to_lower() + "/") or not DirAccess.dir_exists_absolute(_destination.get_base_dir()):
			return {"error": "Choose a new path in an existing folder, outside the source."}
		if _operation == "rename" and _source.get_base_dir() != _destination.get_base_dir(): return {"error": "Use move to change folders."}
	var blocker := {}
	var error := _plan(blocker)
	if error.is_empty() and not expected_source_hash.is_empty() and _digest(_before.get(_source)) != expected_source_hash:
		return {"error": LocalAssetImport.ATTACHED_IMAGE_CHANGED}
	if error.is_empty():
		for path in expected_related_hashes:
			if not path is String or path not in _related_paths or _digest(_before.get(path)) != expected_related_hashes[path]:
				return {"error": LocalAssetImport.ATTACHED_IMAGE_CHANGED}
	if error.is_empty(): error = _check(_before, _after, blocker)
	if not error.is_empty():
		var failure := {"error": error}
		if _operation == "delete" and not blocker.is_empty(): failure["file_blocker"] = blocker
		return failure
	_prepared = true
	var summary := _operation + ": " + _source + (" → " + _destination if needs_target else "")
	var proposal := {"success": true, "kind": "project_files", "tool_name": NAME, "id": id, "filepath": _source,
		"operation": _operation, "destination": _destination, "summary": summary, "review": _review.duplicate(),
		"validation": {"valid": true}, "_file_transaction": self}
	if not _related_paths.is_empty():
		proposal["related_paths"] = _related_paths.duplicate()
		proposal["summary"] = "%s (%d files)" % [summary, _review.size()]
	return proposal


func _select_related_paths(paths: Variant) -> String:
	if _operation != "delete" or not paths is Array or paths.is_empty() or paths.size() > MAX_RELATED_PATHS:
		return "Only Delete accepts 1–3 additional file paths."
	var project := DirAccess.open("res://")
	if project == null: return "Cannot inspect the project directory."
	var selected := PackedStringArray()
	for path in [_source] + paths:
		if not path is String or not _safe(path) or not FileAccess.file_exists(path) \
				or path.get_extension().to_lower() not in SOURCE + IMPORTED:
			return "Grouped Delete requires exact supported saved files. Folders and direct companions are not supported."
		for previous in selected:
			if path.nocasecmp_to(previous) == 0 or project.is_equivalent(previous, path):
				return "Grouped Delete requires distinct file paths: " + path
		selected.append(path)
	_related_paths = selected.slice(1)
	return ""


func prepare_preview_import(id: String, tool: String, path: String, image: Dictionary) -> Dictionary:
	# Only the controller's live result path uses this entry point. It is
	# deliberately absent from OPERATIONS and cannot accept a source pathname.
	if not _operation.is_empty() or path.get_extension().to_lower() != "png" \
			or not _safe(path) or not LocalAssetImport.destination_error(path).is_empty():
		return {"error": "Choose one unoccupied project PNG path in an existing folder."}
	var checked := JobPreview.checked_image(image.get("data"), image.get("id"))
	if checked.is_empty():
		return {"error": "The isolated preview no longer matches its validated bytes."}
	var bytes := Marshalls.base64_to_raw(checked["data"])
	_operation = IMPORT_PREVIEW
	_source = path
	_before[path] = null
	_after[path] = bytes
	_deadline = Time.get_ticks_msec() + MAX_MS
	var error := _check(_before, _after)
	if not error.is_empty():
		return {"error": error}
	_prepared = true
	return {"success": true, "kind": "project_files", "tool_name": tool, "id": id, "filepath": path,
		"operation": IMPORT_PREVIEW, "summary": "Import preview: " + path, "review": [path],
		"artifact_preview": checked, "artifact_bytes": bytes.size(),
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


func _plan(blocker: Dictionary) -> String:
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
	for path in _related_paths:
		error = _collect(path)
		if not error.is_empty(): return error
	var references := References.new()
	error = _scan_references(references)
	if not error.is_empty():
		var reference := references.delete_reference
		if not reference.is_empty():
			blocker.assign(file_blocker("referenced", error, reference.path, reference.owner))
		return error
	if not _related_paths.is_empty():
		_restore_order = _group_restore_order(references.group_dependencies)
		if _restore_order.is_empty(): return "Grouped Delete cannot safely restore files with cyclic references."
		_group_dependencies = references.group_dependencies
		_group_external_dependencies = references.group_external_dependencies
	if _operation == "duplicate" and not references.replacements.is_empty(): return "Duplicating self-referencing resources is unsupported."
	for path: String in references.originals:
		if _before.has(path) and _before[path] == null: return "Destination already exists: " + path
		_before[path] = references.originals[path]
		_after[_mapping.get(path, path)] = references.replacements[path]
	_reviewed_references = references.replacements
	_review.append_array(references.review)
	return ""


func _scan_references(references: References) -> String:
	if _related_paths.is_empty():
		return references.scan(_mapping, _uids, _deadline, _operation == "duplicate")
	var paths := {}
	for path in _before: paths[path] = ""
	return references.scan(paths, _uids, _deadline, false, true)


func _group_restore_order(dependencies: Dictionary) -> PackedStringArray:
	# Publish sidecars before their sources; publish dependents last. Apply
	# removes the same paths in reverse order.
	for path in _mapping:
		var sidecar := _companion(path)
		if _before.has(sidecar): dependencies.get_or_add(path, {})[sidecar] = true
	var remaining := _before.keys()
	var order := PackedStringArray()
	while not remaining.is_empty():
		var index := remaining.find_custom(func(path):
			return dependencies.get(path, {}).keys().all(func(required): return required in order))
		if index < 0: return PackedStringArray()
		order.append(remaining.pop_at(index))
	return order


func _collect(path: String) -> String:
	if Time.get_ticks_msec() >= _deadline or _before.size() >= MAX_ITEMS or not _safe(path): return "Unsupported path or project operation limit reached: " + path
	var target := "" if _destination.is_empty() else _destination + path.trim_prefix(_source)
	if not target.is_empty() and not _safe(target): return "Invalid destination: " + target
	var folder := DirAccess.dir_exists_absolute(path)
	if folder:
		if not _related_paths.is_empty(): return "A grouped Delete member is no longer a file: " + path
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
		var header := text.get_slice("\n", 0)
		var terminator := header.rstrip(" \t\r").length() - 1
		if header.length() > 16384 or header[terminator] != "]": return "Invalid or oversized resource header: " + path
		var identity := References.serialized_field(header, "uid")
		if not identity.is_empty():
			if not identity.get("valid", false) or not References.valid_uid(identity["value"]):
				return "Ambiguous resource UID: " + path
			uid = identity["value"]
		if _operation == "duplicate":
			var fresh := _fresh_uid()
			if fresh == uid: return "Could not mint a distinct resource UID: " + path
			var start: int = identity.get("start", terminator)
			var replacement := ' uid="%s"' % fresh if uid.is_empty() else fresh
			candidate = (text.left(start) + replacement + text.substr(start + uid.length())).to_utf8_buffer()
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
		if not References.valid_uid(uid) or content.to_utf8_buffer() != data: return "Cannot preserve sidecar identity: " + side
		if _operation == "duplicate":
			var fresh := _fresh_uid()
			if fresh == uid: return "Could not mint a distinct resource UID: " + path
			content = content.replace(uid, fresh)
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
				# This is a permitted Godot rewrite, not the committed disk state.
				var imported := content.replace(marker, 'source_file="' + target + '"').replace(_cache_prefix(path), _cache_prefix(target))
				# Godot writes its regenerated ConfigFile with LF. Keep original
				# bytes (including CRLF) separately for skipped imports and recovery.
				_reimport_hashes[target + suffix] = imported.replace("\r\n", "\n").sha256_text()
		_record(side, "" if target.is_empty() else target + suffix, data, content.to_utf8_buffer())
	if not uid.is_empty():
		var number := ResourceUID.text_to_id(uid)
		if number == ResourceUID.INVALID_ID or _uids.has(uid) or (ResourceUID.has_id(number) and ResourceUID.get_id_path(number) != path): return "Ambiguous resource UID: " + path
		_uids[uid] = path
	if _operation == "duplicate":
		var new_uid := _identity(target, _after)
		if not new_uid.is_empty(): _review.append((uid + " → " if not uid.is_empty() else "New UID: ") + new_uid)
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
	var field := References.serialized_field(text, "uid")
	return field["value"] if field.get("valid", false) else ""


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
	return Paths._read_disk_bytes(ProjectSettings.globalize_path(path), limit)


static func _digest(value) -> String:
	if value == null: return ""
	if value is String: return FOLDER
	return Paths._disk_bytes_hash(value)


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


static func file_blocker(code: String, message: String, path := "", owner := "") -> Dictionary:
	return {"code": code, "message": message, "path": path, "owner": owner}


static func editor_state_blocker() -> Dictionary:
	var fs := EditorInterface.get_resource_filesystem()
	if fs.is_scanning() or fs.is_importing():
		return file_blocker("filesystem_busy", "Wait for the editor filesystem to settle.")
	if not EditorInterface.get_script_editor().get_unsaved_files().is_empty() or not EditorInterface.get_unsaved_scenes().is_empty():
		return file_blocker("save_required", "Save unsaved scripts and scenes before organizing project files.")
	return {}


static func _open_resources() -> PackedStringArray:
	var open := EditorInterface.get_open_scenes()
	for script in EditorInterface.get_script_editor().get_open_scripts(): open.append(script.resource_path)
	return open


static func _resource_blocker(path: String, open: PackedStringArray, undo_textures: PackedStringArray,
		undo_scenes: PackedStringArray, changed: bool, bytes: Variant) -> Dictionary:
	if EditorContext.contains_editor_file(path, open):
		return file_blocker("open_resource", "Close the open resource first: " + path, path)
	if changed and EditorContext.contains_editor_file(path, undo_textures):
		return file_blocker("retained_texture", "Texture is still retained by an editor scene or Undo history: " + path, path)
	if changed and path.get_extension().to_lower() == "tscn" and EditorContext.contains_editor_file(path, undo_scenes):
		return file_blocker("retained_instance",
			"A linked instance of %s is still retained by editor Undo. Save and close the level that used it before preparing a fresh review." % path, path)
	if ResourceLoader.has_cached(path):
		var cached := ResourceLoader.get_cached_ref(path)
		# The graphical editor caches scripts for documentation even when
		# no tab is open. Only a byte-identical, closed GDScript may follow.
		if cached is GDScript and bytes is PackedByteArray and cached.source_code.to_utf8_buffer() == bytes:
			return {}
		if cached != null and EditorInterface.get_inspector().get_edited_object() == cached:
			return file_blocker("inspected_resource", "The Inspector is displaying %s. Inspect something else, then recheck. If it stays loaded, close the saved tab where you inspected it." % path, path)
		return file_blocker("cached_resource", "Resource is still loaded by the editor: %s. Close any saved tabs using it and recheck. If it stays loaded, reopen the project and request a fresh Delete review." % path, path)
	return {}


static func delete_resource_blocker(paths: Array) -> Dictionary:
	var open := _open_resources()
	var undo_textures := SpriteTransaction.retained_texture_paths()
	var undo_scenes := InstanceRemoval.retained_scene_paths()
	for path: String in paths:
		var blocker := _resource_blocker(path, open, undo_textures, undo_scenes, true, null)
		if not blocker.is_empty(): return blocker
	return {}


func _check(current: Dictionary, desired: Dictionary, blocker: Dictionary = {}) -> String:
	if not Engine.is_editor_hint() or _project != ProjectSettings.globalize_path("res://"): return "A matching editor project is required."
	blocker.assign(editor_state_blocker())
	if not blocker.is_empty(): return blocker.message
	var open := _open_resources()
	var undo_textures := SpriteTransaction.retained_texture_paths()
	var undo_scenes := InstanceRemoval.retained_scene_paths()
	var total := 0
	var output := 0
	for path: String in current:
		if current[path] is PackedByteArray: total += current[path].size()
		if desired[path] is PackedByteArray: output += desired[path].size()
		if maxi(total, output) > MAX_BYTES or current.size() > MAX_ITEMS or Time.get_ticks_msec() >= _deadline: return "Project file operation exceeded its byte, item or time bound."
		blocker.assign(_resource_blocker(path, open, undo_textures, undo_scenes, current[path] != desired[path], current[path]))
		if not blocker.is_empty(): return blocker.message
		if path.get_extension() not in ["uid", "import"]:
			for suffix in [".uid", ".import"]:
				if not current.has(path + suffix) and not _matches(path + suffix, ""): return "Unexpected sidecar: " + path + suffix
		if not _matches(path, _digest(current[path])):
			blocker.assign(file_blocker("stale_files", "Path changed, is unsafe or already exists: " + path, path))
			return blocker.message
		var dependency_error := _check_group_external_dependencies(path)
		if not dependency_error.is_empty(): return dependency_error
		var parent := path.get_base_dir()
		if desired[path] != null and desired.get(parent) != FOLDER and not DirAccess.dir_exists_absolute(parent):
			return "Required parent directory is missing: " + parent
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
			var validation_path := path
			if current[path] == null and _operation in ["move", "rename"] and text.contains("class_name"):
				var previous = _mapping[path] if _mapping.has(path) else _mapping.find_key(path)
				if previous != null and current.get(previous) == desired[path] and desired.get(previous) == null:
					# Godot still registers the current file as this class.
					# Compile those exact bytes at its registered path. The
					# reference scan independently denies relative relocations.
					for registered in ProjectSettings.get_global_class_list():
						if Time.get_ticks_msec() >= _deadline: return "Global class inspection exceeded its time bound."
						if registered.get("path") == previous:
							validation_path = previous
							break
			if text.to_utf8_buffer() != desired[path] or text.contains("@tool") or text.contains("_static_init") \
				or not Diagnostics.validate_source(validation_path, text).valid:
				return "Unsupported or invalid GDScript: " + path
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


func apply(authorized: Callable, helper: String = "") -> String:
	if not _prepared or not authorized.is_valid() or not authorized.call(): return "Error: File review is no longer active."
	_prepared = false
	_deadline = Time.get_ticks_msec() + MAX_MS
	var error := _check(_before, _after)
	if not error.is_empty(): return "Conflict: " + error
	if _operation == IMPORT_PREVIEW and not LocalAssetImport._validate_bytes(_after[_source], "png"):
		return "Error: The preview did not pass PNG validation."
	if _operation in ["move", "rename", "delete"]:
		var references := References.new()
		error = _scan_references(references)
		if not error.is_empty(): return "Conflict: " + error
		if references.replacements != _reviewed_references: return "Conflict: The reviewed dependency edits changed."
		if not _restore_order.is_empty() and (_group_restore_order(references.group_dependencies) != _restore_order \
				or references.group_dependencies != _group_dependencies \
				or references.group_external_dependencies != _group_external_dependencies):
			return "Conflict: The reviewed deletion dependencies changed."
	if helper.is_empty() and _needs_file_helper(_before, _after):
		return "Error: This file operation requires the matching verified Orca native helper."
	_original_hashes = _hashes(_before)
	if not _save_originals(): return "Error: Could not verify the recovery copy. No project files changed."
	var result := _commit(_before, _after, authorized, helper)
	if result.is_empty() or result.begins_with("Cleanup required:"):
		var cleanup := result
		_applied_hashes = _hashes(_after)
		if _operation == IMPORT_PREVIEW:
			result = "Copied " + _source + "."
		elif not _restore_order.is_empty():
			result = "Applied delete to %d files:\n%s\n" % [_review.size(), "\n".join(_review)]
		else:
			result = "Applied %s: %s%s." % [_operation, _source, " → " + _destination if not _destination.is_empty() else ""]
		if not _reviewed_references.is_empty(): result += " Updated references in %d saved files." % _reviewed_references.size()
		if _operation not in ["create_folder", IMPORT_PREVIEW]: result += " Dynamic paths are not verified."
		if not _reimport_hashes.is_empty(): result += " Godot import requested; wait for it to finish."
		if not cleanup.is_empty(): result = "Cleanup required: " + result + " " + cleanup.trim_prefix("Cleanup required: ")
	_before.clear()
	_after.clear()
	_reviewed_references.clear()
	return result


func observe_preview_import(bytes: int, observed_hash: String) -> bool:
	if _operation != IMPORT_PREVIEW or observed_hash.is_empty() or _applied_hashes.size() != 1 \
			or not LocalAssetImport._verified_import(_source, _applied_hashes.get(_source, ""), bytes):
		return false
	var sidecar := _source + ".import"
	if not _safe(sidecar):
		return false
	var metadata = _read(sidecar, 16 * 1024)
	if metadata == null:
		return false
	var config := ConfigFile.new()
	if config.parse(metadata.get_string_from_utf8()) != OK or config.get_value("deps", "source_file", "") != _source:
		return false
	var uid: Variant = config.get_value("remap", "uid", "")
	if not uid is String or not References.valid_uid(uid) or _digest(metadata) != observed_hash or not _matches(sidecar, observed_hash):
		return false
	_original_hashes[sidecar] = ""
	_applied_hashes[sidecar] = observed_hash
	_uids[uid] = _source
	_mapping[_source] = ""
	return true


func evidence() -> Dictionary:
	var paths := {}
	for path in _applied_hashes:
		if _applied_hashes[path] != _original_hashes[path] and _applied_hashes[path] != FOLDER and _original_hashes[path] != FOLDER:
			paths[path] = _applied_hashes[path]
	return paths


func expected_reimports() -> Dictionary:
	return _reimport_hashes.duplicate()


func recovery_location() -> String:
	if _backup.is_empty() or not _valid_backup_path(_backup) or not DirAccess.dir_exists_absolute(_backup): return ""
	return "Orca/file-recovery/" + _recovery_id


func revert(authorized: Callable, helper: String = "") -> String:
	revert_conflict = false
	if not authorized.is_valid() or not authorized.call() or _applied_hashes.is_empty(): return "Error: No live file recovery is available."
	_deadline = Time.get_ticks_msec() + MAX_MS
	if EditorInterface.get_resource_filesystem().is_scanning() or EditorInterface.get_resource_filesystem().is_importing():
		return "Error: Wait for the editor filesystem to settle."
	# An ignored or skipped import can leave exactly what Apply wrote. Once
	# Godot's exact expected rewrite is observed, bind it for subsequent attempts.
	for sidecar: String in _reimport_hashes.keys():
		if _matches(sidecar, _reimport_hashes[sidecar]):
			_applied_hashes[sidecar] = _reimport_hashes[sidecar]
			_reimport_hashes.erase(sidecar)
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
			if bytes == null or _digest(bytes) != expected: return _block_revert("File or recovery data changed: " + path)
			budget -= bytes.size()
			state[path] = bytes
	var error := _check(current, original)
	if not error.is_empty(): return _block_revert(error)
	# Do not undo a move or remove a duplicate beneath a new dependent.
	if _operation == IMPORT_PREVIEW:
		if _mapping.is_empty(): return "Error: Godot import evidence was not confirmed; no automatic Revert is available."
		error = References.new().scan(_mapping, _uids, _deadline)
		if not error.is_empty(): return _block_revert(error)
	elif not _destination.is_empty():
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
		if not error.is_empty(): return _block_revert(error)
		for path in references.replacements:
			if original.get(inverse.get(path, path)) != references.replacements[path]: return _block_revert("A new dependency prevents Revert: " + path)
	if helper.is_empty() and _needs_file_helper(current, original):
		return "Error: Revert requires the matching verified Orca native helper."
	var result := _commit(current, original, authorized, helper)
	if not result.is_empty() and not result.begins_with("Cleanup required:"): return result
	_applied_hashes.clear()
	var receipt := "Reverted %s: %s" % [_operation, _source]
	if not _restore_order.is_empty():
		receipt = "Reverted delete for %d files:\n%s" % [_review.size(), "\n".join(_review)]
		if _import_count > 0: receipt += "\nSource and import metadata restored on disk. Godot reimport was requested, but is not verified."
	return receipt if result.is_empty() else result + " " + receipt


func _block_revert(reason: String) -> String:
	revert_conflict = true
	return "Error: " + reason


func _backup_path(path: String) -> String:
	return _backup.path_join(path.trim_prefix("res://"))


func _valid_backup_path(path: String) -> bool:
	var root := OS.get_data_dir()
	return path.begins_with(root + "/") and not Paths._path_contains_symlink(root, path.trim_prefix(root + "/"))


func _save_originals() -> bool:
	if _operation in ["create_folder", "duplicate", IMPORT_PREVIEW]: return true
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


static func _needs_file_helper(current: Dictionary, desired: Dictionary) -> bool:
	for path in current:
		if current[path] != desired[path] and (current[path] is PackedByteArray or desired[path] is PackedByteArray):
			return true
	return false


func requires_native_helper() -> bool:
	return _needs_file_helper(_before, _after)


func _commit(current: Dictionary, desired: Dictionary, authorized: Callable, helper: String) -> String:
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
	var steps := create + write + remove + folders
	if not _restore_order.is_empty():
		steps = Array(_restore_order)
		if desired[_source] == null: steps.reverse()
	var completed := []
	var failure := ""
	var failed_step := {}
	var details := PackedStringArray()
	for path in steps:
		if Time.get_ticks_msec() >= _deadline or not authorized.call():
			failure = path
			break
		var before_publish := Callable()
		if _operation == IMPORT_PREVIEW and path == _source and desired[path] is PackedByteArray:
			before_publish = func(): return authorized.call() and LocalAssetImport.destination_error(path).is_empty()
		var step := _group_replace(path, current[path], desired[path], helper, authorized) if not _restore_order.is_empty() \
			else _replace(path, current[path], desired[path], helper, before_publish)
		if not Paths._safe_write_committed(step):
			failure = path
			failed_step = step
			details.append(step["message"])
			break
		completed.append(path)
		var warning := Paths._safe_write_warning(step)
		if not warning.is_empty(): details.append(warning)
	if failure.is_empty():
		for path in desired:
			if not _matches(path, _digest(desired[path])):
				failure = path
				break
	var restored := not Paths._is_safe_write_recovery_failure(failed_step)
	var conflict: bool = failed_step.get("outcome") == Paths.SafeWriteOutcome.CONFLICT
	if not failure.is_empty():
		completed.reverse()
		for path in completed:
			var rollback := _group_replace(path, desired[path], current[path], helper) if not _restore_order.is_empty() \
				else _replace(path, desired[path], current[path], helper)
			if not Paths._safe_write_committed(rollback): restored = false
			if not rollback["message"].is_empty(): details.append(rollback["message"])
		for path in current:
			if path == failure and conflict: continue
			if not _matches(path, _digest(current[path])): restored = false
	if failure.is_empty(): _sync_editor_paths(current, desired)
	EditorInterface.get_resource_filesystem().scan()
	var extra := " " + " ".join(details) if not details.is_empty() else ""
	if not restored: return "Recovery required: Check the project files before continuing." + extra
	if conflict: return "Conflict: " + failure + ". Any completed Orca writes were rolled back." + extra
	if not failure.is_empty(): return "Error: Operation stopped and rolled back at " + failure + "." + extra
	return "" if details.is_empty() else "Cleanup required:" + extra


func _group_replace(path: String, original, candidate, helper: String, authorized: Callable = Callable()) -> Dictionary:
	var restoring: bool = candidate != null
	var error := _group_step_error(path, restoring)
	if not error.is_empty(): return Paths._safe_write_result(Paths.SafeWriteOutcome.CONFLICT, error)
	var before_write := func():
		if not authorized.is_null() and (Time.get_ticks_msec() >= _deadline or not authorized.is_valid() or not authorized.call()):
			return false
		return _group_step_error(path, restoring).is_empty()
	return _replace(path, original, candidate, helper, before_write)


func _group_step_error(path: String, restoring: bool) -> String:
	var fs := EditorInterface.get_resource_filesystem()
	if fs.is_scanning() or fs.is_importing(): return "Wait for the editor filesystem to settle."
	# An independent competing save must not prevent unrelated rollback.
	if restoring:
		for dependency in _group_dependencies.get(path, {}):
			if not _matches(dependency, _original_hashes[dependency]):
				return "A required file state changed: " + dependency
		return _check_group_external_dependencies(path)
	for owner in _group_dependencies:
		if _group_dependencies[owner].has(path) and not _matches(owner, ""):
			return "A dependent file reappeared: " + owner
	return ""


func _check_group_external_dependencies(owner: String) -> String:
	var dependencies: Dictionary = _group_external_dependencies.get(owner, {})
	for path: String in dependencies:
		if not Paths._validate_path(path, false).is_empty() or not FileAccess.file_exists(path):
			return "An external resource needed to restore %s is unavailable: %s" % [owner, path]
		if path.get_extension().to_lower() in IMPORTED:
			var sidecar := _companion(path)
			if not Paths._validate_path(sidecar, false).is_empty() or not FileAccess.file_exists(sidecar):
				return "An external import companion needed to restore %s is unavailable: %s" % [owner, sidecar]
		var uid: String = dependencies[path]
		if not uid.is_empty():
			var id := ResourceUID.text_to_id(uid)
			if not ResourceUID.has_id(id) or ResourceUID.get_id_path(id) != path:
				return "An external resource UID needed to restore %s is unavailable or changed: %s" % [owner, path]
	return ""


func _sync_editor_paths(current: Dictionary, desired: Dictionary) -> void:
	# A filesystem scan alone can leave a deleted UID mapped to a missing path.
	# Update only the reviewed identities, after verifying every disk write.
	var registered_moves := {}
	if _operation in ["move", "rename"]:
		for entry in ProjectSettings.get_global_class_list():
			var path: String = entry["path"]
			if not current.get(path) is PackedByteArray or desired.get(path) != null: continue
			var target = _mapping[path] if _mapping.has(path) else _mapping.find_key(path)
			if target != null and desired.get(target) == current[path]: registered_moves[path] = target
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
	# Refresh the removed class first, then its destination. A full scan can
	# delay re-registering a class when the original filename reappears quickly.
	var filesystem := EditorInterface.get_resource_filesystem()
	for path in registered_moves:
		filesystem.update_file(path)
		filesystem.update_file(registered_moves[path])


static func _replace(path: String, original, candidate, helper: String, authorized: Callable = Callable()) -> Dictionary:
	var expected := _digest(original)
	if not _safe(path):
		return Paths._safe_write_result(Paths.SafeWriteOutcome.CONFLICT, "The project path is now unsafe.")
	if not DirAccess.dir_exists_absolute(path.get_base_dir()):
		return Paths._safe_write_result(Paths.SafeWriteOutcome.CONFLICT, "The required parent directory is missing.")
	if candidate is PackedByteArray or original is PackedByteArray:
		return Paths._commit_disk_file(path, candidate, expected, helper, MAX_BYTES, authorized, false)
	if not _matches(path, expected):
		return Paths._safe_write_result(Paths.SafeWriteOutcome.CONFLICT, "The directory state changed.")
	var error := DirAccess.remove_absolute(path) if candidate == null else DirAccess.make_dir_absolute(path)
	if error != OK:
		return Paths._safe_write_result(Paths.SafeWriteOutcome.NOT_COMMITTED_FAILURE, "Could not change the directory.")
	return Paths._safe_write_result(Paths.SafeWriteOutcome.COMMITTED_SUCCESS)
