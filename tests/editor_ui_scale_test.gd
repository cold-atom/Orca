@tool
extends "res://tests/editor_test_case.gd"

const ChatWindowScene = preload("res://addons/orca/scenes/chat_window.tscn")
const ChatWindow = preload("res://addons/orca/scripts/chat_window.gd")
const UiMetrics = preload("res://addons/orca/scripts/ui_metrics.gd")
const ImageAttachments = preload("res://addons/orca/scripts/image_attachments.gd")
const ChangeCard = preload("res://addons/orca/scripts/change_card.gd")
const DiffUtils = preload("res://addons/orca/scripts/diff_utils.gd")
const ToolActivityGroup = preload("res://addons/orca/scripts/tool_activity_group.gd")
const Config = preload("res://addons/orca/scripts/config.gd")
const ModelMetadata = preload("res://addons/orca/scripts/model_metadata.gd")
const Localization = preload("res://addons/orca/scripts/localization.gd")
const IsolatedJobReviewCard = preload("res://addons/orca/scripts/isolated_job_review_card.gd")
const IsolatedToolsPanel = preload("res://addons/orca/scripts/isolated_tools_panel.gd")
const AgentController = preload("res://addons/orca/scripts/agent_controller.gd")
const Harness = preload("res://tests/startup_verification_editor_test.gd")

class MemorySessionStore:
	extends RefCounted
	var saved_modes: Array[int] = []
	func save_session(session: Dictionary) -> Dictionary:
		saved_modes.append(int(session["mode"]))
		return {"success": true, "session": session.duplicate(true)}


class RuntimeProbe extends "res://addons/orca/scripts/file_reference_snapshots.gd":
	signal probe_finished
	var attempts := 0
	var issue := ""
	var pending := false
	var passed := false

	func busy() -> bool:
		return pending

	func runtime_issue() -> String:
		return issue

	func check_runtime() -> bool:
		attempts += 1
		pending = true
		await probe_finished
		pending = false
		passed = issue.is_empty()
		return passed

	func runtime_manifest() -> Dictionary:
		return {"runner": {"runtime_id": "python3", "version": "3.12.3", "sha256": "a".repeat(64)},
			"tools": ["python3"], "versions": {"python3": "3.12.3"}} if passed else {}


