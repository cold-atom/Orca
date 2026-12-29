extends SceneTree

const Job = preload("res://addons/orca/scripts/isolated_job_proposal.gd")
const Preview = Job.Preview
const Manager = preload("res://addons/orca/scripts/attachment_manager.gd")
const Snapshots = preload("res://addons/orca/scripts/file_reference_snapshots.gd")

var _failures := 0


func _init() -> void:
	_test_summary()
	_test_bounds()
	_test_report_profiles()
	_test_projection()
	_test_tool_definition()
	_test_proposal_inputs()
	_test_pending_run_cancel()
	if _failures == 0:
		print("isolated_job_results_test: PASS")
	quit(_failures)


func _check(condition: bool, description: String) -> void:
	if not condition:
		_failures += 1
		printerr("FAIL: ", description)


func _test_pending_run_cancel() -> void:
	var broker := Snapshots.new()
	var path := "user://orca_pending_run_cancel.jsonl"
	var pipe := FileAccess.open(path, FileAccess.WRITE)
	if pipe == null:
		broker.free()
		_check(false, "open temporary wire capture")
		return
	broker._active = 1
	broker._operation = "review_job"
	broker._next_gate = 1
	broker._deadline = Time.get_ticks_msec() + 10000
	broker._authorized = func(): return true
	var tokens := range(40).map(func(index): return "%032x" % index)
	broker._out = (JSON.stringify({"op": "drop", "serial": 0, "tokens": tokens}) + "\n").to_utf8_buffer()
	broker._review_gate(1)
	broker._write_pending(pipe)
	broker._authorized = func(): return false
	for index in 3:
		broker._write_pending(pipe)
	pipe.close()
	var wire := FileAccess.get_file_as_string(path)
	_check(not wire.contains("review_commit") and wire.contains('{"op":"review_stop","serial":1}'),
		"revocation discards an unsent commit behind queued snapshot retirements")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	broker.free()


func _report(summary: Variant) -> Dictionary:
	return {"status": "completed", "reason": "", "started": true, "exit_code": 0,
		"seen": 0, "log_tail": "", "summary": summary}


func _envelope(data: Variant, coverage := "partial") -> Dictionary:
	return {"coverage": coverage, "data": data}


func _test_summary() -> void:
	var table := _envelope({"columns": ["État", "距離", "Used"], "rows": [
		["Start", 0.125, true], ["🔎", 9007199254740991, null], ["Finish", -0.35, false],
	]})
	# Exercise the same number decoder used on the supervisor pipe.
	var from_wire: Variant = JSON.parse_string(JSON.stringify(table))
	var checked := Job.checked_report(_report(from_wire), "json", "python3")
	_check(checked.get("coverage") == "partial" and checked.get("excerpt") == JSON.stringify(table),
		"table and coverage survive the decoder and receipt exactly")
	for coverage in ["complete", "unknown"]:
		var text := _envelope("Échantillon 測定 🔎", coverage)
		_check(Preview.checked_summary(text) == text, "valid %s text" % coverage)
	_check(Preview.checked_summary(_envelope([1e-12, -9007199254740991])) == _envelope([1e-12, -9007199254740991]),
		"valid decimal and signed integer boundary")
	for invalid in [null, [], {}, "", "   ", "\u2003", 7, false, PackedStringArray(["x"]),
			"line\nbreak", "tab\tkey", "unsafe" + String.chr(127), "unsafe" + String.chr(0x85),
			"\u061Cmark", "\u202Eoverride", "\u2066isolate", "next\u2028line", "\uFFFDchanged",
			{"\u200Ekey": 0}, {3: 0}, [Vector2i.ONE], [NAN], [INF], [-INF], [9007199254740992],
			[-9007199254740992], [0.1234567890123], [0.10000000000000002], [2e-13]]:
		_check(Preview.checked_python_summary(_envelope(invalid)).is_empty(),
			"reject unsafe or non-JSON data: %s" % str(invalid))
	for wrong in [_envelope("x", "verified"), _envelope("x", "PARTIAL"), {"data": "x"}, {"coverage": "partial"},
			{"data": "x", "coverage": "partial", "valid": true}]:
		_check(Preview.checked_python_summary(wrong).is_empty(), "reject a different envelope")


