extends SceneTree

const ToolActivityGroup = preload("res://addons/orca/scripts/tool_activity_group.gd")
const ToolActivityCard = preload("res://addons/orca/scripts/tool_activity_card.gd")
const Controller = preload("res://addons/orca/scripts/agent_controller.gd")
const Manager = preload("res://addons/orca/scripts/attachment_manager.gd")
const Localization = preload("res://addons/orca/scripts/localization.gd")

var _failures := PackedStringArray()


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	get_root().size = Vector2i(300, 900)
	var group = ToolActivityGroup.new()
	get_root().add_child(group)
	await process_frame
	var opened := []
	group.open_requested.connect(func(path: String, line: int, column: int): opened.append([path, line, column]))
	var first = group.add_tool("read_1", "read_file", {"filepath": "res://a/very/long/path/that/must/not/widen/the/dock/player.gd", "start_line": 12})
	var second = group.add_tool("search_1", "search_files", {"query": "a deliberately long search query that should be clipped", "path": "res://"})
	_expect(group.call_count() == 2, "a group should retain every consecutive call")
	_expect(group.aggregate_outcome() == "running", "a group with running children should be running")
	group.complete_tool("read_1", {"content": "read result", "outcome": "completed", "data": {"open_path": "res://player.gd", "open_line": 12, "open_column": 3}}, 400)
	_expect(group.aggregate_outcome() == "running", "one running child should keep the group running")
	group.complete_tool("search_1", {"content": "search failed", "outcome": "failed", "data": {}}, 700)
	_expect(group.aggregate_outcome() == "completed_with_issues" and group._status_label.text == "Completed with issues",
		"a group with completed and failed calls should report both in its aggregate status")
	_expect(first._status_label.text == "Completed" and second._status_label.text == "Failed" and second._details.text == "search failed",
		"the aggregate status must not change individual results or evidence")
	_expect(group.total_duration_ms() == 1100, "aggregate duration should sum child durations")
	first.open_requested.emit("res://player.gd", 12, 3)
	_expect(opened.size() == 1 and opened[0] == ["res://player.gd", 12, 3], "child navigation should be forwarded unchanged")
	group.set_expanded(true)
	first._toggle_details()
	second._toggle_details()
	await process_frame
	await process_frame
	_expect(group.get_combined_minimum_size().x <= 300.0, "expanded groups must remain within the 300 px dock width")
	group.close_for_appends()
	_expect(not group.can_append(), "closed groups should reject future appends")
	_expect(group.add_tool("late", "read_file", {}) == null, "a closed group must not accept another call")
	group.queue_free()
	var scene_group = ToolActivityGroup.new()
	get_root().add_child(scene_group)
	await process_frame
	scene_group.add_tool("scene_1", "inspect_scene", {"scene_path": "res://scenes/a/very/long/scene/path/main.tscn"})
	_expect(scene_group._header_button.text.contains("Inspect scene"), "scene inspection should have a readable grouped activity label")
	_expect(scene_group._header_button.text.contains("main.tscn"), "singleton scene inspection should retain its target")
	scene_group.complete_tool("scene_1", {"content": "inspected", "outcome": "completed", "data": {"open_path": "res://scenes/main.tscn"}}, 25)
	await process_frame
	_expect(scene_group.get_combined_minimum_size().x <= 300.0, "scene inspection groups should remain within 300 px")
	scene_group.queue_free()
	var live_group = ToolActivityGroup.new()
	get_root().add_child(live_group)
	await process_frame
	var live_card = live_group.add_tool("live_1", "inspect_editor_scene", {"scope": "subtree", "node_path": "Menu/" + "Panel".repeat(80)})
	live_group.complete_tool("live_1", {"content": "Live editor snapshot", "outcome": "completed", "data": {"source": "editor_scene"}}, 10)
	_expect(live_group._header_button.text.contains("Inspect live scene") and live_group._header_button.text.contains("Menu/"), "live grouped activity must retain its readable scope target")
	live_group.set_expanded(true)
	live_card._toggle_details()
	await process_frame
	_expect(not live_card._open_button.visible and live_group.get_combined_minimum_size().x <= 300.0, "live snapshot activity must fit narrow docks without a stale scene-opening action")
	live_group.queue_free()
	var settings_group = ToolActivityGroup.new()
	get_root().add_child(settings_group)
	await process_frame
	settings_group.add_tool("settings_1", "inspect_project_settings", {"setting_path": "application/run/main_scene"})
	_expect(settings_group._header_button.text.contains("Inspect project settings"), "project settings inspection should have a readable grouped activity label")
	_expect(settings_group._header_button.text.contains("application/run/main_scene"), "an explicit setting read should retain its target")
	settings_group.complete_tool("settings_1", {"content": "inspected", "outcome": "completed", "data": {"open_path": "res://project.godot"}}, 20)
	await process_frame
	_expect(settings_group.get_combined_minimum_size().x <= 300.0, "project settings groups should remain within 300 px")
	settings_group.queue_free()
	var intelligence_group = ToolActivityGroup.new()
	get_root().add_child(intelligence_group)
	await process_frame
	var help_topics := []
	intelligence_group.help_requested.connect(func(topic: String): help_topics.append(topic))
	var api_card = intelligence_group.add_tool("api_1", "inspect_godot_api", {"class_name": "Node", "member_name": "add_child", "member_kind": "method", "include_inherited": true})
	_expect(intelligence_group._header_button.text.contains("Inspect Godot API"), "Godot API inspection should have an Orca-native grouped label")
	_expect(intelligence_group._header_button.text.contains("Node.add_child"), "Godot API inspection should retain a concise class/member target")
	intelligence_group.complete_tool("api_1", {"content": "private API report", "outcome": "completed", "data": {"help_topic": "class_method:Node:add_child"}}, 15)
	_expect(api_card._help_button.visible and api_card._help_button.text == "Open Docs", "safe API help metadata should expose Open Docs")
	api_card._help_button.pressed.emit()
	_expect(help_topics == ["class_method:Node:add_child"], "help navigation should be forwarded through the activity group")
	intelligence_group.set_expanded(true)
	api_card._toggle_details()
	await process_frame
	_expect(intelligence_group.get_combined_minimum_size().x <= 300.0, "expanded intelligence activity and Open Docs must fit a 300 px dock")
	intelligence_group.queue_free()
	var invalid_help_group = ToolActivityGroup.new()
	get_root().add_child(invalid_help_group)
	await process_frame
	var invalid_card = invalid_help_group.add_tool("api_bad", "inspect_godot_api", {"class_name": "Node"})
	invalid_help_group.complete_tool("api_bad", {"content": "report", "outcome": "completed", "data": {"help_topic": "https://example.invalid/docs"}}, 5)
	_expect(not invalid_card._help_button.visible, "unrecognized help topic prefixes must not expose navigation")
	invalid_help_group.complete_tool("api_bad", {"content": "report", "outcome": "completed", "data": {"help_topic": "class_name:" + "N".repeat(300)}}, 5)
	_expect(not invalid_card._help_button.visible, "oversized help topics must not expose navigation")
	invalid_help_group.queue_free()
	await process_frame
	await _test_group_outcomes()
	await _test_activity_details()
	await _test_code_navigation()
	await _test_search_navigation()
	await _test_attachment_actions()
	_finish()


