@tool
extends RefCounted

const Source = preload("res://addons/orca/scripts/saved_scene_transform.gd")
const Boundary = preload("res://addons/orca/scripts/dependency_inspector.gd")
const EditorContext = preload("res://addons/orca/scripts/editor_context.gd")
const Images = preload("res://addons/orca/scripts/image_attachments.gd")
const MAX_TEXTURE_BYTES := Images.MAX_SOURCE_BYTES
const MAX_DEPENDENCY_TEXTURE_BYTES := 2 * 1024 * 1024


static func prepare(id: String, arguments: Dictionary, live: bool = false) -> Dictionary:
	if arguments.keys().any(func(key): return key not in ["base_hash", "scene_path", "node_path", "texture_path"]):
		return _failure("Unknown Sprite2D texture-proposal argument.").merged({"scene_failure": "invalid_operation"})
	for field in ["base_hash", "scene_path", "node_path", "texture_path"]:
		if typeof(arguments.get(field)) != TYPE_STRING:
			return _failure("Texture proposals require string " + field + ".").merged({"scene_failure": "invalid_operation"})
	var path: String = arguments["scene_path"]
	var error := _target_error(path, live)
	if not error.is_empty(): return _failure(error)
	var read := _read_scene(path)
	if not read.get("success", false): return read
	var old: String = read["content"]
	if old.sha256_text() != arguments["base_hash"]:
		return _failure("base_hash does not match the saved scene; read it again.").merged({"scene_failure": "stale_scene_hash"})
	var image := _read_texture(arguments["texture_path"])
	if not image.get("success", false): return image.merged({"scene_failure": "unsupported_texture"})
	if live:
		return {
			"success": true, "id": id, "kind": "scene", "tool_name": "propose_sprite_texture_change",
			"scene_validation": "live_sprite_texture", "filepath": path, "existed": true,
			"old_content": old, "old_hash": old.sha256_text(), "application_strategy": "editor_current",
			"operations": [{"operation": "assign_sprite_texture", "node_path": arguments["node_path"], "texture_path": arguments["texture_path"], "property_name": "texture"}],
			"scene_summary": {"operation": "assign_sprite_texture", "node_path": arguments["node_path"], "texture_path": arguments["texture_path"], "width": image["width"], "height": image["height"]},
			"reference_hashes": {arguments["texture_path"]: image["sha256"]},
			"validation": {"valid": true, "message": "Validated a native Sprite2D and its imported image against the current editor scene."},
			"status": "pending", "_texture_image": image,
		}
	if Engine.is_editor_hint() and _texture_remap(arguments["texture_path"]).is_empty():
		return _failure("The image needs a current Godot import for its own project path. Finish importing it before assigning it.").merged({"scene_failure": "unsupported_texture"})
	var built := _candidate(old, arguments["node_path"], arguments["texture_path"])
	if not built.get("success", false): return built
	var summary: Dictionary = built["summary"]
	summary["width"] = image["width"]
	summary["height"] = image["height"]
	return {"success": true, "id": id, "kind": "scene", "tool_name": "propose_sprite_texture_change", "scene_validation": "sprite_texture", "filepath": path, "existed": true, "old_content": old, "new_content": built["content"], "old_hash": old.sha256_text(), "new_hash": str(built["content"]).sha256_text(), "operations": [{"operation": "assign_sprite_texture", "node_path": arguments["node_path"], "texture_path": arguments["texture_path"]}], "scene_summary": summary, "texture_hash": image["sha256"], "reference_hashes": {arguments["texture_path"]: image["sha256"]}, "validation": {"valid": true, "message": "Validated the exact text-only Sprite2D texture reference and bounded native image; no scene/script/resource loading."}, "status": "pending", "no_changes": built["content"] == old}