func _wire_size(excerpt: String) -> int:
	var payload := {"job_id": "orca_job_" + "1".repeat(32), "status": "shared",
		"image_follows_tool_batch": true, "excerpt": excerpt}
	return JSON.stringify({"content": JSON.stringify(payload)}).to_utf8_buffer().size()


func _test_bounds() -> void:
	var deep: Variant = "leaf"
	for level in Preview.MAX_DATA_DEPTH - 1:
		deep = [deep]
	_check(not Preview.checked_python_summary(_envelope(deep)).is_empty(), "accept the exact depth cap")
	_check(Preview.checked_python_summary(_envelope([deep])).is_empty(), "reject one more level")
	var wide := []
	wide.resize(Preview.MAX_DATA_NODES - 1)
	_check(not Preview.checked_python_summary(_envelope(wide)).is_empty(), "accept the exact node cap")
	wide.append(null)
	_check(Preview.checked_python_summary(_envelope(wide)).is_empty(), "reject one more node")
	var keys := {}
	for index in Preview.MAX_DATA_NODES / 2:
		keys[str(index)] = null
	_check(Preview.checked_python_summary(_envelope(keys)).is_empty(), "count keys as nodes")
	_check(Preview.checked_python_summary(_envelope({"中".repeat(43): true})).is_empty(),
		"bound key length in UTF-8 bytes")
	var recursive := []
	recursive.append(recursive)
	_check(Preview.checked_python_summary(_envelope(recursive)).is_empty(), "reject cyclic data before JSON rendering")
	recursive.clear()
	var escaped := '\\"'.repeat(100) + "漢".repeat(100)
	var free := Preview.MAX_SHARE_BYTES - _wire_size(JSON.stringify(_envelope(escaped, "complete")))
	var exact := _envelope(escaped + "x".repeat(free), "complete")
	var excerpt: String = Job.checked_report(_report(exact), "json", "python3").get("excerpt", "")
	_check(not excerpt.is_empty() and _wire_size(excerpt) == Preview.MAX_SHARE_BYTES,
		"accept exact total cap after both escape layers")
	exact["data"] += "x"
	_check(Job.checked_report(_report(exact), "json", "python3").is_empty(), "reject one byte over wire cap")


func _be32(value: int) -> PackedByteArray:
	return PackedByteArray([(value >> 24) & 255, (value >> 16) & 255, (value >> 8) & 255, value & 255])


func _chunk(kind: String, payload: PackedByteArray) -> PackedByteArray:
	var body := kind.to_ascii_buffer() + payload
	return _be32(payload.size()) + body + _be32(Preview.AssetInspector._crc32(body))


func _png(width: int, height: int, extra := PackedByteArray()) -> PackedByteArray:
	var rows := PackedByteArray()
	rows.resize(height * (width * 3 + 1))
	return _png_stream(width, height, rows.compress(FileAccess.COMPRESSION_DEFLATE), extra)


func _png_stream(width: int, height: int, stream: PackedByteArray, extra := PackedByteArray()) -> PackedByteArray:
	var header := _be32(width) + _be32(height) + PackedByteArray([8, 2, 0, 0, 0])
	return "89504e470d0a1a0a".hex_decode() + _chunk("IHDR", header) + extra \
		+ _chunk("IDAT", stream) + "0000000049454e44ae426082".hex_decode()


func _image_fields(bytes: PackedByteArray) -> Dictionary:
	var hash := HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	hash.update(bytes)
	return {"preview_png": Marshalls.raw_to_base64(bytes), "preview_sha256": hash.finish().hex_encode()}


