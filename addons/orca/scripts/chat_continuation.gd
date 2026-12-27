@tool
extends RefCounted

const EndpointPolicy = preload("res://addons/orca/scripts/endpoint_policy.gd")
const Registry = preload("res://addons/orca/scripts/provider_registry.gd")
const TURN_FIELD := "_orca_chat_turn"
const BINDING_FIELD := "_orca_chat_binding"
const REASONING_FIELDS := ["reasoning_content", "reasoning", "reasoning_details"]
const NATIVE_FIELDS := ["_orca_responses", "_orca_anthropic", "_orca_zhipu"]


static func _binding(config: Dictionary) -> String:
	var turn: String = config.get(TURN_FIELD, "")
	if turn.is_empty(): return ""
	var id: String = config.get("provider", "custom")
	var provider = Registry.get_provider(id)
	if provider.api_mode(config) != "chat_completions": return ""
	var authorized := EndpointPolicy.authorize_profile(id, config)
	if not authorized.get("success", false): return ""
	var normalized: Dictionary = authorized["config"]
	var identity: String = str(config.get("hosted_identity", "")) if id == "orca_cloud" else str(config.get("api_key", "")).strip_edges().sha256_text()
	return JSON.stringify([turn, id, provider.chat_url(normalized), normalized.get("model"),
		normalized.get("reasoning_effort", "default"), normalized.get("continuation_style", "standard"),
		normalized.get("capability_version", ""), identity]).sha256_text()


static func bind_message(message: Dictionary, config: Dictionary) -> void:
	message.erase(BINDING_FIELD)
	if config.get("provider") != "zhipu": message.erase("_orca_zhipu")
	var calls = message.get("tool_calls")
	if not calls is Array or calls.is_empty(): return
	var private := message.has("_orca_zhipu") or REASONING_FIELDS.any(func(field): return message.has(field))
	if not private and not calls.any(func(call):
		return call is Dictionary and call.get("function") is Dictionary and (call.size() > 3 or call["function"].size() > 2)):
		return
	var binding := _binding(config)
	if not binding.is_empty(): message[BINDING_FIELD] = binding


static func project(messages: Array, config: Dictionary, active_user: int = -1) -> Array:
	var binding := _binding(config)
	if active_user < 0:
		for index in range(messages.size() - 1, -1, -1):
			if messages[index] is Dictionary and messages[index].get("role") == "user":
				active_user = index
				break
	var projected := messages.duplicate(true)
	for index in projected.size():
		var message = projected[index]
		if not message is Dictionary: continue
		var retain: bool = active_user >= 0 and index > active_user and not binding.is_empty() and message.get("role") == "assistant" \
			and message.get(BINDING_FIELD) == binding and message.get("tool_calls") is Array and not message["tool_calls"].is_empty()
		if retain:
			message.erase(BINDING_FIELD)
		else:
			strip_message(message)
	return projected


static func strip_message(message: Dictionary) -> void:
	for field in REASONING_FIELDS + NATIVE_FIELDS + [BINDING_FIELD]:
		message.erase(field)
	if not message.get("tool_calls") is Array: return
	var calls: Array = message["tool_calls"].duplicate()
	for index in calls.size():
		var call = calls[index]
		if not call is Dictionary or not call.get("function") is Dictionary: continue
		var function: Dictionary = call["function"]
		# Tool identities and arguments are public protocol. Other tool fields
		# (including nested signatures) belong to the original provider.
		calls[index] = {"id": call.get("id"), "type": call.get("type"),
			"function": {"name": function.get("name"), "arguments": function.get("arguments")}}
	message["tool_calls"] = calls
