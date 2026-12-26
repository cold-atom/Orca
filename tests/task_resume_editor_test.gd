@tool
extends "res://tests/editor_test_case.gd"

const ChatScene = preload("res://addons/orca/scenes/chat_window.tscn")
const Config = preload("res://addons/orca/scripts/config.gd")
const Component = preload("res://tests/auto_apply_test.gd")
const Controller = preload("res://addons/orca/scripts/agent_controller.gd")
var failures: Array[String] = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	for frame in 60: await process_frame
	while EditorInterface.get_resource_filesystem().is_scanning(): await process_frame
	var settings := EditorInterface.get_editor_settings()
	settings.set_setting(Config.SETTING_PROVIDER, "openai")
	settings.set_setting("orca/providers/openai/api_key", "synthetic-not-a-real-key")
	settings.set_setting("orca/providers/openai/model", "gpt-4o-mini")
	var view = ChatScene.instantiate()
	root.add_child(view)
	for frame in 8: await process_frame
	var client := Component.Client.new()
	view.agent_controller.set_api_client_for_testing(client)
	view._on_new_session_pressed()
	var session_id: String = view._session["id"]
	var tasks := [{"content": "Already finished", "status": "completed"}, {"content": "Verify the remaining change", "status": "pending"}]
	view.agent_controller._tasks.assign(tasks)
	view._on_tasks_changed(tasks)
	view._set_request_active(false)
	view.prompt_input.text = "Keep my draft"
	view._on_resume_remaining_work()
	_check(client.requests.is_empty() and view.prompt_input.text == "Keep my draft", "Resume must preserve a draft")
	view.prompt_input.text = ""
	view._session_resumable = false
	view._on_resume_remaining_work()
	_check(client.requests.is_empty(), "Resume must not bypass view-only restoration")
	view._session_resumable = true
	view.agent_controller.set_mode(0)
	view.task_list_panel._resume_button.pressed.emit()
	view.task_list_panel._resume_button.pressed.emit()
	_check(client.requests.size() == 1 and view._session["id"] == session_id, "one click must start one new turn in the same session")
	_check(view.agent_controller.get_mode() == 0 and not view.agent_controller.auto_apply_enabled(), "Resume must preserve Plan and edit permissions")
	_check(JSON.stringify(client.requests[0]).contains("Verify the remaining change"), "Resume uses the current request-scoped checklist")
	client.complete({"role": "assistant", "content": "Reviewed remaining work."})
	for frame in 4: await process_frame
	var first_turn: int = view.agent_controller._turn_id_serial
	view.agent_controller._tool_rounds = 24
	view.agent_controller._tool_calls_admitted = 192
	view._on_resume_remaining_work()
	_check(client.requests.size() == 2 and view.agent_controller._turn_id_serial > first_turn, "Resume creates a fresh turn rather than replaying a prior request")
	_check(view.agent_controller._tool_rounds == 0 and view.agent_controller._tool_calls_admitted == 0, "ordinary submission refreshes turn budgets")
	client.complete({"role": "assistant", "content": "Done."})
	for frame in 4: await process_frame
	view.agent_controller._tasks.assign([{"content": "Done", "status": "completed"}])
	view._on_tasks_changed(view.agent_controller._tasks)
	view._on_resume_remaining_work()
	_check(client.requests.size() == 2, "finished checklists cannot generate a resume request")
	await _stop_tool_turn(view, client, session_id, tasks)
	view.queue_free()
	for frame in 8: await process_frame
	for failure in failures: print("FAIL: ", failure)
	print("task_resume_editor_test: PASS" if failures.is_empty() else "task_resume_editor_test: FAIL")
	quit(0 if failures.is_empty() else 1)


func _stop_tool_turn(view, client: Component.Client, session_id: String, tasks: Array) -> void:
	view.agent_controller._tasks.assign(tasks)
	view._on_tasks_changed(tasks)
	view.prompt_input.text = "Read the project settings file"
	view.send_button.pressed.emit()
	client.complete({"role": "assistant", "tool_calls": [{
		"id": "stopped_read",
		"type": "function",
		"function": {"name": "read_file", "arguments": JSON.stringify({"filepath": "res://project.godot"})},
	}]})
	_check(client.requests.size() == 4 and client.is_requesting(), "the read should start one active provider follow-up")
	var request_id := int(client.requests.back()["options"]["lifecycle_request_id"])
	client.stream_started.emit(request_id)
	client.stream_delta.emit(request_id, "Partial follow-up before Stop")
	view.prompt_input.text = "My next question"
	view.send_button.pressed.emit()
	_check(client.requests.size() == 4 and not client.is_requesting(), "Stop must not send another request")
	_check(view._session["id"] == session_id and view.prompt_input.editable and not view.send_button.disabled and view.prompt_input.text == "My next question", "the actual Stop button should keep the original chat and draft usable after a read")
	var saved: Dictionary = view.session_store.load_session(session_id)
	var continuation := JSON.stringify(saved.get("continuation", []))
	_check(saved.get("clean", false) and saved.get("resumable", false) and saved.get("tasks", []) == tasks, "Stop should persist a resumable session and preserve its checklist")
	_check(continuation.contains(Controller.RECOVERY_CHECKPOINT_HEADING) and continuation.contains("- read_file: completed"), "history should store the normalized tool outcome")
	_check(not continuation.contains("stopped_read") and not continuation.contains("Partial follow-up before Stop") and JSON.stringify(saved.get("events", [])).contains("Partial follow-up before Stop"), "cancelled text stays visible without entering model continuation")
	var message_events: Array = saved.get("events", []).filter(func(event): return event.get("kind") in ["user", "assistant"])
	var offset = Time.get_time_zone_from_system().get("bias")
	_check(message_events.size() == 6 and message_events.all(func(event): return event.get("timestamp", 0.0) > 0.0 and event.get("utc_offset_minutes") == offset), "Send, reply completion and Stop all record the local time on the displayed message")
	var live_stamps: Array[Node] = view.chat_feed.find_children("Timestamp", "Label", true, false)
	var live_times := live_stamps.map(func(stamp: Label): return [stamp.text, stamp.tooltip_text])
	_check(live_times.size() == message_events.size(), "the live chat displays one timestamp per saved user message and reply")
	view.send_button.pressed.emit()
	var follow_up := JSON.stringify(client.requests.back()["messages"])
	_check(client.requests.size() == 5 and follow_up.contains("My next question") and follow_up.contains(Controller.RECOVERY_CHECKPOINT_HEADING) and not follow_up.contains("stopped_read"), "Send after Stop should start a fresh request using the checkpoint without replay")
	_check(not client.requests.back()["messages"].any(func(message): return message.has("timestamp") or message.has("utc_offset_minutes")), "chat timestamps stay out of model requests")
	client.complete({"role": "assistant", "content": "Follow-up complete."})
	for frame in 4: await process_frame
	_check(view._restore_session(saved) and view.prompt_input.editable and view._session["id"] == session_id, "restoring the stopped session should keep the composer available")
	for frame in 2: await process_frame
	var restored_stamps: Array[Node] = view.chat_feed.find_children("Timestamp", "Label", true, false)
	_check(restored_stamps.map(func(stamp: Label): return [stamp.text, stamp.tooltip_text]) == live_times, "History reuses the original times after a follow-up and reload from disk")


func _check(condition: bool, message: String) -> void:
	if not condition: failures.append(message)