func _test_group_outcomes() -> void:
	var cases := [
		[["failed", "failed"], "failed", "Failed"],
		[["cancelled", "cancelled"], "cancelled", "Cancelled"],
		[["interrupted"], "interrupted", "Interrupted"],
		[["rejected"], "rejected", "Rejected"],
		[["cancelled", "completed"], "partially_completed", "Partially completed"],
		[["cancelled", "failed"], "failed", "Failed"],
		[["limited", "limited"], "limited", "Limit reached"],
		[["completed", "limited"], "partially_completed", "Partially completed"],
	]
	for scenario in cases:
		var group := ToolActivityGroup.new()
		root.add_child(group)
		var outcomes: Array = scenario[0]
		for index in outcomes.size():
			var id := str(index)
			group.add_tool(id, "read_file", {})
			group.complete_tool(id, {"outcome": outcomes[index]}, 1)
		_expect(group.aggregate_outcome() == scenario[1] and group._status_label.text == scenario[2],
			"the group must distinguish the outcomes of %s" % [outcomes])
		group.queue_free()
	await process_frame


func _test_activity_details() -> void:
	var narrow_dock := Control.new()
	narrow_dock.size = Vector2(220, 900)
	root.add_child(narrow_dock)
	var group := ToolActivityGroup.new()
	narrow_dock.add_child(group)
	group.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var absence = group.add_tool("absent", "inspect_editor_scene", {"scope": "subtree", "node_path": "Menu/Removed"})
	var absent_evidence := "The exact node is absent from the current editor scene."
	group.complete_tool("absent", {"outcome": "completed", "content": absent_evidence, "data": {"confirmed_absent": true}}, 1)
	_expect(group.aggregate_outcome() == "completed" and group._status_label.text == "Node absent",
		"a collapsed singleton should report confirmed absence without changing the underlying outcome")
	_expect(absence._status_label.text == "Node absent" and absence._details.text == absent_evidence,
		"the confirmed absence badge must keep the original inspection evidence")

	var missing = group.add_tool("missing", "inspect_editor_scene", {"scope": "subtree", "node_path": "Menu/Missing"})
	var missing_evidence := "Error: No node at Menu/Missing."
	group.complete_tool("missing", {"outcome": "failed", "content": missing_evidence, "data": {"missing_node": {"node_path": "Menu/Missing"}}}, 1)
	_expect(missing._status_label.text == "Failed" and missing._details.text == missing_evidence,
		"an arbitrary missing node must still show the inspection failure")
	_expect(group._status_label.text == "Completed with issues" and group._status_label.tooltip_text.contains("A node was confirmed absent."),
		"a confirmed absence in a mixed group must not hide genuine failures")

	var lookup = group.add_tool("lookup", "discover_dependencies", {"filepath": "res://missing.tscn"})
	group.complete_tool("lookup", {"outcome": "failed", "content": "Dependency lookup failed.", "data": {"successful_retry": true}}, 2)
	_expect(lookup._status_label.text == "Failed", "a retry marker cannot override a failed outcome")
	var retry = group.add_tool("retry", "discover_dependencies", {"filepath": "res://scenes/main.tscn"})
	var retry_result := {"outcome": "completed", "content": "Saved dependency graph.", "data": {"successful_retry": true}}
	var retry_evidence := retry_result.duplicate(true)
	group.complete_tool("retry", retry_result, 3)
	_expect(group._status_label.text == "Completed with issues" and group._status_label.tooltip_text.contains("Dependency lookup succeeded on retry."),
		"a collapsed mixed group should show retry feedback alongside its issue badge")
	_expect(retry._status_label.text == "Retry succeeded" and retry._details.text == retry_result["content"] and retry_result == retry_evidence,
		"the retry card should show the qualified success without changing tool evidence")

	var edit := ToolActivityCard.new()
	root.add_child(edit)
	edit.configure("propose_scene_changes", {})
	edit.complete({"outcome": "failed", "content": "Unsupported edit evidence.", "data": {"unsupported_operation": true}}, 1)
	_expect(edit._status_label.text == "Not supported" and edit._details.text == "Unsupported edit evidence.",
		"an explicitly unsupported scene edit should have a distinct badge and original evidence")
	edit.complete({"outcome": "failed", "content": "Unrelated edit failure."}, 1)
	_expect(edit._status_label.text == "Failed", "ordinary scene edit failures should not be labelled unsupported")
	edit.complete({"outcome": "failed", "data": {"unsupported_operation": true}}, 1)

	group.set_expanded(true)
	var badges: Array[Label] = [group._status_label, absence._status_label, retry._status_label]
	for badge in badges:
		badge.add_theme_font_size_override("font_size", 26)
		badge.get_parent().get_child(0).add_theme_font_size_override("font_size", 26)
	var domain := TranslationServer.get_or_add_domain(Localization.DOMAIN)
	domain.set_locale_override("es")
	Localization._refresh_bindings(group)
	Localization._refresh_bindings(edit)
	group.propagate_notification(MainLoop.NOTIFICATION_TRANSLATION_CHANGED)
	for _frame in 6:
		await process_frame
	_expect(group._status_label.text == "Completado con fallos" and absence._status_label.text == "Nodo ausente"
		and retry._status_label.text == "Reintento exitoso" and edit._status_label.text == "No admitido",
		"open activity cards should update their badges when the interface language changes")
	var header = group._status_label.get_parent()
	_expect(header._note.visible and header._note.text == "La búsqueda de dependencias se completó al reintentar.",
		"the retry explanation should be visible and localized in a mixed group")
	_expect(group.get_combined_minimum_size().x <= narrow_dock.size.x and group.size.x <= narrow_dock.size.x,
		"long translated statuses at twice the base font size must fit an actual narrow dock")
	for badge in badges:
		var badge_header: Control = badge.get_parent()
		var title: Control = badge_header.get_child(0)
		_expect(badge.get_rect().end.x <= badge_header.size.x and not badge.get_rect().intersects(title.get_rect()),
			"the localized %s badge must fit without covering its disclosure button" % badge.text)
	_expect(absence._details.text == absent_evidence and missing._details.text == missing_evidence,
		"localization must not translate raw inspection evidence")
	domain.set_locale_override("en")
	edit.queue_free()
	narrow_dock.queue_free()
	await process_frame


