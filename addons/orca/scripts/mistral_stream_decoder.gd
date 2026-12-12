@tool
extends RefCounted

const MAX_STREAM_BYTES := 2 * 1024 * 1024
const MAX_CHUNKS := 4096
const MAX_TOOL_CALLS := 16
var _thinking := ""
var _thinking_bytes := 0
var _text_bytes := 0
var _tool_bytes := 0
var _error := ""
var _done := false


func has_reasoning_content() -> bool:
	return _thinking_bytes > 0


func clear() -> void:
	_thinking = ""
	_thinking_bytes = 0
	_text_bytes = 0
	_tool_bytes = 0
	_error = ""
	_done = false


func consume(delta: Dictionary, client) -> bool:
	if _done: return _fail_client(client, "Mistral returned content after completion.")
	var converted := _normalize(delta)
	client._partial_response_detected = client._partial_response_detected or has_reasoning_content()
	if not converted.get("success", false): return _fail_client(client, _error)
	for call in converted["tool_calls"]:
		client._accumulate_tool_call(call)
		if not client._stream_error.is_empty():
			_thinking = ""
			return false
	var text: String = converted["content"]
	if not text.is_empty():
		client._assistant_content += text
		client._assistant_content_bytes += text.to_utf8_buffer().size()
		var generation: int = client._request_serial
		client._emit_visible_delta(text)
		if generation != client._request_serial:
			clear()
			return false
	if delta.get("finish_reason") != null:
		_done = true
		_thinking = ""
	return true


func normalize_json_message(message: Dictionary) -> Dictionary:
	var converted := _normalize(message)
	_thinking = ""
	if not converted.get("success", false): return {"success": false, "error": _error, "category": "response_limit" if "safety limit" in _error else "malformed_response"}
	var normalized := {"role": "assistant", "content": converted["content"]}
	if not converted["tool_calls"].is_empty(): normalized["tool_calls"] = converted["tool_calls"]
	return {"success": true, "message": normalized}


func _normalize(message: Dictionary) -> Dictionary:
	var text := ""
	var text_bytes := 0
	var calls: Array = []
	var content = message.get("content")
	if typeof(content) == TYPE_STRING:
		text = content
		text_bytes = text.to_utf8_buffer().size()
	elif typeof(content) == TYPE_ARRAY:
		if content.size() > MAX_CHUNKS: return _fail("Mistral content exceeded the chunk safety limit.")
		var chunk_work: int = content.size()
		for part in content:
			if typeof(part) != TYPE_DICTIONARY: return _fail("Mistral returned an invalid content chunk.")
			match part.get("type"):
				"thinking":
					var thinking = part.get("thinking")
					if typeof(thinking) != TYPE_ARRAY or thinking.size() > MAX_CHUNKS: return _fail("Mistral returned an invalid thinking chunk.")
					chunk_work += thinking.size()
					if chunk_work > MAX_CHUNKS: return _fail("Mistral nested content exceeded the chunk safety limit.")
					for inner in thinking:
						if typeof(inner) != TYPE_DICTIONARY or inner.get("type") != "text" or typeof(inner.get("text")) != TYPE_STRING: return _fail("Mistral returned an invalid private thinking part.")
						if not _add_thinking(inner["text"]): return {"success": false}
				"text":
					if typeof(part.get("text")) != TYPE_STRING: return _fail("Mistral returned an invalid text chunk.")
					text_bytes += part["text"].to_utf8_buffer().size()
					if _text_bytes + text_bytes > MAX_STREAM_BYTES: return _fail("Mistral assistant text exceeded the 2 MiB safety limit.")
					text += part["text"]
				"tool_calls":
					if typeof(part.get("tool_calls")) != TYPE_ARRAY: return _fail("Mistral returned an invalid tool-call chunk.")
					if calls.size() + part["tool_calls"].size() > MAX_TOOL_CALLS: return _fail("Mistral returned too many tool calls.")
					calls.append_array(part["tool_calls"])
				_: return _fail("Mistral returned an unsupported content chunk.")
	elif content != null:
		return _fail("Mistral returned invalid assistant content.")
	for field in ["reasoning_content", "reasoning", "reasoning_details"]:
		if message.get(field) != null:
			# Count legacy private fields without interpreting or exposing them.
			var value := JSON.stringify(message[field])
			if not _add_thinking(value): return {"success": false}
	_text_bytes += text_bytes
	if _text_bytes > MAX_STREAM_BYTES: return _fail("Mistral assistant text exceeded the 2 MiB safety limit.")
	var top_calls = message.get("tool_calls")
	if top_calls != null:
		if typeof(top_calls) != TYPE_ARRAY: return _fail("Mistral returned invalid tool calls.")
		if not calls.is_empty(): return _fail("Mistral returned ambiguous tool-call sources.")
		calls = top_calls
	if calls.size() > MAX_TOOL_CALLS: return _fail("Mistral returned too many tool calls.")
	for call in calls:
		if typeof(call) != TYPE_DICTIONARY: return _fail("Mistral returned an invalid tool call.")
		var index = call.get("index", 0)
		if typeof(index) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(float(index)) or float(index) != floor(float(index)) or index < 0 or index >= MAX_TOOL_CALLS: return _fail("Mistral returned an invalid tool-call index.")
		_tool_bytes += JSON.stringify(call).to_utf8_buffer().size()
		if _tool_bytes > MAX_STREAM_BYTES: return _fail("Mistral tool calls exceeded the 2 MiB safety limit.")
	# Mistral function deltas have no opaque continuation fields. Do not carry
	# arbitrary provider chunk metadata into controller/history tool records.
	var public_calls: Array = []
	for call in calls:
		var normalized := {}
		for field in ["index", "id", "type"]:
			if call.has(field): normalized[field] = call[field]
		if typeof(call.get("function")) == TYPE_DICTIONARY:
			var function := {}
			for field in ["name", "arguments"]:
				if call["function"].has(field): function[field] = call["function"][field]
			normalized["function"] = function
		public_calls.append(normalized)
	return {"success": true, "content": text, "tool_calls": public_calls}


func _add_thinking(text: String) -> bool:
	_thinking_bytes += text.to_utf8_buffer().size()
	if _thinking_bytes > MAX_STREAM_BYTES:
		_fail("Mistral private thinking exceeded the 2 MiB safety limit.")
		return false
	_thinking += text
	return true


func _fail(message: String) -> Dictionary:
	_error = message
	_thinking = ""
	return {"success": false}


func _fail_client(client, message: String) -> bool:
	_thinking = ""
	client._stream_error = message
	client._stream_done = true
	return false
