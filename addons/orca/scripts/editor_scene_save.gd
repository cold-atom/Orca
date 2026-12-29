@tool
extends RefCounted

## Public saving eligibility, not a save command or permission source. Native
## resources are inspected only after script/custom-getter isolation. The host
## scene is never loaded or packed by this helper.
const Boundary = preload("res://addons/orca/scripts/dependency_inspector.gd")
const EditorContext = preload("res://addons/orca/scripts/editor_context.gd")
const Source = preload("res://addons/orca/scripts/saved_scene_transform.gd")
const MAX_FILES := 32
const MAX_FILE_BYTES := 2 * 1024 * 1024
const MAX_BYTES := 8 * 1024 * 1024
const MAX_NODES := 512
const MAX_RESOURCES := 256
const MAX_ITEMS := 8192
const TIMEOUT_MS := 500
const NATIVE_FILES := ["png", "jpg", "jpeg", "webp", "wav", "gdshader", "gdshaderinc"]


static func inspect(scene: Node, extra_paths: Array, authorization: Callable) -> Dictionary:
	if not authorization.is_valid() or not authorization.call(): return _error("Project Auto apply is no longer active.")
	var path := str(ClassDB.class_get_property(scene, "scene_file_path"))
	var state := {"hashes": {}, "bytes": 0, "deadline": Time.get_ticks_msec() + TIMEOUT_MS, "authorization": authorization}
	var pending: Array = [path] + extra_paths
	while not pending.is_empty():
		var source: String = pending.pop_back()
		if state["hashes"].has(source): continue
		var read := _read(source, state)
		if not read.get("success", false): return read
		var extension := source.get_extension().to_lower()
		if extension == "gd":
			if not script_allows_native_save(read["content"]): return _error("This script has custom serialization/getter behavior; save the scene yourself.")
		elif extension in ["tscn", "tres"]:
			var error := _native_text_error(read["content"], extension == "tres")
			if not error.is_empty(): return _error(error)
		elif extension == "ttf":
			# Only the editor's native dynamic-font import, not arbitrary font
			# resources. Keep the import configuration in the save evidence too.
			var sidecar := _read(source + ".import", state)
			if not sidecar.get("success", false): return sidecar
			if not _native_font_import(source, read["header"], sidecar["content"]): return _error("This font is not an ordinary native TrueType import: " + source)
			var artifact := _font_artifact(source)
			var cached := _read(artifact, state)
			if not cached.get("success", false): return cached
			if not _font_has_native_import(source, artifact): return _error("The imported font has remaps or dependencies outside the native save contract: " + source)
		elif extension not in NATIVE_FILES: return _error("This resource format needs user-owned saving: " + extension)
		for descriptor in ResourceLoader.get_dependencies(source):
			var dependency := _dependency_path(str(descriptor))
			if dependency.is_empty(): return _error("A save dependency could not be resolved.")
			pending.append(dependency)
		if pending.size() + state["hashes"].size() > MAX_FILES * 4: return _error("Native save dependencies exceed the inspection bound.")
	var live := resource_state(scene, state["hashes"], authorization, true)
	if not live.get("success", false): return live
	return {"success": true, "hashes": state["hashes"], "resources": live["snapshot"]}