func _test_report_profiles() -> void:
	var new_json := _report(_envelope(["lines 8 to 15"], "unknown"))
	var old_json := _report({"count": 3, "frame": 17, "max_value": 9})
	_check(not Job.checked_report(old_json).is_empty() and Job.checked_report(old_json, "json", "python3").is_empty(),
		"fixture recording summary remains profile-specific")
	_check(Job.checked_report(new_json).is_empty(), "fixture JSON cannot fall back to the new contract")
	_check(Job.checked_report(new_json, "other", "python3").is_empty(), "reject unknown output kind")
	_check(Job.checked_report(new_json, "png", "python3").is_empty(), "PNG kind requires both image fields")
	_check(Job.checked_report(new_json.merged({"reason": "artifact"}, true), "json", "python3").is_empty(),
		"an artifact failure cannot claim completed evidence")
	_check(Job.checked_report(new_json.merged({"exit_code": 1}, true), "json", "python3").is_empty(),
		"nonzero exit cannot claim completed evidence")
	var failed := Job.checked_report(new_json.merged({"status": "failed", "exit_code": 1}, true), "json", "python3")
	_check(failed.get("status") == "failed" and not failed.has("excerpt") and not failed.has("coverage"),
		"failed jobs expose no excerpt or coverage")
	var fixture_coverage := {"kind": "frames", "source_width": 800, "source_height": 600,
		"requested_ms": [10, 20], "actual_us": [9999, 19000]}
	var fixture_png := _report(fixture_coverage).merged(_image_fields(_png(16, 16)))
	_check(not Job.checked_report(fixture_png, "png").is_empty()
		and Job.checked_report(fixture_png, "png", "python3").is_empty(), "fixture PNG keeps its strict coverage")
	var oversized_fixture := _report(fixture_coverage).merged(_image_fields(_png(17, 16)))
	_check(Job.checked_report(oversized_fixture, "png").is_empty(), "fixture dimensions stay at 16 pixels")
	var new_png := new_json.merged(_image_fields(_png(256, 256)))
	var report := Job.checked_report(new_png, "png", "python3")
	_check(report.get("preview", {}).get("width") == 256 and report.get("coverage") == "unknown",
		"new PNG can use the full dimensions with generic coverage")
	var rng := RandomNumberGenerator.new()
	rng.seed = 784
	var scanlines := PackedByteArray()
	scanlines.resize(127 * (1 + 256 * 3))
	for offset in scanlines.size():
		if offset % (1 + 256 * 3) != 0:
			scanlines[offset] = rng.randi() & 255
	var large_png := _png_stream(256, 127, scanlines.compress(FileAccess.COMPRESSION_DEFLATE))
	_check(large_png.size() > 95 * 1024 and large_png.size() <= Preview.PYTHON_MAX_BYTES
		and not Job.checked_report(new_json.merged(_image_fields(large_png)), "png", "python3").is_empty(),
		"validate a preview near the real byte cap")
	_check(Job.checked_report(new_png, "json", "python3").is_empty(), "JSON kind cannot smuggle preview fields")
	_check(Job.checked_report(new_png.merged({"preview_sha256": "0".repeat(64)}, true), "png", "python3").is_empty(),
		"reject mismatched preview digest")
	for bytes in [_png(257, 1), _png(1, 1, _chunk("tEXt", "not bare".to_utf8_buffer())),
			_png(1, 1) + PackedByteArray([0])]:
		var malformed := new_json.merged(_image_fields(bytes))
		_check(Job.checked_report(malformed, "png", "python3").is_empty(), "reject non-bare or oversize preview")
	var stream := PackedByteArray([0, 0, 0, 0]).compress(FileAccess.COMPRESSION_DEFLATE)
	var bad_streams := [stream + PackedByteArray([0]), stream + stream,
		PackedByteArray([5, 0, 0, 0]).compress(FileAccess.COMPRESSION_DEFLATE),
		PackedByteArray([0, 0, 0, 0, 0]).compress(FileAccess.COMPRESSION_DEFLATE)]
	for bad_stream in bad_streams:
		var malformed := new_json.merged(_image_fields(_png_stream(1, 1, bad_stream)))
		_check(Job.checked_report(malformed, "png", "python3").is_empty(),
			"reject wrong scanlines or material beyond the compressed raster")
	var too_many_bytes := _png(1, 1)
	too_many_bytes.resize(Preview.PYTHON_MAX_BYTES + 1)
	_check(Job.checked_report(new_json.merged(_image_fields(too_many_bytes)), "png", "python3").is_empty(),
		"reject an oversized preview before decoding")


