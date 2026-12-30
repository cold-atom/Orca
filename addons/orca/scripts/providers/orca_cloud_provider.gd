@tool
extends "res://addons/orca/scripts/providers/provider_base.gd"

const ORIGIN := "https://cloud.aiorca.dev"
const BASE_URL := ORIGIN + "/v1"
# Managed attachment inspection uses distinct catalog flags for each local route.
const ATTACHMENT_TOOL := "inspect_attachment"
const ATTACHMENT_CAPABILITIES := ["text_attachments", "pdf_attachments", "media_attachments", "asset_attachments"]
# Managed protocol names; keep in sync with file_references.gd and isolated_job_proposal.gd.
const FILE_REFERENCE_TOOL := "list_file_references"
const ISOLATED_IMPORT_TOOL := "propose_isolated_artifact_import"
const ISOLATED_ANALYSIS_TOOLS := [
	"list_isolated_tools", "propose_isolated_job", "inspect_isolated_job",
	"prepare_isolated_dependency", "lookup_isolated_documentation", ISOLATED_IMPORT_TOOL,
]
const HISTORY_CAPABILITIES := {
	"save_external_text": "hosted_external_text_save",
	"import_local_asset": "hosted_local_asset_import",
	"find_reference_assets": "hosted_asset_references",
	"run_configured_command": "hosted_configured_commands",
	"propose_file_operation": "hosted_project_files",
	"find_project_files": "hosted_project_exploration",
	"read_project_skill_file": "hosted_project_exploration",
	"propose_sprite_texture_change": "hosted_scene_authoring",
	"find_project_symbols": "hosted_code_navigation",
	"find_symbol_references": "hosted_code_navigation",
	"inspect_animation": "hosted_focused_inspection",
	"inspect_mcp": "hosted_mcp_inspection",
	"blender_workspace": "hosted_blender_workspaces",
	"blender_session": "hosted_blender_sessions",
}


func definition() -> Dictionary:
	return {"id": "orca_cloud", "name": "Orca Cloud", "base_url": BASE_URL, "default_model": "", "managed_auth": true, "agent_tools": false, "description": "Models provided by your Orca account", "model_discovery": true}


func apply_chat_options(body: Dictionary, effort: String) -> void:
	if not effort.is_empty() and effort != "default":
		body["reasoning_effort"] = effort


func prepare_messages(messages: Array, config: Dictionary, active_user: int = -1) -> Array:
	messages = project_history(messages, config, active_user)
	var result := super.prepare_messages(messages, config, active_user)
	if config.get("continuation_style") == "reasoning_content":
		for index in result.size():
			if typeof(messages[index]) == TYPE_DICTIONARY and messages[index].get("role") == "assistant" and typeof(messages[index].get("reasoning_content")) == TYPE_STRING:
				result[index]["reasoning_content"] = messages[index]["reasoning_content"]
	return result


static func project_history(messages: Array, config: Dictionary, active_user: int = -1) -> Array:
	if config.get("provider") != "orca_cloud":
		return messages
	# A projected preview inserts a synthetic user message inside the active
	# turn. The transport supplies the boundary from before image projection.
	if active_user < 0:
		for index in range(messages.size() - 1, -1, -1):
			if messages[index] is Dictionary and messages[index].get("role") == "user":
				active_user = index
				break
	var projected := []
	var omitted_indices := {}
	for index in messages.size():
		if omitted_indices.has(index):
			continue
		var message = messages[index]
		if message is Dictionary and message.get("role") == "assistant" and message.get("tool_calls", []) is Array:
			if index < active_user:
				message = _without_historical_continuation(message)
			message = _project_unavailable_tools(messages, index, message, config, omitted_indices, active_user >= 0 and index > active_user)
		projected.append(message)
	return projected


static func _without_historical_continuation(message: Dictionary) -> Dictionary:
	var projected := message.duplicate()
	for field in ["reasoning_content", "reasoning", "reasoning_details", "_orca_chat_binding", "_orca_responses", "_orca_anthropic", "_orca_zhipu"]:
		projected.erase(field)
	if message.get("tool_calls", []).any(func(call): return call is Dictionary and call.has("extra_content")):
		var calls: Array = message["tool_calls"].duplicate(true)
		for call in calls:
			if call is Dictionary: call.erase("extra_content")
		projected["tool_calls"] = calls
	return projected