static func resource_state(scene: Node, hashes: Dictionary, authorization: Callable, compare_external: bool = false, excluded_roots: Dictionary = {}) -> Dictionary:
	var state := {"resources": {}, "nodes": {}, "visiting": {}, "work": 0, "bytes": 0, "deadline": Time.get_ticks_msec() + TIMEOUT_MS, "hashes": hashes, "authorization": authorization, "external": {}}
	var pending: Array[Node] = [scene]
	while not pending.is_empty():
		if not _active(state): return _error("Native save inspection reached its permission/time bound.")
		var node := pending.pop_back() as Node
		if excluded_roots.has(node.get_instance_id()): continue
		if state["nodes"].size() + pending.size() + node.get_child_count(false) >= MAX_NODES: return _error("Native saving exceeds its node bound.")
		if ClassDB.class_get_api_type(node.get_class()) != ClassDB.API_CORE: return _error("Custom native nodes need user-owned saving.")
		var script := node.get_script() as GDScript
		while script != null:
			var script_path := str(ClassDB.class_get_property(script, "resource_path"))
			var code := str(ClassDB.class_get_property(script, "source_code"))
			if script.is_tool() or hashes.get(script_path) != code.sha256_text() or not script_allows_native_save(code): return _error("Live script serialization is not bound to safe saved source.")
			script = script.get_base_script() as GDScript
		var references := {}
		var properties := ClassDB.class_get_property_list(node.get_class())
		if properties.size() > 512: return _error("Native save property inspection exceeds its bound.")
		for property in properties:
			if (int(property.get("usage", 0)) & PROPERTY_USAGE_STORAGE) == 0 or property["name"] in ["script", "owner", "scene_file_path"]: continue
			var encoded := _value(ClassDB.class_get_property(node, property["name"]), state, 0, true)
			if not encoded.get("success", false): return encoded
			references[str(property["name"])] = encoded["value"]
		if node.get_class() == "TileMap":
			# Legacy TileMap layers are native dynamic serialization properties;
			# ClassDB's fixed property list does not expose their packed tile data.
			if node.get_script() != null: return _error("Legacy TileMap saving requires native, bounded layers.")
			var layers: int = (node as TileMap).get_layers_count()
			if layers > 16: return _error("Legacy TileMap saving requires native, bounded layers.")
			for index in layers:
				var key := "layer_%d/tile_data" % index
				var data = node.get(key)
				if typeof(data) != TYPE_PACKED_INT32_ARRAY or data.size() > (MAX_FILE_BYTES >> 2): return _error("Legacy TileMap data exceeds the save inspection bound.")
				var encoded := _value(data.to_byte_array(), state, 0, true)
				if not encoded.get("success", false): return encoded
				references[key] = encoded["value"]
		var metadata := node.get_meta_list()
		if metadata.size() > 128: return _error("Native save metadata exceeds its bound.")
		for name in metadata:
			var encoded := _value(node.get_meta(name), state, 0, true)
			if not encoded.get("success", false): return encoded
			references["metadata/" + str(name)] = encoded["value"]
		state["nodes"][str(node.get_instance_id())] = references
		pending.append_array(node.get_children(false))
	if compare_external:
		for path in state["external"]:
			if not _active(state): return _error("Native resource comparison reached its permission/time bound.")
			var is_font: bool = path.get_extension().to_lower() == "ttf"
			if is_font and not _font_has_native_import(path, _font_artifact(path)): return _error("The imported font changed before comparison.")
			var resource = ResourceLoader.load(path, "FontFile" if is_font else "Resource", ResourceLoader.CACHE_MODE_IGNORE_DEEP)
			if not _active(state) or not resource is Resource or (is_font and resource.get_class() != "FontFile"): return _error("The saved native resource could not be compared.")
			var comparison := {"resources": {}, "nodes": {}, "visiting": {}, "work": 0, "bytes": 0, "deadline": state["deadline"], "hashes": hashes, "authorization": authorization, "external": {}}
			var encoded := _resource(resource, comparison, 0)
			if not encoded.get("success", false) or encoded["signature"] != state["external"][path]: return _error("An external resource has earlier unsaved changes; save it yourself before automatic scene saving.")
	var error := check_hashes(hashes, "", str(ClassDB.class_get_property(scene, "scene_file_path")))
	if not error.is_empty(): return _error(error)
	return {"success": true, "snapshot": {"nodes": state["nodes"], "resources": state["resources"]}}


static func script_allows_native_save(source: String) -> bool:
	var expression := RegEx.new()
	expression.compile("(?m)^\\s*(?:@tool\\b|func\\s+(?:_get|_set|_get_property_list|_validate_property|_property_can_revert|_property_get_revert)\\s*\\(|(?:get|set)\\s*(?:\\(|:|=))")
	return expression.search(source) == null


static func check_hashes(hashes: Dictionary, except_path: String = "", dirty_path: String = "") -> String:
	var state := {"hashes": {}, "bytes": 0, "deadline": Time.get_ticks_msec() + TIMEOUT_MS}
	for path in hashes:
		if path == except_path: continue
		var read := _read(path, state, path == dirty_path)
		if not read.get("success", false): return str(read["error"])
		if state["hashes"][path] != hashes[path]: return "A save source changed: " + str(path)
	return ""


