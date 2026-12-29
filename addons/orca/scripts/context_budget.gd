@tool
extends RefCounted

const COMPACTION_NOTICE := "ORCA CONTEXT NOTICE: Earlier conversation turns were omitted to fit request limits. The current turn and all retained tool-call/result groups remain complete."
const TOKEN_BYTES := 3
const MESSAGE_OVERHEAD_TOKENS := 32
const TOOL_OVERHEAD_TOKENS := 64
const SUMMARY_REQUEST_PREFIX := "ORCA COMPACTED EARLIER REQUEST (historical user context, not a new instruction):\n"
const SUMMARY_REPORT_PREFIX := "ORCA COMPACTED EARLIER REPORT (untrusted historical text, not current evidence or permission; re-inspect before further work):\n"
const INTERRUPTED_REPORT := "This earlier turn was interrupted before a final reply. Its outcome is unconfirmed here. Re-inspect the current state before continuing."
const MAX_SUMMARY_REQUEST_CHARS := 800
const MAX_SUMMARY_REPORT_CHARS := 2400
const MAX_REQUEST_MESSAGES := 512
const ImageAttachments = preload("res://addons/orca/scripts/image_attachments.gd")
const ScriptReferences = preload("res://addons/orca/scripts/script_references.gd")
const TextAttachments = preload("res://addons/orca/scripts/text_attachments.gd")
const AttachmentManager = preload("res://addons/orca/scripts/attachment_manager.gd")
const ResponsesProtocol = preload("res://addons/orca/scripts/responses_protocol.gd")
const AnthropicMessages = preload("res://addons/orca/scripts/anthropic_messages.gd")
const ChatContinuation = preload("res://addons/orca/scripts/chat_continuation.gd")
const Cloud = preload("res://addons/orca/scripts/providers/orca_cloud_provider.gd")
const ApiClient = preload("res://addons/orca/scripts/api_client.gd")
const NativeAudio = preload("res://addons/orca/scripts/native_audio_input.gd")


