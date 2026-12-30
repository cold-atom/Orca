extends SceneTree

const ApiClient = preload("res://addons/orca/scripts/api_client.gd")
const ChatContinuation = preload("res://addons/orca/scripts/chat_continuation.gd")
const RequestTimeouts = preload("res://addons/orca/scripts/request_timeouts.gd")
const Cloud = ApiClient.CloudProvider
const Job = ApiClient.IsolatedJob

class RequestCapture extends ApiClient:
	var bodies: Array[Dictionary] = []
	func _perform_request(_id: int, _endpoint: Dictionary, _headers: PackedStringArray, body: Dictionary, _usage_retry: bool, _connect_retries: int) -> void:
		bodies.append(body.duplicate(true))

class FixtureAccount extends RefCounted:
	var principal := "fixture-account"
	func connected() -> bool: return not principal.is_empty()
	func identity() -> String: return principal

var _failures := PackedStringArray()


func _init() -> void:
	_test_media_types()
	_test_fragmented_sse_and_eof_flush()
	_test_stream_cancellation_reentry()
	_test_streamed_tool_metadata()
	_test_structured_error_metadata()
	_test_cloud_interruption_metadata()
	_test_provider_error_formatting()
	_test_private_responses_errors()
	_test_required_auth_configuration()
	_test_timeout_policy()
	_test_tool_call_validation()
	_test_serial_tool_requests()
	_test_managed_file_analysis_requests()
	_test_managed_evidence()
	_test_completion_validation()
	_test_prepared_request_cancellation()
	_test_terminal_signal_ownership()
	if _failures.is_empty():
		print("api_client_test: PASS")
		quit(0)
		return
	for failure in _failures:
		printerr("api_client_test: ", failure)
	quit(1)


func _test_media_types() -> void:
	var client = ApiClient.new()
	_expect(client._is_json_media_type("application/json"), "application/json should be recognized")
	_expect(client._is_json_media_type("application/problem+json"), "+json media types should be recognized")
	_expect(not client._is_json_media_type("text/event-stream"), "SSE must not be treated as JSON")
	client.free()


func _test_timeout_policy() -> void:
	for provider_id in ["ollama", "lmstudio", "local_openai", "openai", "azure", "custom", "orca_cloud"]:
		var resolved := RequestTimeouts.resolve({"provider": provider_id})
		_expect(resolved.get("response_start_ms") == (300000 if provider_id in ["ollama", "lmstudio", "local_openai"] else 30000), "response-start defaults must accommodate local loading: " + provider_id)
		_expect(resolved.get("inactivity_ms") == 60000, "inactivity defaults must remain one minute")
		_expect(resolved.get("legacy_defaults") == not RequestTimeouts.is_local(provider_id), "non-local defaults must preserve the original separate header/body waits")
		_expect(RequestTimeouts.probe_timeout_seconds({"provider": provider_id}) == (780.0 if RequestTimeouts.is_local(provider_id) else 45.0), "default probe budgets must preserve hosted behavior and accommodate local loading")
	var client := ApiClient.new()
	var failures: Array[Dictionary] = []
	client.request_failed.connect(func(_id: int, error: Dictionary): failures.append(error))
	for field in [RequestTimeouts.RESPONSE_START_FIELD, RequestTimeouts.INACTIVITY_FIELD]:
		for invalid in [null, true, "300", 0, 9, 601, 3600, 10.5, INF, NAN, {}]:
			var config := {"provider": "ollama", "base_url": "http://127.0.0.1:1/v1", "model": "fixture", field: invalid}
			_expect(not RequestTimeouts.resolve(config).get("success", true), "malformed/disabled/excessive timeout must fail: " + str(invalid))
			client.send_chat_completion([{"role": "user", "content": "test"}], [], config)
			_expect(failures[-1].get("category") == "configuration" and not client.is_requesting() and client._http_client == null, "invalid timeout must fail before any connection")
		for valid in [10, 600, 300.0]:
			_expect(RequestTimeouts.resolve({field: valid}).get("success", false), "bounded whole-second values must be accepted")
	var managed := RequestTimeouts.resolve({"provider": "orca_cloud", RequestTimeouts.RESPONSE_START_FIELD: 600, RequestTimeouts.INACTIVITY_FIELD: "bad"})
	_expect(managed.get("response_start_ms") == 30000 and managed.get("inactivity_ms") == 60000, "managed timing cannot be overridden by editable profile data")
	_expect(RequestTimeouts.probe_timeout_seconds({"provider": "ollama"}) == 780.0, "local two-step probe must allow model loading within one bounded deadline")
	_expect(RequestTimeouts.probe_timeout_seconds({RequestTimeouts.RESPONSE_START_FIELD: 600, RequestTimeouts.INACTIVITY_FIELD: 600}) == 1200.0, "probe must never exceed its two-request hard cap")
	_expect(RequestTimeouts.probe_timeout_seconds({"provider": "orca_cloud"}) == 45.0, "managed probe timing remains fixed")
	var hosted := {"provider": "azure", RequestTimeouts.RESPONSE_START_FIELD: 180, RequestTimeouts.INACTIVITY_FIELD: 90, RequestTimeouts.CUSTOM_ENABLED_FIELD: false}
	var standard := RequestTimeouts.resolve(hosted)
	_expect(standard.get("response_start_ms") == 30000 and standard.get("inactivity_ms") == 60000 and standard["values"][RequestTimeouts.RESPONSE_START_FIELD] == 180, "off must retain stored custom values while using built-in timing")
	_expect(RequestTimeouts.probe_timeout_seconds(hosted) == 45.0, "disabled hosted customization must retain the original 45-second probe")
	hosted[RequestTimeouts.CUSTOM_ENABLED_FIELD] = true
	var custom := RequestTimeouts.resolve(hosted)
	_expect(custom.get("response_start_ms") == 180000 and custom.get("inactivity_ms") == 90000 and not custom.get("legacy_defaults", true), "explicit hosted opt-in must use a shared custom response-start budget")
	_expect(RequestTimeouts.probe_timeout_seconds(hosted) == 600.0, "hosted opt-in must derive its bounded two-request probe budget")
	for invalid in [null, "true", 1, {}]:
		hosted[RequestTimeouts.CUSTOM_ENABLED_FIELD] = invalid
		_expect(not RequestTimeouts.resolve(hosted).get("success", true), "custom-timeout flags must be strictly boolean")
		var config := hosted.merged({"base_url": "http://127.0.0.1:1/v1", "model": "fixture", "api_key": "synthetic-key"}, true)
		client.send_chat_completion([{"role": "user", "content": "test"}], [], config)
		_expect(failures[-1].get("category") == "configuration" and failures[-1]["message"].contains("custom-timeout") and not client.is_requesting() and client._http_client == null, "invalid opt-in flags must fail before creating transport or headers")
	client.free()


