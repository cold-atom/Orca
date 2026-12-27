@tool
extends RefCounted

# A documented first-party contract. Model-name prefixes, discovery and
# compatible endpoints cannot authorize disclosure of the full attachment.
const BASE_URL := "https://api.openai.com/v1"
const MODEL := "gpt-audio-1.5"
const CONTEXT_WINDOW := 128000
const MAX_BYTES := 1024 * 1024
const MAX_SECONDS := 10
const FIELD := "_orca_native_audio"
const CONSENT_ERROR := "Confirm sending the full WAV directly to OpenAI, or keep the draft."
const CHANGED_ERROR := "The audio delivery, attachment or model changed. Review it and send again."
const INVALID := "Direct WAV input is invalid or unavailable for this request."


static func supports(profile: Dictionary) -> bool:
	return profile.get("provider") == "openai" and profile.get("model") == MODEL \
		and str(profile.get("base_url", "")).trim_suffix("/") == BASE_URL \
		and profile.get("api_mode", "chat_completions") == "chat_completions" \
		and profile.get("continuation_style", "standard") == "standard"


static func binding(profile: Dictionary) -> String:
	return JSON.stringify([BASE_URL, MODEL, "chat_completions", str(profile.get("api_key", "")).strip_edges().sha256_text()]).sha256_text() \
		if supports(profile) else ""


static func duration_ms(bytes: PackedByteArray) -> int:
	# Only a plain RIFF/WAVE with one canonical fmt chunk and one PCM chunk
	# qualifies. No metadata or arbitrary chunks accompany the recording.
	if bytes.size() < 46 or bytes.size() > MAX_BYTES or bytes.decode_u32(0) != 0x46464952 \
			or bytes.decode_u32(4) != bytes.size() - 8 or bytes.decode_u32(8) != 0x45564157 \
			or bytes.decode_u32(12) != 0x20746d66 or bytes.decode_u32(16) != 16 \
			or bytes.decode_u16(20) != 1 or bytes.decode_u16(34) != 16 or bytes.decode_u32(36) != 0x61746164:
		return 0
	var channels := bytes.decode_u16(22)
	var rate := bytes.decode_u32(24)
	var alignment := channels * 2
	var data_size := bytes.decode_u32(40)
	if channels not in [1, 2] or rate < 8000 or rate > 48000 or bytes.decode_u32(28) != rate * alignment \
			or bytes.decode_u16(32) != alignment or data_size != bytes.size() - 44 \
			or data_size % alignment != 0 or data_size > rate * alignment * MAX_SECONDS:
		return 0
	return ceili(float(data_size) * 1000.0 / (rate * alignment))


static func reserve(config: Dictionary) -> int:
	var record = config.get(FIELD)
	if not record is Dictionary or not record.get("bytes") is PackedByteArray: return 0
	var milliseconds := duration_ms(record["bytes"])
	return 128 + ceili(milliseconds * 0.128) if milliseconds > 0 else 0


static func project(messages: Array, original_user: int, tools: Array, config: Dictionary) -> Dictionary:
	# Native parts are generated here, never read from canonical content. That
	# keeps a reconstructed or injected user message from bypassing preflight.
	for message in messages:
		if not message is Dictionary: continue
		if message.has(FIELD): return {"error": INVALID}
		var content = message.get("content")
		if content is Array and content.any(func(part): return part is Dictionary and part.get("type") == "input_audio"):
			return {"error": INVALID}
	if not config.has(FIELD): return {}
	if not supports(config) or not tools.is_empty() or original_user < 0 or original_user != messages.size() - 1:
		return {"error": INVALID}
	var record = config[FIELD]
	if not record is Dictionary or record.size() != 3 or record.get("binding") != binding(config) \
			or not record.get("receipt") is Dictionary or not record.get("bytes") is PackedByteArray \
			or duration_ms(record["bytes"]) == 0:
		return {"error": INVALID}
	var receipt: Dictionary = record["receipt"]
	var user = messages[original_user]
	if receipt.size() != 3 or not receipt.get("name") is String or receipt["name"].get_extension().to_lower() != "wav" \
			or receipt.get("kind") != "audio" or receipt.get("bytes") != record["bytes"].size() \
			or not user is Dictionary or user.get("role") != "user" or not user.get("content") is String \
			or user.get("images", []) != [] or not user.get("text_attachments") is Array:
		return {"error": INVALID}
	var snapshots: Array = user["text_attachments"].filter(func(file): return file is Dictionary and not file.has("content"))
	if snapshots != [receipt]: return {"error": INVALID}
	return {"part": {"type": "input_audio", "input_audio": {"format": "wav", "data": Marshalls.raw_to_base64(record["bytes"])}}}
