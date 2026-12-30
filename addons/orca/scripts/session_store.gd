@tool
extends RefCounted

const TaskUtils = preload("res://addons/orca/scripts/task_utils.gd")
const ImageAttachments = preload("res://addons/orca/scripts/image_attachments.gd")
const ResponseAttribution = preload("res://addons/orca/scripts/response_attribution.gd")
const ScriptReferences = preload("res://addons/orca/scripts/script_references.gd")
const TextAttachments = preload("res://addons/orca/scripts/text_attachments.gd")
const FileReferences = preload("res://addons/orca/scripts/file_references.gd")
const IsolatedJob = preload("res://addons/orca/scripts/isolated_job_proposal.gd")
const ScriptChangeJournal = preload("res://addons/orca/scripts/script_change_journal.gd")
const ProjectChangeJournal = preload("res://addons/orca/scripts/project_change_journal.gd")
const ToolNumbers = preload("res://addons/orca/scripts/tool_numbers.gd")
const CardHeader = preload("res://addons/orca/scripts/card_header.gd")
const SceneProposal = preload("res://addons/orca/scripts/scene_proposal.gd")

const SCHEMA_VERSION := 1
const MAX_MESSAGE_TIMESTAMP := 253402300800.0 # 10000-01-01T00:00:00Z
const MAX_SESSIONS := 50
const MAX_SESSION_BYTES := 16 * 1024 * 1024
const MAX_EVENTS := 300
const MAX_CONTINUATION_MESSAGES := 120
const MAX_MESSAGE_CHARS := 65536
const MAX_SUMMARY_CHARS := 4096
const MAX_HELP_TOPIC_CHARS := 256
const JSON_INDENT := "  "
const HISTORY_COLLECTIONS := ["events", "continuation"]
const HELP_TOPIC_PREFIXES := ["class_name", "class_method", "class_property", "class_signal", "class_constant", "class_enum"]

var _project_root: String
var _project_hash: String
var _storage_root: String
var _index_path: String
var _last_journal_free_write := {}


func _init(storage_root: String = "") -> void:
	_project_root = ProjectSettings.globalize_path("res://").simplify_path()
	_project_hash = _project_root.sha256_text()
	_storage_root = storage_root.trim_suffix("/") if not storage_root.is_empty() else "user://orca/projects/%s/sessions" % _project_hash
	_index_path = _storage_root + "/index.json"


func create_session(mode: int, provider: String, model: String) -> Dictionary:
	var now := Time.get_unix_time_from_system()
	return {
		"schema_version": SCHEMA_VERSION,
		"project_hash": _project_hash,
		"id": _new_session_id(),
		"title": "New conversation",
		"created_at": now,
		"updated_at": now,
		"mode": mode,
		"provider": provider,
		"model": model,
		"clean": true,
		"resumable": true,
		"events": [],
		"continuation": [],
		"usage": {},
		"tasks": [],
		"changed_file_count": 0,
		"last_prompt": "",
		"truncated": false
	}


func save_session(session: Dictionary, make_active: bool = true) -> Dictionary:
	var checkpoint_error := ScriptChangeJournal.validate_records(session.get("script_changes", []))
	if checkpoint_error.is_empty(): checkpoint_error = ProjectChangeJournal.validate_records(session.get("project_changes", []))
	if not checkpoint_error.is_empty():
		return {"success": false, "error": checkpoint_error}
	# Ordinary display/continuation saves may come from a stale in-memory copy.
	# Never erase an already durable checkpoint while fitting those collections.
	var session_id := str(session.get("id", ""))
	if _valid_session_id(session_id):
		var previous_path := _session_path(session_id)
		var previous := {} if _matches_journal_free_write(previous_path) else _read_json(previous_path, MAX_SESSION_BYTES)
		if not previous.is_empty():
			checkpoint_error = ProjectChangeJournal.validate_records(previous.get("project_changes", []))
			if not checkpoint_error.is_empty(): return {"success": false, "error": "Existing project-edit recovery is corrupt; its bytes were preserved."}
			var project_records: Array = session.get("project_changes", []).duplicate(true)
			var project_incoming := {}
			for record in project_records: project_incoming[record["id"]] = record
			for record in previous.get("project_changes", []):
				if not project_incoming.has(record["id"]): project_records.append(record)
				elif not ProjectChangeJournal.immutable_matches(record, project_incoming[record["id"]]): return {"success": false, "error": "An immutable project-edit checkpoint changed; the saved bytes were preserved."}
			checkpoint_error = ProjectChangeJournal.validate_records(project_records)
			if not checkpoint_error.is_empty(): return {"success": false, "error": checkpoint_error}
			session = session.duplicate()
			session["project_changes"] = project_records
			checkpoint_error = ScriptChangeJournal.validate_records(previous.get("script_changes", []))
			if not checkpoint_error.is_empty():
				return {"success": false, "error": "Existing script-change recovery is corrupt; its bytes were preserved."}
			var merged: Array = session.get("script_changes", []).duplicate(true)
			var incoming := {}
			for record in merged:
				incoming[record["id"]] = record
			for record in previous.get("script_changes", []):
				if not incoming.has(record["id"]):
					merged.append(record)
				else:
					for field in ["filepath", "existed", "old_content", "new_content", "old_hash", "new_hash"]:
						if incoming[record["id"]][field] != record[field]:
							return {"success": false, "error": "An immutable script-change checkpoint changed; the saved bytes were preserved."}
			checkpoint_error = ScriptChangeJournal.validate_records(merged)
			if not checkpoint_error.is_empty():
				return {"success": false, "error": checkpoint_error}
			session["script_changes"] = merged
	var sanitized := _sanitize_session(session, true)
	if sanitized.is_empty():
		return {"success": false, "error": "Session data is invalid."}
	if sanitized.has("error"):
		return {"success": false, "error": sanitized["error"]}
	var packed := _pack_images(sanitized)
	var image_error := _image_records_storage_error(packed["image_records"])
	if not image_error.is_empty():
		return {"success": false, "error": image_error}
	if not _ensure_storage_directory():
		return {"success": false, "error": "Could not create the session storage directory."}
	var payload := _fit_session_payload(sanitized, packed)
	if payload.is_empty():
		return {"success": false, "error": "Conversation exceeds the bounded local storage limit."}
	var session_path := _session_path(str(sanitized["id"]))
	var write_error := _atomic_write_json_payload(session_path, payload)
	if not write_error.is_empty():
		return {"success": false, "error": write_error}

	var index := _load_index()
	var summaries: Array = index.get("sessions", [])
	var summary := _session_summary(sanitized)
	var replaced := false
	var removed_ids := PackedStringArray()
	for entry_index in range(summaries.size()):
		if str(summaries[entry_index].get("id", "")) == str(sanitized["id"]):
			summaries[entry_index] = summary
			replaced = true
			break
	if not replaced:
		summaries.append(summary)
	summaries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.get("updated_at", 0.0)) > float(b.get("updated_at", 0.0)))
	while summaries.size() > MAX_SESSIONS:
		var removed: Dictionary = summaries.pop_back()
		removed_ids.append(str(removed.get("id", "")))
	index["sessions"] = summaries
	if make_active:
		index["active_session_id"] = sanitized["id"]
	write_error = _atomic_write_json(_index_path, index)
	if not write_error.is_empty():
		if not replaced:
			if not _remove_session_file(str(sanitized["id"])):
				write_error += " The unindexed session file could not be removed."
		return {"success": false, "error": write_error}
	var cleanup_failures := PackedStringArray()
	for removed_id in removed_ids:
		if not _remove_session_file(removed_id):
			cleanup_failures.append(removed_id)
	_last_journal_free_write.clear()
	if sanitized["script_changes"].is_empty() and sanitized["project_changes"].is_empty() and sanitized["id"] not in removed_ids:
		_last_journal_free_write = {"path": session_path, "size": payload.size(), "digest": _payload_digest(payload)}
	var result := {"success": true, "session": sanitized}
	if not cleanup_failures.is_empty():
		result["warning"] = "Some expired session files could not be removed. Delete All will retry cleanup."
	return result


