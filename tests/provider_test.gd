extends SceneTree

const ModelCatalogService = preload("res://addons/orca/scripts/model_catalog_service.gd")
const ModelMetadata = preload("res://addons/orca/scripts/model_metadata.gd")
const ProviderBase = preload("res://addons/orca/scripts/providers/provider_base.gd")
const ProviderModelService = preload("res://addons/orca/scripts/provider_model_service.gd")
const ProviderRegistry = preload("res://addons/orca/scripts/provider_registry.gd")
const Config = preload("res://addons/orca/scripts/config.gd")
const ContextBudget = preload("res://addons/orca/scripts/context_budget.gd")
const AnalyticsSummary = preload("res://addons/orca/scripts/analytics_summary.gd")
const ApiClient = preload("res://addons/orca/scripts/api_client.gd")
const ChatContinuation = preload("res://addons/orca/scripts/chat_continuation.gd")
const CloudProvider = preload("res://addons/orca/scripts/providers/orca_cloud_provider.gd")

var _failures := PackedStringArray()


func _init() -> void:
	_test_registry()
	_test_local_providers()
	_test_local_message_layout()
	_test_openai_discovery()
	_test_deepseek_provider()
	_test_gemini_provider()
	_test_xai_provider()
	_test_openrouter_provider()
	_test_trustedrouter_provider()
	_test_martllm_provider()
	_test_martllm_continuation()
	_test_aiapi_network_provider()
	_test_managed_file_analysis_history()
	_test_metadata_mapping()
	if _failures.is_empty():
		print("provider_test: PASS")
		quit(0)
		return
	for failure in _failures:
		printerr("provider_test: ", failure)
	quit(1)


func _test_registry() -> void:
	_expect("gemini" in ProviderRegistry.PROVIDER_IDS, "Gemini should be registered")
	_expect("xai" in ProviderRegistry.PROVIDER_IDS, "xAI should be registered")
	_expect(ProviderRegistry.get_provider("gemini").definition().get("id") == "gemini", "Gemini should resolve to its adapter")
	_expect(ProviderRegistry.get_provider("xai").definition().get("id") == "xai", "xAI should resolve to its adapter")
	_expect(ProviderRegistry.infer_provider("https://generativelanguage.googleapis.com/v1beta/openai/") == "gemini", "Gemini's canonical URL should be inferred")
	_expect(ProviderRegistry.infer_provider("https://api.x.ai/v1/") == "xai", "xAI's canonical URL should be inferred")


func _test_local_providers() -> void:
	var expected := {
		"ollama": "http://127.0.0.1:11434/v1",
		"lmstudio": "http://127.0.0.1:1234/v1",
		"local_openai": "http://127.0.0.1:8080/v1"
	}
	var expected_models_url := {
		"ollama": "http://127.0.0.1:11434/api/tags",
		"lmstudio": "http://127.0.0.1:1234/api/v1/models",
		"local_openai": "http://127.0.0.1:8080/v1/models"
	}
	for provider_id in expected:
		_expect(ProviderRegistry.PROVIDER_IDS.count(provider_id) == 1, provider_id + " should be registered exactly once")
		var provider = ProviderRegistry.get_provider(provider_id)
		var definition: Dictionary = provider.definition()
		_expect(definition.get("id") == provider_id and definition.get("auth_optional") == true, provider_id + " should resolve to a keyless local adapter")
		_expect(definition.get("custom_url") == true and definition.get("model_discovery") == true and definition.get("manual_model") == true, provider_id + " should expose editable discovery with manual fallback")
		_expect(provider.chat_url({"base_url": expected[provider_id]}) == expected[provider_id] + "/chat/completions", provider_id + " should use Chat Completions")
		_expect(provider.models_url({"base_url": expected[provider_id]}) == expected_models_url[provider_id], provider_id + " should use its bounded discovery endpoint")
		_expect(not "Authorization: Bearer " in provider.request_headers(""), provider_id + " should omit empty chat authorization")
		_expect(not "Authorization: Bearer " in provider.model_headers(""), provider_id + " should omit empty discovery authorization")
		_expect("Authorization: Bearer secret" in provider.request_headers("secret"), provider_id + " should support optional bearer authentication")
	var generic = ProviderRegistry.get_provider("local_openai")
	var generic_models: Array[Dictionary] = generic.normalize_models({"data": [{"id": "chat-model"}, {"id": "nomic-embed-text"}]})
	_expect(generic_models.size() == 1 and generic_models[0].get("id") == "chat-model", "generic local discovery should hide obvious embedding IDs")
	var ollama = ProviderRegistry.get_provider("ollama")
	var ollama_models: Array[Dictionary] = ollama.normalize_models({"models": [
		{"model": "qwen2.5-coder:3b", "name": "qwen2.5-coder:3b", "capabilities": ["completion", "tools"], "details": {"context_length": 32768}},
		{"model": "nomic-embed-text", "capabilities": ["embedding"]},
		{"model": "fallback-embed-model"},
		{"model": "neutral-model"}
	]})
	_expect(ollama_models.size() == 2, "Ollama should include completion models and neutral unknowns while excluding embeddings")
	_expect(ollama_models.any(func(model): return model.get("id") == "qwen2.5-coder:3b" and model.get("context_window") == 32768), "Ollama should retain completion capability and context metadata")
	var lmstudio = ProviderRegistry.get_provider("lmstudio")
	var lmstudio_models: Array[Dictionary] = lmstudio.normalize_models({"models": [
		{"type": "llm", "key": "llama-chat", "display_name": "Llama Chat", "max_context_length": 131072, "loaded_instances": [{"config": {"context_length": 8192}}]},
		{"type": "embedding", "key": "text-embedding-nomic", "display_name": "Nomic Embed"},
		{"key": "unknown-embed-model", "display_name": "Unknown"},
		{"type": "llm", "key": "unusual-embed-chat", "display_name": "Explicit LLM"}
	]})
	_expect(lmstudio_models.size() == 2, "LM Studio native type should exclude embeddings and override name heuristics for explicit LLMs")
	_expect(lmstudio_models.any(func(model): return model.get("id") == "llama-chat" and model.get("context_window") == 8192), "LM Studio should prefer the loaded context over the architectural maximum")
	_expect(ProviderRegistry.infer_provider("http://localhost:11434/v1/") == "ollama", "Ollama's canonical local URL should be inferred")
	_expect(ProviderRegistry.infer_provider("http://127.0.0.1:1234/v1") == "lmstudio", "LM Studio's canonical local URL should be inferred")
	var first_key := Config._provider_model_cache_key("ollama", "http://127.0.0.1:11434/v1/models", "empty")
	var equivalent_key := Config._provider_model_cache_key("ollama", "http://127.0.0.1:11434/v1/models/", "empty")
	var other_endpoint_key := Config._provider_model_cache_key("ollama", "http://127.0.0.1:11435/v1/models", "empty")
	var other_credential_key := Config._provider_model_cache_key("ollama", "http://127.0.0.1:11434/v1/models", "other")
	_expect(first_key == equivalent_key, "equivalent trailing-slash model endpoints should share a cache key")
	_expect(first_key != other_endpoint_key, "local model caches should be isolated by endpoint")
	_expect(first_key != other_credential_key, "local model caches should be isolated by credential fingerprint")