static func _project_unavailable_tools(messages: Array, index: int, message: Dictionary, config: Dictionary, omitted_indices: Dictionary, active: bool) -> Dictionary:
	var calls: Array = message.get("tool_calls", [])
	if calls.is_empty() or calls.size() > 16 or index + calls.size() >= messages.size():
		return message
	var results := {}
	for result_index in range(index + 1, index + 1 + calls.size()):
		var result = messages[result_index]
		if not result is Dictionary or result.get("role") != "tool" or not result.get("tool_call_id") is String or results.has(result["tool_call_id"]):
			return message
		results[result.get("tool_call_id")] = result_index
	# Never split an active, provider-owned continuation envelope. Historical
	# calls can be projected only after the whole batch's pairing is established.
	for field in ["reasoning_content", "reasoning", "reasoning_details", "_orca_chat_binding", "_orca_responses", "_orca_anthropic", "_orca_zhipu"]:
		if message.has(field): return message
	var seen := {}
	var kept := []
	var receipts := PackedStringArray()
	var removed := []
	for call in calls:
		if not call is Dictionary or not call.get("function") is Dictionary or not results.has(call.get("id")) \
			or seen.has(call["id"]) or call.size() > 3 or call["function"].size() > 2:
			return message
		seen[call["id"]] = true
		var name = call["function"].get("name")
		var result_index: int = results[call["id"]]
		var result: Dictionary = messages[result_index]
		if result.has("name") and result["name"] != name: return message
		if not _supports_history_call(call["function"], config, active):
			removed.append(result_index)
			receipts.append("Earlier file analysis exchange expired. Reattach for further inspection." if is_file_analysis_tool(name) \
				else _historical_receipt(name, str(result.get("content", ""))))
		else:
			kept.append(call)
	if receipts.is_empty(): return message
	for result_index in removed: omitted_indices[result_index] = true
	var projected := message.duplicate()
	projected.erase("tool_calls")
	if not kept.is_empty(): projected["tool_calls"] = kept
	var text := str(message.get("content", "")) if message.get("content") is String else ""
	projected["content"] = (text + "\n\n" if not text.is_empty() else "") + "\n".join(receipts)
	return projected


static func _advertises(config: Dictionary, capability: String) -> bool:
	return typeof(config.get(capability)) == TYPE_BOOL and config[capability]


static func _verified_agent_profile(config: Dictionary) -> bool:
	# This checks the captured profile. The controller and transport separately
	# check the live account and the controller owns all local permissions.
	var principal = config.get("hosted_identity")
	var version = config.get("capability_version")
	var verified = config.get("hosted_verified_capability")
	var policy = config.get("hosted_context_policy")
	return config.get("provider") in ["orca_cloud"] and config.get("base_url") in [BASE_URL] \
		and config.get("api_mode", "chat_completions") in ["chat_completions"] \
		and config.get("continuation_style", "standard") in ["standard", "reasoning_content"] \
		and principal is String and not principal.is_empty() \
		and _valid_capability_version(version) and verified is String and verified == version \
		and policy is Dictionary and policy.get("version") in ["utf8-conservative-v2"] \
		and _advertises(config, "hosted_agent_ready") and _advertises(config, "hosted_tools") \
		and _advertises(config, "hosted_allowed") and _advertises(config, "hosted_available")


static func supports_attachment(config: Dictionary, capability: String) -> bool:
	return capability in ATTACHMENT_CAPABILITIES and _verified_agent_profile(config) \
		and _advertises(config, "hosted_" + capability)


static func supports_file_references(config: Dictionary) -> bool:
	return _verified_agent_profile(config) and _advertises(config, "hosted_file_references")


static func supports_isolated_analysis(config: Dictionary) -> bool:
	return supports_file_references(config) and _advertises(config, "hosted_isolated_analysis")


static func is_file_analysis_tool(name: Variant) -> bool:
	return name is String and (name == FILE_REFERENCE_TOOL or name in ISOLATED_ANALYSIS_TOOLS)


static func supports_file_analysis_tool(name: Variant, config: Dictionary) -> bool:
	if not name is String:
		return false
	if name == FILE_REFERENCE_TOOL:
		return supports_file_references(config)
	return name in ISOLATED_ANALYSIS_TOOLS and supports_isolated_analysis(config) \
		and (name != ISOLATED_IMPORT_TOOL or _advertises(config, "hosted_project_files"))


