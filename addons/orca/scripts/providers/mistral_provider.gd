@tool
extends "res://addons/orca/scripts/providers/provider_base.gd"

const ModelMetadata = preload("res://addons/orca/scripts/model_metadata.gd")
const BASE_URL := "https://api.mistral.ai/v1"
# Exact IDs documented by Mistral's model cards, not aliases inferred from a
# discovery name. Live authenticated discovery remains separate acceptance.
const AGENT_MODELS := ["mistral-small-2603", "mistral-medium-3-5", "mistral-large-4-0"]


func definition() -> Dictionary:
	return {"id": "mistral", "name": "Mistral", "base_url": BASE_URL, "default_model": "mistral-large-latest", "model_discovery": true, "manual_model": true, "key_label": "Mistral API Key", "key_url": "https://console.mistral.ai/api-keys", "description": "Mistral chat, vision and reasoning models", "agent_tools": false}


func official_base_urls() -> PackedStringArray:
	return PackedStringArray([BASE_URL])


func get_stream_decoder() -> RefCounted:
	return preload("res://addons/orca/scripts/mistral_stream_decoder.gd").new()


func supports_official_agent(config: Dictionary) -> bool:
	return config.get("provider") == "mistral" and config.get("model") in AGENT_MODELS and config.get("base_url") == BASE_URL and validate_config(config.merged({"agent_tools_requested": true}, true)).is_empty()


static func efforts_for_model(model: String) -> PackedStringArray:
	# https://docs.mistral.ai/inference/conversations/reasoning
	# The API-wide enum is not a per-model capability contract.
	if model in ["mistral-small-2603", "mistral-small-4-0-26-03", "mistral-small-latest", "mistral-medium-3-5", "mistral-medium-3-5-26-04"]:
		return PackedStringArray(["none", "high"])
	if model in ["mistral-large-4-0", "mistral-large-4", "mistral-large"]:
		return PackedStringArray(["low", "medium", "high"])
	return PackedStringArray()


func validate_config(config: Dictionary) -> String:
	if config.get("api_mode", "chat_completions") != "chat_completions" or config.get("continuation_style", "standard") != "standard": return "Mistral requires Chat Completions with standard continuation."
	var model := str(config.get("model", ""))
	var regex := RegEx.new()
	regex.compile("^[A-Za-z0-9][A-Za-z0-9._:-]{0,255}$")
	if regex.search(model) == null: return "Invalid Mistral model ID."
	var key := str(config.get("api_key", ""))
	if key.length() > 8192 or key.contains("\r") or key.contains("\n"): return "Invalid Mistral API key."
	var effort := str(config.get("reasoning_effort", "default"))
	if effort != "default" and effort not in efforts_for_model(model): return "The selected Mistral model does not support this reasoning effort. Select Provider default."
	# Runtime loads avoid the registry/endpoint-policy preload cycle.
	var policy = load("res://addons/orca/scripts/endpoint_policy.gd")
	var route: Dictionary = policy.inspect_base_url(str(config.get("base_url", BASE_URL)))
	if not route.get("success", false): return "Invalid Mistral base URL."
	if route["base_url"] != BASE_URL and route["requires_confirmation"] and config.get("confirmed_origin", "") != route["origin"]: return "Confirm the exact Mistral endpoint origin before sending requests."
	if config.get("agent_tools_requested", false):
		var settings = load("res://addons/orca/scripts/config.gd")
		var cached: Dictionary = settings.get_cached_provider_models("mistral", models_url(config), key.strip_edges().sha256_text().left(16))
		for item in cached.get("models", []):
			if typeof(item) == TYPE_DICTIONARY and item.get("id") == model and typeof(item.get("function_calling")) == TYPE_BOOL and not item["function_calling"]: return "The discovered Mistral model does not support function calling."
	return ""


func apply_chat_options(body: Dictionary, effort: String) -> void:
	body["max_tokens"] = 8192
	if effort in efforts_for_model(str(body.get("model", ""))): body["reasoning_effort"] = effort
	# Structured thinking is returned without an include_reasoning flag. It is
	# decoded privately; Orca never replays or persists these traces.
	if body.has("tools"): body["parallel_tool_calls"] = false


func apply_serial_tool_options(body: Dictionary, config: Dictionary) -> void:
	if body.has("tools"): body["parallel_tool_calls"] = false


func sanitize_messages(messages: Array) -> Array:
	var sanitized := super.sanitize_messages(messages)
	for message in sanitized:
		if typeof(message) != TYPE_DICTIONARY: continue
		if message.get("role") == "assistant" and typeof(message.get("content")) == TYPE_ARRAY:
			var text := ""
			for part in message["content"]:
				if typeof(part) == TYPE_DICTIONARY and part.get("type") == "text" and typeof(part.get("text")) == TYPE_STRING: text += part["text"]
			message["content"] = text
		if message.has("tool_calls") and message["tool_calls"] == null: message.erase("tool_calls")
	return sanitized


func normalize_models(response) -> Array[Dictionary]:
	if typeof(response) != TYPE_DICTIONARY or typeof(response.get("data")) != TYPE_ARRAY: return []
	var source: Array = []
	var by_id := {}
	for item in response["data"].slice(0, MAX_DISCOVERY_ITEMS):
		if typeof(item) != TYPE_DICTIONARY or typeof(item.get("id")) != TYPE_STRING: continue
		var id: String = item["id"]
		var caps = item.get("capabilities")
		if id.is_empty() or id.length() > MAX_MODEL_ID_CHARS or id != id.strip_edges() or by_id.has(id) or typeof(caps) != TYPE_DICTIONARY or typeof(caps.get("completion_chat")) != TYPE_BOOL or not caps["completion_chat"]: continue
		var context = item.get("max_context_length", 0)
		if typeof(context) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(float(context)) or context < 0 or context > 64000000: context = 0
		source.append({"id": id, "name": item.get("name", id) if typeof(item.get("name")) == TYPE_STRING else id, "context_window": context})
		by_id[id] = caps
	var models := super.normalize_models({"data": source})
	for model in models:
		var caps: Dictionary = by_id[model["id"]]
		model["efforts"] = efforts_for_model(model["id"])
		for pair in [["vision", "image_input"], ["reasoning", "reasoning"], ["function_calling", "function_calling"]]:
			if typeof(caps.get(pair[0])) == TYPE_BOOL: model[pair[1]] = caps[pair[0]]
		var metadata := ModelMetadata.resolve(model["id"], BASE_URL)
		for field in ["input_per_million", "output_per_million"]:
			var price = metadata.get(field)
			if typeof(price) in [TYPE_INT, TYPE_FLOAT] and is_finite(float(price)) and price >= 0: model[field] = float(price)
	return models
