@tool
extends RefCounted

## A single linked 2D instance insertion. Level bytes and unrelated expressions
## remain opaque: preparation and disk validation never load or repack the level.
const Source = preload("res://addons/orca/scripts/saved_scene_transform.gd")
const Boundary = preload("res://addons/orca/scripts/dependency_inspector.gd")
const EditorContext = preload("res://addons/orca/scripts/editor_context.gd")
const SpriteTexture = preload("res://addons/orca/scripts/sprite_texture_proposal.gd")
const Diagnostics = preload("res://addons/orca/scripts/diagnostics_service.gd")
const MAX_FILES := 24
const MAX_TOTAL_BYTES := 8 * 1024 * 1024
const MAX_NODES := 120
const MAX_SUBRESOURCES := 256
const MAX_SCRIPT_BYTES := 256 * 1024
const MAX_DEPTH := 8
const TIMEOUT_MS := 500
const NATIVE_RESOURCES := ["AtlasTexture", "SpriteFrames", "CircleShape2D", "RectangleShape2D", "CapsuleShape2D", "SegmentShape2D", "ConvexPolygonShape2D", "ConcavePolygonShape2D", "WorldBoundaryShape2D", "Animation", "AnimationLibrary", "Gradient", "GradientTexture1D", "GradientTexture2D", "Curve", "Curve2D", "CanvasItemMaterial", "PhysicsMaterial"]
const VALUE_CONSTRUCTORS := ["ExtResource", "SubResource", "Vector2", "Vector2i", "Vector3", "Vector3i", "Vector4", "Vector4i", "Rect2", "Rect2i", "Color", "Transform2D", "Transform3D", "Basis", "Quaternion", "AABB", "Plane", "NodePath", "PackedByteArray", "PackedInt32Array", "PackedInt64Array", "PackedFloat32Array", "PackedFloat64Array", "PackedStringArray", "PackedVector2Array", "PackedVector3Array", "PackedVector4Array", "PackedColorArray"]


static func prepare(id: String, path: String, content: String, operation: Dictionary) -> Dictionary:
	var built := build(path, content, operation)
	if not built.get("success", false): return built
	var proposal := {"success": true, "id": id, "kind": "scene", "tool_name": "propose_scene_changes", "scene_validation": "scene_instance", "existed": true, "filepath": path, "old_content": content, "new_content": built["content"], "old_hash": content.sha256_text(), "new_hash": str(built["content"]).sha256_text(), "operations": [operation], "scene_summary": built["summary"], "reference_hashes": built["hashes"], "instance_scripts": built["scripts"], "status": "pending", "approval_stage": "candidate", "validation": {"valid": true, "message": "Validated one linked scene insertion and bounded source identities without loading or repacking the level."}}
	if EditorContext.is_scene_open(path):
		proposal["application_strategy"] = "editor_current"
		proposal["editor_validation"] = "scene_instance"
		proposal["editor_baseline"] = "live"
		if not built["scripts"].is_empty():
			proposal["approval_stage"] = "instance_trust"
			proposal["validation"]["message"] = "Review the exact child scene and scripts before Godot loads and initializes this instance. The level has not been loaded or changed."
			proposal["trust_binding"] = binding(proposal)
	return proposal


