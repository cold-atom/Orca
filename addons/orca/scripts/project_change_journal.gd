@tool
extends RefCounted

## Saved source evidence for automatic project edits. No proposals, live objects,
## execution trust or permission are restored from these records.
const Diff = preload("res://addons/orca/scripts/diff_utils.gd")
const MAX_RECORDS := 64
const MAX_SOURCE_BYTES := 2 * 1024 * 1024
const MAX_SOURCE_LINES := 64000
const MAX_JOURNAL_BYTES := 8 * 1024 * 1024
const TEXT_EXTENSIONS := ["tscn", "md", "txt", "json", "cfg", "csv", "gdshader", "gdshaderinc", "shader"]
const TOOL_KINDS := {"file_patch": "apply_patch", "scene": "propose_scene_changes", "input_map": "propose_input_map_changes", "main_scene": "propose_main_scene_change", "project_settings": "propose_project_settings_changes"}
const STATES := ["prepared", "applied", "applied_recovery", "failed", "apply_recovery_required", "reverting", "reverted", "reverted_recovery", "revert_failed", "revert_recovery_required"]
const FIELDS := ["version", "id", "kind", "filepath", "old_content", "new_content", "old_hash", "new_hash", "observed_hash", "existed", "status", "sync_paths", "additions", "deletions"]


static func can_auto_apply(proposal: Dictionary) -> bool:
	var kind := str(proposal.get("kind", ""))
	if proposal.get("scene_validation") in ["live_sprite_texture", "live_sprite_addition"]: return false
	if not TOOL_KINDS.has(kind) or not path_error(str(proposal.get("filepath", ""))).is_empty(): return false
	if proposal.get("tool_name") != TOOL_KINDS[kind] and not (kind == "scene" and proposal.get("tool_name") == "propose_sprite_texture_change"): return false
	var path: String = proposal["filepath"]
	if kind in ["input_map", "main_scene", "project_settings"]:
		if path != "res://project.godot": return false
	elif kind == "scene":
		if path.get_extension() != "tscn": return false
	else:
		if path == "res://project.godot" or path.get_extension() not in TEXT_EXTENSIONS: return false
	for field in ["old_content", "new_content"]:
		if field == "new_content" and proposal.get("approval_stage") == "script_trust": continue
		if typeof(proposal.get(field)) != TYPE_STRING or not _bounded_source(proposal[field]): return false
	if kind == "scene" and proposal.has("script_content"):
		var source = proposal.get("script_content")
		if typeof(source) != TYPE_STRING or source.to_utf8_buffer().size() > 256 * 1024: return false
		var tool := RegEx.new()
		tool.compile("(?m)^\\s*@tool\\b")
		if tool.search(source) != null: return false
		var base := RegEx.new()
		base.compile("(?m)^\\s*extends\\s+([A-Za-z_][A-Za-z_0-9]*)\\s*(?:#.*)?$")
		var matched := base.search(source)
		if matched == null: return false
		var native_base := matched.get_string(1)
		if not ClassDB.class_exists(native_base) or ClassDB.class_get_api_type(native_base) != ClassDB.API_CORE or (native_base != "Node" and not ClassDB.is_parent_class(native_base, "Node")): return false
	return true


static func prepare(proposal: Dictionary, editor_save: bool = false) -> Dictionary:
	if not can_auto_apply(proposal) or proposal.get("approval_stage") in ["script_trust", "instance_trust"]: return {}
	if proposal.get("application_strategy") == "editor_current" and not editor_save: return {}
	var diff: Dictionary = proposal.get("diff", {})
	if diff.is_empty(): diff = Diff.create_diff(proposal["old_content"], proposal["new_content"])
	var record := {"version": 1, "id": "project_change_" + Crypto.new().generate_random_bytes(16).hex_encode(), "kind": "editor_save" if editor_save else proposal["kind"], "filepath": proposal["filepath"], "old_content": proposal["old_content"], "new_content": proposal["new_content"], "old_hash": proposal["old_hash"], "new_hash": proposal["new_hash"], "observed_hash": "", "existed": proposal["existed"], "status": "prepared", "sync_paths": [], "additions": diff.get("additions", 0), "deletions": diff.get("deletions", 0)}
	match str(proposal["kind"]):
		"input_map": record["sync_paths"] = proposal.get("action_names", []).duplicate()
		"project_settings": record["sync_paths"] = proposal.get("setting_paths", []).duplicate()
		"main_scene": record["sync_paths"] = ["application/run/main_scene"]
	return record if validate_record(record).is_empty() else {}


