@tool
extends RefCounted

# Metadata readers operate only on an explicitly selected byte snapshot. They
# never instantiate a resource, decode geometry/glyphs, or extract an archive.
const Glb = preload("res://addons/orca/scripts/blender_asset_validator.gd")
const Utf8 = preload("res://addons/orca/scripts/mcp_stdio_client.gd")
const Paths = preload("res://addons/orca/scripts/update_package.gd")
const MAX_SOURCE := 8 * 1024 * 1024
const MAX_TOTAL := 16 * 1024 * 1024
const MAX_JSON := 256 * 1024
const MAX_ENTRIES := 256
const MAX_PAGE := 8
const MAX_TEXT_BYTES := 8192
const MAX_EXCERPT := 640
const MAX_EXPANDED := 32 * 1024 * 1024
const PROFILE_ERROR := "Structured assets need a model with structured asset inspection tools. Your draft has been kept."
const LIMIT_ERROR := "Structured asset attachments allow up to 8 MiB per file and 16 MiB per message."
const FILE_ERROR := "Choose a readable GLB, glTF, TTF, OTF or ZIP file within the attachment limits."
const GLTF_ERROR := "The glTF 2.0 structure is damaged or exceeds the inspection limits."
const FONT_ERROR := "The font table directory is damaged or unsupported."
const ZIP_ERROR := "The ZIP contains unsupported, unsafe or malformed entries."
const SECTIONS := {"model_3d": ["meshes", "animations"], "font": ["tables"], "archive": ["entries"]}
const TEXT_EXTENSIONS := ["txt", "md", "log", "csv", "json", "xml", "yml", "yaml", "ini", "cfg", "gd", "tscn", "tres"]


static func kind(extension: String) -> String:
	match extension:
		"glb", "gltf": return "model_3d"
		"ttf", "otf": return "font"
		"zip": return "archive"
	return ""


static func inspect(bytes: PackedByteArray, extension: String) -> Dictionary:
	if bytes.size() < 12 or bytes.size() > MAX_SOURCE: return {"error": FILE_ERROR}
	match kind(extension):
		"model_3d": return _gltf(bytes, extension == "glb")
		"font": return _font(bytes, extension)
		"archive": return _archive(bytes)
	return {"error": FILE_ERROR}


static func _gltf(bytes: PackedByteArray, binary: bool) -> Dictionary:
	var invalid := {"error": GLTF_ERROR}
	var source := bytes
	var embedded_bytes := 0
	if binary:
		var end := Glb.json_chunk_end(bytes, MAX_JSON)
		if end < 0: return invalid
		if end < bytes.size():
			if end + 8 > bytes.size() or bytes.decode_u32(end + 4) != 0x004e4942 \
					or bytes.decode_u32(end) % 4 != 0 or end + 8 + bytes.decode_u32(end) != bytes.size():
				return invalid
			embedded_bytes = bytes.decode_u32(end)
		source = bytes.slice(20, end)
	if source.size() > MAX_JSON or not Utf8._valid_utf8(source): return invalid
	var text := source.get_string_from_utf8()
	if not Utf8._bounded_json(text): return invalid
	var json := JSON.new()
	if json.parse(text) != OK or not json.data is Dictionary: return invalid
	var data: Dictionary = json.data
	if not data.get("asset") is Dictionary or data["asset"].get("version") != "2.0": return invalid
	var summary := {"format": "GLB 2.0" if binary else "glTF 2.0", "embedded_bytes": embedded_bytes,
		"references_resolved": false, "geometry_decoded": false}
	for key in ["nodes", "scenes", "meshes", "materials", "skins", "animations", "images", "buffers", "accessors"]:
		var items = data.get(key, [])
		if not items is Array or items.size() > (2048 if key == "accessors" else MAX_ENTRIES):
			return invalid
		summary[key] = items.size()
	for key in ["buffers", "images"]:
		var references := 0
		for item in data.get(key, []):
			if not item is Dictionary or (item.has("uri") and not item["uri"] is String): return invalid
			references += int(item.has("uri"))
		summary[key + "_with_uri"] = references
	var meshes := []
	var accessors: Array = data.get("accessors", [])
	for mesh in data.get("meshes", []):
		if not mesh is Dictionary or not mesh.get("primitives") is Array or mesh["primitives"].is_empty() or mesh["primitives"].size() > 128:
			return invalid
		var modes := {}
		var indexed := 0
		var vertices := 0
		var known_positions := true
		for primitive in mesh["primitives"]:
			if not primitive is Dictionary or not primitive.get("attributes") is Dictionary \
					or not integer(primitive.get("mode", 4), 0, 6):
				return invalid
			modes[int(primitive.get("mode", 4))] = true
			indexed += int(primitive.has("indices"))
			var position = primitive["attributes"].get("POSITION")
			if not integer(position, 0, accessors.size() - 1):
				known_positions = false
				continue
			var accessor = accessors[int(position)]
			if not accessor is Dictionary or accessor.get("type") != "VEC3" or not integer(accessor.get("count"), 1, 2147483647):
				known_positions = false
				continue
			vertices += int(accessor["count"])
		var row := {"name": _label(mesh.get("name")), "primitives": mesh["primitives"].size(),
			"indexed_primitives": indexed, "primitive_modes": modes.keys()}
		if known_positions: row["declared_vertex_count"] = vertices
		meshes.append(row)
	var animations := []
	for animation in data.get("animations", []):
		if not animation is Dictionary or not animation.get("channels") is Array or not animation.get("samplers") is Array \
				or animation["channels"].size() > MAX_ENTRIES or animation["samplers"].size() > MAX_ENTRIES:
			return invalid
		var row := {"name": _label(animation.get("name")), "channels": animation["channels"].size(), "samplers": animation["samplers"].size()}
		var time_range := _animation_range(animation["samplers"], accessors)
		if not time_range.is_empty(): row["declared_time_range_s"] = time_range
		animations.append(row)
	return {"summary": summary, "sections": {"meshes": meshes, "animations": animations}}