var _failures := PackedStringArray()


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	_expect(Engine.is_editor_hint(), "this test must run with --editor")
	var scale := EditorInterface.get_editor_scale()
	get_root().size = Vector2i(UiMetrics.scaled_int(300), UiMetrics.scaled_int(800))
	_expect(is_equal_approx(UiMetrics.editor_scale(), scale), "UI metrics should use Godot's effective editor scale")
	var view = ChatWindowScene.instantiate()
	get_root().add_child(view)
	await process_frame
	await process_frame
	var margin := view.get_node("MarginContainer") as MarginContainer
	var logo := view.get_node("MarginContainer/VBoxContainer/ChatScroll/ChatFeed/EmptyState/Content/Logo") as TextureRect
	var mode := view.get_node("MarginContainer/VBoxContainer/Composer/ComposerContent/ComposerActions/ModeSelector") as Control
	_expect(margin.get_theme_constant("margin_left") == UiMetrics.scaled_int(10), "dock margins should follow the effective editor scale")
	_expect(logo.custom_minimum_size == UiMetrics.scaled_vector(Vector2(60, 60)), "empty-state logo geometry should follow the effective editor scale")
	var minimum_mode_size := UiMetrics.scaled_vector(Vector2(82, 24))
	_expect(mode.custom_minimum_size.x >= minimum_mode_size.x and mode.custom_minimum_size.y >= minimum_mode_size.y, "composer controls should preserve their scaled minimum target")
	view.prompt_input.text = ""
	view._sync_prompt_height()
	for frame in range(8):
		await process_frame
	var line_height: float = view.prompt_input.get_line_height()
	var style_height: float = view.prompt_input.get_theme_stylebox("normal").get_minimum_size().y
	_expect(view.prompt_input.custom_minimum_size.y == ceilf(ChatWindow.PROMPT_MIN_LINES * line_height + style_height), "composer height should derive from scaled editor font metrics")
	var image := Image.create(32, 32, false, Image.FORMAT_RGBA8)
	image.fill(Color.WHITE)
	var record: Dictionary = ImageAttachments.prepare_image(image)["image"]
	_test_composer_mode_shortcut(view, record)
	_expect(view.image_icon_view.size.is_equal_approx(UiMetrics.scaled_vector(Vector2(20, 20))), "attachment artwork must use 20 px editor-scaled geometry")
	_expect(view.image_button.custom_minimum_size.is_equal_approx(UiMetrics.scaled_vector(Vector2(28, 28))), "the attachment button must retain its 28 px editor-scaled minimum target")
	_expect(view.send_icon_view.size.is_equal_approx(UiMetrics.scaled_vector(Vector2(22, 22))), "Send artwork must retain its 22 px editor-scaled geometry")
	view._session_resumable = false
	view._sync_image_button("unsupported")
	var disabled_tint: Color = view.image_icon_view.self_modulate
	_expect(view.image_button.disabled and disabled_tint.a < 1.0, "view-only attachment input must be non-clickable with visibly dimmed artwork")
	view._session_resumable = true
	view._sync_image_button("supported")
	_expect(not view.image_button.disabled and view.image_icon_view.self_modulate.r > disabled_tint.r, "supported input must restore available icon appearance")
	view._sync_image_button("unknown")
	_expect(not view.image_button.disabled and view.image_button.tooltip_text.contains("unconfirmed"), "unconfirmed image input still permits text files")
	var composer_position: Vector2 = view.composer.global_position
	var composer_size: Vector2 = view.composer.size
	var conversation_rect: Rect2 = view.chat_scroll.get_global_rect()
	var empty_state_rect: Rect2 = view.empty_state.get_global_rect()
	view._draft_images = [record]
	view._refresh_attachment_tray()
	# Allow MarginContainer and nested containers to complete their deferred sorts.
	for frame in range(8):
		await process_frame
	var tray_rect: Rect2 = view._attachment_tray.get_global_rect()
	_expect(tray_rect.size.y <= UiMetrics.scaled(90), "attachment tray must remain one thumbnail row after real editor container layout")
	_expect(tray_rect.position.y >= view.composer.global_position.y - UiMetrics.scaled(100) and tray_rect.end.y <= view.composer.global_position.y, "attachment tray must occupy only the strip above the composer, never the dock/header")
	_expect(view.composer.global_position.is_equal_approx(composer_position) and view.composer.size.is_equal_approx(composer_size), "attaching an image must not move or resize the composer: before %s / %s, after %s / %s" % [composer_position, composer_size, view.composer.global_position, view.composer.size])
	_expect(view.chat_scroll.get_global_rect().is_equal_approx(conversation_rect) and view.empty_state.get_global_rect().is_equal_approx(empty_state_rect), "attachment overlay must not shrink the conversation or recenter the empty state")
	_expect(tray_rect.size.x <= UiMetrics.scaled(64) and view._attachment_tray.get_theme_stylebox("panel") is StyleBoxEmpty, "single thumbnail must float without a full-width section background")
	var remove_button := view._attachment_tray._row.get_child(0).get_child(1) as Button
	_expect(remove_button.size.x <= UiMetrics.scaled(24) and remove_button.size.y <= UiMetrics.scaled(24), "thumbnail removal must stay compact with real editor font/theme: %s" % remove_button.size)
	view._session_resumable = false
	view._on_image_button_pressed()
	_expect(view._image_picker == null, "unavailable image action must not open the picker even on a manually emitted action")
	view._session_resumable = true
	view.task_list_panel.set_tasks([{"content": "Attachment layout check", "status": "in_progress"}])
	view._draft_images = [record, record, record, record]
	view._refresh_attachment_tray()
	for frame in range(8):
		await process_frame
	_expect(view._attachment_tray.size.y <= UiMetrics.scaled(90) and view.get_combined_minimum_size().x <= UiMetrics.scaled(300), "four thumbnails must retain one row without widening the narrow dock")
	_expect(not view._attachment_tray.get_global_rect().intersects(view.task_list_panel.get_global_rect()), "attachment strip must not cover a visible task checklist")
	var reference_conversation_rect: Rect2 = view.chat_scroll.get_global_rect()
	view._draft_script_paths = ["res://scripts/very_long_reference_filename_%d.gd" % 0, "res://scripts/player.gd", "res://scripts/game_manager.gd", "res://scripts/menu.gd"]
	view._refresh_script_reference_tray()
	for frame in 8:
		await process_frame
	_expect(view._script_reference_tray.get_global_rect().end.y <= view._attachment_tray.global_position.y and view._script_reference_tray.size.x <= view.composer.size.x, "script chips must fit above images without covering thumbnails or the checklist")
	_expect(view.chat_scroll.get_global_rect().is_equal_approx(reference_conversation_rect) and view.composer.size.is_equal_approx(composer_size), "script chips must preserve conversation and composer geometry")
	await _test_view_latest(view)
	await _test_attachment_routes(view)
	view._draft_script_paths.clear()
	view._refresh_script_reference_tray()
	view._draft_images.clear()
	view._refresh_attachment_tray()
	view._remove_draft_image(0)
	for frame in range(4):
		await process_frame
	_expect(not view._attachment_tray.visible, "removing attachments must hide the floating overlay")
	await _test_request_budget_header(view)
	view.main_content.hide()
	view.settings_view.show()
	await _test_script_edit_settings_layout(view.settings_view)
	await _test_account_layout(view)
	view.settings_view._show_section("about")
	var links: Array[Button] = []
	for link_name in ["AboutDocsLink", "AboutWebsiteLink", "AboutGitHubLink", "AboutIssuesLink", "AboutDiscussionsLink"]:
		links.append(view.settings_view.find_child(link_name, true, false) as Button)
	# Exercise actual editor typography and larger fonts after deferred layout.
	for font_multiplier in [1.0, 1.5, 2.0]:
		for link in links:
			for label in link.get_parent().find_children("*", "Label", true, false):
				if not label.has_meta("original_font_size"):
					label.set_meta("original_font_size", label.get_theme_font_size("font_size"))
				label.add_theme_font_size_override("font_size", roundi(label.get_meta("original_font_size") * font_multiplier))
		for frame in range(8):
			await process_frame
		for link in links:
			var frame_rect: Rect2 = link.get_global_rect().grow(0.5)
			for label in link.get_parent().find_children("*", "Label", true, false):
				_expect(frame_rect.encloses(label.get_global_rect()), "%s text must fit its clickable background at %.1fx font size" % [link.name, font_multiplier])
			var row: Control = link.get_parent()
			var next: Control = row.get_parent().get_child(row.get_index() + 1)
			_expect(row.get_global_rect().end.y <= next.get_global_rect().position.y, "%s must not overlap the following row or heading" % link.name)
		_expect(view.settings_view.get_combined_minimum_size().x <= UiMetrics.scaled(300), "About links with larger fonts must fit the narrow dock")
	view.settings_view._show_section("provider")
	await _test_timeout_card_layout(view.settings_view)
	view.settings_view._load_provider("azure")
	await process_frame
	await process_frame
	_expect(view.settings_view.get_combined_minimum_size().x <= UiMetrics.scaled(300), "Foundry Responses settings must fit the narrow editor dock")
	view.settings_view._on_api_mode_selected(1)
	await process_frame
	await process_frame
	_expect(view.settings_view.continuation_selector.visible and view.settings_view.get_combined_minimum_size().x <= UiMetrics.scaled(300), "Foundry Chat/DeepSeek controls must fit the narrow editor dock")
	view.settings_view.hide()
	view.main_content.show()
	var model_name := "namespace/" + "long-full-model-id-".repeat(24)
	var message_time := Time.get_unix_time_from_datetime_string("2026-12-26T15:29:41")
	for source in ["A short response.", "```gdscript\nprint(1)\n```"]:
		view._render_session_event({
			"type": "message", "kind": "assistant", "sender": "Orca", "text": source,
			"attribution": {"model": model_name, "mode": 0}, "timestamp": message_time, "utc_offset_minutes": 480,
		})
		var panel: Control = view.chat_feed.get_child(view.chat_feed.get_child_count() - 1)
		var heading := panel.find_child("MessageHeader", true, false) as HBoxContainer
		var speaker := heading.get_node("Speaker") as Label
		var clock := heading.get_node_or_null("Timestamp") as Label
		var models := panel.find_children("*", "Label", true, false).filter(func(label): return label.has_meta("orca_response_model"))
		var modes := panel.find_children("*", "Label", true, false).filter(func(label): return label.has_meta("orca_response_mode"))
		_expect(models.size() == 1 and modes.size() == 1, "both plain/code editor responses must have one model/mode footer")
		_expect(clock != null and clock.text == "23:29" and clock.tooltip_text == "2026-12-26 23:29:41 UTC+08:00", "both response types use the recorded local time and exact hover detail")
		if models.is_empty() or modes.is_empty() or clock == null:
			continue
		var model: Label = models[0]
		var response_mode: Label = modes[0]
		var font_sizes := {}
		for label in [model, response_mode, speaker, clock]:
			font_sizes[label] = label.get_theme_font_size("font_size")
		for font_multiplier in [1.0, 1.5, 2.0]:
			for label in font_sizes:
				label.add_theme_font_size_override("font_size", roundi(font_sizes[label] * font_multiplier))
			for _frame in range(8):
				await process_frame
			var card_rect := panel.get_global_rect().grow(0.5)
			_expect(panel.get_combined_minimum_size().x <= UiMetrics.scaled(280) and card_rect.encloses(model.get_global_rect()) and card_rect.encloses(response_mode.get_global_rect()), "model/mode footer must stay inside a narrow real-editor card at %.1fx fonts" % font_multiplier)
			_expect(model.get_global_rect().end.x <= response_mode.get_global_rect().position.x and response_mode.text == "Plan", "long model names must not overlap or displace the response mode")
			_expect(model.tooltip_text == model_name and model.max_lines_visible == 2, "editor footer must preserve full model identity while bounding wrapped height")
			_expect(heading.get_global_rect().grow(0.5).encloses(clock.get_global_rect()) and not speaker.get_global_rect().intersects(clock.get_global_rect()), "timestamp stays on the speaker row without overlap at %.1fx fonts" % font_multiplier)
			_expect(is_equal_approx(clock.get_global_rect().end.x, heading.get_global_rect().end.x), "timestamp aligns with the message text's right inset")
	await _test_timestamp_reveal(view, message_time)
	await _test_request_budget_history(view)
	view.queue_free()
	await process_frame
	await _test_isolated_tools_panel()
	await _test_isolated_review_layout()
	await _test_code_navigation_layout()
	await _test_diff_minimap_navigation()
	if _failures.is_empty():
		print("editor_ui_scale_test: PASS (scale %.2f)" % scale)
		quit(0)
		return
	for failure in _failures:
		printerr("editor_ui_scale_test: ", failure)
	quit(1)