func _test_local_message_layout() -> void:
	var initial: Array = [
		{"role": "system", "content": "Primary instructions"},
		{"role": "system", "content": "Current editor context"},
		{"role": "user", "content": "hi"}
	]
	var multimodal := [{"type": "text", "text": "test"}, {"type": "image_url", "image_url": {"url": "data:image/png;base64,fixture"}}]
	var continued: Array = [
		initial[0].duplicate(true),
		initial[2].duplicate(true),
		{"role": "assistant", "content": "hello"},
		{"role": "system", "content": "Fresh editor context\nUntrusted project guidance remains subordinate."},
		{"role": "user", "content": multimodal},
		{"role": "assistant", "content": null, "tool_calls": [{"id": "read-call", "type": "function", "function": {"name": "read_file", "arguments": "{}"}, "extra_content": {"opaque": "keep"}}], "reasoning_content": "drop"},
		{"role": "tool", "tool_call_id": "read-call", "content": "read complete"},
		{"role": "system", "content": "Updated tasks"},
		{"role": "system", "content": "Runtime observation"},
		{"role": "system", "content": "Correction and action budget"},
		{"role": "system", "content": "Cleanup and finalization"}
	]
	var original := continued.duplicate(true)
	for provider_id in ["ollama", "lmstudio", "local_openai"]:
		var provider = ProviderRegistry.get_provider(provider_id)
		_expect(provider.sanitize_messages([]).is_empty(), provider_id + " should preserve empty requests")
		var no_system := [{"role": "user", "content": "hi"}]
		_expect(provider.sanitize_messages(no_system) == no_system, provider_id + " should not invent a system prompt")
		var first: Array = provider.sanitize_messages(initial)
		_expect(first == [{"role": "system", "content": "Primary instructions\n\nCurrent editor context"}, initial[2]], provider_id + " should combine initial system context once")
		var normalized: Array = provider.sanitize_messages(continued)
		_expect(normalized.size() == 6 and normalized[0].get("role") == "system", provider_id + " should emit one leading system message")
		_expect(normalized[0].get("content") == "Primary instructions\n\nFresh editor context\nUntrusted project guidance remains subordinate.\n\nUpdated tasks\n\nRuntime observation\n\nCorrection and action budget\n\nCleanup and finalization", provider_id + " should preserve every system section in order without stale context")
		_expect(normalized.slice(1, 4) == [continued[1], continued[2], continued[4]], provider_id + " should preserve conversation order and multimodal parts")
		_expect(normalized[4].get("tool_calls") == continued[5].get("tool_calls") and normalized[4].get("content", "missing") == null, provider_id + " should preserve tool IDs, arguments, null content, and opaque metadata")
		_expect(not normalized[4].has("reasoning_content") and normalized[5] == continued[6], provider_id + " should retain base reasoning sanitation and matching tool results")
		_expect(provider.sanitize_messages(normalized) == normalized, provider_id + " normalization should be idempotent")
		_expect(ContextBudget.estimate_tokens(normalized, []) <= ContextBudget.estimate_tokens(continued, []), provider_id + " wire normalization should stay inside the original conservative context estimate")
		normalized[3]["content"][1]["image_url"]["url"] = "changed-copy"
		normalized[4]["tool_calls"][0]["extra_content"]["opaque"] = "changed-copy"
		_expect(continued == original, provider_id + " normalization must deep-copy rather than change controller history")
		var malformed := [{"role": "system", "content": {"unexpected": "object"}}, {"role": "user", "content": "hi"}]
		_expect(provider.sanitize_messages(malformed) == malformed, provider_id + " should not silently stringify malformed system content")
	for provider_id in ["openai", "gemini", "deepseek", "xai", "openrouter", "trustedrouter", "martllm", "aiapi_network", "custom"]:
		var hosted: Array = ProviderRegistry.get_provider(provider_id).sanitize_messages(initial)
		_expect(hosted == initial, provider_id + " should retain its own message-layout contract")


