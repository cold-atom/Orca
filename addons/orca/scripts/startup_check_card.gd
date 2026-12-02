@tool
extends PanelContainer

const CardHeader = preload("res://addons/orca/scripts/card_header.gd")
const Localization = preload("res://addons/orca/scripts/localization.gd")
const UiMetrics = preload("res://addons/orca/scripts/ui_metrics.gd")
const Verification = preload("res://addons/orca/scripts/startup_verification.gd")
var _badge: Label
var _details: Label


func _enter_tree() -> void:
	Localization.attach(self)


func configure(check: Dictionary, historical: bool = false) -> void:
	if _badge == null:
		var style := StyleBoxFlat.new()
		style.bg_color = Color(0.13, 0.15, 0.19, 0.8)
		style.set_corner_radius_all(UiMetrics.scaled_int(6))
		style.content_margin_left = UiMetrics.scaled(12)
		style.content_margin_right = UiMetrics.scaled(12)
		style.content_margin_top = UiMetrics.scaled(10)
		style.content_margin_bottom = UiMetrics.scaled(10)
		add_theme_stylebox_override("panel", style)
		var content := VBoxContainer.new()
		content.add_theme_constant_override("separation", UiMetrics.scaled_int(6))
		add_child(content)
		var header := CardHeader.new()
		content.add_child(header)
		var title := Label.new()
		title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		Localization.bind(title, &"text", "Startup check")
		header.add_child(title)
		_badge = header.create_status_badge()
		_details = Label.new()
		_details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		var font_size := maxi(EditorInterface.get_editor_theme().get_font_size("font_size", "Label") - 1, 11) if Engine.is_editor_hint() else 12
		_details.add_theme_font_size_override("font_size", font_size)
		content.add_child(_details)
	var status := str(check.get("status", "blocked"))
	if status not in Verification.STATUSES: status = "inconclusive"
	if historical and status in ["pending", "running"]: status = "cancelled"
	var waiting_for_save: bool = not historical and status == "blocked" and check.get("reason_code") == "unsaved_editor_state"
	CardHeader.set_status(_badge, "startup_waiting_for_save" if waiting_for_save else "startup_" + status)
	var parts: Array = []
	if historical:
		parts.append(["Historical result; current saved version is not verified.", []])
	elif waiting_for_save:
		parts.append(["Save pending; startup has not run.", []])
	else:
		parts.append(["Startup only; gameplay is not verified.", []])
	var path := str(check.get("scene_path", "")).left(512)
	if not path.is_empty(): parts.append(["\n%s", [path]])
	var reason := str(check.get("reason", "")).left(512)
	if not reason.is_empty() and not waiting_for_save: parts.append(["\n%s", [reason]])
	Localization.bind_parts(_details, &"text", parts)
