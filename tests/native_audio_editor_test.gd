@tool
extends "res://tests/editor_test_case.gd"

const ChatScene = preload("res://addons/orca/scenes/chat_window.tscn")
const Config = preload("res://addons/orca/scripts/config.gd")
const Controller = preload("res://addons/orca/scripts/agent_controller.gd")
const AudioInput = preload("res://addons/orca/scripts/native_audio_input.gd")
const Manager = preload("res://addons/orca/scripts/attachment_manager.gd")
const Files = preload("res://addons/orca/scripts/text_attachments.gd")
const Api = preload("res://addons/orca/scripts/api_client.gd")
const Budget = preload("res://addons/orca/scripts/context_budget.gd")
const Images = preload("res://addons/orca/scripts/image_attachments.gd")
const MediaWorker = preload("res://addons/orca/scripts/media_attachment_worker.gd")
const ModelMetadata = preload("res://addons/orca/scripts/model_metadata.gd")

class FixtureChat extends "res://addons/orca/scripts/chat_window.gd":
	func _refresh_model_metadata() -> void: pass

class CaptureClient extends "res://addons/orca/scripts/api_client.gd":
	var bodies: Array[Dictionary] = []
	var endpoints: Array[Dictionary] = []
	var retry_values: Array = []
	func _perform_request(_id: int, endpoint: Dictionary, _headers: PackedStringArray, body: Dictionary, retry: bool, retries: int) -> void:
		bodies.append(JSON.parse_string(JSON.stringify(body)))
		endpoints.append(endpoint.duplicate(true))
		retry_values.append([retry, retries])
		_is_requesting = false
	func answer(message: Dictionary) -> void:
		request_completed.emit(_lifecycle_request_id, {"choices": [{"message": message}]})

var _failures := PackedStringArray()
var _view: FixtureChat
var _client: CaptureClient
var _controller: Controller
var _settings: EditorSettings
var _source := OS.get_environment("ORCA_TEST_NATIVE_AUDIO").path_join("Arcade beep.wav")


func _init() -> void:
	call_deferred("_run")


func _check(value: bool, label: String) -> void:
	if not value: _failures.append(label)


func _model(model: String) -> void:
	_settings.set_setting("orca/providers/openai/model", model)
	_view._sync_model_ui()


func _run() -> void:
	for frame in 60: await process_frame
	while EditorInterface.get_resource_filesystem().is_scanning(): await process_frame
	_settings = EditorInterface.get_editor_settings()
	_settings.set_setting(Config.SETTING_PROVIDER, "openai")
	_settings.set_setting("orca/providers/openai/api_key", "synthetic-no-network")
	_settings.set_setting("orca/providers/openai/model", AudioInput.MODEL)
	if DisplayServer.get_name() == "headless": root.size = Vector2i(1200, 850)
	var view := ChatScene.instantiate()
	view.set_script(FixtureChat)
	_view = view
	root.add_child(_view)
	_view.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	_view.size = Vector2(300, 700)
	_controller = _view.agent_controller
	_client = CaptureClient.new()
	_controller.set_api_client_for_testing(_client)
	_controller.set_mode(Controller.AgentMode.PLAN)
	await process_frame
	var wav := FileAccess.get_file_as_bytes(_source)
	_test_projection(wav)
	_test_workflow(wav)
	_view.queue_free()
	await process_frame
	for failure in _failures: printerr("native_audio_editor_test: ", failure)
	if _failures.is_empty(): print("native_audio_editor_test: PASS")
	quit(int(not _failures.is_empty()))