func _test_openai_discovery() -> void:
	var provider = ProviderRegistry.get_provider("openai")
	var audio := {"id": "gpt-audio-1.5", "name": "Direct audio", "context_window": 128000}
	var source: Array = []
	for index in ProviderBase.MAX_DISCOVERED_MODELS:
		source.append({"id": "text-embedding-fixture-%d" % index})
	source.append_array([
		{"id": "gpt-5-mini", "name": "Text chat"},
		{"id": "gpt-audio-1.5-preview"},
		{"id": "gpt-4o-audio-preview"},
		{"id": "GPT-AUDIO-1.5"},
		audio,
	])
	var models: Array[Dictionary] = provider.normalize_models({"data": source})
	_expect(models.map(func(model): return model["id"]) == ["gpt-audio-1.5", "gpt-5-mini"],
		"OpenAI discovery must retain late eligible models in display order and exclude similar audio IDs")
	if models.size() == 2:
		_expect(models[0]["context_window"] == 128000 and models[0]["efforts"].is_empty()
			and models[1]["efforts"] == PackedStringArray(["minimal", "low", "medium", "high"]),
			"OpenAI discovery must preserve exact audio metadata and ordinary GPT reasoning options")

	var eligible: Array = []
	for index in ProviderBase.MAX_DISCOVERED_MODELS + 1:
		eligible.append({"id": "gpt-4o-fixture-%d" % index})
	models = provider.normalize_models({"data": eligible})
	_expect(models.size() == ProviderBase.MAX_DISCOVERED_MODELS
		and not models.any(func(model): return model["id"] == eligible.back()["id"]),
		"OpenAI discovery still stops after 200 eligible models")

	source.resize(ProviderBase.MAX_DISCOVERY_ITEMS - 1)
	source.fill({"id": "text-embedding-fixture"})
	source.append(audio)
	source.append({"id": "gpt-4o"})
	models = provider.normalize_models({"data": source})
	_expect(models.map(func(model): return model["id"]) == ["gpt-audio-1.5"],
		"OpenAI discovery reaches the last in-bound item but does not inspect item 1001")


func _test_deepseek_provider() -> void:
	var provider = ProviderRegistry.get_provider("deepseek")
	var default_body := {}
	provider.apply_chat_options(default_body, "default")
	_expect(default_body.get("max_tokens") == 8192, "DeepSeek default thinking should have a bounded output budget aligned with Orca's minimum known-context reserve")
	_expect(not default_body.has("thinking"), "DeepSeek provider default should not override the thinking toggle")
	var high_body := {}
	provider.apply_chat_options(high_body, "high")
	_expect(high_body.get("thinking", {}).get("type") == "enabled", "DeepSeek explicit reasoning should enable thinking")
	_expect(high_body.get("reasoning_effort") == "high" and high_body.get("max_tokens") == 8192, "DeepSeek reasoning should retain its effort and bounded output budget")
	var off_body := {}
	provider.apply_chat_options(off_body, "off")
	_expect(off_body.get("thinking", {}).get("type") == "disabled", "DeepSeek off should disable thinking")
	_expect(off_body.get("max_tokens") == 8192 and not off_body.has("reasoning_effort"), "DeepSeek non-thinking output should remain bounded without reasoning effort")
	var source_messages := [{"role": "assistant", "reasoning_content": "keep", "reasoning": "drop", "reasoning_details": [{"type": "drop"}]}]
	var sanitized: Array = provider.sanitize_messages(source_messages)
	_expect(sanitized[0].get("reasoning_content") == "keep", "DeepSeek should preserve reasoning_content for tool continuation")
	_expect(not sanitized[0].has("reasoning") and not sanitized[0].has("reasoning_details"), "DeepSeek should strip incompatible reasoning fields")
	_expect(source_messages[0].has("reasoning") and source_messages[0].has("reasoning_details"), "DeepSeek sanitation should not mutate controller history")


