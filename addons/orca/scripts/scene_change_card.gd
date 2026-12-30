@tool
extends PanelContainer

const UiMetrics = preload("res://addons/orca/scripts/ui_metrics.gd")
const Localization = preload("res://addons/orca/scripts/localization.gd")
const CardHeader = preload("res://addons/orca/scripts/card_header.gd")
const CardFooter = preload("res://addons/orca/scripts/card_footer.gd")
const ToolActivityCard = preload("res://addons/orca/scripts/tool_activity_card.gd")

signal action_requested(change_id: String, action: String)
signal open_requested(filepath: String, line: int, column: int)

var _proposal: Dictionary
var _title_label: Label
var _status_label: Label
var _validation_label: Label
var _open_button: Button
var _apply_button: Button
var _reject_button: Button
var _revert_button: Button
var _details_button: Button
var _automatic_button: Button
var _texture_stale_note: Label
var _texture_refresh_button: Button
var _cleanup_note: Label
var _cleanup_button: Button
var _startup_status := ""
var _status_message := ""
var _automatic := false
var _expanded := false


func _enter_tree() -> void:
	Localization.attach(self)


func _ready() -> void:
	set_meta("orca_scene_change_card", true)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.085, 0.095, 0.11, 1)
	style.border_color = Color(0.28, 0.5, 0.4, 1)
	style.set_border_width_all(UiMetrics.scaled_int(1))
	style.set_corner_radius_all(UiMetrics.scaled_int(7))
	style.set_content_margin_all(UiMetrics.scaled(8))
	add_theme_stylebox_override("panel", style)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", UiMetrics.scaled_int(7))
	add_child(content)
	var header := CardHeader.new()
	content.add_child(header)
	_title_label = Label.new()
	_title_label.clip_text = true
	_title_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_title_label.text = "Scene Change"
	_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_title_label)
	_status_label = header.create_status_badge()
	CardHeader.set_status(_status_label, "review")
	_validation_label = Label.new()
	_validation_label.add_theme_color_override("font_color", Color(0.48, 0.78, 0.58))
	_validation_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_child(_validation_label)
	var details := Label.new()
	details.set_meta("orca_scene_change_details", true)
	details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_child(details)
	_texture_stale_note = Label.new()
	_texture_stale_note.text = "The image import changed. This Sprite2D may show older pixels."
	_texture_stale_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_texture_stale_note.add_theme_color_override("font_color", Color(0.87, 0.7, 0.4))
	_texture_stale_note.hide()
	content.add_child(_texture_stale_note)
	_cleanup_note = Label.new()
	_cleanup_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_cleanup_note.hide()
	content.add_child(_cleanup_note)
	var footer := CardFooter.new()
	content.add_child(footer)
	_open_button = Button.new()
	_open_button.text = "Open Scene"
	_open_button.flat = true
	_open_button.disabled = true
	_open_button.pressed.connect(func(): open_requested.emit(str(_proposal.get("filepath", "")), 1, 1))
	footer.navigation.add_child(_open_button)
	_details_button = Button.new()
	_details_button.text = "Details"
	_details_button.flat = true
	_details_button.hide()
	_details_button.pressed.connect(func(): _expanded = not _expanded; _sync_details())
	footer.navigation.add_child(_details_button)
	var actions := footer.actions
	_reject_button = Button.new()
	_reject_button.text = "Reject"
	_reject_button.pressed.connect(func(): _request_decision("reject"))
	actions.add_child(_reject_button)
	_apply_button = Button.new()
	_apply_button.text = "Apply"
	_apply_button.pressed.connect(func(): _request_decision("apply"))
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
	_texture_refresh_button = Button.new()
	_texture_refresh_button.name = "ReviewTextureRefresh"
	_texture_refresh_button.text = "Review texture refresh…"
	_texture_refresh_button.hide()
	_texture_refresh_button.pressed.connect(func(): action_requested.emit(str(_proposal.get("id", "")), "review_texture_refresh"))
	actions.add_child(_texture_refresh_button)
	_cleanup_button = Button.new()
	_cleanup_button.text = "Continue cleanup"
	_cleanup_button.hide()
	_cleanup_button.pressed.connect(func(): action_requested.emit(str(_proposal.get("id", "")), "continue_cleanup"))
	actions.add_child(_cleanup_button)