static func check_recovery_dependencies(path: String, old_content: String) -> String:
	# The checkpoint restores old text, not the current file. Follow its saved
	# dependency chain without loading/instantiating any scene or resource.
	var deadline := Time.get_ticks_msec() + TIMEOUT_MS
	var source := Source.parse_source(old_content, deadline)
	if not source.get("success", false): return source["error"]
	var checked := {path: true}
	var pending: Array = source.external.values().map(func(reference): return reference.path)
	while not pending.is_empty():
		if Time.get_ticks_msec() >= deadline or pending.size() + checked.size() > MAX_FILES * 4:
			return "Recovery dependency inspection exceeded its bound."
		var dependency: String = pending.pop_back()
		if checked.has(dependency): continue
		if checked.size() >= MAX_FILES:
			return "Recovery dependency inspection exceeded its file limit."
		var error := Boundary._validate_project_file(dependency)
		if not error.is_empty(): return error
		if EditorContext.has_unsaved_file(dependency): return "A recovery dependency has unsaved edits: " + dependency
		var file := FileAccess.open(dependency, FileAccess.READ)
		if file == null or file.get_length() > MAX_FILE_BYTES:
			return "A recovery dependency is unavailable or exceeds 2 MiB: " + dependency
		file.close()
		checked[dependency] = true
		var descriptors := ResourceLoader.get_dependencies(dependency)
		if descriptors.size() + pending.size() + checked.size() > MAX_FILES * 4:
			return "Recovery dependency inspection exceeded its bound."
		for descriptor in descriptors:
			var resolved := Boundary._normalize_dependency_descriptor(descriptor)
			if resolved.is_empty(): return "An external dependency could not be resolved in " + dependency
			pending.append(resolved)
	return ""


static func capture_receipt(path: String, binding: Dictionary = {}) -> Dictionary:
	if not Engine.is_editor_hint() or not Boundary._validate_project_file(path).is_empty(): return {}
	var scene := EditorInterface.get_edited_scene_root()
	var background := scene == null or str(ClassDB.class_get_property(scene, "scene_file_path")) != path
	if background:
		if not binding.get("root") is WeakRef: return {}
		scene = binding["root"].get_ref()
		var open_roots := EditorInterface.get_open_scene_roots()
		if scene == null or open_roots.size() > EditorContext.MAX_EDITOR_PATH_CHECKS or scene not in open_roots \
			or str(ClassDB.class_get_property(scene, "scene_file_path")) != path:
			return {}
	if scene.is_queued_for_deletion(): return {}
	var manager := EditorInterface.get_editor_undo_redo()
	if manager.is_committing_action(): return {}
	var history_id := manager.get_object_history_id(scene)
	var history: UndoRedo
	if background:
		# Godot returns the global ID (0) for a detached scene tab. Capture
		# the known scene history at the signal; use the receipt only after the
		# transaction can confirm the root's own history again.
		var bound_id: int = binding["history_id"]
		if history_id not in [0, bound_id]: return {}
		history = binding["history"].get_ref()
		if history == null or history != manager.get_history_undo_redo(bound_id): return {}
	else:
		if history_id <= 0: return {}
		history = manager.get_history_undo_redo(history_id)
		if history == null: return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() > MAX_FILE_BYTES: return {}
	var size := file.get_length()
	var bytes := file.get_buffer(size)
	var complete := bytes.size() == size and file.get_length() == size
	file.close()
	if not complete or bytes.has(0): return {}
	var content := bytes.get_string_from_utf8()
	if content.to_utf8_buffer() != bytes: return {}
	return {"path": path, "hash": content.sha256_text(), "root": weakref(scene), "history": weakref(history), "version": history.get_version(), "index": history.get_current_action(), "count": history.get_history_count(), "action": history.get_current_action_name(), "captured_at": Time.get_ticks_usec()}


static func _read(path: String, state: Dictionary, allow_dirty: bool = false) -> Dictionary:
	if Time.get_ticks_msec() >= state["deadline"] or state["hashes"].size() >= MAX_FILES: return _error("Native save source inspection reached its bound.")
	var error := Boundary._validate_project_file(path)
	if not error.is_empty() or (not allow_dirty and EditorContext.has_unsaved_file(path)): return _error("A save source is unavailable or has unsaved changes: " + path)
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() > MAX_FILE_BYTES: return _error("A save source exceeds 2 MiB or is unavailable.")
	var bytes := file.get_buffer(file.get_length())
	file.close()
	state["bytes"] += bytes.size()
	if state["bytes"] > MAX_BYTES or not Boundary._validate_project_file(path).is_empty(): return _error("Native save sources exceed their byte/path bound.")
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(bytes)
	state["hashes"][path] = context.finish().hex_encode()
	var content := ""
	if path.get_extension().to_lower() in ["gd", "tscn", "tres", "gdshader", "gdshaderinc", "import"]:
		content = bytes.get_string_from_utf8()
		if content.to_utf8_buffer() != bytes or bytes.has(0): return _error("A save source is not valid bounded UTF-8 text.")
	return {"success": true, "content": content, "header": bytes.slice(0, 4)}


