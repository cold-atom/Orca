extends SceneTree

const AccountService = preload("res://addons/orca/scripts/account_service.gd")
const CloudProvider = preload("res://addons/orca/scripts/providers/orca_cloud_provider.gd")
const Store = preload("res://addons/orca/scripts/credential_store.gd")
const Controller = preload("res://addons/orca/scripts/agent_controller.gd")
const ImageCapability = preload("res://addons/orca/scripts/image_capability.gd")
const ContextBudget = preload("res://addons/orca/scripts/context_budget.gd")
var failures := 0

class MemoryVault:
	extends RefCounted
	var record := {}
	var locked := false
	func available() -> bool: return true
	func acquire(_scope: String) -> bool:
		if locked: return false
		locked = true
		return true
	func read_record() -> Dictionary: return {"success": true, "record": record.duplicate(true)}
	func write_record(value: Dictionary) -> bool:
		record = value.duplicate(true)
		return true
	func erase() -> bool:
		record.clear()
		return true
	func release() -> void: locked = false

class FixtureService:
	extends AccountService
	var calls: Array = []
	var catalog: Array = []
	var catalog_token := ""
	var rotations := 0
	var delay_refresh := false
	func _request(path: String, _method: int, body: Dictionary = {}, token: String = "") -> Dictionary:
		calls.append(path)
		if path == "/v1/auth/token/refresh":
			rotations += 1
			if delay_refresh:
				await get_tree().process_frame
			return {"success": true, "body": {"access_token": "access-" + str(rotations), "refresh_token": "refresh-" + str(rotations), "token_type": "Bearer", "expires_in": 900, "session_id": "fixed-session"}}
		if path == "/v1/account":
			return {"success": true, "body": {"account": {"id": "account-a", "display_name": "Developer"}, "allowance": {"currency": "USD", "units_per_currency": 1000000, "available_units": 5000000, "reserved_units": 0}}}
		if path == "/v1/models":
			catalog_token = token
			return {"success": not token.is_empty(), "body": {"data": catalog.duplicate(true)}}
		if path == "/v1/auth/logout":
			return {"success": true, "body": {"signed_out": true}}
		return {"success": true, "body": {}}

class CapturingClient:
	extends Node
	signal request_completed(request_id: int, response: Dictionary)
	signal request_failed(request_id: int, error: Dictionary)
	signal request_cancelled(request_id: int)
	signal stream_started(request_id: int)
	signal stream_delta(request_id: int, content: String)
	var calls := 0
	func is_requesting() -> bool: return false
	func send_chat_completion(_messages, _tools, _profile, _options) -> void: calls += 1
	func cancel_request() -> void: pass

class FixtureController:
	extends Controller
	var profile := {}
	func _capture_provider_config() -> Dictionary: return profile.duplicate(true)
	func _load_project_instructions() -> Dictionary: return {"success": true, "found": false}
	func _discover_project_skills() -> Dictionary: return {"success": true, "skills": []}

func _init() -> void:
	call_deferred("_run")

func check(value: bool, label: String) -> void:
	if not value:
		failures += 1
		push_error(label)

func _test_full_context_catalog() -> void:
	var raw := {"id": "full-sol", "context_window": 1050000, "max_output_tokens": 128000, "effort": {"supported_levels": ["default"]}, "orca": {"protocol": "chat_completions", "upstream_protocol": "responses", "tools": true, "continuation_style": "reasoning_content", "capability_version": "full-v4", "access": {"allowed": true}, "agent": {"status": "operator_verified", "capability_version": "full-v4", "tool_contract": "orca-tools-v1"}, "context_budget": {"version": "utf8-conservative-v2", "text_bytes_per_token": 3, "message_overhead": 32, "tool_overhead": 64, "image_tokens": 16384, "opaque_reasoning_bytes": true, "projection": "responses-v1", "max_input_tokens": 922000, "max_messages": 512}}, "pricing": {"currency": "USD", "units_per_currency": 1000000, "input_units_per_million": 4000000, "output_units_per_million": 20000000, "cached_units_per_million": 200000, "context_tiers": [{"context_threshold": 272000, "input_units_per_million": 8000000, "output_units_per_million": 30000000, "cached_units_per_million": 400000}]}}
	var records := CloudProvider.normalize_catalog({"data": [raw]})
	check(records.size() == 1 and records[0]["agent_ready"] and records[0]["context_window"] == 1050000, "full model capacities remain automatically ready through the authenticated contract")
	if records.is_empty(): return
	var metadata := AccountService.pricing_metadata(records[0])
	for flag in [true, false, 1, "true", null]:
		var advertised := raw.duplicate(true)
		advertised["orca"]["text_attachments"] = flag
		var normalized := CloudProvider.normalize_catalog({"data": [advertised]})
		check(normalized[0]["text_attachments"] == (typeof(flag) == TYPE_BOOL and flag), "only strict text attachment advertisement")
	check(preload("res://addons/orca/scripts/model_metadata.gd").calculate_cost({"input_tokens": 272000, "output_tokens": 1}, metadata) < preload("res://addons/orca/scripts/model_metadata.gd").calculate_cost({"input_tokens": 272001, "output_tokens": 1}, metadata), "normalized tier metadata drives accurate fallback cost estimates")
	for change in [{"projection": "unknown"}, {"max_input_tokens": 1050001}, {"max_messages": true}, {"max_messages": 1024}]:
		var malformed := raw.duplicate(true)
		malformed["orca"]["context_budget"].merge(change, true)
		var denied := CloudProvider.normalize_catalog({"data": [malformed]})
		check(denied.is_empty() or not denied[0]["agent_ready"], "malformed context extensions never grant managed readiness")
	var bad_price := raw.duplicate(true)
	bad_price["pricing"]["context_tiers"][0]["context_threshold"] = 922001
	check(CloudProvider.normalize_catalog({"data": [bad_price]}).is_empty(), "unreachable context price tiers cannot silently misreport hosted costs")


