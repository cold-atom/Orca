@tool
extends "res://tests/editor_test_case.gd"

const Settings = preload("res://addons/orca/scripts/settings_view.gd")
const Config = preload("res://addons/orca/scripts/config.gd")
const Mistral = preload("res://addons/orca/scripts/providers/mistral_provider.gd")
const Client = preload("res://addons/orca/scripts/api_client.gd")
const Controller = preload("res://addons/orca/scripts/agent_controller.gd")
const Models = preload("res://addons/orca/scripts/provider_model_service.gd")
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
	_expect(range(view.provider_selector.item_count).any(func(index): return view.provider_selector.get_item_metadata(index) == "mistral"), "Mistral appears in actual Settings picker")
	view._load_provider("mistral")
	var restart := OS.get_environment("ORCA_MISTRAL_EDITOR_PHASE") == "restart"
	if restart:
		_expect(view.api_key_input.text == "synthetic-fixture-key" and view._selected_model == "mistral-large-4-0" and view._selected_effort == "medium" and view.custom_url_input.text == Mistral.BASE_URL, "key/model/effort/official URL survive a real editor restart")
		_expect(not view.agent_enable_toggle.button_pressed and Config.get_provider_config("mistral").get("official_agent_enabled") == false, "official opt-out survives restart")
	else:
		await _exercise(view)
	if OS.get_environment("ORCA_MISTRAL_LIVE_KEY").is_empty():
		print("MISTRAL_EDITOR_LIVE: SKIP (ORCA_MISTRAL_LIVE_KEY is unset)")
	elif not restart:
		var before := failures.size()
		for model in ["mistral-small-2603", "mistral-large-4-0"]:
			var config := {"provider": "mistral", "model": model, "base_url": Mistral.BASE_URL, "api_key": OS.get_environment("ORCA_MISTRAL_LIVE_KEY"), "reasoning_effort": "high"}
			await _chat(config, true)
		print("MISTRAL_EDITOR_LIVE: ", "PASS" if failures.size() == before else "FAIL")
	view.queue_free()
	for frame in 10: await process_frame
	for failure in failures: printerr(failure)
	print("mistral_provider_editor_test: ", "PASS" if failures.is_empty() else "FAIL", " (", "restart" if restart else "exercise", ")")
	quit(0 if failures.is_empty() else 1)


func _exercise(view) -> void:
	var base := OS.get_environment("ORCA_PROVIDER_FIXTURE_URL") + "/mistral/discovery/v1"
	_expect(base.begins_with("http://127.0.0.1:"), "editor uses the isolated HTTP fixture")
	view.api_key_input.text = "synthetic-fixture-key"
	view._on_manual_model_changed("mistral-small-2603")
	_expect(_efforts(view) == ["default", "none", "high"], "manual Small 4 uses documented effort values without discovery")
	view._selected_effort = "high"
	view._sync_agent_compatibility()
	var controller := Controller.new()
	_expect(view.agent_enable_toggle.button_pressed and not view.agent_probe_button.visible and controller._profile_allows_tools(view._current_form_config()), "official UI/controller automatic readiness agree")
	view.custom_url_input.text = base
	view._on_custom_url_changed(base)
	var discovery := {}
	view._model_service.models_loaded.connect(func(provider, models, cached): discovery.merge({"provider": provider, "models": models, "cached": cached}))
	view._model_service.models_failed.connect(func(_provider, _error): discovery["failed"] = true)
	view._refresh_models()
	var deadline := Time.get_ticks_msec() + 10000
	while discovery.is_empty() and Time.get_ticks_msec() < deadline: await process_frame
	_expect(discovery.get("provider") == "mistral" and discovery.get("models", []).size() == 3 and view.model_selector.item_count >= 3, "real discovery populates Settings dropdown")
	var config: Dictionary = view._current_form_config()
	config["base_url"] = base.trim_suffix("/discovery/v1") + "/array/v1"
	await _chat(config)
	view._on_manual_model_changed("mistral-large-4-0")
	_expect(_efforts(view) == ["default", "low", "medium", "high"], "Large 4 never offers None or API-wide unsupported levels")
	view._selected_effort = "medium"
	view.custom_url_input.text = Mistral.BASE_URL
	view._on_custom_url_changed(Mistral.BASE_URL)
	view._sync_agent_compatibility()
	view._on_agent_enable_toggled(false)
	view._save_current_profile()
	var saved := Config.get_provider_config("mistral")
	view._load_provider("openai")
	_expect(view.api_key_input.text != "synthetic-fixture-key", "provider credential isolation")
	view._load_provider("mistral")
	_expect(Config.get_provider_config("mistral") == saved and view._selected_effort == "medium", "switching providers preserves Mistral profile")
	# Exact endpoint+credential discovery can deny function calls, never grant
	# tools. Malformed positive metadata does not expand AGENT_MODELS.
	var provider := Mistral.new()
	var fingerprint := "synthetic-fixture-key".sha256_text().left(16)
	Config.set_cached_provider_models("mistral", Mistral.BASE_URL + "/models", [{"id": "mistral-large-4-0", "function_calling": false, "reasoning": true}], fingerprint)
	_expect(not provider.supports_official_agent(saved), "negative discovered function support blocks automatic readiness")
	var with_tools := saved.merged({"agent_tools_requested": true}, true)
	_expect(not provider.validate_config(with_tools).is_empty(), "known no-function models reject tool requests")
	var service := Models.new()
	var cached := service._sanitize_cached_models([{ "id": "typed-fixture", "reasoning": true, "function_calling": false }, { "id": "malformed-fixture", "reasoning": "true", "function_calling": 1 }])
	service.free()
	_expect(cached[0].get("reasoning") == true and cached[0].get("function_calling") == false and not cached[1].has("reasoning") and not cached[1].has("function_calling"), "cache retains only typed capability fields")
	Config.set_cached_provider_models("mistral", Mistral.BASE_URL + "/models", [], fingerprint)
	for locale in Localization.LOCALES:
		Localization.select_language(locale)
		for frame in 6: await process_frame
		_expect(view.get_combined_minimum_size().x <= Metrics.scaled(300), "Mistral Settings fits narrow dock: " + locale)
	Localization.select_language("en")
	controller.free()


func _chat(config: Dictionary, live: bool = false) -> void:
	var client := Client.new()
	get_root().add_child(client)
	var outcome := {}
	var visible := {"text": ""}
	client.stream_delta.connect(func(_id, text): visible["text"] += text)
	client.request_completed.connect(func(_id, response): outcome["response"] = response)
	client.request_failed.connect(func(_id, _error): outcome["failed"] = true)
	client.send_chat_completion([{"role": "user", "content": "What is 17 * 23? Reply briefly."}], [], config)
	var deadline := Time.get_ticks_msec() + (90000 if live else 10000)
	while outcome.is_empty() and Time.get_ticks_msec() < deadline: await process_frame
	_expect(outcome.has("response") and not visible["text"].is_empty() and not JSON.stringify(outcome).contains("PRIVATE_THINKING"), "basic chat streams privately in the real editor lifecycle")
	if not live: _expect(visible["text"] == "Mistral complete", "editor sees only final text chunks")
	client.cancel_request()
	_expect(client._mistral_decoder == null, "editor transport clears private decoder")
	client.queue_free()
	await process_frame


func _efforts(view) -> Array:
	var result: Array = []
	for index in view.effort_selector.item_count: result.append(view.effort_selector.get_item_metadata(index))
	return result


func _expect(condition: bool, message: String) -> void:
	if not condition: failures.append(message)