func list_sessions() -> Array:
	var index := _load_index()
	var sessions: Array = index.get("sessions", [])
	return sessions.duplicate(true)


func load_session(session_id: String) -> Dictionary:
	if not _valid_session_id(session_id):
		return {}
	var data := _read_json(_session_path(session_id), MAX_SESSION_BYTES)
	if data.is_empty() or int(data.get("schema_version", 0)) != SCHEMA_VERSION:
		return {}
	if str(data.get("project_hash", "")) != _project_hash or str(data.get("id", "")) != session_id:
		return {}
	return _sanitize_session(_unpack_images(data))


func load_active_session() -> Dictionary:
	var active_id := str(_load_index().get("active_session_id", ""))
	return load_session(active_id) if not active_id.is_empty() else {}


func set_active_session(session_id: String) -> bool:
	if not session_id.is_empty() and load_session(session_id).is_empty():
		return false
	var index := _load_index()
	index["active_session_id"] = session_id
	if not _atomic_write_json(_index_path, index).is_empty():
		return false
	if _last_journal_free_write.get("path", "") != _session_path(session_id):
		_last_journal_free_write.clear()
	return true


func delete_session(session_id: String) -> Dictionary:
	if not _valid_session_id(session_id):
		return {"committed": false, "cleanup_complete": false, "error": "Invalid session ID."}
	var index := _load_index()
	var absolute_path := ProjectSettings.globalize_path(_session_path(session_id))
	var tombstone_path := absolute_path + ".delete"
	DirAccess.remove_absolute(tombstone_path)
	var had_file := FileAccess.file_exists(absolute_path)
	if had_file and DirAccess.rename_absolute(absolute_path, tombstone_path) != OK:
		return {"committed": false, "cleanup_complete": false, "error": "Could not prepare the session for deletion."}
	var sessions: Array = index.get("sessions", [])
	sessions = sessions.filter(func(entry): return str(entry.get("id", "")) != session_id)
	index["sessions"] = sessions
	if str(index.get("active_session_id", "")) == session_id:
		index["active_session_id"] = ""
	if not _atomic_write_json(_index_path, index).is_empty():
		if had_file:
			DirAccess.rename_absolute(tombstone_path, absolute_path)
		return {"committed": false, "cleanup_complete": false, "error": "Could not update the session index."}
	if _last_journal_free_write.get("path", "") == _session_path(session_id):
		_last_journal_free_write.clear()
	var cleanup_complete := _remove_session_file(session_id)
	return {
		"committed": true,
		"cleanup_complete": cleanup_complete,
		"error": "" if cleanup_complete else "The conversation was deleted from History, but some local recovery files could not be removed."
	}


func delete_all_sessions() -> Dictionary:
	if not _atomic_write_json(_index_path, _empty_index()).is_empty():
		return {"committed": false, "cleanup_complete": false, "error": "Could not clear the session index."}
	_last_journal_free_write.clear()
	var cleanup_complete := _remove_all_session_artifacts()
	return {
		"committed": true,
		"cleanup_complete": cleanup_complete,
		"error": "" if cleanup_complete else "History was cleared, but some local session artifacts could not be removed."
	}


func storage_root() -> String:
	return _storage_root


func _sanitize_session(raw: Dictionary, for_save: bool = false) -> Dictionary:
	var session_id := str(raw.get("id", ""))
	if not _valid_session_id(session_id):
		return {}
	var events: Array = []
	var raw_events = raw.get("events", [])
	var was_truncated := bool(raw.get("truncated", false)) or _requires_truncation(raw)
	# save_session has already validated both incoming and merged journals.
	var checkpoints_valid := for_save or ScriptChangeJournal.validate_records(raw.get("script_changes", [])).is_empty()
	var project_checkpoints_valid := for_save or ProjectChangeJournal.validate_records(raw.get("project_changes", [])).is_empty()
	was_truncated = was_truncated or not checkpoints_valid or not project_checkpoints_valid
	var checked_inline_files := {}
	for collection_name in HISTORY_COLLECTIONS:
		var collection = raw.get(collection_name, [])
		if typeof(collection) != TYPE_ARRAY:
			if for_save:
				return {}
			was_truncated = true
			continue
		for item in collection:
			if _invalid_text_context(item, collection_name == "events", checked_inline_files):
				if for_save:
					return {"error": "Invalid file attachments or references; conversation was not saved."}
				was_truncated = true
			if typeof(item) == TYPE_DICTIONARY and item.has("images") and (typeof(item["images"]) != TYPE_ARRAY or not ImageAttachments.validate_images(item["images"]).is_empty()):
				if for_save:
					return {"error": "Invalid image data; conversation was not saved."}
				was_truncated = true
	if typeof(raw_events) == TYPE_ARRAY:
		var start := maxi(0, raw_events.size() - MAX_EVENTS)
		for index in range(start, raw_events.size()):
			var event := _sanitize_event(raw_events[index], for_save)
			if not event.is_empty():
				events.append(event)
	var continuation := _sanitize_continuation(raw.get("continuation", []), for_save)
	var usage := _sanitize_usage(raw.get("usage", {}))
	var tasks := TaskUtils.sanitize_tasks(raw.get("tasks", []))
	return {
		"schema_version": SCHEMA_VERSION,
		"project_hash": _project_hash,
		"id": session_id,
		"title": _bounded_text(str(raw.get("title", "New conversation")), 120),
		"created_at": float(raw.get("created_at", Time.get_unix_time_from_system())),
		"updated_at": float(raw.get("updated_at", Time.get_unix_time_from_system())),
		"mode": clampi(int(raw.get("mode", 1)), 0, 1),
		"provider": _bounded_text(str(raw.get("provider", "")), 64),
		"model": _bounded_text(str(raw.get("model", "")), 160),
		"clean": bool(raw.get("clean", true)),
		"resumable": bool(raw.get("resumable", true)),
		"events": events,
		"continuation": continuation,
		"usage": usage,
		"tasks": tasks,
		"script_changes": raw.get("script_changes", []).duplicate(true) if checkpoints_valid else [],
		"project_changes": raw.get("project_changes", []).duplicate(true) if project_checkpoints_valid else [],
		"changed_file_count": maxi(0, int(raw.get("changed_file_count", 0))),
		"last_prompt": _bounded_text(str(raw.get("last_prompt", "")), 240),
		"truncated": was_truncated or events.size() < (raw_events.size() if typeof(raw_events) == TYPE_ARRAY else 0)
	}


