@tool
extends "res://addons/orca/scripts/providers/provider_base.gd"

const ModelMetadata = preload("res://addons/orca/scripts/model_metadata.gd")
const MAX_CATALOG_ITEMS := 4000


func definition() -> Dictionary:
	return {
		"id": "aiapi_network",
		"name": "AI API (aiapi.network)",
		"base_url": "https://api.aiapi.network/v1",
		"key_label": "AI API Key",
		"key_url": "https://aiapi.network/keys",
		"default_model": "deepseek-v4.1-flash",
		"model_discovery": true,
		"manual_model": true,
		"agent_tools": false,
		"description": "Models from several labs through one prepaid key"
	}


func prepare_messages(messages: Array, _config: Dictionary, _active_user: int = -1) -> Array:
	# ChatContinuation has already kept only private state from the matching
	# active tool turn. Some models refuse a tool result without it.
	var prepared := super.sanitize_messages(messages)
	for index in messages.size():
		var message = messages[index]
		if typeof(message) != TYPE_DICTIONARY:
			continue
		if typeof(message.get("reasoning_content")) == TYPE_STRING:
			prepared[index]["reasoning_content"] = message["reasoning_content"]
		if typeof(message.get("reasoning_details")) == TYPE_ARRAY:
			prepared[index]["reasoning_details"] = message["reasoning_details"].duplicate(true)
	return prepared


func normalize_models(response) -> Array[Dictionary]:
	if typeof(response) != TYPE_DICTIONARY or typeof(response.get("data")) != TYPE_ARRAY:
		return []
	# The list also has image, video, audio and embedding models. Leave them out
	# before the shared limits, which would otherwise cut off usable ones.
	var source: Array = response["data"]
	var usable: Array[Dictionary] = []
	for index in mini(source.size(), MAX_CATALOG_ITEMS):
		var item = source[index]
		if typeof(item) != TYPE_DICTIONARY or item.get("type") != "text":
			continue
		var features = item.get("features")
		if typeof(features) != TYPE_ARRAY or "tools" not in features:
			continue
		var id = item.get("id")
		if typeof(id) != TYPE_STRING:
			continue
		var name = item.get("name")
		# Prices can change at any time, so do not add them to Orca's rate model.
		usable.append({
			"id": id,
			"name": name if typeof(name) == TYPE_STRING and not name.strip_edges().is_empty() else id,
			"context_window": ModelMetadata.bounded_endpoint_context(item.get("context_length")),
			"input_modalities": ["text", "image"] if "vision" in features else ["text"]
		})
	return super.normalize_models({"data": usable})