func _test_fragmented_sse_and_eof_flush() -> void:
	var client = ApiClient.new()
	client._reset_stream_state()
	var deltas := PackedStringArray()
	client.stream_delta.connect(func(_request_id: int, content: String): deltas.append(content))
	client._lifecycle_request_id = 11
	var event := "data: {\"choices\":[{\"delta\":{\"content\":\"Hello\"},\"finish_reason\":\"stop\"}]}\n\n"
	var bytes := event.to_utf8_buffer()
	client._consume_sse_bytes(bytes.slice(0, 17))
	client._consume_sse_bytes(bytes.slice(17))
	client._consume_sse_bytes("data: [DONE]".to_utf8_buffer())
	client._finish_sse_input()
	_expect("".join(deltas) == "Hello", "fragmented SSE content should be reconstructed")
	_expect(client._stream_done, "an unterminated final DONE event should complete at clean EOF")
	_expect(client._raw_response.is_empty(), "SSE parsing should not retain a raw response copy")
	client.free()


func _test_stream_cancellation_reentry() -> void:
	var client := ApiClient.new()
	client._is_requesting = true
	client._request_serial = 9
	client.stream_delta.connect(func(_id: int, _text: String):
		client.cancel_request()
		# Represent a new request started synchronously by the ending-turn UI.
		client._request_serial += 1
		client._line_buffer = "new-request-buffer".to_utf8_buffer())
	client._consume_sse_bytes("data: {\"choices\":[{\"delta\":{\"content\":\"old\",\"reasoning_content\":\"stale-private\"},\"finish_reason\":\"stop\"}]}\n\ndata: [DONE]\n\n".to_utf8_buffer())
	_expect(client._line_buffer.get_string_from_utf8() == "new-request-buffer" and client._reasoning_content.is_empty() and not client._stream_done, "old buffered events must not modify a synchronously reentered request after Stop")
	client.free()


func _test_streamed_tool_metadata() -> void:
	var client = ApiClient.new()
	client._reset_stream_state()
	client._accumulate_tool_call({
		"index": 0,
		"id": "call_1",
		"type": "function",
		"function": {"name": "read_file", "arguments": "{}"},
		"extra_content": {"google": {"thought_signature": "opaque-"}}
	})
	client._accumulate_tool_call({
		"index": 0,
		"extra_content": {"google": {"thought_signature": "signature"}}
	})
	var tool_call: Dictionary = client._tool_calls.get(0, {})
	_expect(tool_call.get("extra_content", {}).get("google", {}).get("thought_signature") == "opaque-signature", "streamed tool calls should preserve fragmented opaque provider metadata")
	_expect(client._validate_tool_calls().is_empty(), "opaque tool metadata should not invalidate an otherwise valid call")
	client.free()


func _test_structured_error_metadata() -> void:
	var client = ApiClient.new()
	client._request_phase = "receiving_response"
	client._response_code = 200
	client._response_bytes_received = 4096
	client._assistant_content_bytes = 10
	var error: Dictionary = client._make_error("Disconnected", "connection", false)
	_expect(error.get("phase") == "receiving_response", "failure metadata should retain its transport phase")
	_expect(error.get("http_status") == 200, "failure metadata should retain its HTTP status")
	_expect(error.get("bytes_received") == 4096, "failure metadata should retain received bytes")
	_expect(error.get("partial_response") == true, "failure metadata should identify partial output")
	client.free()