func _test_view_latest(view) -> void:
	# The native editor window has its own minimum width. Set the test surface
	# directly so this case measures a genuinely narrow dock inside it.
	view.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	view.size = UiMetrics.scaled_vector(Vector2(300, 800))
	view.position = Vector2.ZERO
	var scroll: ScrollContainer = view.chat_scroll
	var bar := scroll.get_v_scroll_bar()
	var button: Button = view._view_latest_button
	_expect(not button.is_visible_in_tree() and button.icon != null, "View latest starts hidden and uses a native down arrow")
	for index in 18:
		view._add_message("Orca", "Earlier response %d\nMore conversation content." % index, Color.LIGHT_GREEN, "assistant")
	for frame in 8:
		await process_frame
	_expect(is_equal_approx(view.size.x, UiMetrics.scaled(300)), "View latest is tested at an actual 300-unit dock width")
	var feed_rect := scroll.get_global_rect()
	var composer_rect: Rect2 = view.composer.get_global_rect()
	var bottom := scroll.scroll_vertical
	var wheel := InputEventMouseButton.new()
	wheel.position = feed_rect.position + UiMetrics.scaled_vector(Vector2(24, 40))
	wheel.global_position = wheel.position
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	wheel.factor = 1.0
	root.push_input(wheel, true)
	wheel.pressed = false
	root.push_input(wheel, true)
	await process_frame
	_expect(scroll.scroll_vertical < bottom and button.is_visible_in_tree(), "an actual wheel scroll up should reveal View latest")
	_expect(scroll.get_global_rect().is_equal_approx(feed_rect) and view.composer.get_global_rect().is_equal_approx(composer_rect), "showing View latest must not change feed or composer geometry")

	var original_font := button.get_theme_font_size("font_size")
	var original_locale := Localization.language()
	button.add_theme_font_size_override("font_size", original_font * 2)
	for locale in Localization.LOCALES:
		Localization.select_language(locale)
		for frame in 4:
			await process_frame
		var button_rect := button.get_global_rect()
		var caption_width := button.get_theme_font("font").get_string_size(button.tr(button.text), HORIZONTAL_ALIGNMENT_LEFT, -1, original_font * 2).x
		_expect(button.is_visible_in_tree() and button.size.x > caption_width and scroll.get_global_rect().encloses(button_rect),
			"View latest fits the viewport with its full 2x caption (%s): button %s, caption %.1f, feed %s" % [locale, button_rect, caption_width, scroll.get_global_rect()])
		_expect(not button_rect.intersects(bar.get_global_rect()) and button_rect.end.y <= view._script_reference_tray.global_position.y,
			"View latest clears the scrollbar and both trays (%s): button %s, scrollbar %s, tray %s" % [locale, button_rect, bar.get_global_rect(), view._script_reference_tray.get_global_rect()])
	Localization.select_language(original_locale)
	button.add_theme_font_size_override("font_size", original_font)

	view.main_content.hide()
	_expect(not button.is_visible_in_tree(), "View latest is hidden when the chat view is closed")
	view.main_content.show()
	await process_frame
	_expect(button.is_visible_in_tree(), "returning to the chat should preserve the reader's place")
	await _hover_control(button)
	var hovered := root.gui_get_hovered_control()
	var point := button.get_global_rect().get_center()
	var reading_offset := scroll.scroll_vertical
	wheel.position = point
	wheel.global_position = point
	wheel.pressed = true
	root.push_input(wheel, true)
	wheel.pressed = false
	root.push_input(wheel, true)
	await process_frame
	_expect(scroll.scroll_vertical < reading_offset, "the floating button must let wheel scrolling continue beneath it")

	var click := InputEventMouseButton.new()
	click.position = point
	click.global_position = click.position
	click.button_index = MOUSE_BUTTON_LEFT
	click.button_mask = MOUSE_BUTTON_MASK_LEFT
	click.pressed = true
	root.push_input(click, true)
	click.button_mask = 0
	click.pressed = false
	root.push_input(click, true)
	await process_frame
	_expect(bar.value >= bar.max_value - bar.page - 1 and not button.is_visible_in_tree(),
		"an actual click should return to the bottom and hide View latest: at %s in %s, hover %s, scroll %.1f / %.1f"
		% [click.position, root.get_visible_rect(), hovered, bar.value, bar.max_value - bar.page])
	view._clear_chat_feed()
	view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await process_frame


func _test_attachment_routes(view) -> void:
	var tray: PanelContainer = view._script_reference_tray
	var filenames := ["Settings.gd", "Diseño.md", "動作.log", "Plan.pdf", "clips.mp4", "Voice.wav", "Rig.glb", "Assets.zip", "level.orcarec"]
	var snapshot := {"metadata": {"bytes": 80000, "lines": 2000}}
	var reference := {"name": filenames.back(), "kind": "reference", "bytes": 24}
	var source := "/synthetic/원래 이름/" + str(filenames.back())
	var records := [{"filepath": "res://scripts/" + filenames[0]}, {"name": filenames[1], "content": "Settings"}]
	for index in range(2, 8):
		records.append({"name": filenames[index], "snapshot": snapshot})
	records.append(reference.merged({"state": "ready", "draft_path": source}))
	var routes := ["Script source", "Full text on Send", "Searchable this turn", "PDF pages", "Video samples",
		"Audio levels", "Structure only", "ZIP entries", "Uninspected"]
	tray.configure(records)
	view._position_attachment_tray()
	var original_locale := Localization.language()
	for locale in ["en", "es", "ja", "ko", "zh_CN"]:
		Localization.select_language(locale)
		for frame in 4:
			await process_frame
		for index in filenames.size():
			var chip := tray._grid.get_child(index).get_child(0) as Button
			var route := chip.get_node("AttachmentRoute") as Label
			_expect(chip.text == filenames[index] and route.text == Localization.message(routes[index]),
				"locale switches update the route without translating the original filename: " + locale)
			_expect(chip.get_global_rect().grow(0.5).encloses(route.get_global_rect()),
				"localized route labels stay inside narrow scrollable chips: " + locale)
	var frozen := tray._grid.get_child(8).get_child(0) as Button
	_expect(frozen.tooltip_text.begins_with(source + "\n"), "frozen reference retains its exact local path across locale changes")
	var frozen_route := frozen.get_node("AttachmentRoute") as Label
	frozen_route.add_theme_font_size_override("font_size", frozen_route.get_theme_font_size("font_size") * 2)
	for frame in 4:
		await process_frame
	_expect(frozen.get_global_rect().grow(0.5).encloses(frozen_route.get_global_rect()),
		"an existing attachment route stays inside its chip after a font change")
	Localization.select_language("en")
	var wav := tray._grid.get_child(5).get_child(0) as Button
	_expect(wav.tooltip_text.contains("asks before sending"), "WAV draft distinguishes local inspection from separately approved full transmission")
	tray.configure([reference, {"name": "Voice.wav", "bytes": 44}, {"name": filenames[1], "content": "Settings"}], false)
	for index in 3:
		var chip := tray._grid.get_child(index).get_child(0) as Button
		var route := chip.get_node("AttachmentRoute") as Label
		_expect(route.text == ("File receipt" if index < 2 else "Full text attached"),
			"sent-message receipts distinguish expired access from retained inline text")
		if index < 2:
			_expect(chip.tooltip_text.contains("Reattach") and not chip.tooltip_text.contains("Turn ended"),
				"receipt does not claim the turn ended while it may still be active")
	Localization.select_language(original_locale)
	view._refresh_script_reference_tray()


