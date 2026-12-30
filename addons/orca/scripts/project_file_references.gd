@tool
extends RefCounted

## Saved text only. Never load a scene, script or custom resource to find owners.
const Boundary = preload("res://addons/orca/scripts/dependency_inspector.gd")
const TEXT := ["tscn", "tres", "gd", "gdshader", "gdshaderinc", "godot", "cfg", "json", "cs", "gdextension", "gltf", "import", "shader", "remap"]
const MAX_TEXT := 2 * 1024 * 1024
const MAX_SCAN := 16 * 1024 * 1024
const MAX_ENTRIES := 2048
const MAX_EDITS := 64
const MAX_LITERAL_PATH := 1024

var originals := {}
var replacements := {}
var review := PackedStringArray()
var group_dependencies := {}
var group_external_dependencies := {}
var delete_reference := {}
var _paths := {}
var _uids := {}
var _group_paths := {}
var _deadline: int
var _remaining := MAX_SCAN
var _literal := RegEx.new()
var _relative := RegEx.new()
var _script_literal := RegEx.new()
var _script_source := RegEx.new()
var _external_resource := RegEx.new()
var _by_path := {}


func scan(paths: Dictionary, uids: Dictionary, deadline: int, duplicate: bool = false, grouped_delete: bool = false) -> String:
	_paths = paths
	_uids = uids
	_deadline = deadline
	# Consume the whole literal so empty strings, escaped quotes, and backslash
	# pairs cannot shift where scanning starts for the next argument. Consume
	# an unfinished literal to the line ending without rescanning its escapes.
	_literal.compile(r'''(["'])((?:\\[^\r\n]|(?!\1)[^\\\r\n])*+)(?:(\1)|\\?(?=[\r\n]|\z))''')
	_relative.compile('''(?:path\\s*=|(?:load|preload)\\s*\\(|extends|#include)\\s*["']$''')
	# Consume whole strings and comments; only a real dependency expression
	# immediately before a literal determines its relative path semantics.
	_script_literal.compile(r'''#[^\r\n]*|(?:\b(?:(preload|load|load_threaded_request)\s*\((?:\s++|#[^\r\n]*)*|(extends)\s+))?(r?)("{3}|'{3}|["'])((?:\\[\s\S]|(?!\4)[^\\])*+)\4|(\bpreload\s*\()''')
	_script_source.compile(r'''(?m)^[ \t]*script/source[ \t]*=[ \t]*(?:"((?:\\[\s\S]|[^"\\])*+)")?''')
	for uid in uids: _by_path[uids[uid]] = uid
	if grouped_delete:
		for path: String in paths: _group_paths[path.to_lower()] = path
		_external_resource.compile(r'''(?m)^[ \t]*\[ext_resource\b[^\r\n]*''')
	if duplicate:
		var source: String = paths.keys()[0]
		return _inspect(source) if source.get_extension().to_lower() in TEXT else ""
	var pending := ["res://"]
	var entries := 0
	var missing := paths.duplicate() if grouped_delete else {}
	while not pending.is_empty():
		var parent: String = pending.pop_back()
		var directory := DirAccess.open(parent)
		if directory == null or directory.list_dir_begin() != OK: return "Cannot inspect project folder: " + parent
		var name := directory.get_next()
		while not name.is_empty():
			entries += 1
			if entries > MAX_ENTRIES or Time.get_ticks_msec() >= deadline: return "Project reference scan exceeded its entry or time bound."
			var path := parent.path_join(name)
			if not name.begins_with(".") and path.to_lower() != "res://addons/orca":
				if directory.is_link(name): return "Cannot verify dependencies through a symbolic link: " + path
				if directory.current_is_dir():
					pending.append(path)
				else:
					missing.erase(path)
					if path.get_extension().to_lower() in ["scn", "res"]:
						return "Cannot verify binary resource references: " + path
					if path.get_extension().to_lower() in TEXT:
						var error := _inspect(path)
						if not error.is_empty(): return error
			name = directory.get_next()
	return "" if missing.is_empty() else "Grouped Delete needs exact on-disk file paths: " + str(missing.keys()[0])


