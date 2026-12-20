extends SceneTree

const Client = preload("res://addons/orca/scripts/api_client.gd")
const Zhipu = preload("res://addons/orca/scripts/providers/zhipu_provider.gd")
const Registry = preload("res://addons/orca/scripts/provider_registry.gd")
const Config = preload("res://addons/orca/scripts/config.gd")
const Controller = preload("res://addons/orca/scripts/agent_controller.gd")
const Probe = preload("res://addons/orca/scripts/agent_compatibility_probe.gd")
const Endpoint = preload("res://addons/orca/scripts/endpoint_policy.gd")
const Models = preload("res://addons/orca/scripts/provider_model_service.gd")
const Attachments = preload("res://addons/orca/scripts/image_attachments.gd")
const Capability = preload("res://addons/orca/scripts/image_capability.gd")
const Metadata = preload("res://addons/orca/scripts/model_metadata.gd")
const TOOLS := [{"type": "function", "function": {"name": "read_file", "description": "Synthetic saved-file read", "parameters": {"type": "object", "properties": {"path": {"type": "string"}}, "required": ["path"]}}}]
var failures := PackedStringArray()
var serial := 0
var base := OS.get_environment("ORCA_PROVIDER_FIXTURE_URL")


func _init() -> void: call_deferred("run")


