@tool
extends VBoxContainer

const Controller = preload("res://addons/orca/scripts/agent_controller.gd")
const Snapshots = preload("res://addons/orca/scripts/file_reference_snapshots.gd")
const Localization = preload("res://addons/orca/scripts/localization.gd")

var _controller: Controller
var _broker: Snapshots
var _status: Label
var _toggle: Button
var _documentation: CheckButton
var _checking := false


func _ready() -> void:
	var heading := Label.new()
	heading.text = "Isolated file analysis (experimental)"
	heading.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(heading)
	var help := Label.new()
	help.text = "Check the local Python sandbox and let this Agent propose programs for files you Freeze in Work. Review each run, download and result disclosure separately. Stop or a session, mode or profile change turns this off."
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(help)
	var requirements := Label.new()
	requirements.text = "Requires Linux x86-64 with matching package files (tested on Ubuntu 24.04: Python 3.12.3 and bubblewrap 0.9.0), unprivileged namespaces, seccomp and delegated cgroup v2 controls."
	requirements.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(requirements)
	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_status)
	_toggle = Button.new()
	_toggle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_toggle.pressed.connect(_toggle_analysis)
	add_child(_toggle)
	_documentation = CheckButton.new()
	_documentation.text = "Offer reviewed Python documentation lookups"
	_documentation.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_documentation.toggled.connect(_toggle_documentation)
	add_child(_documentation)
	visibility_changed.connect(_refresh)
	_refresh()


func bind_session(controller: Controller, snapshots: Snapshots) -> void:
	_controller = controller
	_broker = snapshots
	_broker.lost.connect(_refresh)
	_refresh()


func _refresh(check_failed: bool = false) -> void:
	if not is_visible_in_tree() or is_queued_for_deletion():
		_checking = false
		return
	var available := is_instance_valid(_controller) and is_instance_valid(_broker)
	var current := _controller.isolated_tools_status() if available else {}
	var issue := _broker.runtime_issue() if available else ""
	var needs_restart := available and (_controller.isolated_runtime_needs_restart() or issue == "cleanup")
	var enabled := not current.is_empty() and not needs_restart
	_documentation.visible = enabled and current.get("documentation_available", false)
	_documentation.set_pressed_no_signal(enabled and current.get("documentation_enabled", false))
	_toggle.disabled = _checking or not available or needs_restart or (not enabled and not _controller.can_check_isolated_runtime())
	_toggle.text = "Disable isolated analysis" if enabled else "Check and enable for this session"
	if _checking:
		Localization.bind(_status, &"text", "Checking the local sandbox…")
	elif needs_restart:
		Localization.bind(_status, &"text", "Analysis is paused because a previous result or cleanup could not be verified. Reopen Orca before checking again.")
	elif enabled:
		Localization.bind(_status, &"text", "Enabled · Python %s\nAvailable: %s", [current["version"], ", ".join(current["tools"])])
	elif OS.get_name() != "Linux" or not OS.has_feature("x86_64"):
		Localization.bind(_status, &"text", "Unavailable. Requires a supported Linux x86-64 environment.")
	elif not Snapshots.supported() or issue == "packages":
		Localization.bind(_status, &"text", "Unavailable · Orca could not verify its local components or the system packages. Use a supported installation with matching package files, then check again. Matching version numbers alone are insufficient.")
	elif _toggle.disabled:
		Localization.bind(_status, &"text", "Use Work in a resumable session with Agent tools enabled on a local or bring-your-own-key model.")
	elif issue == "controls":
		Localization.bind(_status, &"text", "Unavailable · Sandbox controls are missing or could not be verified. Use a Linux session with unprivileged namespaces, seccomp and delegated cgroup v2 CPU, memory, swap and process controls, then check again.")
	elif issue == "self_test":
		Localization.bind(_status, &"text", "Unavailable · The local sandbox self-test did not pass. Reopen Orca and check again. If it still fails, you can still list file details.")
	elif check_failed:
		Localization.bind(_status, &"text", "The check did not enable isolated analysis. Confirm the Work session and Agent are still active, then check again.")
	else:
		Localization.bind(_status, &"text", "Off · The check runs offline on sample data without opening your selected files or installing anything.")


func _toggle_analysis() -> void:
	if not is_visible_in_tree() or _toggle.disabled or _checking or not is_instance_valid(_broker) or _broker.busy() or _broker.probing():
		return
	if not _controller.isolated_tools_status().is_empty():
		_controller.set_isolated_job_review_enabled(false)
		_refresh()
		return
	_checking = true
	_refresh()
	var enabled := await _controller.check_and_enable_isolated_runtime(_broker, _still_requested)
	if not _still_requested():
		_refresh()
		return
	_checking = false
	_refresh(not enabled)


func _still_requested() -> bool:
	return is_visible_in_tree() and not is_queued_for_deletion() and _checking


func _toggle_documentation(enabled: bool) -> void:
	if is_visible_in_tree() and _documentation.visible and not _checking:
		_controller.set_isolated_documentation_enabled(enabled)
	_refresh()