static func _animation_range(samplers: Array, accessors: Array) -> Array:
	var minimum := INF
	var maximum := 0.0
	for sampler in samplers:
		if not sampler is Dictionary or not integer(sampler.get("input"), 0, accessors.size() - 1):
			return []
		var accessor = accessors[int(sampler["input"])]
		if not accessor is Dictionary or accessor.get("type") != "SCALAR" or accessor.get("componentType") != 5126:
			return []
		var lower = accessor.get("min")
		var upper = accessor.get("max")
		if not lower is Array or lower.size() != 1 or not upper is Array or upper.size() != 1 \
				or not _number(lower[0], 0.0, 86400.0) or not _number(upper[0], float(lower[0]), 86400.0):
			return []
		minimum = minf(minimum, lower[0])
		maximum = maxf(maximum, upper[0])
	return [minimum, maximum] if is_finite(minimum) else []


static func _font(bytes: PackedByteArray, extension: String) -> Dictionary:
	var invalid := {"error": FONT_ERROR}
	var sfnt := _be32(bytes, 0)
	if sfnt != 0x00010000 and (extension != "otf" or sfnt != 0x4f54544f): return invalid
	var count := _be16(bytes, 4)
	var directory_end := 12 + count * 16
	if count < 1 or count > 128 or directory_end > bytes.size(): return invalid
	var records := {}
	var tables := []
	var spans := []
	for index in count:
		var row := 12 + index * 16
		for i in range(row, row + 4):
			if bytes[i] < 32 or bytes[i] > 126: return invalid
		var tag := bytes.slice(row, row + 4).get_string_from_ascii()
		var offset := _be32(bytes, row + 8)
		var size := _be32(bytes, row + 12)
		if records.has(tag) or offset < directory_end or offset + size > bytes.size(): return invalid
		records[tag] = Vector2i(offset, size)
		tables.append({"tag": tag, "bytes": size})
		if size > 0: spans.append(Vector2i(offset, offset + size))
	spans.sort_custom(func(a, b): return a.x < b.x)
	var last := directory_end
	for span in spans:
		if span.x < last: return invalid
		last = span.y
	for key in ["head", "maxp", "name", "cmap"]:
		if not records.has(key): return invalid
	var head: Vector2i = records["head"]
	var maxp: Vector2i = records["maxp"]
	var cmap: Vector2i = records["cmap"]
	if head.y < 54 or maxp.y < 6 or cmap.y < 4 or _be32(bytes, head.x + 12) != 0x5f0f3cf5:
		return invalid
	var units := _be16(bytes, head.x + 18)
	if units < 16 or units > 16384: return invalid
	var names := _font_names(bytes, records["name"])
	if names.has("error"): return invalid
	var summary := {"format": "TrueType sfnt" if sfnt == 0x00010000 else "OpenType CFF",
		"glyph_count": _be16(bytes, maxp.x + 4), "units_per_em": units, "tables": count, "names": names}
	return {"summary": summary, "sections": {"tables": tables}}


