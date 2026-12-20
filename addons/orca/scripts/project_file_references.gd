@tool
extends RefCounted

## Saved text only. Never load a scene, script or custom resource to find owners.
const TEXT := ["tscn", "tres", "gd", "gdshader", "gdshaderinc", "godot", "cfg", "json", "cs", "gdextension", "gltf", "import", "shader", "remap"]
const MAX_TEXT := 2 * 1024 * 1024
const MAX_SCAN := 16 * 1024 * 1024
const MAX_ENTRIES := 2048
const MAX_EDITS := 64
const MAX_LITERAL_PATH := 1024

var originals := {}
var replacements := {}
var review := PackedStringArray()
var _paths := {}
var _uids := {}
var _deadline: int
var _remaining := MAX_SCAN
var _literal := RegEx.new()
var _relative := RegEx.new()
var _script_literal := RegEx.new()
var _script_source := RegEx.new()
var _by_path := {}


func scan(paths: Dictionary, uids: Dictionary, deadline: int, duplicate: bool = false) -> String:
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
	if duplicate:
		var source: String = paths.keys()[0]
		return _inspect(source) if source.get_extension().to_lower() in TEXT else ""
	var pending := ["res://"]
	var entries := 0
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
				elif path.get_extension().to_lower() in ["scn", "res"]:
					return "Cannot verify binary resource references: " + path
				elif path.get_extension().to_lower() in TEXT:
					var error := _inspect(path)
					if not error.is_empty(): return error
			name = directory.get_next()
	return ""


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


func _inspect_script(path: String, code: String, deleting: bool, moving: bool) -> String:
	var token := _script_literal.search(code)
	while token != null:
		if Time.get_ticks_msec() >= _deadline: return "Project reference scan exceeded its time bound."
		if deleting and not token.get_string(6).is_empty():
			return "Cannot safely verify the preload dependency for restoring " + path
		var call := token.get_string(1)
		if call.is_empty() and not token.get_string(2).is_empty(): call = "extends"
		if not call.is_empty() and (not deleting or call in ["preload", "extends"]):
			var value := token.get_string(5)
			if value.length() > MAX_LITERAL_PATH or value.contains("\\"):
				return "Cannot verify an escaped or oversized script dependency in " + path
			if value.begins_with("uid://"):
				if _uids.has(value) and _paths[_uids[value]] == "":
					return _script_dependency_error(path, _uids[value], deleting)
			elif not value.is_empty():
				var absolute := value.begins_with("res://")
				var script_relative := call in ["preload", "extends"]
				var base := path.get_base_dir() if script_relative else "res://"
				var resolved := (value if absolute else base.path_join(value)).simplify_path().get_slice("::", 0)
				if _paths.has(resolved) and (not deleting or _paths[resolved] == ""):
					return _script_dependency_error(path, resolved, deleting)
				if not absolute and script_relative and moving:
					return "Relative dependency needs manual review in " + path
		token = _script_literal.search(code, token.get_end())
	return ""


static func _script_dependency_error(path: String, target: String, deleting: bool) -> String:
	if deleting:
		return "Cannot safely restore %s after deleting its script dependency %s. Organize these resources manually." % [path, target]
	return "Unsupported script reference to %s in %s. Update it manually first." % [target, path]


func _inspect(path: String) -> String:
	var extension := path.get_extension().to_lower()
	var deleting: bool = _paths.get(path) == ""
	if (deleting and extension != "gd") or (extension == "import" and _paths.has(path.trim_suffix(".import"))): return ""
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
	if deleting:
		# Revert validates GDScript at its saved path before writing anything.
		# It cannot compile against other files removed by this same Delete.
		return _inspect_script(path, text, true, false)
	var relevant := moving
	for source: String in _paths:
		if Time.get_ticks_msec() >= _deadline: return "Project reference scan exceeded its time bound."
		if text.contains(source.get_file()):
			relevant = true
			break
	for uid: String in _uids:
		if text.contains(uid) and _paths[_uids[uid]] == "": return "Cannot delete a resource referenced by UID in " + path
	var serialized := extension in ["tscn", "tres"]
	if extension == "gd" and (relevant or text.contains("\\u")):
		var error := _inspect_script(path, text, false, moving)
		if not error.is_empty(): return error
	if serialized and text.contains("script/source"):
		var source := _script_source.search(text)
		while source != null:
			if Time.get_ticks_msec() >= _deadline: return "Project reference scan exceeded its time bound."
			if source.get_start(1) < 0: return "Cannot verify the serialized script source in " + path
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
		var resolved := (normalized.simplify_path() if absolute else path.get_base_dir().path_join(normalized).simplify_path()).trim_suffix("/")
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
			if target.is_empty(): return "Cannot delete a resource referenced by " + path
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
		if Time.get_ticks_msec() >= _deadline: return "Project reference scan exceeded its time bound."
		if final_text.contains(source + '"') or final_text.contains(source + "'") or final_text.contains(source + '\\"'):
			return "Unresolved reference to %s in %s." % [source, path]
	if cursor > 0:
		originals[path] = bytes
		var replacement := final_text.to_utf8_buffer()
		replacements[path] = bytes.slice(0, 3) + replacement if bom else replacement
	return ""