func _test_isolated_tools_panel() -> void:
	var holder := Control.new()
	holder.size = UiMetrics.scaled_vector(Vector2(300, 700))
	get_root().add_child(holder)
	Localization.attach(holder)
	var original_locale := Localization.language()
	Localization.select_language("en")
	var settings := EditorInterface.get_editor_settings()
	var previous_model: Variant = settings.get_setting("orca/providers/openai/model")
	settings.set_setting("orca/providers/openai/model", "gpt-4o")
	var controller := AgentController.new()
	holder.add_child(controller)
	var broker := RuntimeProbe.new()
	holder.add_child(broker)
	var panel := IsolatedToolsPanel.new()
	holder.add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	panel.bind_session(controller, broker)
	var eligible := not panel._toggle.disabled
	_expect(broker.attempts == 0 and not panel._documentation.visible, "opening System does not probe or enable documentation")
	if eligible:
		_expect(panel._status.text.contains("offline on sample data"), "preflight tells users how the local check handles their files")
		controller.set_mode(AgentController.AgentMode.PLAN)
		panel._refresh()
		panel._toggle.pressed.emit()
		_expect(panel._toggle.disabled and panel._status.text.contains("Use Work") and broker.attempts == 0, "Plan cannot start a probe")
		controller.set_mode(AgentController.AgentMode.BUILD)
		panel._refresh()
		panel._toggle.pressed.emit()
		_expect(panel._checking and panel._toggle.disabled, "a pending preflight disables the check action")
		panel.hide()
		panel._toggle.pressed.emit()
		panel.show()
		broker.probe_finished.emit()
		_expect(broker.attempts == 1 and controller.isolated_tools_status().is_empty() and not panel._documentation.visible,
			"closing System invalidates preflight even when reopened before the successful proof")
		panel._toggle.pressed.emit()
		broker.probe_finished.emit()
		_expect(not controller.isolated_tools_status().is_empty() and panel._documentation.visible
			and not panel._documentation.button_pressed and panel._status.text.contains("Python 3.12.3"),
			"visible preflight enables only the current session and keeps documentation off")
		panel._toggle.pressed.emit()
		_expect(controller.isolated_tools_status().is_empty() and not panel._documentation.visible, "the existing disable action revokes isolated analysis")

		var reasons := {
			"packages": "could not verify its local components or the system packages",
			"controls": "Sandbox controls are missing or could not be verified",
			"self_test": "The local sandbox self-test did not pass",
			"cleanup": "Reopen Orca before checking again",
		}
		for issue in reasons:
			panel._toggle.pressed.emit()
			if issue == "cleanup":
				panel.hide()
				panel.show()
			broker.issue = issue
			broker.probe_finished.emit()
			_expect(panel._status.text.contains(reasons[issue]) and controller.isolated_tools_status().is_empty()
				and not panel._documentation.visible and panel._toggle.disabled == (issue == "cleanup"),
				"preflight shows its bounded failure reason and keeps analysis off: " + issue)
		var attempts := broker.attempts
		panel._toggle.pressed.emit()
		_expect(broker.attempts == attempts, "unconfirmed cleanup prevents another check in the same panel")
	else:
		_expect(panel._toggle.disabled and panel._status.text.begins_with("Unavailable"), "unsupported hosts explain why the check is disabled")

	var english_status := panel._status.text
	for node in panel.get_children():
		node.add_theme_font_size_override("font_size", node.get_theme_font_size("font_size") * 2)
	for locale in ["es", "ja", "ko", "zh_CN"]:
		Localization.select_language(locale)
		for frame in 8:
			await process_frame
		var bounds := panel.get_global_rect().grow(0.5)
		_expect(panel._status.text != english_status and panel._toggle.disabled
			and panel.size.x <= holder.size.x + 0.5, "localized failure stays disabled and fits the narrow panel: " + locale)
		for node in panel.get_children():
			if node.visible:
				_expect(bounds.encloses(node.get_global_rect()), "isolated analysis control stays inside its panel: " + locale)
	settings.set_setting("orca/providers/openai/model", previous_model)
	Localization.select_language(original_locale)
	holder.queue_free()
	await process_frame


func _test_isolated_review_layout() -> void:
	var holder := Control.new()
	holder.size = UiMetrics.scaled_vector(Vector2(300, 700))
	get_root().add_child(holder)
	var run := IsolatedJobReviewCard.new()
	var multi := IsolatedJobReviewCard.new()
	var legacy := IsolatedJobReviewCard.new()
	var share := IsolatedJobReviewCard.new()
	var dependency := IsolatedJobReviewCard.new()
	var documentation := IsolatedJobReviewCard.new()
	var original_locale := Localization.language()
	Localization.select_language("en")
	for card in [run, multi, legacy, share, dependency, documentation]:
		holder.add_child(card)
		card.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	var endpoint := "https://provider.example/chat/completions"
	var source := "/synthetic/precise-input.orcarec"
	var pin := "a".repeat(64)
	var program := "print('exact preview evidence')"
	var review := {"approval_id": "run", "model": "fixture-model", "endpoint": endpoint,
		"input_path": source, "input_bytes": 24, "input_revision": "snapshot-fixture",
		"job": {"arguments": ["literal", "a b"], "program": program, "program_sha256": program.sha256_text(), "output_kind": "png"},
		"runner": {"runtime_id": "python3", "version": "3.11", "sha256": pin}}
	run.configure(review, 1)
	var inputs := [
		{"local_path": source, "bytes": 24, "revision": "snapshot-fixture"},
		{"local_path": "/synthetic/" + "long-directory/".repeat(12) + "precise-input.orcarec", "bytes": 65, "revision": "second-revision"},
		{"local_path": "res://synthetic/third/with spaces.orcarec", "bytes": 81, "revision": "third-revision"},
		{"local_path": "/synthetic/fourth.orcarec", "bytes": 37, "revision": "fourth-revision"},
	]
	for input in inputs:
		input.make_read_only()
	inputs.make_read_only()
	multi.configure(review.merged({"approval_id": "multi", "inputs": inputs}, true), 1)
	legacy.configure(review.merged({"runner": {"runtime_id": "busybox", "version": "1.36.1", "sha256": pin}}, true), 1)
	_expect(run._details.text.contains("Required JSON output: /work/summary.json (up to 16 KiB)")
		and run._details.text.contains("JSON fields: coverage, data") and run._details.text.contains("256 × 256 and 96 KiB"),
		"Python Run shows the required generic summary and larger declared preview limit")
	_expect(legacy._details.text.contains("16 × 16 and 1024 bytes"), "legacy Run keeps its original preview limits")
	_expect(not run._details.text.contains("/inputs/1") and multi._details.text.begins_with("Frozen files: 4 · Total: 207 bytes (limit: 128 MiB)")
		and multi._disclosure.text.contains("read-only access") and multi._disclosure.text.contains("separate approval"),
		"multi-input Python Run identifies the exact total and cap without changing single-input mappings")
	var image := Image.create(160, 128, false, Image.FORMAT_RGB8)
	image.fill(Color.SKY_BLUE)
	var preview: Dictionary = ImageAttachments.prepare_image(image)["image"]
	var png_bytes := Marshalls.base64_to_raw(preview["data"]).size()
	var excerpt := '{"coverage":"partial","data":"日本語 · café"}'
	share.configure_share(review.merged({"approval_id": "share", "excerpt": excerpt, "preview": preview}, true), 1)
	_expect(share._disclosure.text.contains("repeated sends") and share._disclosure.text.contains("during this turn only")
		and share._disclosure.text.contains("may quote the result")
		and share._run.text == "Share for this turn" and share._preview_image.texture != null,
		"one approval discloses repeated transmission of the exact excerpt and preview in the current turn")
	_expect(share._details.text.contains("JSON excerpt: %d bytes (UTF-8)" % excerpt.to_utf8_buffer().size())
		and share._details.text.contains("PNG: 160 × 128 · %d bytes\nSHA-256: %s" % [png_bytes, preview["id"]]),
		"Share shows exact UTF-8 and PNG byte counts and the reviewed image digest")
	var dependency_url := "https://assets.example/commit/tool.py"
	dependency.configure_resource(review.merged({"kind": "prepare_isolated_dependency", "resource": {
		"id": "tool", "version": "1.0.0", "license": "MIT", "requires": "python3", "requires_version": "3.11.0",
		"url": dependency_url, "bytes": 726, "sha256": pin, "mount": "/fixture/tool.py",
	}}, true), 1)
	_expect(dependency._details.text.contains(dependency_url) and dependency._details.text.contains(pin)
		and dependency._details.text.contains("726 bytes") and not dependency._details.text.contains("Archive:"),
		"direct dependency review shows exact source and member pin without an archive")
	var documentation_url := "https://docs.example/reference/topic"
	documentation.configure_resource(review.merged({"kind": "lookup_isolated_documentation", "resource": {
		"url": documentation_url, "topic": "sample-topic", "max_bytes": 1024,
	}}, true), 1)
	_expect(documentation._details.text.contains(documentation_url + "\n") and not documentation._details.text.contains("topic=")
		and documentation._details.text.contains("Download: up to 64 KiB") and documentation._details.text.contains("Excerpt to model: up to 1024 bytes"),
		"HTTPS documentation review shows the exact URL and distinguishes the download and excerpt ceilings")
	for card in [run, multi, share, dependency, documentation]:
		for node in [card._details, card._disclosure, card._run, card._cancel]:
			node.add_theme_font_size_override("font_size", node.get_theme_font_size("font_size") * 2)
	for locale in ["es", "ja", "ko", "zh_CN"]:
		Localization.select_language(locale)
		for frame in 8:
			await process_frame
		_expect(share._run.atr(share._run.text) != share._run.text and share._approval_id == "share"
			and share._program.text == excerpt and share._details.text.contains(endpoint)
			and share._details.text.contains(preview["id"]), "locale changes preserve exact Share evidence and the pending decision")
		_expect(run._details.text.contains(source) and run._program.text == program and dependency._details.text.contains(dependency_url)
			and documentation._details.text.contains(documentation_url), "locale changes preserve source paths and resource URLs")
		var input_template := Localization.message("Read-only input: %s\nFrozen file: %s (%d bytes)\nRevision: %s\n\n")
		var end := 0
		for index in inputs.size():
			var input: Dictionary = inputs[index]
			var path := ProjectSettings.globalize_path(input["local_path"])
			var row := input_template % ["/inputs/%d" % index, JSON.stringify(path), input["bytes"], input["revision"]]
			var start := multi._details.text.find(row, end)
			_expect(start >= end and multi._approval_id == "multi" and multi._program.text == program,
				"each complete path, byte count and revision keeps its read-only guest slot after a locale refresh: %s / %d" % [locale, index])
			end = start + row.length()
		for card in [run, multi, share, dependency, documentation]:
			var bounds: Rect2 = card.get_global_rect().grow(0.5)
			_expect(card.size.x <= holder.size.x + 0.5 and bounds.encloses(card._run.get_global_rect())
				and bounds.encloses(card._cancel.get_global_rect()), "localized review actions stay inside 300 units at larger fonts: " + locale)
	var decisions := []
	share.run_decision_requested.connect(func(id: String, turn: int, approve: bool): decisions.append([id, turn, approve]))
	share._run.pressed.emit()
	share._run.pressed.emit()
	_expect(decisions == [["share", 1, true]], "locale changes preserve a single approval decision")
	Localization.select_language(original_locale)
	holder.queue_free()
	await process_frame