func _test_cloud_interruption_metadata() -> void:
	for code in ["rate_limited", "concurrency_limited", "free_budget_exhausted", "free_budget_unavailable"]:
		var client := ApiClient.new()
		client._configured_provider = "orca_cloud"
		client._response_code = 503 if code == "free_budget_unavailable" else 429
		client._cloud_metadata = {"retry_after": 17}
		var error := client._normalized_cloud_error({"code": code, "message": "PRIVATE_PROVIDER_TEXT"})
		_expect(error["code"] == code and error["known_pre_submission"] and error["retryable"], "Cloud admission failures retain their precise reason and safe retry guidance")
		_expect(error["message"].contains("17 second") and not error["message"].contains("PRIVATE_PROVIDER_TEXT"), "bounded wait is displayed without raw provider data")
		client._cloud_error = error
		client._is_requesting = true
		client._request_serial = 1
		client._request_may_have_usage = true
		client._fail_request(1, error["message"], "http", false)
		_expect(not client.last_request_may_have_usage(), "verified pre-admission rejection must not erase previously settled session usage")
		client.free()
	var ambiguous := ApiClient.new()
	ambiguous._response_code = 200
	var streamed := ambiguous._normalized_cloud_error({"code": "rate_limited"})
	_expect(not streamed["known_pre_submission"], "a streamed error on an accepted HTTP request cannot claim unmetered admission failure")
	ambiguous._response_code = 429
	var unknown := ambiguous._normalized_cloud_error({"code": "unexpected-provider-code"})
	_expect(unknown["code"] == "capacity_limited" and not unknown["known_pre_submission"], "unknown HTTP 429 reasons must remain ambiguous rather than being invented as account rate exhaustion")
	for invalid in ["", "-1", "+1", "1.5", "1e3", "3601", "99999", "Wed, 21 Oct 2026 07:28:00 GMT"]:
		_expect(ApiClient._bounded_retry_after(invalid) == 0, "malformed or excessive Retry-After is omitted")
	_expect(ApiClient._bounded_retry_after("17") == 17 and ApiClient._bounded_retry_after("3600") == 3600, "integer Retry-After is bounded and preserved")
	ambiguous.free()


func _test_tool_call_validation() -> void:
	var client = ApiClient.new()
	client._tool_calls = {
		0: {"id": "", "type": "function", "function": {"name": "read_file", "arguments": "{}"}}
	}
	_expect(not client._validate_tool_calls().is_empty(), "empty tool-call IDs should be rejected")
	client._tool_calls = {
		0: {"id": "call_1", "type": "function", "function": {"name": "read_file", "arguments": "{}"}},
		1: {"id": "call_1", "type": "function", "function": {"name": "search_files", "arguments": "{}"}}
	}
	_expect(not client._validate_tool_calls().is_empty(), "duplicate tool-call IDs should be rejected")
	client._tool_calls = {
		0: {"id": "call_1", "type": "function", "function": {"name": "read_file", "arguments": "{}"}}
	}
	_expect(client._validate_tool_calls().is_empty(), "valid tool calls should be accepted")
	var duplicate_json_calls := [
		{"id": "call_json", "type": "function", "function": {"name": "read_file", "arguments": "{}"}},
		{"id": "call_json", "type": "function", "function": {"name": "search_files", "arguments": "{}"}}
	]
	_expect(not client._validate_tool_call_array(duplicate_json_calls).is_empty(), "non-streamed JSON duplicate tool IDs should be rejected")
	var too_many := []
	for index in range(ApiClient.MAX_TOOL_CALLS_PER_RESPONSE + 1):
		too_many.append({"id": "call_%d" % index, "type": "function", "function": {"name": "read_file", "arguments": "{}"}})
	_expect(not client._validate_tool_call_array(too_many).is_empty(), "one provider response must have a bounded tool-call count")
	_expect(not client._validate_tool_call_array([{"id": "call_bad", "function": {"name": "read_file", "arguments": {}}}]).is_empty(), "tool arguments must remain protocol strings")
	_expect(not client._validate_tool_call_array([{"id": "call_type", "type": "custom", "function": {"name": "read_file", "arguments": "{}"}}]).is_empty(), "only function tool-call types should be accepted")
	_expect(not client._validate_tool_call_array([{"id": "call_missing_args", "type": "function", "function": {"name": "stop_game"}}]).is_empty(), "missing tool-call arguments should be rejected before side effects")
	_expect(not client._validate_json_response({"choices": [{"message": "invalid"}]}).is_empty(), "non-streamed JSON assistant messages must have a valid dictionary shape")
	_expect(not client._validate_json_response({"choices": []}).is_empty(), "non-streamed JSON responses must contain a choice")
	_expect(client._validate_json_response({"choices": [{"message": {"content": "ok"}, "finish_reason": "stop"}]}).is_empty(), "valid non-streamed JSON assistant messages should pass validation")
	client.free()


func _test_private_responses_errors() -> void:
	const ECHO := "PRIVATE_RESPONSE_ERROR_ECHO"
	var client := RequestCapture.new()
	var failures: Array[Dictionary] = []
	client.request_failed.connect(func(_id: int, error: Dictionary): failures.append(error))
	var config := {"provider": "azure", "base_url": "http://127.0.0.1:1/openai/v1", "model": "fixture", "api_key": "synthetic", "api_mode": "responses"}
	var messages := [{"role": "user", "content": "Inspect", "text_attachments": [{"name": "fixture.pdf", "kind": "pdf", "bytes": 100}]}]
	client.send_chat_completion(messages, [], config)
	client._consume_sse_bytes(("data: " + JSON.stringify({"type": "response.failed", "response": {"error": {"message": ECHO}}}) + "\n\n").to_utf8_buffer())
	_expect(client._stream_done and client._stream_error == "Responses did not complete successfully.", "Responses SSE must not expose attachment error text")
	client.cancel_request()
	client.send_chat_completion(messages, [], config)
	client._raw_response = JSON.stringify({"status": ECHO, "error": {"message": ECHO}}).to_utf8_buffer()
	client._complete_json_response(client._request_serial)
	_expect(failures.size() == 1 and failures[0].message.contains("status: unknown") and not failures[0].message.contains(ECHO), "Responses JSON must not expose an unrecognized status or error detail")
	client.free()


