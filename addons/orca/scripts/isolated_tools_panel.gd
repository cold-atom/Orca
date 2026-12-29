@tool
extends VBoxContainer

const Controller = preload("res://addons/orca/scripts/agent_controller.gd")
const Snapshots = preload("res://addons/orca/scripts/file_reference_snapshots.gd")
const Localization = preload("res://addons/orca/scripts/localization.gd")

var _controller: Controller
var _broker: Snapshots
var _runtime_help: Label
var _download_notice: Label
var _status: Label
var _toggle: Button
var _documentation: CheckButton
var _enabled := false
var _download_bytes := 0
var _checking := false
var _check_requested := false


func _ready() -> void:
	var heading := Label.new()
	heading.text = "Isolated file analysis (experimental)"
	heading.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(heading)
	var help := Label.new()
	help.text = "Let the Agent propose Python programs for files you Freeze in Work. Each Run, dependency download, documentation lookup, and Share requires its own approval. Stop or a session, mode or profile change turns analysis off."
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(help)
	_runtime_help = Label.new()
	_runtime_help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_runtime_help)
	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_status)
	_download_notice = Label.new()
	_download_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_download_notice)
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
	if is_instance_valid(_broker):
		_broker.lost.disconnect(_refresh)
	if _controller != controller or _broker != snapshots:
		_check_requested = false
	_controller = controller
	_broker = snapshots
	_broker.lost.connect(_refresh)
	_refresh()


func _process(_delta: float) -> void:
	if not is_instance_valid(_broker) or not (_broker.busy() or _broker.probing()):
		_refresh()