static func _is_node_field(line: String) -> bool:
	# These fields address nodes in the scene tree. For example, parent="."
	# must not resolve to the directory being moved with its scene.
	if line.ends_with('NodePath("'): return true
	if line.begins_with("[node "):
		return line.ends_with(' name="') or line.ends_with(' parent="') or line.ends_with(' owner="') or line.ends_with(' type="')
	if line.begins_with("[connection "):
		return line.ends_with(' from="') or line.ends_with(' to="') or line.ends_with(' signal="') or line.ends_with(' method="')
	return line.begins_with("[editable ") and line.ends_with(' path="')


static func serialized_field(text: String, field: String) -> Dictionary:
	# Skip complete quoted values belonging to other fields. A missing field
	# differs from a repeated field or a present but malformed assignment.
	var pattern := RegEx.create_from_string(r'''(?<!\S)''' + field + r'''[ \t]*=[ \t]*(?:"((?:\\[^\r\n]|[^"\\\r\n])*+)")?|"(?:\\[\s\S]|[^"\\])*+"(*SKIP)(*F)''')
	var found := pattern.search(text)
	if found == null: return {}
	if found.get_start(1) < 0 or pattern.search(text, found.get_end()) != null: return {"valid": false}
	return {"valid": true, "value": found.get_string(1), "start": found.get_start(1)}


static func valid_uid(uid: String) -> bool:
	var id := ResourceUID.text_to_id(uid)
	return id != ResourceUID.INVALID_ID and ResourceUID.id_to_text(id) == uid


func _group_path(path: String) -> String:
	if _group_paths.is_empty() or _paths.has(path): return path
	# On a case-sensitive volume logo.png and Logo.png may be different
	# resources. Fold spelling only when the filesystem confirms the alias.
	var selected: String = _group_paths.get(path.to_lower(), "")
	if selected.is_empty() or not Boundary._validate_project_file(path).is_empty(): return path
	var directory := DirAccess.open("res://")
	return selected if directory == null or directory.is_equivalent(path, selected) else path


func _has_unresolved_reference(text: String, source: String) -> bool:
	for suffix: String in ['"', "'", '\\"']:
		var literal := source + suffix
		if text.contains(literal): return true
		if _group_paths.is_empty(): continue
		var index := text.findn(literal)
		while index >= 0:
			if Time.get_ticks_msec() >= _deadline or _group_path(text.substr(index, source.length())) == source:
				return true
			index = text.findn(literal, index + literal.length())
	return false


func _record_group_reference(owner: String, target: String) -> bool:
	if _group_paths.is_empty() or _paths.get(owner) != "": return false
	if owner != target: group_dependencies.get_or_add(owner, {})[target] = true
	return true


func _delete_referenced(owner: String, target: String, message: String) -> String:
	delete_reference = {"path": target, "owner": owner}
	return message


func _inspect_group_serialized(path: String, text: String, deleting: bool) -> String:
	var found := _external_resource.search(text)
	while found != null:
		if Time.get_ticks_msec() >= _deadline: return "Project reference scan exceeded its time bound."
		var header := found.get_string().rstrip(" \t")
		var field := serialized_field(header, "path") if header.length() <= 16384 and header.ends_with("]") else {}
		var value: String = field.get("value", "")
		if value.is_empty() or value.contains("\\") or value.length() > MAX_LITERAL_PATH:
			return "Cannot verify a serialized dependency for grouped Delete in " + path
		var uid := serialized_field(header, "uid")
		if not uid.is_empty() and (not uid.get("valid", false) or not valid_uid(uid["value"])):
			return "Cannot verify a serialized dependency UID for grouped Delete in " + path
		var identity: String = uid.get("value", "")
		var target: String
		if value.begins_with("uid://"):
			if not identity.is_empty() and identity != value:
				return "Serialized dependency UID does not match its path in " + path
			identity = value
			var id := ResourceUID.text_to_id(identity)
			target = _uids.get(identity, ResourceUID.get_id_path(id) if ResourceUID.has_id(id) else "")
		else:
			target = (value if value.begins_with("res://") else path.get_base_dir().path_join(value)).simplify_path().get_slice("::", 0)
		var member := _group_path(target)
		if deleting and member == path:
			return "Cannot safely restore a self-referencing serialized resource: " + path
		if deleting and not identity.is_empty():
			var id := ResourceUID.text_to_id(identity)
			if not valid_uid(identity) or _by_path.get(member, identity) != identity \
					or (ResourceUID.has_id(id) and _group_path(ResourceUID.get_id_path(id)) != member):
				return "Serialized dependency UID does not match its path in " + path
		if _paths.has(member):
			if not _record_group_reference(path, member):
				return _delete_referenced(path, member, "Cannot delete a resource referenced by " + path)
		elif deleting:
			if not target.begins_with("res://") or target.length() > MAX_LITERAL_PATH:
				return "Cannot verify the external dependency for restoring " + path
			var external: Dictionary = group_external_dependencies.get_or_add(path, {})
			if external.size() >= MAX_EDITS or (external.has(target) and external[target] != identity):
				return "Grouped Delete external dependencies exceed their bounds or disagree in " + path
			external[target] = identity
		found = _external_resource.search(text, found.get_end())
	return ""


