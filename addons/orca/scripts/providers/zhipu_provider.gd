@tool
extends "res://addons/orca/scripts/providers/provider_base.gd"

const BASE_URL := "https://open.bigmodel.cn/api/paas/v4"
# These exact model IDs are documented by BigModel as function-calling capable.
const AGENT_MODELS := ["glm-5.4", "glm-5.3", "glm-5.2", "glm-5.1", "glm-5", "glm-4.7", "glm-4.6"]
const PRIVATE_FIELD := "_orca_zhipu"
const MAX_REASONING_BYTES := 2 * 1024 * 1024


func definition() -> Dictionary:
	return {"id": "zhipu", "name": "Zhipu AI (BigModel)", "base_url": BASE_URL, "default_model": "glm-5.4", "model_discovery": true, "manual_model": true, "key_label": "BigModel API Key", "key_url": "https://open.bigmodel.cn/usercenter/apikeys", "description": "Zhipu AI GLM chat, vision and tool-calling models", "agent_tools": false}


func official_base_urls() -> PackedStringArray:
	return PackedStringArray([BASE_URL])


func supports_official_agent(config: Dictionary) -> bool:
	return config.get("provider") == "zhipu" and config.get("model") in AGENT_MODELS and config.get("base_url") == BASE_URL and validate_config(config.merged({"agent_tools_requested": true}, true)).is_empty()


static func efforts_for_model(model: String) -> PackedStringArray:
	# https://docs.z.ai/api-reference/llm/chat-completion
	if model in ["glm-5.4", "glm-5.3", "glm-5.3-flash", "glm-5.3-flashx"]: return PackedStringArray(["low", "high", "max"])
	if model == "glm-5.2": return PackedStringArray(["none", "minimal", "low", "medium", "high", "xhigh", "max"])
	return PackedStringArray()


func validate_config(config: Dictionary) -> String:
	if config.get("api_mode", "chat_completions") != "chat_completions" or config.get("continuation_style", "standard") != "standard": return "Z.ai requires Chat Completions with standard continuation."
	var model := str(config.get("model", ""))
	var regex := RegEx.new()
	regex.compile("^[A-Za-z0-9][A-Za-z0-9._:-]{0,255}$")
	if regex.search(model) == null: return "Invalid Z.ai model ID."
	var key := str(config.get("api_key", ""))
	if key.length() > 8192 or key.contains("\r") or key.contains("\n"): return "Invalid Z.ai API key."
	var effort := str(config.get("reasoning_effort", "default"))
	if effort != "default" and effort not in efforts_for_model(model): return "The selected GLM model does not support this reasoning effort. Select Provider default."
	var policy = load("res://addons/orca/scripts/endpoint_policy.gd")
	var route: Dictionary = policy.inspect_base_url(str(config.get("base_url", BASE_URL)))
	if not route.get("success", false): return "Invalid Z.ai base URL."
	if route["base_url"] != BASE_URL and route["requires_confirmation"] and config.get("confirmed_origin", "") != route["origin"]: return "Confirm the exact Z.ai endpoint origin before sending requests."
	if config.get("agent_tools_requested", false):
		var settings = load("res://addons/orca/scripts/config.gd")
		var cached: Dictionary = settings.get_cached_provider_models("zhipu", models_url(config), key.strip_edges().sha256_text().left(16))
		for item in cached.get("models", []):
			if typeof(item) == TYPE_DICTIONARY and item.get("id") == model and typeof(item.get("function_calling")) == TYPE_BOOL and not item["function_calling"]: return "The discovered GLM model does not support function calling."
	return ""


func apply_chat_options(body: Dictionary, effort: String) -> void:
	body["max_tokens"] = 8192
	if effort in efforts_for_model(str(body.get("model", ""))): body["reasoning_effort"] = effort
	# Cross-turn reasoning is deliberately discarded; current tool-turn traces
	# are replayed privately and unmodified through prepare_messages.
	body["thinking"] = {"type": "enabled", "clear_thinking": true}
	if body.has("tools"): body["parallel_tool_calls"] = false


func apply_serial_tool_options(body: Dictionary, config: Dictionary) -> void:
	if body.has("tools"): body["parallel_tool_calls"] = false


