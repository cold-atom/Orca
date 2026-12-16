@tool
extends RefCounted

## Saved text only. Never load a scene, script or custom resource to find owners.
const TEXT := ["tscn", "tres", "gd", "gdshader", "gdshaderinc", "godot", "cfg", "json", "cs", "gdextension", "gltf", "import", "shader", "remap"]
const MAX_TEXT := 2 * 1024 * 1024
const MAX_SCAN := 16 * 1024 * 1024
const MAX_ENTRIES := 2048
const MAX_EDITS := 64

var originals := {}
var replacements := {}
var review := PackedStringArray()
var _paths := {}
var _uids := {}
var _deadline: int
var _remaining := MAX_SCAN
var _literal := RegEx.new()
var _relative := RegEx.new()
var _uid_field := RegEx.new()
var _by_path := {}


func scan(paths: Dictionary, uids: Dictionary, deadline: int, duplicate: bool = false) -> String:
	_paths = paths
	_uids = uids
	_deadline = deadline
	_literal.compile('''(["'])([^\\r\\n]{1,1024}?)\\1''')
	_relative.compile('''(?:path\\s*=|(?:load|preload)\\s*\\(|extends|#include)\\s*["']$''')
	_uid_field.compile('\\buid="(uid://[a-z0-9]+)"')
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


func _inspect(path: String) -> String:
	if _paths.get(path) == "" or (path.ends_with(".import") and _paths.has(path.trim_suffix(".import"))): return ""
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null: return "Cannot inspect references: " + path
	var size := file.get_length()
	if size > mini(_remaining, MAX_TEXT): return "Cannot fully inspect references: " + path
	var bytes := file.get_buffer(size)
	if bytes.size() != size or file.get_length() != size or bytes.has(0): return "Unsupported text resource: " + path
	_remaining -= bytes.size()
	var text := bytes.get_string_from_utf8()
	if text.to_utf8_buffer() != bytes: return "Expected UTF-8: " + path
	var moving := _paths.has(path)
	var relevant := moving
	for source: String in _paths:
		if Time.get_ticks_msec() >= _deadline: return "Project reference scan exceeded its time bound."
		if text.contains(source.get_file()):
			relevant = true
			break
	for uid: String in _uids:
		if text.contains(uid) and _paths[_uids[uid]] == "": return "Cannot delete a resource referenced by UID in " + path
	if not relevant: return ""
	var cursor := 0
	var updated := ""
	var found := _literal.search(text)
	while found != null:
		if Time.get_ticks_msec() >= _deadline: return "Project reference scan exceeded its time bound."
		var value := found.get_string(2)
		var normalized := value.trim_prefix("*").replace("\\/", "/").get_slice("::", 0)
		var absolute := normalized.begins_with("res://")
		var resolved := (normalized.simplify_path() if absolute else path.get_base_dir().path_join(normalized).simplify_path()).trim_suffix("/")
		var start := found.get_start(2)
		var line_start := text.rfind("\n", start) + 1
		if start - line_start > 16384: return "Reference line exceeds scan bounds: " + path
		var line := text.substr(line_start, start - line_start).strip_edges()
		if not absolute and moving and not value.begins_with("uid://") and _relative.search(line) != null:
			return "Relative dependency needs manual review in " + path
		if _paths.has(resolved):
			var target: String = _paths[resolved]
			if target.is_empty(): return "Cannot delete a resource referenced by " + path
			var header := text.substr(line_start, 16384).get_slice("\n", 0).strip_edges()
			if value != resolved or path.get_extension() not in ["tscn", "tres"] or not line.begins_with("[ext_resource ") or not line.ends_with(' path="') or not header.ends_with("]") or header.count(' path="') != 1:
				return "Unsupported reference to %s in %s. Update it manually first." % [resolved, path]
			var uid := _uid_field.search(header)
			if header.contains("uid=") and (uid == null or uid.get_string(1) != _by_path.get(resolved)):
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
		if final_text.contains(source + '"') or final_text.contains(source + "'"):
			return "Unresolved reference to %s in %s." % [source, path]
	if cursor > 0:
		originals[path] = bytes
		replacements[path] = final_text.to_utf8_buffer()
	return ""
