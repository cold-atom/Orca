extends SceneTree

const Client = preload("res://addons/orca/scripts/api_client.gd")
const Mistral = preload("res://addons/orca/scripts/providers/mistral_provider.gd")
const Decoder = preload("res://addons/orca/scripts/mistral_stream_decoder.gd")
const Registry = preload("res://addons/orca/scripts/provider_registry.gd")
const Config = preload("res://addons/orca/scripts/config.gd")
const Controller = preload("res://addons/orca/scripts/agent_controller.gd")
const Probe = preload("res://addons/orca/scripts/agent_compatibility_probe.gd")
const Endpoint = preload("res://addons/orca/scripts/endpoint_policy.gd")
const Models = preload("res://addons/orca/scripts/provider_model_service.gd")
const Attachments = preload("res://addons/orca/scripts/image_attachments.gd")
const Capability = preload("res://addons/orca/scripts/image_capability.gd")
const Metadata = preload("res://addons/orca/scripts/model_metadata.gd")
const TOOLS := [{"type": "function", "function": {"name": "read_file", "description": "Synthetic read; return the supplied path", "parameters": {"type": "object", "properties": {"path": {"type": "string"}}, "required": ["path"]}}}]
var failures := PackedStringArray()
var serial := 0
var base := OS.get_environment("ORCA_PROVIDER_FIXTURE_URL")
var live := false


func _init() -> void: call_deferred("run")