func _invalid_text_context(item, is_event: bool, checked_inline_files: Dictionary) -> bool:
	if item is Dictionary and TextAttachments.Manager.has_private_message_fields(item):
		return true
	if item is Dictionary and item.has(FileReferences.FIELD) and (not is_event \
			or item.get("type") != "message" or item.get("kind") != "user" \
			or not FileReferences.valid_records(item[FileReferences.FIELD])):
		return true
	if typeof(item) != TYPE_DICTIONARY or (not item.has("script_references") and not item.has("text_attachments")):
		return false
	var user_owned: bool = item.get("type") == "message" and item.get("kind") == "user" if is_event else item.get("role") == "user"
	if item.has("text_attachments") and typeof(item.get("text" if is_event else "content")) != TYPE_STRING:
		return true
	var references = item.get("script_references", [])
	if not user_owned or not ScriptReferences.validate_references(references).is_empty():
		return true
	var files = item.get("text_attachments", [])
	var key := _inline_files_key(files, references.size())
	if not key.is_empty() and checked_inline_files.has(key):
		return false
	if not TextAttachments.validate(files, references).is_empty():
		return true
	if not key.is_empty() and checked_inline_files.size() < MAX_EVENTS + MAX_CONTINUATION_MESSAGES:
		checked_inline_files[key] = true
	return false


func _inline_files_key(files: Variant, reference_count: int) -> Array:
	# Visible events and continuation repeat the same inline file contents.
	# Reuse successful validation only for exact names, contents and slot
	# counts in this call. Other receipt shapes always use the validator.
	if not files is Array or files.is_empty() or files.size() + reference_count > TextAttachments.MAX_FILES:
		return []
	var key: Array = [reference_count]
	for file in files:
		if not file is Dictionary or file.size() != 2 or not file.get("name") is String \
				or not file.get("content") is String or file["name"].length() > 512 \
				or file["content"].length() > TextAttachments.MAX_BYTES:
			return []
		key.append(file["name"])
		key.append(file["content"])
	return key


func _copy_text_context(source: Dictionary, target: Dictionary, validated: bool) -> void:
	if source.has("script_references"):
		target["script_references"] = ScriptReferences.sanitize_references(source["script_references"])
	if source.has("text_attachments") and (validated or TextAttachments.validate(source["text_attachments"], target.get("script_references", [])).is_empty()):
		target["text_attachments"] = source["text_attachments"].duplicate(true)
		# Godot parses JSON numbers as floats. Restore the validated counts
		# to their canonical integer types for UI and provider projections.
		for file in target["text_attachments"]:
			if file.has("lines"):
				file["lines"] = int(file["lines"])
			if file.has("bytes"):
				file["bytes"] = int(file["bytes"])