static func _supports_history_call(function: Dictionary, config: Dictionary, active: bool) -> bool:
	var name = function.get("name")
	# These exact IDs, arguments, and results are turn-scoped even on catalogs
	# that support the same function in the next turn. Keep the active pair
	# intact even on denial; the transport checks its allowed disclosure.
	if name == ATTACHMENT_TOOL or is_file_analysis_tool(name):
		return active
	if HISTORY_CAPABILITIES.has(name) and not _advertises(config, HISTORY_CAPABILITIES[name]): return false
	if name not in ["import_local_asset", "inspect_scene", "list_directory", "propose_scene_changes", "propose_file_operation"]: return true
	var raw = function.get("arguments")
	if not raw is String or raw.length() > 128 * 1024: return false
	var json := JSON.new()
	if json.parse(raw) != OK or not json.data is Dictionary: return false
	var parsed: Dictionary = json.data
	match name:
		"propose_file_operation":
			return not parsed.has("related_paths") or _advertises(config, "hosted_grouped_deletion")
		"import_local_asset":
			return not str(parsed.get("source_path", "")).begins_with("reference://") or _advertises(config, "hosted_asset_references")
		"inspect_scene", "list_directory":
			if _advertises(config, "hosted_focused_inspection"): return true
			var extensions := ["scope", "node_path", "property_filter", "max_depth"] if name == "inspect_scene" else ["include_sidecars"]
			return not parsed.keys().any(func(key): return key in extensions)
		"propose_scene_changes":
			var operations = parsed.get("operations", [])
			if not operations is Array or operations.size() > 16: return false
			for operation in operations:
				if not operation is Dictionary: return false
				if operation.get("operation") == "add_sprite_2d":
					if not (_advertises(config, "hosted_scene_authoring") and _advertises(config, "hosted_live_sprite_addition")): return false
					continue
				if operation.has("position") and not _advertises(config, "hosted_scene_instances"): return false
				if operation.has("node_paths") and not (_advertises(config, "hosted_scene_instances") and _advertises(config, "hosted_instance_removal")): return false
				if operation.get("operation") == "add_node" and not _advertises(config, "hosted_scene_authoring") \
					and (operation.has("texture_path") or operation.get("node_type") not in ["Node", "Node2D", "Node3D", "Control"]):
					return false
	return true


static func _historical_receipt(name: String, receipt: String) -> String:
	match name:
		"save_external_text":
			var saved := receipt == "Saved the reviewed text outside the project." or receipt.begins_with("The file was saved.")
			return "Earlier external text save: saved outside the project." if saved else "Earlier external text save: no confirmed save in this receipt."
		"import_local_asset": return "Earlier local asset import. Check the current project for the imported files."
		"find_reference_assets": return "Earlier search of local asset reference folders. The filenames are unavailable in this request."
		ATTACHMENT_TOOL: return "Earlier attachment inspection. Reattach for further inspection."
		"run_configured_command": return "Earlier configured command attempt. The original result is unavailable in this request."
		"propose_file_operation": return "Earlier project file operation. Inspect the current project before relying on its outcome."
	return "An earlier tool exchange used an unavailable function or argument. Inspect current state before relying on its outcome."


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
		var revision = cloud.get("capability_version")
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
		var valid_revision := _valid_capability_version(revision)
		var verified_revision = agent.get("capability_version") if agent is Dictionary else null
		var agent_ready: bool = budget_valid and valid_revision and verified_revision is String and verified_revision == revision \
			and agent.get("status") in ["operator_verified"] and agent.get("tool_contract") in ["orca-tools-v1"] and cloud["tools"]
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
		result[-1]["live_sprite_addition"] = _advertises(cloud, "live_sprite_addition")
		result[-1]["external_text_save"] = typeof(cloud.get("external_text_save")) == TYPE_BOOL and cloud.get("external_text_save") == true
		result[-1]["scene_instances"] = typeof(cloud.get("scene_instances")) == TYPE_BOOL and cloud.get("scene_instances") == true
		result[-1]["instance_removal"] = typeof(cloud.get("instance_removal")) == TYPE_BOOL and cloud.get("instance_removal") == true
		result[-1]["local_asset_import"] = typeof(cloud.get("local_asset_import")) == TYPE_BOOL and cloud.get("local_asset_import") == true
		result[-1]["asset_references"] = typeof(cloud.get("asset_references")) == TYPE_BOOL and cloud.get("asset_references") == true
		for capability in ATTACHMENT_CAPABILITIES:
			result[-1][capability] = valid_revision and _advertises(cloud, capability)
		result[-1]["file_references"] = valid_revision and _advertises(cloud, "file_references")
		result[-1]["isolated_analysis"] = valid_revision and _advertises(cloud, "isolated_analysis")
		result[-1]["configured_commands"] = typeof(cloud.get("configured_commands")) == TYPE_BOOL and cloud.get("configured_commands") == true
		result[-1]["project_files"] = typeof(cloud.get("project_files")) == TYPE_BOOL and cloud.get("project_files") == true
		result[-1]["grouped_deletion"] = _advertises(cloud, "grouped_deletion")
		result[-1]["mcp_inspection"] = typeof(cloud.get("mcp_inspection")) == TYPE_BOOL and cloud.get("mcp_inspection") == true
		result[-1]["blender_workspaces"] = typeof(cloud.get("blender_workspaces")) == TYPE_BOOL and cloud.get("blender_workspaces") == true
		result[-1]["blender_sessions"] = typeof(cloud.get("blender_sessions")) == TYPE_BOOL and cloud.get("blender_sessions") == true
	return result


static func _valid_capability_version(value: Variant) -> bool:
	return value is String and not value.is_empty() and value.length() <= 64 and value == value.strip_edges() \
		and not value.contains("\r") and not value.contains("\n")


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