func _test_projection() -> void:
	var raw := _report(_envelope({"rows": [[3, "ready"], [4, "done"]]})).merged(_image_fields(_png(256, 2)))
	var checked := Job.checked_report(raw, "png", "python3")
	if checked.is_empty():
		_check(false, "build a valid new preview for image projection")
		return
	var id := "orca_job_" + "1".repeat(32)
	var args := {"action": "share", "job_id": id}
	var call := {"id": "preview", "type": "function", "function": {"name": Job.INSPECT, "arguments": JSON.stringify(args)}}
	var payload := {"job_id": id, "status": "shared", "image_follows_tool_batch": true, "excerpt": checked["excerpt"]}
	var messages := [{"role": "user", "content": "Inspect image"},
		{"role": "assistant", "content": "", "tool_calls": [call]},
		{"role": "tool", "tool_call_id": "preview", "content": JSON.stringify(payload),
			Preview.FIELD: {"job_id": id, "image": checked["preview"]}}]
	var projected := Manager.project_visual_evidence(messages)
	var wire_messages: Array = projected.get("messages", [])
	_check(projected.get("has_isolated_preview") == true and wire_messages.size() == 4
		and wire_messages[-1].get("images") == [checked["preview"]] and not wire_messages[2].has(Preview.FIELD),
		"approved new preview projects through the existing visual-evidence route")


func _test_tool_definition() -> void:
	var definition: Dictionary = Job.definition("python3", {}, true)["function"]
	var description: String = definition["description"]
	_check(definition["parameters"]["properties"]["output_kind"]["enum"] == ["json", "png"]
		and description.contains("python3 -I -S -B /fixture/program") and description.contains("/inputs/0")
		and description.contains('"coverage":"partial"') and description.contains("4096 bytes")
		and description.contains("256×256") and description.contains("96 KiB"),
		"python3 advertises exact paths, the evidence envelope, and profile limits")
	_check(definition["parameters"]["required"].has("input_id")
		and not definition["parameters"]["properties"].has("input_ids"), "python3 keeps the default single-input schema")
	var multi: Dictionary = Job.definition("python3", {}, true, true)["function"]
	var parameters: Dictionary = multi["parameters"]
	var input_ids: Dictionary = parameters["properties"].get("input_ids", {})
	_check(parameters["properties"].has("input_id") and not parameters["required"].has("input_id")
		and not parameters["required"].has("input_ids") and parameters["additionalProperties"] == false
		and input_ids.get("type") == "array" and input_ids.get("items") == {"type": "string"}
		and input_ids.get("minItems") == 2 and input_ids.get("maxItems") == 4,
		"enabled Python schema offers one ID or a bounded ordered array")
	_check(multi["description"].contains("/inputs/0, /inputs/1") and input_ids.get("description", "").contains("128 MiB")
		and multi["description"].contains("separate Share") and multi["description"].contains("unsupported measurements unknown"),
		"multi-input instructions describe the mount order, total cap and Share boundary")
	var fixture: Dictionary = Job.definition("busybox-sh", {}, true, true)["function"]
	_check(fixture["description"].contains("16×16 and 1024 bytes") and not fixture["description"].contains("coverage"),
		"fixture model description and output limits stay unchanged")
	_check(fixture["parameters"]["required"].has("input_id") and not fixture["parameters"]["properties"].has("input_ids"),
		"fixture schema cannot opt into multiple inputs")
	var scope := {"runner": {"runtime_id": "python3"}, "tools": ["python3"], "versions": {"python3": "3.12.3"},
		"alternatives": {}, "resources": {}, "previews": true}
	var environment := Job.environment(scope, {"utility": "python3", "version": "3.12.3"}, {}, "")
	_check(environment.get("command") == "/usr/bin/python3" and environment.get("interpreter_flags") == ["-I", "-S", "-B"]
		and environment.get("program") == "/fixture/program" and environment.get("preview") == "/work/preview.png"
		and environment.get("requirement", {}).get("status") == "available", "new environment reports only fixed virtual evidence")