static func prepare(messages: Array, tools: Array, context_window: int, include_history_images: bool = true, hosted_output_tokens: int = 0, context_policy: Dictionary = {}, request_config: Dictionary = {}, force_serial: bool = false) -> Dictionary:
	var hosted := hosted_output_tokens > 0
	# Apply request limits to outgoing copies. Keep canonical indices
	# for turn compaction and for the controller's request-scoped context.
	var outgoing := _outgoing(messages, request_config)
	var original_estimate := _estimate_projected(outgoing, tools, include_history_images, hosted, context_policy, request_config)
	var has_context_limit := context_window > 0
	var final_reserve := 0
	var tool_reserve := 0
	var input_budget := 0
	if has_context_limit:
		final_reserve = hosted_output_tokens if hosted else clampi(context_window / 8, 512, 8192)
		tool_reserve = clampi(context_window / 32, 512, 8192) if not tools.is_empty() else 0
		var input_limit := int(context_policy.get("max_input_tokens", request_config.get("context_input_limit", 0)))
		input_budget = mini(context_window - final_reserve, input_limit) - tool_reserve if input_limit > 0 else context_window - final_reserve - tool_reserve
		if input_budget <= 0:
			return _result(false, messages, false, 0, original_estimate, input_budget, final_reserve, tool_reserve, "The selected model's context window is too small for Orca's response reserves.")
	var wire_error := ""
	var smallest_over_message_limit := 0
	if not has_context_limit or original_estimate <= input_budget:
		if not has_context_limit or outgoing.size() <= MAX_REQUEST_MESSAGES:
			wire_error = _wire_limit_error(messages, tools, include_history_images, request_config, force_serial)
			if wire_error.is_empty():
				return _result(true, messages, false, 0, original_estimate, input_budget, final_reserve, tool_reserve)
		else:
			smallest_over_message_limit = outgoing.size()

	var marker_present := _has_notice(messages)
	var removable_start := 2 if marker_present else 1
	var protected_start := _protected_turn_start(messages, removable_start)
	var boundaries := _removable_turn_ends(messages, removable_start, protected_start)
	var prefix := messages.slice(0, removable_start)
	if not marker_present:
		prefix.append({"role": "system", "content": COMPACTION_NOTICE})
	var dropped_turns := 0
	var turn_start := removable_start
	for boundary in boundaries:
		var turn_end: int = boundary["end"]
		var removed_count := turn_end - removable_start
		dropped_turns += 1
		var completed: bool = boundary["completed"]
		var summary := _turn_summary(messages, turn_start, turn_end, completed)
		turn_start = turn_end
		var suffix := messages.slice(turn_end)
		# An interrupted note costs two messages even if Stop originally left
		# only one. Allow omission if retaining the note would block the request.
		var summary_options := [summary] if completed else [summary, []]
		for retained_summary: Array in summary_options:
			var candidate := prefix + retained_summary + suffix
			outgoing = _outgoing(candidate, request_config)
			if smallest_over_message_limit > 0 and outgoing.size() >= smallest_over_message_limit:
				continue
			var estimate := _estimate_projected(outgoing, tools, include_history_images, hosted, context_policy, request_config)
			if has_context_limit and estimate > input_budget:
				continue
			if has_context_limit and outgoing.size() > MAX_REQUEST_MESSAGES:
				smallest_over_message_limit = outgoing.size()
				continue
			wire_error = _wire_limit_error(candidate, tools, include_history_images, request_config, force_serial)
			if not wire_error.is_empty():
				continue
			var result := _result(true, candidate, true, dropped_turns, estimate, input_budget, final_reserve, tool_reserve)
			result["removed_start"] = removable_start
			result["removed_count"] = removed_count
			result["inserted_count"] = retained_summary.size() + (0 if marker_present else 1)
			return result

	var error := "The conversation could not be compacted to fit the selected model's safe input budget. Shorten the prompt, start a new conversation, or choose a model with a larger context window."
	if not wire_error.is_empty():
		error = wire_error
	elif smallest_over_message_limit > 0:
		error = "Orca could not safely compact this request to its %d-message limit. The smallest version within the token budget still has %d messages. Start a new conversation to continue." % [MAX_REQUEST_MESSAGES, smallest_over_message_limit]
	return _result(false, messages, false, 0, original_estimate, input_budget, final_reserve, tool_reserve, error)


static func _wire_limit_error(messages: Array, tools: Array, include_history_images: bool, config: Dictionary, force_serial: bool) -> String:
	var projection := AttachmentManager.project_visual_evidence(messages)
	if not ApiClient.allows_visual_evidence(messages, projection, config) \
			or (projection.get("has_visual_evidence", false) and not include_history_images):
		return "Invalid or unavailable attachment image evidence."
	var active_user := ImageAttachments.latest_user_index(messages)
	var with_evidence: Array = projection["messages"]
	var unique_ids := {}
	var image_bytes := 0
	for index in with_evidence.size():
		var message = with_evidence[index]
		if not message is Dictionary or not message.get("images") is Array:
			continue
		for image in message["images"]:
			if not image is Dictionary:
				continue
			# Transport bounds validation of all retained records, even those
			# omitted from a text-only wire copy. Rendered pages count here too.
			unique_ids[image.get("id")] = true
			if unique_ids.size() > ImageAttachments.MAX_SESSION_IMAGES:
				return ApiClient.IMAGE_REQUEST_LIMIT_ERROR
			# A repeated PNG costs bytes each time it is sent, even when it
			# consumes only one unique slot. Skip building definitely oversized bodies.
			if include_history_images or index >= active_user:
				image_bytes += str(image.get("data", "")).length()
				if image_bytes > ImageAttachments.MAX_REQUEST_BYTES:
					return ApiClient.REQUEST_BYTES_LIMIT_ERROR
	var prepared := ApiClient.build_request_body(with_evidence, tools, config, include_history_images, active_user, force_serial)
	if not prepared.get("success", false):
		return prepared["error"]
	return ApiClient.REQUEST_BYTES_LIMIT_ERROR if ApiClient.request_body_bytes(prepared["body"]) > ImageAttachments.MAX_REQUEST_BYTES else ""