func _sanitize_event(raw, context_validated: bool = false) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		return {}
	var event_type := str(raw.get("type", ""))
	var event := {"type": event_type}
	if event_type != "message":
		event["timestamp"] = float(raw.get("timestamp", Time.get_unix_time_from_system()))
	match event_type:
		"startup_check":
			var id = raw.get("id")
			var turn = raw.get("turn_id")
			if id is String and id.length() == 32 and id.is_valid_hex_number(false) and id == id.to_lower() \
				and typeof(turn) in [TYPE_INT, TYPE_FLOAT] and is_finite(float(turn)) and turn == floorf(turn) and turn > 0 and turn <= 9007199254740991:
				event["id"] = id
				event["turn_id"] = int(turn)
			var status := str(raw.get("status", "blocked"))
			event["status"] = status if status in preload("res://addons/orca/scripts/startup_verification.gd").STATUSES else "inconclusive"
			event["reason"] = _bounded_text(str(raw.get("reason", "")), 512)
			event["reason_code"] = "unsaved_editor_state" if event["status"] == "blocked" and raw.get("reason_code") == "unsaved_editor_state" else ""
			event["scene_path"] = _bounded_text(str(raw.get("scene_path", "")), 512)
			event["changed_file_count"] = clampi(int(raw.get("changed_file_count", 0)), 0, 32)
			event["scope"] = "startup_only"
			return event
		"message":
			event["sender"] = _bounded_text(str(raw.get("sender", "")), 40)
			event["kind"] = str(raw.get("kind", "assistant")) if str(raw.get("kind", "")) in ["user", "assistant", "error", "status"] else "status"
			var text := str(raw.get("text", ""))
			if event["kind"] != "user":
				text = _redact_message_ids(text)
			event["text"] = _bounded_text(text, MAX_MESSAGE_CHARS)
			event.merge(sanitize_message_time(raw))
			event["mode"] = clampi(int(raw.get("mode", 1)), 0, 1)
			event["completion"] = str(raw.get("completion", "complete"))
			if event["kind"] == "assistant":
				var attribution := ResponseAttribution.sanitize(raw.get("attribution", {}))
				if not attribution.is_empty():
					event["attribution"] = attribution
					event["mode"] = attribution["mode"]
			if event["kind"] == "user" and typeof(raw.get("images")) == TYPE_ARRAY:
				event["images"] = _sanitize_images(raw["images"])
			if event["kind"] == "user":
				_copy_text_context(raw, event, context_validated)
				if raw.has(FileReferences.FIELD) and (context_validated or FileReferences.valid_records(raw[FileReferences.FIELD])):
					event[FileReferences.FIELD] = FileReferences.receipts(raw[FileReferences.FIELD])
			return event
		"tool":
			var id := str(raw.get("id", ""))
			event["id"] = _bounded_text(id, 160) if _redact_message_ids(id) == id else TextAttachments.Manager.new_activity_id()
			event["duration_ms"] = maxi(0, int(raw.get("duration_ms", 0)))
			var name: Variant = raw.get("name")
			if not _valid_activity_name(name):
				event.merge({"name": "unknown", "arguments": {}, "outcome": "failed", "summary": ""})
				return event
			event["name"] = name
			var raw_arguments: Variant = raw.get("arguments", {})
			var arguments := _sanitize_tool_arguments(raw_arguments, name)
			for key in arguments.keys():
				# Check the original string so a handle straddling a field's
				# clipping boundary cannot leave a partial handle behind.
				var value: Variant = raw_arguments.get(key)
				if value is String and _redact_message_ids(value) != value:
					arguments.erase(key)
			event["arguments"] = arguments
			var outcome := str(raw.get("outcome", "completed"))
			if outcome in CardHeader.ACTIVITY_BADGES: outcome = "failed"
			event["outcome"] = _bounded_text(outcome, 32) if _redact_message_ids(outcome) == outcome else "failed"
			if event["name"] in [TextAttachments.Manager.NAME, FileReferences.TOOL] or event["name"] in IsolatedJob.TOOL_NAMES:
				if not TextAttachments.Manager.valid_activity_id(event["id"]):
					event["id"] = TextAttachments.Manager.new_activity_id()
				if event["name"] in IsolatedJob.TOOL_NAMES:
					event["summary"] = IsolatedJob.HISTORY_SUMMARY
					if event["name"] == IsolatedJob.IMPORT and event["outcome"] in ["applied", "applied_recovery", "asset_copied"]:
						event["outcome"] = "completed"
					if event["outcome"] not in ["running", "completed", "failed", "rejected", "cancelled", "limited", "uncertain"]:
						event["outcome"] = "failed"
				else:
					event["summary"] = FileReferences.EXPIRED_ACTIVITY if event["name"] == FileReferences.TOOL else TextAttachments.Manager.EXPIRED_ERROR
				return event
			event["summary"] = _bounded_text(_redact_message_ids(str(raw.get("summary", ""))), MAX_SUMMARY_CHARS)
			var detail := activity_detail(name, event["outcome"])
			if not detail.is_empty() and raw.get("activity_detail") == detail:
				event["activity_detail"] = detail
			if outcome == "failed" and name in ["propose_scene_changes", "propose_sprite_texture_change"]:
				var failure = raw.get("scene_failure")
				if failure is String and SceneProposal.PREPARATION_FAILURE_MESSAGES.has(failure):
					event["scene_failure"] = failure
					event["summary"] = SceneProposal.PREPARATION_FAILURE_MESSAGES[failure]
				var operation = raw.get("scene_operation")
				if operation is String and SceneProposal.OPERATION_TITLES.has(operation):
					event["scene_operation"] = operation
			if event["name"] in ["inspect_mcp", "blender_workspace", "blender_session"]:
				event["summary"] = ("Live Blender operation completed." if event["outcome"] == "completed" else "Live Blender operation did not complete.") if event["name"] == "blender_session" else "MCP inspection completed." if event["outcome"] == "completed" else "MCP inspection did not complete."
				return event
			if event["name"] == "verify_game_run" and raw.get("verification_status") in ["passed", "failed", "pending", "inconclusive", "unverified"]:
				event["verification_status"] = raw["verification_status"]
			var open_path := str(raw.get("open_path", ""))
			event["open_path"] = _bounded_text(open_path, 512) if _redact_message_ids(open_path) == open_path else ""
			event["open_line"] = maxi(1, int(raw.get("open_line", 1)))
			event["open_column"] = maxi(1, int(raw.get("open_column", 1)))
			var help_topic := str(raw.get("help_topic", ""))
			if _is_safe_help_topic(help_topic) and _redact_message_ids(help_topic) == help_topic:
				event["help_topic"] = help_topic
			return event
		"change":
			if raw.get("kind") == "external_text":
				event.merge({"id": _bounded_text(str(raw.get("id", "")), 160), "kind": "external_text", "summary": "Save outside project", "status": _bounded_text(str(raw.get("status", "")), 32)})
				return event
			for field in ["id", "filepath", "kind", "summary", "status", "validation_message", "resolution_message"]:
				event[field] = _bounded_text(str(raw.get(field, "")), MAX_SUMMARY_CHARS if field in ["validation_message", "resolution_message"] else 256)
			var changed = raw.get("changed_file_paths")
			if event["kind"] in ["local_asset", "project_files"] and changed is Array and changed.size() <= (4 if event["kind"] == "local_asset" else 64):
				event["changed_file_paths"] = changed.filter(func(path): return path is String and path.length() <= 512 \
					and path.begins_with("res://") and not path.ends_with("/") and path.simplify_path() == path \
					and not path.contains("\n") and not path.contains("\r") and not path.contains("\t"))
			event["additions"] = maxi(0, int(raw.get("additions", 0)))
			event["deletions"] = maxi(0, int(raw.get("deletions", 0)))
			event["existed"] = bool(raw.get("existed", false))
			if typeof(raw.get("checkpoint_id")) == TYPE_STRING and (ScriptChangeJournal._valid_id(raw["checkpoint_id"]) or ProjectChangeJournal.valid_id(raw["checkpoint_id"])):
				event["checkpoint_id"] = raw["checkpoint_id"]
			return event
	return {}


static func sanitize_message_time(message: Dictionary) -> Dictionary:
	var raw_time = message.get("timestamp")
	if typeof(raw_time) not in [TYPE_INT, TYPE_FLOAT]:
		return {}
	var seconds := float(raw_time)
	if not is_finite(seconds) or seconds <= 0.0 or seconds >= MAX_MESSAGE_TIMESTAMP:
		return {}
	var recorded := {"timestamp": seconds}
	var raw_offset = message.get("utc_offset_minutes")
	if message.get("kind") in ["user", "assistant"] and typeof(raw_offset) in [TYPE_INT, TYPE_FLOAT]:
		var minutes := float(raw_offset)
		if absf(minutes) <= 24 * 60 and minutes == floorf(minutes):
			recorded["utc_offset_minutes"] = int(minutes)
	return recorded


func _valid_activity_name(name: Variant) -> bool:
	return name is String and not name.is_empty() and name != "unknown" and name.length() <= 80 \
		and ("_" + name.replace("-", "_")).is_valid_ascii_identifier() and _redact_message_ids(name) == name


static func activity_detail(tool_name: String, outcome: String) -> String:
	# Display metadata only. Never recover live evidence or a retry from History.
	if tool_name == "inspect_editor_scene" and outcome == "completed": return "confirmed_absent"
	if tool_name == "discover_dependencies" and outcome == "completed": return "successful_retry"
	if tool_name == "propose_scene_changes" and outcome == "failed": return "unsupported_operation"
	return ""


