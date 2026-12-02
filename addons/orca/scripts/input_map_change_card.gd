@tool
extends PanelContainer

const UiMetrics = preload("res://addons/orca/scripts/ui_metrics.gd")
const Localization = preload("res://addons/orca/scripts/localization.gd")
const CardHeader = preload("res://addons/orca/scripts/card_header.gd")
const CardFooter = preload("res://addons/orca/scripts/card_footer.gd")

signal action_requested(change_id: String, action: String)
signal open_requested(filepath: String, line: int, column: int)

var _proposal: Dictionary
var _status_label: Label
var _validation_label: Label
var _review_label: RichTextLabel
var _apply_button: Button
var _reject_button: Button
var _revert_button: Button
var _details_button: Button
var _automatic_button: Button
var _automatic := false
var _expanded := false


func _enter_tree() -> void:
	Localization.attach(self)


func _ready() -> void:
	set_meta("orca_input_map_change_card", true)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.085, 0.095, 0.11, 1)
	style.border_color = Color(0.28, 0.46, 0.36, 1)
	style.set_border_width_all(UiMetrics.scaled_int(1))
	style.set_corner_radius_all(UiMetrics.scaled_int(7))
	style.set_content_margin_all(UiMetrics.scaled(8))
	add_theme_stylebox_override("panel", style)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", UiMetrics.scaled_int(7))
	add_child(content)
	var header := CardHeader.new()
	content.add_child(header)
	var title := Label.new()
	title.clip_text = true
	Localization.bind(title, &"text", "Input Map  %s", ["res://project.godot"])
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	header.add_child(title)
	_status_label = header.create_status_badge()
	_validation_label = Label.new()
	_validation_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_validation_label.add_theme_color_override("font_color", Color(0.48, 0.78, 0.58))
	content.add_child(_validation_label)
	_review_label = RichTextLabel.new()
	_review_label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_review_label.bbcode_enabled = true
	_review_label.fit_content = false
	_review_label.selection_enabled = true
	_review_label.custom_minimum_size = Vector2(0, UiMetrics.scaled(110))
	_review_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_child(_review_label)
	var footer := CardFooter.new()
	content.add_child(footer)
	var actions := footer.actions
	var open_button := Button.new()
	open_button.text = "Open File"
	open_button.flat = true
	open_button.pressed.connect(func(): open_requested.emit("res://project.godot", 1, 1))
	footer.navigation.add_child(open_button)
	_details_button = Button.new()
	_details_button.text = "Details"
	_details_button.flat = true
	_details_button.hide()
	_details_button.pressed.connect(func(): _expanded = not _expanded; _sync_details())
	footer.navigation.add_child(_details_button)
	_reject_button = Button.new()
	_reject_button.text = "Reject"
	_reject_button.pressed.connect(func(): action_requested.emit(str(_proposal.get("id", "")), "reject"))
	actions.add_child(_reject_button)
	_apply_button = Button.new()
	_apply_button.text = "Apply"
	_apply_button.pressed.connect(func(): action_requested.emit(str(_proposal.get("id", "")), "apply"))
	actions.add_child(_apply_button)
	_automatic_button = Button.new()
	_automatic_button.text = "Auto apply edits…"
	_automatic_button.pressed.connect(func(): action_requested.emit(str(_proposal.get("id", "")), "auto_apply"))
	actions.add_child(_automatic_button)
	_revert_button = Button.new()
	_revert_button.text = "Revert"
	_revert_button.visible = false
	_revert_button.pressed.connect(func(): action_requested.emit(str(_proposal.get("id", "")), "revert"))
	actions.add_child(_revert_button)


func configure(proposal: Dictionary) -> void:
	_proposal = proposal
	_automatic = proposal.get("_auto_apply", false)
	var review: Array = proposal.get("review", [])
	Localization.bind(_status_label, &"text", "%d action" if review.size() == 1 else "%d actions", [review.size()])
	Localization.bind(_validation_label, &"text", "Validated: %s", [Localization.source(str(proposal.get("validation", {}).get("message", "Passed")))])
	_bind_review(review)
	_apply_button.visible = not _automatic
	_reject_button.visible = not _automatic
	_automatic_button.visible = not _automatic and proposal.get("_can_auto_apply", false)
	if _automatic: CardHeader.set_status(_status_label, "applying")
	_sync_details()