static func _font_names(bytes: PackedByteArray, table: Vector2i) -> Dictionary:
	var invalid := {"error": FONT_ERROR}
	if table.y < 6: return invalid
	var version := _be16(bytes, table.x)
	var count := _be16(bytes, table.x + 2)
	var start := _be16(bytes, table.x + 4)
	if version not in [0, 1] or count > MAX_ENTRIES or start < 6 + count * 12 or start > table.y:
		return invalid
	if version == 1:
		var tags := 6 + count * 12
		if tags + 2 > start or tags + 2 + _be16(bytes, table.x + tags) * 4 > start:
			return invalid
	var names := {}
	var preferred := {}
	for index in count:
		var pos := table.x + 6 + index * 12
		var size := _be16(bytes, pos + 8)
		var offset := start + _be16(bytes, pos + 10)
		if offset + size > table.y: return invalid
		var field: String = {1: "family", 2: "style", 6: "postscript", 16: "typographic_family", 17: "typographic_style"}.get(_be16(bytes, pos + 6), "")
		if field.is_empty() or size < 2 or size > 256 or size % 2 != 0: continue
		var platform := _be16(bytes, pos)
		var encoding := _be16(bytes, pos + 2)
		var priority := 0
		if platform == 3 and encoding in [1, 10]:
			priority = 3 if _be16(bytes, pos + 4) == 0x0409 else 1
		elif platform == 0:
			priority = 2
		if priority <= int(preferred.get(field, 0)): continue
		var name := _utf16be_label(bytes, table.x + offset, size)
		if not name.is_empty():
			names[field] = name
			preferred[field] = priority
	return names


static func _utf16be_label(bytes: PackedByteArray, start: int, size: int) -> String:
	var text := ""
	var end := start + size
	var pos := start
	while pos < end:
		var code := _be16(bytes, pos)
		pos += 2
		if code >= 0xd800 and code <= 0xdbff:
			if pos + 2 > end: return ""
			var low := _be16(bytes, pos)
			if low < 0xdc00 or low > 0xdfff: return ""
			code = 0x10000 + ((code - 0xd800) << 10) + low - 0xdc00
			pos += 2
		elif code >= 0xdc00 and code <= 0xdfff:
			return ""
		if code == 0: return ""
		text += String.chr(code)
	return _label(text)


static func _archive(bytes: PackedByteArray) -> Dictionary:
	var invalid := {"error": ZIP_ERROR}
	# The supported subset has a final (comment-free) EOCD, classic offsets, no
	# data descriptors and a contiguous local region. Index only; never unzip.
	var end := bytes.size() - 22
	if end < 0 or bytes.decode_u32(end) != 0x06054b50 or bytes.decode_u32(end + 4) != 0 or bytes.decode_u16(end + 20) != 0:
		return invalid
	var count := bytes.decode_u16(end + 10)
	var central := bytes.decode_u32(end + 16)
	if count > MAX_ENTRIES or bytes.decode_u16(end + 8) != count or central + bytes.decode_u32(end + 12) != end:
		return invalid
	var pos := central
	var names := {}
	var entries := []
	var spans := []
	var expanded := 0
	var directories := 0
	for index in count:
		if pos + 46 > end or bytes.decode_u32(pos) != 0x02014b50: return invalid
		var entry := _zip_entry(bytes, pos, end, central)
		if entry.is_empty(): return invalid
		var folded: String = entry["path"].trim_suffix("/").to_lower()
		if names.has(folded): return invalid
		names[folded] = entry["directory"]
		expanded += int(entry["bytes"])
		if expanded > MAX_EXPANDED: return invalid
		directories += int(entry["directory"])
		entries.append(entry)
		spans.append(Vector2i(entry["local"], entry["offset"] + entry["compressed_bytes"]))
		pos = entry["next"]
	if pos != end: return invalid
	for path in names:
		var parent: String = path.get_base_dir()
		while not parent.is_empty():
			if names.get(parent, true) == false: return invalid
			parent = parent.get_base_dir()
	spans.sort_custom(func(a, b): return a.x < b.x)
	var next := 0
	for span in spans:
		if span.x != next: return invalid
		next = span.y
	if next != central: return invalid
	return {"summary": {"format": "ZIP", "entries": count, "directories": directories, "declared_expanded_bytes": expanded},
		"sections": {"entries": entries}}