func _test_serial_tool_requests() -> void:
	var client := RequestCapture.new()
	var failures: Array[Dictionary] = []
	client.request_failed.connect(func(_id: int, error: Dictionary): failures.append(error))
	var external := [{"type": "function", "function": {"name": "blender_workspace", "parameters": {"type": "object", "properties": {}}}}]
	var read := [{"type": "function", "function": {"name": "read_file", "parameters": {"type": "object", "properties": {}}}}]
	for profile in [
		{"provider": "openai", "base_url": "https://api.openai.com/v1", "model": "gpt-6.1-sol", "api_key": "synthetic"},
		{"provider": "azure", "base_url": "http://127.0.0.1:1/v1", "model": "gpt-6.1-sol", "api_key": "synthetic", "api_mode": "chat_completions"},
		{"provider": "azure", "base_url": "http://127.0.0.1:1/v1", "model": "gpt-6.1-sol", "api_key": "synthetic", "api_mode": "responses"}
	]:
		var before: Dictionary = profile.duplicate(true)
		client.send_chat_completion([{"role": "user", "content": "Create an asset"}], external, profile)
		_expect(not client.bodies.is_empty() and client.bodies.back().get("parallel_tool_calls", true) == false, "actual OpenAI/Foundry request body disables parallel generation for workspace tools")
		_expect(profile == before, "serial generation policy never alters the fixed provider profile")
		client.cancel_request()
		client.send_chat_completion([{"role": "user", "content": "Inspect"}], read, profile)
		_expect(not client.bodies.back().has("parallel_tool_calls"), "ordinary project read batches keep their existing generation behavior")
		client.cancel_request()
		client.send_chat_completion([{"role": "user", "content": "Correct the batch"}], read, profile, {ApiClient.SERIAL_TOOL_CALLS_OPTION: true})
		_expect(client.bodies.back().get("parallel_tool_calls", true) == false, "correction requests disable parallel generation even without workspace schemas")
		client.cancel_request()
		client.send_chat_completion([{"role": "user", "content": "Finish"}], [], profile, {ApiClient.SERIAL_TOOL_CALLS_OPTION: true})
		_expect(not client.bodies.back().has("parallel_tool_calls") and not client.bodies.back().has("tools"), "no-tools finalization never sends tool generation fields")
		client.cancel_request()
	for provider_id in ["custom", "ollama", "deepseek"]:
		var profile := {"provider": provider_id, "base_url": "http://127.0.0.1:1/v1", "model": "fixture", "api_key": "synthetic"}
		if provider_id == "deepseek": profile["base_url"] = "https://api.deepseek.com"
		client.send_chat_completion([{"role": "user", "content": "Inspect"}], external, profile)
		_expect(not client.bodies.back().has("parallel_tool_calls"), "unknown/local/DeepSeek contracts do not inherit an unsupported generation field")
		client.cancel_request()
	client.send_chat_completion([{"role": "user", "content": "Inspect"}], external, {"provider": "azure", "base_url": "http://127.0.0.1:1/v1", "model": "DeepSeek", "api_mode": "chat_completions", "continuation_style": "deepseek", "api_key": "synthetic"})
	_expect(not client.bodies.back().has("parallel_tool_calls"), "explicit Azure DeepSeek Chat profile retains its wire contract")
	client.cancel_request()
	var cloud := {"provider": "orca_cloud", "base_url": ApiClient.ProviderRegistry.get_provider("orca_cloud").definition()["base_url"], "model": "fixture", "api_key": "synthetic-account-token"}
	client.send_chat_completion([{"role": "user", "content": "Inspect"}], external, cloud, {ApiClient.SERIAL_TOOL_CALLS_OPTION: true})
	_expect(not client.bodies.back().has("parallel_tool_calls"), "managed request body retains its existing strict contract")
	client.cancel_request()
	_expect(failures.is_empty(), "captured generation-policy requests validate without network errors")
	var count := client.bodies.size()
	client.send_chat_completion([{"role": "user", "content": "Invalid"}], read, {"provider": "custom", "base_url": "http://127.0.0.1:1/v1", "model": "fixture", "api_key": "synthetic"}, {ApiClient.SERIAL_TOOL_CALLS_OPTION: "true"})
	_expect(client.bodies.size() == count and failures.back().get("category") == "configuration", "malformed serial policy fails before dispatch")
	client.free()


func _managed_analysis_profile() -> Dictionary:
	return {"provider": "orca_cloud", "base_url": Cloud.BASE_URL, "model": "fixture", "api_key": "synthetic",
		"continuation_style": "reasoning_content", "hosted_identity": "fixture-account", "capability_version": "fixture-v1",
		"hosted_verified_capability": "fixture-v1", "hosted_context_policy": {"version": "utf8-conservative-v2"},
		"hosted_tools": true, "hosted_agent_ready": true, "hosted_allowed": true, "hosted_available": true,
		"hosted_file_references": true, "hosted_isolated_analysis": true, "hosted_project_files": true,
		"hosted_image_input": true, ChatContinuation.TURN_FIELD: "file-analysis-turn"}