static func build(path: String, content: String, operation: Dictionary) -> Dictionary:
	var source := Source.parse_source(content)
	if not source.get("success", false): return source
	var root_fields: Dictionary = source["nodes"]["."]["fields"]
	if not root_fields.has("type") or root_fields.has("instance") or not _native_node(str(root_fields["type"])): return _error("Instance placement currently needs a local native level root; inherited levels need a separate authoring workflow.")
	var parent_path: String = operation["parent_path"]
	var parent: Dictionary = source["nodes"].get(parent_path, {})
	if parent.is_empty(): return _error("The destination parent has no saved local or instance-root identity. Choose an existing parent.")
	var fields: Dictionary = parent["fields"]
	if fields.has("instance_placeholder") or (fields.has("owner") and fields["owner"] not in [".", ""]): return _error("The destination must be a local node or a level-owned scene-instance root.")
	var hashes := {}
	var parent_type := str(fields.get("type", ""))
	if fields.has("instance"):
		var provenance := Source.inspect(path, parent_path, content)
		if not provenance.get("success", false): return provenance
		parent_type = provenance["node_type"]
		hashes = provenance["hashes"].duplicate()
		hashes.erase(path)
	elif not _native_node(parent_type): return _error("Internal prefab nodes need a separate editable-instance workflow. Choose a local node or the instance root.")
	var result_path: String = "./" + operation["node_name"] if parent_path == "." else parent_path + "/" + operation["node_name"]
	if source["nodes"].has(result_path): return _error("The destination already contains a node named " + operation["node_name"] + ". Choose another name.")
	if operation["child_scene_path"] == path: return _error("A scene cannot instantiate itself.")
	var graph := inspect_child(operation["child_scene_path"], path)
	if not graph.get("success", false): return graph
	if graph["hashes"].get(operation["child_scene_path"]) != operation["child_hash"]: return _error("The child scene changed. Read it again before preparing placement.")
	for dependency in graph["hashes"]: hashes[dependency] = graph["hashes"][dependency]
	if hashes.size() > MAX_FILES: return _error("The combined destination/child provenance exceeds the 24-file bound.")
	var position: Vector2 = graph["position"]
	if operation.has("position"): position = Vector2(float(operation["position"]["x"]), float(operation["position"]["y"]))
	var reference_id := ""
	for key in source["external"]:
		var ref: Dictionary = source["external"][key]
		if ref["type"] == "PackedScene" and ref["path"] == operation["child_scene_path"]:
			reference_id = key
			break
	var candidate := content
	var eol := "\r\n" if content.contains("\r\n") else "\n"
	if reference_id.is_empty():
		reference_id = "orca_instance"
		for index in 128:
			if not source["external"].has(reference_id): break
			reference_id = "orca_instance_" + str(index + 1)
		if source["external"].has(reference_id): return _error("No bounded free scene-reference identity is available.")
		var line := int(source["records"][0]["line"]) + 1
		for record in source["records"]:
			if record["kind"] not in ["gd_scene", "ext_resource"]:
				line = record["line"]
				break
		candidate = _insert(candidate, line, '[ext_resource type="PackedScene" path=%s id=%s]%s%s' % [JSON.stringify(operation["child_scene_path"]), JSON.stringify(reference_id), eol, eol])
		if root_fields.is_empty(): return _error("Missing scene root identity.")
		var load_steps := RegEx.new()
		load_steps.compile('^(\\[gd_scene[^\\r\\n]*?\\bload_steps=)([0-9]{1,8})')
		var matched := load_steps.search(candidate)
		if matched != null: candidate = candidate.left(matched.get_start(2)) + str(int(matched.get_string(2)) + 1) + candidate.substr(matched.get_end(2))
	var parsed := Source.parse_source(candidate)
	if not parsed.get("success", false): return parsed
	var insertion_line := candidate.split("\n", true).size()
	for record in parsed["records"]:
		if record["kind"] in ["connection", "editable"]:
			insertion_line = record["line"]
			break
	var parent_name := parent_path.trim_prefix("./")
	var addition := '[node name=%s parent=%s instance=ExtResource(%s)]%sposition = Vector2(%s, %s)%s%s' % [JSON.stringify(operation["node_name"]), JSON.stringify(parent_name), JSON.stringify(reference_id), eol, str(position.x), str(position.y), eol, eol]
	candidate = _insert(candidate, insertion_line, eol + addition)
	var verified := Source.parse_source(candidate)
	if not verified.get("success", false) or verified["nodes"].size() != source["nodes"].size() + 1: return _error("The single linked-instance insertion did not survive text validation.")
	return {"success": true, "content": candidate, "hashes": hashes, "scripts": graph["scripts"], "summary": {"operation": "instantiate_child_scene", "before_node_count": source["nodes"].size(), "after_node_count": source["nodes"].size() + 1, "instance": {"path": result_path, "parent_path": parent_path, "name": operation["node_name"], "scene_path": operation["child_scene_path"], "owner_path": ".", "node_type": graph["root_type"], "parent_type": parent_type, "position": {"type": "Vector2", "x": position.x, "y": position.y}}, "script_paths": graph["scripts"]}}