static func lookup_arguments(raw: Dictionary, tool_name: String) -> Dictionary:
	var result := {}
	if raw.get("filepath") is String:
		result["filepath"] = raw["filepath"].left(512)
	if tool_name == "read_gdscript_function":
		if raw.get("function_name") is String:
			result["function_name"] = raw["function_name"].left(128)
		if ToolNumbers.is_safe_integer(raw.get("start_line_hint")) and raw["start_line_hint"] > 0:
			result["start_line_hint"] = int(raw["start_line_hint"])
		if raw.get("include_documentation") is bool:
			result["include_documentation"] = raw["include_documentation"]
	elif tool_name == "discover_dependencies":
		if raw.get("direction") in ["forward", "reverse"]:
			result["direction"] = raw["direction"]
		if ToolNumbers.is_safe_integer(raw.get("max_depth")):
			result["max_depth"] = clampi(int(raw["max_depth"]), 1, 3)
		if ToolNumbers.is_safe_integer(raw.get("max_results")):
			result["max_results"] = clampi(int(raw["max_results"]), 1, 100)
	return result


func _sanitize_tool_arguments(raw, tool_name: String = "") -> Dictionary:
	if tool_name in ["inspect_attachment", FileReferences.TOOL] or tool_name in IsolatedJob.TOOL_NAMES: return {}
	if tool_name in ["inspect_mcp", "blender_workspace", "blender_session", "import_local_asset", "save_external_text"]:
		return {}
	if typeof(raw) != TYPE_DICTIONARY:
		return {}
	var result := {}
	if tool_name == "inspect_animation":
		return preload("res://addons/orca/scripts/animation_inspector.gd").history_arguments(raw)
	if tool_name in ["find_project_symbols", "find_symbol_references"]:
		for key in ["query", "symbol", "path"]:
			if typeof(raw.get(key)) == TYPE_STRING:
				result[key] = _bounded_text(str(raw[key]), 512 if key == "path" else 128)
		if typeof(raw.get("kind")) == TYPE_STRING and raw["kind"] in ["auto", "class", "function", "signal", "member", "constant", "enum"]:
			result["kind"] = raw["kind"]
		if typeof(raw.get("max_results")) in [TYPE_INT, TYPE_FLOAT]:
			var limit := float(raw["max_results"])
			if is_finite(limit) and limit == floorf(limit):
				result["max_results"] = int(clampf(limit, 1, 100))
		if typeof(raw.get("include_declarations")) == TYPE_BOOL:
			result["include_declarations"] = raw["include_declarations"]
		return result
	if tool_name == "inspect_editor_scene":
		if typeof(raw.get("scope")) == TYPE_STRING and str(raw["scope"]) in ["selection", "scene", "subtree"]:
			result["scope"] = raw["scope"]
		for key in ["node_path", "scene_path"]:
			if typeof(raw.get(key)) == TYPE_STRING:
				result[key] = _bounded_text(str(raw[key]), 512)
		for bounds in [["max_nodes", 1, 120], ["max_depth", 0, 16], ["max_properties_per_node", 0, 32]]:
			# JSON restoration can represent integral limits as floats. This is
			# display metadata only; live limits also require in-range integers.
			if typeof(raw.get(bounds[0])) in [TYPE_INT, TYPE_FLOAT]:
				var limit := float(raw[bounds[0]])
				if is_finite(limit) and limit == floorf(limit):
					result[bounds[0]] = int(clampf(limit, bounds[1], bounds[2]))
		if typeof(raw.get("include_properties")) == TYPE_BOOL:
			result["include_properties"] = raw["include_properties"]
		return result
	if tool_name == "request_work_mode":
		return result
	if tool_name in ["read_project_skill", "read_project_skill_file"]:
		if typeof(raw.get("name")) == TYPE_STRING:
			result["name"] = _bounded_text(str(raw["name"]), 128)
		if tool_name == "read_project_skill_file" and typeof(raw.get("relative_path")) == TYPE_STRING: result["relative_path"] = _bounded_text(str(raw["relative_path"]), 256)
		return result
	if tool_name == "inspect_godot_api":
		for key in ["class_name", "member_name"]:
			if typeof(raw.get(key)) == TYPE_STRING:
				result[key] = _bounded_text(str(raw[key]), 256)
		if typeof(raw.get("member_kind")) == TYPE_STRING and str(raw["member_kind"]) in ["auto", "method", "property", "signal", "constant", "enum"]:
			result["member_kind"] = raw["member_kind"]
		if typeof(raw.get("include_inherited")) == TYPE_BOOL:
			result["include_inherited"] = raw["include_inherited"]
		return result
	if tool_name in ["read_gdscript_function", "discover_dependencies"]:
		return lookup_arguments(raw, tool_name)
	if tool_name == "inspect_scene":
		for field in ["node_path", "property_filter"]:
			if typeof(raw.get(field)) == TYPE_STRING: result[field] = _bounded_text(str(raw[field]), 512 if field == "node_path" else 128)
		if typeof(raw.get("scope")) == TYPE_STRING and raw["scope"] in ["scene", "node", "subtree"]: result["scope"] = raw["scope"]
		if typeof(raw.get("max_depth")) in [TYPE_INT, TYPE_FLOAT] and is_finite(float(raw["max_depth"])) and float(raw["max_depth"]) == floorf(float(raw["max_depth"])): result["max_depth"] = int(clampf(float(raw["max_depth"]), 0, 16))
	if tool_name == "list_directory" and typeof(raw.get("include_sidecars")) == TYPE_BOOL: result["include_sidecars"] = raw["include_sidecars"]
	var keys := ["filepath", "path", "scene_path", "setting_path", "query", "pattern", "file_glob", "start_line", "end_line", "case_sensitive", "max_results", "include_properties", "max_nodes", "max_properties_per_node"]
	for key in keys:
		if not raw.has(key):
			continue
		var value = raw[key]
		if typeof(value) == TYPE_STRING:
			var limit := 512
			if key == "name" or key == "function_name":
				limit = 128
			elif key in ["class_name", "member_name", "member_kind", "direction"]:
				limit = 256
			result[key] = _bounded_text(value, limit)
		elif typeof(value) in [TYPE_INT, TYPE_FLOAT, TYPE_BOOL]:
			result[key] = value
	return result


func _is_safe_help_topic(topic: String) -> bool:
	if topic.is_empty() or topic.length() > MAX_HELP_TOPIC_CHARS or topic.contains("\n") or topic.contains("\r") or topic.contains("\t"):
		return false
	var parts := topic.split(":", true)
	if parts.is_empty() or parts[0] not in HELP_TOPIC_PREFIXES:
		return false
	var expected_parts := 2 if parts[0] == "class_name" else 3
	if parts.size() != expected_parts:
		return false
	for index in range(1, parts.size()):
		if str(parts[index]).is_empty():
			return false
	return true


func _sanitize_continuation(raw, context_validated: bool = false) -> Array:
	var result: Array = []
	if typeof(raw) != TYPE_ARRAY:
		return result
	var start := maxi(0, raw.size() - MAX_CONTINUATION_MESSAGES)
	for index in range(start, raw.size()):
		var message = raw[index]
		if typeof(message) != TYPE_DICTIONARY:
			continue
		var role := str(message.get("role", ""))
		if role not in ["user", "assistant"] or typeof(message.get("content")) != TYPE_STRING:
			continue
		var text: String = message["content"]
		result.append({"role": role, "content": _bounded_text(_redact_message_ids(text) if role == "assistant" else text, MAX_MESSAGE_CHARS)})
		if role == "user" and typeof(message.get("images")) == TYPE_ARRAY:
			result.back()["images"] = _sanitize_images(message["images"])
		if role == "user":
			_copy_text_context(message, result.back(), context_validated)
	return result