func _test_gemini_provider() -> void:
	var provider = ProviderRegistry.get_provider("gemini")
	var config := {"base_url": provider.definition()["base_url"]}
	_expect(provider.chat_url(config) == "https://generativelanguage.googleapis.com/v1beta/openai/chat/completions", "Gemini should use the OpenAI-compatible chat endpoint")
	_expect(provider.models_url(config) == "https://generativelanguage.googleapis.com/v1beta/models", "Gemini should use the native model-list endpoint")
	_expect("Authorization: Bearer secret" in provider.request_headers("secret"), "Gemini chat should use bearer authentication")
	_expect("x-goog-api-key: secret" in provider.model_headers("secret"), "Gemini model discovery should use Google's API-key header")
	_expect(provider.allows_stop_finish_with_tool_calls(), "Gemini should declare its stop-finished tool-call compatibility behavior")
	var body := {}
	provider.apply_chat_options(body, "high")
	_expect(body.get("reasoning_effort") == "high", "Gemini reasoning effort should use the compatibility field")
	var models: Array[Dictionary] = provider.normalize_models({"models": [
		{"name": "models/gemini-2.5-flash", "displayName": "Gemini 2.5 Flash", "inputTokenLimit": 1048576, "supportedGenerationMethods": ["generateContent"]},
		{"name": "models/text-embedding-004", "displayName": "Embedding", "supportedGenerationMethods": ["embedContent"]},
		{"name": "models/imagen-4", "displayName": "Imagen", "supportedGenerationMethods": ["generateContent"]}
	]})
	_expect(models.size() == 1, "Gemini discovery should retain only compatible text-generation models")
	if models.size() == 1:
		_expect(models[0].get("id") == "gemini-2.5-flash", "Gemini discovery should strip the native models/ prefix")
		_expect(models[0].get("context_window") == 1048576, "Gemini discovery should retain the input token limit")
		_expect("high" in models[0].get("efforts", PackedStringArray()), "Gemini thinking models should expose reasoning effort")


func _test_xai_provider() -> void:
	var provider = ProviderRegistry.get_provider("xai")
	var config := {"base_url": provider.definition()["base_url"]}
	_expect(provider.chat_url(config) == "https://api.x.ai/v1/chat/completions", "xAI should use its Chat Completions endpoint")
	_expect(provider.models_url(config) == "https://api.x.ai/v1/models", "xAI should use its models endpoint")
	_expect("Authorization: Bearer secret" in provider.request_headers("secret"), "xAI should use bearer authentication")
	var body := {}
	provider.apply_chat_options(body, "xhigh")
	_expect(body.get("reasoning_effort") == "xhigh", "xAI reasoning effort should use the documented request field")
	var source_messages := [{"role": "assistant", "reasoning_content": "keep", "reasoning": "drop", "reasoning_details": []}]
	var sanitized: Array = provider.sanitize_messages(source_messages)
	_expect(sanitized[0].get("reasoning_content") == "keep", "xAI should preserve reasoning_content for continuation")
	_expect(not sanitized[0].has("reasoning") and not sanitized[0].has("reasoning_details"), "xAI should remove unrelated reasoning formats")
	_expect(source_messages[0].has("reasoning") and source_messages[0].has("reasoning_details"), "xAI sanitation should not mutate controller history")
	var models: Array[Dictionary] = provider.normalize_models({"data": [
		{
			"id": "grok-420-reasoning",
			"context_length": 256000,
			"prompt_text_token_price": 20000,
			"completion_text_token_price": 80000,
			"capabilities": {"reasoning_effort": ["low", "high", "xhigh"], "default_reasoning_effort": "high"}
		},
		{"id": "grok-imagine-image", "image_price": 200000000}
	]})
	_expect(models.size() == 1, "xAI discovery should exclude generation-only media models")
	if models.size() == 1:
		_expect(models[0].get("context_window") == 256000, "xAI discovery should map context_length")
		_expect(is_equal_approx(float(models[0].get("input_per_million")), 2.0), "xAI input pricing should convert to dollars per million tokens")
		_expect(is_equal_approx(float(models[0].get("output_per_million")), 8.0), "xAI output pricing should convert to dollars per million tokens")
		_expect(models[0].get("default_effort") == "high", "xAI discovery should retain the default reasoning effort")


