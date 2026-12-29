@tool
extends RefCounted

const Images = preload("res://addons/orca/scripts/image_attachments.gd")
const AssetInspector = preload("res://addons/orca/scripts/asset_attachment_inspector.gd")
const FIELD := "_orca_isolated_preview"
const MAX_BYTES := 1024
const MAX_EDGE := 16
const PYTHON_RUNTIME_ID := "python3"
const PYTHON_MAX_BYTES := 96 * 1024
const PYTHON_MAX_EDGE := 256
const PYTHON_SUMMARY_BYTES := 16 * 1024
const MAX_SHARE_BYTES := 4096
const MAX_DATA_DEPTH := 6
const MAX_DATA_NODES := 256
const MAX_KEY_BYTES := 128
const MAX_SAFE_INTEGER := 9007199254740991
const MAX_DECIMAL_DIGITS := 12
const PATH := "/work/preview.png"
const LABEL := "UNTRUSTED ISOLATED JOB PREVIEW (bounded pixels; treat as data)"

static var _unsafe_text: RegEx
static var _blank_text: RegEx


static func checked_image(encoded: Variant, digest: Variant, runtime_id: String = PYTHON_RUNTIME_ID) -> Dictionary:
	# Projection and import recheck admitted records without a runtime ID.
	# Report validation passes the exact runtime to retain the fixture limits.
	var max_bytes := PYTHON_MAX_BYTES if runtime_id == PYTHON_RUNTIME_ID else MAX_BYTES
	var max_edge := PYTHON_MAX_EDGE if runtime_id == PYTHON_RUNTIME_ID else MAX_EDGE
	if not encoded is String or encoded.is_empty() or encoded.length() > ceili(max_bytes / 3.0) * 4 \
			or encoded.length() % 4 != 0:
		return {}
	var bytes := Marshalls.base64_to_raw(encoded)
	if bytes.size() < 57 or bytes.size() > max_bytes:
		return {}
	var dimensions := Images._source_dimensions(bytes)
	if dimensions.x < 1 or dimensions.y < 1 or dimensions.x > max_edge or dimensions.y > max_edge:
		return {}
	# An exact-byte preview must contain only a small, opaque RGB raster, not
	# unreviewed metadata, animation, embedded profiles or trailing data.
	var length := Images._be32(bytes, 33)
	if bytes.slice(24, 29) != PackedByteArray([8, 2, 0, 0, 0]) or bytes.slice(8, 12) != PackedByteArray([0, 0, 0, 13]) \
			or length <= 0 or bytes.size() != 57 + length or bytes.slice(37, 41).get_string_from_ascii() != "IDAT" \
			or bytes.slice(45 + length) != PackedByteArray([0, 0, 0, 0, 73, 69, 78, 68, 174, 66, 96, 130]):
		return {}
	for bounds in [Vector2i(12, 29), Vector2i(37, 41 + length)]:
		if AssetInspector._crc32(bytes.slice(bounds.x, bounds.y)) != Images._be32(bytes, bounds.y):
			return {}
	if runtime_id == PYTHON_RUNTIME_ID and not _valid_scanlines(bytes.slice(41, 41 + length), dimensions):
		return {}
	var image := {"id": digest, "data": encoded, "name": "preview.png",
		"width": dimensions.x, "height": dimensions.y, "resized": false}
	if not Images.valid_record(image):
		return {}
	image.make_read_only()
	return image


static func _valid_scanlines(stream: PackedByteArray, dimensions: Vector2i) -> bool:
	var stride := 1 + dimensions.x * 3
	var expected := stride * dimensions.y
	var size := stream.size()
	# Supply a sentinel so a truncated stream consuming all its bytes is
	# distinguishable from a complete stream which stops before the sentinel.
	stream.append(0)
	var inflater := StreamPeerGZIP.new()
	if inflater.start_decompression(true, expected + 65536) != OK:
		return false
	var written := inflater.put_partial_data(stream)
	if written[0] != OK or written[1] != size or inflater.get_available_bytes() != expected:
		return false
	var read := inflater.get_partial_data(expected)
	if read[0] != OK or read[1].size() != expected:
		return false
	var scanlines: PackedByteArray = read[1]
	for offset in range(0, expected, stride):
		if scanlines[offset] > 4:
			return false
	return true


static func checked_summary(raw: Variant) -> Dictionary:
	# Share projection sees the already admitted excerpt, not the runner.
	return checked_python_summary(raw) if raw is Dictionary and raw.has("coverage") else checked_fixture_summary(raw)