func run() -> void:
	_contracts()
	if base.is_empty():
		_expect(false, "Fixture URL is required; run dedicated_provider_transport_test.py")
	else:
		await _fixtures()
	print("MISTRAL_FIXTURE: ", "PASS" if failures.is_empty() else "FAIL")
	if OS.get_environment("ORCA_MISTRAL_LIVE_KEY").is_empty():
		print("MISTRAL_LIVE: SKIP (ORCA_MISTRAL_LIVE_KEY is unset)")
	else:
		live = true
		var before := failures.size()
		await _live()
		print("MISTRAL_LIVE: ", "PASS" if failures.size() == before else "FAIL")
	for failure in failures: printerr(failure)
	print("mistral_provider_integration_test: ", "PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)


func profile(scenario: String, model: String = "mistral-small-2603", effort: String = "high") -> Dictionary:
	return {"provider": "mistral", "base_url": Mistral.BASE_URL if live else base + "/mistral/" + scenario + "/v1", "api_key": OS.get_environment("ORCA_MISTRAL_LIVE_KEY") if live else "synthetic-fixture-key", "model": model, "reasoning_effort": effort, "api_mode": "chat_completions", "continuation_style": "standard", "confirmed_origin": "" if live else Endpoint.inspect_base_url(base).get("origin", "")}


func _contracts() -> void:
	var provider := Mistral.new()
	_expect(Registry.PROVIDER_IDS.count("mistral") == 1 and Registry.infer_provider(Mistral.BASE_URL + "/") == "mistral", "Mistral registry and inference")
	var config := {"provider": "mistral", "model": "mistral-small-2603", "base_url": Mistral.BASE_URL, "api_key": "synthetic", "reasoning_effort": "high"}
	var controller := Controller.new()
	for id in Mistral.AGENT_MODELS:
		config["model"] = id
		_expect(Config.official_agent_status("mistral", config).get("enabled") == true and controller._profile_allows_tools(config), "automatic official readiness: " + id)
	config["official_agent_enabled"] = false
	_expect(not controller._profile_allows_tools(config), "official opt-out")
	config.erase("official_agent_enabled")
	for id in ["mistral-large-latest", "unknown-model", "mistral-small-2603-future"]:
		config["model"] = id
		_expect(not controller._profile_allows_tools(config), "unlisted IDs cannot inherit readiness")
	config["model"] = "mistral-small-2603"
	config["base_url"] = "https://api.mistral.ai/other/v1"
	config["confirmed_origin"] = "https://api.mistral.ai:443"
	_expect(not provider.supports_official_agent(config) and not controller._profile_allows_tools(config), "same-origin different route still requires exact probe")
	config["base_url"] = "https://untrusted.example/v1"
	_expect(not provider.validate_config(config).is_empty(), "remote override needs exact-origin consent")
	config["base_url"] = Mistral.BASE_URL
	config["model"] = "bad model\n"
	_expect(not provider.validate_config(config).is_empty(), "invalid model ID rejected")
	config["model"] = "mistral-large-4-0"
	config["reasoning_effort"] = "none"
	_expect(not provider.validate_config(config).is_empty(), "Large 4 rejects None")
	controller.free()
	var source := [{"role": "assistant", "content": [{"type": "thinking", "thinking": [{"type": "text", "text": "PRIVATE_THINKING"}]}, {"type": "text", "text": "visible"}], "reasoning_content": "PRIVATE_THINKING", "reasoning": "PRIVATE_THINKING", "reasoning_details": ["PRIVATE_THINKING"], "tool_calls": null}]
	var original := source.duplicate(true)
	_expect(not JSON.stringify(provider.sanitize_messages(source)).contains("PRIVATE_THINKING") and source == original, "outgoing sanitation deep copies and removes structured/legacy reasoning")
	var decoder := Decoder.new()
	var huge := "x".repeat(Decoder.MAX_STREAM_BYTES + 1)
	for content in [huge, [{"type": "thinking", "thinking": [{"type": "text", "text": huge}]}]]:
		var result := decoder.normalize_json_message({"content": content})
		_expect(not result.get("success") and result.get("category") == "response_limit" and decoder._thinking.is_empty(), "text/thinking bound clears private state")
		decoder.clear()
	var result := decoder.normalize_json_message({"tool_calls": [{"index": 0, "function": {"arguments": huge}}]})
	_expect(not result.get("success") and result.get("category") == "response_limit", "tool stream is bounded")
	decoder.clear()
	result = decoder.normalize_json_message({"content": [{"type": "thinking", "thinking": [{"type": "unknown", "text": "PRIVATE_THINKING"}]}]})
	_expect(not result.get("success") and not JSON.stringify(result).contains("PRIVATE_THINKING"), "malformed private chunks fail without echo")
	Metadata.set_runtime_metadata("mistral", "catalog-fixture", {"input_per_million": 0.15, "output_per_million": 0.6})
	var normalized := provider.normalize_models({"data": [{"id": "catalog-fixture", "capabilities": {"completion_chat": true, "function_calling": false, "vision": true, "reasoning": true}, "max_context_length": 256000}, {"id": "embed", "capabilities": {"completion_chat": false}}, {"id": "malformed", "capabilities": {"completion_chat": "true"}}]})
	_expect(normalized.size() == 1 and normalized[0].get("input_per_million") == 0.15 and normalized[0].get("efforts").is_empty() and normalized[0].get("function_calling") == false, "typed discovery filters and catalog prices; reasoning flag cannot grant effort")
	Metadata.remove_runtime_metadata("mistral", "catalog-fixture")


func _fixtures() -> void:
	var models := await discover(profile("discovery"))
	_expect(models.size() == 3 and models.any(func(model): return model.get("id") == "mistral-small-2603" and model.get("image_input") == true and model.get("reasoning") == true and model.get("context_window") == 256000), "HTTP discovery filters capability fields and preserves exact IDs")
	var messages := [{"role": "system", "content": "Synthetic context"}, {"role": "user", "content": "inspect"}]
	var result := await request("loop", messages, TOOLS)
	_expect(result.get("kind") == "completed", "fragmented structured tool stream completes")
	if result.get("kind") == "completed":
		var message: Dictionary = result["response"]["choices"][0]["message"]
		_expect(message.get("tool_calls", []).size() == 1 and message["tool_calls"][0]["function"]["arguments"] == "{\"path\":\"res://player.gd\"}", "tool arguments and IDs reconstruct exactly")
		messages.append(message)
		messages.append({"role": "tool", "tool_call_id": "mistral-call", "content": "saved script source"})
		result = await request("loop", messages, TOOLS)
		_expect(_content(result) == "Mistral complete", "matching tool continuation completes without reasoning replay")
	for scenario in ["array", "string", "json", "json_string", "usage_retry"]:
		result = await request(scenario, [{"role": "user", "content": "hello"}], [])
		_expect(_content(result) == "Mistral complete", "array/string/null-tool/JSON/retry response: " + scenario)
		if scenario not in ["json", "json_string"]: _expect(result.get("visible") == "Mistral complete", "only text is visible: " + scenario)
	result = await request("string", [{"role": "user", "content": "switch"}], [], "", "mistral-large-4-0", "low")
	_expect(_content(result) == "Mistral complete", "profile model/effort switch")
	for scenario in ["malformed", "incomplete", "hidden_only", "invalid_tool", "invalid_arguments", "missing_finish", "invalid_delta", "length", "error", "error_http", "json_malformed"]:
		result = await request(scenario, [{"role": "user", "content": "test"}], TOOLS)
		_expect(result.get("kind") == "failed", "malformed/incomplete response rejected: " + scenario)
		if scenario == "hidden_only": _expect(result.get("error", {}).get("partial_response") == true, "hidden-only progress counts as partial")
	for cancel in ["text", "thinking"]:
		result = await request("cancel", [{"role": "user", "content": "stop"}], [], cancel)
		_expect(result.get("kind") == "cancelled", "Stop during " + cancel)
	var image := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	image.fill(Color.BLUE)
	var image_source := [{"role": "user", "content": "Inspect image", "images": [Attachments.prepare_image(image)["image"]]}]
	var original := image_source.duplicate(true)
	result = await request("image", image_source, [])
	_expect(_content(result) == "Mistral complete" and image_source == original, "vision request preserves canonical image")
	var probe := Probe.new()
	get_root().add_child(probe)
	var outcome := {}
	probe.probe_passed.connect(func(binding): outcome["binding"] = binding)
	probe.probe_failed.connect(func(_binding, error): outcome["error"] = error)
	probe.start_probe(profile("probe"))
	var deadline := Time.get_ticks_msec() + 10000
	while outcome.is_empty() and Time.get_ticks_msec() < deadline: await process_frame
	_expect(outcome.has("binding"), "exact two-request Mistral compatibility probe")
	probe.queue_free()
	await process_frame


func discover(config: Dictionary) -> Array:
	var service := Models.new()
	get_root().add_child(service)
	var outcome := {}
	service.models_loaded.connect(func(_provider, models, _cached): outcome["models"] = models)
	service.models_failed.connect(func(_provider, _error): outcome["failed"] = true)
	service.fetch_models("mistral", config)
	var deadline := Time.get_ticks_msec() + (60000 if live else 10000)
	while outcome.is_empty() and Time.get_ticks_msec() < deadline: await process_frame
	service.cancel()
	service.queue_free()
	await process_frame
	return outcome.get("models", [])


func request(scenario: String, messages: Array, tools: Array, cancel: String = "", model: String = "mistral-small-2603", effort: String = "high") -> Dictionary:
	serial += 1
	var id := serial
	var client := Client.new()
	get_root().add_child(client)
	var result := {}
	var terminals := {"count": 0}
	var visible := {"text": ""}
	client.request_completed.connect(func(request_id, response):
		_expect(request_id == id, "completion identity")
		terminals["count"] += 1
		result.merge({"kind": "completed", "response": response}))
	client.request_failed.connect(func(request_id, error):
		_expect(request_id == id, "error identity")
		terminals["count"] += 1
		result.merge({"kind": "failed", "error": error}))
	client.request_cancelled.connect(func(request_id):
		_expect(request_id == id, "Stop identity")
		terminals["count"] += 1
		result["kind"] = "cancelled")
	client.stream_delta.connect(func(request_id, text):
		_expect(request_id == id, "stream identity")
		visible["text"] += text
		if cancel == "text": client.cancel_request())
	var config := profile(scenario, model, effort)
	if scenario == "image": config["image_input_override"] = {"binding": Capability.binding(config), "enabled": true}
	client.send_chat_completion(messages, tools, config, {Client.LIFECYCLE_REQUEST_ID_OPTION: id})
	var deadline := Time.get_ticks_msec() + (90000 if live else 10000)
	while result.is_empty() and Time.get_ticks_msec() < deadline:
		if cancel == "thinking" and client._mistral_decoder != null and client._mistral_decoder.has_reasoning_content(): client.cancel_request()
		await process_frame
	if result.is_empty():
		_expect(false, "request deadline: " + scenario)
		client.cancel_request()
	await process_frame
	_expect(terminals["count"] == 1 and not client.is_requesting() and client._http_client == null and client._mistral_decoder == null, "exactly one terminal and cleared private state: " + scenario)
	result["visible"] = visible["text"]
	_expect(not JSON.stringify(result).contains("PRIVATE_THINKING"), "thinking never leaves transport: " + scenario)
	client.queue_free()
	await process_frame
	return result


func _live() -> void:
	# Fixtures always exercise malformed/provider-error replies. A real service
	# cannot be asked to produce malformed SSE; live acceptance covers its valid
	# discovery, string/structured/tool/image contracts and actual cancellation.
	var models := await discover(profile("discovery"))
	_expect(not models.is_empty(), "live discovery")
	for model in ["mistral-small-2603", "mistral-large-4-0"]:
		for effort in (["none", "high"] if model == "mistral-small-2603" else ["low", "high"]):
			var result := await request("live", [{"role": "user", "content": "What is 17 * 23? Reply briefly."}], [], "", model, effort)
			_expect(result.get("kind") == "completed" and not _content(result).is_empty(), "live completion: " + model + " " + effort)
		var messages := [{"role": "user", "content": "Call read_file exactly once with path res://player.gd. After its result, answer briefly."}]
		var result := await request("loop", messages, TOOLS, "", model)
		_expect(result.get("kind") == "completed" and result.get("response", {}).get("choices", [{}])[0].get("message", {}).get("tool_calls", []).size() == 1, "live tool call: " + model)
		if result.get("kind") == "completed":
			var message: Dictionary = result["response"]["choices"][0]["message"]
			messages.append(message)
			for call in message.get("tool_calls", []): messages.append({"role": "tool", "tool_call_id": call["id"], "content": "Synthetic saved source: extends Node"})
			result = await request("loop", messages, TOOLS, "", model)
			_expect(result.get("kind") == "completed", "live matching continuation: " + model)
	var image := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	image.fill(Color.BLUE)
	var result := await request("image", [{"role": "user", "content": "Name the image color briefly.", "images": [Attachments.prepare_image(image)["image"]]}], [])
	_expect(result.get("kind") == "completed", "live vision")
	result = await request("cancel", [{"role": "user", "content": "Explain the proof of the prime number theorem in detail."}], [], "thinking")
	_expect(result.get("kind") == "cancelled", "live Stop during thinking")


func _content(result: Dictionary) -> String:
	return str(result.get("response", {}).get("choices", [{}])[0].get("message", {}).get("content", ""))


func _expect(condition: bool, message: String) -> void:
	if not condition: failures.append(message)