static func validate_candidate(proposal: Dictionary) -> String:
	if proposal.get("kind") != "scene" or proposal.get("tool_name") != "propose_sprite_texture_change" or proposal.get("scene_validation") != "sprite_texture" or proposal.get("existed") != true or proposal.has("application_strategy"):
		return "The retained texture proposal contract is invalid."
	var operations = proposal.get("operations")
	if typeof(operations) != TYPE_ARRAY or operations.size() != 1 or typeof(operations[0]) != TYPE_DICTIONARY or operations[0].size() != 3 or operations[0].get("operation") != "assign_sprite_texture": return "The retained texture operation is invalid."
	var operation: Dictionary = operations[0]
	for field in ["old_content", "new_content", "old_hash", "new_hash", "texture_hash", "filepath"]:
		if typeof(proposal.get(field)) != TYPE_STRING: return "Texture proposal source identity is missing."
	if typeof(operation.get("node_path")) != TYPE_STRING or typeof(operation.get("texture_path")) != TYPE_STRING: return "Texture target identity is invalid."
	if str(proposal["old_content"]).sha256_text() != proposal["old_hash"] or str(proposal["new_content"]).sha256_text() != proposal["new_hash"]: return "The retained scene hashes no longer match the reviewed source."
	var image := _read_texture(operation["texture_path"])
	if not image.get("success", false) or image.get("sha256") != proposal["texture_hash"]: return "The reviewed texture changed or is unavailable. Prepare a new proposal."
	if Engine.is_editor_hint() and _texture_remap(operation["texture_path"]).is_empty():
		return "The reviewed texture no longer has a current Godot import for its own project path."
	if proposal.get("reference_hashes") != {operation["texture_path"]: image["sha256"]}: return "The texture reference binding changed."
	var rebuilt := _candidate(proposal["old_content"], operation["node_path"], operation["texture_path"])
	if not rebuilt.get("success", false) or rebuilt.get("content") != proposal["new_content"]: return "The candidate is not the exact reviewed single-texture reference edit."
	var summary: Dictionary = rebuilt["summary"]
	summary["width"] = image["width"]
	summary["height"] = image["height"]
	if summary != proposal.get("scene_summary"): return "The immutable texture review semantics changed."
	return ""


static func validate_current(proposal: Dictionary, applied: bool) -> String:
	var error := _target_error(str(proposal.get("filepath", "")))
	if not error.is_empty(): return error
	var read := _read_scene(proposal["filepath"])
	if not read.get("success", false): return str(read.get("error", "Saved scene is unavailable."))
	if str(read["content"]).sha256_text() != str(proposal.get("new_hash" if applied else "old_hash", "")): return "The saved scene changed since this texture review."
	# Before writes, the caller separately revalidates the complete proposal and
	# image. Original-state confirmation after rollback/Revert must report the
	# exact restored scene even if an unrelated image changed concurrently.
	return validate_candidate(proposal) if applied else ""


static func _target_error(path: String, live: bool = false) -> String:
	var error := Boundary._validate_project_file(path)
	if not error.is_empty(): return error
	if path.get_extension() != "tscn" or ProjectSettings.localize_path(ProjectSettings.globalize_path(path).simplify_path()) != path: return "Texture assignment requires a canonical saved .tscn scene."
	if live: return ""
	if EditorContext.has_unsaved_file(path): return "The target scene has unsaved changes; save it before preparing a texture proposal."
	if EditorContext.is_scene_open(path): return "This saved texture-reference workflow requires the scene tab to be closed; it never saves or reloads the editor scene."
	return ""


