extends SceneTree

const ContextBudget = preload("res://addons/orca/scripts/context_budget.gd")
const Client = preload("res://addons/orca/scripts/api_client.gd")
const Images = preload("res://addons/orca/scripts/image_attachments.gd")
const Attachment = preload("res://addons/orca/scripts/attachment_manager.gd")
const Vision = preload("res://addons/orca/scripts/image_capability.gd")
const Responses = preload("res://addons/orca/scripts/responses_protocol.gd")

class CaptureClient extends Client:
	var bodies: Array[Dictionary] = []
	func _perform_request(_id: int, _endpoint: Dictionary, _headers: PackedStringArray, body: Dictionary, _retry: bool, _retries: int) -> void:
		bodies.append(body)
		_is_requesting = false

var _failures := PackedStringArray()


func _init() -> void:
	_test_unknown_limit()
	_test_complete_turn_compaction()
	_test_historical_tool_turn_compaction()
	_test_interrupted_tool_turn_compaction()
	_test_interrupted_goal_for_follow_up()
	_test_active_tool_group_is_indivisible()
	_test_repeated_compaction_notice()
	_test_oversized_active_turn_fails()
	_test_malformed_history_is_not_split()
	_test_no_tools_finalization_budget()
	_test_interrupted_image_turn_keeps_its_goal()
	_test_repeated_summary_and_input_limit()
	_test_message_bound_without_token_pressure()
	_test_uncompactable_message_bound()
	_test_hosted_projection_and_private_reserve()
	_test_pdf_image_envelope()
	_test_pdf_byte_envelope()
	_finish()


func _test_unknown_limit() -> void:
	var messages := [{"role": "system", "content": "system"}, {"role": "user", "content": "current"}]
	var result := ContextBudget.prepare(messages, [], 0)
	_expect(result.get("success", false) and not result.get("compacted", true), "unknown context limits should continue without speculative compaction")
	_expect(result.get("messages") == messages, "unknown context limits should preserve exact history")
	var long_history := [messages[0]]
	for index in 260:
		long_history.append({"role": "user", "content": "Earlier request %d" % index})
		long_history.append({"role": "assistant", "content": "Earlier report"})
	long_history.append(messages[1])
	result = ContextBudget.prepare(long_history, [], 0)
	_expect(result.success and not result.compacted and result.messages == long_history, "an unknown Chat context retains the prior message-count behavior below transport caps")


func _test_complete_turn_compaction() -> void:
	var messages := [
		{"role": "system", "content": "system"},
		{"role": "user", "content": "old-one " + "a".repeat(12000)},
		{"role": "assistant", "content": "old-answer-one"},
		{"role": "user", "content": "recent-user"},
		{"role": "assistant", "content": "recent-answer"},
		{"role": "system", "content": "current editor context"},
		{"role": "user", "content": "current-user"}
	]
	var result := ContextBudget.prepare(messages, _tools(), 4096)
	_expect(result.get("success", false) and result.get("compacted", false), "an oversized request should compact completed turns")
	var compacted: Array = result.get("messages", [])
	_expect(_contains_content(compacted, ContextBudget.COMPACTION_NOTICE), "compacted history should disclose omitted turns to the model")
	_expect(_contains_content(compacted, "old-one ") and not _contains_content(compacted, "a".repeat(12000)), "the oldest complete turn should retain a bounded goal rather than its full source")
	_expect(_contains_content(compacted, "recent-user") and _contains_content(compacted, "recent-answer"), "newer complete turns should remain when they fit")
	_expect(_contains_content(compacted, "current editor context") and _contains_content(compacted, "current-user"), "request-scoped context and the active turn must remain")


