@tool
extends "res://addons/orca/scripts/providers/provider_base.gd"

const ModelMetadata = preload("res://addons/orca/scripts/model_metadata.gd")
const MAX_CATALOG_ITEMS := 4000


func definition() -> Dictionary:
	return {
		"id": "martllm",
		"name": "MartLLM",
		"base_url": "https://api.martllm.com/v1",
		"key_label": "MartLLM API Key",
		"key_url": "https://martllm.com/signup",
		"default_model": "deepseek/deepseek-v4-pro",
		"model_discovery": true,
		"manual_model": true,
		"agent_tools": false,
		"description": "Open models from many makers through one key"
	}


func request_headers(api_key: String) -> PackedStringArray:
	var headers := super.request_headers(api_key)
	headers.append("X-Title: Orca")
	return headers


func model_headers(_api_key: String) -> PackedStringArray:
	# The model list is public, so the key stays out of it.
	var headers := super.model_headers("")
	headers.append("X-Title: Orca")
	return headers


func apply_chat_options(body: Dictionary, _effort: String) -> void:
	# An explicit model list prevents fallback to a different model while
	# keeping routing among offers for the selected model.
	body["models"] = [body["model"]]


func prepare_messages(messages: Array, _config: Dictionary, _active_user: int = -1) -> Array:
	# ChatContinuation has already kept only private state from the matching
	# active tool turn. MartLLM normalizes plain reasoning to reasoning_content.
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
	# Filter before the display limit; bound the number of raw catalog entries
	# examined independently of the number of usable models.
	var source: Array = response["data"]
	var usable: Array[Dictionary] = []
	var seen := {}
	for index in mini(source.size(), MAX_CATALOG_ITEMS):
		var item = source[index]
		if typeof(item) != TYPE_DICTIONARY or not _lists(item.get("supported_parameters"), "tools"):
			continue
		var architecture = item.get("architecture")
		if typeof(architecture) != TYPE_DICTIONARY or not _lists(architecture.get("output_modalities"), "text"):
			continue
		var id = item.get("id")
		if typeof(id) != TYPE_STRING or id.is_empty() or id != id.strip_edges() or id.length() > MAX_MODEL_ID_CHARS or seen.has(id):
			continue
		var name = item.get("display_name", item.get("name"))
		# Prices are lowest offers, so do not add them to Orca's rate model.
		usable.append({
			"id": id,
			"name": name if typeof(name) == TYPE_STRING and not name.strip_edges().is_empty() else id,
			"context_window": ModelMetadata.bounded_endpoint_context(item.get("context_length")),
			"input_modalities": item.get("input_modalities", architecture.get("input_modalities"))
		})
		seen[id] = true
		if usable.size() == MAX_DISCOVERED_MODELS:
			break
	return super.normalize_models({"data": usable})


func _lists(values, wanted: String) -> bool:
	return typeof(values) in [TYPE_ARRAY, TYPE_PACKED_STRING_ARRAY] and wanted in values