static func validate_record(raw) -> String:
	if typeof(raw) != TYPE_DICTIONARY or raw.size() != FIELDS.size(): return "Invalid project-edit checkpoint fields."
	for field in FIELDS:
		if not raw.has(field): return "Missing project-edit checkpoint field."
	if not _integer(raw["version"], 1, 1) or typeof(raw["existed"]) != TYPE_BOOL or typeof(raw["id"]) != TYPE_STRING or not valid_id(raw["id"]): return "Invalid project-edit checkpoint identity."
	if typeof(raw["kind"]) != TYPE_STRING or (raw["kind"] not in TOOL_KINDS and raw["kind"] != "editor_save"): return "Invalid project-edit checkpoint kind."
	if typeof(raw["status"]) != TYPE_STRING or raw["status"] not in STATES: return "Invalid project-edit checkpoint state."
	for field in ["filepath", "old_content", "new_content", "old_hash", "new_hash", "observed_hash"]:
		if typeof(raw[field]) != TYPE_STRING: return "Invalid project-edit checkpoint content type."
	if not _lexical_path(raw["filepath"]): return "Invalid project-edit checkpoint path."
	var kind: String = raw["kind"]
	if kind in ["scene", "editor_save"] and raw["filepath"].get_extension() != "tscn": return "Scene checkpoints require saved text scenes."
	if kind in ["input_map", "main_scene", "project_settings"] and raw["filepath"] != "res://project.godot": return "Configuration checkpoints require project.godot."
	if kind == "file_patch" and (raw["filepath"] == "res://project.godot" or raw["filepath"].get_extension() not in TEXT_EXTENSIONS): return "Unsupported automatic text checkpoint."
	for field in ["old_content", "new_content"]:
		if not _bounded_source(raw[field]): return "Project-edit checkpoint source exceeds its bounds."
	if raw["old_content"].sha256_text() != raw["old_hash"] or raw["new_content"].sha256_text() != raw["new_hash"] or (not raw["existed"] and not raw["old_content"].is_empty()): return "Project-edit checkpoint hashes do not match its source."
	if not raw["observed_hash"].is_empty() and (kind != "editor_save" or not _hash(raw["observed_hash"])): return "Invalid native-save checkpoint evidence."
	if typeof(raw["sync_paths"]) != TYPE_ARRAY or raw["sync_paths"].size() > 16: return "Invalid configuration checkpoint paths."
	var seen := {}
	for path in raw["sync_paths"]:
		if typeof(path) != TYPE_STRING or path.length() > 128 or seen.has(path): return "Invalid configuration checkpoint path."
		seen[path] = true
		if kind == "input_map":
			if not preload("res://addons/orca/scripts/input_map_proposal.gd")._valid_action_name(path): return "Invalid checkpoint Input Map action."
		elif kind == "project_settings":
			if path not in preload("res://addons/orca/scripts/project_settings_proposal.gd").SETTING_SPECS: return "Unsupported checkpoint ProjectSettings path."
		elif kind != "main_scene" or path != "application/run/main_scene": return "Unexpected checkpoint synchronization path."
	if kind in ["input_map", "main_scene", "project_settings"] and raw["sync_paths"].is_empty(): return "Configuration checkpoint paths are missing."
	for field in ["additions", "deletions"]:
		if not _integer(raw[field], 0, MAX_SOURCE_LINES * 2 + 2): return "Invalid checkpoint line counts."
	return ""


static func validate_records(raw) -> String:
	if typeof(raw) != TYPE_ARRAY or raw.size() > MAX_RECORDS: return "Project-edit recovery is limited to 64 checkpoints per conversation. Start a new session."
	var ids := {}
	var bytes := 0
	for record in raw:
		var error := validate_record(record)
		if not error.is_empty(): return error
		if ids.has(record["id"]): return "Duplicate project-edit checkpoint identity."
		ids[record["id"]] = true
		bytes += record["old_content"].to_utf8_buffer().size() + record["new_content"].to_utf8_buffer().size()
		if bytes > MAX_JOURNAL_BYTES: return "Project-edit recovery has reached its 8 MiB limit. Start a new session."
	if JSON.stringify(raw, "  ").to_utf8_buffer().size() > MAX_JOURNAL_BYTES: return "Project-edit recovery has reached its 8 MiB limit. Start a new session."
	return ""