func _inspect_script(path: String, code: String, deleting: bool, moving: bool) -> String:
	var token := _script_literal.search(code)
	while token != null:
		if Time.get_ticks_msec() >= _deadline: return "Project reference scan exceeded its time bound."
		if deleting and not token.get_string(6).is_empty():
			return "Cannot safely verify the preload dependency for restoring " + path
		var call := token.get_string(1)
		if call.is_empty() and not token.get_string(2).is_empty(): call = "extends"
		var script_relative := call in ["preload", "extends"]
		if not call.is_empty() and (not deleting or script_relative or not _group_paths.is_empty()):
			var value := token.get_string(5)
			if value.length() > MAX_LITERAL_PATH or value.contains("\\"):
				return "Cannot verify an escaped or oversized script dependency in " + path
			var target := ""
			if value.begins_with("uid://"):
				if _uids.has(value) and _paths[_uids[value]] == "": target = _uids[value]
			elif not value.is_empty():
				var absolute := value.begins_with("res://")
				var base := path.get_base_dir() if script_relative else "res://"
				var resolved := _group_path((value if absolute else base.path_join(value)).simplify_path().get_slice("::", 0))
				if _paths.has(resolved) and (not deleting or _paths[resolved] == ""):
					target = resolved
				elif not absolute and script_relative and moving:
					return "Relative dependency needs manual review in " + path
			if not target.is_empty() and ((deleting and script_relative) or not _record_group_reference(path, target)):
				var error := _script_dependency_error(path, target, deleting)
				return _delete_referenced(path, target, error) if not deleting and _paths[target] == "" else error
		token = _script_literal.search(code, token.get_end())
	return ""


static func _script_dependency_error(path: String, target: String, deleting: bool) -> String:
	if deleting:
		return "Cannot safely restore %s after deleting its script dependency %s. Organize these resources manually." % [path, target]
	return "Unsupported script reference to %s in %s. Update it manually first." % [target, path]


