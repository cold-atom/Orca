@tool
extends "res://tests/editor_test_case.gd"

const Settings = preload("res://addons/orca/scripts/settings_view.gd")
const Config = preload("res://addons/orca/scripts/config.gd")
const Zhipu = preload("res://addons/orca/scripts/providers/zhipu_provider.gd")
const Client = preload("res://addons/orca/scripts/api_client.gd")
const Controller = preload("res://addons/orca/scripts/agent_controller.gd")
const Localization = preload("res://addons/orca/scripts/localization.gd")
const Metrics = preload("res://addons/orca/scripts/ui_metrics.gd")
var failures := PackedStringArray()


func _init() -> void: call_deferred("run")


func run() -> void:
	for frame in 30: await process_frame
	var view := Settings.new()
	view.size = Metrics.scaled_vector(Vector2(300, 680))
	get_root().add_child(view)
	await process_frame
	_expect(range(view.provider_selector.item_count).any(func(index): return view.provider_selector.get_item_metadata(index) == "zhipu"), "Z.ai appears in actual Settings picker")
	view._load_provider("zhipu")
	var restart := OS.get_environment("ORCA_ZHIPU_EDITOR_PHASE") == "restart"
	if restart:
		_expect(view.api_key_input.text == "synthetic-fixture-key" and view._selected_model == "glm-5.4" and view._selected_effort == "high" and view.custom_url_input.text == Zhipu.BASE_URL, "key/model/effort/official route survive real restart")
		_expect(not view.agent_enable_toggle.button_pressed and Config.get_provider_config("zhipu").get("official_agent_enabled") == false, "official opt-out survives restart")
	else:
		await _exercise(view)
	view.queue_free()
	for frame in 10: await process_frame
	for failure in failures: printerr(failure)
	print("zhipu_provider_editor_test: ", "PASS" if failures.is_empty() else "FAIL", " (", "restart" if restart else "exercise", ")")
	quit(0 if failures.is_empty() else 1)


func _exercise(view) -> void:
	var base := OS.get_environment("ORCA_PROVIDER_FIXTURE_URL") + "/zhipu/discovery/v4"
	_expect(base.begins_with("http://127.0.0.1:"), "isolated HTTP fixture")
	view.api_key_input.text = "synthetic-fixture-key"
	view._on_manual_model_changed("glm-5.4")
	_expect(_efforts(view) == ["default", "low", "high", "max"], "manual GLM-5.4 efforts match documented model contract")
	view._selected_effort = "high"
	view._sync_agent_compatibility()
	var controller := Controller.new()
	_expect(view.agent_enable_toggle.button_pressed and not view.agent_probe_button.visible and controller._profile_allows_tools(view._current_form_config()), "official UI/controller readiness agree")
	view.custom_url_input.text = base
	view._on_custom_url_changed(base)
	var discovery := {}
	view._model_service.models_loaded.connect(func(provider, models, cached): discovery.merge({"provider": provider, "models": models, "cached": cached}))
	view._model_service.models_failed.connect(func(_provider, _error): discovery["failed"] = true)
	view._refresh_models()
	var deadline := Time.get_ticks_msec() + 10000
	while discovery.is_empty() and Time.get_ticks_msec() < deadline: await process_frame
	_expect(discovery.get("provider") == "zhipu" and discovery.get("models", []).size() == 2 and view.model_selector.item_count >= 2, "real discovery populates Settings")
	var config: Dictionary = view._current_form_config()
	config["base_url"] = base.trim_suffix("/discovery/v4") + "/string/v4"
	await _chat(config)
	view._on_manual_model_changed("glm-unknown")
	_expect(_efforts(view) == ["default"], "unknown manual IDs have Provider default only")
	view._on_manual_model_changed("glm-5.4")
	view._selected_effort = "high"
	view.custom_url_input.text = Zhipu.BASE_URL
	view._on_custom_url_changed(Zhipu.BASE_URL)
	view._sync_agent_compatibility()
	view._on_agent_enable_toggled(false)
	view._save_current_profile()
	var saved := Config.get_provider_config("zhipu")
	view._load_provider("openai")
	_expect(view.api_key_input.text != "synthetic-fixture-key", "credentials isolated from OpenAI")
	view._load_provider("zhipu")
	_expect(Config.get_provider_config("zhipu") == saved and view._selected_effort == "high", "provider switching preserves profile")
	var fingerprint := "synthetic-fixture-key".sha256_text().left(16)
	Config.set_cached_provider_models("zhipu", Zhipu.BASE_URL + "/models", [{"id": "glm-5.4", "function_calling": false}], fingerprint)
	_expect(not Zhipu.new().supports_official_agent(saved), "negative discovery blocks official tools")
	_expect(not Zhipu.new().validate_config(saved.merged({"agent_tools_requested": true}, true)).is_empty(), "negative discovery rejects tool dispatch")
	var denied_client := Client.new()
	get_root().add_child(denied_client)
	var denied := {}
	denied_client.request_failed.connect(func(_id, error): denied["error"] = error)
	denied_client.send_chat_completion([{"role": "user", "content": "inspect"}], [{"type": "function", "function": {"name": "read_file", "parameters": {"type": "object"}}}], saved)
	_expect(denied.get("error", {}).get("category") == "configuration" and not denied_client.is_requesting(), "actual transport denies negative discovery before HTTP")
	denied_client.queue_free()
	await process_frame
	Config.set_cached_provider_models("zhipu", Zhipu.BASE_URL + "/models", [], fingerprint)
	for locale in Localization.LOCALES:
		Localization.select_language(locale)
		for frame in 6: await process_frame
		_expect(view.get_combined_minimum_size().x <= Metrics.scaled(300), "narrow Settings: " + locale)
	Localization.select_language("en")
	controller.free()


func _chat(config: Dictionary) -> void:
	var client := Client.new()
	get_root().add_child(client)
	var outcome := {}
	var visible := {"text": ""}
	client.stream_delta.connect(func(_id, text): visible["text"] += text)
	client.request_completed.connect(func(_id, response): outcome["response"] = response)
	client.request_failed.connect(func(_id, _error): outcome["failed"] = true)
	client.send_chat_completion([{"role": "user", "content": "hello"}], [], config)
	var deadline := Time.get_ticks_msec() + 10000
	while outcome.is_empty() and Time.get_ticks_msec() < deadline: await process_frame
	_expect(outcome.has("response") and visible["text"] == "Z.ai complete" and not JSON.stringify(outcome).contains("PRIVATE_THINKING"), "real editor streams only visible text")
	client.cancel_request()
	_expect(client._reasoning_content.is_empty(), "private transport state cleared")
	client.queue_free()
	await process_frame


func _efforts(view) -> Array:
	var result: Array = []
	for index in view.effort_selector.item_count: result.append(view.effort_selector.get_item_metadata(index))
	return result


func _expect(condition: bool, message: String) -> void:
	if not condition: failures.append(message)
