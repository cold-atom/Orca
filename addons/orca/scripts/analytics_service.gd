@tool
extends Node

## User-owned background reporting; never a model tool or account/provider transport.
signal changed
const Summary = preload("res://addons/orca/scripts/analytics_summary.gd")
const Package = preload("res://addons/orca/scripts/update_package.gd")
const ENDPOINT := "https://cloud.aiorca.dev/v1/analytics/plugin/daily"
const MAX_STATE_BYTES := 32768
const MAX_DAYS := 7
const DISCLOSURE := "Share basic usage counts and error categories to help improve Orca. Reports include a random installation identifier, Orca/Godot versions and platform. They exclude conversations, code, project paths, images, credentials, exact model IDs and raw logs. Sharing is optional and does not require an Orca account. Installation-linked reports expire after 30 days; identifier-free aggregate trends remain for 12 months. The receiving service sees ordinary network metadata. You can inspect reports and disable sharing anytime."

var _directory := ""
var _turns := {}
var _request: HTTPRequest
var _upload_owner := {}
var _upload_revision := ""
var _upload_report := {}
var _closed := false
var _last_revision := ""
var _timer: Timer
var _generation := 0
var clock := Callable() # Test injection only; never exposed through Config/model tools.


func _ready() -> void:
	if Engine.is_editor_hint() and _directory.is_empty():
		_directory = EditorInterface.get_editor_paths().get_config_dir().path_join("orca/analytics-v1")
		var project := ProjectSettings.globalize_path("res://").simplify_path().trim_suffix("/") + "/"
		if _directory.simplify_path().begins_with(project): _directory = ""
	_last_revision = state()["revision"]
	_timer = Timer.new()
	_timer.wait_time = 1.0
	_timer.timeout.connect(_tick)
	add_child(_timer)
	_timer.start()


func _now() -> int:
	return int(clock.call()) if clock.is_valid() else int(Time.get_unix_time_from_system())


func suppressed() -> bool:
	return OS.get_environment("ORCA_DISABLE_ANALYTICS") == "1" or _closed or _directory.is_empty()


static func _initial() -> Dictionary:
	return {"version": Summary.VERSION, "choice_made": false, "enabled": false, "revision": "",
		"installation_id": "", "first_success_done": false, "current": {}, "pending": [],
		"high_water_day": 0, "attempts": 0, "retry_at": 0, "retry_day": 0}


static func _valid_state(value: Dictionary) -> bool:
	if value.size() != 12 or not Summary.integer(value.get("version"), Summary.VERSION) or value["version"] != Summary.VERSION: return false
	for key in _initial():
		if not value.has(key): return false
	for field in ["choice_made", "enabled", "first_success_done"]:
		if typeof(value.get(field)) != TYPE_BOOL: return false
	if typeof(value.get("revision")) != TYPE_STRING or value["revision"].length() != 32 or not value["revision"].is_valid_hex_number(false): return false
	for field in ["high_water_day", "retry_day"]:
		if not Summary.integer(value.get(field), 50000): return false
	if not Summary.integer(value.get("retry_at"), 4102444800) or not Summary.integer(value.get("attempts"), 3): return false
	if typeof(value.get("current")) != TYPE_DICTIONARY or typeof(value.get("pending")) != TYPE_ARRAY or value["pending"].size() > MAX_DAYS: return false
	if not value["enabled"]:
		return value["installation_id"] == "" and value["current"].is_empty() and value["pending"].is_empty() and not value["first_success_done"]
	if not value["choice_made"] or not Summary.valid_uuid(value.get("installation_id")): return false
	var seen := {}
	for report in value["pending"] + ([value["current"]] if not value["current"].is_empty() else []):
		if not Summary.valid(report) or report["installation_id"] != value["installation_id"] or seen.has(report["day"]): return false
		var day := Summary.day_number(report["day"])
		if day > value["high_water_day"]: return false
		seen[report["day"]] = true
	if not value["current"].is_empty() and Summary.day_number(value["current"]["day"]) != value["high_water_day"]: return false
	for report in value["pending"]:
		if Summary.day_number(report["day"]) >= value["high_water_day"]: return false
	return true


func state() -> Dictionary:
	if suppressed(): return _initial()
	var path := _directory.path_join("state.json")
	if not FileAccess.file_exists(path): return _initial()
	var saved := Package.read_json(path, MAX_STATE_BYTES)
	# Damage cannot grant reporting or resurrect an invitation/identifier.
	if not _valid_state(saved): return _initial().merged({"choice_made": true})
	# Godot JSON numbers are floats. Canonical native integers avoid phantom state
	# changes and ensure read/write/receipt comparisons agree across processes.
	for field in ["version", "high_water_day", "attempts", "retry_at", "retry_day"]: saved[field] = int(saved[field])
	for report in saved["pending"] + ([saved["current"]] if not saved["current"].is_empty() else []):
		report["schema_version"] = int(report["schema_version"])
		for key in Summary.COUNTERS: report["counters"][key] = int(report["counters"][key])
	return saved