func _test_attachment_actions() -> void:
	var controller := Controller.new()
	root.add_child(controller)
	var group = ToolActivityGroup.new()
	root.add_child(group)
	group.set_expanded(true)
	var started := {}
	controller.tool_execution_started.connect(func(_turn: int, id: String, tool_name: String, arguments: Dictionary):
		started["arguments"] = arguments
		started["card"] = group.add_tool(id, tool_name, arguments))
	controller.tool_execution_completed.connect(func(_turn: int, id: String, _tool_name: String, execution: Dictionary, duration: int):
		group.complete_tool(id, execution, duration))
	var actions := {
		"frame": {"arguments": {"stream_index": 0, "time_ms": 30}, "en": "Sample video frame", "es": "Extraer fotograma"},
		"levels": {"arguments": {"stream_index": 0, "start_ms": 0, "end_ms": 80}, "en": "Measure audio levels", "es": "Medir niveles de audio"},
		"asset_items": {"arguments": {"section": "meshes"}, "en": "List asset structure", "es": "Listar estructura del recurso"},
		"archive_entry": {"arguments": {"entry_index": 0}, "en": "Inspect ZIP entry", "es": "Examinar entrada ZIP"},
	}
	var cards := {}
	for action in actions:
		var arguments := {"action": action, "id": "a".repeat(24)}
		arguments.merge(actions[action]["arguments"])
		# Exercise the real controller signal without a native worker or provider.
		await controller._execute_tool_call({"id": action, "function": {"name": Manager.NAME, "arguments": JSON.stringify(arguments)}})
		_expect(started.get("arguments") == {"action": action}, "live activity emits only the allowed %s action" % action)
		var card = started["card"]
		card._toggle_details()
		_expect(card._details.visible and card._header_button.text == actions[action]["en"] and not card._open_button.visible,
			"expanded %s activity shows its specific title without navigation" % action)
		cards[action] = card
	await controller._execute_tool_call({"id": "invalid", "function": {"name": Manager.NAME, "arguments": "{\"action\":\"private query\"}"}})
	_expect(started.get("arguments") == {}, "unrecognized operations do not enter live activity arguments")

	# EditorSettings are unavailable to component tests; exercise the same
	# translation-domain update and binding refresh used on language selection.
	var domain := TranslationServer.get_or_add_domain(Localization.DOMAIN)
	domain.set_locale_override("es")
	Localization._refresh_bindings(group)
	for action in actions:
		var card = cards[action]
		_expect(card._details.visible and card._header_button.text == actions[action]["es"],
			"expanded %s activity stays open and refreshes its title on a language switch" % action)
	controller.queue_free()
	group.queue_free()
	await process_frame