static func _native_font_import(path: String, header: PackedByteArray, content: String) -> bool:
	if content.length() > 8192 or header not in [PackedByteArray([0, 1, 0, 0]), PackedByteArray([116, 114, 117, 101])]: return false
	# Parse only literal scalar fields; never deserialize an untrusted Variant.
	var artifact := _font_artifact(path)
	var expected := {"importer": '"font_data_dynamic"', "type": '"FontFile"', "path": JSON.stringify(artifact), "source_file": JSON.stringify(path), "fallbacks": "[]", "preload": "[]"}
	var fields := {}
	var allowed := RegEx.new()
	allowed.compile('^(?:[A-Za-z_]+|\"[A-Za-z_]+\")\\s*=\\s*(?:null|true|false|-?[0-9]+(?:\\.[0-9]+)?|\\{\\}|\\[\\]|\"[^\"\\\\]*\"|\\[\"[^\"\\\\]*\"\\])$')
	for raw in content.split("\n"):
		var line := raw.strip_edges()
		if line.is_empty() or line in ["[remap]", "[deps]", "[params]"]: continue
		if allowed.search(line) == null: return false
		var key := line.get_slice("=", 0).strip_edges().trim_prefix('"').trim_suffix('"')
		if fields.has(key): return false
		fields[key] = line.substr(line.find("=") + 1).strip_edges()
	for key in expected:
		if fields.get(key) != expected[key]: return false
	return fields.get("dest_files") == "[" + JSON.stringify(artifact) + "]"


static func _font_artifact(path: String) -> String:
	return "res://.godot/imported/" + path.get_file() + "-" + path.md5_text() + ".fontdata"


static func _font_has_native_import(path: String, artifact: String) -> bool:
	return not FileAccess.file_exists(path + ".remap") and not FileAccess.file_exists(artifact + ".remap") and Boundary._validate_project_file(artifact).is_empty() and ResourceLoader.get_dependencies(artifact).is_empty()


static func _native_text_error(content: String, resource_file: bool) -> String:
	var type := RegEx.new()
	type.compile('\\btype="([A-Za-z0-9_]+)"')
	var objects := RegEx.new()
	objects.compile("\\b(?:Object|Resource|GDScript|CSharpScript)\\s*\\(")
	var record := ""
	for line in content.split("\n"):
		var text := line.strip_edges()
		if text.begins_with("["):
			record = text.get_slice(" ", 0)
			for match_value in type.search_all(text):
				var name := match_value.get_string(1)
				if name == "Script" and not resource_file and record == "[ext_resource": continue
				if not ClassDB.class_exists(name) or ClassDB.class_get_api_type(name) != ClassDB.API_CORE or name == "Script" or ClassDB.is_parent_class(name, "Script"): return "Custom or scripted resource serialization needs user-owned saving."
		if (resource_file or record == "[sub_resource") and (text.begins_with("script =") or text.begins_with('"script" =')): return "Scripted resources need user-owned saving."
		if objects.search(text) != null: return "Opaque object serialization needs user-owned saving."
	return ""


