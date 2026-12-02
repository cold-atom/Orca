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
var _paths: VBoxContainer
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
	set_meta("orca_main_scene_change_card", true)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.085, 0.095, 0.11, 1)
	style.border_color = Color(0.3, 0.43, 0.58, 1)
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
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title.text = "Project Main Scene"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	_status_label = header.create_status_badge()
	CardHeader.set_status(_status_label, "review")
	_validation_label = Label.new()
	_validation_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_validation_label.add_theme_color_override("font_color", Color(0.48, 0.78, 0.58))
	content.add_child(_validation_label)
	_paths = VBoxContainer.new()
	content.add_child(_paths)
	var footer := CardFooter.new()
	content.add_child(footer)
	var navigation := footer.navigation
	var open_project := Button.new()
	open_project.text = "Project File"
	open_project.flat = true
	open_project.pressed.connect(func(): open_requested.emit("res://project.godot", 1, 1))
	navigation.add_child(open_project)
	var open_scene := Button.new()
	open_scene.text = "Scene"
	open_scene.flat = true
	open_scene.pressed.connect(func(): open_requested.emit(str(_proposal.get("new_scene_path", "")), 1, 1))
	navigation.add_child(open_scene)
	_details_button = Button.new()
	_details_button.text = "Details"
	_details_button.flat = true
	_details_button.hide()
	_details_button.pressed.connect(func(): _expanded = not _expanded; _sync_details())
	navigation.add_child(_details_button)
	var actions := footer.actions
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
	for child in _paths.get_children():
		_paths.remove_child(child)
		child.queue_free()
	Localization.bind(_validation_label, &"text", "Validated: %s", [Localization.source(str(proposal.get("validation", {}).get("message", "Passed")))])
	_add_path("Previous", str(proposal.get("old_scene_display", proposal.get("old_scene_path", ""))), false)
	_add_path("Proposed", str(proposal.get("new_scene_path", "")), true)
	_apply_button.visible = not _automatic
	_reject_button.visible = not _automatic
	_automatic_button.visible = not _automatic and proposal.get("_can_auto_apply", false)
	if _automatic: CardHeader.set_status(_status_label, "applying")
	_sync_details()


func _sync_details() -> void:
	_details_button.visible = _automatic
	CardHeader.set_disclosure(_details_button, _expanded)
	_validation_label.visible = not _automatic or _expanded
	_paths.visible = not _automatic or _expanded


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
	_revert_button.tooltip_text = "Revert is available in idle Work mode." if not available else "Revert rechecks the exact saved and live main scene."


func _add_path(label: String, path: String, proposed: bool) -> void:
	var row := Label.new()
	Localization.bind(row, &"text", "%s  %s", [Localization.source(label), Localization.source("Not configured") if path.is_empty() else path])
	row.tooltip_text = path
	row.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	if proposed:
		row.add_theme_color_override("font_color", Color(0.58, 0.82, 0.68))
	_paths.add_child(row)