func _test_timestamp_reveal(view, message_time: int) -> void:
	view._clear_chat_feed()
	view.task_list_panel.set_tasks([])
	var sent := {"kind": "user", "timestamp": message_time, "utc_offset_minutes": 480}
	var received := {"kind": "assistant", "timestamp": message_time, "utc_offset_minutes": 480}
	var prompt: RichTextLabel = view._add_message("User", "Show me an example.", Color.LIGHT_SKY_BLUE, "user", sent)
	var user_clock: Label = view._response_panel(prompt).find_child("Timestamp", true, false)
	view._add_final_assistant_message("Orca", "```gdscript\nprint(1)\n```", Color.LIGHT_GREEN, {"model": "example", "mode": 1}, received)
	var reply: Control = view.chat_feed.get_child(-1)
	var reply_clock := reply.find_child("Timestamp", true, false) as Label
	var code := reply.find_children("*", "CodeEdit", true, false)[0] as CodeEdit
	var model := reply.find_children("*", "Label", true, false).filter(func(label): return label.has_meta("orca_response_model"))[0] as Label
	await _hover_control(view.header)
	for clock in [user_clock, reply_clock]:
		_expect(clock.self_modulate.a == 0, "timestamps start transparent on both message types")
		_expect(clock.accessibility_name == "2026-12-26 23:29:41 UTC+08:00" and clock.accessibility_name == clock.tooltip_text, "full timestamp details remain accessible while transparent")

	var prompt_bounds := prompt.get_global_rect()
	var reply_bounds := reply.get_global_rect()
	await _hover_control(prompt)
	_expect(user_clock.self_modulate.a == 1 and reply_clock.self_modulate.a == 0, "hovering selectable text reveals only its own time")
	_expect(prompt.get_global_rect() == prompt_bounds, "revealing the send time keeps the prompt in place")
	await _hover_control(code)
	_expect(user_clock.self_modulate.a == 0 and reply_clock.self_modulate.a == 1, "moving onto a nested code editor switches the revealed message")
	_expect(reply.get_global_rect() == reply_bounds, "revealing the reply time keeps the card in place")
	await _hover_control(model)
	_expect(reply_clock.self_modulate.a == 1, "the model footer belongs to the same hover target")
	await _hover_control(reply_clock)
	_expect(root.gui_get_hovered_control() == reply_clock and reply_clock.self_modulate.a == 1, "the timestamp itself remains a native tooltip target")

	prompt.grab_focus()
	_press_tab()
	await _hover_control(view.header)
	_expect(code.has_focus() and reply_clock.self_modulate.a == 1, "tabbing into the reply keeps the time visible after mouse exit")
	prompt.grab_focus()
	await create_timer(0.2).timeout
	_expect(user_clock.self_modulate.a == 1 and reply_clock.self_modulate.a == 0, "keyboard focus alone reveals the corresponding time")
	prompt.release_focus()
	await create_timer(0.2).timeout
	_expect(user_clock.self_modulate.a == 0 and reply_clock.self_modulate.a == 0, "leaving both cards hides both times")


func _hover_control(control: Control) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = control.get_global_rect().get_center()
	motion.global_position = motion.position
	root.warp_mouse(motion.position)
	await process_frame
	root.push_input(motion, true)
	await create_timer(0.2).timeout


func _test_code_navigation_layout() -> void:
	var holder := Control.new()
	holder.size = UiMetrics.scaled_vector(Vector2(300, 700))
	get_root().add_child(holder)
	var group = ToolActivityGroup.new()
	holder.add_child(group)
	group.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await process_frame
	var card = group.add_tool("navigation-layout", "find_symbol_references", {"symbol": "health_changed"})
	var path := "res://tests/fixtures/gdscript_function_reader_fixture.gd"
	var matches := []
	for index in 30:
		matches.append({"filepath": path, "line": index + 1, "column": 4, "name": "health_changed", "kind": "identifier", "role": "reference_candidate", "preview": "Long source excerpt " + "context ".repeat(25)})
	group.complete_tool("navigation-layout", {"content": "Saved lexical candidates, not resolved references.", "outcome": "completed", "data": {"matches": matches, "open_path": path, "open_line": 1, "open_column": 4}}, 5)
	group.set_expanded(true)
	card._toggle_details()
	var font: int = card._header_button.get_theme_font_size("font_size")
	for multiplier in [1.0, 1.5, 2.0]:
		for control in [group._header_button, card._header_button, card._status_label, card._open_button, card._details] + card._match_list.get_children():
			control.add_theme_font_size_override("font_size", roundi(font * multiplier))
		for _frame in 8:
			await process_frame
		_expect(group.get_combined_minimum_size().x <= UiMetrics.scaled(300) and group.size.x <= UiMetrics.scaled(300), "navigation groups must fit an actual 300-unit editor surface at %.1fx fonts" % multiplier)
		_expect(card._match_scroll.size.x <= card.size.x and card._match_scroll.custom_minimum_size.y == UiMetrics.scaled(160), "result rows must stay in their bounded editor-scaled scroll region")
		for button in card._match_list.get_children():
			_expect(button.size.x <= card._match_scroll.size.x and button.tooltip_text.begins_with(path), "each clipped result must retain complete location/source tooltip without widening the editor dock")
	holder.queue_free()
	await process_frame


