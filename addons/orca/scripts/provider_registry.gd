@tool
extends RefCounted

const PROVIDER_IDS := ["anthropic", "azure", "custom", "deepseek", "gemini", "lmstudio", "local_openai", "mistral", "ollama", "openai", "openrouter", "orca_cloud", "qwen", "xai", "zhipu", "trustedrouter", "martllm", "aiapi_network"]


static func get_provider(provider_id: String):
	match provider_id:
		"orca_cloud":
			return preload("res://addons/orca/scripts/providers/orca_cloud_provider.gd").new()
		"openai":
			return preload("res://addons/orca/scripts/providers/openai_provider.gd").new()
		"gemini":
			return preload("res://addons/orca/scripts/providers/gemini_provider.gd").new()
		"xai":
			return preload("res://addons/orca/scripts/providers/xai_provider.gd").new()
		"deepseek":
			return preload("res://addons/orca/scripts/providers/deepseek_provider.gd").new()
		"mistral":
			return preload("res://addons/orca/scripts/providers/mistral_provider.gd").new()
		"zhipu":
			return preload("res://addons/orca/scripts/providers/zhipu_provider.gd").new()
		"qwen":
			return preload("res://addons/orca/scripts/providers/qwen_provider.gd").new()
		"anthropic":
			return preload("res://addons/orca/scripts/providers/anthropic_provider.gd").new()
		"openrouter":
			return preload("res://addons/orca/scripts/providers/openrouter_provider.gd").new()
		"trustedrouter":
			return preload("res://addons/orca/scripts/providers/trustedrouter_provider.gd").new()
		"martllm":
			return preload("res://addons/orca/scripts/providers/martllm_provider.gd").new()
		"aiapi_network":
			return preload("res://addons/orca/scripts/providers/aiapi_network_provider.gd").new()
		"azure":
			return preload("res://addons/orca/scripts/providers/azure_provider.gd").new()
		"ollama", "lmstudio", "local_openai":
			return preload("res://addons/orca/scripts/providers/local_openai_provider.gd").new(provider_id)
		_:
			return preload("res://addons/orca/scripts/providers/custom_openai_provider.gd").new()


static func definitions() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for provider_id in PROVIDER_IDS:
		result.append(get_provider(provider_id).definition())
	return result


static func infer_provider(api_url: String) -> String:
	var normalized := api_url.strip_edges().to_lower().trim_suffix("/")
	if normalized in ["https://api.openai.com", "https://api.openai.com/v1"]:
		return "openai"
	if normalized in ["https://generativelanguage.googleapis.com/v1beta/openai"]:
		return "gemini"
	if normalized in ["https://api.x.ai", "https://api.x.ai/v1"]:
		return "xai"
	if normalized in ["https://api.deepseek.com", "https://api.deepseek.com/v1"]:
		return "deepseek"
	if normalized == "https://api.mistral.ai/v1":
		return "mistral"
	if normalized == "https://open.bigmodel.cn/api/paas/v4":
		return "zhipu"
	if normalized in ["https://openrouter.ai", "https://openrouter.ai/api/v1"]:
		return "openrouter"
	if normalized in ["https://api.trustedrouter.com", "https://api.trustedrouter.com/v1"]:
		return "trustedrouter"
	if normalized in ["https://api.martllm.com", "https://api.martllm.com/v1"]:
		return "martllm"
	if normalized in ["https://api.aiapi.network", "https://api.aiapi.network/v1"]:
		return "aiapi_network"
	if normalized in ["http://localhost:11434/v1", "http://127.0.0.1:11434/v1"]:
		return "ollama"
	if normalized in ["http://localhost:1234/v1", "http://127.0.0.1:1234/v1"]:
		return "lmstudio"
	if normalized in ["http://localhost:8080/v1", "http://127.0.0.1:8080/v1"]:
		return "local_openai"
	return "custom"
