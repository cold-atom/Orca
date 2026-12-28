extends SceneTree

const Probe = preload("res://addons/orca/scripts/agent_compatibility_probe.gd")
const Registry = preload("res://addons/orca/scripts/provider_registry.gd")
const ORIGIN := "http://127.0.0.1:18473"

var _failures := PackedStringArray()


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	await _probe({"provider": "ollama", "base_url": ORIGIN + "/probe", "api_key": "", "model": "probe-model"})
	await _probe({"provider": "martllm", "base_url": ORIGIN + "/martllm-probe", "api_key": "martllm-fixture-key",
		"model": Registry.get_provider("martllm").definition()["default_model"], "confirmed_origin": ORIGIN})
	_finish()


func _probe(config: Dictionary) -> void:
	var probe := Probe.new()
	get_root().add_child(probe)
	var result: Dictionary = {}
	probe.probe_passed.connect(func(binding: Dictionary): result.merge({"kind": "passed", "binding": binding}, true))
	probe.probe_failed.connect(func(_binding: Dictionary, message: String): result.merge({"kind": "failed", "message": message}, true))
	_expect(probe.start_probe(config), "%s localhost probe should start" % config["provider"])
	var deadline := Time.get_ticks_msec() + 15000
	while result.is_empty() and Time.get_ticks_msec() < deadline:
		await process_frame
	_expect(result.get("kind") == "passed", "%s two-step localhost compatibility probe should pass: %s" % [config["provider"], result])
	var binding: Dictionary = result.get("binding", {})
	_expect(binding.get("origin") == ORIGIN and binding.get("model") == config["model"]
		and binding.get("provider") == config["provider"], "probe result should retain the exact normalized binding")
	_expect(binding.get("probe_version") == Probe.PROBE_VERSION, "continuation should establish only the current probe version")
	probe.queue_free()
	await process_frame


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)


func _finish() -> void:
	if _failures.is_empty():
		print("agent_compatibility_probe_integration_test: PASS")
		quit(0)
		return
	for failure in _failures:
		printerr("agent_compatibility_probe_integration_test: ", failure)
	quit(1)