static func validate(proposal: Dictionary) -> String:
	if proposal.get("scene_validation") != "scene_instance" or proposal.get("existed") != true or proposal.get("operations", []).size() != 1: return "Invalid linked-instance proposal."
	if proposal.get("approval_stage") == "instance_trust": return "The instance still requires execution trust before it can be applied."
	if str(proposal.get("old_content", "")).sha256_text() != proposal.get("old_hash") or str(proposal.get("new_content", "")).sha256_text() != proposal.get("new_hash"): return "The retained scene bytes changed after review."
	var built := build(proposal["filepath"], proposal["old_content"], proposal["operations"][0])
	if not built.get("success", false): return str(built["error"])
	if built["content"] != proposal["new_content"] or built["summary"] != proposal.get("scene_summary") or built["hashes"] != proposal.get("reference_hashes") or built["scripts"] != proposal.get("instance_scripts"): return "The reviewed scene insertion or its source identities changed. Prepare a fresh placement."
	if proposal.has("trust_binding") and proposal["trust_binding"] != binding(proposal): return "The instance execution-trust binding changed."
	return ""


static func binding(proposal: Dictionary) -> String:
	return JSON.stringify([proposal.get("filepath"), proposal.get("old_hash"), proposal.get("new_hash"), proposal.get("operations"), proposal.get("reference_hashes"), proposal.get("instance_scripts")]).sha256_text()


static func inspect_child(path: String, level_path: String = "") -> Dictionary:
	var state := {"hashes": {}, "scripts": [], "bytes": 0, "nodes": 0, "subresources": 0, "deadline": Time.get_ticks_msec() + TIMEOUT_MS, "level": level_path}
	var result := _scene(path, state, [], 0)
	if not result.get("success", false): return result
	result["hashes"] = state["hashes"]
	result["scripts"] = state["scripts"]
	return result


static func _scene(path: String, state: Dictionary, chain: Array, depth: int) -> Dictionary:
	if path == state["level"] or path in chain: return _error("The proposed instance has a cyclic scene dependency.")
	if depth > MAX_DEPTH or Time.get_ticks_msec() >= state["deadline"]: return _error("Instance dependency inspection reached its depth/time bound.")
	var read := _read(path, state)
	if not read.get("success", false): return read
	var source := Source.parse_source(read["content"], state["deadline"])
	if not source.get("success", false): return source
	var root: Dictionary = source["nodes"]["."]
	var root_type := str(root["fields"].get("type", ""))
	if not _native_node(root_type) or not ClassDB.is_parent_class(root_type, "Node2D") or root["fields"].has("instance"): return _error("Placement currently supports local native Node2D child-scene roots; inherited or non-2D assets need a separate workflow.")
	state["nodes"] += source["nodes"].size()
	if state["nodes"] > MAX_NODES: return _error("The added instance exceeds its 120-node dependency bound.")
	var subresources := {}
	for record in source["records"]:
		if record["kind"] == "sub_resource":
			state["subresources"] += 1
			var fields: Dictionary = record["fields"]
			if state["subresources"] > MAX_SUBRESOURCES or fields.get("type") not in NATIVE_RESOURCES or typeof(fields.get("id")) != TYPE_STRING or subresources.has(fields["id"]): return _error("The child contains an unsupported or duplicate native resource declaration: " + str(fields.get("type", "unknown")))
			if record["properties"].has("script"): return _error("Scripted resources need a dedicated resource-authoring trust contract.")
			subresources[fields["id"]] = true
		elif record["kind"] == "node":
			if record["fields"].has("instance_placeholder"): return _error("Scene-instance placeholders are not supported for placement.")
			if record["fields"].has("type") and not _native_node(record["fields"]["type"]): return _error("The child uses a non-core native node type.")
		elif record["kind"] not in ["gd_scene", "ext_resource", "connection"]: return _error("The child contains unsupported editable/inherited scene structure.")
		for property in record["properties"]:
			var error := _expression(str(record["properties"][property]), source["external"], subresources, false)
			# Resource declarations may refer forward to other native resources.
			if not error.is_empty() and not error.begins_with("Unknown subresource"): return _error(error)
	for record in source["records"]:
		for property in record["properties"]:
			var error := _expression(str(record["properties"][property]), source["external"], subresources, true)
			if not error.is_empty(): return _error(error)
		if record["kind"] == "node" and record["fields"].has("instance"):
			var ref := Source._external(record["fields"]["instance"], source)
			if not ref.get("success", false) or ref["reference"]["type"] != "PackedScene": return _error("A child instance has an unresolved scene reference.")
	for ref in source["external"].values():
		var dependency: String = ref["path"]
		match ref["type"]:
			"PackedScene":
				if dependency.get_extension().to_lower() != "tscn": return _error("Nested instances require bounded saved text scenes.")
				var nested := _scene(dependency, state, chain + [path], depth + 1)
				if not nested.get("success", false): return nested
			"Script":
				if dependency.get_extension().to_lower() != "gd": return _error("Instance placement currently supports GDScript only.")
				var script := _read(dependency, state)
				if not script.get("success", false): return script
				if str(script["content"]).to_utf8_buffer().size() > MAX_SCRIPT_BYTES: return _error("An instance script exceeds 256 KiB.")
				var tool := RegEx.new()
				tool.compile("(?m)^\\s*@tool\\b")
				var base := RegEx.new()
				base.compile("(?m)^\\s*extends\\s+([A-Za-z_][A-Za-z_0-9]*)\\s*(?:#.*)?$")
				var matched := base.search(script["content"])
				if tool.search(script["content"]) != null or matched == null or not _native_node(matched.get_string(1)) or not ResourceLoader.get_dependencies(dependency).is_empty(): return _error("Instance scripts must be saved non-@tool GDScript with a direct native Node base and no resource dependencies.")
				if dependency not in state["scripts"]: state["scripts"].append(dependency)
			"Texture2D":
				var image := _read(dependency, state, false)
				if not image.get("success", false): return image
				var decoded := SpriteTexture._read_texture(dependency, SpriteTexture.MAX_DEPENDENCY_TEXTURE_BYTES)
				if not decoded.get("success", false): return decoded
				if decoded["sha256"] != state["hashes"][dependency]: return _error("An instance image changed during inspection.")
			"AudioStream":
				var audio := _read(dependency, state, false)
				if not audio.get("success", false): return audio
				var bytes: PackedByteArray = audio["bytes"]
				if dependency.get_extension().to_lower() != "wav" or bytes.size() < 12 or bytes.slice(0, 4).get_string_from_ascii() != "RIFF" or bytes.slice(8, 12).get_string_from_ascii() != "WAVE": return _error("Instance audio currently supports bounded native WAV files.")
			_: return _error("The child uses an unsupported external resource type: " + str(ref["type"]))
	var position := Vector2.ZERO
	if root["properties"].has("position"):
		var value := Source._value(root["properties"]["position"], true)
		if not value.get("success", false): return value
		position = value["value"]
	return {"success": true, "root_type": root_type, "position": position}