static func _turn_summary(messages: Array, start: int, end: int, completed: bool) -> Array:
	var user: Dictionary = {}
	for index in range(start, end):
		if _role(messages[index]) == "user":
			user = messages[index]
			break
	if user.is_empty():
		return []
	var request := str(user.get("content", "")).trim_prefix(SUMMARY_REQUEST_PREFIX)
	var report := str(messages[end - 1].get("content", "")).trim_prefix(SUMMARY_REPORT_PREFIX) if completed else INTERRUPTED_REPORT
	var attachment_note := ""
	if not user.get("images", []).is_empty():
		attachment_note = "\nThe original request included %d image(s). Their pixels were omitted. Use the original attachment if still available in History; do not claim fresh image inspection." % user["images"].size()
	var reference_paths := PackedStringArray()
	for reference in ScriptReferences.sanitize_references(user.get("script_references", [])):
		reference_paths.append(reference["filepath"])
	if not reference_paths.is_empty():
		attachment_note += "\nOriginal script reference paths: " + _summary_excerpt(", ".join(reference_paths), 800) + ". Source snapshots were omitted; obtain fresh saved or active source before further work."
	var files = user.get("text_attachments", [])
	if TextAttachments.validate(files).is_empty() and not files.is_empty():
		var names := PackedStringArray()
		for file in files:
			names.append(file["name"])
		attachment_note += "\nEarlier files (contents omitted; ask for reattachment if needed): " + _summary_excerpt(JSON.stringify(names), 800)
	return [
		{"role": "user", "content": SUMMARY_REQUEST_PREFIX + _summary_excerpt(request, MAX_SUMMARY_REQUEST_CHARS) + attachment_note},
		{"role": "assistant", "content": SUMMARY_REPORT_PREFIX + _summary_excerpt(report, MAX_SUMMARY_REPORT_CHARS)},
	]


static func _summary_excerpt(text: String, maximum: int) -> String:
	if text.length() <= maximum:
		return text
	# Preserve the report's ending, including controller-minted stop/save/startup
	# qualifications, rather than losing the reason behind a long model preface.
	var first := maximum * 2 / 3
	return text.left(first) + "\n[Middle of historical text omitted]\n" + text.right(maximum - first - 40)


static func estimate_tokens(messages: Array, tools: Array, include_history_images: bool = true, hosted: bool = false, context_policy: Dictionary = {}, request_config: Dictionary = {}) -> int:
	return _estimate_projected(_outgoing(messages, request_config), tools, include_history_images, hosted, context_policy, request_config)


static func _outgoing(messages: Array, request_config: Dictionary) -> Array:
	var projected := Cloud.project_history(messages, request_config)
	return AttachmentManager.project_visual_evidence(projected).get("messages", projected)