func _test_managed_file_analysis_requests() -> void:
	var profile := _managed_analysis_profile()
	var user := {"role": "user", "content": "Inspect the selected files."}
	var schemas := ([Cloud.FILE_REFERENCE_TOOL] + Job.TOOL_NAMES).map(func(name):
		return {"type": "function", "function": {"name": name, "parameters": {"type": "object", "properties": {}}}})
	_expect(ApiClient.build_request_body([user], schemas, profile, true, 0).get("success"), "the fully negotiated request accepts exactly the new tool vocabulary")
	for change in [{"hosted_file_references": "true"}, {"hosted_agent_ready": false},
			{"hosted_tools": false}, {"capability_version": "different"}, {"hosted_verified_capability": 1}, {"hosted_identity": ""}]:
		_expect(not ApiClient.build_request_body([user], schemas.slice(0, 1), profile.merged(change, true), true, 0).get("success"),
			"file reference tool admission requires a ready exact profile: " + str(change))
		_expect(ApiClient.build_request_body([user], [], profile.merged(change, true), true, 0).get("success"), "ordinary Chat requests do not need file analysis authority")
	var list_only := profile.merged({"hosted_isolated_analysis": 1}, true)
	_expect(ApiClient.build_request_body([user], schemas.slice(0, 1), list_only, true, 0).get("success")
		and not ApiClient.build_request_body([user], schemas.slice(1, 2), list_only, true, 0).get("success"),
		"listing is independent; local isolated tools require both strict flags")
	var import_only := schemas.filter(func(schema): return schema["function"]["name"] == Job.IMPORT)
	_expect(not ApiClient.build_request_body([user], import_only, profile.merged({"hosted_project_files": "true"}, true), true, 0).get("success"),
		"isolated artifact import also requires the strict project-files advertisement")

	var client := RequestCapture.new()
	var account := FixtureAccount.new()
	var failures: Array[Dictionary] = []
	client.request_failed.connect(func(_id: int, error: Dictionary): failures.append(error))
	var local_receipt := user.merged({"file_references": [{"name": "local-only", "bytes": 1}]}, true)
	client.send_chat_completion([local_receipt], schemas, profile)
	client.send_chat_completion([user], schemas, profile)
	client.account_service = account
	account.principal = "different-account"
	client.send_chat_completion([user], schemas, profile)
	_expect(client.bodies.is_empty() and failures.size() == 3
		and failures[1].get("message") == ApiClient.HOSTED_FILE_ANALYSIS_ERROR,
		"local History receipts and missing or stale transport ownership must fail before dispatch")
	account.principal = profile["hosted_identity"]
	client.send_chat_completion([user], schemas, profile, {"_orca_file_reference_request": true})
	_expect(client.bodies.size() == 1 and client.bodies[0].get("tools") == schemas
		and not client.bodies[0].has("parallel_tool_calls") and not client.bodies[0].has("hosted_file_analysis"),
		"the managed wire carries the opted-in schemas without new private or provider-only fields")
	client.cancel_request()

	var stale_call := {"id": "expired", "type": "function", "function": {"name": Job.NAME, "arguments": "{\"program\":\"OLD_PRIVATE\"}"}}
	var history := [user, {"role": "assistant", "content": "", "tool_calls": [stale_call]},
		{"role": "tool", "tool_call_id": "expired", "content": "OLD_PRIVATE_RESULT"},
		{"role": "user", "content": "Ordinary follow-up."}]
	var prepared := ApiClient.build_request_body(history, [], profile, true, 3)
	_expect(prepared.get("success") and not JSON.stringify(prepared.get("body")).contains("OLD_PRIVATE"),
		"an authenticated new turn cannot replay earlier analysis arguments or results")
	history.remove_at(2)
	_expect(not ApiClient.build_request_body(history, [], profile, true, 2).get("success"),
		"an incomplete historical analysis pair fails closed")

	var denied_messages := [user]
	for name in [Job.NAME, Job.Resources.PREPARE, Job.Resources.DOCUMENTATION]:
		var denied := {"id": name, "type": "function", "function": {"name": name, "arguments": "{}"}}
		var receipt: String = Job.MESSAGES["unavailable"] if name == Job.NAME else Job.Resources.receipt("unavailable")["model_content"]
		denied_messages.append({"role": "assistant", "content": "", "tool_calls": [denied]})
		denied_messages.append({"role": "tool", "tool_call_id": name, "content": receipt})
	denied_messages[1]["tool_calls"].append({"id": "ordinary", "type": "function",
		"function": {"name": "read_file", "arguments": "{}"}})
	denied_messages.insert(3, {"role": "tool", "tool_call_id": "ordinary", "content": "Ordinary result"})
	var legacy := profile.merged({"hosted_file_references": false, "hosted_isolated_analysis": false}, true)
	client.send_chat_completion(denied_messages, [], legacy)
	_expect(client.bodies.size() == 2 and client.bodies.back().get("messages") == denied_messages,
		"an unnegotiated Cloud continuation keeps every matched controller denial without offering the tools")
	client.cancel_request()
	var unexpected := denied_messages.duplicate(true)
	unexpected.back()["content"] = '{"status":"unavailable","excerpt":"PRIVATE_DATA"}'
	client.send_chat_completion(unexpected, [], legacy)
	_expect(client.bodies.size() == 2 and failures.back().get("message") == ApiClient.HOSTED_FILE_ANALYSIS_ERROR,
		"an unnegotiated result cannot smuggle local data alongside a denial")
	client.free()