static func immutable_matches(previous: Dictionary, incoming: Dictionary) -> bool:
	for field in FIELDS:
		if field in ["status", "observed_hash"]: continue
		if previous.get(field) != incoming.get(field): return false
	if previous["observed_hash"] == incoming["observed_hash"]: return true
	return previous["kind"] == "editor_save" and previous["status"] == "prepared" and previous["observed_hash"].is_empty() and incoming["status"] in ["applied", "applied_recovery"] and _hash(incoming["observed_hash"])


static func inspect_current(record: Dictionary) -> Dictionary:
	var error := validate_record(record)
	if error.is_empty(): error = path_error(record["filepath"])
	if not error.is_empty(): return {"state": "conflict", "error": error}
	if not FileAccess.file_exists(record["filepath"]): return {"state": "original" if not record["existed"] else "conflict", "error": "The checkpoint file is missing."}
	var file := FileAccess.open(record["filepath"], FileAccess.READ)
	if file == null or file.get_length() > MAX_SOURCE_BYTES: return {"state": "conflict", "error": "The current file is unavailable or exceeds the checkpoint read bound."}
	var bytes := file.get_buffer(file.get_length())
	file.close()
	if bytes == record["old_content"].to_utf8_buffer() and record["existed"]: return {"state": "original"}
	var content := bytes.get_string_from_utf8()
	if content.to_utf8_buffer() != bytes: return {"state": "conflict", "error": "The current file is not valid UTF-8."}
	var expected: String = record["observed_hash"] if not record["observed_hash"].is_empty() else record["new_hash"]
	if content.sha256_text() == expected: return {"state": "applied", "content": content}
	return {"state": "conflict", "error": "The file differs from the retained versions. Newer work has been preserved."}


static func proposal_for_recovery(record: Dictionary) -> Dictionary:
	if not validate_record(record).is_empty(): return {}
	var proposal := record.duplicate(true)
	var current := inspect_current(record)
	if current.get("state") == "applied":
		proposal["new_content"] = current["content"]
		proposal["new_hash"] = str(current["content"]).sha256_text()
	proposal["kind"] = "file_patch"
	proposal["tool_name"] = "apply_patch"
	proposal["_checkpoint_id"] = record["id"]
	proposal["_project_checkpoint"] = true
	proposal["_auto_apply"] = true
	proposal["_lazy_diff"] = true
	proposal["diff"] = {"additions": int(record["additions"]), "deletions": int(record["deletions"])}
	proposal["validation"] = {"message": "Saved automatic project-edit checkpoint"}
	proposal["exact_applied_state"] = current.get("state") == "applied" and record["status"] in ["applied", "applied_recovery", "revert_failed"]
	if record["status"] in ["prepared", "reverting", "apply_recovery_required", "revert_recovery_required"]: proposal["status"] = "interrupted"
	return proposal


static func path_error(path: String) -> String:
	if not _lexical_path(path): return "Automatic edits require a canonical unprotected project path."
	var root := ProjectSettings.globalize_path("res://").simplify_path()
	var current := root
	for component in path.trim_prefix("res://").split("/", false):
		var parent := DirAccess.open(current)
		if parent != null and parent.is_link(component): return "Automatic edits cannot traverse symbolic links."
		current = current.path_join(component)
	return ""


static func _lexical_path(path: String) -> bool:
	if path.length() > 512 or not path.begins_with("res://") or path == "res://" or path.begins_with("res://addons/") or path.begins_with("res://.godot/") or path.begins_with("res://.orca-update/"): return false
	var root := ProjectSettings.globalize_path("res://").simplify_path()
	var absolute := ProjectSettings.globalize_path(path).simplify_path()
	return absolute.begins_with(root + "/") and ProjectSettings.localize_path(absolute) == path


static func valid_id(id: String) -> bool:
	return id.begins_with("project_change_") and id.length() == 47 and _hex(id.trim_prefix("project_change_"))


static func _bounded_source(source: String) -> bool:
	if source.length() > MAX_SOURCE_BYTES: return false
	var bytes := source.to_utf8_buffer()
	return bytes.size() <= MAX_SOURCE_BYTES and not bytes.has(0) and source.count("\n") <= MAX_SOURCE_LINES


static func _hash(value: String) -> bool: return value.length() == 64 and _hex(value)


static func _hex(value: String) -> bool:
	for character in value:
		if character not in "0123456789abcdef": return false
	return not value.is_empty()


static func _integer(value, minimum: int, maximum: int) -> bool:
	return typeof(value) in [TYPE_INT, TYPE_FLOAT] and is_finite(float(value)) and float(value) == floorf(float(value)) and float(value) >= minimum and float(value) <= maximum