func _test_code_navigation() -> void:
	var group = ToolActivityGroup.new()
	get_root().add_child(group)
	await process_frame
	var opened := []
	group.open_requested.connect(func(path: String, line: int, column: int): opened.append([path, line, column]))
	var card = group.add_tool("symbols", "find_project_symbols", {"query": "move"})
	var path := "res://tests/fixtures/gdscript_function_reader_fixture.gd"
	group.complete_tool("symbols", {"outcome": "completed", "content": "Lexical declarations, not a patch base", "data": {"open_path": path, "open_line": 3, "open_column": 6, "matches": [
		{"filepath": path, "line": 3, "column": 6, "name": "documented", "kind": "function", "role": "declaration", "preview": "func documented()"},
		{"filepath": path, "line": 20, "column": 7, "name": "nested", "kind": "function", "role": "declaration", "preview": "nested function"},
		{"filepath": "res://addons/orca/scripts/tools.gd", "line": 1, "column": 1},
		{"filepath": "res://.orca-update/hidden.gd", "line": 1, "column": 1},
		{"filepath": "res://tests/../project.gd", "line": 1, "column": 1},
		{"filepath": "user://external.gd", "line": 1, "column": 1}
	]}}, 12)
	_expect(card._match_list.get_child_count() == 2, "navigation must show every safe location and reject protected/external/noncanonical paths")
	_expect(not card._match_scroll.visible and group._header_button.text.contains("Find project symbols"), "result lists must start collapsed with a readable grouped label")
	group.set_expanded(true)
	card._toggle_details()
	card._match_list.get_child(1).pressed.emit()
	_expect(opened == [[path, 20, 7]], "each result button must forward its own exact location rather than the first match")
	var base_font: int = card._header_button.get_theme_font_size("font_size")
	for multiplier in [1.0, 1.5, 2.0]:
		for button in card._match_list.get_children():
			button.add_theme_font_size_override("font_size", roundi(base_font * multiplier))
		for _frame in 4:
			await process_frame
		_expect(group.get_combined_minimum_size().x <= 300.0, "navigation rows must fit a narrow dock at %.1fx font size" % multiplier)
		_expect(card._match_scroll.visible and card._match_scroll.custom_minimum_size.y <= 160.0, "expanded results must use a bounded scrolling region")
	var disappearing := "res://.orca_navigation_card_%d.gd" % Time.get_ticks_usec()
	var file := FileAccess.open(disappearing, FileAccess.WRITE)
	file.store_string("extends Node\n")
	file.close()
	group.complete_tool("symbols", {"content": "saved location", "outcome": "completed", "data": {"open_path": disappearing, "matches": [{"filepath": disappearing, "line": 1, "column": 1}]}}, 1)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(disappearing))
	card._match_list.get_child(0).pressed.emit()
	card._open_button.pressed.emit()
	_expect(opened.size() == 1, "clicking a result or first-match Open must recheck that the script still exists")
	group.complete_tool("symbols", {"content": "Historical saved-code search. Search again.", "outcome": "completed", "data": {}}, 12)
	_expect(card._match_list.get_child_count() == 0 and not card._match_scroll.visible, "historical summaries must not reconstruct stale result lists")
	group.queue_free()
	await process_frame


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)