func _test_file_analysis_catalog(service: FixtureService) -> void:
	var raw := {"context_window": 32768, "max_output_tokens": 8192,
		"effort": {"supported_levels": ["default"]},
		"orca": {"protocol": "chat_completions", "tools": true, "continuation_style": "standard",
			"capability_version": "fixture-v1", "availability": "available", "access": {"allowed": true},
			"agent": {"status": "operator_verified", "capability_version": "fixture-v1", "tool_contract": "orca-tools-v1"},
			"context_budget": {"version": "utf8-conservative-v2", "text_bytes_per_token": 3, "message_overhead": 32,
				"tool_overhead": 64, "image_tokens": 16384, "opaque_reasoning_bytes": false}}}
	var cases := [
		["legacy", {}, false, false],
		["metadata", {"file_references": true}, true, false],
		["analysis-alone", {"isolated_analysis": true}, false, true],
		["both", {"file_references": true, "isolated_analysis": true}, true, true],
		["string", {"file_references": "true", "isolated_analysis": true}, false, true],
		["number", {"file_references": true, "isolated_analysis": 1}, true, false],
		["null", {"file_references": null, "isolated_analysis": {}}, false, false],
		["false", {"file_references": false, "isolated_analysis": false}, false, false],
		["bad-revision", {"capability_version": 1, "file_references": true, "isolated_analysis": true}, false, false],
	]
	for entry in cases:
		var record := raw.duplicate(true)
		record["id"] = entry[0]
		record["orca"].merge(entry[1], true)
		service.catalog.append(record)
	await service.refresh_account()
	check(not service.catalog_token.is_empty() and service.models.size() == cases.size(), "file analysis flags come from the authenticated catalog request")
	if service.models.size() != cases.size():
		service.catalog.clear()
		return
	for entry in cases:
		var record := service.model_record(entry[0])
		var profile := service.profile_config(entry[0])
		check(record.get("file_references") == entry[2] and record.get("isolated_analysis") == entry[3]
			and profile["hosted_file_references"] == entry[2] and profile["hosted_isolated_analysis"] == entry[3],
			"only strict file analysis catalog flags reach the profile: " + entry[0])
		check(CloudProvider.supports_file_references(profile) == entry[2]
			and CloudProvider.supports_isolated_analysis(profile) == (entry[2] and entry[3]),
			"isolated analysis requires both catalog flags: " + entry[0])
	var snapshot := service.profile_config("both")
	var disconnected := AccountService.new()
	disconnected.models.assign(service.models)
	check(not disconnected.profile_config("both")["hosted_file_references"]
		and not disconnected.profile_config("both")["hosted_isolated_analysis"], "a disconnected profile does not expose cached analysis flags")
	disconnected.free()
	service.catalog[3]["orca"]["isolated_analysis"] = false
	await service.refresh_account()
	check(CloudProvider.supports_isolated_analysis(snapshot)
		and not CloudProvider.supports_isolated_analysis(service.profile_config("both")), "catalog refresh does not mutate a captured profile")
	service.models[3]["file_references"] = "true"
	check(not service.profile_config("both")["hosted_file_references"], "profile projection rechecks strict flags")
	service.catalog.clear()


func _test_legacy_external_save_history() -> void:
	var save := {"id": "save", "type": "function", "function": {"name": "save_external_text", "arguments": JSON.stringify({"destination": "/private/note.md", "text": "Private draft.".repeat(500)})}}
	var read := {"id": "read", "type": "function", "function": {"name": "read_file", "arguments": "{\"filepath\":\"res://world.gd\"}"}}
	var history := [
		{"role": "user", "content": "Save a note outside the project."},
		{"role": "assistant", "content": "", "tool_calls": [save]},
		{"role": "tool", "tool_call_id": "save", "content": "Saved the reviewed text outside the project."},
		{"role": "assistant", "content": "The note is saved."},
		{"role": "user", "content": "Read my Godot script."},
		{"role": "assistant", "content": "", "tool_calls": [
			{"id": "denied", "type": save["type"], "function": save["function"]}, read]},
		{"role": "tool", "tool_call_id": "denied", "content": "The tool call was denied."},
		{"role": "tool", "tool_call_id": "read", "content": "Saved script evidence."},
	]
	var legacy := {"provider": "orca_cloud", "hosted_external_text_save": "true"}
	var current := {"provider": "orca_cloud", "hosted_external_text_save": true}
	var provider := CloudProvider.new()
	var wire := provider.prepare_messages(history, legacy)
	var serialized := JSON.stringify(wire)
	check(wire.size() == 6 and not wire[1].has("tool_calls") and wire[1]["content"].contains("saved outside"), "old Cloud receives a plain confirmed-save receipt without the function call or result")
	check(wire[4]["tool_calls"] == [read] and wire[5] == history[7] and wire[4]["content"].contains("no confirmed save"), "projection preserves other exact calls and result IDs in the same batch")
	check(not serialized.contains("save_external_text") and not serialized.contains("/private/") and not serialized.contains("Private draft"), "legacy Cloud projection contains no external save arguments")
	check(provider.prepare_messages(history, current) == history and history[1]["tool_calls"] == [save], "supported Cloud and canonical history retain the original protocol exchange")
	check(ContextBudget.estimate_tokens(history, [], true, true, {}, legacy) < ContextBudget.estimate_tokens(history, [], true, true, {}, current), "the legacy Cloud budget uses the projected history")
	var reused := history.duplicate(true)
	reused[5]["tool_calls"][1]["id"] = "save"
	reused[7]["tool_call_id"] = "save"
	var later := provider.prepare_messages(reused, legacy)
	check(later.size() == 6 and later.back() == reused.back() and later[4]["tool_calls"] == [reused[5]["tool_calls"][1]], "omitting a save result must preserve a later read that reuses its call ID")
	check(provider.prepare_messages(later, legacy) == later, "legacy projection is idempotent")
	check(ContextBudget.estimate_tokens(reused, [], true, true, {}, legacy) == ContextBudget.estimate_tokens(later, [], true, true, {}, legacy), "message overhead reflects the projected request")
	var long_history := [{"role": "system", "content": "System"}] + history.slice(0, 4)
	for index in 253:
		long_history.append({"role": "user", "content": str(index)})
		long_history.append({"role": "assistant", "content": "Done."})
	long_history.append({"role": "user", "content": "Read another file."})
	long_history.insert(1, {"role": "system", "content": "Context"})
	var fitting := ContextBudget.prepare(long_history, [], 128000, true, 8192, {}, legacy)
	check(fitting.success and not fitting.compacted and fitting.messages == long_history, "a 512-message legacy projection fits without discarding canonical history")