func _test_managed_evidence() -> void:
	var profile := _managed_analysis_profile()
	var user := {"role": "user", "content": "Summarize the current result."}
	var client := RequestCapture.new()
	var failures: Array[Dictionary] = []
	client.account_service = FixtureAccount.new()
	client.request_failed.connect(func(_id: int, error: Dictionary): failures.append(error))
	var approved := {"_orca_isolated_job_share_guard": func(): return true}
	var lookup := {"id": "docs", "type": "function", "function": {"name": Job.Resources.DOCUMENTATION, "arguments": "{\"topic\":\"struct\"}"}}
	var documentation := [user, {"role": "assistant", "content": "", "tool_calls": [lookup]},
		{"role": "tool", "tool_call_id": "docs", "content": JSON.stringify({"status": "retrieved", "topic": "struct", "excerpt": "Synthetic text."})}]
	client.send_chat_completion(documentation, [], profile)
	_expect(client.bodies.is_empty() and failures.size() == 1 and failures.back().get("message") == Job.MESSAGES["share_stale"],
		"a reviewed documentation result requires the live disclosure guard even when no files were selected")
	client.send_chat_completion(documentation, [], profile, approved)
	_expect(client.bodies.size() == 1 and client.bodies.back().get("messages") == documentation,
		"approved text evidence retains its active matching pair through finalization")
	client.cancel_request()

	var png := "89504e470d0a1a0a0000000d4948445200000002000000020802000000fdd49a7300000019494441547801010e00f1ff007fffd47fffd4007fffd47fffd43fb20949585bdb210000000049454e44ae426082".hex_decode()
	var digest := HashingContext.new()
	digest.start(HashingContext.HASH_SHA256)
	digest.update(png)
	var image := Job.Preview.checked_image(Marshalls.raw_to_base64(png), digest.finish().hex_encode())
	var job_id := "orca_job_" + "1".repeat(32)
	var arguments := JSON.stringify({"action": "share", "job_id": job_id})
	var call := {"id": "share", "type": "function", "function": {"name": Job.INSPECT, "arguments": arguments}}
	var continuation := JSON.stringify({"items": [
		{"type": "reasoning", "id": "reasoning", "summary": [], "encrypted_content": "synthetic opaque continuation"},
		{"type": "function_call", "id": "function", "call_id": "share", "name": Job.INSPECT, "arguments": arguments},
	]})
	var assistant := {"role": "assistant", "content": "", "tool_calls": [call], "reasoning_content": continuation}
	ChatContinuation.bind_message(assistant, profile)
	var result := {"role": "tool", "tool_call_id": "share", "content": JSON.stringify({"job_id": job_id, "status": "shared",
		"image_follows_tool_batch": true, "excerpt": "{\"coverage\":\"partial\",\"data\":\"Synthetic result.\"}"}),
		Job.Preview.FIELD: {"job_id": job_id, "image": image}}
	var preview := [user, assistant, result]
	var original := preview.duplicate(true)
	for change in [{"hosted_file_references": false}, {"hosted_isolated_analysis": "true"}, {"hosted_image_input": false}]:
		client.send_chat_completion(preview, [], profile.merged(change, true), approved)
	client.send_chat_completion(preview, [], profile)
	_expect(client.bodies.size() == 1 and failures.size() == 5, "managed preview requires both negotiated flags, confirmed vision and a live Share guard")
	var manager = ApiClient.AttachmentManager
	var pdf_id := "f".repeat(24)
	var page_call := {"id": "pdf", "type": "function", "function": {"name": manager.NAME,
		"arguments": JSON.stringify({"id": pdf_id, "action": "render", "start_page": 1})}}
	var mixed := preview + [{"role": "assistant", "content": "", "tool_calls": [page_call]},
		{"role": "tool", "tool_call_id": "pdf", "content": "Image follows",
			manager.PAGE_FIELD: {"id": pdf_id, "page": 1, "image": image}}]
	mixed[0] = user.merged({"text_attachments": [{"name": "fixture.pdf", "kind": "pdf", "bytes": 256}]})
	client.send_chat_completion(mixed, [], profile, approved)
	_expect(client.bodies.size() == 1 and failures.size() == 6, "the isolated preview gate must not admit a mixed PDF/image request")

	client.send_chat_completion(preview, [], profile, approved)
	var wire: Array = client.bodies.back().get("messages", [])
	_expect(client.bodies.size() == 2 and wire.size() == 4 and wire[1].get("reasoning_content") == continuation
		and wire[1].get("tool_calls") == [call] and wire[2].get("tool_call_id") == "share"
		and not wire[2].has(Job.Preview.FIELD) and wire[3]["content"][1].get("type") == "image_url",
		"managed Chat keeps the exact active call, result and reasoning before the bounded projected image")
	_expect(preview == original, "dispatch must not modify the canonical evidence or private continuation")
	client.cancel_request()

	var responses := {"provider": "azure", "base_url": "http://127.0.0.1:1/openai/v1",
		"model": "fixture", "api_key": "synthetic", "api_mode": "responses"}
	responses["image_input_override"] = {"enabled": true, "binding": ApiClient.ImageCapability.binding(responses)}
	client.send_chat_completion(preview, [], responses, approved)
	var input: Array = client.bodies.back().get("input", [])
	_expect(client.bodies.size() == 3 and input.size() == 4 and input[2].get("call_id") == "share"
		and input[2].get("type") == "function_call_output" and input[3]["content"][1].get("type") == "input_image"
		and not client.bodies.back().get("store", true), "direct Responses retains its private projection and matching output/image sequence")
	client.cancel_request()
	var managed := profile.merged({"hosted_pdf_attachments": true}, true)
	client.account_service.principal = "changed-account"
	client.send_chat_completion(mixed, [], managed, approved)
	_expect(client.bodies.size() == 3 and failures.size() == 7,
		"a changed account cannot receive mixed attachment evidence")
	client.account_service.principal = profile["hosted_identity"]
	client.send_chat_completion(mixed, [], managed, approved)
	wire = client.bodies.back().get("messages", [])
	_expect(client.bodies.size() == 4 and wire.size() == 7 and wire[-2].get("tool_call_id") == "pdf"
		and wire[-1].content[1].type == "image_url" and not JSON.stringify(wire).contains(manager.PAGE_FIELD),
		"independent managed capabilities permit both requested images after their own matching results")
	client.cancel_request()
	client.free()