func run() -> void:
	_contracts()
	if base.is_empty():
		_expect(false, "Fixture URL required; run dedicated_provider_transport_test.py")
	else:
		await _fixtures()
	for failure in failures: printerr(failure)
	print("zhipu_provider_integration_test: ", "PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)


func profile(scenario: String) -> Dictionary:
	return {"provider": "zhipu", "base_url": base + "/zhipu/" + scenario + "/v4", "api_key": "synthetic-fixture-key", "model": "glm-5.4", "reasoning_effort": "high", "api_mode": "chat_completions", "continuation_style": "standard", "confirmed_origin": Endpoint.inspect_base_url(base).get("origin", "")}


func _contracts() -> void:
	var provider := Zhipu.new()
	_expect(Registry.PROVIDER_IDS.count("zhipu") == 1 and Registry.infer_provider(Zhipu.BASE_URL + "/") == "zhipu", "registry/inference")
	_expect(provider.get_stream_decoder() == null, "standard SSE requires no decoder")
	var config := {"provider": "zhipu", "model": "glm-5.4", "base_url": Zhipu.BASE_URL, "api_key": "synthetic", "reasoning_effort": "default"}
	var controller := Controller.new()
	for id in Zhipu.AGENT_MODELS:
		config["model"] = id
		_expect(Config.official_agent_status("zhipu", config).get("enabled") == true and controller._profile_allows_tools(config), "exact official readiness: " + id)
	config["model"] = "glm-5.4-future"
	_expect(not controller._profile_allows_tools(config), "future IDs require probe")
	config["model"] = "glm-5.4"
	config["official_agent_enabled"] = false
	_expect(not controller._profile_allows_tools(config), "user opt-out")
	config.erase("official_agent_enabled")
	config["base_url"] = Zhipu.BASE_URL + "/other"
	_expect(not provider.supports_official_agent(config), "different official-origin path requires probe")
	config["base_url"] = "https://untrusted.example/v4"
	_expect(not provider.validate_config(config).is_empty(), "origin consent")
	config["base_url"] = Zhipu.BASE_URL
	for change in [{"model": "bad model\n"}, {"api_key": "bad\nkey"}, {"reasoning_effort": "medium"}, {"api_mode": "responses"}, {"continuation_style": "deepseek"}]:
		_expect(not provider.validate_config(config.merged(change, true)).is_empty(), "invalid config rejected")
	var source := [{"role": "user", "content": "inspect"}, {"role": "assistant", "content": "", "tool_calls": [{"id": "call", "type": "function", "function": {"name": "read_file", "arguments": "{}"}}]}, {"role": "tool", "tool_call_id": "call", "content": "source"}]
	Zhipu.seal_reasoning(source[1], "PRIVATE_THINKING", config)
	var original := source.duplicate(true)
	_expect(provider.prepare_messages(source, config)[1].get("reasoning_content") == "PRIVATE_THINKING" and source == original, "exact private replay on outgoing copy")
	for change in [{"model": "glm-5.3"}, {"api_key": "different"}, {"base_url": Zhipu.BASE_URL + "/other"}, {"reasoning_effort": "low"}, {"provider": "custom"}]:
		_expect(not JSON.stringify(provider.prepare_messages(source, config.merged(change, true))).contains("PRIVATE_THINKING"), "private trace cannot cross profile")
	var tampered := source.duplicate(true)
	tampered[1]["tool_calls"][0]["id"] = "changed"
	_expect(not JSON.stringify(provider.prepare_messages(tampered, config)).contains("PRIVATE_THINKING"), "changed call cannot replay private trace")
	source.append({"role": "user", "content": "next turn"})
	_expect(not JSON.stringify(provider.prepare_messages(source, config)).contains("PRIVATE_THINKING"), "old turns never replay reasoning")
	var dirty := [{"role": "assistant", "content": "visible", "reasoning_content": "PRIVATE_THINKING", "reasoning": "PRIVATE_THINKING", "reasoning_details": ["PRIVATE_THINKING"], "tool_calls": null}]
	_expect(not JSON.stringify(provider.sanitize_messages(dirty)).contains("PRIVATE_THINKING") and not provider.sanitize_messages(dirty)[0].has("tool_calls"), "legacy/null sanitation")
	controller.message_history = original
	controller._turn_provider_config = config
	controller._is_running = true
	_expect(not JSON.stringify(controller.snapshot_session_state()).contains("PRIVATE_THINKING"), "active reasoning never persists")
	controller._set_running(false)
	_expect(not JSON.stringify(controller.message_history).contains("PRIVATE_THINKING"), "terminal clears private trace")
	controller.free()
	var normalized := provider.normalize_models({"data": [{"id": "glm-5.4", "context_window": 200000, "capabilities": {"completion_chat": true, "vision": true, "function_calling": false}}, {"id": "glm-embedding"}, {"id": "glm-bad", "capabilities": {"completion_chat": "true"}}, {"id": "glm-manual"}]})
	_expect(normalized.size() == 2 and normalized.any(func(model): return model["id"] == "glm-5.4" and model["image_input"] and not model["function_calling"] and model["context_window"] == 200000), "bounded typed discovery and plain-ID fallback")
	var oversized := {"role": "assistant", "content": "", "tool_calls": original[1]["tool_calls"]}
	Zhipu.seal_reasoning(oversized, "x".repeat(Zhipu.MAX_REASONING_BYTES + 1), config)
	_expect(not oversized.has(Zhipu.PRIVATE_FIELD), "reasoning envelope bounded")


func _fixtures() -> void:
	var models := await discover("discovery")
	_expect(models.size() == 2 and models.any(func(model): return model["id"] == "glm-5.4" and model.get("image_input") == true), "HTTP discovery")
	_expect(Metadata.resolve("glm-5.4", profile("discovery")["base_url"]).get("context_window") == 200000 and not Metadata.resolve("glm-5.4", profile("other")["base_url"]).has("context_window"), "discovered context remains exact-endpoint scoped")
	_expect((await discover("empty")).is_empty() and Zhipu.new().definition()["manual_model"], "empty discovery retains manual entry")
	var messages := [{"role": "user", "content": "inspect"}]
	for index in 3:
		var result := await request("loop", messages, TOOLS)
		_expect(result.get("kind") == "completed", "tool continuation round " + str(index))
		if result.get("kind") != "completed": break
		var message: Dictionary = result["response"]["choices"][0]["message"]
		if index < 2:
			_expect(message.get("tool_calls", []).size() == 1 and message.has(Zhipu.PRIVATE_FIELD) and not message.has("reasoning_content"), "private bounded tool receipt")
			messages.append(message)
			messages.append({"role": "tool", "tool_call_id": "zhipu-call-" + str(index), "content": "saved script source"})
		else:
			_expect(message.get("content") == "Z.ai complete" and not message.has(Zhipu.PRIVATE_FIELD), "final answer discards private reasoning")
	for scenario in ["string", "json", "json_tool"]:
		var result := await request(scenario, [{"role": "user", "content": "hello"}], TOOLS if scenario == "json_tool" else [])
		_expect(result.get("kind") == "completed", "SSE/JSON completion: " + scenario)
		if scenario == "json_tool" and result.get("kind") == "completed":
			var continuation := [{"role": "user", "content": "hello"}, result["response"]["choices"][0]["message"], {"role": "tool", "tool_call_id": "json-call", "content": "source"}]
			result = await request(scenario, continuation, TOOLS)
			_expect(result.get("kind") == "completed" and not result["response"]["choices"][0]["message"].has(Zhipu.PRIVATE_FIELD), "JSON null-content tool receipt privately continues")
	for scenario in ["malformed", "incomplete", "hidden_only", "invalid_arguments", "invalid_delta", "length", "missing_finish", "error", "error_http", "json_bad_reasoning", "oversized", "json_oversized", "json_oversized_reasoning", "invalid_choices", "invalid_order"]:
		var result := await request(scenario, [{"role": "user", "content": "test"}], TOOLS)
		_expect(result.get("kind") == "failed" and not JSON.stringify(result).contains("PRIVATE_THINKING"), "malformed reply fails privately: " + scenario)
	for cancel in ["text", "thinking"]:
		var result := await request("cancel", [{"role": "user", "content": "stop"}], [], cancel)
		_expect(result.get("kind") == "cancelled" and not JSON.stringify(result).contains("PRIVATE_THINKING"), "Stop clears private " + cancel)
	var image := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	image.fill(Color.BLUE)
	var result := await request("image", [{"role": "user", "content": "inspect", "images": [Attachments.prepare_image(image)["image"]]}], [])
	_expect(result.get("kind") == "completed", "standard image_url projection")
	var probe := Probe.new()
	get_root().add_child(probe)
	var outcome := {}
	probe.probe_passed.connect(func(binding): outcome["binding"] = binding)
	probe.probe_failed.connect(func(_binding, error): outcome["error"] = error)
	probe.start_probe(profile("probe"))
	var deadline := Time.get_ticks_msec() + 10000
	while outcome.is_empty() and Time.get_ticks_msec() < deadline: await process_frame
	_expect(outcome.has("binding"), "two-step exact compatibility probe with private replay")
	probe.queue_free()
	await process_frame


func discover(scenario: String) -> Array:
	var service := Models.new()
	get_root().add_child(service)
	var outcome := {}
	service.models_loaded.connect(func(_provider, models, _cached): outcome["models"] = models)
	service.models_failed.connect(func(_provider, _error): outcome["failed"] = true)
	service.fetch_models("zhipu", profile(scenario))
	var deadline := Time.get_ticks_msec() + 10000
	while outcome.is_empty() and Time.get_ticks_msec() < deadline: await process_frame
	_expect(not outcome.is_empty(), "discovery terminal")
	service.cancel()
	service.queue_free()
	await process_frame
	return outcome.get("models", [])


func request(scenario: String, messages: Array, tools: Array, cancel: String = "") -> Dictionary:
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
	var config := profile(scenario)
	config["_orca_chat_turn"] = scenario
	if scenario == "image": config["image_input_override"] = {"binding": Capability.binding(config), "enabled": true}
	var original := messages.duplicate(true)
	client.send_chat_completion(messages, tools, config, {Client.LIFECYCLE_REQUEST_ID_OPTION: id})
	var deadline := Time.get_ticks_msec() + 10000
	while result.is_empty() and Time.get_ticks_msec() < deadline:
		if cancel == "thinking" and not client._reasoning_content.is_empty(): client.cancel_request()
		await process_frame
	if result.is_empty():
		_expect(false, "request deadline: " + scenario)
		client.cancel_request()
	await process_frame
	_expect(terminals["count"] == 1 and not client.is_requesting() and client._http_client == null and client._reasoning_content.is_empty() and client._reasoning_details.is_empty(), "single terminal/cleared transport: " + scenario)
	_expect(messages == original and not visible["text"].contains("PRIVATE_THINKING"), "canonical history preserved; reasoning invisible")
	result["visible"] = visible["text"]
	client.queue_free()
	await process_frame
	return result


func _expect(condition: bool, message: String) -> void:
	if not condition: failures.append(message)