func configure(proposal: Dictionary) -> void:
	_proposal = proposal
	set_texture_import_stale(false)
	_automatic = proposal.get("_auto_apply", false)
	var summary: Dictionary = proposal.get("scene_summary", {})
	var trust_review := str(proposal.get("approval_stage", "")) in ["script_trust", "instance_trust"]
	var editor_current: bool = proposal.get("application_strategy") == "editor_current"
	CardHeader.set_status(_status_label, "applying" if _automatic else "trust_review" if trust_review else "review")
	Localization.bind(_validation_label, &"text", "Preparing: %s" if trust_review and _automatic else "Warning: %s" if trust_review else "Validated: %s", [Localization.source(str(proposal.get("validation", {}).get("message", "Passed")))])
	_validation_label.add_theme_color_override("font_color", Color(0.95, 0.68, 0.28) if trust_review else Color(0.48, 0.78, 0.58))
	_apply_button.text = "Trust and Prepare" if trust_review else "Apply in editor" if editor_current else "Apply"
	_apply_button.visible = not _automatic
	_apply_button.disabled = false
	_reject_button.visible = not _automatic
	_reject_button.disabled = false
	_revert_button.visible = false
	_automatic_button.visible = not _automatic and proposal.get("_can_auto_apply", false)
	_open_button.disabled = true
	var details := _find_details(self)
	if details != null:
		var target := str(proposal.get("filepath", ""))
		match str(summary.get("operation", "create_scene")):
			"add_sprite_2d":
				_title_label.text = "Add Sprite2D from Image"
				Localization.bind(details, &"text", "Scene  %s\nParent  %s\nSprite  %s\nImage  %s\nLocal position  %s\nLocal scale  %s", [
					target, summary["parent_path"], summary["node_path"], summary["texture_path"],
					"(%s, %s)" % [summary["position"]["x"], summary["position"]["y"]],
					"(%s, %s)" % [summary["scale"]["x"], summary["scale"]["y"]]])
			"assign_sprite_texture":
				_title_label.text = "Refresh Sprite2D Texture" if proposal.get("texture_refresh", false) else "Assign Sprite2D Texture"
				var texture_values := [target, str(summary.get("node_path", "")), str(summary.get("before_texture", "")), str(summary.get("texture_path", "")), str(summary.get("width", "")), str(summary.get("height", ""))]
				if editor_current:
					Localization.bind(details, &"text", "Target    %s\nNode      %s\nPrevious  %s\nTexture   %s\nSize      %s × %s\n\nChanges the live texture with Godot Undo. Earlier edits are preserved. Save the scene when ready.", texture_values)
				else:
					Localization.bind(details, &"text", "Target    %s\nNode      %s\nPrevious  %s\nTexture   %s\nSize      %s × %s\n\nChanges one saved texture reference. Scene scripts and unrelated resources are not loaded or executed.", texture_values)
			"attach_script", "detach_script":
				var attaching := str(summary.get("operation", "")) == "attach_script"
				_title_label.text = ("Authorize Script Attach" if attaching else "Authorize Script Detach") if trust_review and not _automatic else ("Attach Scene Script" if attaching else "Detach Scene Script")
				if trust_review:
					Localization.bind(details, &"text", "Target  %s\nNode    %s\nScript  %s\n\nThis first approval permits Godot to compile, load, and instantiate the reviewed script after an immediate hash recheck while preparing and revalidating a candidate. It does not modify the scene. Godot cannot lock the file against external replacement during loading.", [target, str(summary.get("node_path", "")), str(summary.get("script_path", ""))])
				else:
					Localization.bind(details, &"text", "Target    %s\nNode      %s (%s)\nPrevious  %s\nProposed  %s\nBase      %s", [target, str(summary.get("node_path", "")), str(summary.get("node_type", "")), _display_script(str(summary.get("before_script", ""))), _display_script(str(summary.get("after_script", ""))), str(summary.get("script_base", ""))])
			"add_node":
				_title_label.text = "Add Scene Node"
				var added: Dictionary = summary.get("added_node", {})
				var parts := [["Target  %s\nParent  %s\nNode    %s \"%s\"\nResult  %s nodes", [target, str(added.get("parent_path", "")), str(added.get("type", "")), str(added.get("name", "")), str(summary.get("after_node_count", ""))]]]
				if proposal.get("scene_validation") == "textured_child": parts.append(["\nExisting images: %s", [", ".join(proposal["reference_hashes"].keys())]])
				Localization.bind_parts(details, &"text", parts)
			"set_property":
				_title_label.text = "Set Scene Property"
				Localization.bind(details, &"text", "Target    %s\nNode      %s\nProperty  %s\nPrevious  %s\nProposed  %s", [target, str(summary.get("node_path", "")), str(summary.get("property_name", "")), JSON.stringify(summary.get("before")), JSON.stringify(summary.get("after"))])
				if proposal.get("editor_validation") == "native_transform":
					var bindings: Dictionary = details.get_meta(Localization.BINDINGS, {})
					var parts: Array = bindings.get(&"text", {}).get("parts", []).duplicate(true)
					parts.append(["\nSource    %s (%s)", [str(summary.get("origin_scene", "")), str(summary.get("origin_node", ""))]])
					if proposal.get("editor_baseline") == "live":
						parts.append(["\nBaseline  Current editor state, including unsaved edits. Earlier edits are preserved; consecutive transforms do not require saving.", []])
					Localization.bind_parts(details, &"text", parts)
				if proposal.has("requested_value"):
					var bindings: Dictionary = details.get_meta(Localization.BINDINGS, {})
					var parts: Array = bindings.get(&"text", {}).get("parts", []).duplicate(true)
					parts.append(["\nRequested %s\nThe proposed value uses Godot's native numeric precision.", [JSON.stringify(proposal["requested_value"])]])
					Localization.bind_parts(details, &"text", parts)
				if summary.has("derived_anchors_preset"):
					var bindings: Dictionary = details.get_meta(Localization.BINDINGS, {})
					var parts: Array = bindings.get(&"text", {}).get("parts", []).duplicate(true)
					var preset: Dictionary = summary["derived_anchors_preset"]
					parts.append(["\nDerived   %s: %s → %s", ["anchors_preset", JSON.stringify(preset.get("before")), JSON.stringify(preset.get("after"))]])
					Localization.bind_parts(details, &"text", parts)
			"rename_node":
				_title_label.text = "Rename Scene Node"
				Localization.bind(details, &"text", "Target    %s\nPrevious  %s\nProposed  %s", [target, str(summary.get("old_path", "")), str(summary.get("new_path", ""))])
			"remove_scene_instances":
				_title_label.text = "Remove Linked Instances"
				Localization.bind(details, &"text", "Target  %s\nScene   %s\nRemove:\n%s\n\nOne Undo restores all listed placements.", [target, str(summary.scene_path), "\n".join(summary.paths)])
			"remove_node":
				_title_label.text = "Remove Scene Node"
				var removed: Dictionary = summary.get("removed_node", {})
				Localization.bind(details, &"text", "Target  %s\nRemove  %s \"%s\"\nResult  %s nodes", [target, str(removed.get("type", "")), str(removed.get("path", "")), str(summary.get("after_node_count", ""))])
			"reparent_node":
				_title_label.text = "Reparent Scene Node"
				Localization.bind(details, &"text", "Target    %s\nNode      %s\nPrevious  %s\nProposed  %s", [target, str(summary.get("node_name", "")), str(summary.get("old_parent_path", "")), str(summary.get("new_parent_path", ""))])
			"instantiate_child_scene":
				_title_label.text = "Authorize Scene Instance" if trust_review and not _automatic else "Add Scene Instance"
				var instance: Dictionary = summary.get("instance", {})
				var parts := [["Target  %s\nParent  %s\nScene   %s\nNode    %s", [target, str(instance.get("parent_path", "")), str(instance.get("scene_path", "")), str(instance.get("path", ""))]]]
				if instance.has("position"): parts.append(["\nPosition  %s (local to parent)", [JSON.stringify(instance["position"])]])
				if trust_review:
					parts.append(["\nScripts   %s\n\nTrust permits Godot to load and initialize this exact child scene and its reviewed scripts. The level stays unchanged until Apply.", [", ".join(summary.get("script_paths", []))]])
				elif proposal.get("scene_validation") == "scene_instance":
					parts.append(["\n\nAdds one linked instance with its native resources and signals. Unrelated level records and the source asset remain intact.", []])
				Localization.bind_parts(details, &"text", parts)
			"connect_signal", "disconnect_signal":
				_title_label.text = "Connect Scene Signal" if str(summary.get("operation")) == "connect_signal" else "Disconnect Scene Signal"
				var connection: Dictionary = summary.get("connection", {})
				Localization.bind(details, &"text", "Target  %s\nSignal  %s.%s\nMethod  %s.%s\nFlags   %s", [target, str(connection.get("source", "")), str(connection.get("signal", "")), str(connection.get("target", "")), str(connection.get("method", "")), _connection_flags(int(connection.get("flags", 0)))])
			_:
				_title_label.text = "Create Scene"
				Localization.bind(details, &"text", "Target  %s\nRoot    %s \"%s\"", [target, str(summary.get("root_type", "")), str(summary.get("root_name", ""))])
		details.tooltip_text = str(proposal.get("filepath", ""))
		if editor_current and summary.get("operation") != "assign_sprite_texture":
			# Add a translated disclosure without replacing the existing bound review.
			var bindings: Dictionary = details.get_meta(Localization.BINDINGS, {})
			var parts: Array = bindings.get(&"text", {}).get("parts", []).duplicate(true)
			if _automatic:
				parts.append(["\n\nProject Auto apply uses native Undo and can save this scene when its pre-edit state and native serialization are eligible. Earlier unsaved work is preserved.", []])
			elif str(summary.get("operation")) == "set_property":
				parts.append(["\n\nKeeps the scene open and preserves normal Godot Undo. Applies the reviewed native property in the editor only; save the scene before running it.", []])
			elif summary.get("operation") in ["instantiate_child_scene", "remove_scene_instances", "add_sprite_2d"]:
				parts.append(["\n\nKeeps the level open, preserves earlier unsaved edits and normal Godot Undo. Applies in the editor only; saving remains under your control.", []])
			else:
				parts.append(["\n\nKeeps the scene open and preserves normal Godot Undo. Applies in the editor only; save the scene before running it. Script trust also covers live attachment, property restoration and revalidation.", []])
			Localization.bind_parts(details, &"text", parts)
	_sync_details()