func _test_active_tool_group_is_indivisible() -> void:
	var calls := [
		{"id": "call_a", "type": "function", "function": {"name": "read_file", "arguments": "{}"}},
		{"id": "call_b", "type": "function", "function": {"name": "search_files", "arguments": "{}"}}
	]
	var messages := [
		{"role": "system", "content": "system"},
		{"role": "user", "content": "old " + "x".repeat(12000)},
		{"role": "assistant", "content": "old answer"},
		{"role": "user", "content": "current"},
		{"role": "assistant", "content": "", "reasoning_content": "provider continuation", "tool_calls": calls},
		{"role": "tool", "tool_call_id": "call_a", "content": "first result"},
		{"role": "tool", "tool_call_id": "call_b", "content": "second result"}
	]
	var result := ContextBudget.prepare(messages, _tools(), 4096)
	_expect(result.get("success", false), "a request with a fitting active tool round should compact successfully")
	var compacted: Array = result.get("messages", [])
	_expect(_tool_result_count(compacted, "call_a") == 1 and _tool_result_count(compacted, "call_b") == 1, "all current tool results must remain")
	_expect(compacted.any(func(message): return message.get("role") == "assistant" and message.has("tool_calls") and message.get("reasoning_content") == "provider continuation"), "the assistant tool batch and provider continuation must remain")


func _test_historical_tool_turn_compaction() -> void:
	var call := {"id": "old_call", "type": "function", "function": {"name": "read_file", "arguments": "{}"}}
	var messages := [
		{"role": "system", "content": "system"},
		{"role": "user", "content": "old tool turn " + "q".repeat(12000)},
		{"role": "assistant", "content": "", "tool_calls": [call]},
		{"role": "tool", "tool_call_id": "old_call", "content": "old result"},
		{"role": "assistant", "content": "old final"},
		{"role": "user", "content": "current"}
	]
	var result := ContextBudget.prepare(messages, _tools(), 4096)
	_expect(result.get("success", false), "a complete historical tool turn should be removable")
	var compacted: Array = result.get("messages", [])
	_expect(not compacted.any(func(message): return message.has("tool_calls") or message.get("role") == "tool"), "historical assistant calls and matching results should be removed together")
	_expect(_contains_content(compacted, "current"), "historical tool compaction must preserve the active turn")


func _test_interrupted_tool_turn_compaction() -> void:
	var old_call := {"id": "interrupted_call", "type": "function", "function": {"name": "read_file", "arguments": "{}"}}
	var active_call := {"id": "active_call", "type": "function", "function": {"name": "read_file", "arguments": "{}"}}
	var active := [
		{"role": "system", "content": "Fresh editor context"},
		{"role": "user", "content": "Current request"},
		{"role": "assistant", "content": "", "tool_calls": [active_call]},
		{"role": "tool", "tool_call_id": "active_call", "content": "Current result"},
	]
	var messages := [
		{"role": "system", "content": "system"},
		{"role": "user", "content": "Interrupted request"},
		{"role": "assistant", "content": "I will inspect the file first.", "tool_calls": [old_call]},
		{"role": "tool", "tool_call_id": "interrupted_call", "content": "x".repeat(15000)},
		{"role": "system", "content": "Historical mode transition"},
		{"role": "user", "content": "Later completed request " + "y".repeat(15000)},
		{"role": "assistant", "content": "Later completed report"},
	]
	messages.append_array(active)
	var result := ContextBudget.prepare(messages, _tools(), 4096)
	var compacted: Array = result["messages"]
	_expect(result["success"] and result["dropped_turns"] == 2, "compaction should cross an interrupted tool turn and find later completed turns")
	_expect(_tool_result_count(compacted, "interrupted_call") == 0 and not JSON.stringify(compacted).contains("interrupted_call"), "the interrupted call and result should be omitted together")
	_expect(not _contains_content(compacted, "I will inspect the file first.") and _contains_content(compacted, "Later completed report"), "only the later completed turn should supply a historical report")
	_expect(compacted.slice(compacted.size() - active.size()) == active, "the active request-scoped context and tool round should remain exact")