static func load_trusted(proposal: Dictionary, authorization: Callable = Callable()) -> Dictionary:
	var error := check_hashes(proposal.get("reference_hashes", {}))
	if not error.is_empty(): return _error(error)
	var scripted: bool = not proposal.get("instance_scripts", []).is_empty()
	if scripted and (not authorization.is_valid() or not authorization.call()): return _error("Loading a scripted instance requires the active exact Work-mode execution-trust approval.")
	var reads := {"hashes": {}, "bytes": 0, "deadline": Time.get_ticks_msec() + TIMEOUT_MS}
	for path in proposal.get("instance_scripts", []):
		var source := _read(path, reads)
		if not source.get("success", false) or reads["hashes"].get(path) != proposal["reference_hashes"].get(path): return _error("The reviewed instance script changed before compilation.")
		if not authorization.is_valid() or not authorization.call(): return _error("The exact instance execution-trust approval ended before compilation.")
		var valid := Diagnostics.validate_source(path, source["content"])
		if not valid.get("valid", false): return _error(str(valid.get("message", "The trusted instance script failed validation.")))
	if scripted and (not authorization.is_valid() or not authorization.call()): return _error("The exact instance execution-trust approval ended before loading.")
	var packed = ResourceLoader.load(proposal["operations"][0]["child_scene_path"], "PackedScene", ResourceLoader.CACHE_MODE_IGNORE_DEEP)
	if not packed is PackedScene or not packed.can_instantiate(): return _error("Godot could not load the exact reviewed child scene.")
	error = check_hashes(proposal.get("reference_hashes", {}))
	if not error.is_empty(): return _error(error)
	if scripted and (not authorization.is_valid() or not authorization.call()): return _error("The exact instance execution-trust approval ended during loading.")
	return {"success": true, "packed": packed}


static func check_hashes(hashes: Dictionary) -> String:
	if hashes.size() > MAX_FILES: return "The retained instance dependency set exceeds its bound."
	var state := {"hashes": {}, "bytes": 0, "deadline": Time.get_ticks_msec() + TIMEOUT_MS}
	for path in hashes:
		var read := _read(path, state, false)
		if not read.get("success", false): return str(read["error"])
		if state["hashes"].get(path) != hashes[path]: return "A reviewed scene/asset source changed: " + path
	return ""