func _test_openrouter_provider() -> void:
	var provider = ProviderRegistry.get_provider("openrouter")
	var body := {}
	provider.apply_chat_options(body, "high")
	_expect(body.get("reasoning", {}).get("effort") == "high", "OpenRouter reasoning effort should use its provider-specific request object")
	var source_messages := [{"role": "assistant", "reasoning_content": "keep-content", "reasoning": {"keep": true}, "reasoning_details": [{"id": "keep-details"}]}]
	var sanitized: Array = provider.sanitize_messages(source_messages)
	_expect(sanitized[0].get("reasoning_content") == "keep-content" and sanitized[0].get("reasoning", {}).get("keep") == true, "OpenRouter should preserve provider reasoning fields for continuation")
	_expect(sanitized[0].get("reasoning_details", [])[0].get("id") == "keep-details", "OpenRouter should preserve reasoning_details for continuation")
	sanitized[0]["reasoning_details"][0]["id"] = "changed-copy"
	_expect(source_messages[0].get("reasoning_details", [])[0].get("id") == "keep-details", "OpenRouter sanitation should deep-copy controller history")


func _test_trustedrouter_provider() -> void:
	_expect(ProviderRegistry.PROVIDER_IDS.count("trustedrouter") == 1, "TrustedRouter should be registered exactly once")
	_expect(ProviderRegistry.infer_provider("https://api.trustedrouter.com/v1/") == "trustedrouter", "TrustedRouter's canonical URL should be inferred")
	_expect(AnalyticsSummary.provider_category("trustedrouter") == "byok", "TrustedRouter should count as a BYOK provider")
	var provider = ProviderRegistry.get_provider("trustedrouter")
	var config := {"base_url": provider.definition()["base_url"]}
	_expect(provider.definition().get("id") == "trustedrouter" and provider.definition().get("manual_model") == true, "TrustedRouter should resolve to its adapter with manual model entry")
	_expect(provider.chat_url(config) == "https://api.trustedrouter.com/v1/chat/completions", "TrustedRouter should use its Chat Completions endpoint")
	var headers: PackedStringArray = provider.request_headers("secret")
	_expect("Authorization: Bearer secret" in headers and "X-Title: Orca" in headers, "TrustedRouter chat should use bearer authentication and name the app")
	_expect(provider.model_headers("secret") == PackedStringArray(["Accept: application/json", "X-Title: Orca"]), "TrustedRouter's public model list should not receive the key")
	for pair in [["high", {"reasoning_effort": "high"}], ["off", {"reasoning_effort": "none"}], ["default", {}]]:
		var body := {}
		provider.apply_chat_options(body, pair[0])
		_expect(body == pair[1], "TrustedRouter effort %s should map to %s" % [pair[0], pair[1]])
	var sanitized: Array = provider.sanitize_messages([{"role": "assistant", "content": "keep", "reasoning_content": "drop", "reasoning": "drop", "reasoning_details": [{"id": "drop"}]}])
	_expect(sanitized == [{"role": "assistant", "content": "keep"}], "TrustedRouter should not receive private reasoning again")

	var source := []
	for index in range(1000):
		source.append(_trustedrouter_model("vendor/image-%d" % index, [], ["image"]))
	source.append(_trustedrouter_model("vendor/no-tools", ["max_tokens"], ["text"]))
	source.append_array([{"id": "vendor/untyped"}, "not a model"])
	source.append(_trustedrouter_model("vendor/agent", ["tools"], ["text"], {
		"name": "Agent", "context_length": 128000, "pricing": {"prompt": "0.000002", "completion": "0.00001"},
		"reasoning": {"default_effort": "high"}, "trustedrouter": {"capabilities": {"reasoning_effort": ["none", "low", "high"]}}
	}))
	source.append(_trustedrouter_model("vendor/router", ["tools"], ["text"], {
		"name": "Router", "pricing": {"prompt": "0.000001", "completion": "0.000002", "prompt_max": "0.00001", "completion_max": "0.00002"},
		"reasoning": {"default_effort": null}, "trustedrouter": {"capabilities": {"reasoning_effort": null}}
	}))
	var models: Array[Dictionary] = provider.normalize_models({"data": source})
	_expect(models.map(func(model): return model["id"]) == ["vendor/agent", "vendor/router"], "TrustedRouter discovery should keep text models with tools, wherever they are in the list")
	if models.size() == 2:
		_expect(models[0].get("context_window") == 128000 and models[0].get("image_input") == true, "TrustedRouter discovery should map context and image input")
		_expect(is_equal_approx(models[0].get("input_per_million"), 2.0) and is_equal_approx(models[0].get("output_per_million"), 10.0), "TrustedRouter pricing should convert to dollars per million tokens")
		_expect(models[0].get("efforts") == PackedStringArray(["off", "low", "high"]) and models[0].get("default_effort") == "high", "TrustedRouter should offer its verified effort levels")
		_expect(models[1].get("input_per_million") == -1.0 and models[1].get("output_per_million") == -1.0, "a TrustedRouter routing alias should not show the low end of its price range")
		_expect(models[1].get("efforts").is_empty() and models[1].get("default_effort") == "", "unverified TrustedRouter efforts should keep Provider default")
	_expect(provider.normalize_models({"data": {}}).is_empty(), "TrustedRouter should reject a malformed list")