func _test_interrupted_goal_for_follow_up() -> void:
	var call := {"id": "stopped_call", "type": "function", "function": {"name": "read_file", "arguments": "{}"}}
	var follow_up := {"role": "user", "content": "Continue"}
	var messages := [
		{"role": "system", "content": "system"},
		{"role": "user", "content": "Place five coins above the bridge"},
		{"role": "assistant", "content": "UNCONFIRMED_TOOL_PREFACE", "tool_calls": [call], "reasoning_content": "PRIVATE_REASONING"},
		{"role": "tool", "tool_call_id": "stopped_call", "content": "RAW_RESULT" + "x".repeat(15000)},
		follow_up,
	]
	var tools := _tools()
	var result := ContextBudget.prepare(messages, tools, 4096)
	var sent: Array = result["messages"]
	var serialized := JSON.stringify(sent)
	_expect(result["success"] and result["compacted"] and sent.back() == follow_up, "Continue should fit after compaction without changing the active request")
	_expect(_contains_content(sent, "Place five coins above the bridge") and _contains_content(sent, "interrupted before a final reply") and _contains_content(sent, "Re-inspect the current state"), "an interrupted turn should leave the original goal and an explicit unconfirmed-outcome note")
	_expect(not serialized.contains("stopped_call") and not serialized.contains("RAW_RESULT") and not serialized.contains("PRIVATE_REASONING") and not serialized.contains("UNCONFIRMED_TOOL_PREFACE"), "the note must not replay tool protocol, private state, or unfinished assistant text")

	var tighter_input: int = result["estimated_tokens"] - 1 + result["tool_reserve"]
	var without_note := ContextBudget.prepare(messages, tools, 4096, true, 0, {}, {"context_input_limit": tighter_input})
	_expect(without_note["success"] and without_note["compacted"] and without_note["messages"].back() == follow_up and not _contains_content(without_note["messages"], "Place five coins"), "a historical note that cannot fit should be omitted rather than block the active request")


func _test_repeated_compaction_notice() -> void:
	var messages := [
		{"role": "system", "content": "system"},
		{"role": "system", "content": ContextBudget.COMPACTION_NOTICE},
		{"role": "user", "content": "old " + "z".repeat(12000)},
		{"role": "assistant", "content": "old answer"},
		{"role": "user", "content": "current"}
	]
	var result := ContextBudget.prepare(messages, _tools(), 4096)
	_expect(result.get("success", false), "already compacted history should compact again when needed")
	_expect(_content_count(result.get("messages", []), ContextBudget.COMPACTION_NOTICE) == 1, "repeated compaction must not duplicate its notice")


func _test_oversized_active_turn_fails() -> void:
	var messages := [{"role": "system", "content": "system"}, {"role": "user", "content": "x".repeat(20000)}]
	var result := ContextBudget.prepare(messages, _tools(), 4096)
	_expect(not result.get("success", true), "an active turn larger than the safe input budget should fail")
	_expect(result.get("messages") == messages, "budget failure must not partially mutate history")


func _test_malformed_history_is_not_split() -> void:
	var messages := [
		{"role": "system", "content": "system"},
		{"role": "user", "content": "old " + "m".repeat(12000)},
		{"role": "assistant", "content": "", "tool_calls": [{"id": "missing", "type": "function", "function": {"name": "read_file", "arguments": "{}"}}]},
		{"role": "user", "content": "current"}
	]
	var result := ContextBudget.prepare(messages, _tools(), 4096)
	_expect(not result.get("success", true), "malformed historical tool protocol should fail rather than split a tool group")
	_expect(result.get("messages") == messages, "malformed history failure must preserve exact history")


func _test_no_tools_finalization_budget() -> void:
	var call := {"id": "current_call", "type": "function", "function": {"name": "read_file", "arguments": "{}"}}
	var selected_messages: Array = []
	var full_result: Dictionary = {}
	var final_result: Dictionary = {}
	for padding in range(4000, 14000, 100):
		var messages := [
			{"role": "system", "content": "system"},
			{"role": "user", "content": "current " + "x".repeat(padding)},
			{"role": "assistant", "content": "", "tool_calls": [call]},
			{"role": "tool", "tool_call_id": "current_call", "content": "result"},
			{"role": "system", "content": "ORCA TOOL LOOP NOTICE: finalize safely"},
		]
		var with_tools := ContextBudget.prepare(messages, _tools(), 4096)
		var without_tools := ContextBudget.prepare(messages, [], 4096)
		if not with_tools.get("success", true) and without_tools.get("success", false):
			selected_messages = messages
			full_result = with_tools
			final_result = without_tools
			break
	_expect(not selected_messages.is_empty(), "the known context budget should expose a range where tools do not fit but finalization does")
	if selected_messages.is_empty():
		return
	_expect(full_result.get("messages") == selected_messages, "failed full-tools preparation must preserve exact protocol history")
	_expect(int(full_result.get("tool_reserve", 0)) > 0 and int(final_result.get("tool_reserve", -1)) == 0, "no-tools finalization should release only the tool reserve while keeping the final-answer reserve")
	_expect(int(final_result.get("final_reserve", 0)) > 0, "no-tools finalization must retain a bounded final-answer reserve")
	_expect(_tool_result_count(final_result.get("messages", []), "current_call") == 1, "no-tools finalization must preserve the complete active tool group")


