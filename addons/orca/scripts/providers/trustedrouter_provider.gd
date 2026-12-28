@tool
extends "res://addons/orca/scripts/providers/provider_base.gd"


func definition() -> Dictionary:
	return {
		"id": "trustedrouter",
		"name": "TrustedRouter",
		"base_url": "https://api.trustedrouter.com/v1",
		"key_label": "TrustedRouter API Key",
		"key_url": "https://trustedrouter.com/console/api-keys?utm_source=orca",
		"default_model": "trustedrouter/auto",
		"model_discovery": true,
		"manual_model": true,
		"description": "Many providers through attested, encrypted gateways"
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


func apply_chat_options(body: Dictionary, effort: String) -> void:
	if effort == "off":
		body["reasoning_effort"] = "none"
	elif not effort.is_empty() and effort != "default":
		body["reasoning_effort"] = effort


func normalize_models(response) -> Array[Dictionary]:
	if typeof(response) != TYPE_DICTIONARY or typeof(response.get("data")) != TYPE_ARRAY:
		return []
	# The list also has image, audio, embedding and tool-less models. Leave them
	# out before the shared limits, which would otherwise cut off usable ones.
	var usable: Array = []
	var by_id := {}
	for item in response["data"]:
		if typeof(item) != TYPE_DICTIONARY or not _lists(item.get("supported_parameters"), "tools"):
			continue
		var architecture = item.get("architecture")
		if typeof(architecture) != TYPE_DICTIONARY or not _lists(architecture.get("output_modalities"), "text"):
			continue
		usable.append(item)
		by_id[str(item.get("id", ""))] = item
	var models := super.normalize_models({"data": usable})
	for model in models:
		var item: Dictionary = by_id.get(model["id"], {})
		var context = item.get("context_length")
		if typeof(context) in [TYPE_INT, TYPE_FLOAT] and context > 0:
			model["context_window"] = int(context)
		# Routing aliases list a price range. The model that answers sets the price.
		var pricing = item.get("pricing")
		if typeof(pricing) == TYPE_DICTIONARY and not pricing.has("prompt_max"):
			model["input_per_million"] = _per_token_to_million(pricing.get("prompt"))
			model["output_per_million"] = _per_token_to_million(pricing.get("completion"))
		model["efforts"] = _verified_efforts(item.get("trustedrouter"))
		var reasoning = item.get("reasoning")
		if typeof(reasoning) == TYPE_DICTIONARY and _lists(model["efforts"], str(reasoning.get("default_effort"))):
			model["default_effort"] = str(reasoning["default_effort"])
	return models


func _verified_efforts(details) -> PackedStringArray:
	# Some models refuse a level they do not list, so offer only verified ones.
	var efforts := PackedStringArray()
	var capabilities = details.get("capabilities") if typeof(details) == TYPE_DICTIONARY else null
	var levels = capabilities.get("reasoning_effort") if typeof(capabilities) == TYPE_DICTIONARY else null
	if typeof(levels) != TYPE_ARRAY:
		return efforts
	for level in levels.slice(0, MAX_MODEL_EFFORTS):
		if typeof(level) == TYPE_STRING and not level.is_empty() and level.length() <= MAX_MODEL_EFFORT_CHARS:
			efforts.append("off" if level == "none" else level)
	return efforts


func _lists(values, wanted: String) -> bool:
	return typeof(values) in [TYPE_ARRAY, TYPE_PACKED_STRING_ARRAY] and wanted in values


func _per_token_to_million(value) -> float:
	var rendered := str(value)
	return rendered.to_float() * 1000000.0 if rendered.is_valid_float() else -1.0