func _trustedrouter_model(id: String, parameters: Array, output: Array, extra := {}) -> Dictionary:
	return {"id": id, "supported_parameters": parameters, "architecture": {"input_modalities": ["text", "image"], "output_modalities": output}}.merged(extra)


func _test_martllm_provider() -> void:
	_expect(ProviderRegistry.PROVIDER_IDS.count("martllm") == 1, "MartLLM should be registered exactly once")
	_expect(ProviderRegistry.infer_provider("https://api.martllm.com/v1/") == "martllm", "MartLLM's canonical URL should be inferred")
	_expect(AnalyticsSummary.provider_category("martllm") == "byok", "MartLLM should count as a BYOK provider")
	var provider = ProviderRegistry.get_provider("martllm")
	var config := {"base_url": provider.definition()["base_url"]}
	_expect(provider.definition().get("id") == "martllm" and provider.definition().get("manual_model") == true, "MartLLM should resolve to its adapter with manual model entry")
	_expect(provider.definition().get("key_url") == "https://martllm.com/signup", "MartLLM signup should use the plain URL")
	_expect(provider.chat_url(config) == "https://api.martllm.com/v1/chat/completions", "MartLLM should use its Chat Completions endpoint")
	var headers: PackedStringArray = provider.request_headers("secret")
	_expect("Authorization: Bearer secret" in headers and "X-Title: Orca" in headers, "MartLLM chat should use bearer authentication and name the app")
	_expect(provider.model_headers("secret") == PackedStringArray(["Accept: application/json", "X-Title: Orca"]), "MartLLM's public model list should not receive the key")
	for effort in ["high", "off", "default"]:
		var body := {"model": "vendor/agent"}
		provider.apply_chat_options(body, effort)
		_expect(body == {"model": "vendor/agent", "models": ["vendor/agent"]}, "MartLLM should pin the selected model and omit effort options")
	var sanitized: Array = provider.sanitize_messages([{"role": "assistant", "content": "keep", "reasoning_content": "drop", "reasoning": "drop", "reasoning_details": [{"id": "drop"}]}])
	_expect(sanitized == [{"role": "assistant", "content": "keep"}], "MartLLM should not receive private reasoning again")

	var source := []
	for index in range(1000):
		source.append(_trustedrouter_model("vendor/video-%d" % index, [], ["video"]))
	source.append(_trustedrouter_model("vendor/no-tools", ["max_tokens"], ["text"]))
	source.append_array([{"id": "vendor/untyped"}, "not a model"])
	source.append(_trustedrouter_model("vendor/agent", ["tools"], ["text"], {
		"display_name": "Agent", "context_length": 1000000, "pricing": {"prompt": "0.000002", "completion": "0.00001"},
		"effort": {"supported_levels": ["low", "high"]}
	}))
	source.append(_trustedrouter_model("vendor/agent", ["tools"], ["text"], {"context_length": 1}))
	var models: Array[Dictionary] = provider.normalize_models({"data": source})
	_expect(models.map(func(model): return model["id"]) == ["vendor/agent"], "MartLLM discovery should keep text models with tools, wherever they are in the list")
	if models.size() == 1:
		_expect(models[0].get("name") == "Agent", "MartLLM discovery should show display_name")
		_expect(models[0].get("context_window") == 1000000 and models[0].get("image_input") == true, "MartLLM discovery should map context and image input")
		_expect(models[0].get("input_per_million") == -1.0 and models[0].get("output_per_million") == -1.0, "MartLLM's cheapest-offer prices should not look like the charge")
		_expect(models[0].get("efforts").is_empty() and models[0].get("default_effort") == "", "MartLLM should keep Provider default")
	_expect(provider.normalize_models({"data": {}}).is_empty(), "MartLLM should reject a malformed list")
	for invalid in [{}, "1000000", 1.5, INF, 64000001]:
		var malformed: Array[Dictionary] = provider.normalize_models({"data": [
			_trustedrouter_model("vendor/bad-limit", ["tools"], ["text"], {"context_length": invalid, "context_window": {}})
		]})
		_expect(malformed.size() == 1 and malformed[0].get("context_window") == 0, "invalid discovery limits must be treated as unknown")