func _sync_details() -> void:
	_details_button.visible = _automatic
	CardHeader.set_disclosure(_details_button, _expanded)
	_validation_label.visible = not _automatic or _expanded
	var details := _find_details(self)
	if details != null: details.visible = not _automatic or _expanded


func set_status(status: String, message: String) -> void:
	_proposal["status"] = status
	_status_message = message
	_sync_badge()
	var editor_statuses := ["applied_editor", "saved_editor", "saved_closed", "save_observed_editor", "undone_editor", "reverted_editor", "editor_changed"]
	_apply_button.visible = false
	_reject_button.visible = false
	_automatic_button.hide()
	_revert_button.visible = status in ["applied", "applied_recovery", "revert_failed", "applied_editor", "saved_editor", "save_observed_editor"]
	_revert_button.text = ("Undo" if _automatic else "Revert in editor") if _proposal.get("application_strategy") == "editor_current" else "Revert"
	if _proposal.get("texture_refresh", false):
		# Native Undo retains the earlier pixels even when the prior revision
		# cannot satisfy the guarded inverse's import check.
		_revert_button.hide()
		_validation_label.text = message
	if status == "reverted_editor": set_texture_import_stale(false)
	_open_button.disabled = status not in ["applied", "applied_recovery", "revert_failed"] and status not in editor_statuses
	if editor_statuses.has(status):
		_validation_label.text = message
	if status in ["applied_recovery", "reverted_recovery", "apply_recovery_required", "revert_recovery_required"]:
		_validation_label.text = message
	if _automatic and status in ["failed", "revert_failed", "editor_changed", "apply_recovery_required", "revert_recovery_required"]:
		_validation_label.text = message
		_expanded = true
	_sync_details()