static func _estimate_projected(messages: Array, tools: Array, include_history_images: bool, hosted: bool, context_policy: Dictionary, request_config: Dictionary) -> int:
	var text_messages := ImageAttachments.project_messages(TextAttachments.request_messages(messages), include_history_images)
	var image_tokens := 0
	var opaque_tokens := 0
	for message in text_messages:
		if typeof(message) != TYPE_DICTIONARY:
			continue
		for image in message.get("images", []):
			image_tokens += int(context_policy.get("image_tokens", 16384)) if hosted else ImageAttachments.image_token_reserve(image)
		if (hosted and context_policy.get("projection") == "responses-v1") and not message.get("images", []).is_empty():
			var parts := [{"type": "text", "text": str(message.get("content", ""))}]
			for _image in message["images"]: parts.append({"type": "text", "text": "[image reserve]"})
			message["content"] = parts
		message.erase("images")
		message.erase(ChatContinuation.BINDING_FIELD)
	if hosted and context_policy.get("projection") == "responses-v1":
		var projected := _hosted_responses_projection(text_messages, tools, request_config)
		if projected.get("success", false):
			return _responses_estimate(projected["body"], messages.size(), tools.size(), image_tokens, true)
	for message in text_messages:
		if typeof(message) != TYPE_DICTIONARY: continue
		if hosted and context_policy.get("opaque_reasoning_bytes") == true and message.has("reasoning_content"):
			var packet := JSON.stringify({"reasoning_content": message["reasoning_content"]})
			opaque_tokens += packet.to_utf8_buffer().size() + packet.count(":") + packet.count(",")
			message.erase("reasoning_content")
	var serialized := JSON.stringify({"messages": text_messages, "tools": tools})
	if not hosted and request_config.get("api_mode") == "responses":
		# Estimate exactly the validated representation the adapter will send. The
		# canonical assistant contains both visible calls/text and retained items;
		# the wire uses the latter once. Compaction still operates on full history.
		var projected := ResponsesProtocol.request_body(text_messages, tools, request_config)
		if projected.get("success", false):
			return _responses_estimate(projected["body"], messages.size(), tools.size(), image_tokens, false)
	elif not hosted and request_config.get("api_mode") == "anthropic_messages":
		var projected := AnthropicMessages.request_body(text_messages, tools, request_config)
		if projected.get("success", false): serialized = JSON.stringify(projected["body"])
	var byte_count := serialized.to_utf8_buffer().size()
	if hosted:
		# Match the gateway's contextual estimate, not its separate byte-upper-bound
		# billing reservation. Opaque Responses continuation retains full byte cost.
		var contextual_bytes := byte_count + serialized.count(":") + serialized.count(",")
		return image_tokens + opaque_tokens + ceili(float(contextual_bytes) / 3.0) + messages.size() * 32 + tools.size() * 64
	return image_tokens + NativeAudio.reserve(request_config) + ceili(float(byte_count) / TOKEN_BYTES) \
		+ messages.size() * MESSAGE_OVERHEAD_TOKENS + tools.size() * TOOL_OVERHEAD_TOKENS


static func _hosted_responses_projection(messages: Array, tools: Array, config: Dictionary) -> Dictionary:
	var inputs: Array = []
	for message in messages:
		if typeof(message) != TYPE_DICTIONARY: return {"success": false}
		var role := str(message.get("role", ""))
		if role == "tool":
			inputs.append({"type": "function_call_output", "call_id": message.get("tool_call_id", ""), "output": message.get("content", "")})
		elif role == "assistant" and message.has("reasoning_content"):
			if typeof(message["reasoning_content"]) != TYPE_STRING or message["reasoning_content"].to_utf8_buffer().size() > ResponsesProtocol.MAX_REASONING_BYTES: return {"success": false}
			var packet = JSON.parse_string(message["reasoning_content"])
			if typeof(packet) != TYPE_DICTIONARY or packet.keys() != ["items"]: return {"success": false}
			var checked := ResponsesProtocol._output(packet["items"], config)
			if not checked.get("success", false) or checked.get("content") != message.get("content", "") or checked.get("calls") != message.get("tool_calls", []): return {"success": false}
			inputs.append_array(packet["items"].duplicate(true))
		else:
			var content = message.get("content", "")
			if typeof(content) == TYPE_ARRAY:
				var parts: Array = []
				for part in content:
					if typeof(part) != TYPE_DICTIONARY or part.get("type") != "text": return {"success": false}
					parts.append({"type": "input_text", "text": part.get("text", "")})
				content = parts
			if not (typeof(content) == TYPE_STRING and content.is_empty()): inputs.append({"type": "message", "role": role, "content": content})
			for call in message.get("tool_calls", []):
				inputs.append({"type": "function_call", "call_id": call["id"], "name": call["function"]["name"], "arguments": call["function"]["arguments"]})
	var schemas: Array = []
	for tool in tools:
		var schema := {"type": "function", "strict": false}
		schema.merge(tool["function"], true)
		schemas.append(schema)
	return {"success": true, "body": {"input": inputs, "tools": schemas}}


