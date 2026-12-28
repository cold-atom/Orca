@tool
extends "res://addons/orca/scripts/providers/provider_base.gd"


func definition() -> Dictionary:
	return {
		"id": "martllm",
		"name": "MartLLM",
		"base_url": "https://api.martllm.com/v1",
		"key_label": "MartLLM API Key",
		"key_url": "https://martllm.com/signup?ref=agent:orca&next=/dashboard/keys",
		"default_model": "deepseek/deepseek-v4-pro",
		"model_discovery": true,
		"manual_model": true,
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


func normalize_models(response) -> Array[Dictionary]:
	if typeof(response) != TYPE_DICTIONARY or typeof(response.get("data")) != TYPE_ARRAY:
		return []
	# The list also has image, video, speech and tool-less models. Leave them
	# out before the shared limits, which would otherwise cut off usable ones.
	var usable: Array = []
	var by_id := {}
	for item in response["data"]:
		if typeof(item) != TYPE_DICTIONARY or not _lists(item.get("supported_parameters"), "tools"):
			continue
		var architecture = item.get("architecture")
		if typeof(architecture) != TYPE_DICTIONARY or not _lists(architecture.get("output_modalities"), "text"):
			continue
		# MartLLM names a model in display_name; the shared code reads name.
		var named: Dictionary = item.duplicate()
		if not named.has("name") and typeof(item.get("display_name")) == TYPE_STRING:
			named["name"] = item["display_name"]
		usable.append(named)
		by_id[str(item.get("id", "")).strip_edges()] = item
	var models := super.normalize_models({"data": usable})
	for model in models:
		var item: Dictionary = by_id.get(model["id"], {})
		var context = item.get("context_length")
		if typeof(context) in [TYPE_INT, TYPE_FLOAT] and context > 0:
			model["context_window"] = int(context)
		# Listed prices are the cheapest offer at that moment, not what a call
		# will cost, so rates stay unavailable rather than look exact.
	return models


func _lists(values, wanted: String) -> bool:
	return typeof(values) in [TYPE_ARRAY, TYPE_PACKED_STRING_ARRAY] and wanted in values