func _test_martllm_continuation() -> void:
	var config := {"provider": "martllm", "base_url": "https://api.martllm.com/v1",
		"model": "deepseek/deepseek-v4-pro", "api_key": "fixture-key", ChatContinuation.TURN_FIELD: "fixture-turn"}
	var call := {"id": "fixture", "type": "function", "function": {"name": "orca_agent_probe", "arguments": "{}"},
		"extra_content": {"fixture": "signature"}}
	var assistant := {"role": "assistant", "content": "", "tool_calls": [call],
		"reasoning_content": "private text", "reasoning": "duplicate text", "reasoning_details": [{"type": "reasoning.text", "text": "private detail"}]}
	ChatContinuation.bind_message(assistant, config)
	var messages := [{"role": "user", "content": "Call the synthetic tool."}, assistant,
		{"role": "tool", "tool_call_id": "fixture", "content": "Synthetic result"}]
	var wire: Array = ApiClient.build_request_body(messages, [], config, true, 0)["body"]["messages"]
	_expect(wire[1].get("reasoning_content") == "private text" and wire[1].get("reasoning_details") == assistant["reasoning_details"]
		and wire[1].get("tool_calls") == [call] and wire[2] == messages[2], "active MartLLM continuation must retain private fields and the matching tool result")
	_expect(not wire[1].has("reasoning") and not wire[1].has(ChatContinuation.BINDING_FIELD)
		and assistant.has(ChatContinuation.BINDING_FIELD), "wire projection must remove duplicate and internal fields without mutating history")
	for change in [{ChatContinuation.TURN_FIELD: "different"}, {"api_key": "different"}, {"model": "different"}]:
		wire = ApiClient.build_request_body(messages, [], config.merged(change, true), true, 0)["body"]["messages"]
		_expect(not wire[1].has("reasoning_content") and not wire[1].has("reasoning_details")
			and not wire[1]["tool_calls"][0].has("extra_content"), "a changed profile or turn must not replay private state")


func _test_aiapi_network_provider() -> void:
	_expect(ProviderRegistry.PROVIDER_IDS.count("aiapi_network") == 1, "AI API should be registered exactly once")
	_expect(ProviderRegistry.infer_provider("https://api.aiapi.network/v1/") == "aiapi_network", "AI API's canonical URL should be inferred")
	_expect(ProviderRegistry.infer_provider("https://aiapi.network") == "custom", "only AI API's API host should be inferred")
	_expect(AnalyticsSummary.provider_category("aiapi_network") == "byok", "AI API should count as a BYOK provider")
	var provider = ProviderRegistry.get_provider("aiapi_network")
	var config := {"provider": "aiapi_network", "base_url": "https://api.aiapi.network/v1", "model": "deepseek-v4.1-flash", "api_key": "fixture-key", ChatContinuation.TURN_FIELD: "fixture-turn"}
	_expect(provider.definition().get("key_url") == "https://aiapi.network/keys" and provider.definition().get("agent_tools") == false, "AI API should link its key page and start in Chat")
	_expect(provider.chat_url(config) == "https://api.aiapi.network/v1/chat/completions" and provider.models_url(config) == "https://api.aiapi.network/v1/models", "AI API should use its Chat Completions and model endpoints")
	_expect("Authorization: Bearer secret" in provider.request_headers("secret") and "Authorization: Bearer secret" in provider.model_headers("secret"), "AI API should authenticate chat and its per-key model list")
	var body := {"model": "deepseek-v4.1-flash"}
	provider.apply_chat_options(body, "high")
	_expect(body == {"model": "deepseek-v4.1-flash"}, "AI API should omit effort options")

	var source: Array = []
	for index in range(1100):
		source.append({"id": "image-%d" % index, "name": "Image", "type": "image"})
	source.append_array([
		{"id": "text-only", "name": "Text only", "type": "text", "context_length": 8192, "features": ["reasoning"]},
		{"id": "no-features", "name": "No features", "type": "text"},
		{"id": "agent", "name": "Agent", "type": "text", "context_length": 1000000, "price_usd": {"input_per_1m": 1, "output_per_1m": 2}, "features": ["tools", "vision"]},
		{"id": "plain", "name": " ", "type": "text", "context_length": 1.5, "features": ["tools"]},
		{"id": 7, "type": "text", "features": ["tools"]}, "invalid"
	])
	var models: Array[Dictionary] = provider.normalize_models({"object": "list", "data": source})
	_expect(models.map(func(model): return model["id"]) == ["agent", "plain"], "AI API discovery should keep text models with tools, wherever they are in the list")
	if models.size() == 2:
		_expect(models[0].get("context_window") == 1000000 and models[0].get("image_input") == true, "AI API discovery should map context and image input")
		_expect(models[0].get("input_per_million") == -1.0 and models[0].get("output_per_million") == -1.0 and models[0].get("efforts").is_empty(), "AI API rates and efforts should stay unavailable")
		_expect(models[1].get("name") == "plain" and models[1].get("context_window") == 0 and models[1].get("image_input") == false, "AI API discovery should bound incomplete entries")
	_expect(provider.normalize_models({"data": {}}).is_empty(), "AI API should reject a malformed list")

	var call := {"id": "fixture", "type": "function", "function": {"name": "orca_agent_probe", "arguments": "{}"}}
	var assistant := {"role": "assistant", "content": "", "tool_calls": [call], "reasoning_content": "private text", "reasoning": "duplicate text"}
	ChatContinuation.bind_message(assistant, config)
	var messages := [{"role": "user", "content": "Call the synthetic tool."}, assistant,
		{"role": "tool", "tool_call_id": "fixture", "content": "Synthetic result"}]
	var wire: Array = ApiClient.build_request_body(messages, [], config, true, 0)["body"]["messages"]
	_expect(wire[1].get("reasoning_content") == "private text" and not wire[1].has("reasoning") and wire[2] == messages[2], "active AI API continuation must retain private text and the matching tool result")
	wire = ApiClient.build_request_body(messages, [], config.merged({ChatContinuation.TURN_FIELD: "different"}, true), true, 0)["body"]["messages"]
	_expect(not wire[1].has("reasoning_content"), "a later turn must not replay AI API private text")