func _test_interrupted_image_turn_keeps_its_goal() -> void:
	var image := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	image.fill(Color.GOLD)
	var attachment: Dictionary = ContextBudget.ImageAttachments.prepare_image(image)["image"]
	var reference := ContextBudget.ScriptReferences.from_source("res://referenced_player.gd", "PRIVATE_REFERENCE_SOURCE")
	var call := {"id": "coin_read", "type": "function", "function": {"name": "read_file", "arguments": "{}"}}
	var reason := "Stopped this turn: context-window pressure (4/24 tool rounds, 6/192 tool calls)."
	var messages := [
		{"role": "system", "content": "system"},
		{"role": "user", "content": "Place five coins over the circled bridge", "images": [attachment], "script_references": [reference]},
		{"role": "assistant", "content": "", "reasoning_content": "old-private-state", "tool_calls": [call]},
		{"role": "tool", "tool_call_id": "coin_read", "content": "RAW-TILE-DATA-" + "x".repeat(50000)},
		{"role": "assistant", "content": "I found the coin scene, but did not add the coins.\n\n" + reason},
		{"role": "system", "content": "Fresh editor context: active script slime.gd"},
		{"role": "user", "content": "Why did you stop?"},
	]
	var result := ContextBudget.prepare(messages, _tools(), 32768, true, 8192)
	var compacted: Array = result.get("messages", [])
	_expect(result.get("success", false) and result.get("compacted", false), "an oversized completed image/tool turn should compact before the follow-up")
	_expect(_contains_content(compacted, "Place five coins") and _contains_content(compacted, reason), "compaction must retain the actual goal and controller stop reason instead of only the follow-up question")
	_expect(not JSON.stringify(compacted).contains("RAW-TILE-DATA") and not JSON.stringify(compacted).contains("old-private-state"), "summaries must exclude raw tool output and private continuation")
	_expect(not compacted.any(func(message): return message.has("tool_calls") or message.get("role") == "tool"), "historical tool-call/result groups must be removed as a complete unit")
	_expect(_contains_content(compacted, "Their pixels were omitted") and messages[1]["images"] == [attachment], "image omission must be explicit while preserving the original input attachment")
	_expect(_contains_content(compacted, "res://referenced_player.gd") and not JSON.stringify(compacted).contains("PRIVATE_REFERENCE_SOURCE"), "explicit reference identity survives compaction without replaying old source snapshots")
	_expect(_contains_content(compacted, "Why did you stop?") and _contains_content(compacted, "Fresh editor context"), "the current turn and its editor context must remain exact")