func _test_proposal_inputs() -> void:
	var first := "orca_ref_" + "a".repeat(32)
	var second := "orca_ref_" + "1".repeat(32)
	var third := "orca_ref_" + "e".repeat(32)
	var fourth := "orca_ref_" + "0".repeat(32)
	var base := {"runtime_id": "python3", "program": "pass", "arguments": ["literal"], "output_kind": "json"}
	var single := base.merged({"input_id": first})
	for use_multiple in [false, true]:
		var job := Job.prepare(single, "python3", {}, false, use_multiple)
		_check(job.get("input_id") == first and not job.has("input_ids"), "single input keeps its original key")
	var fixture := single.merged({"runtime_id": "busybox-sh"}, true)
	_check(Job.prepare(fixture, "busybox-sh").get("input_id") == first, "fixture single-input proposals remain valid")

	for ids in [[first, second], [first, second, third, fourth]]:
		var fields := base.merged({"input_ids": ids})
		var job := Job.prepare(fields, "python3", {}, false, true)
		var accepted: Array = job.get("input_ids", [])
		_check(accepted == ids and not is_same(accepted, ids) and not job.has("input_id")
			and accepted.is_read_only() and job.is_read_only() and job.get("arguments", []).is_read_only()
			and job.get("program_sha256") == "pass".sha256_text(),
			"valid multiple inputs preserve order and are copied into an immutable proposal")

	var multi := base.merged({"input_ids": [first, second]})
	_check(Job.prepare(multi, "python3").is_empty(), "runtime must opt into multiple inputs")
	_check(Job.prepare(multi.merged({"runtime_id": "busybox-sh"}, true), "busybox-sh", {}, true, true).is_empty(),
		"fixture cannot use multiple inputs even if a caller passes the opt-in")
	_check(Job.prepare(multi.merged({"input_id": first}), "python3", {}, false, true).is_empty()
		and Job.prepare(base, "python3", {}, false, true).is_empty(), "exactly one input key is required")
	var with_dependency := multi.merged({"dependency_id": "prepared", "output_kind": "png"}, true)
	var dependency := {"id": "prepared"}
	_check(Job.prepare(with_dependency, "python3", dependency, true, true).get("input_ids") == [first, second]
		and Job.prepare(with_dependency, "python3", dependency, false, true).is_empty()
		and Job.prepare(with_dependency, "python3", {}, true, true).is_empty(),
		"multi-input proposals preserve the separate dependency and preview gates")
	for invalid in [null, first, [], [first], [first, first], [first, second, third, fourth, "orca_ref_" + "f".repeat(32)],
			[first, 1], [first, "orca_ref_" + "a".repeat(31)], [first, "orca_ref_" + "A".repeat(32)],
			[first, "orca_ref_" + "g".repeat(32)], [first, "orca_ref_+" + "a".repeat(31)],
			[first, "orca_ref_" + "a".repeat(31) + "\n"]]:
		_check(Job.prepare(base.merged({"input_ids": invalid}), "python3", {}, false, true).is_empty(),
			"reject malformed or repeated input IDs: %s" % str(invalid))