static func _zip_entry(bytes: PackedByteArray, pos: int, end: int, central: int) -> Dictionary:
	var needed := bytes.decode_u16(pos + 6)
	var flags := bytes.decode_u16(pos + 8)
	var method := bytes.decode_u16(pos + 10)
	var crc := bytes.decode_u32(pos + 16)
	var compressed := bytes.decode_u32(pos + 20)
	var expanded := bytes.decode_u32(pos + 24)
	var name_size := bytes.decode_u16(pos + 28)
	var extra := bytes.decode_u16(pos + 30)
	var comment := bytes.decode_u16(pos + 32)
	var attrs := bytes.decode_u32(pos + 38)
	var local := bytes.decode_u32(pos + 42)
	var name_end := pos + 46 + name_size
	var next := name_end + extra + comment
	if needed > 20 or flags & ~0x800 != 0 or method not in [0, 8] or (method == 0 and compressed != expanded) \
			or bytes.decode_u16(pos + 34) != 0 or name_size < 1 or name_size > 241 or next > end \
			or extra > 512 or comment > 512 or (compressed == 0 and expanded > 0) \
			or expanded > MAX_EXPANDED or expanded > maxi(compressed, 1) * 128 \
			or not _zip_extra(bytes, name_end, extra):
		return {}
	var raw_name := bytes.slice(pos + 46, name_end)
	if not Utf8._valid_utf8(raw_name): return {}
	var path := raw_name.get_string_from_utf8()
	var directory := path.ends_with("/")
	var mode := (attrs >> 16) & 0xf000
	if not Paths.safe_path(path.trim_suffix("/")) or mode not in [0, 0x4000 if directory else 0x8000] \
			or ((attrs & 0x10) != 0 and not directory) or (attrs & 0x400) != 0 \
			or (directory and (compressed != 0 or expanded != 0 or crc != 0 or method != 0)):
		return {}
	var local_name := local + 30
	var local_end := local_name + name_size
	if local_end > central or bytes.decode_u32(local) != 0x04034b50 or bytes.decode_u16(local + 4) != needed \
			or bytes.decode_u16(local + 6) != flags or bytes.decode_u16(local + 8) != method \
			or bytes.decode_u32(local + 14) != crc or bytes.decode_u32(local + 18) != compressed \
			or bytes.decode_u32(local + 22) != expanded or bytes.decode_u16(local + 26) != name_size \
			or bytes.slice(local_name, local_end) != raw_name:
		return {}
	var local_extra := bytes.decode_u16(local + 28)
	var offset := local_end + local_extra
	if local_extra > 512 or offset + compressed > central or not _zip_extra(bytes, local_end, local_extra): return {}
	return {"path": path, "directory": directory, "bytes": expanded, "compressed_bytes": compressed,
		"method": "stored" if method == 0 else "deflate", "local": local, "offset": offset, "crc": crc, "next": next}


static func _zip_extra(bytes: PackedByteArray, pos: int, size: int) -> bool:
	var end := pos + size
	while pos < end:
		if pos + 4 > end: return false
		# Permit common timestamp / UID-GID extras only. Path aliases, links and
		# alternative size records are outside this index's contract.
		if bytes.decode_u16(pos) not in [0x5455, 0x7875, 0x000a]: return false
		pos += 4 + bytes.decode_u16(pos + 2)
	return pos == end


static func archive_row(entry: Dictionary, clip: bool = true) -> Dictionary:
	var path: String = entry["path"]
	var row := {"path": path.left(120) if clip else path, "directory": entry["directory"],
		"bytes": entry["bytes"], "compressed_bytes": entry["compressed_bytes"], "method": entry["method"]}
	if clip and path.length() > 120: row["path_truncated"] = true
	return row


static func entry_preview(bytes: PackedByteArray, entry: Dictionary) -> Dictionary:
	var row := archive_row(entry, false)
	if entry["directory"] or entry["method"] != "stored" or entry["bytes"] > MAX_TEXT_BYTES \
			or entry["path"].get_extension().to_lower() not in TEXT_EXTENSIONS:
		row["preview_available"] = false
		return row
	var raw := bytes.slice(entry["offset"], entry["offset"] + entry["bytes"])
	if _crc32(raw) != entry["crc"]:
		return {"error": "The selected ZIP entry failed its checksum."}
	if raw.slice(0, 3) == PackedByteArray([0xef, 0xbb, 0xbf]): raw = raw.slice(3)
	if not Utf8._valid_utf8(raw):
		row["preview_available"] = false
		return row
	var text := raw.get_string_from_utf8().replace("\r\n", "\n").replace("\r", "\n")
	var printable := text.replace("\n", "").replace("\t", "")
	if printable.strip_escapes() != printable:
		row["preview_available"] = false
		return row
	row["preview_available"] = true
	row["text_preview"] = text.left(MAX_EXCERPT)
	row["preview_truncated"] = text.length() > MAX_EXCERPT
	return row


static func _crc32(bytes: PackedByteArray) -> int:
	var crc := 0xffffffff
	for byte in bytes:
		crc ^= byte
		for bit in 8:
			crc = (crc >> 1) ^ (0xedb88320 if crc & 1 else 0)
	return crc ^ 0xffffffff


static func _be16(bytes: PackedByteArray, pos: int) -> int:
	return (int(bytes[pos]) << 8) | bytes[pos + 1]


static func _be32(bytes: PackedByteArray, pos: int) -> int:
	return (_be16(bytes, pos) << 16) | _be16(bytes, pos + 2)


static func _label(value) -> String:
	return value.left(96).strip_escapes().strip_edges() if value is String else ""


static func _number(value, minimum: float, maximum: float) -> bool:
	return typeof(value) in [TYPE_INT, TYPE_FLOAT] and value >= minimum and value <= maximum


static func integer(value, minimum: int, maximum: int) -> bool:
	return _number(value, minimum, maximum) and value == floorf(value)