static func matches_saved(content: String, operation: Dictionary, summary: Dictionary) -> bool:
	var parsed := Source.parse_source(content)
	if not parsed.get("success", false): return false
	var instance: Dictionary = summary.get("instance", {})
	var record: Dictionary = parsed["nodes"].get(instance.get("path", ""), {})
	if record.is_empty() or record["fields"].get("parent") != operation["parent_path"].trim_prefix("./") or record["fields"].get("name") != operation["node_name"] or record["fields"].has("type"): return false
	var ref := Source._external(str(record["fields"].get("instance", "")), parsed)
	if not ref.get("success", false) or ref["reference"]["type"] != "PackedScene" or ref["reference"]["path"] != operation["child_scene_path"]: return false
	if record["properties"].keys().any(func(key): return key != "position"): return false
	var position := Vector2.ZERO
	if record["properties"].has("position"):
		var decoded := Source._value(record["properties"]["position"], true)
		if not decoded.get("success", false): return false
		position = decoded["value"]
	return position == Vector2(float(instance["position"]["x"]), float(instance["position"]["y"]))


static func _read(path: String, state: Dictionary, text: bool = true) -> Dictionary:
	if Time.get_ticks_msec() >= state["deadline"]: return _error("Instance source inspection reached its time bound.")
	var error := Boundary._validate_project_file(path)
	if not error.is_empty(): return _error(error)
	if EditorContext.has_unsaved_file(path): return _error("The instance source has unsaved edits: " + path)
	if not state["hashes"].has(path) and state["hashes"].size() >= MAX_FILES: return _error("Instance dependencies exceed the 24-file bound.")
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() > Source.MAX_FILE_BYTES: return _error("An instance source is unavailable or exceeds 2 MiB: " + path)
	var size := file.get_length()
	var bytes := file.get_buffer(size)
	file.close()
	if bytes.size() != size or not Boundary._validate_project_file(path).is_empty(): return _error("An instance source changed or crossed the project boundary while being read.")
	if not state["hashes"].has(path): state["bytes"] += bytes.size()
	if state["bytes"] > MAX_TOTAL_BYTES: return _error("Instance sources exceed the 8 MiB total bound.")
	var hasher := HashingContext.new()
	hasher.start(HashingContext.HASH_SHA256)
	hasher.update(bytes)
	var hash := hasher.finish().hex_encode()
	if state["hashes"].has(path) and state["hashes"][path] != hash: return _error("An instance dependency changed during source inspection: " + path)
	state["hashes"][path] = hash
	if not text: return {"success": true, "bytes": bytes}
	var content := bytes.get_string_from_utf8()
	if content.to_utf8_buffer() != bytes or bytes.has(0): return _error("Instance source must be valid bounded UTF-8 text.")
	return {"success": true, "content": content}


static func _expression(raw: String, external: Dictionary, subresources: Dictionary, check_subresources: bool) -> String:
	var strings := RegEx.new()
	strings.compile('"(?:[^"\\\\]|\\\\.)*"')
	var masked := strings.sub(raw, '""', true)
	var calls := RegEx.new()
	calls.compile("\\b([A-Za-z_][A-Za-z_0-9]*)\\s*\\(")
	for call in calls.search_all(masked):
		if call.get_string(1) not in VALUE_CONSTRUCTORS: return "The child contains an unsupported serialized constructor: " + call.get_string(1)
	var references := RegEx.new()
	references.compile('(ExtResource|SubResource)\\("([^"\\\\]{1,128})"\\)')
	for ref in references.search_all(raw):
		if ref.get_string(1) == "ExtResource" and not external.has(ref.get_string(2)): return "Unknown external resource identity."
		if check_subresources and ref.get_string(1) == "SubResource" and not subresources.has(ref.get_string(2)): return "Unknown subresource identity."
	return ""


static func _native_node(type_name: String) -> bool:
	return ClassDB.class_exists(type_name) and ClassDB.class_get_api_type(type_name) == ClassDB.API_CORE and ClassDB.can_instantiate(type_name) and (type_name == "Node" or ClassDB.is_parent_class(type_name, "Node"))


static func _insert(content: String, line: int, addition: String) -> String:
	var offset := 0
	var lines := content.split("\n", true)
	for index in mini(line, lines.size()): offset += lines[index].length() + (1 if index < lines.size() - 1 else 0)
	return content.left(offset) + addition + content.substr(offset)


static func _error(message: String) -> Dictionary: return {"success": false, "error": message}