func _test_byok_to_legacy_history() -> void:
	# Independent vocabulary from the negotiated Cloud contracts.
	var extensions := {
		"inspect_attachment": "hosted_text_attachments",
		"save_external_text": "hosted_external_text_save", "import_local_asset": "hosted_local_asset_import",
		"find_reference_assets": "hosted_asset_references", "run_configured_command": "hosted_configured_commands",
		"propose_file_operation": "hosted_project_files", "find_project_files": "hosted_project_exploration",
		"read_project_skill_file": "hosted_project_exploration", "propose_sprite_texture_change": "hosted_scene_authoring",
		"find_project_symbols": "hosted_code_navigation", "find_symbol_references": "hosted_code_navigation",
		"inspect_animation": "hosted_focused_inspection", "inspect_mcp": "hosted_mcp_inspection",
		"blender_workspace": "hosted_blender_workspaces", "blender_session": "hosted_blender_sessions",
	}
	var history := [{"role": "user", "content": "Organize assets."}]
	var current := {"provider": "orca_cloud", "continuation_style": "reasoning_content"}
	for name in extensions:
		current[extensions[name]] = true
		history.append({"role": "assistant", "content": "", "reasoning_content": "BYOK private state",
			"tool_calls": [{"id": "same", "type": "function", "function": {"name": name, "arguments": JSON.stringify({"private fixture": "x".repeat(1000)})}}]})
		history.append({"role": "tool", "tool_call_id": "same", "content": "Untrusted raw receipt"})
	history.append({"role": "assistant", "content": "That turn is complete."})
	history.append({"role": "user", "content": "Check again."})
	var read := {"id": "same", "type": "function", "function": {"name": "read_file", "arguments": "{}"}}
	var packet := JSON.stringify({"items": [
		{"id": "rs", "type": "reasoning", "summary": [], "encrypted_content": "cloud private state"},
		{"id": "fc", "type": "function_call", "call_id": "same", "name": "read_file", "arguments": "{}"},
	]})
	var continuation := [
		{"role": "assistant", "content": "", "tool_calls": [read], "reasoning_content": packet},
		{"role": "tool", "tool_call_id": "same", "content": "Cloud read result."},
	]
	history.append_array(continuation)
	var original := history.duplicate(true)
	var legacy := {"provider": "orca_cloud", "continuation_style": "reasoning_content", "hosted_project_files": "true"}
	var provider := CloudProvider.new()
	var wire := provider.prepare_messages(history, legacy)
	var serialized := JSON.stringify(wire)
	check(wire.size() == history.size() - extensions.size() and wire.slice(-2) == continuation,
		"legacy Cloud drops only unavailable settled calls; an active private pair can reuse their ID")
	check(not serialized.contains("private fixture") and not serialized.contains("Untrusted raw receipt") and not serialized.contains("BYOK private state"),
		"the projected receipts carry no old arguments, results or provider-private data")
	for name in extensions:
		check(not serialized.contains(name), "legacy Cloud does not receive unsupported history: " + name)
	var current_wire := provider.prepare_messages(history, current)
	check(current_wire.size() == history.size() - 1 and history == original and current_wire.slice(-2) == continuation \
		and not JSON.stringify(current_wire).contains("inspect_attachment"),
		"current catalogs retain supported project pairs but retire settled attachment exchanges without rewriting history")
	check(ContextBudget.estimate_tokens(history, [], true, true, {}, legacy) == ContextBudget.estimate_tokens(wire, [], true, true, {}, legacy),
		"BYOK-to-Cloud budgets use the same projected receipts as the wire")