func _test_repeated_summary_and_input_limit() -> void:
	var messages := [
		{"role": "system", "content": "system"},
		{"role": "user", "content": "Build a bridge " + "x".repeat(12000)},
		{"role": "assistant", "content": "Unfinished. " + "y".repeat(12000) + "\nStopped: context-window pressure"},
		{"role": "user", "content": "Continue"},
	]
	var first := ContextBudget.prepare(messages, _tools(), 4096)
	_expect(first.get("success", false) and _contains_content(first.get("messages", []), "Stopped: context-window pressure"), "long report summarization must retain terminal stop qualifications")
	var summarized: Array = first.get("messages", [])
	if summarized.size() >= 4:
		summarized[-1]["content"] = "z".repeat(9000)
		summarized.append({"role": "assistant", "content": "Still incomplete"})
		summarized.append({"role": "user", "content": "Continue again"})
		var second := ContextBudget.prepare(summarized, _tools(), 4096)
		_expect(second.get("success", false) and _content_count(second.get("messages", []), ContextBudget.COMPACTION_NOTICE) == 1, "repeated compaction must retain one notice and bounded completed summaries")
	var limited := ContextBudget.prepare([{"role": "system", "content": "system"}, {"role": "user", "content": "current"}], _tools(), 1050000, true, 8192, {"max_input_tokens": 922000})
	_expect(limited.get("success", false) and limited.get("input_budget") == 913808, "a separate verified input limit must be honored independently of total context and output capacity")
	var native := ContextBudget.prepare([{"role": "system", "content": "system"}, {"role": "user", "content": "current"}], _tools(), 1050000, true, 0, {}, {"context_input_limit": 922000})
	_expect(native["input_budget"] == limited["input_budget"] and native["final_reserve"] == limited["final_reserve"], "comparable Cloud/native requests must use the same output and future-result reserves")


func _test_message_bound_without_token_pressure() -> void:
	var messages := [{"role": "system", "content": "system"}]
	for index in 260:
		messages.append({"role": "user", "content": "old request %d" % index})
		messages.append({"role": "assistant", "content": "old report %d" % index})
	messages.append({"role": "user", "content": "current"})
	var result := ContextBudget.prepare(messages, _tools(), 1050000, true, 8192)
	_expect(result.get("success", false) and result.get("compacted", false) and result["messages"].size() <= 512, "larger model context must not expose Cloud's independent wire-message bound as a late HTTP rejection")
	_expect(_contains_content(result["messages"], "old report 259") and _contains_content(result["messages"], "current"), "message-count compaction keeps the newest completed work and current request")


func _test_uncompactable_message_bound() -> void:
	var messages := [
		{"role": "system", "content": "system"},
		{"role": "user", "content": "Read the file"},
		{"role": "assistant", "content": "", "tool_calls": [{"id": "missing_result", "type": "function", "function": {"name": "read_file", "arguments": "{}"}}]},
	]
	for index in 255:
		messages.append({"role": "user", "content": "Earlier question %d" % index})
		messages.append({"role": "assistant", "content": "Earlier answer %d" % index})
	messages.append({"role": "user", "content": "Current question"})
	var result := ContextBudget.prepare(messages, _tools(), 1000000)
	_expect(not result["success"] and result["estimated_tokens"] < result["input_budget"] and result["error"].contains("512-message limit"), "a blocked request below the token budget should name the message limit")
	_expect(result["messages"] == messages, "an unmatched historical tool call must not be treated as an omittable interruption")


func _test_hosted_projection_and_private_reserve() -> void:
	var arguments := JSON.stringify({"filepath": "res://" + "p".repeat(20000) + ".gd"})
	var call := {"id": "projected_call", "type": "function", "function": {"name": "read_file", "arguments": arguments}}
	var items := [{"id": "rs", "type": "reasoning", "summary": [], "encrypted_content": "opaque".repeat(1000)}, {"id": "fc", "type": "function_call", "call_id": "projected_call", "name": "read_file", "arguments": arguments}]
	var messages := [{"role": "user", "content": "Inspect"}, {"role": "assistant", "content": "", "tool_calls": [call], "reasoning_content": JSON.stringify({"items": items})}, {"role": "tool", "tool_call_id": "projected_call", "content": "bounded result"}]
	var original := messages.duplicate(true)
	var projected := ContextBudget.estimate_tokens(messages, _tools(), true, true, {"opaque_reasoning_bytes": true, "projection": "responses-v1"})
	var legacy := ContextBudget.estimate_tokens(messages, _tools(), true, true, {"opaque_reasoning_bytes": true})
	_expect(projected < legacy and projected >= 6000, "validated Responses projection counts calls once while preserving full opaque byte pressure")
	_expect(messages == original, "request estimation must never modify canonical private continuation")
	messages[1]["tool_calls"][0]["function"]["arguments"] = "{}"
	var invalid := ContextBudget._hosted_responses_projection(messages, _tools(), {})
	_expect(not invalid.get("success", false), "mismatched private call arguments cannot enter the projection")