func _test_completion_validation() -> void:
	var client = ApiClient.new()
	var valid_call := {"id": "call_1", "type": "function", "function": {"name": "read_file", "arguments": "{}"}}
	_expect(not client._validate_completion("", [], "stop").is_empty(), "empty DONE responses must fail")
	_expect(not client._validate_completion("   \n", [], "stop").is_empty(), "whitespace-only responses must fail")
	_expect(not client._validate_json_response({"choices": [{"message": {"content": ""}, "finish_reason": "stop"}]}).is_empty(), "empty JSON responses must fail")
	_expect(not client._validate_json_response({"choices": [{"message": {"content": " \n\t"}, "finish_reason": "stop"}]}).is_empty(), "whitespace-only JSON responses must fail")
	_expect(not client._validate_json_response({"choices": [], "usage": {"prompt_tokens": 1, "completion_tokens": 1}}).is_empty(), "usage-only JSON responses must fail")
	_expect(not client._validate_json_response({"choices": [{"message": {"content": null, "reasoning_content": "hidden"}, "finish_reason": "stop"}]}).is_empty(), "reasoning-only JSON responses must fail")
	_expect(client._validate_completion("visible", [], "stop").is_empty(), "normal visible content should succeed")
	_expect(client._validate_completion("", [valid_call], "tool_calls").is_empty(), "tool-only responses should succeed")
	_expect(client._validate_json_response({"choices": [{"message": {"content": null, "tool_calls": [valid_call]}, "finish_reason": "tool_calls"}]}).is_empty(), "tool-only JSON responses should succeed")
	_expect(not client._validate_completion("partial", [], "length").is_empty(), "length finishes must fail despite partial content")
	_expect(not client._validate_completion("partial", [], "content_filter").is_empty(), "content-filter finishes must fail despite partial content")
	_expect(not client._validate_json_response({"choices": [{"message": {"content": "partial"}, "finish_reason": "length"}]}).is_empty(), "length-truncated JSON responses must fail")
	_expect(client._validate_completion("visible", [], null).is_empty(), "meaningful content should remain compatible with providers that omit finish reasons")
	_expect(client._validate_completion("visible", [], "end_turn").is_empty(), "meaningful content should remain compatible with provider-specific successful finish reasons")
	_expect(not client._validate_completion("", [valid_call], "stop").is_empty(), "tool calls with a stop finish must fail as contradictory")
	client._configured_provider = "gemini"
	_expect(client._validate_completion("", [valid_call], "stop").is_empty(), "Gemini tool calls should accept the provider's stop finish reason")
	_expect(client._validate_json_response({"choices": [{"message": {"content": null, "tool_calls": [valid_call]}, "finish_reason": "stop"}]}).is_empty(), "Gemini JSON tool calls should accept the provider's stop finish reason")
	_expect(not client._validate_completion("visible", [], "tool_calls").is_empty(), "tool-call finishes without calls must fail as contradictory")
	_expect(not client._json_has_partial_response({"choices": [{"message": {"content": "", "reasoning_content": null, "reasoning_details": []}}]}), "empty optional reasoning fields must not claim partial output")
	client._generation_deadline_ms = Time.get_ticks_msec() - 1
	_expect(client._response_generation_timed_out(), "the total generation deadline should expire independently of stream activity")
	client.free()


func _test_prepared_request_cancellation() -> void:
	var client := RequestCapture.new()
	var prepared: Array[int] = []
	var cancelled: Array[int] = []
	client.request_prepared.connect(func(request_id: int):
		prepared.append(request_id)
		client.cancel_request())
	client.request_cancelled.connect(func(request_id: int): cancelled.append(request_id))
	var config := {"provider": "local_openai", "base_url": "http://127.0.0.1:18473/v1", "model": "fixture"}
	client.send_chat_completion([{"role": "user", "content": "Prepared fixture"}], [], config, {"lifecycle_request_id": 74})
	_expect(prepared == [74] and cancelled == [74] and client.bodies.is_empty() and not client.last_request_may_have_usage(),
		"cancellation at the owned preparation signal must prevent transport and usage")
	client.free()