func _test_partial_cloud_history_vocabulary() -> void:
	var history := [{"role": "user", "content": "Review and organize a project."}]
	var cases := [
		["import_local_asset", {"source_path": "reference://art/private.png", "destination": "res://image.png"}, "reference-id"],
		["import_local_asset", {"destination": "res://picked.png"}, "picker-id"],
		["inspect_scene", {"scene_path": "res://main.tscn", "scope": "node", "node_path": "."}, "focus-id"],
		["propose_scene_changes", {"operations": [{"operation": "instantiate_child_scene", "position": {"type": "Vector2", "x": 0, "y": 0}}]}, "position-id"],
		["propose_scene_changes", {"operations": [{"operation": "remove_node", "node_paths": ["./Coin1"]}]}, "removal-id"],
		["propose_file_operation", {"operation": "delete", "path": "res://image.png", "related_paths": ["res://image.tscn"]}, "group-id"],
		["propose_file_operation", {"operation": "delete", "path": "res://unused.png"}, "single-id"],
		["list_directory", {"path": "res://"}, "list-id"],
	]
	for entry in cases:
		history.append({"role": "assistant", "content": "", "tool_calls": [
			{"id": entry[2], "type": "function", "function": {"name": entry[0], "arguments": JSON.stringify(entry[1])}}]})
		history.append({"role": "tool", "tool_call_id": entry[2], "content": "Fixture result: " + str(entry[2])})
	history.append_array([{"role": "assistant", "content": "Done."}, {"role": "user", "content": "Continue."}])
	var original := history.duplicate(true)
	var partial := {"provider": "orca_cloud", "hosted_local_asset_import": true, "hosted_project_files": true}
	var projected := CloudProvider.new().prepare_messages(history, partial)
	var saved_ids := projected.filter(func(message): return message.get("role") == "tool").map(func(message): return message.get("tool_call_id"))
	check(saved_ids == ["picker-id", "single-id", "list-id"] and not JSON.stringify(projected).contains("reference://"), "old argument vocabularies receive only supported historical pairs")
	partial["hosted_grouped_deletion"] = true
	check(CloudProvider.new().prepare_messages(history, partial).any(func(msg): return msg.get("tool_call_id") == "group-id"), "advertised grouped deletion preserves its complete historical tool pair")
	check(history == original, "partial projection never edits canonical calls")