func sanitize_messages(messages: Array) -> Array:
	var sanitized := super.sanitize_messages(messages)
	for message in sanitized:
		if typeof(message) != TYPE_DICTIONARY: continue
		message.erase(PRIVATE_FIELD)
		if message.has("tool_calls") and message["tool_calls"] == null: message.erase("tool_calls")
	return sanitized


static func continuation_binding(config: Dictionary) -> String:
	return JSON.stringify([1, config.get("provider"), config.get("base_url"), config.get("model"), config.get("reasoning_effort", "default"), config.get("api_mode", "chat_completions"), config.get("continuation_style", "standard"), str(config.get("api_key", "")).sha256_text()]).sha256_text()


static func seal_reasoning(message: Dictionary, reasoning: String, config: Dictionary) -> void:
	message.erase("reasoning_content")
	message.erase("reasoning")
	message.erase("reasoning_details")
	message.erase(PRIVATE_FIELD)
	var calls = message.get("tool_calls")
	if message.get("role") == "assistant" and not reasoning.is_empty() and reasoning.to_utf8_buffer().size() <= MAX_REASONING_BYTES and typeof(calls) == TYPE_ARRAY and not calls.is_empty():
		message[PRIVATE_FIELD] = {"binding": continuation_binding(config), "digest": JSON.stringify([message.get("content"), message.get("tool_calls")]).sha256_text(), "reasoning": reasoning}


func prepare_messages(messages: Array, config: Dictionary, active_user: int = -1) -> Array:
	var prepared := sanitize_messages(messages)
	# Outgoing PDF page evidence can add a synthetic user message within a turn.
	var start := active_user + 1 if active_user >= 0 else messages.size()
	if active_user < 0:
		for index in range(messages.size() - 1, -1, -1):
			if typeof(messages[index]) == TYPE_DICTIONARY and messages[index].get("role") == "user":
				start = index + 1
				break
	for index in range(start, messages.size()):
		var message = messages[index]
		if typeof(message) != TYPE_DICTIONARY or message.get("role") != "assistant": continue
		var envelope = message.get(PRIVATE_FIELD)
		if typeof(envelope) != TYPE_DICTIONARY or envelope.get("binding") != continuation_binding(config) or envelope.get("digest") != JSON.stringify([message.get("content"), message.get("tool_calls")]).sha256_text(): continue
		var reasoning = envelope.get("reasoning")
		if typeof(reasoning) == TYPE_STRING and reasoning.to_utf8_buffer().size() <= MAX_REASONING_BYTES: prepared[index]["reasoning_content"] = reasoning
	return prepared


func normalize_models(response) -> Array[Dictionary]:
	if typeof(response) != TYPE_DICTIONARY or typeof(response.get("data")) != TYPE_ARRAY: return []
	var source: Array = []
	var by_id := {}
	for item in response["data"].slice(0, MAX_DISCOVERY_ITEMS):
		if typeof(item) != TYPE_DICTIONARY or typeof(item.get("id")) != TYPE_STRING: continue
		var id: String = item["id"]
		if id.is_empty() or id.length() > MAX_MODEL_ID_CHARS or id != id.strip_edges() or by_id.has(id) or not id.begins_with("glm-") or ["embed", "audio", "voice", "tts", "image", "realtime", "rerank"].any(func(term): return term in id): continue
		var caps = item.get("capabilities", {})
		if typeof(caps) != TYPE_DICTIONARY: continue
		if caps.has("completion_chat") and (typeof(caps["completion_chat"]) != TYPE_BOOL or not caps["completion_chat"]): continue
		var context = item.get("context_window", item.get("max_context_length", 0))
		if typeof(context) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(float(context)) or context < 0 or context > 64000000 or float(context) != floor(float(context)): context = 0
		source.append({"id": id, "name": item.get("name", id) if typeof(item.get("name")) == TYPE_STRING else id, "context_window": context})
		by_id[id] = caps
	var models := super.normalize_models({"data": source})
	for model in models:
		model["efforts"] = efforts_for_model(model["id"])
		for pair in [["vision", "image_input"], ["image_input", "image_input"], ["function_calling", "function_calling"]]:
			if typeof(by_id[model["id"]].get(pair[0])) == TYPE_BOOL: model[pair[1]] = by_id[model["id"]][pair[0]]
	return models