func _redact_message_ids(text: String) -> String:
	var redacted := ImageAttachments.redact_source_ids(text)
	# File reference and job IDs require an underscore.
	return IsolatedJob.redact_ids(FileReferences.redact_ids(redacted)) if redacted.contains("_") else redacted


func _sanitize_usage(raw) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		return {}
	return {
		"model": _bounded_text(str(raw.get("model", "")), 160),
		"context_tokens": maxi(0, int(raw.get("context_tokens", 0))),
		"context_limit": maxi(0, int(raw.get("context_limit", 0))),
		"input_tokens": maxi(0, int(raw.get("input_tokens", 0))),
		"output_tokens": maxi(0, int(raw.get("output_tokens", 0))),
		"cached_tokens": maxi(0, int(raw.get("cached_tokens", 0))),
		"cost_usd": maxf(0.0, float(raw.get("cost_usd", 0.0))),
		"usage_complete": bool(raw.get("usage_complete", true)),
		"cost_available": bool(raw.get("cost_available", false)),
		"cost_complete": bool(raw.get("cost_complete", true)),
		"cost_estimated": bool(raw.get("cost_estimated", false)),
		"completed_requests": maxi(0, int(raw.get("completed_requests", 0)))
	}


func _fit_session(session: Dictionary) -> Dictionary:
	var fitted := session.duplicate(true)
	_fit_session_payload(fitted, _pack_images(fitted))
	return fitted


func _fit_session_payload(session: Dictionary, packed: Dictionary) -> PackedByteArray:
	var fields := packed.keys()
	fields.sort()
	var members := {}
	var rows := {}
	# The root braces and newlines, plus one comma and newline between fields.
	var payload_bytes := 4 + 2 * (fields.size() - 1)
	for field in fields:
		if field in HISTORY_COLLECTIONS:
			var entries: Array[PackedByteArray] = []
			for entry in packed[field]:
				# Let Godot escape the row and indent it at its on-disk depth.
				var encoded := _json_fragment({"": [entry]}, "{\n  \"\": [\n", "\n  ]\n}")
				if encoded.is_empty():
					return PackedByteArray()
				payload_bytes += encoded.size()
				entries.append(encoded)
			rows[field] = entries
			members[field] = _json_member(field, [])
			if not entries.is_empty():
				# Opening newline, separators, then newline and closing indent.
				payload_bytes += 4 + 2 * (entries.size() - 1)
		else:
			members[field] = _json_member(field, packed[field])
		if members[field].is_empty():
			return PackedByteArray()
		payload_bytes += members[field].size()

	var starts := {}
	if payload_bytes > MAX_SESSION_BYTES:
		payload_bytes = _trim_session(session, packed, rows, starts, payload_bytes)
		if payload_bytes > MAX_SESSION_BYTES:
			return PackedByteArray()
		members["truncated"] = _json_member("truncated", true)
		if starts.has("image_records"):
			members["image_records"] = _json_member("image_records", packed["image_records"])

	var payload := "{\n".to_utf8_buffer()
	var separator := ",\n".to_utf8_buffer()
	var end_array := "\n  ]".to_utf8_buffer()
	for index in fields.size():
		var field: String = fields[index]
		if index > 0:
			payload.append_array(separator)
		var entries: Array = rows.get(field, [])
		if entries.is_empty():
			payload.append_array(members[field])
			continue
		payload.append_array(("  \"%s\": [\n" % field).to_utf8_buffer())
		var start: int = starts.get(field, 0)
		for row_index in range(start, entries.size()):
			if row_index > start:
				payload.append_array(separator)
			payload.append_array(entries[row_index])
		payload.append_array(end_array)
	payload.append_array("\n}".to_utf8_buffer())
	# If the engine's pretty-print layout changes, don't publish a payload
	# whose measured and actual bytes disagree.
	return payload if payload.size() == payload_bytes else PackedByteArray()


func _trim_session(session: Dictionary, packed: Dictionary, rows: Dictionary, starts: Dictionary, payload_bytes: int) -> int:
	# Each eviction changes one entry, the truncation flag and image IDs
	# whose latest reference was removed. Keep the first eviction even
	# when the flag change alone would fit.
	var last_image_use := {}
	var row_index := 0
	for field in HISTORY_COLLECTIONS:
		for entry in packed[field]:
			for id in entry.get("image_ids", []):
				last_image_use[id] = row_index
			row_index += 1

	# Packing uses the last occurrence of each image ID. While trimming
	# continuation, the last visible event can become its source again.
	var retained_event_images := {}
	var events: Array = session["events"]
	if not events.is_empty():
		for record in events.back().get("images", []):
			retained_event_images[record["id"]] = record

	var records: Dictionary = packed["image_records"]
	var flag_delta := _json_bytes(true) - _json_bytes(packed["truncated"])
	var collection_start := 0
	for name in HISTORY_COLLECTIONS:
		var collection: Array = packed[name]
		var entries: Array = rows[name]
		var dropped := 0
		while payload_bytes > MAX_SESSION_BYTES and dropped + 1 < collection.size():
			var entry: Dictionary = collection[dropped]
			payload_bytes += flag_delta - entries[dropped].size() - 2
			flag_delta = 0
			for id in entry.get("image_ids", []):
				if last_image_use.get(id, -1) == collection_start + dropped:
					last_image_use.erase(id)
					payload_bytes -= _evict_packed_image(records, id, retained_event_images.get(id, {}))
					starts["image_records"] = true
			dropped += 1
		if dropped > 0:
			starts[name] = dropped
			session[name] = session[name].slice(dropped)
		collection_start += collection.size()
	session["truncated"] = true
	return payload_bytes + flag_delta


func _json_member(key: String, value: Variant) -> PackedByteArray:
	return _json_fragment({key: value}, "{\n", "\n}")


func _json_fragment(wrapper: Dictionary, prefix: String, suffix: String) -> PackedByteArray:
	var encoded := JSON.stringify(wrapper, JSON_INDENT)
	if not encoded.begins_with(prefix) or not encoded.ends_with(suffix):
		return PackedByteArray()
	var bytes := encoded.to_utf8_buffer()
	# The wrapper delimiters are ASCII, so their character and byte sizes match.
	return bytes.slice(prefix.length(), bytes.size() - suffix.length())