func _inspect(path: String) -> String:
	var extension := path.get_extension().to_lower()
	var deleting: bool = _paths.get(path) == ""
	var grouped := not _group_paths.is_empty()
	if (deleting and not grouped and extension != "gd") or (extension == "import" and _paths.has(path.trim_suffix(".import"))): return ""
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null: return "Cannot inspect references: " + path
	var size := file.get_length()
	if size > mini(_remaining, MAX_TEXT): return "Cannot fully inspect references: " + path
	var bytes := file.get_buffer(size)
	if bytes.size() != size or file.get_length() != size or bytes.has(0): return "Unsupported text resource: " + path
	_remaining -= bytes.size()
	# Godot strips a UTF-8 BOM during decoding. Keep it outside the text
	# scan and restore the exact prefix on reviewed reference rewrites.
	var bom := bytes.size() >= 3 and bytes[0] == 0xef and bytes[1] == 0xbb and bytes[2] == 0xbf
	var body := bytes.slice(3) if bom else bytes
	var text := body.get_string_from_utf8()
	if text.to_utf8_buffer() != body: return "Expected UTF-8: " + path
	var moving := _paths.has(path) and not deleting
	if deleting and extension == "gd":
		# Revert validates GDScript at its saved path before writing anything.
		# It cannot compile against other files removed by this same Delete.
		var error := _inspect_script(path, text, true, false)
		if not grouped or not error.is_empty(): return error
	var comparison := text.to_lower() if grouped else text
	var relevant := moving
	for source: String in _paths:
		if Time.get_ticks_msec() >= _deadline: return "Project reference scan exceeded its time bound."
		var name := source.get_file()
		if comparison.contains(name.to_lower() if grouped else name):
			relevant = true
			break
	for uid: String in _uids:
		if text.contains(uid) and _paths[_uids[uid]] == "" and not _record_group_reference(path, _uids[uid]):
			return _delete_referenced(path, _uids[uid], "Cannot delete a resource referenced by UID in " + path)
	var serialized := extension in ["tscn", "tres"]
	if serialized and grouped:
		var error := _inspect_group_serialized(path, text, deleting)
		if not error.is_empty(): return error
	if extension == "gd" and not deleting and (relevant or text.contains("\\u")):
		var error := _inspect_script(path, text, false, moving)
		if not error.is_empty(): return error
	if serialized and text.contains("script/source"):
		var source := _script_source.search(text)
		while source != null:
			if Time.get_ticks_msec() >= _deadline: return "Project reference scan exceeded its time bound."
			if source.get_start(1) < 0: return "Cannot verify the serialized script source in " + path
			if grouped and deleting:
				return "Grouped Delete cannot safely restore a scene or resource with an embedded script: " + path
			var error := _inspect_script(path, source.get_string(1).c_unescape(), false, moving)
			if not error.is_empty(): return error
			source = _script_source.search(text, source.get_end())
	if not relevant: return ""
	var cursor := 0
	var updated := ""
	var found := _literal.search(text)
	while found != null:
		if Time.get_ticks_msec() >= _deadline: return "Project reference scan exceeded its time bound."
		var start := found.get_start(2)
		var length := found.get_end(2) - start
		if found.get_start(3) < 0 or length == 0 or length > MAX_LITERAL_PATH:
			found = _literal.search(text, found.get_end())
			continue
		var value := found.get_string(2)
		var normalized := value.trim_prefix("*").replace("\\/", "/").get_slice("::", 0)
		var absolute := normalized.begins_with("res://")
		var resolved := _group_path((normalized.simplify_path() if absolute else path.get_base_dir().path_join(normalized).simplify_path()).trim_suffix("/"))
		var line_start := text.rfind("\n", start) + 1
		if start - line_start > 16384: return "Reference line exceeds scan bounds: " + path
		var line := text.substr(line_start, start - line_start).strip_edges()
		if serialized and not absolute and _is_node_field(line):
			found = _literal.search(text, found.get_end())
			continue
		if not absolute and moving and not value.begins_with("uid://") and _relative.search(line) != null:
			return "Relative dependency needs manual review in " + path
		if _paths.has(resolved):
			var target: String = _paths[resolved]
			if target.is_empty():
				if not _record_group_reference(path, resolved):
					return _delete_referenced(path, resolved, "Cannot delete a resource referenced by " + path)
				found = _literal.search(text, found.get_end())
				continue
			var header := text.substr(line_start, 16384).get_slice("\n", 0)
			var field := serialized_field(header, "path") if serialized and line.begins_with("[ext_resource ") and header.strip_edges().ends_with("]") else {}
			if value != resolved or not field.get("valid", false) or field["value"] != value or field["start"] != start - line_start:
				return "Unsupported reference to %s in %s. Update it manually first." % [resolved, path]
			var uid := serialized_field(header, "uid")
			if not uid.is_empty() and (not uid.get("valid", false) or uid["value"] != _by_path.get(resolved)):
				return "Reference UID does not match the saved resource: " + path
			if review.size() >= MAX_EDITS or path.to_lower().begins_with("res://addons/"): return "Cannot safely update all references in " + path
			updated += text.substr(cursor, start - cursor) + target
			cursor = found.get_end(2)
			review.append("%s:%d\n− %s\n+ %s" % [path, text.count("\n", 0, start) + 1, resolved, target])
		found = _literal.search(text, found.get_end())
	# Catch literal absolute paths inside unsupported syntaxes (e.g. autoload
	# declarations, multiline strings and escaped nested expressions).
	var final_text := updated + text.substr(cursor) if cursor > 0 else text
	for source: String in _paths:
		var unresolved := _has_unresolved_reference(final_text, source)
		if Time.get_ticks_msec() >= _deadline: return "Project reference scan exceeded its time bound."
		if unresolved and not _record_group_reference(path, source):
			var error := "Unresolved reference to %s in %s." % [source, path]
			return _delete_referenced(path, source, error) if _paths[source] == "" else error
	if cursor > 0:
		originals[path] = bytes
		var replacement := final_text.to_utf8_buffer()
		replacements[path] = bytes.slice(0, 3) + replacement if bom else replacement
	return ""