func _lock(name: String, create: bool = false) -> Dictionary:
	if suppressed() or not Package.no_links(_directory): return {}
	if not DirAccess.dir_exists_absolute(_directory):
		if not create or DirAccess.make_dir_recursive_absolute(_directory) != OK: return {}
	var path := _directory.path_join(name)
	if not Package.no_links(path): return {}
	if DirAccess.dir_exists_absolute(path):
		var previous := Package.read_json(path.path_join("owner.json"), 1024)
		if previous.size() != 2 or not Summary.integer(previous.get("pid"), 2147483647) or previous["pid"] <= 0 or typeof(previous.get("token")) != TYPE_STRING or previous["token"].length() != 32 or not previous["token"].is_valid_hex_number(false): return {}
		if Package.process_alive(int(previous["pid"])): return {}
		# Only recognized own lock bytes can be cleaned. Unknown contents fail closed.
		var directory := DirAccess.open(path)
		if directory == null or not directory.get_directories().is_empty() or directory.get_files() != PackedStringArray(["owner.json"]): return {}
		if DirAccess.remove_absolute(path.path_join("owner.json")) != OK or DirAccess.remove_absolute(path) != OK: return {}
	if DirAccess.make_dir_absolute(path) != OK: return {}
	var owner := {"pid": OS.get_process_id(), "token": Crypto.new().generate_random_bytes(16).hex_encode()}
	if not Package.write_json(path.path_join("owner.json"), owner):
		DirAccess.remove_absolute(path)
		return {}
	return owner


func _unlock(name: String, owner: Dictionary) -> void:
	if owner.is_empty(): return
	var path := _directory.path_join(name)
	var saved := Package.read_json(path.path_join("owner.json"), 1024)
	if Package.no_links(path) and Summary.integer(saved.get("pid"), 2147483647) and int(saved["pid"]) == owner["pid"] and saved.get("token") == owner["token"]:
		DirAccess.remove_absolute(path.path_join("owner.json"))
		DirAccess.remove_absolute(path)


func _save(value: Dictionary) -> bool:
	return _valid_state(value) and JSON.stringify(value).to_utf8_buffer().size() <= MAX_STATE_BYTES and Package.write_json(_directory.path_join("state.json"), value)


func choose(enabled: bool) -> bool:
	var owner := _lock("state.lock", true)
	if owner.is_empty(): return false
	var saved := state()
	if saved["enabled"] == enabled and saved["choice_made"]:
		_unlock("state.lock", owner)
		return true
	var value := _initial()
	value["choice_made"] = true
	value["enabled"] = enabled
	value["revision"] = Crypto.new().generate_random_bytes(16).hex_encode()
	if enabled:
		value["installation_id"] = Summary.uuid()
		value["high_water_day"] = int(_now() / Summary.DAY_SECONDS)
	var success := _save(value)
	_unlock("state.lock", owner)
	if success:
		_turns.clear()
		_cancel_upload()
		_last_revision = value["revision"]
		changed.emit()
	return success


func _roll(value: Dictionary) -> bool:
	var today := int(_now() / Summary.DAY_SECONDS)
	if today < value["high_water_day"] or today > 50000: return false
	value["high_water_day"] = today
	if value["retry_day"] != today:
		value["retry_day"] = today
		value["attempts"] = 0
		value["retry_at"] = 0
	value["pending"] = value["pending"].filter(func(report): return Summary.day_number(report["day"]) >= today - MAX_DAYS)
	if not value["current"].is_empty() and Summary.day_number(value["current"]["day"]) < today:
		if Summary.has_activity(value["current"]) and Summary.day_number(value["current"]["day"]) >= today - MAX_DAYS:
			value["pending"].append(value["current"])
		value["current"] = {}
	while value["pending"].size() > MAX_DAYS: value["pending"].pop_front()
	return true


func _increment(keys: Array, revision: String = "", first_success: bool = false) -> String:
	var owner := _lock("state.lock")
	if owner.is_empty(): return ""
	var value := state()
	var result := ""
	if value["enabled"] and (revision.is_empty() or revision == value["revision"]) and _roll(value):
		if value["current"].is_empty():
			var config := ConfigFile.new()
			config.load("res://addons/orca/plugin.cfg")
			var info := Engine.get_version_info()
			var godot_version := "%d.%d.%d" % [info["major"], info["minor"], info["patch"]]
			var platform: String = {"Linux": "linux", "Windows": "windows", "macOS": "macos"}.get(OS.get_name(), "other")
			value["current"] = Summary.create(value["installation_id"], value["high_water_day"], str(config.get_value("plugin", "version", "0.0.0")), godot_version, platform)
		for key in keys:
			if key in Summary.COUNTERS:
				value["current"]["counters"][key] = mini(Summary.MAX_COUNTER, int(value["current"]["counters"][key]) + 1)
		if first_success and not value["first_success_done"]:
			value["current"]["counters"]["first_success"] = 1
			value["first_success_done"] = true
		if _save(value): result = value["revision"]
	_unlock("state.lock", owner)
	return result