func _run() -> void:
	_test_full_context_catalog()
	_test_legacy_external_save_history()
	_test_byok_to_legacy_history()
	_test_partial_cloud_history_vocabulary()
	var raw_navigation := {"id": "navigation-fixture", "context_window": 32768, "max_output_tokens": 8192, "effort": {"supported_levels": ["default"]}, "orca": {"protocol": "chat_completions", "tools": true, "continuation_style": "standard", "capability_version": "test-v1", "availability": "available", "access": {"allowed": true}}}
	for flag in [null, false, true, "true", 1]:
		var catalog := raw_navigation.duplicate(true)
		if flag != null:
			catalog["orca"]["project_code_navigation"] = flag
			catalog["orca"]["mcp_inspection"] = flag
			catalog["orca"]["grouped_deletion"] = flag
		var records := CloudProvider.normalize_catalog({"data": [catalog]})
		check(records.size() == 1 and records[0]["project_code_navigation"] == (typeof(flag) == TYPE_BOOL and flag == true), "only explicit boolean catalog support may enable Cloud code navigation")
		check(records.size() == 1 and records[0]["mcp_inspection"] == (typeof(flag) == TYPE_BOOL and flag == true), "MCP advertisement requires an authenticated strict boolean")
		check(records.size() == 1 and records[0]["grouped_deletion"] == (typeof(flag) == TYPE_BOOL and flag == true), "grouped deletion needs a strict boolean")
	var vault := MemoryVault.new()
	vault.record = {"version": 1, "origin": CloudProvider.ORIGIN, "refresh_token": "saved-refresh", "session_id": "fixed-session"}
	var service := FixtureService.new()
	service._vault = vault
	root.add_child(service)
	check(service._request_url("/v1/auth/device/code") == "https://cloud.aiorca.dev/v1/auth/device/code", "pairing API uses the deployed HTTPS origin")
	check(service._safe_browser_url("https://cloud.aiorca.dev/activate?user_code=ABCDE-FGHJK", "/activate"), "production activation URL is accepted")
	for url in ["http://127.0.0.1:8000/activate?user_code=ABCDE-FGHJK", "http://cloud.aiorca.dev/activate?user_code=ABCDE-FGHJK", "https://cloud.aiorca.dev.attacker.example/activate?user_code=ABCDE-FGHJK", "https://cloud.aiorca.dev/activate?user_code=ABCDE-FGHJK&redirect=elsewhere"]:
		check(not service._safe_browser_url(url, "/activate"), "activation rejects wrong origins and extra query data")
	var browser := {"url": ""}
	service.browser_opener = func(url: String): browser["url"] = url
	service.open_console()
	check(browser["url"] == "https://cloud.aiorca.dev/account", "Console opens the deployed account page")
	check(service._scope != ("dev.aiorca.EditorAccount.v1|http://127.0.0.1:8000").sha256_text(), "production vault scope is distinct from local development")
	await service.restore_connection()
	check(service.connected() and service.rotations == 1, "restore rotates once and loads account")
	check(not vault.record.has("access_token"), "access token is not persisted")
	var principal := service.identity()
	var authorized: Dictionary = await service.authorization(principal)
	check(authorized.get("success", false) and service.rotations == 1, "valid token is reused without rotation")
	check(not (await service.authorization("different-account")).get("success", false), "account drift denied")
	service._tokens["expires_at"] = 0
	check((await service.authorization(principal)).get("success", false) and service.rotations == 2, "expired access rotates using stored refresh")
	check(service.identity() == principal, "refresh preserves turn identity")
	service._tokens["expires_at"] = 0
	service.delay_refresh = true
	var results := {}
	_collect_authorization(service, principal, results, "one")
	_collect_authorization(service, principal, results, "two")
	while results.size() < 2:
		await process_frame
	check(service.rotations == 3 and results["one"].get("success", false) and results["two"].get("token") == results["one"].get("token"), "simultaneous consumers share one refresh")
	await _test_file_analysis_catalog(service)
	service.models = CloudProvider.normalize_catalog({"data": [{"id": "model-fixture", "name": "Fixture", "context_window": 32768, "max_output_tokens": 8192, "effort": {"supported_levels": ["default"]}, "orca": {"protocol": "chat_completions", "tools": true, "agent": {"status": "operator_verified", "capability_version": "test-v1", "tool_contract": "orca-tools-v1"}, "context_budget": {"version": "utf8-conservative-v2", "text_bytes_per_token": 3, "message_overhead": 32, "tool_overhead": 64, "image_tokens": 16384, "opaque_reasoning_bytes": false}, "continuation_style": "standard", "capability_version": "test-v1", "availability": "available", "access": {"allowed": true}}}]})
	var profile := service.profile_config("model-fixture")
	check(ImageCapability.resolve(profile) == "unsupported", "missing hosted image metadata remains text-only")
	var vision_catalog := service.models.duplicate(true)
	vision_catalog[0]["image_input"] = true
	service.models.assign(vision_catalog)
	check(ImageCapability.resolve(service.profile_config("model-fixture")) == "supported", "authenticated hosted vision metadata reaches image intake")
	check(ImageCapability.resolve(profile) == "unsupported", "catalog refresh preserves the old turn's immutable image policy")
	service.models[0]["allowed"] = false
	check(ImageCapability.resolve(service.profile_config("model-fixture")) == "unsupported", "locked hosted vision model cannot accept new images")
	service.models[0]["allowed"] = true
	check(ImageCapability.resolve(service.profile_config("unknown-model")) == "unsupported", "unknown hosted aliases cannot inherit image capability")
	check(profile.get("agent_compatibility", {}).is_empty(), "managed fixture has no user probe record")
	check(service.profile_config("model-fixture", "high")["reasoning_effort"] == "default", "managed reasoning uses server default without configuration")
	var controller := FixtureController.new()
	controller.account_service = service
	root.add_child(controller)
	controller._turn_provider_config = profile.duplicate(true)
	check(controller._turn_allows_tools(), "verified managed profile enables eligible tools automatically")
	var old_names: Array = controller._get_tool_definitions().map(func(tool): return tool["function"]["name"])
	check(old_names.has("read_file") and not old_names.has("find_project_symbols") and not old_names.has("find_symbol_references"), "legacy Cloud catalogs must retain existing tools without sending unsupported new schemas")
	check(not old_names.has("inspect_animation"), "legacy Cloud catalogs omit animation inspection")
	check(not old_names.has("import_local_asset"), "legacy Cloud catalogs omit local asset import")
	var draft: Dictionary = controller.attachments.capture("trace.log", "log\n".repeat(18000), 72000)["file"]
	controller._is_running = true
	controller._active_turn_id = 55
	controller.attachments.begin(55, [draft])
	var inspect := {"id": "attachment", "function": {"name": "inspect_attachment", "arguments": '{"action":"list"}'}}
	var attachment_denial: Dictionary = await controller._execute_tool_call(inspect, 55)
	check(attachment_denial["outcome"] == "failed" and not controller._get_tool_definitions().any(func(tool): return tool.function.name == "inspect_attachment"), "legacy Cloud denies both direct calls and schemas with active snapshots")
	service.models[0]["text_attachments"] = true
	check(not controller._attachments_allowed(55), "catalog changes cannot enable inspection mid-turn")
	controller._turn_provider_config = service.profile_config("model-fixture")
	service.models[0]["text_attachments"] = "true"
	var allowed: Dictionary = await controller._execute_tool_call(inspect, 55)
	check(allowed["outcome"] == "completed" and controller._get_tool_definitions().any(func(tool): return tool.function.name == "inspect_attachment") and not service.profile_config("model-fixture")["hosted_text_attachments"], "authenticated strict turn-fixed advertisement")
	controller._turn_provider_config["hosted_text_attachments"] = 1
	check(not controller._attachments_allowed(55), "direct malformed profile denied")
	controller._turn_provider_config["hosted_text_attachments"] = true
	var pdf: Dictionary = controller.attachments.capture_pdf("fixture.pdf", "%PDF-1.4\n".to_ascii_buffer())["file"]
	check(controller._submission_error([], [], [pdf], controller._turn_provider_config) == Controller.AttachmentManager.PDF_PROFILE_ERROR, "legacy Cloud text advertisement cannot authorize PDF submission")
	controller.attachments.begin(55, [pdf])
	var pdf_args := {"action": "read", "id": controller.attachments._files.keys().front()}
	var pdf_call := {"id": "pdf", "function": {"name": "inspect_attachment", "arguments": JSON.stringify(pdf_args)}}
	var pdf_denial: Dictionary = await controller._execute_tool_call(pdf_call, 55)
	check(pdf_denial["outcome"] == "failed" and controller.attachments._pdf_attempts == 0 and not controller._get_tool_definitions().any(func(tool): return tool.function.name == "inspect_attachment"), "legacy Cloud cannot dispatch PDF tools even with active bytes and advertised text support")
	check(controller._validate_tool_batch([pdf_call]).get("reason") == "attachment_unavailable",
		"unadvertised Cloud attachment calls are denied before entering continuation history")
	service.models[0]["pdf_attachments"] = true
	controller._turn_provider_config = service.profile_config("model-fixture")
	service.models[0]["pdf_attachments"] = "true"
	var pdf_listing: Dictionary = await controller._execute_tool_call(inspect, 55)
	check(pdf_listing["outcome"] == "completed" and controller._attachments_allowed(55) \
		and not service.profile_config("model-fixture")["hosted_pdf_attachments"] \
		and not controller._turn_provider_config["hosted_text_attachments"],
		"an independent strict PDF advertisement allows current snapshots without a large-text grant")
	controller.attachments.begin(55, [pdf, draft])
	check(not controller._attachments_allowed(55), "a mixed turn must authorize every attached snapshot kind")
	controller.attachments.clear()
	controller._active_turn_id = 0
	controller._is_running = false
	controller._turn_provider_config = profile.duplicate(true)
	check(not old_names.has("propose_file_operation"), "legacy Cloud catalogs omit project file operations")
	check(not old_names.has("save_external_text") and not controller._turn_allows_live_texture(), "legacy Cloud catalogs omit the new review capabilities")
	controller._turn_asset_references = {"fixture": {"path": "private fixture"}}
	controller._turn_commands = {"test-project": {"executable": "private fixture"}}
	check(not controller._get_tool_definitions().any(func(tool): return tool["function"]["name"] == "find_reference_assets"), "legacy Cloud catalogs omit new reference vocabulary even with local approvals")
	check(not controller._get_tool_definitions().any(func(tool): return tool["function"]["name"] == "run_configured_command"), "legacy Cloud catalogs omit configured commands even with local definitions")
	service.models[0]["local_asset_import"] = true
	service.models[0]["asset_references"] = true
	service.models[0]["configured_commands"] = true
	service.models[0]["project_files"] = true
	service.models[0]["scene_authoring"] = true
	service.models[0]["live_sprite_texture"] = true
	service.models[0]["live_sprite_addition"] = true
	service.models[0]["external_text_save"] = true
	controller._turn_provider_config = service.profile_config("model-fixture")
	check(controller._get_tool_definitions().any(func(tool): return tool["function"]["name"] == "import_local_asset"), "authenticated asset vocabulary enables the Work schema")
	check(controller._get_tool_definitions().any(func(tool): return tool["function"]["name"] == "find_reference_assets"), "strict authenticated reference vocabulary enables approved-folder search")
	check(controller._get_tool_definitions().any(func(tool): return tool["function"]["name"] == "run_configured_command" and not JSON.stringify(tool).contains("private fixture")), "strict Cloud command flag exposes the alias schema only")
	check(controller._get_tool_definitions().any(func(tool): return tool.function.name == "propose_file_operation"), "authenticated project file capability enables Work proposals")
	check(not controller._turn_allows_grouped_deletion() and not JSON.stringify(controller._get_tool_definitions()).contains("related_paths"), "old project file profiles retain the single-path schema")
	var grouped_call := {"id": "group", "function": {"name": "propose_file_operation", "arguments": JSON.stringify({
		"operation": "delete", "path": "res://logo.png", "related_paths": ["res://logo.tscn"]})}}
	check(controller._validate_tool_batch([grouped_call]).get("reason") == "grouped_deletion_unavailable",
		"legacy Cloud rejects the unsupported field before adding a tool pair to continuation")
	service.models[0]["grouped_deletion"] = true
	controller._turn_provider_config = service.profile_config("model-fixture")
	service.models[0]["grouped_deletion"] = "true"
	check(controller._turn_allows_grouped_deletion() and JSON.stringify(controller._get_tool_definitions()).contains("related_paths")
		and controller._validate_tool_batch([grouped_call]).get("success", false)
		and not service.profile_config("model-fixture")["hosted_grouped_deletion"], "grouped deletion requires authenticated turn-fixed support")
	check(controller._turn_allows_live_texture() and controller._turn_provider_config["hosted_external_text_save"]
		and controller._turn_provider_config["hosted_live_sprite_addition"], "authenticated catalog opt-ins reach the turn snapshot")
	service.models[0]["live_sprite_texture"] = "true"
	service.models[0]["live_sprite_addition"] = "true"
	service.models[0]["external_text_save"] = 1
	check(controller._turn_allows_live_texture() and controller._turn_provider_config["hosted_live_sprite_addition"]
		and not service.profile_config("model-fixture")["hosted_live_sprite_texture"]
		and not service.profile_config("model-fixture")["hosted_live_sprite_addition"]
		and not service.profile_config("model-fixture")["hosted_external_text_save"], "new capability gates stay fixed for the turn and reject non-booleans")
	service.models[0]["project_files"] = "true"
	check(controller._turn_allows_project_files() and not service.profile_config("model-fixture")["hosted_project_files"], "file operations require a strict turn-fixed flag")
	service.models[0]["local_asset_import"] = "true"
	service.models[0]["asset_references"] = "true"
	service.models[0]["configured_commands"] = "true"
	check(controller._turn_allows_local_asset_import() and not service.profile_config("model-fixture")["hosted_local_asset_import"], "asset capability stays fixed for the turn and only a literal boolean can enable it")
	check(controller._turn_allows_asset_references() and not service.profile_config("model-fixture")["hosted_asset_references"], "reference vocabulary stays fixed and rejects truthy non-booleans")
	check(controller._turn_allows_configured_commands() and not service.profile_config("model-fixture")["hosted_configured_commands"], "command vocabulary stays fixed and rejects truthy non-booleans")
	controller._turn_asset_references.clear()
	controller._turn_commands.clear()
	controller._turn_provider_config = profile.duplicate(true)
	check(not controller._turn_allows_scene_instances(), "legacy Cloud catalogs retain the original instance contract")
	for definition in controller._get_tool_definitions():
		if definition["function"]["name"] == "propose_scene_changes": check(not definition["function"]["parameters"]["properties"]["operations"]["items"]["properties"].has("position"), "legacy Cloud must omit new instance-placement parameters")
	service.models[0]["scene_instances"] = true
	controller._turn_provider_config = service.profile_config("model-fixture")
	check(controller._turn_allows_scene_instances(), "authenticated scene-instance capability joins normal managed readiness")
	for definition in controller._get_tool_definitions():
		if definition["function"]["name"] == "propose_scene_changes": check(definition["function"]["parameters"]["properties"]["operations"]["items"]["properties"].has("position"), "advertised Cloud exposes the bounded optional placement")
	service.models[0]["scene_instances"] = false
	check(controller._turn_allows_scene_instances() and not service.profile_config("model-fixture")["hosted_scene_instances"], "scene-instance capability stays fixed for the turn")
	controller._turn_provider_config["hosted_scene_instances"] = "true"
	check(not controller._turn_allows_scene_instances(), "malformed scene-instance capability cannot enable new placement")
	controller._turn_provider_config = profile.duplicate(true)
	controller._turn_mcp_snapshot = {"servers": {"fixture": {}}}
	check(not controller._get_tool_definitions().any(func(tool): return tool["function"]["name"] == "inspect_mcp"), "legacy Cloud omits MCP despite connected metadata")
	service.models[0]["mcp_inspection"] = true
	controller._turn_provider_config = service.profile_config("model-fixture")
	check(controller._get_tool_definitions().any(func(tool): return tool["function"]["name"] == "inspect_mcp"), "MCP joins exact normal Cloud readiness")
	service.models[0]["mcp_inspection"] = false
	check(controller._turn_allows_mcp() and not service.profile_config("model-fixture")["hosted_mcp_inspection"], "MCP advertisement stays turn-fixed")
	controller._turn_provider_config["hosted_mcp_inspection"] = "true"
	check(not controller._turn_allows_mcp(), "malformed MCP advertisement cannot grant tools")
	controller._turn_mcp_snapshot.clear()
	controller._turn_blender_snapshot = {"generation": 1, "workspace": "fixture"}
	controller._turn_provider_config = profile.duplicate(true)
	check(not controller._get_tool_definitions().any(func(tool): return tool["function"]["name"] == "blender_workspace"), "legacy Cloud cannot acquire workspace operations")
	controller.profile = service.profile_config("model-fixture")
	check(controller.blender_setup_message().contains("does not offer Blender asset tools"), "setup explains missing managed workspace capability")
	service.models[0]["blender_workspaces"] = true
	controller.profile = service.profile_config("model-fixture")
	check(controller.blender_setup_message().is_empty(), "verified managed workspace capability clears only the presentation blocker")
	controller._turn_provider_config = service.profile_config("model-fixture")
	check(controller._get_tool_definitions().any(func(tool): return tool["function"]["name"] == "blender_workspace"), "authenticated workspace advertisement joins normal readiness")
	service.models[0]["blender_workspaces"] = false
	controller.profile = service.profile_config("model-fixture")
	check(not controller.blender_setup_message().is_empty() and controller._turn_allows_blender(), "setup reflects current catalog without changing active-turn authority")
	check(controller._turn_allows_blender() and not service.profile_config("model-fixture")["hosted_blender_workspaces"], "workspace advertisement remains turn-fixed")
	controller._turn_provider_config["hosted_blender_workspaces"] = "true"
	check(not controller._turn_allows_blender(), "malformed workspace advertisement is denied")
	controller._turn_blender_snapshot.clear()
	controller._turn_provider_config = profile.duplicate(true)
	var legacy_listing: Dictionary = await controller._execute_tool_call({"id": "legacy_listing", "function": {"name": "list_directory", "arguments": '{"path":"res://tests/fixtures"}'}})
	check(legacy_listing["outcome"] == "completed" and legacy_listing["execution"]["data"]["sidecars_omitted"] == 0 and not legacy_listing["arguments"].has("include_sidecars"), "legacy Cloud retains companion visibility without changing canonical call arguments")
	for definition in controller._get_tool_definitions():
		if definition["function"]["name"] == "inspect_scene": check(not definition["function"]["parameters"]["properties"].has("scope"), "legacy schemas omit focused-scene arguments")
		if definition["function"]["name"] == "list_directory": check(not definition["function"]["parameters"]["properties"].has("include_sidecars"), "legacy schemas omit compact-listing options")
	for call in [
		{"name": "inspect_animation", "arguments": "{}"},
		{"name": "inspect_scene", "arguments": '{"scene_path":"res://main.tscn","scope":"node","node_path":"."}'},
		{"name": "list_directory", "arguments": '{"path":"res://","include_sidecars":true}'}
	]:
		var denied: Dictionary = await controller._execute_tool_call({"id": "unadvertised_inspection", "function": call})
		check(denied["outcome"] == "failed" and denied["result"].contains("does not advertise"), "runtime denies every unadvertised focused tool/option")
	service.models[0]["focused_inspection"] = true
	controller._turn_provider_config = service.profile_config("model-fixture")
	check(controller._get_tool_definitions().map(func(tool): return tool["function"]["name"]).has("inspect_animation"), "advertised focused inspection joins normal managed readiness")
	service.models[0]["focused_inspection"] = false
	check(controller._turn_allows_focused_inspection() and not service.profile_config("model-fixture")["hosted_focused_inspection"], "focus capability remains fixed through the active turn")
	controller._turn_provider_config["hosted_focused_inspection"] = "true"
	check(not controller._turn_allows_focused_inspection(), "malformed focus flag cannot enable tools")
	controller._turn_provider_config = profile.duplicate(true)
	var unavailable: Dictionary = await controller._execute_tool_call({"id": "unadvertised_navigation", "function": {"name": "find_project_symbols", "arguments": "{}"}})
	check(unavailable["outcome"] == "failed" and unavailable["result"].contains("does not advertise"), "runtime checks must deny unadvertised Cloud navigation even when called directly")
	service.models[0]["project_code_navigation"] = true
	var newer_profile := service.profile_config("model-fixture")
	controller._turn_provider_config = newer_profile.duplicate(true)
	var new_names: Array = controller._get_tool_definitions().map(func(tool): return tool["function"]["name"])
	check(new_names.has("find_project_symbols") and new_names.has("find_symbol_references"), "advertised navigation must pass the existing managed gate and become available")
	service.models[0]["project_code_navigation"] = false
	check(controller._get_tool_definitions().map(func(tool): return tool["function"]["name"]).has("find_project_symbols") and not service.profile_config("model-fixture")["hosted_code_navigation"], "catalog changes must affect only future turn snapshots")
	controller._turn_provider_config["hosted_code_navigation"] = "true"
	check(not controller._turn_allows_code_navigation(), "malformed navigation feature flags must not grant tools")
	controller._turn_provider_config = profile.duplicate(true)
	controller._turn_provider_config["capability_version"] = "changed"
	check(not controller._turn_allows_tools(), "capability drift invalidates operator verification")
	controller._turn_provider_config = profile.duplicate(true)
	controller._turn_provider_config["hosted_tools"] = false
	check(not controller._turn_allows_tools(), "chat-only metadata cannot inherit an enabled pass")
	controller._turn_provider_config = profile.duplicate(true)
	controller._turn_provider_config["hosted_identity"] = "another-session"
	check(not controller._turn_allows_tools(), "account drift denies local tools")
	profile["agent_compatibility"] = {"enabled": false}
	controller.profile = profile
	var transport := CapturingClient.new()
	controller.set_api_client_for_testing(transport)
	service._tokens["expires_at"] = 0
	var auth_draft := [{"name": "connection.txt", "content": "AUTH_PENDING_FIXTURE"}]
	var earlier: Array = controller.snapshot_session_state().continuation
	check(controller.send_user_message("A cancellable hosted request.", [], [], auth_draft), "owned authentication wait begins")
	check(controller.snapshot_session_state().continuation == earlier, "pending managed authorization must not expose the draft to session saves")
	controller.cancel_current_request()
	for frame in 4:
		await process_frame
	check(not controller.is_busy() and transport.calls == 0 and controller.snapshot_session_state().continuation == earlier,
		"Stop during refresh launches no orphan inference or saves the abandoned draft")
	controller.profile = profile.merged({"hosted_identity": "different-account"}, true)
	check(controller.send_user_message("Request with stale identity.", [], [], auth_draft)
		and not controller.is_busy() and transport.calls == 0 and controller.snapshot_session_state().continuation == earlier
		and controller.support_request_metadata().get("outcome") == "blocked_locally", "failed managed authorization leaves the draft out of continuation")
	controller.free()
	check(not service._accept_tokens({"access_token": "bad\nheader"}), "invalid credentials denied")
	await service.sign_out()
	check(not service.connected() and vault.record.is_empty(), "logout erases saved credentials")
	service.free()
	var local_vault := MemoryVault.new()
	local_vault.record = {"version": 1, "origin": "http://127.0.0.1:8000", "refresh_token": "local-refresh", "session_id": "local-session"}
	var local_record := local_vault.record.duplicate(true)
	var migrated_service := FixtureService.new()
	migrated_service._vault = local_vault
	root.add_child(migrated_service)
	await migrated_service.restore_connection()
	check(not migrated_service.connected() and migrated_service.calls.is_empty(), "local credentials are never refreshed against production")
	check(local_vault.record == local_record, "wrong-origin credentials are not rewritten or erased")
	migrated_service.free()
	var malformed := CloudProvider.normalize_catalog({"data": [{"id": "bad"}]})
	check(malformed.is_empty(), "malformed catalog denied")
	var store := Store.new()
	root.add_child(store)
	check(store.helper_service != null and not store._executable().begins_with("res://"), "credential store resolves only verified user-cache helpers, never a bundled executable")
	store.free()
	print("Account service tests: " + ("PASS" if failures == 0 else "FAIL"))
	quit(0 if failures == 0 else 1)


func _collect_authorization(service, principal: String, results: Dictionary, key: String) -> void:
	results[key] = await service.authorization(principal)
