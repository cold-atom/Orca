@tool
extends RefCounted

const MAX_RESULTS := 100
const MAX_FILES := 512
const MAX_DIRECTORIES := 128
const MAX_ENTRIES := 4096
const MAX_DEPTH := 16
const MAX_PATH_CHARS := 512
const MAX_PATTERN_CHARS := 128
const TIMEOUT_MS := 250


static func inspect(arguments: Dictionary, validate_path: Callable, deadline: int = 0) -> Dictionary:
	for field in arguments:
		if field not in ["pattern", "path", "max_results"]: return _failure("Unknown filename-search argument: " + str(field))
	var pattern = arguments.get("pattern")
	var path = arguments.get("path", "res://")
	var limit = arguments.get("max_results", MAX_RESULTS)
	if typeof(pattern) != TYPE_STRING or pattern.is_empty() or pattern.length() > MAX_PATTERN_CHARS or pattern.contains("\\") or pattern.contains("..") or pattern.contains(":") or pattern.to_utf8_buffer().has(0) or pattern.contains("\n") or pattern.contains("\r"):
		return _failure("pattern must be a bounded project-relative filename pattern using *, ? or whole-component **.")
	for component in pattern.split("/", true):
		if component.is_empty() or (component.contains("**") and component != "**") or component.contains("[") or component.contains("{"):
			return _failure("Use nonempty path components; ** matches directories, and only * and ? filename wildcards are supported.")
	if typeof(path) != TYPE_STRING or not path.begins_with("res://") or path.length() > MAX_PATH_CHARS or not validate_path.is_valid() or not str(validate_path.call(path, false)).is_empty():
		return _failure("path must remain inside permitted project paths without symbolic links.")
	var canonical := ProjectSettings.localize_path(ProjectSettings.globalize_path(path).simplify_path())
	if canonical.trim_suffix("/") != str(path).trim_suffix("/"):
		return _failure("path must be canonical.")
	if typeof(limit) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(limit) or limit != floorf(limit) or limit < 1 or limit > MAX_RESULTS:
		return _failure("max_results must be an integer from 1 to 100.")
	var max_results := int(limit)
	if not DirAccess.dir_exists_absolute(path): return _failure("The filename-search directory does not exist.")
	var state := {"matches": [], "files_scanned": 0, "directories_scanned": 0, "entries_scanned": 0, "reasons": []}
	var queue := [{"path": str(path).trim_suffix("/") + "/", "depth": 0}]
	var local_deadline := Time.get_ticks_msec() + TIMEOUT_MS
	deadline = mini(deadline, local_deadline) if deadline > 0 else local_deadline
	var cursor := 0
	var stopped := false
	while cursor < queue.size() and not stopped:
		if state["directories_scanned"] >= MAX_DIRECTORIES or Time.get_ticks_msec() >= deadline:
			_reason(state, "directory_limit" if state["directories_scanned"] >= MAX_DIRECTORIES else "time_limit")
			break
		var current: Dictionary = queue[cursor]
		cursor += 1
		if not str(validate_path.call(current["path"], false)).is_empty():
			_reason(state, "unsafe_path_omitted")
			continue
		var directory := DirAccess.open(current["path"])
		if directory == null:
			_reason(state, "unreadable_directory")
			continue
		state["directories_scanned"] += 1
		var files: Array[String] = []
		var children: Array[String] = []
		directory.list_dir_begin()
		var entry := directory.get_next()
		while not entry.is_empty():
			if state["entries_scanned"] >= MAX_ENTRIES or Time.get_ticks_msec() >= deadline:
				_reason(state, "entry_limit" if state["entries_scanned"] >= MAX_ENTRIES else "time_limit")
				stopped = true
				break
			state["entries_scanned"] += 1
			var full := str(current["path"]).path_join(entry)
			if entry in [".godot", ".git", ".orca-update"]: pass
			elif directory.is_link(entry): _reason(state, "symbolic_link_omitted")
			elif full.length() > MAX_PATH_CHARS: _reason(state, "path_limit")
			elif not str(validate_path.call(full, false)).is_empty(): pass
			elif directory.current_is_dir(): children.append(full)
			else: files.append(full)
			entry = directory.get_next()
		directory.list_dir_end()
		files.sort()
		children.sort()
		for file in files:
			if state["files_scanned"] >= MAX_FILES or Time.get_ticks_msec() >= deadline:
				_reason(state, "file_limit" if state["files_scanned"] >= MAX_FILES else "time_limit")
				stopped = true
				break
			state["files_scanned"] += 1
			var relative := file.trim_prefix(str(path).trim_suffix("/") + "/")
			if matches_pattern(relative, pattern) and str(validate_path.call(file, false)).is_empty() and FileAccess.file_exists(file):
				state["matches"].append({"filepath": file, "line": 1, "column": 1, "preview": relative})
				if state["matches"].size() >= max_results:
					_reason(state, "result_limit")
					stopped = true
					break
		for child in children:
			if int(current["depth"]) >= MAX_DEPTH: _reason(state, "depth_limit")
			elif queue.size() >= MAX_DIRECTORIES: _reason(state, "directory_limit")
			else: queue.append({"path": child, "depth": int(current["depth"]) + 1})
	var report := {"path": path, "pattern": pattern, "matches": state["matches"], "returned_match_count": state["matches"].size(), "scan": {"files_scanned": state["files_scanned"], "directories_scanned": state["directories_scanned"], "entries_scanned": state["entries_scanned"]}, "truncation": {"truncated": not state["reasons"].is_empty(), "reasons": state["reasons"]}, "note": "Filename matching only; no source reads or patch hashes. Narrow path/pattern after incomplete scans. Excluded editor caches, Git and protected addon/update paths are outside this search scope."}
	return {"success": true, "report": report, "content": JSON.stringify(report)}


static func matches_pattern(relative_path: String, pattern: String) -> bool:
	if not pattern.contains("/") and pattern != "**": return _matches_component(relative_path.get_file(), pattern)
	var names := relative_path.split("/", false)
	var patterns := pattern.split("/", false)
	# Bounded dynamic programming, avoiding regex backtracking and recursive glob
	# expansion. ** consumes zero or more complete components.
	var states := {0: true}
	for name_index in range(names.size() + 1):
		var expanded := states.duplicate()
		for index in range(patterns.size()):
			if expanded.has(index) and patterns[index] == "**": expanded[index + 1] = true
		if name_index == names.size(): return expanded.has(patterns.size())
		var next := {}
		for index in expanded:
			if int(index) >= patterns.size(): continue
			if patterns[index] == "**": next[index] = true
			elif _matches_component(names[name_index], patterns[index]): next[int(index) + 1] = true
		states = next
	return false


static func _matches_component(name: String, pattern: String) -> bool:
	if name.length() > MAX_PATH_CHARS or pattern.length() > MAX_PATTERN_CHARS: return false
	var previous := PackedByteArray()
	previous.resize(name.length() + 1)
	previous[0] = 1
	for character in pattern:
		var current := PackedByteArray()
		current.resize(previous.size())
		if character == "*": current[0] = previous[0]
		for index in range(1, current.size()):
			current[index] = int(previous[index] == 1 or current[index - 1] == 1) if character == "*" else int(previous[index - 1] == 1 and (character == "?" or character == name[index - 1]))
		previous = current
	return previous[-1] == 1


static func _reason(state: Dictionary, reason: String) -> void:
	if reason not in state["reasons"]: state["reasons"].append(reason)


static func _failure(message: String) -> Dictionary:
	return {"success": false, "error": message}