func _evict_packed_image(records: Dictionary, id: String, fallback: Dictionary) -> int:
	var before := {id: records[id]}
	var after := {}
	if not fallback.is_empty():
		# The replacement can make the image table larger.
		records[id] = fallback
		after[id] = fallback
	else:
		if records.size() > 1:
			# The image table stays nonempty. Measure one member and its
			# separator at the same indent depth as the packed records.
			before[""] = null
			after[""] = null
		records.erase(id)
	return _json_bytes({"": before}) - _json_bytes({"": after})


func _json_bytes(value: Variant) -> int:
	return JSON.stringify(value, JSON_INDENT).to_utf8_buffer().size()


func _sanitize_images(raw: Array) -> Array:
	var images: Array = []
	for record in raw.slice(0, ImageAttachments.MAX_IMAGES):
		var sanitized := ImageAttachments.sanitize_record(record)
		if not sanitized.is_empty():
			images.append(sanitized)
	return images


func _pack_images(session: Dictionary) -> Dictionary:
	var packed := session.duplicate(true)
	var records := {}
	for collection in [packed.get("events", []), packed.get("continuation", [])]:
		for item in collection:
			if not item.has("images"):
				continue
			var ids: Array = []
			for record in item["images"]:
				records[record["id"]] = record
				ids.append(record["id"])
			item.erase("images")
			item["image_ids"] = ids
	packed["image_records"] = records
	return packed


func _unpack_images(session: Dictionary) -> Dictionary:
	var unpacked := session.duplicate(true)
	var raw_records = unpacked.get("image_records", {})
	var records := {}
	var byte_count := 0
	if typeof(raw_records) == TYPE_DICTIONARY:
		for key in raw_records:
			if records.size() >= ImageAttachments.MAX_SESSION_IMAGES:
				break
			var record := ImageAttachments.sanitize_record(raw_records[key])
			if record.is_empty() or record["id"] != key:
				continue
			byte_count += Marshalls.base64_to_raw(record["data"]).size()
			if byte_count > ImageAttachments.MAX_SESSION_IMAGE_BYTES:
				break
			records[key] = record
	for collection in [unpacked.get("events", []), unpacked.get("continuation", [])]:
		if typeof(collection) != TYPE_ARRAY:
			continue
		for item in collection:
			if typeof(item) != TYPE_DICTIONARY or not item.has("image_ids"):
				continue
			item["images"] = []
			var ids = item["image_ids"]
			if typeof(ids) != TYPE_ARRAY or ids.size() > ImageAttachments.MAX_IMAGES:
				unpacked["truncated"] = true
				continue
			for id in ids:
				if typeof(id) == TYPE_STRING and records.has(id):
					item["images"].append(records[id])
				else:
					unpacked["truncated"] = true
	return unpacked


func image_storage_error(session: Dictionary, additions: Array = []) -> String:
	var records: Dictionary = _pack_images(session).get("image_records", {})
	for image in additions:
		records[image["id"]] = image
	return _image_records_storage_error(records)


func _image_records_storage_error(records: Dictionary) -> String:
	var bytes := 0
	for record in records.values():
		bytes += ceili(str(record.get("data", "")).length() * 3.0 / 4.0)
	if records.size() > ImageAttachments.MAX_SESSION_IMAGES or bytes > ImageAttachments.MAX_SESSION_IMAGE_BYTES:
		return "This conversation has reached its image storage limit (32 images / 8 MiB). Start a new conversation."
	return ""


func _session_summary(session: Dictionary) -> Dictionary:
	return {
		"id": session.get("id", ""),
		"title": session.get("title", "New conversation"),
		"created_at": session.get("created_at", 0.0),
		"updated_at": session.get("updated_at", 0.0),
		"mode": session.get("mode", 1),
		"provider": session.get("provider", ""),
		"model": session.get("model", ""),
		"clean": session.get("clean", true),
		"resumable": session.get("resumable", true),
		"last_prompt": session.get("last_prompt", ""),
		"changed_file_count": session.get("changed_file_count", 0),
		"cost_usd": session.get("usage", {}).get("cost_usd", 0.0),
		"cost_available": session.get("usage", {}).get("cost_available", false),
		"truncated": session.get("truncated", false)
	}


func _load_index() -> Dictionary:
	var index := _read_json(_index_path, 512 * 1024)
	if index.is_empty() or int(index.get("schema_version", 0)) != SCHEMA_VERSION or str(index.get("project_hash", "")) != _project_hash:
		return _empty_index()
	var sessions = index.get("sessions", [])
	if typeof(sessions) != TYPE_ARRAY:
		return _empty_index()
	_reconcile_tombstones(index)
	var valid_sessions: Array = sessions.filter(func(entry):
		return typeof(entry) == TYPE_DICTIONARY and _valid_session_id(str(entry.get("id", ""))) and FileAccess.file_exists(_session_path(str(entry.get("id", ""))))
	)
	valid_sessions.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.get("updated_at", 0.0)) > float(b.get("updated_at", 0.0)))
	if valid_sessions.size() > MAX_SESSIONS:
		valid_sessions.resize(MAX_SESSIONS)
	index["sessions"] = valid_sessions
	return index


func _empty_index() -> Dictionary:
	return {"schema_version": SCHEMA_VERSION, "project_hash": _project_hash, "active_session_id": "", "sessions": []}


func _read_json(path: String, max_bytes: int) -> Dictionary:
	_recover_backup(path, max_bytes)
	return _read_json_file(path, max_bytes)


func _read_json_file(path: String, max_bytes: int) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() > max_bytes:
		return {}
	var data = JSON.parse_string(file.get_as_text())
	return data if typeof(data) == TYPE_DICTIONARY else {}


func _matches_journal_free_write(path: String) -> bool:
	# Reuse only the absence of checkpoints from our last committed write,
	# after matching its entire bounded payload. Metadata alone cannot detect
	# a same-size replacement. Backups always take the normal recovery path.
	if _last_journal_free_write.get("path") != path or FileAccess.file_exists(path + ".backup"):
		return false
	var expected: PackedByteArray = _last_journal_free_write["digest"]
	var size: int = _last_journal_free_write["size"]
	var file := FileAccess.open(path, FileAccess.READ)
	if expected.is_empty() or file == null or file.get_length() != size:
		return false
	var bytes := file.get_buffer(size)
	return bytes.size() == size and file.get_length() == size and _payload_digest(bytes) == expected


func _payload_digest(bytes: PackedByteArray) -> PackedByteArray:
	var sha := HashingContext.new()
	if sha.start(HashingContext.HASH_SHA256) != OK or sha.update(bytes) != OK:
		return PackedByteArray()
	return sha.finish()


func _atomic_write_json(path: String, data: Dictionary) -> String:
	var payload := JSON.stringify(data, JSON_INDENT)
	if not _valid_serialized_object(payload):
		return "Could not verify the temporary session file."
	return _atomic_write_json_payload(path, payload.to_utf8_buffer())