func _test_search_navigation() -> void:
	var group = ToolActivityGroup.new()
	get_root().add_child(group)
	await process_frame
	var opened := []
	group.open_requested.connect(func(path, line, column): opened.append([path, line, column]))
	var card = group.add_tool("search", "search_files", {"query": "Timer"})
	var path := "res://tests/fixtures/inspect_scene_fixture.tscn"
	group.complete_tool("search", {"outcome": "completed", "content": "search evidence", "data": {"truncated": true, "matches": JSON.parse_string(JSON.stringify([
		{"filepath": path, "line": 20, "column": 2, "preview": "Timer"},
		{"filepath": path, "line": 25, "column": 3, "preview": "connection"},
		{"filepath": "res://addons/orca/scripts/tools.gd", "line": 1, "column": 1}
	]))}}, 4)
	group.set_expanded(true)
	card._toggle_details()
	check_search(card._match_list.get_child_count() == 2, "search cards accept numeric JSON locations and every safe text-file match")
	card._match_list.get_child(1).pressed.emit()
	check_search(opened == [[path, 25, 3]], "search opens selected .tscn result at its own location")
	check_search(card._match_summary.visible and card._match_summary.text.contains("Incomplete"), "search displays count/incomplete coverage")
	group.complete_tool("search", {"outcome": "completed", "content": "Historical search. Search again.", "data": {}}, 2)
	check_search(card._match_list.get_child_count() == 0 and not card._open_button.visible and not card._match_summary.visible, "restored summaries retain no stale clickable evidence")
	group.queue_free()
	await process_frame


func check_search(value: bool, message: String) -> void:
	_expect(value, message)


func _finish() -> void:
	if _failures.is_empty():
		print("tool_activity_group_test: PASS")
		quit(0)
		return
	for failure in _failures:
		printerr("tool_activity_group_test: ", failure)
	quit(1)