static func _read_scene(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null: return _failure("The saved scene is unavailable.")
	var size := file.get_length()
	if size > Source.MAX_FILE_BYTES:
		file.close()
		return _failure("The saved scene exceeds the 2 MiB limit.")
	var bytes := file.get_buffer(size)
	file.close()
	if bytes.size() != size or bytes.has(0): return _failure("The scene must be complete text.")
	var text := bytes.get_string_from_utf8()
	if text.to_utf8_buffer() != bytes: return _failure("The saved scene must contain valid UTF-8.")
	return {"success": true, "content": text}


static func _read_texture(path: String, max_bytes: int = MAX_TEXTURE_BYTES) -> Dictionary:
	var error := Boundary._validate_project_file(path)
	if not error.is_empty(): return _failure(error)
	var extension := path.get_extension().to_lower()
	if extension not in ["png", "jpg", "jpeg", "webp"] or ProjectSettings.localize_path(ProjectSettings.globalize_path(path).simplify_path()) != path: return _failure("Choose an existing canonical project PNG, JPEG or WebP still image.")
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null: return _failure("The selected texture source is unavailable.")
	var size := file.get_length()
	if size <= 0 or size > max_bytes:
		file.close()
		return _failure("The texture source exceeds the %d MiB limit or is empty." % (max_bytes / 1048576.0))
	var bytes := file.get_buffer(size)
	file.close()
	if bytes.size() != size: return _failure("The texture source changed while reading.")
	var dimensions := Images._source_dimensions(bytes)
	if not Images._valid_dimensions(dimensions): return _failure("The still image exceeds native dimension/pixel limits or has an invalid header.")
	if extension == "png" and bytes.slice(0, 8) != PackedByteArray([137, 80, 78, 71, 13, 10, 26, 10]): return _failure("The PNG source signature does not match its extension.")
	if extension in ["jpg", "jpeg"] and (bytes.size() < 3 or bytes[0] != 255 or bytes[1] != 216): return _failure("The JPEG source signature does not match its extension.")
	if extension == "webp" and (bytes.size() < 12 or bytes.slice(0, 4).get_string_from_ascii() != "RIFF" or bytes.slice(8, 12).get_string_from_ascii() != "WEBP"): return _failure("The WebP source signature does not match its extension.")
	var image := Image.new()
	var decoded := image.load_png_from_buffer(bytes) if extension == "png" else image.load_jpg_from_buffer(bytes) if extension in ["jpg", "jpeg"] else image.load_webp_from_buffer(bytes)
	if decoded != OK or image.get_size() != dimensions: return _failure("The selected texture is damaged or unsupported.")
	var hash := HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	hash.update(bytes)
	var sha256 := hash.finish().hex_encode()
	hash.start(HashingContext.HASH_MD5)
	hash.update(bytes)
	return {"success": true, "sha256": sha256, "md5": hash.finish().hex_encode(), "width": dimensions.x, "height": dimensions.y}


static func _texture_remap(path: String) -> Dictionary:
	# Read only literal engine fields. A copied sidecar must not point to the
	# original cache, even though Godot can still load that cache successfully.
	var sidecar := path + ".import"
	if not Boundary._validate_project_file(sidecar).is_empty(): return {}
	var file := FileAccess.open(sidecar, FileAccess.READ)
	if file == null: return {}
	var size := file.get_length()
	var bytes := file.get_buffer(size) if size > 0 and size <= 16384 else PackedByteArray()
	file.close()
	if bytes.is_empty() or bytes.size() != size or bytes.has(0): return {}
	var metadata := bytes.get_string_from_utf8()
	if metadata.to_utf8_buffer() != bytes: return {}
	var cache_prefix := "res://.godot/imported/".path_join(path.get_file() + "-" + path.md5_text() + ".")
	var section := ""
	var remap := {}
	var source := ""
	var caches := PackedStringArray()
	for raw in metadata.split("\n"):
		var line := raw.strip_edges()
		if line.begins_with("[") and line.ends_with("]") and line.substr(1, line.length() - 2).is_valid_identifier():
			section = line
		elif section == "[remap]" and line.contains("="):
			var key := line.get_slice("=", 0).strip_edges()
			if key not in ["importer", "type", "valid", "path"] and not key.begins_with("path."): continue
			if remap.has(key): return {}
			remap[key] = line.substr(line.find("=") + 1).strip_edges()
			if key == "path" or key.begins_with("path."):
				var feature := key.trim_prefix("path.")
				if caches.size() >= 8 or (key != "path" and not feature.is_valid_identifier()): return {}
				var suffix := feature + "." if key != "path" else ""
				var cache := cache_prefix + suffix + "ctex"
				if remap[key] != var_to_str(cache) or not Boundary._validate_project_file(cache).is_empty(): return {}
				caches.append(cache)
		elif section == "[deps]" and line.get_slice("=", 0).strip_edges() == "source_file":
			if not source.is_empty(): return {}
			source = line.substr(line.find("=") + 1).strip_edges()
	if source != var_to_str(path) or remap.get("importer") != '"texture"' \
		or remap.get("type") != '"CompressedTexture2D"' or remap.get("valid", "true") != "true" or caches.is_empty():
		return {}
	return {"paths": caches, "sha256": metadata.sha256_text()}


static func _candidate(content: String, node_path: String, texture_path: String) -> Dictionary:
	var local := _local_target(content, node_path)
	if not local.get("success", false): return local
	var parsed: Dictionary = local["source"]
	var target: Dictionary = local["target"]
	var header: Dictionary = parsed["records"][0]
	var previous := ""
	var stored := str(target["properties"].get("texture", "null")).strip_edges()
	if stored != "null":
		var external := Source._external(stored, parsed)
		if not external.get("success", false) or external["reference"]["type"] != "Texture2D" or str(external["reference"]["path"]).get_extension().to_lower() not in ["png", "jpg", "jpeg", "webp"]: return _failure("The existing texture must be null or a native project-image external reference.")
		previous = external["reference"]["path"]
	var reference_id := ""
	for id in parsed["external"]:
		if parsed["external"][id]["type"] == "Texture2D" and parsed["external"][id]["path"] == texture_path:
			reference_id = id
			break
	var adding := reference_id.is_empty()
	if adding:
		reference_id = "orca_texture"
		for index in range(Source.MAX_SECTIONS):
			if not parsed["external"].has(reference_id): break
			reference_id = "orca_texture_%d" % [index + 1]
	var lines: PackedStringArray = parsed["lines"].duplicate()
	var cr := "\r" if content.contains("\r\n") else ""
	var property_line := "texture = ExtResource(%s)%s" % [JSON.stringify(reference_id), cr]
	if target["property_lines"].has("texture"): lines[target["property_lines"]["texture"]] = property_line
	else: lines.insert(int(target["line"]) + 1, property_line)
	if adding:
		var count = header["fields"].get("load_steps", "")
		if not str(count).is_empty() and (not str(count).is_valid_int() or int(count) < 1 or int(count) > Source.MAX_SECTIONS): return _failure("The scene load-count metadata is unsupported.")
		var rendered := str(lines[header["line"]]).trim_suffix("\r")
		if not str(count).is_empty():
			var expression := RegEx.new()
			expression.compile("\\bload_steps\\s*=\\s*[0-9]+(?=\\s|\\])")
			if expression.search(rendered) == null: return _failure("Scene load_steps must be an unquoted positive integer.")
			rendered = expression.sub(rendered, "load_steps=%d" % [int(count) + 1])
		else:
			rendered = rendered.trim_suffix("]") + " load_steps=%d]" % [parsed["records"].filter(func(record): return record["kind"] in ["ext_resource", "sub_resource"]).size() + 2]
		lines[header["line"]] = rendered + cr
		lines.insert(int(header["line"]) + 1, "[ext_resource type=\"Texture2D\" path=%s id=%s]%s" % [JSON.stringify(texture_path), JSON.stringify(reference_id), cr])
	var candidate := "\n".join(lines)
	var checked := Source.parse_source(candidate)
	if not checked.get("success", false): return checked
	if _signature(parsed, node_path, "") != _signature(checked, node_path, reference_id if adding else ""):
		return _failure("The texture candidate changed unrelated scene semantics.")
	var expected := "ExtResource(%s)" % JSON.stringify(reference_id)
	if str(checked["nodes"][node_path]["properties"].get("texture", "")).strip_edges() != expected: return _failure("The proposed texture reference was not retained.")
	return {"success": true, "content": candidate, "summary": {"operation": "assign_sprite_texture", "node_path": node_path, "node_type": "Sprite2D", "before_texture": previous, "texture_path": texture_path}}


static func _local_target(content: String, node_path: String) -> Dictionary:
	var parsed := Source.parse_source(content)
	if not parsed.get("success", false): return parsed
	var target: Dictionary = parsed["nodes"].get(node_path, {})
	if target.get("fields", {}).get("type") != "Sprite2D" or target.get("fields", {}).has("instance") or parsed["nodes"]["."]["fields"].has("instance"):
		return _failure("Texture assignment supports local native Sprite2D nodes in non-inherited scenes.")
	if parsed["records"][0]["fields"].get("format") != "3": return _failure("Texture assignment requires saved Godot text-scene format 3.")
	return {"success": true, "source": parsed, "target": target}


static func _signature(source: Dictionary, node_path: String, added_reference: String) -> String:
	var records := []
	for record in source["records"]:
		if record["kind"] == "ext_resource" and record["fields"].get("id") == added_reference: continue
		var fields: Dictionary = record["fields"].duplicate(true)
		if record["kind"] == "gd_scene": fields.erase("load_steps")
		var properties: Dictionary = record["properties"].duplicate(true)
		if record == source["nodes"].get(node_path): properties.erase("texture")
		records.append({"kind": record["kind"], "fields": fields, "properties": properties})
	return JSON.stringify(records).sha256_text()


static func _failure(message: String) -> Dictionary:
	return {"success": false, "error": message}