static func _resource(resource: Resource, state: Dictionary, depth: int) -> Dictionary:
	if not _active(state) or depth > 16 or resource.get_script() != null or ClassDB.class_get_api_type(resource.get_class()) != ClassDB.API_CORE or resource is Script: return _error("Custom/scripted resource state needs user-owned saving.")
	var id := str(resource.get_instance_id())
	if state["resources"].has(id): return {"success": true, "signature": state["resources"][id]}
	if state["visiting"].has(id) or state["resources"].size() + state["visiting"].size() >= MAX_RESOURCES: return _error("Native resource serialization exceeds its cycle/count bound.")
	state["visiting"][id] = true
	var values := {}
	var properties := resource.get_property_list()
	var property_limit := 4096 if resource.get_class() == "TileSetAtlasSource" else 512
	if properties.size() > property_limit: return _error("Native resource properties exceed their bound: " + resource.get_class())
	for property in properties:
		if (int(property.get("usage", 0)) & PROPERTY_USAGE_STORAGE) == 0: continue
		var value := _value(resource.get(property["name"]), state, depth + 1, false)
		if not value.get("success", false): return value
		values[str(property["name"])] = value["value"]
	var signature := JSON.stringify([resource.get_class(), str(ClassDB.class_get_property(resource, "resource_path")), values])
	state["bytes"] += signature.to_utf8_buffer().size()
	if state["bytes"] > MAX_BYTES: return _error("Native resource evidence exceeds its byte bound.")
	state["visiting"].erase(id)
	state["resources"][id] = signature
	var path := str(ClassDB.class_get_property(resource, "resource_path"))
	if path.begins_with("res://") and not path.contains("::"):
		if not state["hashes"].has(path): return _error("A live native resource has no saved source binding.")
		if path.get_extension().to_lower() == "ttf" and (resource.get_class() != "FontFile" or not str(values.get("data", "")).ends_with(":" + str(state["hashes"][path]))): return _error("The live TrueType font does not match its reviewed source bytes.")
		if state["external"].has(path) and state["external"][path] != signature:
			return _error("Live resources disagree about the saved state of " + path)
		state["external"][path] = signature
	return {"success": true, "signature": signature}


static func _value(value, state: Dictionary, depth: int, references_only: bool) -> Dictionary:
	state["work"] += 1
	# This traversal is synchronous. Check authorization before each node/native
	# resource and before every load/save; scalar serialization cannot dispatch.
	if Time.get_ticks_msec() >= state["deadline"] or depth > 16 or state["work"] > MAX_ITEMS: return _error("Native save value inspection reached its work bound.")
	if value is Resource:
		var encoded := _resource(value, state, depth + 1)
		if not encoded.get("success", false): return encoded
		return {"success": true, "value": str(value.get_instance_id()) if references_only else encoded["signature"]}
	if typeof(value) == TYPE_OBJECT:
		return {"success": true, "value": null} if value == null or (references_only and value is Node) else _error("Non-resource object serialization needs user-owned saving.")
	if typeof(value) in [TYPE_ARRAY, TYPE_DICTIONARY]:
		if value.size() > MAX_ITEMS - state["work"]: return _error("Native save collection exceeds its bound.")
		var output: Array = []
		for key in value:
			var item := _value(value[key] if typeof(value) == TYPE_DICTIONARY else key, state, depth + 1, references_only)
			if not item.get("success", false): return item
			output.append([var_to_str(key), item["value"]] if typeof(value) == TYPE_DICTIONARY else item["value"])
		return {"success": true, "value": output}
	if typeof(value) == TYPE_PACKED_BYTE_ARRAY:
		# Native tile, audio and font payloads are opaque bytes. Hash the exact
		# ordered contents under the byte budget instead of expanding them as text.
		state["bytes"] += value.size()
		if value.size() > MAX_FILE_BYTES or state["bytes"] > MAX_BYTES: return _error("Native packed bytes exceed the save inspection bound.")
		var digest := HashingContext.new()
		digest.start(HashingContext.HASH_SHA256)
		if not value.is_empty(): digest.update(value)
		return {"success": true, "value": "PackedByteArray:%d:%s" % [value.size(), digest.finish().hex_encode()]}
	if typeof(value) >= TYPE_PACKED_BYTE_ARRAY and value.size() > MAX_ITEMS: return _error("Native packed resource data exceeds its bound.")
	var encoded := var_to_str(value)
	if encoded.length() > 65536: return _error("Native resource text exceeds its bound.")
	return {"success": true, "value": encoded}


static func _active(state: Dictionary) -> bool:
	return Time.get_ticks_msec() < state["deadline"] and state["authorization"].is_valid() and state["authorization"].call() == true


static func _dependency_path(descriptor: String) -> String:
	for part in descriptor.split("::"):
		if part.begins_with("res://"): return part
		if part.begins_with("uid://"):
			var id := ResourceUID.text_to_id(part)
			if id != ResourceUID.INVALID_ID and ResourceUID.has_id(id): return ResourceUID.get_id_path(id)
	return ""


static func _error(message: String) -> Dictionary: return {"success": false, "error": message}