func _test_request_budget_header(view) -> void:
	var was_visible: bool = view.metrics_row.visible
	var original_usage: Dictionary = view._last_usage_summary.duplicate(true)
	var context_font: int = view.context_label.get_theme_font_size("font_size")
	var cost_font: int = view.cost_label.get_theme_font_size("font_size")
	var usage_signal: Signal = view.agent_controller.session_usage_changed
	var usage_callback := Callable(view, "_sync_session_usage")
	var was_connected := usage_signal.is_connected(usage_callback)
	_expect(was_connected, "the editor fixture must begin with normal controller usage updates connected")
	# This layout check injects UI-only usage, not a controller request. Catalog
	# completion can emit the idle controller's real usage between deferred sorts.
	if was_connected:
		usage_signal.disconnect(usage_callback)
	view.metrics_row.show()
	view._sync_session_usage({"context_tokens": 4088, "context_limit": 32768, "completed_requests": 5, "cost_available": true, "cost_usd": 0.0012, "request_budget": {"estimated_tokens": 38000, "context_limit": 32768, "input_budget": 24576, "output_reserve": 8192, "tool_reserve": 0, "status": "blocked", "active": false}})
	for multiplier in [1.0, 1.5, 2.0]:
		view.context_label.add_theme_font_size_override("font_size", roundi(context_font * multiplier))
		view.cost_label.add_theme_font_size_override("font_size", roundi(cost_font * multiplier))
		# Exercise the refresh race at every font size without depending on HTTP timing.
		view.model_catalog_service.call_deferred("emit_signal", "metadata_updated")
		for frame in 8:
			await process_frame
		var bounds: Rect2 = view.metrics_row.get_global_rect().grow(0.5)
		_expect(bounds.encloses(view.context_label.get_global_rect()) and bounds.encloses(view.cost_label.get_global_rect()), "estimated request and cost labels must remain inside the narrow header at larger fonts")
		_expect(view.context_label.get_global_rect().end.x <= view.cost_label.get_global_rect().position.x and view.get_combined_minimum_size().x <= UiMetrics.scaled(300), "long request estimates must clip without overlapping cost or widening the dock")
		_expect(view.context_label.tooltip_text.contains("38000") and view.context_label.tooltip_text.contains("24576"), "clipped request estimates must retain complete tooltip details at %.1fx fonts: %s" % [multiplier, view.context_label.tooltip_text])
	view.context_label.add_theme_font_size_override("font_size", context_font)
	view.cost_label.add_theme_font_size_override("font_size", cost_font)
	if was_connected:
		usage_signal.connect(usage_callback)
	usage_signal.emit({"context_tokens": 2048, "completed_requests": 1})
	_expect(view.context_label.text == "Context 2.0k", "normal controller usage updates must resume after the isolated layout check")
	usage_signal.emit(original_usage)
	view.metrics_row.visible = was_visible


func _test_request_budget_history(view) -> void:
	var settings := EditorInterface.get_editor_settings()
	settings.set_setting(Config.SETTING_PROVIDER, "openai")
	settings.set_setting("orca/providers/openai/api_key", "synthetic")
	settings.set_setting("orca/providers/openai/model", "gpt-4o")
	var api := Harness.TestApi.new()
	var controller = view.agent_controller
	controller.set_api_client_for_testing(api)
	view._start_new_session()
	view.prompt_input.text = "Report a healthy request."
	view.send_button.pressed.emit()
	_expect(api.requests.size() == 1, "the fixture dispatches one healthy request")
	if api.requests.is_empty(): return
	api.busy = false
	api.request_completed.emit(api.requests[0]["id"], {"model": "gpt-4o", "usage": {"prompt_tokens": 80,
		"completion_tokens": 20, "total_tokens": 100}, "choices": [{"message": {"content": "Healthy."}}]})
	await process_frame
	var healthy: String = view._session["id"]
	_expect(view.context_label.text == "Context 100 / 128.0k", "the healthy conversation shows its provider-reported usage")

	view._start_new_session()
	var constrained_model := "gpt-4o-orca-budget-fixture"
	settings.set_setting("orca/providers/openai/model", constrained_model)
	ModelMetadata.set_runtime_metadata("openai", constrained_model, {"context_window": 32768})
	view.prompt_input.text = "超出预算 ".repeat(8000)
	view.send_button.pressed.emit()
	await process_frame
	var blocked: Dictionary = view._last_usage_summary.get("request_budget", {})
	_expect(api.requests.size() == 1 and blocked.get("status") == "blocked" and blocked.get("context_limit") == 32768
		and view.metrics_row.is_visible_in_tree() and view.context_label.text.begins_with("Request ~"),
		"a real 32K request is blocked locally and displays its own estimate in a new conversation")

	view.history_button.pressed.emit()
	view.history_view.session_requested.emit(healthy)
	_expect(view._session["id"] == healthy and view.metrics_row.is_visible_in_tree(), "History restores the healthy conversation directly")
	var state: Dictionary = controller._session_usage_summary()
	_expect(not state.has("request_budget") and state.get("context_tokens") == 100 and state.get("context_limit") == 128000,
		"L08: restored usage excludes the previous conversation's transient estimate")
	_expect(view.context_label.text == "Context 100 / 128.0k" and not view.context_label.tooltip_text.contains("Local request estimate"),
		"L08: History updates the visible context and tooltip immediately: " + view.context_label.text)
	_expect(api.requests.size() == 1, "restoring History does not replay either request")
	ModelMetadata.remove_runtime_metadata("openai", constrained_model)


func _test_timeout_card_layout(settings) -> void:
	# Native editor Windows enforce a wider minimum than the requested test size.
	# Constrain our owned dock independently so this measures actual narrow layout.
	var host: Control = settings.get_parent()
	var original_anchor := host.anchor_right
	var original_offset := host.offset_right
	host.anchor_right = host.anchor_left
	host.offset_right = host.offset_left + UiMetrics.scaled(300)
	var compact_heights := {}
	for provider_id in ["azure", "ollama"]:
		settings._load_provider(provider_id)
		for custom in ([false, true] if provider_id == "azure" else [true]):
			settings.custom_timeouts_toggle.button_pressed = custom
			for font_multiplier in [1.0, 1.5, 2.0]:
				for label in settings.request_timeouts_section.find_children("*", "Label", true, false):
					if not label.has_meta("original_font_size"):
						label.set_meta("original_font_size", label.get_theme_font_size("font_size"))
					label.add_theme_font_size_override("font_size", roundi(label.get_meta("original_font_size") * font_multiplier))
				for input in [settings.response_start_timeout_input, settings.stream_inactivity_timeout_input]:
					input.get_line_edit().add_theme_font_size_override("font_size", roundi(settings._body_font_size * font_multiplier))
				for frame in range(8):
					await process_frame
				_expect(settings.get_combined_minimum_size().x <= UiMetrics.scaled(300), "timeout cards must fit the narrow dock at %.1fx fonts" % font_multiplier)
				_expect(settings.size.x <= UiMetrics.scaled(300) + 0.5, "timeout layout must be measured at an actual 300-unit width")
				var bounds: Rect2 = settings.request_timeouts_panel.get_global_rect().grow(0.5)
				for control in settings.request_timeouts_section.find_children("*", "Control", true, false):
					if control.is_visible_in_tree():
						_expect(bounds.encloses(control.get_global_rect()), "timeout headings, switch, fields and notes must stay within the card padding")
				var spacing: Control = settings.request_timeouts_margin
				var previous: Control = spacing.get_parent().get_child(spacing.get_index() - 1)
				var next: Control = spacing.get_parent().get_child(spacing.get_index() + 1)
				_expect(bounds.position.y >= previous.get_global_rect().end.y + UiMetrics.scaled(10) and bounds.end.y + UiMetrics.scaled(10) <= next.global_position.y, "timeout card must have visible separation from provider status and compatibility controls")
				if provider_id == "azure":
					if custom:
						_expect(bounds.size.y > compact_heights[font_multiplier], "hosted default state must collapse unused custom controls")
					else:
						compact_heights[font_multiplier] = bounds.size.y
				_expect(settings._timeout_fields.visible == custom and settings._timeout_summary.visible != custom, "the card must show exactly the selected default/custom state")
				if custom:
					for input in [settings.response_start_timeout_input, settings.stream_inactivity_timeout_input]:
						var edit: LineEdit = input.get_line_edit()
						var text_width := edit.get_theme_font("font").get_string_size(edit.text, HORIZONTAL_ALIGNMENT_LEFT, -1, edit.get_theme_font_size("font_size")).x
						_expect(text_width + edit.get_theme_stylebox("normal").get_minimum_size().x <= edit.size.x, "timeout values and second units must remain fully readable")
						_expect(edit.text.ends_with(" s"), "restored values must retain their visible seconds unit")
	host.anchor_right = original_anchor
	host.offset_right = original_offset