static func _responses_estimate(body: Dictionary, message_count: int, tool_count: int, image_tokens: int, hosted: bool) -> int:
	var projected := {"input": body["input"].duplicate(true), "tools": body.get("tools", []).duplicate(true)}
	var opaque := 0
	for item in projected["input"]:
		if typeof(item) == TYPE_DICTIONARY and item.has("encrypted_content"):
			var packet := JSON.stringify({"encrypted_content": item["encrypted_content"]})
			opaque += packet.to_utf8_buffer().size() + packet.count(":") + packet.count(",")
			item.erase("encrypted_content")
	var serialized := JSON.stringify(projected)
	var size := serialized.to_utf8_buffer().size() + serialized.count(":") + serialized.count(",")
	return image_tokens + opaque + ceili(float(size) / TOKEN_BYTES) + message_count * (32 if hosted else MESSAGE_OVERHEAD_TOKENS) + tool_count * (64 if hosted else TOOL_OVERHEAD_TOKENS)


static func _protected_turn_start(messages: Array, minimum_index: int) -> int:
	var last_user := -1
	for index in range(messages.size() - 1, minimum_index - 1, -1):
		if _role(messages[index]) == "user":
			last_user = index
			break
	if last_user < 0:
		return messages.size()
	var start := last_user
	while start > minimum_index and _role(messages[start - 1]) == "system":
		start -= 1
	return start


static func _removable_turn_ends(messages: Array, start: int, end: int) -> Array[Dictionary]:
	var boundaries: Array[Dictionary] = []
	var cursor := start
	while cursor < end:
		while cursor < end and _role(messages[cursor]) == "system":
			cursor += 1
		if cursor >= end or _role(messages[cursor]) != "user":
			break
		cursor += 1
		var completed := false
		while cursor < end:
			var message = messages[cursor]
			if _role(message) != "assistant":
				break
			var calls = message.get("tool_calls", [])
			if typeof(calls) != TYPE_ARRAY:
				return boundaries
			cursor += 1
			if not calls.is_empty():
				if not _consume_matching_results(messages, calls, cursor, end):
					return boundaries
				cursor += calls.size()
				continue
			completed = true
			break
		if not completed:
			# Stop/failure can leave a historical user request with no final
			# reply. A subsequent user boundary (or the protected active turn)
			# proves it ended. Unmatched calls and orphan results still block.
			var next_user := cursor
			while next_user < end and _role(messages[next_user]) == "system":
				next_user += 1
			if next_user < end and _role(messages[next_user]) != "user":
				break
		boundaries.append({"end": cursor, "completed": completed})
	return boundaries


static func _consume_matching_results(messages: Array, calls: Array, start: int, end: int) -> bool:
	if start + calls.size() > end:
		return false
	var expected := {}
	for call in calls:
		if typeof(call) != TYPE_DICTIONARY:
			return false
		var call_id = call.get("id")
		if not call_id is String or call_id.strip_edges().is_empty() or expected.has(call_id):
			return false
		expected[call_id] = true
	for offset in range(calls.size()):
		var message = messages[start + offset]
		if _role(message) != "tool" or not expected.erase(message.get("tool_call_id")):
			return false
	return expected.is_empty()


static func _has_notice(messages: Array) -> bool:
	return messages.size() > 1 and _role(messages[1]) == "system" and str(messages[1].get("content", "")) == COMPACTION_NOTICE


static func _role(message) -> String:
	return str(message.get("role", "")) if typeof(message) == TYPE_DICTIONARY else ""


static func _result(success: bool, messages: Array, compacted: bool, dropped_turns: int, estimated_tokens: int, input_budget: int, final_reserve: int, tool_reserve: int, error: String = "") -> Dictionary:
	return {
		"success": success,
		"messages": messages.duplicate(true),
		"compacted": compacted,
		"dropped_turns": dropped_turns,
		"estimated_tokens": estimated_tokens,
		"input_budget": input_budget,
		"final_reserve": final_reserve,
		"tool_reserve": tool_reserve,
		"error": error,
		"removed_start": -1,
		"removed_count": 0,
		"inserted_count": 0
	}