func set_startup_status(status: String) -> void:
	if _startup_status == status: return
	_startup_status = status
	_sync_badge()


func _sync_badge() -> void:
	var status: String = _proposal.get("status", "pending")
	var note := ""
	if status in ["saved_editor", "saved_closed"]:
		note = {
			"pending": "Startup check pending.",
			"running": "Startup check running.",
			"passed": "Startup passed on this saved revision.",
			"failed": "Startup failed on this saved revision.",
			"skipped": "Startup check skipped.",
			"inconclusive": "Startup check inconclusive.",
			"blocked": "Startup check blocked.",
			"cancelled": "Startup check cancelled.",
		}.get(_startup_status, "")
	CardHeader.set_status(_status_label, status, _status_message, note)


func set_revert_available(available: bool) -> void:
	_revert_button.disabled = not available
	_revert_button.tooltip_text = ("Revert rechecks the reviewed editor state and Undo history." if _proposal.get("application_strategy") == "editor_current" else "Revert rechecks current file state.") if available else "Revert is available in idle Work mode."


func set_texture_import_stale(stale: bool) -> void:
	_texture_stale_note.visible = stale
	_texture_refresh_button.visible = stale


func set_texture_refresh_available(available: bool) -> void:
	_texture_refresh_button.disabled = not available


