@tool
extends "res://addons/orca/scripts/mcp_read_card.gd"

var _stop: Button

signal stop_requested(call_id: String, turn_id: int)


func _ready() -> void:
	super._ready()
	_title.text = "Run configured command?"
	_help.text = "This runs with your computer account’s permissions. Only the exit status is shared with the model."
	_allow.text = "Run command"
	_stop = Button.new()
	_stop.text = "Stop command"
	_stop.hide()
	_stop.pressed.connect(_stop_active)
	_allow.get_parent().add_child(_stop)


func configure(request: Dictionary, turn_id: int) -> void:
	_id = request["call_id"]
	_turn = turn_id
	_details.text = JSON.stringify({
		"command": request["command_id"], "executable": request["executable"],
		"arguments": request["arguments"], "working_directory": request["directory"],
		"timeout_seconds": request["timeout"],
	}, "  ")


func _choose(approved: bool) -> void:
	if _allow.disabled or _id.is_empty(): return
	if approved:
		_allow.hide()
		_reject.hide()
		_stop.show()
		_status.text = "Running command…"
	super._choose(approved)


func _stop_active() -> void:
	_stop.disabled = true
	_status.text = "Stopping command…"
	stop_requested.emit(_id, _turn)


func complete(execution: Dictionary, _duration_ms: int) -> void:
	_allow.disabled = true
	_reject.disabled = true
	_allow.hide()
	_reject.hide()
	_stop.hide()
	_status.text = str(execution.get("content", ""))
	var output: String = execution.get("local_output", "")
	var dropped := int(execution.get("output_dropped", 0))
	if dropped:
		_details.text += "\n\n" + Localization.message("Earlier output was truncated.")
	if not output.is_empty():
		_details.text += "\n\n" + output
		_details.set_caret_line(_details.get_line_count() - 1)