func _refresh(check_failed: bool = false) -> void:
	set_process(false)
	if not is_visible_in_tree() or is_queued_for_deletion():
		_check_requested = false
		return
	if _checking:
		_toggle.disabled = true
		_download_notice.hide()
		if not _check_requested:
			Localization.bind(_status, &"text", "Wait for the current operation to finish before checking isolated analysis.")
		elif _download_bytes > 0:
			Localization.bind(_status, &"text", "Downloading and verifying the analysis companion, then checking the sandbox…")
		else:
			Localization.bind(_status, &"text", "Checking the local sandbox…")
		return
	var available := is_instance_valid(_controller) and is_instance_valid(_broker)
	var current := _controller.isolated_tools_status() if available else {}
	var issue := _broker.runtime_issue() if available else ""
	var needs_restart := available and (_controller.isolated_runtime_needs_restart() or issue == "cleanup")
	var portable := available and _broker.portable_available()
	var platform := OS.get_name()
	var architecture := Engine.get_architecture_name()
	var linux_fallback := not portable and platform == "Linux" and architecture == "x86_64"
	var runtime_available := portable or (linux_fallback and Snapshots.supported())
	var busy := available and (_broker.busy() or _broker.probing())
	var can_check := available and runtime_available and _controller.can_check_isolated_runtime()
	_enabled = not current.is_empty() and not needs_restart
	_download_bytes = _broker.portable_size_bytes() if not _enabled and portable and _broker.portable_needs_download() else 0
	_runtime_help.visible = runtime_available
	if portable:
		_runtime_help.text = "The portable sandbox runs locally and may be slower than native Python. Jobs on large files may need targeted reads."
	else:
		_runtime_help.text = "The bundled Linux fallback requires matching system packages and verified sandbox controls."
	_download_notice.visible = _download_bytes > 0 and not needs_restart
	if _download_notice.visible:
		Localization.bind(_download_notice, &"text", "Download required (%s) · Orca downloads the companion from the official release for this version and verifies its SHA-256 hash. The sandbox check uses sample data and does not open your selected files.", [String.humanize_size(_download_bytes)])
	_documentation.visible = _enabled and current.get("documentation_available", false)
	_documentation.set_pressed_no_signal(_enabled and current.get("documentation_enabled", false))
	_toggle.disabled = busy or needs_restart or (not _enabled and not can_check)
	if _enabled:
		_toggle.text = "Disable isolated analysis"
	elif _download_bytes > 0:
		_toggle.text = "Download and enable for this session"
	else:
		_toggle.text = "Check and enable for this session"
	if busy:
		set_process(true)
	if not available:
		Localization.bind(_status, &"text", "Use Work in a resumable session with an Agent profile that supports file analysis.")
	elif needs_restart:
		Localization.bind(_status, &"text", "Analysis is paused because a previous result or cleanup could not be verified. Reopen Orca before checking again.")
	elif _enabled:
		Localization.bind(_status, &"text", "Enabled · Python %s\nAvailable: %s", [current["version"], ", ".join(current["tools"])])
	elif linux_fallback and (not runtime_available or issue == "packages"):
		Localization.bind(_status, &"text", "Unavailable · Orca could not verify its local components or the system packages. Use a supported installation with matching package files, then check again. Matching version numbers alone are insufficient.")
	elif not runtime_available:
		if (platform == "Windows" and architecture == "x86_64") or (platform == "macOS" and architecture in ["x86_64", "arm64"]):
			Localization.bind(_status, &"text", "Unavailable · This Orca release does not include a matching analysis companion for this platform.")
		else:
			Localization.bind(_status, &"text", "Unavailable · Portable analysis supports Linux and Windows (x86-64) and macOS (Intel and Apple silicon).")
	elif busy or _controller.is_busy():
		Localization.bind(_status, &"text", "Wait for the current operation to finish before checking isolated analysis.")
	elif not can_check:
		Localization.bind(_status, &"text", "Use Work in a resumable session with an Agent profile that supports file analysis.")
	elif issue == "download":
		Localization.bind(_status, &"text", "Orca could not download the analysis companion. Check your internet connection and try again.")
	elif issue == "worker":
		Localization.bind(_status, &"text", "Orca could not verify or start the analysis companion. Isolated analysis remains off.")
	elif issue == "controls" and linux_fallback:
		Localization.bind(_status, &"text", "Unavailable · Sandbox controls are missing or could not be verified. Use a Linux session with unprivileged namespaces, seccomp and delegated cgroup v2 CPU, memory, swap and process controls, then check again.")
	elif issue == "self_test":
		Localization.bind(_status, &"text", "Unavailable · The local sandbox self-test did not pass. Reopen Orca and check again. If it still fails, you can still list file details.")
	elif check_failed:
		Localization.bind(_status, &"text", "The check did not enable isolated analysis. Confirm the Work session and Agent are still active, then check again.")
	elif _download_bytes > 0:
		Localization.bind(_status, &"text", "Isolated analysis is off.")
	else:
		Localization.bind(_status, &"text", "Off · The check runs offline on sample data without opening your selected files or installing anything.")


func _toggle_analysis() -> void:
	if not is_visible_in_tree() or is_queued_for_deletion() or _toggle.disabled or _checking:
		return
	var was_enabled := _enabled
	var disclosed_bytes := _download_bytes
	_refresh()
	# A stale Check or Disable click cannot become consent to a different action.
	if _toggle.disabled or _enabled != was_enabled or (_download_bytes > 0 and _download_bytes != disclosed_bytes):
		return
	if _enabled:
		_controller.set_isolated_job_review_enabled(false)
		_refresh()
		return
	_checking = true
	_check_requested = true
	var allow_download := _download_bytes > 0
	_refresh()
	var enabled := await _controller.check_and_enable_isolated_runtime(_broker, _still_requested, allow_download)
	var requested := _check_requested
	_checking = false
	_check_requested = false
	_refresh(requested and not enabled)


func _still_requested() -> bool:
	return _check_requested and is_visible_in_tree() and not is_queued_for_deletion()


func _toggle_documentation(enabled: bool) -> void:
	if is_visible_in_tree() and _documentation.visible and not _checking:
		_controller.set_isolated_documentation_enabled(enabled)
	_refresh()
