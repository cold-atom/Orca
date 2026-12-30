@tool
extends RefCounted

## Strip only Sprite2D image references for native hierarchy validation. The
## original source is never loaded, repacked or rewritten from this projection.
const Source = preload("res://addons/orca/scripts/saved_scene_transform.gd")
const SpriteTexture = preload("res://addons/orca/scripts/sprite_texture_proposal.gd")
const MAX_IMAGES := 4
const NATIVE_TUPLES := {"Vector2": 2, "Vector2i": 2, "Vector3": 3, "Vector3i": 3, "Vector4": 4, "Rect2": 4, "Color": 4, "Transform2D": 6}


static func has_image_declaration(content: String) -> bool:
	if not content.contains("Texture2D"): return false
	var header := RegEx.new()
	header.compile('(?m)^[ \\t]*\\[ext_resource[ \\t]+[^\\r\\n]{0,8192}?\\btype[ \\t]*=[ \\t]*"Texture2D"')
	return header.search(content) != null


static func build(content: String, operation: Dictionary, native_types: Array, max_nodes: int, max_properties: int, pack_child: Callable) -> Dictionary:
	var parsed := Source.parse_source(content)
	if not parsed.get("success", false): return parsed
	if parsed["nodes"].size() >= max_nodes or parsed["external"].is_empty() or parsed["external"].size() > MAX_IMAGES:
		return _error("Adding a child to a textured scene requires room for one native node and at most four image references.").merged({"scene_failure": "unsupported_scene_dependencies"})
	var projection := PackedStringArray(["[gd_scene format=3]"])
	var images := {}
	var declared_nodes := {}
	var used_texture := false
	var properties := 0
	for record in parsed["records"]:
		var fields: Dictionary = record["fields"]
		match record["kind"]:
			"gd_scene":
				if record != parsed["records"][0] or fields.get("format") != "3" or not record["properties"].is_empty() or fields.keys().any(func(k): return k not in ["format", "load_steps", "uid"]): return _error("Expected a format-3 native scene header.")
			"ext_resource":
				if not declared_nodes.is_empty(): return _error("Image declarations must precede the native nodes.")
				if fields["type"] != "Texture2D" or fields.keys().any(func(k): return k not in ["type", "id", "path", "uid"]) or not record["properties"].is_empty():
					return _error("Adding a child supports only native Sprite2D image dependencies, not scripts, instances or other resources.").merged({"scene_failure": "unsupported_scene_dependencies"})
				images[fields["path"]] = ""
			"node":
				if fields.keys().any(func(k): return k not in ["name", "type", "parent", "unique_id"]) or fields.get("type") not in native_types: return _error("Textured child additions require local allowlisted native nodes without instances or inherited structure.")
				var name: String = fields["name"]
				if name.validate_node_name() != name: return _error("The saved node name is not a native node identity.")
				var relative_parent := str(fields.get("parent", ""))
				if (relative_parent.is_empty() and not declared_nodes.is_empty()) or (not relative_parent.is_empty() and not declared_nodes.has(relative_parent)):
					return _error("The saved scene must have one native root and declared local parents.")
				declared_nodes["." if relative_parent.is_empty() else name if relative_parent == "." else relative_parent + "/" + name] = true
				if fields.has("unique_id") and not str(fields["unique_id"]).is_valid_int(): return _error("Invalid native node identity.")
				var parent := " parent=" + JSON.stringify(fields["parent"]) if fields.has("parent") else ""
				projection.append("[node name=%s type=%s%s]" % [JSON.stringify(name), JSON.stringify(fields["type"]), parent])
				for key: String in record["properties"]:
					properties += 1
					if properties > max_properties: return _error("The textured scene exceeds its native property limit.")
					var value := str(record["properties"][key]).strip_edges()
					if key == "texture" and fields["type"] == "Sprite2D" and value != "null":
						var ref := Source._external(value, parsed)
						if not ref.get("success", false) or ref["reference"]["type"] != "Texture2D": return _error("A Sprite2D texture is not a native external image.")
						used_texture = true
						continue
					if key == "script" or key.length() > 128 or not Array(key.split("/", true)).all(func(part): return part.is_valid_identifier()): return _error("Scripted or non-native property assignments are outside textured child editing.")
					var literal := _native_literal(value)
					if literal.is_empty(): return _error("Unsupported native property value in textured scene: " + key)
					projection.append(key + " = " + literal)
			_: return _error("Subresources, connections and instance overrides require a separate child-edit workflow.").merged({"scene_failure": "unsupported_scene_dependencies"})
	if not used_texture: return _error("No local Sprite2D uses a native image in this scene.")
	for path in images:
		var image := SpriteTexture._read_texture(path, SpriteTexture.MAX_DEPENDENCY_TEXTURE_BYTES)
		if not image.get("success", false): return image
		images[path] = image["sha256"]
	# The existing pack/save/reload and native before/after comparison operate on
	# a generated, dependency-free scene. Keep native defaults for the new node.
	var built: Dictionary = pack_child.call("\n".join(projection) + "\n", operation)
	if not built.get("success", false): return built
	var serialized := Source.parse_source(built["content"])
	var added: Dictionary = built["summary"]["added_node"]
	var node: Dictionary = serialized.get("nodes", {}).get(added["path"], {})
	if node.is_empty(): return _error("The validated native child was not serialized.")
	var eol := "\r\n" if content.contains("\r\n") else "\n"
	var parent: String = operation["parent_path"].trim_prefix("./")
	var addition := "[node name=%s type=%s parent=%s]" % [JSON.stringify(added["name"]), JSON.stringify(added["type"]), JSON.stringify(parent)]
	for key in node["properties"]: addition += eol + key + " = " + node["properties"][key]
	var candidate := content + ("" if content.ends_with("\n") else eol) + eol + addition + eol
	var checked := Source.parse_source(candidate)
	if not checked.get("success", false) or checked["nodes"].size() != parsed["nodes"].size() + 1 or checked["nodes"].get(added["path"], {}).get("properties") != node["properties"]: return _error("The new native child did not survive text validation.")
	return {"success": true, "content": candidate, "summary": built["summary"], "reference_hashes": images}


static func _native_literal(value: String) -> String:
	if value.length() > 4096: return ""
	if value in ["null", "true", "false"] or (value.is_valid_float() and is_finite(value.to_float())): return value
	if value.begins_with('"'):
		var json := JSON.new()
		if json.parse(value) == OK and typeof(json.data) == TYPE_STRING: return JSON.stringify(json.data)
	var start := value.find("(")
	var arity: int = NATIVE_TUPLES.get(value.left(start), 0)
	if start < 0 or arity == 0 or not value.ends_with(")"): return ""
	var parts := value.substr(start + 1, value.length() - start - 2).split(",")
	if parts.size() != arity: return ""
	for part in parts:
		if not part.strip_edges().is_valid_float() or not is_finite(part.to_float()): return ""
	return value


static func _error(message: String) -> Dictionary:
	return {"success": false, "error": message}