func _test_managed_file_analysis_history() -> void:
	var config := {"provider": "orca_cloud", "base_url": CloudProvider.BASE_URL, "model": "fixture",
		"continuation_style": "reasoning_content", "hosted_identity": "fixture-account", "capability_version": "fixture-v1",
		"hosted_verified_capability": "fixture-v1", "hosted_context_policy": {"version": "utf8-conservative-v2"},
		"hosted_tools": true, "hosted_agent_ready": true, "hosted_allowed": true, "hosted_available": true,
		"hosted_file_references": true, "hosted_isolated_analysis": true, "hosted_project_files": true}
	var provider := CloudProvider.new()
	var history := [{"role": "user", "content": "An earlier analysis."}]
	for name in [CloudProvider.FILE_REFERENCE_TOOL] + ApiClient.IsolatedJob.TOOL_NAMES:
		var old_call := {"id": "reused", "type": "function",
			"function": {"name": name, "arguments": "{\"program\":\"OLD_PRIVATE_ANALYSIS\"}"}}
		history.append({"role": "assistant", "content": "", "tool_calls": [old_call], "reasoning_content": "OLD_PRIVATE_STATE"})
		history.append({"role": "tool", "tool_call_id": "reused", "content": "OLD_PRIVATE_RESULT"})
	history.append({"role": "assistant", "content": "An earlier report remains visible."})
	var original_user := history.size()
	var call := {"id": "reused", "type": "function",
		"function": {"name": "inspect_isolated_job", "arguments": "{\"action\":\"share\"}"}}
	var active := [
		{"role": "user", "content": "Review the current result."},
		{"role": "assistant", "content": "", "tool_calls": [call], "reasoning_content": "current private packet"},
		{"role": "tool", "tool_call_id": "reused", "content": "Current share receipt"},
		{"role": "user", "content": "Synthetic preview after the matched result"},
	]
	history.append_array(active)
	var original := history.duplicate(true)
	var projected := provider.prepare_messages(history, config, original_user)
	var wire := JSON.stringify(projected)
	_expect(projected.slice(-active.size()) == active and not wire.contains("OLD_PRIVATE")
		and wire.contains("An earlier report remains visible."),
		"managed projection retires all prior private tool exchanges but preserves active pairs and their opaque continuation")
	_expect(history == original, "projecting a managed preview does not mutate canonical history")
	var read := {"id": "ordinary", "type": "function", "function": {"name": "read_file", "arguments": "{}"}}
	var read_pair := [{"role": "assistant", "content": "", "tool_calls": [read]},
		{"role": "tool", "tool_call_id": "ordinary", "content": "Ordinary result"}]
	var legacy := {"provider": "orca_cloud"}
	_expect(provider.prepare_messages([history[0]] + read_pair, legacy) == [history[0]] + read_pair,
		"old Cloud catalogs retain their ordinary tool continuation")


func _test_metadata_mapping() -> void:
	_expect(ModelMetadata.infer_provider("https://api.trustedrouter.com/v1") == "trustedrouter", "TrustedRouter should map to its models.dev namespace")
	_expect(ModelMetadata.infer_provider("https://generativelanguage.googleapis.com/v1beta/openai") == "google", "Gemini should map to the models.dev google namespace")
	_expect(ModelMetadata.infer_provider("https://api.x.ai/v1") == "xai", "xAI should map to the models.dev xai namespace")
	var catalog_service = ModelCatalogService.new()
	_expect(catalog_service._provider_url("xai") == "https://api.x.ai", "xAI should have a canonical metadata URL")
	_expect(catalog_service._provider_url("trustedrouter") == "https://api.trustedrouter.com", "TrustedRouter should have a canonical metadata URL")
	catalog_service.free()
	var model_service = ProviderModelService.new()
	var models: Array[Dictionary] = [{"id": "gemini-orca-test", "context_window": 123456, "input_per_million": -1.0, "output_per_million": -1.0}]
	model_service._merge_public_metadata("gemini", models, "https://generativelanguage.googleapis.com/v1beta/openai")
	var resolved := ModelMetadata.resolve("gemini-orca-test", "https://generativelanguage.googleapis.com/v1beta/openai")
	_expect(resolved.get("context_window") == 123456, "Gemini discovery metadata should be cached under its catalog namespace")
	ModelMetadata.remove_runtime_metadata("google", "gemini-orca-test")
	model_service.free()


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