func accept_turn(turn_id: int, mode: String, category: String) -> void:
	if _turns.has(turn_id) or mode not in ["plan", "work"] or category not in ["cloud", "byok", "local", "custom", "unknown"]: return
	var revision := _increment(["accepted_turns", mode + "_turns", category + "_turns"])
	if not revision.is_empty():
		if _last_revision != revision:
			_turns.clear()
			_cancel_upload()
			_last_revision = revision
		_turns[turn_id] = revision


func finish_turn(turn_id: int, outcome: String, failure: String) -> void:
	var revision: String = _turns.get(turn_id, "")
	_turns.erase(turn_id)
	if revision.is_empty() or outcome not in ["completed", "finalized", "failed", "cancelled"]: return
	var keys := [outcome + "_turns"]
	if outcome == "failed": keys.append("error_" + (failure if failure in ["configuration", "connection", "timeout", "response", "context", "internal", "unknown"] else "unknown"))
	_increment(keys, revision, outcome == "completed")


func operation(turn_id: int, metric: String) -> void:
	if metric not in Summary.COUNTERS or metric not in ["review_script_edits", "auto_script_edits", "review_scene_edits", "auto_scene_edits", "review_settings_edits", "auto_settings_edits", "recovery_actions", "failed_edit_operations", "blender_workspace_operations", "blender_live_operations"]: return
	var revision: String = _turns.get(turn_id, "")
	if turn_id == 0 or not revision.is_empty(): _increment([metric], revision)


func preview() -> Dictionary:
	var saved := state()
	return {"destination": ENDPOINT, "current_day": saved["current"].duplicate(true), "pending_daily_summaries": saved["pending"].duplicate(true)}


func _tick() -> void:
	if suppressed(): return
	var saved := state()
	if saved["revision"] != _last_revision:
		_last_revision = saved["revision"]
		_turns.clear()
		_cancel_upload()
		changed.emit()
	if not saved["enabled"]: return
	var owner := _lock("state.lock")
	if owner.is_empty(): return
	saved = state()
	if not saved["enabled"] or not _roll(saved):
		_unlock("state.lock", owner)
		return
	var previous := state()
	if saved != previous and not _save(saved):
		_unlock("state.lock", owner)
		return
	if _request != null or saved["pending"].is_empty() or saved["attempts"] >= 3 or saved["retry_at"] > _now():
		_unlock("state.lock", owner)
		return
	_upload_owner = _lock("upload.lock")
	if _upload_owner.is_empty():
		_unlock("state.lock", owner)
		return
	_upload_revision = saved["revision"]
	_upload_report = saved["pending"][0].duplicate(true)
	saved["attempts"] += 1
	saved["retry_at"] = _now() + 60 * int(pow(5, saved["attempts"] - 1))
	if not _save(saved):
		_unlock("state.lock", owner)
		_cancel_upload()
		return
	_request = HTTPRequest.new()
	_request.timeout = 10
	_request.body_size_limit = 1024
	_request.max_redirects = 0
	_request.accept_gzip = false
	_generation += 1
	_request.request_completed.connect(_reply.bind(_generation))
	add_child(_request)
	var error := _dispatch()
	_unlock("state.lock", owner)
	if error != OK: _cancel_upload()


func _dispatch() -> Error:
	return _request.request(ENDPOINT, PackedStringArray(["Content-Type: application/json"]), HTTPClient.METHOD_POST, JSON.stringify(_upload_report))


func _reply(result: int, status: int, _headers: PackedStringArray, body: PackedByteArray, generation: int) -> void:
	if generation != _generation: return
	var accepted := false
	if result == HTTPRequest.RESULT_SUCCESS and status == 200:
		var text := body.get_string_from_utf8()
		var parsed = JSON.parse_string(text) if text.to_utf8_buffer() == body else null
		accepted = typeof(parsed) == TYPE_DICTIONARY and parsed.size() == 1 and typeof(parsed.get("accepted")) == TYPE_BOOL and parsed["accepted"]
	var owner := _lock("state.lock")
	if not owner.is_empty():
		var saved := state()
		if saved["enabled"] and saved["revision"] == _upload_revision and not saved["pending"].is_empty() and saved["pending"][0] == _upload_report:
			if accepted or status in [400, 409, 413, 415, 422]:
				saved["pending"].pop_front()
				saved["retry_at"] = _now() + 60
			_save(saved)
		_unlock("state.lock", owner)
	_cancel_upload()


func _cancel_upload() -> void:
	_generation += 1
	if _request != null:
		_request.cancel_request()
		_request.queue_free()
		_request = null
	_unlock("upload.lock", _upload_owner)
	_upload_owner.clear()
	_upload_report.clear()
	_upload_revision = ""


func _exit_tree() -> void:
	_cancel_upload()
	_closed = true
	_turns.clear()