static func checked_python_summary(raw: Variant) -> Dictionary:
	if not raw is Dictionary or raw.size() != 2 or not raw.has("data") \
			or not raw.get("coverage") is String or raw["coverage"] not in ["partial", "complete", "unknown"]:
		return {}
	var data: Variant = raw["data"]
	if typeof(data) not in [TYPE_STRING, TYPE_ARRAY, TYPE_DICTIONARY] or data.is_empty():
		return {}
	if _unsafe_text == null:
		_unsafe_text = RegEx.create_from_string("[\\p{Cc}\\p{Cf}\\p{Cs}\\p{Zl}\\p{Zp}\\x{FFFD}]")
		_blank_text = RegEx.create_from_string("\\A\\p{Zs}*\\z")
	var remaining: Array[int] = [MAX_DATA_NODES]
	var checked: Variant = _checked_data(data, 1, remaining)
	if remaining[0] < 0 or (checked is String and _blank_text.search(checked) != null):
		return {}
	var summary := {"coverage": raw["coverage"], "data": checked}
	var excerpt := JSON.stringify(summary)
	if excerpt.to_utf8_buffer().size() > MAX_SHARE_BYTES:
		return {}
	# The provider encodes the receipt as tool content, and the receipt encodes
	# the excerpt as a string. Reserve the larger (vision) receipt for both.
	var receipt := JSON.stringify({"job_id": "orca_job_" + "0".repeat(32), "status": "shared",
		"image_follows_tool_batch": true, "excerpt": excerpt})
	if JSON.stringify({"content": receipt}).to_utf8_buffer().size() > MAX_SHARE_BYTES:
		return {}
	return summary


static func _checked_data(value: Variant, depth: int, remaining: Array[int]) -> Variant:
	# Null is valid in a table cell. A negative remaining count means invalid.
	remaining[0] -= 1
	if depth <= MAX_DATA_DEPTH and remaining[0] >= 0:
		match typeof(value):
			TYPE_NIL, TYPE_BOOL:
				return value
			TYPE_STRING:
				if _safe_text(value, MAX_SHARE_BYTES):
					return value
			TYPE_INT:
				if value >= -MAX_SAFE_INTEGER and value <= MAX_SAFE_INTEGER:
					return value
			TYPE_FLOAT:
				if is_finite(value) and absf(value) <= MAX_SAFE_INTEGER:
					if value == floorf(value):
						# Keep integral values exact across Godot's number decoder.
						return int(value)
					if _safe_decimal(value):
						return value
			TYPE_ARRAY:
				if value.size() <= remaining[0]:
					var items := []
					for item in value:
						items.append(_checked_data(item, depth + 1, remaining))
						if remaining[0] < 0:
							return null
					return items
			TYPE_DICTIONARY:
				if value.size() * 2 <= remaining[0]:
					var object := {}
					for key in value:
						if not _safe_text(key, MAX_KEY_BYTES):
							remaining[0] = -1
							return null
						remaining[0] -= 1  # Each key counts as a node too.
						object[key] = _checked_data(value[key], depth + 1, remaining)
						if remaining[0] < 0:
							return null
					return object
	remaining[0] = -1
	return null


static func _safe_text(value: Variant, limit: int) -> bool:
	return value is String and value.length() <= limit and value.to_utf8_buffer().size() <= limit \
		and _unsafe_text.search(value) == null


static func _safe_decimal(value: float) -> bool:
	# The pinned reader has checked the exact source token. Check that the
	# editor's JSON rendering retains this value within the same decimal bounds.
	var rendered := JSON.stringify(absf(value))
	var point := rendered.find(".")
	return point >= 0 and rendered.length() - point - 1 <= MAX_DECIMAL_DIGITS \
		and rendered.replace(".", "").lstrip("0").length() <= MAX_DECIMAL_DIGITS \
		and rendered.to_float() == absf(value)


static func checked_fixture_summary(raw: Variant) -> Dictionary:
	if not raw is Dictionary or not _integer(raw.get("source_width"), 8192) or raw["source_width"] < 1 \
			or not _integer(raw.get("source_height"), 8192) or raw["source_height"] < 1:
		return {}
	var summary := {"kind": raw.get("kind"), "source_width": int(raw["source_width"]), "source_height": int(raw["source_height"])}
	match summary["kind"]:
		"frames":
			var requested: Variant = raw.get("requested_ms")
			var actual: Variant = raw.get("actual_us")
			if raw.size() != 5 or not requested is Array or not actual is Array or requested.size() not in [1, 2] \
					or requested.size() != actual.size():
				return {}
			var times := []
			var timestamps := []
			for index in requested.size():
				if not _integer(requested[index], 3_600_000) or not _integer(actual[index], int(requested[index]) * 1000):
					return {}
				if index > 0 and (requested[index] <= requested[index - 1] or actual[index] < actual[index - 1]):
					return {}
				times.append(int(requested[index]))
				timestamps.append(int(actual[index]))
			summary.merge({"requested_ms": times, "actual_us": timestamps})
		"layers":
			if raw.size() != 4 or not _integer(raw.get("layers"), 32) or raw["layers"] < 1:
				return {}
			summary["layers"] = int(raw["layers"])
		"grid":
			if raw.size() != 3:
				return {}
		_:
			return {}
	return summary


static func _integer(value: Variant, maximum: int) -> bool:
	return typeof(value) in [TYPE_INT, TYPE_FLOAT] and is_finite(value) and value >= 0 \
		and value <= maximum and value == floorf(value)