func _sync_details() -> void:
	_details_button.visible = _automatic
	CardHeader.set_disclosure(_details_button, _expanded)
	_validation_label.visible = not _automatic or _expanded
	_review_label.visible = not _automatic or _expanded


func set_status(status: String, message: String) -> void:
	_proposal["status"] = status
	CardHeader.set_status(_status_label, status, message)
	_apply_button.visible = false
	_reject_button.visible = false
	_automatic_button.hide()
	_revert_button.visible = status in ["applied", "applied_recovery", "revert_failed"]
	if status in ["applied_recovery", "reverted_recovery", "apply_recovery_required", "revert_recovery_required"]:
		_validation_label.text = message
	if _automatic and status in ["failed", "revert_failed", "apply_recovery_required", "revert_recovery_required"]:
		_validation_label.text = message
		_expanded = true
	_sync_details()


func set_revert_available(available: bool) -> void:
	_revert_button.disabled = not available
	_revert_button.tooltip_text = "Revert is available in idle Work mode." if not available else "Revert rechecks the exact saved and live Input Map state."


func _bind_review(review: Array) -> void:
	var parts: Array = []
	for item in review:
		var operation := str(item.get("operation", "update"))
		var color := "#8fd7a6" if operation == "add" else "#f0a8a8" if operation == "remove" else "#e2c879"
		parts.append(["[color=%s][b]%s[/b][/color]  %s\n", [color, Localization.source(operation.to_upper()), _escape(str(item.get("action", "")))]])
		for pair in [["before", "  Previous: %s\n"], ["after", "  Proposed: %s\n"]]:
			if item.get(pair[0]) != null:
				parts.append([pair[1], [_escape(_format_action(item[pair[0]]))]])
	Localization.bind_parts(_review_label, &"text", parts)


func _format_action(action: Dictionary) -> String:
	var event_names := PackedStringArray()
	for event in action.get("events", []):
		var name := str(event.get("type", "event"))
		if event.get("type") == "key":
			var key_parts := PackedStringArray()
			if int(event.get("keycode", 0)) != 0:
				key_parts.append("key=" + OS.get_keycode_string(int(event["keycode"])))
			if int(event.get("physical_keycode", 0)) != 0:
				key_parts.append("physical=" + OS.get_keycode_string(int(event["physical_keycode"])))
			if int(event.get("key_label", 0)) != 0:
				key_parts.append("label=" + OS.get_keycode_string(int(event["key_label"])))
			if int(event.get("unicode", 0)) != 0:
				key_parts.append("unicode=U+%04X" % int(event["unicode"]))
			if int(event.get("location", 0)) != 0:
				key_parts.append("location=" + str(event["location"]))
			name += " " + " ".join(key_parts)
		elif event.has("button_index"):
			name += " button=" + str(event["button_index"])
			if event.get("double_click", false):
				name += " double_click=true"
		elif event.has("axis"):
			name += " axis=%s direction=%s" % [event["axis"], event.get("axis_value", 0)]
		elif event.get("type") == "unsupported":
			name += " class=" + str(event.get("class", "Unknown"))
			if not str(event.get("display", "")).is_empty():
				name += " " + str(event["display"])
		var modifiers := PackedStringArray()
		for modifier in ["ctrl", "alt", "shift", "meta"]:
			if event.get(modifier, false):
				modifiers.append(modifier)
		if not modifiers.is_empty():
			name += " modifiers=" + "+".join(modifiers)
		name += " device=" + str(event.get("device", -1))
		event_names.append(name)
	return "deadzone %s; %s" % [action.get("deadzone", 0.5), ", ".join(event_names) if not event_names.is_empty() else "no events"]


func _escape(value: String) -> String:
	return value.replace("[", "[lb]").replace("]", "[rb]")