func _test_projection(wav: PackedByteArray) -> void:
	_check(AudioInput.duration_ms(wav) == 1000, "checked exact WAV duration")
	var bad := wav.duplicate()
	bad.encode_u32(40, bad.size())
	_check(AudioInput.duration_ms(bad) == 0 and AudioInput.duration_ms(wav.slice(0, 44)) == 0, "damaged and truncated inputs cannot go direct")
	bad.resize(AudioInput.MAX_BYTES + 1)
	_check(AudioInput.duration_ms(bad) == 0, "oversized inputs cannot go direct")
	bad = wav.duplicate()
	bad.resize(44 + 11 * 16000 * 2)
	bad.encode_u32(4, bad.size() - 8)
	bad.encode_u32(40, bad.size() - 44)
	_check(AudioInput.duration_ms(bad) == 0, "over-duration PCM below the byte cap cannot go direct")
	var profile := Config.get_active_provider_config()
	var provider := preload("res://addons/orca/scripts/providers/openai_provider.gd").new()
	var discovered := provider.normalize_models({"data": [{"id": AudioInput.MODEL}, {"id": "gpt-audio-1.5-fake"}]})
	_check(discovered.size() == 1 and discovered[0]["id"] == AudioInput.MODEL, "OpenAI discovery exposes only the supported audio model")
	var receipt := {"name": "Arcade beep.wav", "kind": "audio", "bytes": wav.size()}
	var candidate := profile.merged({AudioInput.FIELD: {"receipt": receipt, "binding": AudioInput.binding(profile), "bytes": wav}})
	var user := {"role": "user", "content": "Listen", "text_attachments": [receipt]}
	var messages := [{"role": "system", "content": "System"}, user]
	var rendered := Api.build_request_body(messages, [], candidate, false, 1)
	_check(rendered.get("success", false) and Api.request_body_bytes(rendered.get("body", {})) >= Marshalls.raw_to_base64(wav).length(),
		"wire preflight charges exact serialized audio bytes")
	var audio_tokens := Budget.estimate_tokens(messages, [], false, false, {}, candidate) - Budget.estimate_tokens(messages, [], false, false, {}, profile)
	_check(audio_tokens == 256, "context reserves decoded duration without base64 tokenization")
	_check(not Budget.prepare(messages, [], 530, false, 0, {}, candidate).success, "an unfit current audio turn cannot drop the recording")
	for changed in [{"provider": "custom"}, {"provider": "orca_cloud"}, {"base_url": "https://example.invalid/v1"}, {"base_url": "https://api.openai.com/v1/other"},
			{"api_mode": "responses"}, {"model": "gpt-audio-1.5-fake"}, {"api_key": "changed-key"}]:
		_check(not Api.build_request_body(messages, [], candidate.merged(changed, true), false, 1).success,
			"native payload rejected after profile change: " + str(changed.keys()))
	_check(not Api.build_request_body(messages + [{"role": "assistant", "content": "Earlier"}], [], candidate, false, 1).success,
		"direct WAV cannot be projected into an earlier turn or a tool continuation")
	_check(not Api.build_request_body(messages, [Manager.definition()], candidate, false, 1).success, "direct request never exposes Agent tools")
	var injection := {"role": "user", "content": [{"type": "input_audio", "input_audio": {"data": "untrusted", "format": "wav"}}]}
	_check(not Api.build_request_body([injection], [], profile, false, 0).success, "canonical content cannot inject a direct wire part")
	var old_image := {"role": "user", "content": "Old image", "images": [Images.prepare_image(Image.create(4, 4, false, Image.FORMAT_RGBA8))["image"]]}
	_check(not Api.build_request_body([old_image, user], [], candidate, true, 1).success, "direct request cannot enable historical image delivery")
	var omitted := Api.build_request_body([old_image, user], [], candidate, false, 1)
	_check(omitted.success and not JSON.stringify(omitted.body).contains("image_url"), "older image pixels are omitted on the outgoing copy")
	var earlier := messages.slice(0, 1) + [{"role": "user", "content": "Earlier " + "x".repeat(40000)},
		{"role": "assistant", "content": "Old reply"}, user]
	var fitted := Budget.prepare(earlier, [], 8000, false, 0, {}, candidate)
	_check(fitted.success and fitted.compacted and fitted.messages.back() == user, "compaction removes only earlier turns and keeps the audio receipt")