func _test_account_layout(view) -> void:
	var settings = view.settings_view
	var tabs := [settings.provider_tab_button, settings.system_tab_button, settings.account_tab_button, settings.about_tab_button]
	for index in 3:
		_expect(tabs[index].get_index() < tabs[index + 1].get_index(), "Account navigation must follow System and precede About")
	_expect(settings.account_tab_button.icon.resource_path.ends_with("profile.svg"), "Account uses the supplied profile icon")
	settings._show_section("account")
	var account = view.account_service
	account.account = {"display_name": "A very long developer display name for narrow account layouts", "plan_name": "Starter", "allowance": {"available_units": 5000000, "reserved_units": 1234567}}
	account._tokens = {"session_id": "fixture-session", "access_token": "fixture-not-persisted"}
	account.state = "connected"
	account.status = "Your account is connected. Choose Orca Cloud in Provider settings."
	settings._render_account()
	for multiplier in [1.0, 1.5, 2.0]:
		for label in settings.account_scroll.find_children("*", "Label", true, false):
			if not label.has_meta("account_base_font"):
				label.set_meta("account_base_font", label.get_theme_font_size("font_size"))
			label.add_theme_font_size_override("font_size", roundi(label.get_meta("account_base_font") * multiplier))
		for frame in 8:
			await process_frame
		_expect(settings.get_combined_minimum_size().x <= UiMetrics.scaled(300), "Account must fit the narrow dock at larger fonts")
		for button in [settings.account_use_models_button, settings.account_refresh_button, settings.account_console_button, settings.account_sign_out_button]:
			_expect(button.get_global_rect().size.x <= settings.account_scroll.size.x, "Account action must remain inside its scroll surface")
	_expect(settings._account_usage_label.text.contains("$5.00") and settings._account_usage_label.text.contains("$1.23"), "Account renders exact integer allowance units")
	if OS.get_environment("ORCA_CAPTURE_ACCOUNT") == "1" and DisplayServer.get_name() != "headless":
		view.get_viewport().get_texture().get_image().save_png("/tmp/opencode/orca-account-settings.png")
	account._tokens.clear()
	account.account.clear()
	account.state = "signed_out"
	settings._render_account()
	_expect(settings.account_sign_in_button.visible and not settings.account_sign_out_button.visible, "Signed-out account has the browser connection action")


func _test_composer_mode_shortcut(view, record: Dictionary) -> void:
	var previous_session: Dictionary = view._session.duplicate(true)
	var previous_store = view.session_store
	var previous_has_content: bool = view._has_session_content
	var previous_mode: int = view.agent_controller.get_mode()
	var store := MemorySessionStore.new()
	view.session_store = store
	view._session = {"events": [], "mode": previous_mode}
	view._has_session_content = true
	view._draft_images = [record]
	view._draft_script_paths = ["res://scripts/tab_reference.gd"]
	var draft := "Explain this layout\nKeep this draft"
	view.prompt_input.text = draft
	view.prompt_input.grab_focus()
	view.prompt_input.set_caret_line(1)
	view.prompt_input.set_caret_column(7)
	view.prompt_input.select(1, 0, 1, 7)
	var caret_line: int = view.prompt_input.get_caret_line()
	var caret_column: int = view.prompt_input.get_caret_column()
	var selection: String = view.prompt_input.get_selected_text()
	var next_mode := 0 if previous_mode == 1 else 1
	_press_tab()
	_expect(view.agent_controller.get_mode() == next_mode and view.mode_label.text == ("Plan" if next_mode == 0 else "Work"), "real focused composer Tab must switch the controller and visible mode")
	_expect(view.prompt_input.has_focus() and view.prompt_input.text == draft and view.prompt_input.get_caret_line() == caret_line and view.prompt_input.get_caret_column() == caret_column and view.prompt_input.get_selected_text() == selection and view._draft_images == [record] and view._draft_script_paths == ["res://scripts/tab_reference.gd"], "mode switching must preserve focus, draft, caret, selection, and attachments")
	_expect(view._session["mode"] == next_mode and store.saved_modes == [next_mode] and view.mode_button.tooltip_text.contains("Tab to switch modes"), "Tab must use normal session persistence and disclose its shortcut")
	_press_tab({}, true)
	_expect(view.agent_controller.get_mode() == next_mode and store.saved_modes.size() == 1 and view.prompt_input.text == draft and view.prompt_input.has_focus(), "held Tab repeats must not switch again, edit the draft, or steal focus")
	_press_tab()
	_expect(view.agent_controller.get_mode() == previous_mode and store.saved_modes == [next_mode, previous_mode], "a second Tab must switch back and save the selected mode")
	var calls := store.saved_modes.size()
	for modifier in ["shift_pressed", "ctrl_pressed", "alt_pressed", "meta_pressed"]:
		view.prompt_input.grab_focus()
		_press_tab({modifier: true})
		_expect(view.agent_controller.get_mode() == previous_mode and store.saved_modes.size() == calls, "modified Tab must retain native behavior without switching mode: " + modifier)
	view.mode_button.grab_focus()
	_press_tab()
	_expect(view.agent_controller.get_mode() == previous_mode, "Tab outside the composer must not switch modes")
	view.prompt_input.grab_focus()
	view.prompt_input.text = draft
	view._set_request_active(true)
	_press_tab()
	_expect(view.agent_controller.get_mode() == previous_mode and view.prompt_input.text == draft and view.prompt_input.has_focus() and store.saved_modes.size() == calls, "active-response Tab must remain locked without modifying the draft")
	view._set_request_active(false)
	# Real controller permission checks still apply if UI state has not caught up.
	view.agent_controller._is_running = true
	view.agent_controller._pending_change_id = "shortcut_approval_fixture"
	_press_tab()
	_expect(view.agent_controller.get_mode() == previous_mode and store.saved_modes.size() == calls and view.prompt_input.text == draft, "a pending controller approval must deny shortcut switching even with idle UI")
	view.agent_controller._pending_change_id = ""
	view.agent_controller._is_running = false
	view._session_resumable = false
	view._set_request_active(false)
	_press_tab()
	_expect(view.agent_controller.get_mode() == previous_mode and store.saved_modes.size() == calls, "view-only sessions must not permit Tab mode changes")
	view._session_resumable = true
	view._set_request_active(false)
	view.main_content.hide()
	_press_tab()
	_expect(view.agent_controller.get_mode() == previous_mode and store.saved_modes.size() == calls, "hidden composer input must not switch modes")
	view.main_content.show()
	view._session = previous_session
	view.session_store = previous_store
	view._has_session_content = previous_has_content
	view._draft_images.clear()
	view._draft_script_paths.clear()
	view.prompt_input.text = ""
	view.prompt_input.release_focus()


func _press_tab(modifiers: Dictionary = {}, echo: bool = false) -> void:
	var event := InputEventKey.new()
	event.keycode = KEY_TAB
	event.physical_keycode = KEY_TAB
	event.unicode = 9
	event.pressed = true
	event.echo = echo
	for modifier in modifiers:
		event.set(modifier, modifiers[modifier])
	get_root().push_input(event, true)
	event.pressed = false
	event.echo = false
	get_root().push_input(event, true)