func set_cleanup_available(target: Dictionary, idle_work: bool) -> void:
	_cleanup_button.visible = not target.is_empty()
	_cleanup_note.visible = not target.is_empty()
	if target.is_empty(): return
	var blocker: Dictionary = target.blocker
	_cleanup_button.disabled = not idle_work or not blocker.is_empty()
	if blocker.is_empty():
		Localization.bind(_cleanup_note, &"text", "Continue to check whether %s and %s can be deleted. Deletion requires review.", [target.scene, target.image])
	else:
		Localization.bind_parts(_cleanup_note, &"text", ToolActivityCard.file_blocker_note(blocker))


func _request_decision(action: String) -> void:
	_apply_button.disabled = true
	_reject_button.disabled = true
	action_requested.emit(str(_proposal.get("id", "")), action)


func _display_script(path: String) -> String:
	return "(none)" if path.is_empty() else path


func _find_details(node: Node) -> Label:
	if node.has_meta("orca_scene_change_details"):
		return node as Label
	for child in node.get_children():
		var found := _find_details(child)
		if found != null:
			return found
	return null


func _connection_flags(flags: int) -> String:
	var labels := PackedStringArray(["persistent"])
	if (flags & Object.CONNECT_DEFERRED) != 0:
		labels.append("deferred")
	if (flags & Object.CONNECT_ONE_SHOT) != 0:
		labels.append("one-shot")
	return ", ".join(labels)