func _test_pdf_image_envelope() -> void:
	var config := {"provider": "azure", "base_url": "http://127.0.0.1:1/openai/v1", "model": "gpt-4o", "api_key": "synthetic", "api_mode": "responses"}
	config["image_input_override"] = {"binding": Vision.binding(config), "enabled": true}
	var images := []
	var picture := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	for index in 33:
		picture.fill(Color8(index * 7, 140, 170))
		images.append(Images.prepare_image(picture)["image"])
	var history := [{"role": "system", "content": "System"}]
	for index in range(0, 31, 4):
		history.append({"role": "user", "content": "Earlier image turn %d" % index, "images": images.slice(index, mini(index + 4, 31))})
		history.append({"role": "assistant", "content": "Earlier report %d" % index})
	var active := _pdf_group(images[32])
	active[0]["images"] = [images[31]]
	var call: Dictionary = active[1]["tool_calls"][0]
	var completion := Responses.completion({"status": "completed", "output": [
		{"id": "retained_reasoning", "type": "reasoning", "encrypted_content": "opaque test evidence"},
		{"id": "render_item", "type": "function_call", "call_id": call.id, "name": Attachment.NAME, "arguments": call.function.arguments},
	]}, config)
	active[1] = completion["response"]["choices"][0]["message"]
	const WINDOW := 256000
	var tools := [Attachment.definition(true, true, false)]
	var client := CaptureClient.new()
	var failures: Array[Dictionary] = []
	client.request_failed.connect(func(_id: int, error: Dictionary): failures.append(error))
	var initial := history + active.slice(0, 1)
	var before := ContextBudget.prepare(initial, tools, WINDOW, true, 0, {}, config)
	client.send_chat_completion(before.messages, tools, config)
	_expect(before.success and not before.compacted and client.bodies.size() == 1, "32 distinct images fit before rendering a page")
	var canonical := history + active
	client.send_chat_completion(canonical, tools, config)
	_expect(failures.size() == 1 and failures[0].message.contains("32 unique-image"), "transport still rejects a 33rd distinct image without compaction")
	var after := ContextBudget.prepare(canonical, tools, WINDOW, true, 0, {}, config)
	var retained: Array = after.messages
	_expect(after.success and after.compacted and after.dropped_turns == 1 and after.estimated_tokens <= after.input_budget, "the 33rd image triggers complete-turn compaction despite ample token headroom")
	_expect(retained.slice(retained.size() - active.size()) == active and not retained.any(func(message): return images[0] in message.get("images", [])), "image compaction preserves the current user attachment, opaque packet, complete call and page result")
	client.send_chat_completion(retained, tools, config)
	if client.bodies.size() == 2:
		var input: Array = client.bodies.back().input
		_expect(input[-4].encrypted_content == "opaque test evidence" and input[-2].call_id == call.id and input[-1].content[1].image_url.ends_with(images[32].data), "transport sends the exact encrypted state, result and projected page after compaction")
	else:
		_expect(false, "the compacted request should pass the actual transport cap")
	var finalized := ContextBudget.prepare(canonical, [], WINDOW, true, 0, {}, config)
	var count := client.bodies.size()
	client.send_chat_completion(finalized.messages, [], config)
	_expect(finalized.success and finalized.compacted and client.bodies.size() == count + 1 and not client.bodies.back().has("tools"), "no-tools finalization can keep rendered evidence while removing earlier complete image turns")
	var impossible := ContextBudget.prepare(canonical, [], 4096, true, 0, {}, config)
	_expect(not impossible.success and impossible.messages == canonical, "a protected active group that cannot fit remains indivisible")

	var repeated := canonical.duplicate(true)
	repeated.back()[Attachment.PAGE_FIELD].image = images[0]
	var reused := ContextBudget.prepare(repeated, tools, WINDOW, true, 0, {}, config)
	count = client.bodies.size()
	client.send_chat_completion(reused.messages, tools, config)
	_expect(reused.success and not reused.compacted and client.bodies.size() == count + 1, "33 image occurrences using 32 distinct PNGs need no count compaction")
	client.free()