func _test_terminal_signal_ownership() -> void:
	var client = ApiClient.new()
	var signals := {"completed": 0, "failed": 0, "cancelled": 0}
	var ids := PackedInt32Array()
	client.request_completed.connect(func(request_id: int, _response: Dictionary): signals["completed"] += 1; ids.append(request_id))
	client.request_failed.connect(func(request_id: int, _error: Dictionary): signals["failed"] += 1; ids.append(request_id))
	client.request_cancelled.connect(func(request_id: int): signals["cancelled"] += 1; ids.append(request_id))
	client._is_requesting = true
	client._request_serial = 7
	client._lifecycle_request_id = 70
	client._generation_deadline_ms = Time.get_ticks_msec() + 100
	client._response_generation_timeout_ms = 100
	client.cancel_request()
	client._fail_request(7, "stale", "connection", false)
	client._assistant_content = "stale completion"
	client._finish_reason = "stop"
	client._complete_stream(7)
	_expect(signals["cancelled"] == 1 and signals["failed"] == 0, "cancellation should own the request serial and suppress stale terminal failures")
	_expect(ids == PackedInt32Array([70]), "cancellation should carry the code-owned lifecycle request ID")
	_expect(signals["completed"] == 0, "cancellation should suppress stale completion callbacks")
	_expect(client._generation_deadline_ms == 0 and client._response_generation_timeout_ms == ApiClient.RESPONSE_GENERATION_TIMEOUT_MS, "cancellation should clear request-scoped generation deadline state")
	_expect(not client._finish_request(8), "an already terminated request must not be claimed again")
	client._is_requesting = true
	client._cancel_requested = false
	client._request_serial = 9
	client._lifecycle_request_id = 90
	client._assistant_content = "complete"
	client._finish_reason = "stop"
	client._complete_stream(9)
	client._complete_stream(9)
	client._fail_request(9, "late", "connection", false)
	_expect(signals["completed"] == 1 and signals["failed"] == 0, "completion should emit exactly once and suppress duplicate or late terminal signals")
	client._is_requesting = true
	client._request_serial = 10
	client._lifecycle_request_id = 100
	client._fail_request(10, "failed", "connection", false)
	client._fail_request(10, "duplicate", "connection", false)
	client._complete_stream(10)
	_expect(signals["failed"] == 1 and signals["completed"] == 1, "failure should emit exactly once and suppress duplicate or late completion signals")
	client.free()


func _test_provider_error_formatting() -> void:
	var client = ApiClient.new()
	_expect(client._format_http_error(400, '{"error":{"message":"model does not support chat"}}').contains("does not support chat"), "nested provider chat errors should become plain guidance")
	_expect(client._format_http_error(400, '{"error":"This model is an embedding model"}').contains("does not support chat"), "string embedding errors should become plain guidance")
	var bounded := client._format_http_error(500, '{"message":"%s"}' % "x".repeat(ApiClient.MAX_PROVIDER_ERROR_CHARS + 100))
	_expect(bounded.length() <= ApiClient.MAX_PROVIDER_ERROR_CHARS + 32, "provider error messages should be bounded")
	_expect(client._format_http_error(500, "<html>failure</html>") == "Provider returned HTTP 500.", "HTML error bodies should not be shown to users")
	client._configured_provider = "lmstudio"
	client._configured_request_model = "embedding-model"
	_expect(client._local_model_mismatch_error("llama-chat").contains("served model"), "local provider model substitution should produce a clear error")
	client.free()


func _test_required_auth_configuration() -> void:
	var client = ApiClient.new()
	var observed := {"failure": {}}
	client.request_failed.connect(func(request_id: int, error: Dictionary): observed.merge({"request_id": request_id, "failure": error}, true))
	client.send_chat_completion([{"role": "user", "content": "test"}], [], {
		"provider": "custom",
		"base_url": "http://127.0.0.1:1/v1",
		"api_key": "",
		"model": "fixture"
	}, {ApiClient.LIFECYCLE_REQUEST_ID_OPTION: 41})
	_expect(observed["failure"].get("category") == "configuration", "authenticated OpenAI-compatible profiles should still reject an empty API key before transport")
	_expect(observed.get("request_id") == 41, "synchronous configuration failures should retain the incoming lifecycle request ID")
	observed["failure"] = {}
	client.send_chat_completion([{"role": "user", "content": "test"}], [], {
		"provider": "custom",
		"base_url": "http://127.0.0.1:1/v1",
		"api_key": "   ",
		"model": "fixture"
	}, {ApiClient.LIFECYCLE_REQUEST_ID_OPTION: 42})
	_expect(observed["failure"].get("category") == "configuration", "whitespace credentials should not bypass required authentication")
	for unsafe_config in [
		{"provider": "ollama", "base_url": "http://192.168.1.20:11434/v1", "api_key": "", "model": "fixture"},
		{"provider": "custom", "base_url": "https://models.example.com/v1", "api_key": "secret", "model": "fixture"},
		{"provider": "ollama", "base_url": "http://127.0.0.1:11434/v1/chat/completions", "api_key": "", "model": "fixture"}
	]:
		observed["failure"] = {}
		client.send_chat_completion([{"role": "user", "content": "test"}], [], unsafe_config)
		_expect(observed["failure"].get("category") == "configuration" and not client.is_requesting(), "unsafe or unconfirmed endpoint should fail before transport: " + str(unsafe_config.get("base_url")))
	client.free()


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