func _test_workflow(wav: PackedByteArray) -> void:
	_view.image_button.pressed.emit()
	if not is_instance_valid(_view._image_picker):
		_check(false, "normal paperclip is available on a Chat-only audio profile")
		return
	_view._image_picker.files_selected.emit(PackedStringArray([_source]))
	if _view._draft_files.size() != 1:
		_check(false, "normal picker captures a WAV on a Chat-only audio profile")
		return
	var draft: Dictionary = _view._draft_files[0]
	_view.prompt_input.text = "What is in this recording?"
	_model("gpt-4o")
	_check(_controller.submission_error([], [], [draft]) == MediaWorker.MISSING_ERROR, "ordinary vision Agent still selects local inspection")
	_model(AudioInput.MODEL)
	var confirmation := _controller.native_audio_confirmation([], [draft])
	_check(not confirmation.is_empty() and not _controller.send_user_message("Unapproved", [], [], [draft]),
		"controller cannot send native audio without explicit confirmation")
	var replacement := _controller.attachments.capture_media("Arcade beep.wav", wav)
	_check(not _controller.send_user_message("Other revision", [], [], [replacement["file"]], confirmation), "consent is bound to the exact draft snapshot")
	_view._on_send_button_pressed()
	if not is_instance_valid(_view._native_audio_dialog):
		_check(false, "Send requested confirmation")
		return
	_check(_view._native_audio_dialog.visible and _client.bodies.is_empty() \
		and _view._native_audio_dialog.body.text.contains(AudioInput.BASE_URL), "confirmation names the destination without dispatching")
	_view._native_audio_dialog.canceled.emit()
	_check(_client.bodies.is_empty() and _view._draft_files.size() == 1 and _view._native_audio_confirmation.is_empty(), "Cancel keeps the draft and leaves no consent")
	_view._on_send_button_pressed()
	_model("gpt-4o")
	_view._native_audio_dialog.confirmed.emit()
	_check(_client.bodies.is_empty() and _view._draft_files.size() == 1, "changed model retires pending whole-file approval")
	_model(AudioInput.MODEL)
	_check(DirAccess.remove_absolute(_source) == OK, "delete original before final consent")
	var question := _view.prompt_input.text
	_view.prompt_input.text = question + "x".repeat(2400)
	ModelMetadata.set_runtime_metadata("openai", AudioInput.MODEL, {"context_window": 1024})
	_view._on_send_button_pressed()
	var blocked_grant: Dictionary = _view._native_audio_confirmation.get("route", {})
	_view._native_audio_dialog.confirmed.emit()
	_check(_client.bodies.is_empty() and _controller.support_request_metadata().get("outcome") == "blocked_locally"
		and _controller.snapshot_session_state().continuation.is_empty() and _view._session.get("events", []).is_empty()
		and _view._draft_files == [draft], "budget rejection leaves the WAV only in the recovered draft")
	ModelMetadata.remove_runtime_metadata("openai", AudioInput.MODEL)
	_check(not blocked_grant.is_empty() and not _controller.send_user_message(question, [], [], [draft], blocked_grant)
		and _client.bodies.is_empty(), "local rejection consumes direct audio consent")
	_view.prompt_input.text = question
	_view._on_send_button_pressed()
	_check(_view._native_audio_dialog.visible and _client.bodies.is_empty(), "retrying direct audio requires fresh consent")
	_view._native_audio_dialog.confirmed.emit()
	if _client.bodies.size() != 1:
		_check(false, "confirmed direct delivery sends exactly once")
		return
	var body: Dictionary = _client.bodies[0]
	var parts: Array = body.messages.back().content
	var encoded := Marshalls.raw_to_base64(wav)
	_check(body.model == AudioInput.MODEL and body.modalities == ["text"] and body.store == false \
		and not body.has("tools") and not body.has("stream_options") and _client.retry_values[0] == [false, 0],
		"exact direct request is streaming text-only with no tools, storage or automatic replay")
	_check(parts.size() == 2 and parts[0].text.contains("What is in this recording?") \
		and parts[1] == {"type": "input_audio", "input_audio": {"format": "wav", "data": encoded}},
		"only the approved immutable WAV reaches the OpenAI audio part")
	_check(_client.endpoints[0].get("host") == "api.openai.com" and JSON.stringify(body).count(encoded) == 1 \
		and not JSON.stringify(body).contains(_source) and not JSON.stringify(body).contains(AudioInput.FIELD),
		"wire binds to the canonical endpoint and omits the source path and internal option")
	_check(not _client._format_http_error(503, JSON.stringify({"error": {"message": encoded}})).contains(encoded.left(48)),
		"provider errors cannot echo recording data")
	_check(not JSON.stringify(_controller.message_history).contains(encoded) and not _client._request_config_snapshot.has(AudioInput.FIELD),
		"audio bytes are absent from canonical history and the API response snapshot")
	_client.answer({"content": "A short tone repeats."})
	var saved: Dictionary = _view.session_store.load_session(_view._session["id"])
	_check(JSON.stringify(saved).contains("Arcade beep.wav") and not JSON.stringify(saved).contains(encoded) \
		and not JSON.stringify(saved).contains(AudioInput.FIELD) and not _controller._turn_provider_config.has(AudioInput.FIELD),
		"settlement preserves receipts and drops private audio material")
	_view.prompt_input.text = "What did we discuss?"
	_view._on_send_button_pressed()
	if _client.bodies.size() == 2:
		_check(not JSON.stringify(_client.bodies[1]).contains("input_audio") and not _client.bodies[1].has("modalities"),
			"later turns never resend the recording")
		_client.answer({"content": "We discussed the tone."})
	else:
		_check(false, "ordinary follow-up remains available")
		return
	_check(not _controller.send_user_message("Replay", [], [], [draft], confirmation), "an earlier confirmation cannot be reused")
	var second := _controller.attachments.capture_media("Arcade beep.wav", wav)
	var files := [second["file"]]
	var grant := _controller.native_audio_confirmation([], files)
	_check(_controller.send_user_message("Second listen", [], [], files, grant), "second synthetic direct request is explicitly authorized")
	var sent := _client.bodies.size()
	_controller.cancel_current_request()
	_client.answer({"content": "Late response"})
	_check(not _controller.is_busy() and not _controller._turn_provider_config.has(AudioInput.FIELD) \
		and _client.bodies.size() == sent and not JSON.stringify(_controller.message_history).contains("Late response"),
		"Stop retires audio and ignores a late reply without sending another request")
	_check(not _controller.send_user_message("Retry", [], [], files, grant), "Stop cannot retain a consumed approval")
	grant = _controller.native_audio_confirmation([], files)
	_check(_controller.send_user_message("Tool denial", [], [], files, grant), "new synthetic direct request for tool denial")
	sent = _client.bodies.size()
	_client.answer({"tool_calls": [{"id": "forged-audio-call", "type": "function",
		"function": {"name": "update_tasks", "arguments": "{}"}}]})
	_check(not _controller.is_busy() and _client.bodies.size() == sent \
		and not JSON.stringify(_controller.message_history).contains("forged-audio-call"),
		"direct turn rejects unexpected tools before dispatch and does not retry")
