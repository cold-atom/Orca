@tool
extends RefCounted

## Exact public metadata schema. Construct fresh records; never redact arbitrary dictionaries.
const VERSION := 1
const MAX_BYTES := 4096
const MAX_COUNTER := 10000
const DAY_SECONDS := 86400
const COUNTERS := [
	"accepted_turns", "plan_turns", "work_turns", "cloud_turns", "byok_turns",
	"local_turns", "custom_turns", "unknown_turns", "completed_turns", "finalized_turns",
	"failed_turns", "cancelled_turns", "first_success", "review_script_edits",
	"auto_script_edits", "review_scene_edits", "auto_scene_edits", "review_settings_edits",
	"auto_settings_edits", "recovery_actions", "failed_edit_operations", "blender_workspace_operations",
	"blender_live_operations", "error_configuration", "error_connection", "error_timeout",
	"error_response", "error_context", "error_internal", "error_unknown",
]
const PLATFORMS := ["linux", "windows", "macos", "other"]


static func integer(value: Variant, maximum: int) -> bool:
	return typeof(value) in [TYPE_INT, TYPE_FLOAT] and is_finite(float(value)) and value >= 0 and value <= maximum and value == floorf(float(value))


static func uuid() -> String:
	var bytes := Crypto.new().generate_random_bytes(16)
	if bytes.size() != 16: return ""
	bytes[6] = (bytes[6] & 15) | 64
	bytes[8] = (bytes[8] & 63) | 128
	var text := bytes.hex_encode()
	return "%s-%s-%s-%s-%s" % [text.substr(0, 8), text.substr(8, 4), text.substr(12, 4), text.substr(16, 4), text.substr(20, 12)]


static func valid_uuid(value: Variant) -> bool:
	if typeof(value) != TYPE_STRING or value.length() != 36 or value != value.to_lower(): return false
	var parts: PackedStringArray = value.split("-")
	if parts.size() != 5 or [parts[0].length(), parts[1].length(), parts[2].length(), parts[3].length(), parts[4].length()] != [8, 4, 4, 4, 12]: return false
	return "".join(parts).is_valid_hex_number(false) and value[14] == "4" and value[19] in ["8", "9", "a", "b"]


static func version(value: Variant) -> bool:
	if typeof(value) != TYPE_STRING: return false
	var parts: PackedStringArray = value.split(".")
	if parts.size() != 3: return false
	for part in parts:
		if part.is_empty() or part.length() > 3: return false
		for character in part:
			if character not in "0123456789": return false
	return true


static func day_number(value: Variant) -> int:
	if typeof(value) != TYPE_STRING or value.length() != 10 or value[4] != "-" or value[7] != "-": return -1
	for index in [0, 1, 2, 3, 5, 6, 8, 9]:
		if value[index] not in "0123456789": return -1
	var year := int(value.substr(0, 4))
	var month := int(value.substr(5, 2))
	var day := int(value.substr(8, 2))
	if year < 1970 or year > 2100 or month < 1 or month > 12: return -1
	var days := [31, 29 if year % 4 == 0 and (year % 100 != 0 or year % 400 == 0) else 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
	if day < 1 or day > days[month - 1]: return -1
	var stamp := Time.get_unix_time_from_datetime_string(value + "T00:00:00")
	if stamp <= 0 or Time.get_date_string_from_unix_time(stamp) != value: return -1
	return int(stamp / DAY_SECONDS)


static func create(identity: String, day: int, orca_version: String, godot_version: String, platform: String) -> Dictionary:
	var counters := {}
	for key in COUNTERS: counters[key] = 0
	return {"schema_version": VERSION, "installation_id": identity,
		"day": Time.get_date_string_from_unix_time(day * DAY_SECONDS),
		"orca_version": orca_version, "godot_version": godot_version,
		"platform": platform, "counters": counters}


static func valid(value: Variant) -> bool:
	if typeof(value) != TYPE_DICTIONARY or value.size() != 7 or not integer(value.get("schema_version"), VERSION) or value["schema_version"] != VERSION: return false
	if not valid_uuid(value.get("installation_id")) or not version(value.get("orca_version")) or not version(value.get("godot_version")) or value.get("platform") not in PLATFORMS or day_number(value.get("day")) < 0: return false
	var counters = value.get("counters")
	if typeof(counters) != TYPE_DICTIONARY or counters.size() != COUNTERS.size(): return false
	for key in COUNTERS:
		if not integer(counters.get(key), MAX_COUNTER): return false
	return counters["first_success"] <= 1 and counters["first_success"] <= counters["completed_turns"] and JSON.stringify(value).to_utf8_buffer().size() <= MAX_BYTES


static func has_activity(report: Dictionary) -> bool:
	return valid(report) and report["counters"].values().any(func(value): return value > 0)


static func provider_category(provider: String) -> String:
	if provider == "orca_cloud": return "cloud"
	if provider in ["ollama", "lmstudio", "local_openai"]: return "local"
	if provider == "custom": return "custom"
	if provider in ["openai", "gemini", "xai", "deepseek", "qwen", "anthropic", "openrouter", "trustedrouter", "martllm", "aiapi_network", "azure"]: return "byok"
	return "unknown"


static func failure_category(category: String) -> String:
	match category:
		"state", "configuration": return "configuration"
		"connection", "dns", "tls": return "connection"
		"timeout": return "timeout"
		"response_limit", "http", "malformed_response", "model_mismatch": return "response"
		"context_budget": return "context"
		"internal": return "internal"
	return "unknown"