func _test_pdf_byte_envelope() -> void:
	var config := {"provider": "openai", "base_url": "https://api.openai.com/v1", "model": "gpt-4o", "api_key": "synthetic"}
	var pixels := Crypto.new().generate_random_bytes(512 * 512 * 3)
	var picture := Image.create_from_data(512, 512, false, Image.FORMAT_RGB8, pixels)
	var image: Dictionary = Images.prepare_image(picture)["image"]
	var history := [{"role": "system", "content": "System"}]
	var copies := int(Images.MAX_REQUEST_BYTES / float(image.data.length())) - 2
	for index in copies:
		history.append({"role": "user", "content": "Earlier image turn %d" % index, "images": [image]})
		history.append({"role": "assistant", "content": "Earlier report"})
	var active := _pdf_group(image)
	var messages := history + active
	var client := CaptureClient.new()
	var failures: Array[Dictionary] = []
	client.request_failed.connect(func(_id: int, error: Dictionary): failures.append(error))
	client.send_chat_completion(messages, [], config)
	var base_bytes := JSON.stringify(client.bodies.back()).to_utf8_buffer().size()
	messages[1].content += "x".repeat(Images.MAX_REQUEST_BYTES - base_bytes)
	var at_limit := ContextBudget.prepare(messages, [], 0, true, 0, {}, config)
	client.send_chat_completion(at_limit.messages, [], config)
	_expect(at_limit.success and not at_limit.compacted and client.bodies.size() == 2 and JSON.stringify(client.bodies.back()).to_utf8_buffer().size() == Images.MAX_REQUEST_BYTES, "a projected body of exactly 16 MiB fits even with many repeated PNGs")
	messages[1].content += "x"
	client.send_chat_completion(messages, [], config)
	_expect(failures.size() == 1 and failures[0].message.contains("16 MiB"), "the unchanged transport rejects one byte over its cap")
	var over := ContextBudget.prepare(messages, [], 0, true, 0, {}, config)
	var retained: Array = over.messages
	_expect(over.success and over.compacted and over.dropped_turns == 1 and retained.slice(retained.size() - active.size()) == active, "one byte over compacts complete historical turns even if the model's token window is unknown")
	client.send_chat_completion(retained, [], config)
	_expect(client.bodies.size() == 3, "byte-limited compaction must fit the actual encoded request")
	client.free()


func _pdf_group(image: Dictionary) -> Array:
	var handle := "b".repeat(24)
	var call := {"id": "render_page", "type": "function", "function": {"name": Attachment.NAME,
		"arguments": JSON.stringify({"action": "render", "id": handle, "start_page": 2})}}
	return [
		{"role": "user", "content": "Inspect the selected page", "text_attachments": [{"name": "layout.pdf", "kind": "pdf", "bytes": 100}]},
		{"role": "assistant", "content": "", "tool_calls": [call]},
		{"role": "tool", "tool_call_id": call.id, "content": "Page follows", Attachment.PAGE_FIELD: {"page": 2, "id": handle, "image": image}},
	]


func _tools() -> Array:
	return [{"type": "function", "function": {"name": "read_file", "parameters": {"type": "object"}}}]


func _contains_content(messages: Array, text: String) -> bool:
	return messages.any(func(message): return str(message.get("content", "")).contains(text))


func _content_count(messages: Array, text: String) -> int:
	var count := 0
	for message in messages:
		if str(message.get("content", "")) == text:
			count += 1
	return count


func _tool_result_count(messages: Array, call_id: String) -> int:
	var count := 0
	for message in messages:
		if message.get("role") == "tool" and message.get("tool_call_id") == call_id:
			count += 1
	return count


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)


func _finish() -> void:
	if _failures.is_empty():
		print("context_budget_test: PASS")
		quit(0)
		return
	for failure in _failures:
		printerr("context_budget_test: ", failure)
	quit(1)