func _test_diff_minimap_navigation() -> void:
	get_root().size = Vector2i(UiMetrics.scaled_int(1200), UiMetrics.scaled_int(800))
	for frame in range(4):
		await process_frame
	var lines := PackedStringArray(["extends Node", ""])
	for index in range(400):
		lines.append("var value_%d := Vector2(%d, 20) # Review navigation fixture" % [index, index])
	var old_content := "\n".join(lines)
	lines[120] = "var changed_value := Vector2(100, 40)"
	for index in range(25):
		lines.append("# Added line %d" % index)
	var new_content := "\n".join(lines)
	var card := ChangeCard.new()
	get_root().add_child(card)
	card.configure({
		"id": "minimap_review", "filepath": "res://navigation_fixture.gd",
		"old_content": old_content, "new_content": new_content,
		"diff": DiffUtils.create_diff(old_content, new_content), "status": "pending"
	})
	card._show_expanded_diff()
	for frame in range(8):
		await process_frame
	var dialog: Window
	for child in card.get_children():
		if child is Window:
			dialog = child
	if dialog == null:
		_expect(false, "expanded minimap fixture must open a review window")
		card.queue_free()
		return
	var editors := dialog.find_children("*", "CodeEdit", true, false)
	_expect(editors.size() == 2, "minimap navigation needs two review panes")
	if editors.size() != 2:
		card._dismiss_expanded_diff(dialog)
		card.queue_free()
		return
	var previous: CodeEdit = editors[0]
	var proposed: CodeEdit = editors[1]
	# The headless display reports no usable screen size to popup_centered().
	dialog.size = Vector2i(UiMetrics.scaled_int(1050), UiMetrics.scaled_int(700))
	for frame in range(8):
		await process_frame
	_expect(previous.syntax_highlighter is GDScriptSyntaxHighlighter and proposed.syntax_highlighter != previous.syntax_highlighter, "each GDScript review must have its own native syntax colors")
	_expect(previous.get_line_background_color(120).a > 0 and proposed.get_line_background_color(120).a > 0, "syntax/minimap styling must preserve removal and addition highlights")
	var panes := previous.get_parent().get_parent() as SplitContainer
	_expect(not panes.vertical, "a wide review must present side-by-side panes: root %s, dialog %s, scale %s" % [get_root().size, dialog.size, UiMetrics.editor_scale()])
	# Send real viewport GUI events into the native read-only minimap.
	for editor in [previous, proposed]:
		if DisplayServer.get_name() == "headless":
			# Native Window mouse coordinates require a real display server.
			editor.scroll_vertical = 80
			await process_frame
			_expect(absf(previous.scroll_vertical - proposed.scroll_vertical) < 1, "scroll navigation must stay synchronized in the headless layout fixture")
			continue
		previous.scroll_vertical = 0
		proposed.scroll_vertical = 0
		await process_frame
		var scrollbar_width: float = editor.get_v_scroll_bar().size.x
		var x: float = editor.size.x - scrollbar_width - editor.get_theme_stylebox("normal").get_margin(SIDE_RIGHT) - editor.minimap_width * 0.5
		var local := Vector2(x, editor.size.y * 0.5)
		_expect(editor.get_minimap_line_at_pos(Vector2i(local)) > editor.get_last_full_visible_line(), "the minimap click should target offscreen code")
		await _minimap_button(dialog, editor, local, true)
		await _minimap_button(dialog, editor, local, false)
		await create_timer(0.35).timeout
		_expect(editor.scroll_vertical > 10 and absf(previous.scroll_vertical - proposed.scroll_vertical) < 1, "clicking either read-only minimap must navigate both panes: %s / %s, position %s, size %s" % [previous.scroll_vertical, proposed.scroll_vertical, local, editor.size])
		var before: float = editor.scroll_vertical
		var viewport_center := _minimap_viewport_center(editor, x)
		await _minimap_button(dialog, editor, viewport_center, true)
		var motion := InputEventMouseMotion.new()
		motion.button_mask = MOUSE_BUTTON_MASK_LEFT
		var drag_to := viewport_center + Vector2(0, editor.size.y * 0.2)
		motion.position = editor.get_global_transform_with_canvas() * drag_to
		motion.global_position = motion.position
		motion.relative = drag_to - viewport_center
		dialog.warp_mouse(motion.position)
		await process_frame
		dialog.push_input(motion, true)
		await _minimap_button(dialog, editor, drag_to, false)
		await create_timer(0.35).timeout
		_expect(editor.scroll_vertical > before and absf(previous.scroll_vertical - proposed.scroll_vertical) < 1, "dragging either minimap must move the synchronized viewport: %s -> %s / %s" % [before, previous.scroll_vertical, proposed.scroll_vertical])
	# Resizing and splitter movement must retain readable code beside the overview.
	for width in [760, 1000]:
		dialog.size.x = UiMetrics.scaled_int(width)
		for frame in range(8):
			await process_frame
		_expect(panes.vertical == (width < 800), "review orientation must adapt after resizing")
		for editor in [previous, proposed]:
			_expect(editor.size.x - editor.minimap_width >= UiMetrics.scaled(180), "the minimap must leave room for readable code after resizing")
			_expect(editor.minimap_width >= UiMetrics.scaled_int(44) and editor.minimap_width <= UiMetrics.scaled_int(88), "the overview width must stay bounded at editor scale")
	var code_font_size := previous.get_theme_font_size("font_size")
	for font_multiplier in [1.0, 1.5, 2.0]:
		for editor in [previous, proposed]:
			editor.add_theme_font_size_override("font_size", roundi(code_font_size * font_multiplier))
		for frame in range(4):
			await process_frame
		for editor in [previous, proposed]:
			_expect(editor.get_global_rect().end.x <= dialog.size.x and editor.get_global_rect().end.y <= dialog.size.y, "code and minimaps must remain inside the review at %.1fx fonts" % font_multiplier)
	for editor in [previous, proposed]:
		editor.add_theme_font_size_override("font_size", code_font_size)
	panes.split_offsets = PackedInt32Array([roundi(UiMetrics.scaled(-180))])
	for frame in range(8):
		await process_frame
	_expect(previous.minimap_width < proposed.minimap_width, "overview widths must adapt independently when dragging the pane splitter: %s / %s, editors %s / %s" % [previous.minimap_width, proposed.minimap_width, previous.size, proposed.size])
	panes.split_offsets = PackedInt32Array([-100000])
	for frame in range(4):
		await process_frame
	_expect(previous.size.x - previous.minimap_width >= UiMetrics.scaled(180), "extreme splitter drags must preserve a usable code pane beside its minimap")
	previous.scroll_vertical = 100000
	await process_frame
	_expect(is_finite(previous.scroll_vertical) and is_finite(proposed.scroll_vertical), "unequal-length review panes must clamp end-of-file navigation")
	_expect(previous.text == old_content and proposed.text == new_content and not previous.editable and not proposed.editable, "minimap navigation must leave exact read-only review content intact")
	card._dismiss_expanded_diff(dialog)
	card.queue_free()
	await process_frame
	# Empty/new files use the same native overview without an invalid scroll range.
	var parent := VBoxContainer.new()
	get_root().add_child(parent)
	var empty_card := ChangeCard.new()
	var empty: CodeEdit = empty_card._create_code_pane(parent, "Previous", "")
	for frame in range(4):
		await process_frame
	_expect(empty.get_line_count() == 1 and empty.scroll_vertical == 0, "an empty previous file must remain a stable overview")
	parent.queue_free()
	empty_card.free()
	await process_frame


func _test_script_edit_settings_layout(settings) -> void:
	settings._show_section("system")
	var selector: OptionButton = settings.script_edit_default_selector
	var help: Label = settings.find_child("ScriptEditDefaultHelp", true, false)
	var font := selector.get_theme_font_size("font_size")
	var help_font := help.get_theme_font_size("font_size")
	for multiplier in [1.0, 1.5, 2.0]:
		selector.add_theme_font_size_override("font_size", roundi(font * multiplier))
		help.add_theme_font_size_override("font_size", roundi(help_font * multiplier))
		for frame in 8: await process_frame
		_expect(settings.get_combined_minimum_size().x <= UiMetrics.scaled(300), "project script-edit settings fit a narrow dock at larger fonts")
		_expect(selector.get_global_rect().end.y <= help.global_position.y, "script-edit selector cannot overlap its wrapped explanation")
		_expect(selector.size.x <= settings.system_scroll.size.x and help.size.x <= settings.system_scroll.size.x, "project script-edit controls stay inside the scroll viewport")
		_expect(selector.selected == 0, "reading/layout of default settings never enables Auto apply")
	selector.add_theme_font_size_override("font_size", font)
	help.add_theme_font_size_override("font_size", help_font)


func _minimap_button(dialog: Window, editor: CodeEdit, local: Vector2, pressed: bool) -> void:
	# Native TextEdit minimap input reads the viewport mouse position.
	var motion := InputEventMouseMotion.new()
	motion.position = editor.get_global_transform_with_canvas() * local
	motion.global_position = motion.position
	motion.button_mask = 0 if pressed else MOUSE_BUTTON_MASK_LEFT
	dialog.warp_mouse(motion.position)
	await process_frame
	await process_frame
	dialog.push_input(motion, true)
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	event.position = editor.get_global_transform_with_canvas() * local
	event.global_position = event.position
	dialog.push_input(event, true)


func _minimap_viewport_center(editor: CodeEdit, x: float) -> Vector2:
	var middle := (editor.get_first_visible_line() + editor.get_last_full_visible_line()) / 2
	for y in range(roundi(editor.size.y)):
		if editor.get_minimap_line_at_pos(Vector2i(roundi(x), y)) >= middle:
			return Vector2(x, y)
	return Vector2(x, 0)


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
