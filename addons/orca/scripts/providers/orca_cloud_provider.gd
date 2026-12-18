@tool
extends "res://addons/orca/scripts/providers/provider_base.gd"

const ORIGIN := "https://cloud.aiorca.dev"
const BASE_URL := ORIGIN + "/v1"


func definition() -> Dictionary:
	return {"id": "orca_cloud", "name": "Orca Cloud", "base_url": BASE_URL, "default_model": "", "managed_auth": true, "agent_tools": false, "description": "Models provided by your Orca account", "model_discovery": true}


func apply_chat_options(body: Dictionary, effort: String) -> void:
	if not effort.is_empty() and effort != "default":
		body["reasoning_effort"] = effort


func prepare_messages(messages: Array, config: Dictionary) -> Array:
	var result := super.prepare_messages(messages, config)
	if config.get("continuation_style") == "reasoning_content":
		for index in result.size():
			if typeof(messages[index]) == TYPE_DICTIONARY and messages[index].get("role") == "assistant" and typeof(messages[index].get("reasoning_content")) == TYPE_STRING:
				result[index]["reasoning_content"] = messages[index]["reasoning_content"]
	return result


func normalize_models(response) -> Array[Dictionary]:
	return normalize_catalog(response)


static func normalize_catalog(response) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if typeof(response) != TYPE_DICTIONARY or typeof(response.get("data")) != TYPE_ARRAY or response["data"].size() > 10:
		return result
	var seen := {}
	for raw in response["data"]:
		if typeof(raw) != TYPE_DICTIONARY or typeof(raw.get("orca")) != TYPE_DICTIONARY or typeof(raw.get("effort")) != TYPE_DICTIONARY:
			return []
		var id = raw.get("id")
		var cloud: Dictionary = raw["orca"]
		var access = cloud.get("access", {})
		var agent = cloud.get("agent", {})
		var budget = cloud.get("context_budget", {})
		var budget_valid: bool = typeof(budget) == TYPE_DICTIONARY and budget.get("version") == "utf8-conservative-v2" and budget.get("text_bytes_per_token") == 3 and budget.get("message_overhead") == 32 and budget.get("tool_overhead") == 64 and typeof(budget.get("opaque_reasoning_bytes")) == TYPE_BOOL and typeof(budget.get("image_tokens")) in [TYPE_INT, TYPE_FLOAT] and int(budget.get("image_tokens", 0)) >= 4096 and int(budget.get("image_tokens", 0)) <= 2000000
		if typeof(id) != TYPE_STRING or id.is_empty() or id.length() > 64 or id != id.strip_edges() or seen.has(id) or cloud.get("protocol") != "chat_completions" or cloud.get("continuation_style") not in ["standard", "reasoning_content"] or typeof(access) != TYPE_DICTIONARY:
			return []
		var context = raw.get("context_window", 0)
		var output = raw.get("max_output_tokens", 0)
		if not _bounded_integer(context, 1, 2000000) or not _bounded_integer(output, 1, mini(int(context), 1000000)) or typeof(cloud.get("tools")) != TYPE_BOOL or str(cloud.get("capability_version", "")).is_empty():
			return []
		if typeof(budget) == TYPE_DICTIONARY:
			if budget.has("max_messages") and not _bounded_integer(budget["max_messages"], 512, 512):
				budget_valid = false
			if budget.has("max_input_tokens") and not _bounded_integer(budget["max_input_tokens"], 1, int(context)):
				budget_valid = false
			if budget.has("projection") and (budget["projection"] != "responses-v1" or cloud.get("upstream_protocol") != "responses" or cloud.get("continuation_style") != "reasoning_content" or budget.get("opaque_reasoning_bytes") != true):
				budget_valid = false
		var agent_ready: bool = budget_valid and typeof(agent) == TYPE_DICTIONARY and agent.get("status") == "operator_verified" and agent.get("capability_version") == cloud.get("capability_version") and agent.get("tool_contract") == "orca-tools-v1" and cloud.get("tools") == true
		seen[id] = true
		var efforts: Array[String] = []
		var raw_efforts = raw["effort"].get("supported_levels", [])
		if typeof(raw_efforts) != TYPE_ARRAY or raw_efforts.size() > 16:
			return []
		for effort in raw_efforts:
			if typeof(effort) == TYPE_STRING and effort in ["default", "none", "minimal", "low", "medium", "high", "xhigh", "max"]:
				efforts.append(effort)
		var pricing = raw.get("pricing", {})
		var rates := {}
		if typeof(pricing) == TYPE_DICTIONARY and pricing.get("currency") == "USD" and int(pricing.get("units_per_currency", 0)) == 1000000:
			for field in ["input_units_per_million", "output_units_per_million", "cached_units_per_million", "cache_write_units_per_million"]:
				var rate = pricing.get(field)
				if typeof(rate) in [TYPE_INT, TYPE_FLOAT] and is_finite(float(rate)) and float(rate) == floorf(float(rate)) and float(rate) >= 0 and float(rate) <= 9007199254740991:
					rates[field] = int(rate)
			if pricing.has("context_tiers"):
				var tier_limit := mini(int(context), int(budget["max_input_tokens"])) if budget_valid and budget.has("max_input_tokens") else int(context)
				var tiers := _context_tiers(pricing["context_tiers"], tier_limit)
				if not tiers.get("success", false): return []
				rates["context_tiers"] = tiers["tiers"]
		result.append({"id": id, "name": str(raw.get("name", id)).left(128), "context_window": int(context), "max_output_tokens": int(output), "efforts": efforts, "default_effort": str(raw["effort"].get("default_level", "default")), "tools": cloud.get("tools") == true, "project_code_navigation": typeof(cloud.get("project_code_navigation")) == TYPE_BOOL and cloud.get("project_code_navigation") == true, "agent_ready": agent_ready, "verified_capability": str(agent.get("capability_version", "")) if agent_ready else "", "context_budget": budget.duplicate(true) if budget_valid else {}, "recommendation": str(cloud.get("recommendation", "")), "image_input": typeof(raw.get("input_modalities")) == TYPE_ARRAY and "image" in raw["input_modalities"], "continuation_style": cloud["continuation_style"], "capability_version": str(cloud.get("capability_version", "")).left(64), "availability": str(cloud.get("availability", "")).left(32), "allowed": access.get("allowed") == true, "pricing": rates, "input_per_million": float(rates.get("input_units_per_million", -1000000)) / 1000000.0, "output_per_million": float(rates.get("output_units_per_million", -1000000)) / 1000000.0})
		result[-1]["focused_inspection"] = typeof(cloud.get("focused_inspection")) == TYPE_BOOL and cloud.get("focused_inspection") == true
		result[-1]["project_exploration"] = typeof(cloud.get("project_exploration")) == TYPE_BOOL and cloud.get("project_exploration") == true
		result[-1]["scene_authoring"] = typeof(cloud.get("scene_authoring")) == TYPE_BOOL and cloud.get("scene_authoring") == true
		result[-1]["live_sprite_texture"] = typeof(cloud.get("live_sprite_texture")) == TYPE_BOOL and cloud.get("live_sprite_texture") == true
		result[-1]["external_text_save"] = typeof(cloud.get("external_text_save")) == TYPE_BOOL and cloud.get("external_text_save") == true
		result[-1]["scene_instances"] = typeof(cloud.get("scene_instances")) == TYPE_BOOL and cloud.get("scene_instances") == true
		result[-1]["instance_removal"] = typeof(cloud.get("instance_removal")) == TYPE_BOOL and cloud.get("instance_removal") == true
		result[-1]["local_asset_import"] = typeof(cloud.get("local_asset_import")) == TYPE_BOOL and cloud.get("local_asset_import") == true
		result[-1]["asset_references"] = typeof(cloud.get("asset_references")) == TYPE_BOOL and cloud.get("asset_references") == true
		result[-1]["configured_commands"] = typeof(cloud.get("configured_commands")) == TYPE_BOOL and cloud.get("configured_commands") == true
		result[-1]["project_files"] = typeof(cloud.get("project_files")) == TYPE_BOOL and cloud.get("project_files") == true
		result[-1]["mcp_inspection"] = typeof(cloud.get("mcp_inspection")) == TYPE_BOOL and cloud.get("mcp_inspection") == true
		result[-1]["blender_workspaces"] = typeof(cloud.get("blender_workspaces")) == TYPE_BOOL and cloud.get("blender_workspaces") == true
		result[-1]["blender_sessions"] = typeof(cloud.get("blender_sessions")) == TYPE_BOOL and cloud.get("blender_sessions") == true
	return result


static func _bounded_integer(value, minimum: int, maximum: int) -> bool:
	return typeof(value) in [TYPE_INT, TYPE_FLOAT] and is_finite(float(value)) and float(value) == floorf(float(value)) and float(value) >= minimum and float(value) <= maximum


static func _context_tiers(raw, context: int) -> Dictionary:
	if typeof(raw) != TYPE_ARRAY or raw.size() > 4: return {"success": false}
	var result: Array[Dictionary] = []
	var previous := 0
	for item in raw:
		if typeof(item) != TYPE_DICTIONARY or not _bounded_integer(item.get("context_threshold"), previous + 1, context - 1): return {"success": false}
		var tier := {"context_threshold": int(item["context_threshold"])}
		for field in ["input_units_per_million", "output_units_per_million", "cached_units_per_million", "cache_write_units_per_million"]:
			if field == "cache_write_units_per_million" and item.get(field) == null: continue
			if not _bounded_integer(item.get(field), 0, 9007199254740991): return {"success": false}
			tier[field] = int(item[field])
		if tier["cached_units_per_million"] > tier["input_units_per_million"]: return {"success": false}
		previous = tier["context_threshold"]
		result.append(tier)
	return {"success": true, "tiers": result}