func _matches_payload(path: String, expected: PackedByteArray) -> bool:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() != expected.size():
		return false
	return file.get_buffer(expected.size()) == expected and file.get_length() == expected.size()


func _atomic_write_json_payload(path: String, expected: PackedByteArray) -> String:
	if not _ensure_storage_directory():
		return "Could not create the session storage directory."
	var absolute_path := ProjectSettings.globalize_path(path)
	var temporary_path := absolute_path + ".tmp"
	var backup_path := absolute_path + ".backup"
	_recover_backup(absolute_path, MAX_SESSION_BYTES)
	DirAccess.remove_absolute(temporary_path)
	if FileAccess.file_exists(backup_path):
		return "A previous session backup could not be recovered."
	# Session payloads are assembled from bounded Godot-encoded JSON fragments
	# after schema validation. Verify both files against those exact bytes.
	if expected.is_empty() or expected.size() > MAX_SESSION_BYTES or expected.has(0):
		return "Could not verify the temporary session file."
	var file := FileAccess.open(temporary_path, FileAccess.WRITE)
	if file == null:
		return "Could not create a temporary session file."
	var written := file.store_buffer(expected)
	file.flush()
	file = null
	if not written or not _matches_payload(temporary_path, expected):
		DirAccess.remove_absolute(temporary_path)
		return "Could not verify the temporary session file."
	var target_exists := FileAccess.file_exists(absolute_path)
	if target_exists and DirAccess.rename_absolute(absolute_path, backup_path) != OK:
		DirAccess.remove_absolute(temporary_path)
		return "Could not checkpoint the existing session file."
	var replace_error := DirAccess.rename_absolute(temporary_path, absolute_path)
	if replace_error != OK:
		if target_exists:
			DirAccess.rename_absolute(backup_path, absolute_path)
		DirAccess.remove_absolute(temporary_path)
		return "Could not replace the session file."
	if not _matches_payload(absolute_path, expected):
		DirAccess.remove_absolute(absolute_path)
		if target_exists:
			DirAccess.rename_absolute(backup_path, absolute_path)
		return "Could not verify the replaced session file."
	if target_exists and DirAccess.remove_absolute(backup_path) != OK:
		return "The session was saved, but its recovery backup could not be removed."
	return ""


func _valid_serialized_object(payload: String) -> bool:
	var decoded: Variant = JSON.parse_string(payload)
	return decoded is Dictionary and not decoded.is_empty()


func _ensure_storage_directory() -> bool:
	var absolute_root := ProjectSettings.globalize_path(_storage_root)
	return DirAccess.dir_exists_absolute(absolute_root) or DirAccess.make_dir_recursive_absolute(absolute_root) == OK


func _remove_session_file(session_id: String) -> bool:
	if _valid_session_id(session_id):
		var path := ProjectSettings.globalize_path(_session_path(session_id))
		var success := true
		for suffix in ["", ".backup", ".tmp", ".delete"]:
			if FileAccess.file_exists(path + suffix) and DirAccess.remove_absolute(path + suffix) != OK:
				success = false
		return success
	return false


func _remove_all_session_artifacts() -> bool:
	var absolute_root := ProjectSettings.globalize_path(_storage_root)
	var directory := DirAccess.open(absolute_root)
	if directory == null:
		return true
	var success := true
	directory.list_dir_begin()
	var filename := directory.get_next()
	while not filename.is_empty():
		if not directory.current_is_dir() and (filename.begins_with("session_") or filename in ["index.json.tmp", "index.json.backup"]):
			if DirAccess.remove_absolute(absolute_root.path_join(filename)) != OK:
				success = false
		filename = directory.get_next()
	directory.list_dir_end()
	return success


func _reconcile_tombstones(index: Dictionary) -> void:
	var absolute_root := ProjectSettings.globalize_path(_storage_root)
	var directory := DirAccess.open(absolute_root)
	if directory == null:
		return
	var indexed_ids: Dictionary = {}
	for summary in index.get("sessions", []):
		if typeof(summary) == TYPE_DICTIONARY:
			indexed_ids[str(summary.get("id", ""))] = true
	directory.list_dir_begin()
	var filename := directory.get_next()
	while not filename.is_empty():
		if not directory.current_is_dir() and filename.begins_with("session_") and filename.ends_with(".json.delete"):
			var session_id := filename.trim_suffix(".json.delete")
			var tombstone_path := absolute_root.path_join(filename)
			if indexed_ids.has(session_id):
				var target_path := ProjectSettings.globalize_path(_session_path(session_id))
				if not FileAccess.file_exists(target_path):
					DirAccess.rename_absolute(tombstone_path, target_path)
			else:
				DirAccess.remove_absolute(tombstone_path)
		filename = directory.get_next()
	directory.list_dir_end()


func _recover_backup(path: String, max_bytes: int) -> void:
	var absolute_path := ProjectSettings.globalize_path(path)
	var backup_path := absolute_path + ".backup"
	if not FileAccess.file_exists(backup_path):
		return
	var target_valid := not _read_json_file(absolute_path, max_bytes).is_empty()
	if target_valid:
		DirAccess.remove_absolute(backup_path)
		return
	if _read_json_file(backup_path, max_bytes).is_empty():
		return
	DirAccess.remove_absolute(absolute_path)
	DirAccess.rename_absolute(backup_path, absolute_path)


func _session_path(session_id: String) -> String:
	return _storage_root + "/" + session_id + ".json"


func _new_session_id() -> String:
	return "session_%d_%d" % [int(Time.get_unix_time_from_system()), Time.get_ticks_usec()]


func _valid_session_id(session_id: String) -> bool:
	if session_id.is_empty() or session_id.length() > 80 or not session_id.begins_with("session_"):
		return false
	for character in session_id:
		if not (character.is_valid_int() or character == "_" or character.to_lower() != character.to_upper()):
			return false
	return true


func _bounded_text(text: String, limit: int) -> String:
	if text.length() <= limit:
		return text
	return text.left(maxi(0, limit - 14)) + "\n...[truncated]"


func _requires_truncation(raw: Dictionary) -> bool:
	var events = raw.get("events", [])
	if typeof(events) == TYPE_ARRAY:
		if events.size() > MAX_EVENTS:
			return true
		for event in events:
			if typeof(event) == TYPE_DICTIONARY and str(event.get("type", "")) == "message" and str(event.get("text", "")).length() > MAX_MESSAGE_CHARS:
				return true
	var continuation = raw.get("continuation", [])
	if typeof(continuation) != TYPE_ARRAY:
		return true
	if continuation.size() > MAX_CONTINUATION_MESSAGES:
		return true
	for message in continuation:
		if typeof(message) != TYPE_DICTIONARY:
			return true
		if str(message.get("role", "")) not in ["user", "assistant"] or typeof(message.get("content")) != TYPE_STRING:
			return true
		if str(message.get("content", "")).length() > MAX_MESSAGE_CHARS:
			return true
	return false
