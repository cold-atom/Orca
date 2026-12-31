@tool
extends Control

const ToolActivityCard = preload("res://addons/orca/scripts/tool_activity_card.gd")
const ToolActivityGroup = preload("res://addons/orca/scripts/tool_activity_group.gd")
const CardHeader = preload("res://addons/orca/scripts/card_header.gd")
const TaskListPanel = preload("res://addons/orca/scripts/task_list_panel.gd")
const ModeSwitchCard = preload("res://addons/orca/scripts/mode_switch_card.gd")
const ChangeCard = preload("res://addons/orca/scripts/change_card.gd")
const InputMapChangeCard = preload("res://addons/orca/scripts/input_map_change_card.gd")
const MainSceneChangeCard = preload("res://addons/orca/scripts/main_scene_change_card.gd")
const ProjectSettingsChangeCard = preload("res://addons/orca/scripts/project_settings_change_card.gd")
const SceneChangeCard = preload("res://addons/orca/scripts/scene_change_card.gd")
const LocalAssetImportCard = preload("res://addons/orca/scripts/local_asset_import_card.gd")
const ExternalTextSaveCard = preload("res://addons/orca/scripts/external_text_save_card.gd")
const ProjectFileCard = preload("res://addons/orca/scripts/project_file_card.gd")
const LocalAssetImport = preload("res://addons/orca/scripts/local_asset_import.gd")
const ConfiguredCommandCard = preload("res://addons/orca/scripts/configured_command_card.gd")
const IsolatedJobReviewCard = preload("res://addons/orca/scripts/isolated_job_review_card.gd")
const IsolatedJob = preload("res://addons/orca/scripts/isolated_job_proposal.gd")
const AgentController = preload("res://addons/orca/scripts/agent_controller.gd")
const EditorContext = preload("res://addons/orca/scripts/editor_context.gd")
const DiagnosticsService = preload("res://addons/orca/scripts/diagnostics_service.gd")
const GameProcessService = preload("res://addons/orca/scripts/game_process_service.gd")
const Config = preload("res://addons/orca/scripts/config.gd")
const ModelCatalogService = preload("res://addons/orca/scripts/model_catalog_service.gd")
const ProviderModelService = preload("res://addons/orca/scripts/provider_model_service.gd")
const SettingsView = preload("res://addons/orca/scripts/settings_view.gd")
const SessionStore = preload("res://addons/orca/scripts/session_store.gd")
const HistoryView = preload("res://addons/orca/scripts/history_view.gd")
const UiMetrics = preload("res://addons/orca/scripts/ui_metrics.gd")
const Localization = preload("res://addons/orca/scripts/localization.gd")
const ResponseAttribution = preload("res://addons/orca/scripts/response_attribution.gd")
const ImageAttachments = preload("res://addons/orca/scripts/image_attachments.gd")
const ImageCapability = preload("res://addons/orca/scripts/image_capability.gd")
const ImageAttachmentTray = preload("res://addons/orca/scripts/image_attachment_tray.gd")
const ScriptReferences = preload("res://addons/orca/scripts/script_references.gd")
const TextAttachments = preload("res://addons/orca/scripts/text_attachments.gd")
const FileReferences = preload("res://addons/orca/scripts/file_references.gd")
const ReferenceSnapshots = preload("res://addons/orca/scripts/file_reference_snapshots.gd")
const AttachmentManager = preload("res://addons/orca/scripts/attachment_manager.gd")
const PdfWorker = preload("res://addons/orca/scripts/pdf_attachment_worker.gd")
const MediaWorker = preload("res://addons/orca/scripts/media_attachment_worker.gd")
const NativeAudio = preload("res://addons/orca/scripts/native_audio_input.gd")
const AssetInspector = preload("res://addons/orca/scripts/asset_attachment_inspector.gd")
const AttachmentHelper = preload("res://addons/orca/scripts/native_helper_service.gd")
const AttachmentPaths = preload("res://addons/orca/scripts/tools.gd")
const ScriptReferenceTray = preload("res://addons/orca/scripts/script_reference_tray.gd")
const UpdatePanel = preload("res://addons/orca/scripts/update_panel.gd")
const ConnectionSetupPanel = preload("res://addons/orca/scripts/connection_setup_panel.gd")
const ScriptChangeJournal = preload("res://addons/orca/scripts/script_change_journal.gd")
const ProjectChangeJournal = preload("res://addons/orca/scripts/project_change_journal.gd")
const SupportReminder = preload("res://addons/orca/scripts/support_reminder.gd")
const SupportCard = preload("res://addons/orca/scripts/support_card.gd")
const StartupCheckCard = preload("res://addons/orca/scripts/startup_check_card.gd")
const SUPPORT_QUIET_MSEC := 30000
const PROMPT_MIN_LINES := 2
const PROMPT_MAX_LINES := 7
const PROMPT_MAX_DOCK_RATIO := 0.28
const CODE_MIN_VISIBLE_LINES := 2
const CODE_MAX_VISIBLE_LINES := 14
const WORKING_SQUARE_COUNT := 5
const WORKING_ANIMATION_INTERVAL := 0.095
const WORKING_ANIMATION_PHASES := 11
const SCROLL_FOLLOW_FRAMES := 4
const SCROLL_BOTTOM_EPSILON := 1.0
const GROUPABLE_TOOL_NAMES := {
	AttachmentManager.NAME: true,
	FileReferences.TOOL: true,
	"list_directory": true,
	"read_file": true,
	"search_files": true,
	"find_project_files": true,
	"inspect_scene": true,
	"inspect_animation": true,
	"inspect_editor_scene": true,
	"inspect_project_settings": true,
	"read_project_skill": true,
	"read_project_skill_file": true,
	"inspect_godot_api": true,
	"read_gdscript_function": true,
	"discover_dependencies": true,
	"find_project_symbols": true,
	"find_symbol_references": true,
	"get_editor_context": true,
	"get_diagnostics": true,
	"observe_game_run": true
}


class MessageTimestamp extends Label:
	const FADE_SECONDS := 0.12
	var _revealed := false
	var _fade: Tween

	func watch_card(card: PanelContainer) -> void:
		# Text, code and buttons can stop mouse events before they reach the card.
		# Recheck after both exit and enter so moving between children never flickers.
		var refresh := _refresh.bind(card)
		var controls := card.find_children("*", "Control", true, false)
		controls.append(card)
		for control: Control in controls:
			if control == card or control.mouse_filter == MOUSE_FILTER_STOP:
				control.mouse_entered.connect(refresh, CONNECT_DEFERRED)
				control.mouse_exited.connect(refresh, CONNECT_DEFERRED)
			if control.focus_mode != FOCUS_NONE:
				control.focus_entered.connect(refresh, CONNECT_DEFERRED)
				control.focus_exited.connect(refresh, CONNECT_DEFERRED)
		_refresh(card)

	func _refresh(card: PanelContainer) -> void:
		if not is_inside_tree():
			return
		var hovered := get_viewport().gui_get_hovered_control()
		var focused := get_viewport().gui_get_focus_owner()
		var over_card := hovered == card or (hovered != null and card.is_ancestor_of(hovered))
		var keyboard_focus := focused != null and focused.has_focus(true) and card.is_ancestor_of(focused)
		var reveal := over_card or keyboard_focus
		if reveal == _revealed:
			return
		_revealed = reveal
		if _fade != null:
			_fade.kill()
		_fade = create_tween()
		_fade.tween_property(self, "self_modulate:a", 1.0 if reveal else 0.0, FADE_SECONDS)


@onready var chat_scroll: ScrollContainer = $MarginContainer/VBoxContainer/ChatScroll
@onready var _chat_scroll_bar: VScrollBar = chat_scroll.get_v_scroll_bar()
@onready var _view_latest_button: Button = $MarginContainer/VBoxContainer/ChatScroll/ChatNavigationOverlay/ViewLatestButton
@onready var main_content: Control = $MarginContainer
@onready var main_margin: MarginContainer = $MarginContainer
@onready var header: VBoxContainer = $MarginContainer/VBoxContainer/Header
@onready var header_top_row: HBoxContainer = $MarginContainer/VBoxContainer/Header/TopRow
@onready var chat_feed: VBoxContainer = $MarginContainer/VBoxContainer/ChatScroll/ChatFeed
@onready var empty_state: Control = $MarginContainer/VBoxContainer/ChatScroll/ChatFeed/EmptyState
@onready var empty_content: VBoxContainer = $MarginContainer/VBoxContainer/ChatScroll/ChatFeed/EmptyState/Content
@onready var empty_logo: TextureRect = $MarginContainer/VBoxContainer/ChatScroll/ChatFeed/EmptyState/Content/Logo
@onready var empty_description: Label = $MarginContainer/VBoxContainer/ChatScroll/ChatFeed/EmptyState/Content/Description
@onready var empty_mode_hint: Label = $MarginContainer/VBoxContainer/ChatScroll/ChatFeed/EmptyState/Content/ModeHint
@onready var composer: PanelContainer = $MarginContainer/VBoxContainer/Composer
@onready var composer_content: VBoxContainer = $MarginContainer/VBoxContainer/Composer/ComposerContent
@onready var composer_actions: HBoxContainer = $MarginContainer/VBoxContainer/Composer/ComposerContent/ComposerActions
@onready var prompt_input: TextEdit = $MarginContainer/VBoxContainer/Composer/ComposerContent/PromptInput
@onready var mode_selector: Control = $MarginContainer/VBoxContainer/Composer/ComposerContent/ComposerActions/ModeSelector
@onready var mode_button: Button = $MarginContainer/VBoxContainer/Composer/ComposerContent/ComposerActions/ModeSelector/ModeButton
@onready var mode_label: Label = $MarginContainer/VBoxContainer/Composer/ComposerContent/ComposerActions/ModeSelector/Label
@onready var model_label: Button = $MarginContainer/VBoxContainer/Composer/ComposerContent/ComposerActions/ModelLabel
@onready var image_button: BaseButton = $MarginContainer/VBoxContainer/Composer/ComposerContent/ComposerActions/ImageButton
@onready var image_icon_view: TextureRect = $MarginContainer/VBoxContainer/Composer/ComposerContent/ComposerActions/ImageButton/Icon
@onready var send_button: BaseButton = $MarginContainer/VBoxContainer/Composer/ComposerContent/ComposerActions/SendButton
@onready var send_icon_view: TextureRect = $MarginContainer/VBoxContainer/Composer/ComposerContent/ComposerActions/SendButton/Icon
@onready var settings_button: BaseButton = $MarginContainer/VBoxContainer/Header/TopRow/SettingsButton
@onready var new_session_button: BaseButton = $MarginContainer/VBoxContainer/Header/TopRow/NewSessionButton
@onready var history_button: BaseButton = $MarginContainer/VBoxContainer/Header/TopRow/HistoryButton
@onready var header_title: Label = $MarginContainer/VBoxContainer/Header/TopRow/TitleGroup/Title
@onready var metrics_row: Control = $MarginContainer/VBoxContainer/Header/MetricsRow
@onready var header_separator: Control = $MarginContainer/VBoxContainer/HSeparator
@onready var context_label: Label = $MarginContainer/VBoxContainer/Header/MetricsRow/ContextLabel
@onready var cost_label: Label = $MarginContainer/VBoxContainer/Header/MetricsRow/CostLabel
@onready var empty_title: Label = $MarginContainer/VBoxContainer/ChatScroll/ChatFeed/EmptyState/Content/Title
@onready var mode_overlay: Control = $ModeOverlay
@onready var mode_menu: PanelContainer = $ModeOverlay/ModeMenu
@onready var mode_menu_heading: Label = $ModeOverlay/ModeMenu/MenuMargin/Content/Heading
@onready var mode_menu_help: Label = $ModeOverlay/ModeMenu/MenuMargin/Content/Help
@onready var mode_dismiss_button: Button = $ModeOverlay/DismissButton
@onready var build_mode_panel: PanelContainer = $ModeOverlay/ModeMenu/MenuMargin/Content/BuildOption
@onready var build_mode_button: Button = $ModeOverlay/ModeMenu/MenuMargin/Content/BuildOption/SelectButton
@onready var build_mode_icon: TextureRect = $ModeOverlay/ModeMenu/MenuMargin/Content/BuildOption/RowMargin/Row/Icon
@onready var plan_mode_panel: PanelContainer = $ModeOverlay/ModeMenu/MenuMargin/Content/PlanOption
@onready var plan_mode_button: Button = $ModeOverlay/ModeMenu/MenuMargin/Content/PlanOption/SelectButton
@onready var plan_mode_icon: TextureRect = $ModeOverlay/ModeMenu/MenuMargin/Content/PlanOption/RowMargin/Row/Icon

var agent_controller
var startup_complete := false
var settings_view
var diagnostics_service
var account_service
var _asset_import_picker: FileDialog
var _asset_picker_change_id := ""
var _external_text_picker: FileDialog
var _external_text_picker_change_id := ""
var mcp_service
var blender_service
var update_service
var analytics_service
var update_notice
var game_process_service
var model_catalog_service
var session_store
var history_view
var task_list_panel
var _send_icon: Texture2D
var _stop_icon: Texture2D
var _build_mode_icon: Texture2D
var _plan_mode_icon: Texture2D
var _stream_label: RichTextLabel
var _response_attribution: Dictionary = {}
var _stream_content := ""
var _transient_card: Control
var _working_timer: Timer
var _working_status_label: Label
var _working_squares: Array[Panel] = []
var _working_phase := -1
var _tool_cards: Dictionary = {}
var _turn_isolated_cards: Array[IsolatedJobReviewCard] = []
var _active_tool_group
var _tool_groups_by_call_id: Dictionary = {}
var _task_tool_arguments: Dictionary = {}
var _change_cards: Dictionary = {}
var _cleanup_activity_cards: Dictionary = {}
var _startup_cards: Dictionary = {}
var _change_origin_turns: Dictionary = {}
var _mode_items: Array[Button] = []
var _mode_panels: Array[PanelContainer] = []
var _body_font_size := 13
var _meta_font_size := 11
var _message_content_style := StyleBoxEmpty.new()
var _composer_style: StyleBoxFlat
var _composer_focus_style: StyleBoxFlat
var _new_session_dialog: ConfirmationDialog
var _workspace_picker: VBoxContainer
var _workspace_popup: PopupPanel
var _workspace_hint: Label
var _workspace_binding := {}
var _has_session_content := false
var _session: Dictionary = {}
var _last_usage_summary: Dictionary = {}
var _tool_event_indices: Dictionary = {}
var _session_resumable := true
var _turn_had_tools := false
var _turn_had_mode_request := false
var _session_resume_tainted := false
var _request_active := false
var _active_turn_id := 0
var _following_latest := true
var _chat_scroll_end := 0.0
var _scroll_follow_frames := 0
var _draft_images: Array = []
var _draft_image_sources: Array = []
var _draft_script_paths: Array = []
var _draft_files: Array = []
# Canonical selection paths serve only as draft-local deduplication keys.
# Only the metadata values are passed to the tray; neither goes to Send.
var _draft_file_references: Dictionary = {}
var _reference_snapshots: ReferenceSnapshots
var _reference_expiry: Timer
var _reference_profile := ""
var _reference_epoch := 0
var _reference_freeze_dialog: ConfirmationDialog
var _reference_freeze_picker: ConfirmationDialog
var _reference_freeze_multiple_button: Button
var _reference_freeze_offer := {}
var _reference_freeze_error := ""
var _reference_copying := false
var _active_file_references := {}
var _native_audio_dialog: ConfirmationDialog
var _native_audio_confirmation := {}
var _pdf_helper: AttachmentHelper
var _preview_text: TextEdit
var _script_reference_tray: PanelContainer
var _attachment_tray: PanelContainer
var _image_picker: FileDialog
var _image_preview: AcceptDialog
var _preview_texture: TextureRect
var _submitted_draft: Dictionary = {}
var _image_drop_target: Control
var _image_drop_cue: PanelContainer
var _image_drop_timer: Timer
var _connection_setup_card: PanelContainer
var _connection_overlay: Control
var _connection_overlay_scroll: ScrollContainer
var _connection_dock_open_notified := false
var _connection_first_open_pending := false
var _connection_first_open_checked := false
var _connection_setup_first_open := false
@onready var _edit_permission_button: Button = $MarginContainer/EditPermissionOverlay/EditPermissionButton
@onready var _edit_permission_status: Button = $MarginContainer/VBoxContainer/Header/TopRow/TitleGroup/EditPermissionStatus
var _edit_permission_dialog: ConfirmationDialog
var _live_auto_dialog
var _live_auto_action := {}
var _edit_permission_dialog_body: RichTextLabel
var _edit_permission_remember: CheckBox
var _edit_permission_blender: CheckBox
var _edit_permission_blender_only := false
var _edit_permission_blender_call_id := ""
var _edit_permission_blender_preference_revision := ""
var _edit_permission_default_only := false
var _edit_permission_dialog_project_root := ""
var _edit_permission_dialog_preference_revision := ""
var _edit_permission_dialog_session_id := ""
var _edit_permission_dialog_revision := -1
var _edit_permission_dialog_change_id := ""
var _edit_permission_dialog_turn_id := 0
var _support_reminder = SupportReminder.new()
var _support_card: PanelContainer
var _support_overlay: Control
var _support_overlay_scroll: ScrollContainer
var _support_overlay_margin: MarginContainer
var _support_quiet_since := 0
var _support_presented := false
var support_browser_opener := Callable()


func _enter_tree() -> void:
	Localization.attach(self)


func _ready() -> void:
	set_process(false)
	_setup_chat_scroll()
	if not Engine.is_editor_hint():
		return
	_send_icon = send_icon_view.texture
	var editor_theme := EditorInterface.get_editor_theme()
	_stop_icon = editor_theme.get_icon("Stop", "EditorIcons")
	_build_mode_icon = editor_theme.get_icon("Tools", "EditorIcons")
	_plan_mode_icon = editor_theme.get_icon("Script", "EditorIcons")
	var editor_font_size := editor_theme.get_font_size("font_size", "TextEdit")
	if editor_font_size <= 0:
		editor_font_size = editor_theme.get_font_size("font_size", "Label")
	if editor_font_size <= 0:
		editor_font_size = 13
	_body_font_size = maxi(editor_font_size + 1, 13)
	_meta_font_size = maxi(editor_font_size, 11)
	_apply_scaled_geometry()
	_setup_visual_theme(editor_theme)
	_setup_edit_permission_control()
	if update_service != null:
		update_notice = UpdatePanel.new()
		update_notice.name = "UpdateNotice"
		update_notice.compact = true
		update_notice.service = update_service
		var column := chat_scroll.get_parent()
		column.add_child(update_notice)
		column.move_child(update_notice, chat_scroll.get_index())
	_setup_image_attachments()
	task_list_panel = TaskListPanel.new()
	task_list_panel.resume_requested.connect(_on_resume_remaining_work)
	var main_column := chat_scroll.get_parent()
	main_column.add_child(task_list_panel)
	main_column.move_child(task_list_panel, composer.get_index())
	task_list_panel.item_rect_changed.connect(_position_attachment_tray)
	task_list_panel.visibility_changed.connect(_position_attachment_tray)
	prompt_input.add_theme_font_size_override("font_size", _body_font_size + 1)
	mode_button.add_theme_font_size_override("font_size", 1)
	mode_label.add_theme_font_size_override("font_size", maxi(_meta_font_size - 1, 11))
	mode_label.clip_text = true
	mode_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	model_label.add_theme_font_size_override("font_size", maxi(_meta_font_size - 1, 11))
	context_label.add_theme_font_size_override("font_size", maxi(_meta_font_size - 1, 11))
	cost_label.add_theme_font_size_override("font_size", maxi(_meta_font_size - 1, 11))
	empty_description.add_theme_font_size_override("font_size", _body_font_size + 2)
	empty_mode_hint.add_theme_font_size_override("font_size", _body_font_size + 1)
	_sync_model_ui()
	mode_selector.custom_minimum_size = model_label.get_combined_minimum_size()
	send_button.pressed.connect(_on_send_button_pressed)
	settings_button.pressed.connect(_on_settings_button_pressed)
	model_label.pressed.connect(_on_model_button_pressed)
	new_session_button.pressed.connect(_on_new_session_pressed)
	history_button.pressed.connect(_on_history_button_pressed)
	prompt_input.focus_entered.connect(_on_prompt_focus_changed.bind(true))
	prompt_input.focus_exited.connect(_on_prompt_focus_changed.bind(false))
	prompt_input.text_changed.connect(_sync_send_availability)
	prompt_input.text_changed.connect(_queue_prompt_height_sync)
	resized.connect(_on_dock_resized)

	agent_controller = _new_agent_controller()
	add_child(agent_controller)
	if analytics_service != null:
		agent_controller.usage_turn_accepted.connect(analytics_service.accept_turn)
		agent_controller.usage_turn_finished.connect(analytics_service.finish_turn)
		agent_controller.usage_operation.connect(analytics_service.operation)
	if account_service == null:
		account_service = preload("res://addons/orca/scripts/account_service.gd").new()
		add_child(account_service)
	agent_controller.account_service = account_service
	if mcp_service == null:
		mcp_service = preload("res://addons/orca/scripts/mcp_service.gd").new()
		add_child(mcp_service)
	agent_controller.mcp_service = mcp_service
	mcp_service.changed.connect(_on_live_connection_changed)
	mcp_service.live_work_allowed = func(): return agent_controller.get_mode() == 1 and not agent_controller.is_busy() and agent_controller._session_allows_auto_apply
	if blender_service == null:
		blender_service = preload("res://addons/orca/scripts/blender_workspace_service.gd").new()
		add_child(blender_service)
	agent_controller.blender_service = blender_service
	_setup_workspace_picker()
	blender_service.changed.connect(_dismiss_workspace_picker)
	agent_controller.mcp_read_requested.connect(_on_mcp_read_requested)
	agent_controller.api_client.account_service = account_service
	account_service.changed.connect(_on_account_state_changed)
	if diagnostics_service == null:
		diagnostics_service = DiagnosticsService.new()
		add_child(diagnostics_service)
	if game_process_service == null:
		game_process_service = GameProcessService.new()
		add_child(game_process_service)
	agent_controller.game_process_service = game_process_service
	model_catalog_service = ModelCatalogService.new()
	add_child(model_catalog_service)
	model_catalog_service.metadata_updated.connect(_on_model_metadata_updated)
	agent_controller.submission_admitted.connect(_on_turn_submission_admitted)
	agent_controller.message_received.connect(_on_turn_message_received)
	agent_controller.error_occurred.connect(_on_turn_error_occurred)
	agent_controller.tool_execution_started.connect(_on_turn_tool_execution_started)
	agent_controller.tool_execution_completed.connect(_on_turn_tool_execution_completed)
	agent_controller.command_review_requested.connect(_on_command_review_requested)
	agent_controller.isolated_job_review_requested.connect(_on_isolated_job_review_requested)
	agent_controller.isolated_job_share_requested.connect(_on_isolated_job_review_requested.bind("share"))
	agent_controller.isolated_resource_review_requested.connect(_on_isolated_job_review_requested.bind("resource"))
	agent_controller.isolated_job_progress.connect(_on_isolated_job_progress)
	agent_controller.edit_proposed.connect(_on_turn_edit_proposed)
	agent_controller.edit_resolved.connect(_on_edit_resolved)
	agent_controller.texture_import_stale_changed.connect(_on_texture_import_stale_changed)
	agent_controller.linked_removal_refreshed.connect(_on_linked_removal_refreshed)
	agent_controller.message_stream_started.connect(_on_turn_message_stream_started)
	agent_controller.message_stream_delta.connect(_on_turn_message_stream_delta)
	agent_controller.request_state_changed.connect(_on_turn_request_state_changed)
	agent_controller.request_cancelled.connect(_on_turn_request_cancelled)
	agent_controller.mode_changed.connect(_sync_mode_ui)
	agent_controller.edit_permission_changed.connect(_sync_edit_permission_ui)
	agent_controller.session_usage_changed.connect(_sync_session_usage)
	agent_controller.model_metadata_requested.connect(model_catalog_service.refresh)
	agent_controller.tasks_changed.connect(_on_tasks_changed)
	agent_controller.workflow_state_changed.connect(_on_turn_workflow_state_changed)
	agent_controller.startup_check_updated.connect(_on_startup_check_updated)
	agent_controller.work_mode_requested.connect(_on_turn_work_mode_requested)
	_setup_mode_menu()

	settings_view = SettingsView.new()
	settings_view.account_service = account_service
	settings_view.mcp_service = mcp_service
	settings_view.blender_service = blender_service
	settings_view.blender_work_allowed = func(): return _session_resumable and agent_controller.get_mode() == 1 and not agent_controller.is_busy()
	settings_view.blender_setup_message = agent_controller.blender_setup_message
	settings_view.update_service = update_service
	settings_view.analytics_service = analytics_service
	settings_view.hide()
	add_child(settings_view)
	settings_view.isolated_tools_panel.bind_session(agent_controller, _reference_snapshots)
	settings_view.extensions_view.blender_panel.preview_attachment_requested.connect(_attach_blender_preview)
	settings_view.extensions_view.blender_panel.chat_requested.connect(agent_controller.reconsider_omitted_workspace)
	settings_view.done_requested.connect(_on_settings_done)
	settings_view.settings_saved.connect(_on_settings_saved)
	settings_view.script_edit_default_requested.connect(_on_script_edit_default_requested)
	settings_view.blender_edit_default_requested.connect(func(enabled: bool):
		if enabled: _show_blender_permission_confirmation()
		else:
			agent_controller.set_blender_auto_apply_enabled(false)
			Config.set_project_blender_edit_default(false)
			settings_view.sync_script_edit_default())
	_setup_connection_overlay()
	session_store = SessionStore.new()
	agent_controller.script_change_writer = _checkpoint_script_change
	agent_controller.project_change_writer = _checkpoint_project_change
	history_view = HistoryView.new()
	history_view.hide()
	add_child(history_view)
	history_view.done_requested.connect(_on_history_done)
	history_view.session_requested.connect(_on_history_session_requested)
	history_view.delete_requested.connect(_on_history_delete_requested)
	history_view.delete_all_requested.connect(_on_history_delete_all_requested)
	history_view.new_session_requested.connect(_on_history_new_session_requested)
	_new_session_dialog = ConfirmationDialog.new()
	_new_session_dialog.title = "Start New Session"
	_new_session_dialog.dialog_text = "Save this conversation to History and start a new session?\n\nApplied file changes will remain."
	_new_session_dialog.ok_button_text = "Start New Session"
	_new_session_dialog.confirmed.connect(_start_new_session)
	add_child(_new_session_dialog)
	prompt_input.gui_input.connect(_on_prompt_gui_input)
	_set_request_active(false)
	_sync_metrics_visibility()
	_on_dock_resized()
	_queue_prompt_height_sync()
	agent_controller.refresh_session_usage()
	_refresh_model_metadata()
	call_deferred("_restore_active_session")
	_setup_support_reminder()
	startup_complete = true


func _process(_delta: float) -> void:
	if _scroll_follow_frames <= 0:
		set_process(false)
		return
	_scroll_to_bottom_now()
	_scroll_follow_frames -= 1
	if _scroll_follow_frames <= 0:
		set_process(false)


func _exit_tree() -> void:
	_clear_native_audio_confirmation()
	_reset_reference_preparation()
	if agent_controller != null:
		agent_controller.cancel_current_request()
	if mcp_service != null:
		mcp_service.shutdown()
	if blender_service != null:
		blender_service.shutdown()
	_cancel_attachment_intake()
	if session_store != null and not _session.is_empty() and _has_session_content:
		_save_current_session()


func update_readiness() -> String:
	if blender_service != null and blender_service.state != "disconnected": return "Disconnect the Blender workspace before updating."
	if mcp_service != null and mcp_service.busy():
		return "Finish or disconnect the active MCP operation before updating."
	if agent_controller != null and (agent_controller.is_busy() or not agent_controller._pending_change_id.is_empty() or not agent_controller._pending_work_mode_call_id.is_empty()):
		return "Finish or cancel the active Orca request and approvals before updating."
	if not prompt_input.text.strip_edges().is_empty() or _has_draft_attachments():
		return "Submit or clear the composer draft before restarting so it is not lost."
	return ""


func save_for_update() -> bool:
	return update_readiness().is_empty() and _save_current_session()


func _notification(what: int) -> void:
	if what == NOTIFICATION_DRAG_BEGIN and _image_drop_target != null:
		_begin_image_drag()
	elif what == NOTIFICATION_DRAG_END:
		_end_image_drag()
	elif what == MainLoop.NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		_sync_localized_empty_state()
		for label in chat_feed.find_children("*", "RichTextLabel", true, false):
			if label.has_meta("orca_message_text"):
				_queue_message_label_fit(label)
		call_deferred("_on_dock_resized")
		_queue_prompt_height_sync()
		_update_view_latest_button.call_deferred()


func _setup_visual_theme(editor_theme: Theme) -> void:
	var base_color := _editor_color(editor_theme, "base_color", Color(0.12, 0.125, 0.14))
	var border_color := _editor_color(editor_theme, "contrast_color_1", Color(0.25, 0.27, 0.3))
	var accent_color := _editor_color(editor_theme, "accent_color", Color(0.12, 0.55, 0.78))
	_composer_style = _make_composer_style(base_color.darkened(0.24), border_color)
	_composer_focus_style = _make_composer_style(base_color.darkened(0.2), accent_color)
	composer.add_theme_stylebox_override("panel", _composer_style)
	var menu_style := StyleBoxFlat.new()
	menu_style.bg_color = base_color.darkened(0.3)
	menu_style.border_color = Color(accent_color.r, accent_color.g, accent_color.b, 0.65)
	menu_style.set_border_width_all(UiMetrics.scaled_int(1))
	menu_style.set_corner_radius_all(UiMetrics.scaled_int(8))
	mode_menu.add_theme_stylebox_override("panel", menu_style)
	header_title.add_theme_font_size_override("font_size", _meta_font_size + 1)
	empty_title.add_theme_font_size_override("font_size", _body_font_size + 10)
	_view_latest_button.icon = editor_theme.get_icon("ArrowDown", "EditorIcons")
	_view_latest_button.add_theme_constant_override("icon_max_width", UiMetrics.scaled_int(14))
	_view_latest_button.add_theme_font_size_override("font_size", _meta_font_size)
	_view_latest_button.custom_minimum_size.y = UiMetrics.scaled(26)
	var navigation_padding := UiMetrics.scaled_vector(Vector2(6, 4))
	# Button measures the largest margins across its available states.
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled",
			"normal_mirrored", "hover_mirrored", "pressed_mirrored", "hover_pressed_mirrored", "disabled_mirrored"]:
		if not _view_latest_button.has_theme_stylebox(state):
			continue
		var style := _view_latest_button.get_theme_stylebox(state).duplicate() as StyleBox
		style.set_content_margin(SIDE_LEFT, navigation_padding.x)
		style.set_content_margin(SIDE_RIGHT, navigation_padding.x)
		style.set_content_margin(SIDE_TOP, navigation_padding.y)
		style.set_content_margin(SIDE_BOTTOM, navigation_padding.y)
		_view_latest_button.add_theme_stylebox_override(state, style)


func _editor_color(editor_theme: Theme, color_name: String, fallback: Color) -> Color:
	if editor_theme.has_color(color_name, "Editor"):
		return editor_theme.get_color(color_name, "Editor")
	return fallback


func _make_composer_style(background: Color, border: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = background
	style.border_color = border
	style.set_border_width_all(UiMetrics.scaled_int(1))
	style.set_corner_radius_all(UiMetrics.scaled_int(10))
	style.content_margin_left = UiMetrics.scaled(11)
	style.content_margin_top = UiMetrics.scaled(9)
	style.content_margin_right = UiMetrics.scaled(9)
	style.content_margin_bottom = UiMetrics.scaled(9)
	return style


func _apply_scaled_geometry() -> void:
	main_margin.add_theme_constant_override("margin_left", UiMetrics.scaled_int(10))
	main_margin.add_theme_constant_override("margin_top", UiMetrics.scaled_int(8))
	main_margin.add_theme_constant_override("margin_right", UiMetrics.scaled_int(10))
	main_margin.add_theme_constant_override("margin_bottom", UiMetrics.scaled_int(10))
	header.custom_minimum_size.y = UiMetrics.scaled(52)
	header.add_theme_constant_override("separation", UiMetrics.scaled_int(1))
	header_top_row.custom_minimum_size.y = UiMetrics.scaled(30)
	header_top_row.add_theme_constant_override("separation", UiMetrics.scaled_int(12))
	header_title.get_parent().add_theme_constant_override("separation", UiMetrics.scaled_int(4))
	metrics_row.custom_minimum_size.y = UiMetrics.scaled(20)
	chat_feed.add_theme_constant_override("separation", UiMetrics.scaled_int(8))
	empty_content.add_theme_constant_override("separation", UiMetrics.scaled_int(14))
	empty_logo.custom_minimum_size = UiMetrics.scaled_vector(Vector2(60, 60))
	composer_content.add_theme_constant_override("separation", UiMetrics.scaled_int(6))
	composer_actions.custom_minimum_size.y = UiMetrics.scaled(30)
	composer_actions.add_theme_constant_override("separation", UiMetrics.scaled_int(6))
	mode_selector.custom_minimum_size = UiMetrics.scaled_vector(Vector2(82, 24))
	model_label.custom_minimum_size = UiMetrics.scaled_vector(Vector2(82, 24))
	image_button.show()
	image_button.custom_minimum_size = UiMetrics.scaled_vector(Vector2(28, 28))
	image_icon_view.offset_left = -UiMetrics.scaled(10)
	image_icon_view.offset_top = -UiMetrics.scaled(10)
	image_icon_view.offset_right = UiMetrics.scaled(10)
	image_icon_view.offset_bottom = UiMetrics.scaled(10)
	for button in [new_session_button, history_button, settings_button]:
		button.custom_minimum_size = UiMetrics.scaled_vector(Vector2(28, 28))
	send_button.custom_minimum_size = UiMetrics.scaled_vector(Vector2(42, 34))
	send_icon_view.offset_left = -UiMetrics.scaled(11)
	send_icon_view.offset_top = -UiMetrics.scaled(11)
	send_icon_view.offset_right = UiMetrics.scaled(11)
	send_icon_view.offset_bottom = UiMetrics.scaled(11)
	mode_menu.custom_minimum_size.x = UiMetrics.scaled(260)
	_scale_local_styleboxes(mode_button, ["normal", "hover", "pressed", "disabled", "focus"])
	_scale_local_styleboxes(model_label, ["normal", "hover", "pressed", "disabled", "focus"])
	_scale_local_styleboxes(prompt_input, ["normal", "focus"])
	_scale_local_styleboxes(build_mode_button, ["hover", "pressed", "focus"])
	_scale_local_styleboxes(plan_mode_button, ["hover", "pressed", "focus"])
	var menu_margin := $ModeOverlay/ModeMenu/MenuMargin as MarginContainer
	_set_scaled_margins(menu_margin, 10, 10, 10, 10)
	var menu_content := $ModeOverlay/ModeMenu/MenuMargin/Content as VBoxContainer
	menu_content.add_theme_constant_override("separation", UiMetrics.scaled_int(5))
	menu_content.get_node("Separator").custom_minimum_size.y = UiMetrics.scaled(7)
	for panel in [build_mode_panel, plan_mode_panel]:
		var row_margin := panel.get_node("RowMargin") as MarginContainer
		_set_scaled_margins(row_margin, 8, 5, 8, 5)
		var row := row_margin.get_node("Row") as HBoxContainer
		row.add_theme_constant_override("separation", UiMetrics.scaled_int(9))
		row.get_node("Icon").custom_minimum_size = UiMetrics.scaled_vector(Vector2(20, 20))
		row.get_node("Check").custom_minimum_size = UiMetrics.scaled_vector(Vector2(16, 16))


func _set_scaled_margins(container: MarginContainer, left: float, top: float, right: float, bottom: float) -> void:
	container.add_theme_constant_override("margin_left", UiMetrics.scaled_int(left))
	container.add_theme_constant_override("margin_top", UiMetrics.scaled_int(top))
	container.add_theme_constant_override("margin_right", UiMetrics.scaled_int(right))
	container.add_theme_constant_override("margin_bottom", UiMetrics.scaled_int(bottom))


func _scale_local_styleboxes(control: Control, names: Array[String]) -> void:
	for style_name in names:
		var source := control.get_theme_stylebox(style_name)
		if not source is StyleBoxFlat:
			continue
		var style := (source as StyleBoxFlat).duplicate() as StyleBoxFlat
		style.border_width_left = UiMetrics.scaled_int(style.border_width_left) if style.border_width_left > 0 else 0
		style.border_width_top = UiMetrics.scaled_int(style.border_width_top) if style.border_width_top > 0 else 0
		style.border_width_right = UiMetrics.scaled_int(style.border_width_right) if style.border_width_right > 0 else 0
		style.border_width_bottom = UiMetrics.scaled_int(style.border_width_bottom) if style.border_width_bottom > 0 else 0
		style.corner_radius_top_left = UiMetrics.scaled_int(style.corner_radius_top_left) if style.corner_radius_top_left > 0 else 0
		style.corner_radius_top_right = UiMetrics.scaled_int(style.corner_radius_top_right) if style.corner_radius_top_right > 0 else 0
		style.corner_radius_bottom_right = UiMetrics.scaled_int(style.corner_radius_bottom_right) if style.corner_radius_bottom_right > 0 else 0
		style.corner_radius_bottom_left = UiMetrics.scaled_int(style.corner_radius_bottom_left) if style.corner_radius_bottom_left > 0 else 0
		if style.content_margin_left >= 0:
			style.content_margin_left = UiMetrics.scaled(style.content_margin_left)
		if style.content_margin_top >= 0:
			style.content_margin_top = UiMetrics.scaled(style.content_margin_top)
		if style.content_margin_right >= 0:
			style.content_margin_right = UiMetrics.scaled(style.content_margin_right)
		if style.content_margin_bottom >= 0:
			style.content_margin_bottom = UiMetrics.scaled(style.content_margin_bottom)
		control.add_theme_stylebox_override(style_name, style)


func _on_prompt_focus_changed(focused: bool) -> void:
	composer.add_theme_stylebox_override("panel", _composer_focus_style if focused else _composer_style)
	_pause_support_reminder()


func _setup_image_attachments() -> void:
	_reference_snapshots = _new_reference_snapshots()
	_reference_snapshots.lost.connect(_on_reference_broker_lost)
	add_child(_reference_snapshots)
	_reference_expiry = Timer.new()
	_reference_expiry.wait_time = 1.0
	_reference_expiry.ignore_time_scale = true
	_reference_expiry.timeout.connect(_expire_file_references)
	add_child(_reference_expiry)
	# MarginContainer owns its direct children's rectangles. A plain Control host
	# keeps the positioned tray out of that layout contract and contributes no minimum size.
	var overlay_host := Control.new()
	overlay_host.name = "AttachmentOverlay"
	overlay_host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	main_content.add_child(overlay_host)
	_attachment_tray = ImageAttachmentTray.new()
	_attachment_tray.name = "AttachmentTray"
	overlay_host.add_child(_attachment_tray)
	_attachment_tray.remove_requested.connect(_remove_draft_image)
	_attachment_tray.preview_requested.connect(_show_image_preview)
	_attachment_tray.hide()
	_script_reference_tray = ScriptReferenceTray.new()
	_script_reference_tray.name = "ScriptReferenceTray"
	overlay_host.add_child(_script_reference_tray)
	_script_reference_tray.remove_requested.connect(_remove_script_reference)
	_script_reference_tray.open_requested.connect(_open_script_reference)
	_script_reference_tray.preview_requested.connect(_show_text_preview)
	_script_reference_tray.hide()
	_reference_freeze_multiple_button = Button.new()
	_reference_freeze_multiple_button.name = "FreezeMultipleFiles"
	_reference_freeze_multiple_button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	Localization.bind(_reference_freeze_multiple_button, &"text", "Freeze multiple files…")
	_reference_freeze_multiple_button.pressed.connect(_show_reference_freeze_picker)
	_reference_freeze_multiple_button.hide()
	var composer_content := prompt_input.get_parent()
	composer_content.add_child(_reference_freeze_multiple_button)
	composer_content.move_child(_reference_freeze_multiple_button, 0)
	_setup_image_intake(overlay_host)
	composer.resized.connect(_position_attachment_tray)
	composer.item_rect_changed.connect(_position_attachment_tray)
	image_button.pressed.connect(_on_image_button_pressed)
	_image_preview = AcceptDialog.new()
	_image_preview.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	Localization.bind(_image_preview, &"title", "Image preview")
	_image_preview.get_ok_button().auto_translate_mode = Node.AUTO_TRANSLATE_MODE_ALWAYS
	_image_preview.get_ok_button().text = "Done"
	_preview_texture = TextureRect.new()
	_preview_texture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_preview_texture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_preview_texture.custom_minimum_size = UiMetrics.scaled_vector(Vector2(260, 240))
	_image_preview.add_child(_preview_texture)
	_preview_text = TextEdit.new()
	_preview_text.editable = false
	_preview_text.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_preview_text.custom_minimum_size = _preview_texture.custom_minimum_size
	_preview_text.hide()
	_image_preview.add_child(_preview_text)
	_image_preview.visibility_changed.connect(func():
		if not _image_preview.visible:
			_preview_texture.texture = null
			_preview_text.clear()
			_preview_text.clear_undo_history()
	)
	add_child(_image_preview)


func _on_image_button_pressed() -> void:
	_sync_send_availability()
	if image_button.disabled or not _attachment_input_available():
		return
	_ensure_session()
	var session_id := str(_session.get("id", ""))
	if session_id.is_empty():
		return
	# OS dialogs can return after navigation and don't track Window.visible.
	# Each opening gets a distinct identity, even within the same conversation.
	var picker := FileDialog.new()
	picker.access = FileDialog.ACCESS_FILESYSTEM
	picker.file_mode = FileDialog.FILE_MODE_OPEN_FILES
	picker.use_native_dialog = true
	Localization.bind(picker, &"title", "Attach files")
	if _draft_files.size() + _draft_script_paths.size() < TextAttachments.MAX_FILES:
		picker.add_filter(TextAttachments.picker_filter(), Localization.message("Text files and scripts"))
		picker.add_filter("*.pdf,*.PDF", Localization.message("PDF documents"))
		picker.add_filter("*.mp4,*.MP4,*.mov,*.MOV,*.webm,*.WEBM,*.ogv,*.OGV", Localization.message("Video files"))
		picker.add_filter("*.wav,*.WAV,*.mp3,*.MP3,*.ogg,*.OGG,*.flac,*.FLAC", Localization.message("Audio files"))
		picker.add_filter("*.glb,*.GLB,*.gltf,*.GLTF,*.ttf,*.TTF,*.otf,*.OTF,*.zip,*.ZIP", Localization.message("3D assets, fonts and ZIP archives"))
	if _image_intake_error(1).is_empty():
		picker.add_filter("*.png,*.jpg,*.jpeg,*.webp", Localization.message("Images"))
	picker.files_selected.connect(_on_images_selected.bind(picker, session_id))
	picker.canceled.connect(_on_images_selected.bind(PackedStringArray(), picker, session_id))
	# Let the display server finish the transfer before closing its window.
	picker.files_dropped.connect(_on_picker_files_dropped.bind(picker, session_id), CONNECT_DEFERRED)
	_image_picker = picker
	add_child(picker)
	_pause_support_reminder()
	picker.popup_file_dialog()


func _on_picker_files_dropped(paths: PackedStringArray, picker: FileDialog, session_id: String) -> void:
	# Only the Godot fallback browser in its own OS window can isolate a
	# desktop drop. The main editor's files_dropped signal also imports it.
	if not is_instance_valid(picker) or picker != _image_picker or not picker.visible or picker.is_embedded():
		return
	if picker.get_window_id() != get_window().get_window_id() and get_last_exclusive_window() == picker:
		_on_images_selected(paths, picker, session_id)


func _on_images_selected(paths: PackedStringArray, picker: FileDialog, session_id: String) -> void:
	if not is_instance_valid(picker) or picker != _image_picker:
		return
	_close_image_picker()
	if session_id != str(_session.get("id", "")) or not _attachment_input_available():
		return
	if not paths.is_empty():
		_attach_files(paths, true)
	prompt_input.grab_focus()


func _close_image_picker() -> void:
	if _image_picker == null:
		return
	var picker := _image_picker
	_image_picker = null
	picker.hide()
	picker.queue_free()
	_pause_support_reminder()


func _attachment_input_available() -> bool:
	if _image_picker != null or not main_content.is_visible_in_tree() or not _session_resumable or not prompt_input.editable:
		return false
	if _reference_copying or (_reference_snapshots != null and _reference_snapshots.busy()):
		return false
	if get_last_exclusive_window() != get_window() or mode_overlay.visible:
		return false
	for dialog in [_image_preview, _new_session_dialog, _workspace_popup, _reference_freeze_picker, _reference_freeze_dialog]:
		if dialog != null and dialog.visible:
			return false
	return true


func _image_intake_error(count: int) -> String:
	if not _session_resumable or not prompt_input.editable or not main_content.is_visible_in_tree():
		return "This conversation is not accepting attachments."
	var capability := _selected_image_capability()
	if capability != "supported":
		return "This model does not support image input." if capability == "unsupported" else "Image support is unconfirmed. Configure it in Provider settings."
	if count <= 0 or count + _draft_images.size() > ImageAttachments.MAX_IMAGES:
		return "Attach at most four images per message."
	return ""


func _selected_image_capability() -> String:
	if Config.get_provider() == "orca_cloud" and account_service != null:
		return ImageCapability.resolve(account_service.profile_config(Config.get_model(), Config.get_reasoning_effort()))
	return ImageCapability.resolve(Config.get_active_provider_config())


func _has_draft_attachments() -> bool:
	return not _draft_images.is_empty() or not _draft_script_paths.is_empty() \
		or not _draft_files.is_empty() or not _draft_file_references.is_empty()


# Hover is lexical only. External paths are accepted solely from the active
# picker, never from a Control's arbitrary drag payload.
func _attachment_batch(paths, from_picker: bool = false) -> Dictionary:
	if not _attachment_input_available() or typeof(paths) not in [TYPE_ARRAY, TYPE_PACKED_STRING_ARRAY] or paths.is_empty() or paths.size() > ImageAttachments.MAX_IMAGES + TextAttachments.MAX_FILES + FileReferences.MAX_FILES:
		return {"error": "Choose up to four images, four files or scripts, and 24 file references."}
	var images: Array = []
	var files: Array = []
	var scripts := _draft_script_paths.duplicate()
	var reference_paths := {}
	for raw in paths:
		if typeof(raw) != TYPE_STRING or raw.is_empty() or raw.length() > 4096:
			return {"error": TextAttachments.PATH_ERROR}
		var path: String = raw
		if not path.begins_with("res://"):
			if not from_picker:
				return {"error": TextAttachments.PATH_ERROR}
			if OS.get_name() == "Windows":
				path = path.replace("\\", "/")
			if not TextAttachments.local_path_allowed(path):
				return {"error": TextAttachments.PATH_ERROR}
			var localized := ProjectSettings.localize_path(path)
			if localized.begins_with("res://"):
				path = localized
		if path.simplify_path() != path or path.contains("\\") or path.to_utf8_buffer().has(0):
			return {"error": TextAttachments.PATH_ERROR}
		var extension := path.get_extension().to_lower()
		if extension in ImageAttachments.EXTENSIONS:
			images.append(path)
		elif path.begins_with("res://") and path.get_extension() == "gd":
			if not ScriptReferences.path_error(path).is_empty():
				return {"error": TextAttachments.PATH_ERROR}
			if path not in scripts:
				scripts.append(path)
		elif TextAttachments.supports_extension(extension):
			if not TextAttachments.valid_name(path if path.begins_with("res://") else path.get_file()):
				return {"error": TextAttachments.PATH_ERROR}
			files.append(path)
		else:
			var error := FileReferences.path_error(path)
			if not error.is_empty():
				return {"error": error}
			reference_paths[path] = true
	var reference_count := _draft_file_references.merged(reference_paths).size()
	if reference_count > FileReferences.MAX_FILES:
		return {"error": FileReferences.QUOTA_ERROR}
	if scripts.size() + _draft_files.size() + files.size() > TextAttachments.MAX_FILES:
		return {"error": TextAttachments.COUNT_ERROR}
	if not images.is_empty():
		var error := _image_intake_error(images.size())
		if not error.is_empty():
			return {"error": error}
	return {"images": images, "scripts": scripts, "files": files, "reference_paths": reference_paths}


func _attach_files(paths, from_picker: bool = false) -> bool:
	if not _draft_file_references.is_empty():
		_expire_file_references()
	var batch := _attachment_batch(paths, from_picker)
	if batch.has("error"):
		_show_image_intake_error(batch["error"])
		return false
	# Build a complete candidate before changing any part of the current draft.
	for path in batch["scripts"]:
		if path not in _draft_script_paths and not ScriptReferences.path_error(path, true).is_empty():
			_show_image_intake_error(TextAttachments.PATH_ERROR)
			return false
	var file_references := _draft_file_references.duplicate()
	var observations: Array = []
	var profile := _current_reference_profile()
	var anchor_sources: bool = not profile.is_empty() and agent_controller.can_freeze_file_references() \
		and ReferenceSnapshots.supported() and not _reference_snapshots.portable_needs_download()
	for path in batch["reference_paths"]:
		if file_references.has(path):
			continue
		var result := FileReferences.prepare(path)
		if result.has("error"):
			_show_image_intake_error(result["error"])
			return false
		var record: Dictionary = result["file"]
		record["selected_at"] = Time.get_ticks_msec()
		file_references[path] = record
		if anchor_sources:
			var token := Crypto.new().generate_random_bytes(16).hex_encode()
			record["selection"] = token
			observations.append({"token": token, "path": ProjectSettings.globalize_path(path),
				"project": path.begins_with("res://"), "bytes": record["bytes"]})
	if not FileReferences.valid_records(FileReferences.receipts(file_references.values())):
		_show_image_intake_error(FileReferences.QUOTA_ERROR)
		return false
	var files := _draft_files.duplicate()
	var remaining := AttachmentManager.MAX_TOTAL
	var remaining_pdf := PdfWorker.MAX_TOTAL
	var remaining_media := MediaWorker.MAX_TOTAL
	var remaining_assets := AssetInspector.MAX_TOTAL
	for file in files:
		if TextAttachments.is_pdf(file): remaining_pdf -= TextAttachments.byte_count(file)
		elif TextAttachments.is_media(file): remaining_media -= TextAttachments.byte_count(file)
		elif TextAttachments.is_asset(file): remaining_assets -= TextAttachments.byte_count(file)
		else: remaining -= TextAttachments.byte_count(file)
	var manager: AttachmentManager = agent_controller.attachments if agent_controller is AgentController else null
	for path in batch["files"]:
		var result := TextAttachments.prepare_file(path, manager, remaining, remaining_pdf, remaining_media, remaining_assets)
		if result.has("error"):
			_show_image_intake_error(result["error"])
			return false
		files.append(result["file"])
		if TextAttachments.is_pdf(result["file"]): remaining_pdf -= TextAttachments.byte_count(result["file"])
		elif TextAttachments.is_media(result["file"]): remaining_media -= TextAttachments.byte_count(result["file"])
		elif TextAttachments.is_asset(result["file"]): remaining_assets -= TextAttachments.byte_count(result["file"])
		else: remaining -= TextAttachments.byte_count(result["file"])
	var images: Array = []
	for path in batch["images"]:
		if path.begins_with("res://") and not AttachmentPaths._validate_path(path, false).is_empty():
			_show_image_intake_error(TextAttachments.PATH_ERROR)
			return false
		var result := _prepare_image_file(path)
		if not result.get("success", false):
			_show_image_intake_error(str(result.get("error", "Could not prepare image.")))
			return false
		images.append(result)
	if not observations.is_empty():
		_observe_reference_batch(observations, profile, files, batch["scripts"], file_references, images)
		return true
	return _commit_attachment_batch(files, batch["scripts"], file_references, images)


func _commit_attachment_batch(files: Array, scripts: Array, file_references: Dictionary, images: Array) -> bool:
	if not images.is_empty():
		var previews := images.map(func(result): return result["image"])
		var sources := images.map(func(result): return result.get("source", {}))
		if not _accept_prepared_images(previews, sources):
			return false
	# Broker observation can finish after a reference in the copied draft expired.
	var expired := _take_expired_reference_records(file_references, Time.get_ticks_msec())
	_release_reference_records(expired.values())
	var draft_expired := expired.keys().any(func(path): return _draft_file_references.has(path))
	var attachments_changed: bool = files.size() != _draft_files.size() or scripts != _draft_script_paths
	if attachments_changed or file_references != _draft_file_references:
		_draft_files = files
		_draft_script_paths.assign(scripts)
		_draft_file_references = file_references
		if not _draft_file_references.is_empty() and _reference_expiry.is_stopped():
			_reference_expiry.start()
		_refresh_script_reference_tray()
		if attachments_changed and files.any(TextAttachments.is_pdf):
			_prepare_pdf_worker()
	if draft_expired:
		_show_image_intake_error(FileReferences.DRAFT_EXPIRED)
	return true


func _observe_reference_batch(observations: Array, profile: String, files: Array, scripts: Array, references: Dictionary, images: Array) -> void:
	var session = _session.get("id")
	var epoch := _reference_epoch
	_reference_profile = profile
	var status := await _reference_snapshots.observe(observations)
	var tokens := observations.map(func(entry): return entry["token"])
	if not is_inside_tree() or is_queued_for_deletion() or epoch != _reference_epoch or session != _session.get("id") or profile != _current_reference_profile() \
			or agent_controller.get_mode() != AgentController.AgentMode.BUILD or not _session_resumable or not main_content.is_visible_in_tree():
		_reference_snapshots.forget(tokens)
		return
	if status == "unavailable":
		# Unsupported filesystems/runtime can still provide metadata. No
		# selection token or byte authority is available in this case.
		for record in references.values():
			if record.get("selection") in tokens:
				record.erase("selection")
				record["freeze_error"] = FileReferences.UNAVAILABLE_ERROR
	elif status != "ok":
		_show_image_intake_error(_reference_status_message(status))
		return
	if not _commit_attachment_batch(files, scripts, references, images):
		_reference_snapshots.forget(tokens)


func _prepare_pdf_worker(retry: bool = false) -> void:
	if not Engine.is_editor_hint() or not agent_controller is AgentController or not agent_controller.can_prepare_pdf_companion():
		return
	if _pdf_helper == null:
		_pdf_helper = AttachmentHelper.new(true)
		add_child(_pdf_helper)
	if _pdf_helper.automatic_downloads_enabled() and not _pdf_helper.entry.is_empty() and not _pdf_helper.busy() and (retry or _pdf_helper.state != "ready"):
		_pdf_helper.prepare()


func _prepare_image_file(path: String) -> Dictionary:
	return ImageAttachments.prepare_file(path, true)


func _accept_prepared_images(prepared: Array, sources: Array = []) -> bool:
	var error := _image_intake_error(prepared.size())
	if error.is_empty() and session_store != null:
		error = session_store.image_storage_error(_session, _draft_images + prepared)
	if not error.is_empty():
		_show_image_intake_error(error)
		return false
	# Match by attachment position: distinct originals can have identical pixels.
	_draft_image_sources.resize(_draft_images.size())
	_draft_image_sources.append_array(sources)
	_draft_images.append_array(prepared)
	_refresh_attachment_tray()
	return true


func _show_image_intake_error(message: String) -> void:
	_add_message("Attachments", message, Color.INDIAN_RED, "error")


func _clipboard_has_image() -> bool:
	return DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD) and DisplayServer.clipboard_has_image()


func _clipboard_image() -> Image:
	return DisplayServer.clipboard_get_image()


func _try_paste_image() -> bool:
	# No clipboard polling: this callback runs only for an explicit composer Paste.
	if not _clipboard_has_image():
		return false
	var error := _image_intake_error(1)
	if not error.is_empty():
		_show_image_intake_error(error)
		return true
	var result := ImageAttachments.prepare_image(_clipboard_image(), "Pasted image.png")
	if result.get("success", false):
		_accept_prepared_images([result["image"]])
	else:
		_show_image_intake_error(str(result.get("error", "Could not read clipboard image.")))
	return true


func _attachment_drag_paths(data):
	if typeof(data) == TYPE_DICTIONARY:
		if data.get("type") in ["files", "files_and_dirs"]:
			return data.get("files")
		if data.get("type") == "script_list_element":
			var path := _current_script_drag_path(data.get("script_list_element"))
			if path.begins_with("res://") and path.get_extension() == "gd":
				return [path]
	return []


func _setup_image_intake(overlay_host: Control) -> void:
	prompt_input.image_paste_handler = _try_paste_image
	# A temporary Control covers nested message cards, buttons and thumbnails
	# only during eligible Godot file drags. Plain text retains native handling.
	_image_drop_target = Control.new()
	_image_drop_target.name = "ImageDropTarget"
	_image_drop_target.mouse_filter = Control.MOUSE_FILTER_STOP
	_image_drop_target.hide()
	overlay_host.add_child(_image_drop_target)
	_image_drop_target.mouse_exited.connect(_hide_image_drop_cue)
	chat_scroll.item_rect_changed.connect(_position_image_drop_target)
	composer.item_rect_changed.connect(_position_image_drop_target)
	for target in [_image_drop_target, prompt_input, composer, composer_content, composer_actions, mode_selector, mode_button, model_label, image_button, send_button]:
		target.set_drag_forwarding(Callable(), _can_drop_image_data.bind(target), _drop_image_data.bind(target))
	_image_drop_cue = PanelContainer.new()
	_image_drop_cue.name = "ImageDropCue"
	_image_drop_cue.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var accent := _composer_focus_style.border_color if _composer_focus_style != null else Color(0.42, 0.7, 0.9)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(accent, 0.13)
	style.border_color = Color(accent, 0.95)
	style.set_border_width_all(UiMetrics.scaled_int(2))
	style.set_corner_radius_all(UiMetrics.scaled_int(8))
	style.set_content_margin_all(UiMetrics.scaled(8))
	_image_drop_cue.add_theme_stylebox_override("panel", style)
	var label := Label.new()
	label.text = "Drop files to attach"
	label.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var background := StyleBoxFlat.new()
	background.bg_color = Color(0.075, 0.09, 0.11, 0.96)
	background.set_corner_radius_all(UiMetrics.scaled_int(6))
	background.set_content_margin_all(UiMetrics.scaled(6))
	label.add_theme_stylebox_override("normal", background)
	label.add_theme_color_override("font_color", Color.WHITE)
	label.add_theme_font_size_override("font_size", _meta_font_size)
	_image_drop_cue.add_child(label)
	overlay_host.add_child(_image_drop_cue)
	_image_drop_cue.hide()
	_image_drop_timer = Timer.new()
	_image_drop_timer.one_shot = true
	_image_drop_timer.wait_time = 0.15
	_image_drop_timer.timeout.connect(_refresh_image_drop_cue)
	add_child(_image_drop_timer)
	main_content.visibility_changed.connect(func():
		if not main_content.is_visible_in_tree():
			_cancel_attachment_intake()
		elif get_viewport().gui_is_dragging():
			_begin_image_drag()
	)


func _begin_image_drag() -> void:
	if not _attachment_input_available():
		return
	var paths = _attachment_drag_paths(get_viewport().gui_get_drag_data())
	if _attachment_batch(paths).has("error"):
		return
	_pause_support_reminder()
	_image_drop_target.show()
	_position_image_drop_target()


func _position_image_drop_target() -> void:
	if not _image_drop_target.visible:
		return
	var area := chat_scroll.get_global_rect().merge(composer.get_global_rect()).intersection(main_content.get_global_rect())
	_image_drop_target.global_position = area.position
	_image_drop_target.size = area.size


func _can_drop_image_data(_position: Vector2, data, target: Control) -> bool:
	if not target.is_visible_in_tree() or not _attachment_input_available():
		_hide_image_drop_cue()
		return false
	var accepted := not _attachment_batch(_attachment_drag_paths(data)).has("error")
	if accepted:
		var area := _image_drop_target if target == _image_drop_target else prompt_input
		var label := _image_drop_cue.get_child(0) as Label
		label.custom_minimum_size.x = clampf(area.size.x - UiMetrics.scaled(16), 0, UiMetrics.scaled(224))
		_image_drop_cue.size = area.size
		_image_drop_cue.global_position = area.global_position
		_image_drop_cue.show()
		_image_drop_timer.start()
	else:
		_hide_image_drop_cue()
	return accepted


func _drop_image_data(_position: Vector2, data, target: Control) -> void:
	_hide_image_drop_cue()
	if not target.is_visible_in_tree() or not _attachment_input_available():
		return
	if _attach_files(_attachment_drag_paths(data)):
		prompt_input.grab_focus()


func _current_script_drag_path(element) -> String:
	# Godot's script-list payload is an editor control, not a resource/path.
	# Compare identity only; never scrape it or invoke methods on supplied objects.
	return ScriptReferences.editor_drag_path(element)


func _prepare_script_references() -> Dictionary:
	return ScriptReferences.prepare(_draft_script_paths)


func _remove_script_reference(index: int) -> void:
	if index < 0 or _reference_copying or (_reference_snapshots != null and _reference_snapshots.busy()):
		return
	if index < _draft_script_paths.size():
		_draft_script_paths.remove_at(index)
	else:
		var file_index := index - _draft_script_paths.size()
		if file_index < _draft_files.size():
			_draft_files.remove_at(file_index)
		elif file_index - _draft_files.size() < _draft_file_references.size():
			var path: String = _draft_file_references.keys()[file_index - _draft_files.size()]
			_release_reference_records([_draft_file_references[path]])
			_draft_file_references.erase(path)
	_refresh_script_reference_tray()


func _open_script_reference(path: String) -> void:
	var error := ScriptReferences.path_error(path, true)
	if error.is_empty():
		if not EditorContext.open_file(path):
			_show_image_intake_error("The referenced script could not be opened.")
	else:
		_show_image_intake_error(error)


func _refresh_script_reference_tray() -> void:
	if _script_reference_tray == null:
		return
	var records: Array = []
	for path in _draft_script_paths:
		records.append({"filepath": path})
	records.append_array(_draft_files)
	var profile := _current_reference_profile() if not _draft_file_references.is_empty() else ""
	var eligible := 0
	for path in _draft_file_references:
		var record: Dictionary = _draft_file_references[path]
		var reason := _reference_freeze_reason(path, record, profile)
		if reason.is_empty() and record.get("state") != "ready":
			eligible += 1
		records.append(record.merged({"draft_path": path, "freeze_reason": reason}))
	_reference_freeze_multiple_button.visible = eligible >= 2
	_script_reference_tray.configure(records)
	call_deferred("_position_attachment_tray")
	_sync_send_availability()


func _hide_image_drop_cue() -> void:
	if _image_drop_cue != null:
		_image_drop_cue.hide()
	if _image_drop_timer != null:
		_image_drop_timer.stop()


func _refresh_image_drop_cue() -> void:
	var target := _image_drop_target if _image_drop_target.visible else composer
	if get_viewport().gui_is_dragging() and Rect2(Vector2.ZERO, target.size).has_point(target.get_local_mouse_position()):
		_can_drop_image_data(Vector2.ZERO, get_viewport().gui_get_drag_data(), target)
	else:
		_hide_image_drop_cue()


func _end_image_drag() -> void:
	_hide_image_drop_cue()
	if _image_drop_target != null:
		_image_drop_target.hide()


func _cancel_attachment_intake() -> void:
	_close_image_picker()
	_end_image_drag()


func _new_reference_snapshots() -> ReferenceSnapshots:
	return ReferenceSnapshots.new()


func _new_agent_controller() -> AgentController:
	return AgentController.new()


func _current_reference_profile() -> String:
	return agent_controller.file_reference_profile_key() if agent_controller is AgentController and _session_resumable else ""


func _reference_freeze_reason(path: String, record: Dictionary, profile: String) -> String:
	if _reference_selection_expired(record, Time.get_ticks_msec()):
		return FileReferences.DRAFT_EXPIRED
	if profile.is_empty():
		return FileReferences.PROFILE_ERROR
	if agent_controller.get_mode() != AgentController.AgentMode.BUILD:
		return FileReferences.WORK_ERROR
	if record.get("state") == "ready":
		return ""
	if not agent_controller.can_freeze_file_references() or not ReferenceSnapshots.supported():
		return FileReferences.UNAVAILABLE_ERROR
	if _reference_snapshots.portable_needs_download():
		return FileReferences.DOWNLOAD_ERROR
	if record.has("freeze_error"):
		return record["freeze_error"]
	if not record.has("selection") or _reference_profile != profile:
		return FileReferences.RESELECT_ERROR
	if path.begins_with("res://") and EditorContext.has_unsaved_file(path):
		return TextAttachments.DIRTY_ERROR
	return ""


func _show_reference_freeze(path: String, record: Dictionary) -> void:
	if not _attachment_input_available():
		return
	_reference_freeze_error = ""
	_reference_freeze_offer = _new_reference_freeze_offer({path: record.duplicate()}, _current_reference_profile())
	_prepare_reference_freeze_dialog("Freeze selected file?", "Freeze")
	_reference_freeze_dialog.popup_message(
		"Freeze “%s” (%d bytes) as a private temporary copy outside the project?\n\n%s\n\nOn Send, the model can list file details. A program needs separate Run approval. The copy expires at turn end or 15 minutes after selection, whichever comes first.",
		[FileReferences.safe_name(record["name"]), int(record["bytes"]), path])


func _show_reference_freeze_picker() -> void:
	if not _attachment_input_available():
		return
	_expire_file_references()
	var profile := _current_reference_profile()
	var entries := {}
	for path in _draft_file_references:
		var record: Dictionary = _draft_file_references[path]
		if record.get("state") != "ready" and _reference_freeze_reason(path, record, profile).is_empty():
			entries[path] = record.duplicate()
	if entries.size() < 2:
		_refresh_script_reference_tray()
		return
	var offer := _new_reference_freeze_offer(entries, profile)
	_reference_freeze_picker = preload("res://addons/orca/scripts/bounded_confirmation.gd").new()
	add_child(_reference_freeze_picker)
	Localization.bind(_reference_freeze_picker, &"title", "Choose files to freeze")
	var review := _reference_freeze_picker.get_ok_button()
	Localization.bind(review, &"text", "Review")
	review.disabled = true
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	_reference_freeze_picker.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	var instruction := Label.new()
	instruction.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	Localization.bind(instruction, &"text", "Choose 2 to %d draft files to review.", [FileReferences.MAX_FREEZE_BATCH])
	list.add_child(instruction)
	var choices := {}
	for path in entries:
		var choice := CheckBox.new()
		choice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		choice.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		Localization.bind(choice, &"text", "%s\n%d bytes", [ProjectSettings.globalize_path(path), int(entries[path]["bytes"])])
		list.add_child(choice)
		choices[path] = choice
	for choice in choices.values():
		choice.toggled.connect(_sync_reference_freeze_picker.bind(choices, review))
	_reference_freeze_picker.confirmed.connect(_review_reference_freeze_selection.bind(_reference_freeze_picker, choices, offer))
	_reference_freeze_picker.canceled.connect(_close_reference_freeze_picker)
	_reference_freeze_picker.body.hide()
	_reference_freeze_picker.popup_message("")


func _sync_reference_freeze_picker(_checked: bool, choices: Dictionary, review: Button) -> void:
	var count := choices.values().filter(func(choice): return choice.button_pressed).size()
	review.disabled = count < 2 or count > FileReferences.MAX_FREEZE_BATCH
	for choice in choices.values():
		choice.disabled = count >= FileReferences.MAX_FREEZE_BATCH and not choice.button_pressed


func _close_reference_freeze_picker() -> void:
	if is_instance_valid(_reference_freeze_picker):
		var picker := _reference_freeze_picker
		_reference_freeze_picker = null
		picker.hide()
		picker.queue_free()


func _review_reference_freeze_selection(picker: ConfirmationDialog, choices: Dictionary, offer: Dictionary) -> void:
	if picker != _reference_freeze_picker:
		return
	var selected := {}
	for path in choices:
		if choices[path].button_pressed:
			selected[path] = offer["entries"][path]
	_close_reference_freeze_picker()
	if selected.size() < 2 or selected.size() > FileReferences.MAX_FREEZE_BATCH or not _reference_freeze_context_current(offer):
		return
	for path in selected:
		var error := _reference_freeze_entry_error(path, selected[path], offer["profile"])
		if not error.is_empty():
			_show_reference_freeze_result(selected, path, error)
			return
	_reference_freeze_error = ""
	offer["entries"] = selected
	_reference_freeze_offer = offer
	_prepare_reference_freeze_dialog("Freeze selected files?", "Freeze")
	_reference_freeze_dialog.dialog_hide_on_ok = false
	var parts := [["Make %d private temporary copies outside the project?\n\n", [selected.size()]]]
	for path in selected:
		parts.append(["%s\n%d bytes", [ProjectSettings.globalize_path(path), int(selected[path]["bytes"])]])
		parts.append(["\n\n", []])
	parts.append(["Copies finish one at a time. If a copy fails or you cancel, completed copies stay frozen. Each copy expires at turn end or 15 minutes after its own selection, whichever comes first.\n\nOn Send, the model can list file details. A program needs separate Run approval.", []])
	_reference_freeze_dialog.popup_message("")
	Localization.bind_parts(_reference_freeze_dialog.body, &"text", parts)


func _new_reference_freeze_offer(entries: Dictionary, profile: String) -> Dictionary:
	return {"entries": entries, "profile": profile, "session": _session.get("id"), "epoch": _reference_epoch}


func _prepare_reference_freeze_dialog(title: String, action: String) -> void:
	if not is_instance_valid(_reference_freeze_dialog):
		_reference_freeze_dialog = preload("res://addons/orca/scripts/bounded_confirmation.gd").new()
		add_child(_reference_freeze_dialog)
		_reference_freeze_dialog.confirmed.connect(_confirm_reference_freeze)
		_reference_freeze_dialog.canceled.connect(_cancel_reference_freeze)
	Localization.bind(_reference_freeze_dialog.get_ok_button(), &"text", action)
	Localization.bind(_reference_freeze_dialog, &"title", title)
	_reference_freeze_dialog.dialog_hide_on_ok = true
	_reference_freeze_dialog.get_ok_button().show()
	_reference_freeze_dialog.get_cancel_button().show()


func _reference_freeze_context_current(offer: Dictionary) -> bool:
	return is_inside_tree() and not is_queued_for_deletion() and offer["epoch"] == _reference_epoch \
		and offer["session"] == _session.get("id") and _session_resumable and main_content.is_visible_in_tree() \
		and prompt_input.editable and agent_controller.get_mode() == AgentController.AgentMode.BUILD \
		and not offer["profile"].is_empty() and offer["profile"] == _current_reference_profile()


func _reference_freeze_entry_error(path: String, entry: Dictionary, profile: String) -> String:
	if _reference_selection_expired(entry, Time.get_ticks_msec()):
		return FileReferences.DRAFT_EXPIRED
	var record: Dictionary = _draft_file_references.get(path, {})
	if record.get("selection") != entry["selection"] or record.get("selected_at") != entry["selected_at"] \
			or record.get("bytes") != entry["bytes"] or record.get("state") == "ready":
		return FileReferences.CHANGED_ERROR
	return _reference_freeze_reason(path, record, profile)


func _confirm_reference_freeze() -> void:
	if _reference_freeze_offer.is_empty() or _reference_copying:
		return
	var offer := _reference_freeze_offer
	_expire_file_references()
	if not is_same(offer, _reference_freeze_offer):
		return
	if not _reference_freeze_context_current(offer):
		_cancel_reference_freeze()
		return
	var entries: Dictionary = offer["entries"]
	var multiple := entries.size() > 1
	for path in entries:
		var error := _reference_freeze_entry_error(path, entries[path], offer["profile"])
		if not error.is_empty():
			_cancel_reference_freeze()
			if multiple:
				_show_reference_freeze_result(entries, path, error)
			return
	_reference_copying = true
	Localization.bind(_reference_freeze_dialog, &"title", "Freezing selected files" if multiple else "Freezing selected file")
	if not multiple:
		_reference_freeze_dialog.popup_message("Copied %d of %d bytes.", [0, int(entries.values()[0]["bytes"])])
	_reference_freeze_dialog.get_ok_button().hide()
	_reference_freeze_dialog.get_cancel_button().grab_focus()
	var stopped_path := ""
	var error := ""
	for path in entries:
		offer["copying_path"] = path
		_reference_freeze_dialog.body.get_v_scroll_bar().value = 0
		_set_reference_progress(0, int(entries[path]["bytes"]))
		# Give the editor a frame to paint progress and handle Cancel before
		# each private command. The broker rechecks this exact revision.
		await get_tree().process_frame
		if not is_same(offer, _reference_freeze_offer) or not is_inside_tree() or is_queued_for_deletion():
			return
		error = await _freeze_reference_entry(offer, path, entries[path])
		if not is_same(offer, _reference_freeze_offer) or not is_inside_tree() or is_queued_for_deletion():
			return
		if not error.is_empty():
			stopped_path = path
			break
	_reference_copying = false
	_reference_freeze_offer = {}
	_reference_freeze_dialog.hide()
	_expire_file_references()
	_refresh_script_reference_tray()
	if multiple and _reference_freeze_context_current(offer):
		_show_reference_freeze_result(entries, stopped_path, error)
	elif not error.is_empty() and error not in [FileReferences.FREEZE_CANCELLED, FileReferences.DRAFT_EXPIRED]:
		_reference_freeze_error = error
		_show_image_intake_error(error)


func _reference_freeze_dispatch_error(offer: Dictionary, path: String, entry: Dictionary) -> String:
	if offer.get("cancelled", false):
		return FileReferences.FREEZE_CANCELLED
	if not _reference_freeze_context_current(offer):
		return FileReferences.RESELECT_ERROR
	return _reference_freeze_entry_error(path, entry, offer["profile"])


func _freeze_reference_entry(offer: Dictionary, path: String, entry: Dictionary) -> String:
	var error := _reference_freeze_dispatch_error(offer, path, entry)
	if not error.is_empty():
		return error
	if _reference_snapshots.busy():
		return "File reference preparation is busy. Try Freeze again when it finishes."
	var token: String = entry["selection"]
	var status := await _reference_snapshots.freeze(token, _show_reference_progress.bind(int(entry["bytes"])))
	if not is_same(offer, _reference_freeze_offer) or not is_inside_tree() or is_queued_for_deletion():
		return FileReferences.FREEZE_CANCELLED
	error = _reference_freeze_dispatch_error(offer, path, entry)
	var record: Dictionary = _draft_file_references.get(path, {})
	if error.is_empty() and status == "ok" and _reference_snapshots.has_frozen_revision(token):
		record["state"] = "ready"
		return ""
	if error.is_empty():
		error = FileReferences.UNAVAILABLE_ERROR if status == "ok" else _reference_status_message(status)
	if status in ["ok", "discarded", "changed", "unavailable"]:
		_reference_snapshots.forget([token])
		if record.get("selection") == token:
			record.erase("selection")
			if error != FileReferences.FREEZE_CANCELLED:
				record["freeze_error"] = error
	return error


func _show_reference_freeze_result(entries: Dictionary, stopped_path: String, error: String) -> void:
	var frozen := 0
	for path in entries:
		var record: Dictionary = _draft_file_references.get(path, {})
		if record.get("state") == "ready" and record.get("selection") == entries[path]["selection"]:
			frozen += 1
	_prepare_reference_freeze_dialog("Freeze result", "Done")
	_reference_freeze_dialog.get_cancel_button().hide()
	if error.is_empty():
		_reference_freeze_dialog.popup_message("Frozen: %d of %d requested files.", [frozen, entries.size()])
	else:
		_reference_freeze_dialog.popup_message("Frozen: %d of %d requested files.\n\nStopped at:\n%s\n\n%s",
			[frozen, entries.size(), ProjectSettings.globalize_path(stopped_path), Localization.source(error)])


func _show_reference_progress(copied: int, count: int) -> void:
	if is_instance_valid(_reference_freeze_dialog) and _reference_freeze_dialog.visible and copied >= 0 and copied <= count:
		_set_reference_progress(copied, count)


func _set_reference_progress(copied: int, count: int) -> void:
	var entries: Dictionary = _reference_freeze_offer["entries"]
	if entries.size() > 1:
		var path: String = _reference_freeze_offer["copying_path"]
		Localization.bind(_reference_freeze_dialog.body, &"text", "File %d of %d\n\n%s\n\nCopied %d of %d bytes.",
			[entries.keys().find(path) + 1, entries.size(), ProjectSettings.globalize_path(path), copied, count])
	else:
		Localization.bind(_reference_freeze_dialog.body, &"text", "Copied %d of %d bytes.", [copied, count])


func _cancel_reference_freeze() -> void:
	if is_instance_valid(_reference_freeze_dialog):
		_reference_freeze_dialog.hide()
	if _reference_copying:
		_reference_freeze_offer["cancelled"] = true
		_reference_snapshots.cancel_freeze()
	else:
		_reference_freeze_offer = {}


func _reference_status_message(status: String) -> String:
	match status:
		"cancelled", "discarded": return FileReferences.FREEZE_CANCELLED
		"changed": return FileReferences.CHANGED_ERROR
		"quota": return FileReferences.QUOTA_ERROR
		"file": return FileReferences.FILE_ERROR
		"busy": return "Close applications writing to the selected file and select it again."
		"space": return "Not enough space to freeze the file. Your draft has been kept."
		"timeout": return "The file copy took too long. Your draft has been kept."
		"unavailable": return FileReferences.UNAVAILABLE_ERROR
	return "The private file copy could not be prepared. Your draft has been kept."


func _release_reference_records(records: Array) -> void:
	if not records.is_empty() and is_instance_valid(_reference_snapshots):
		_reference_snapshots.forget(records.map(func(record): return record.get("selection", "")))


func _reset_reference_preparation() -> void:
	_reference_epoch += 1
	_close_reference_freeze_picker()
	_cancel_reference_freeze()
	_reference_freeze_offer = {}
	_reference_copying = false
	if is_instance_valid(_reference_snapshots):
		_reference_snapshots.close()
	_reference_profile = ""
	if agent_controller is AgentController:
		agent_controller.file_reference_snapshots_lost()
	# Retain the user's labels and prompt, but leave no usable snapshot when
	# the permission that enabled Work selection or Freeze changes.
	for collection in [_draft_file_references, _submitted_draft.get("references", {}), _active_file_references]:
		for record in collection.values():
			record.erase("state")
			record.erase("selection")
			record.erase("freeze_error")


func _on_reference_broker_lost() -> void:
	if _reference_copying:
		_show_image_intake_error(FileReferences.UNAVAILABLE_ERROR)
	_reset_reference_preparation()
	_refresh_script_reference_tray()


func _reference_selection_expired(record: Dictionary, now: int) -> bool:
	return now - int(record.get("selected_at", now)) >= FileReferences.DRAFT_TTL_MS


func _take_expired_reference_records(records: Dictionary, now: int) -> Dictionary:
	var expired := {}
	for path in records.keys():
		var record: Dictionary = records[path]
		if _reference_selection_expired(record, now):
			expired[path] = record
			records.erase(path)
	return expired


func _expire_file_references() -> void:
	_reference_snapshots.check_alive()
	if not _reference_profile.is_empty() and _reference_profile != _current_reference_profile():
		_reset_reference_preparation()
		_refresh_script_reference_tray()
	var now := Time.get_ticks_msec()
	var expired_draft := _take_expired_reference_records(_draft_file_references, now)
	if not expired_draft.is_empty():
		var entries: Dictionary = _reference_freeze_offer.get("entries", {})
		# An expired review must be reopened. During a batch, retire only
		# the expired token; the broker cancels a copy of that token if active.
		if (not _reference_copying or entries.size() == 1) and expired_draft.keys().any(
				func(path): return entries.has(path) and entries[path]["selection"] == expired_draft[path].get("selection")):
			_cancel_reference_freeze()
		_release_reference_records(expired_draft.values())
	var submitted: Dictionary = _submitted_draft.get("references", {})
	for collection in [submitted, _active_file_references]:
		var expired := _take_expired_reference_records(collection, now).values()
		_release_reference_records(expired)
		for record in expired:
			agent_controller.file_reference_snapshots_lost(record["inventory_index"])
	if not expired_draft.is_empty():
		_refresh_script_reference_tray()
		_show_image_intake_error(FileReferences.DRAFT_EXPIRED)
	if _draft_file_references.is_empty() and _active_file_references.is_empty() and submitted.is_empty():
		_reference_expiry.stop()


func _remove_draft_image(index: int) -> void:
	if index >= 0 and index < _draft_images.size():
		_draft_images.remove_at(index)
		if index < _draft_image_sources.size():
			_draft_image_sources.remove_at(index)
	_refresh_attachment_tray()


func _refresh_attachment_tray() -> void:
	if _attachment_tray == null:
		return
	_attachment_tray.configure(_draft_images)
	call_deferred("_position_attachment_tray")
	_sync_send_availability()


func _position_attachment_tray() -> void:
	if _attachment_tray == null or not is_instance_valid(composer):
		return
	var thumbnail_width := UiMetrics.scaled(_draft_images.size() * 56 + maxi(0, _draft_images.size() - 1) * 8 + 8)
	_attachment_tray.size = Vector2(minf(composer.size.x, thumbnail_width), UiMetrics.scaled(64))
	var anchor := composer.global_position
	if task_list_panel != null and task_list_panel.visible:
		anchor.y = minf(anchor.y, task_list_panel.global_position.y)
	_attachment_tray.global_position = anchor - Vector2(0, UiMetrics.scaled(68))
	if _script_reference_tray != null and _script_reference_tray.visible:
		if not _draft_images.is_empty():
			anchor.y -= UiMetrics.scaled(68)
		_script_reference_tray.size = Vector2(composer.size.x, _script_reference_tray.height_for_width(composer.size.x))
		_script_reference_tray.global_position = anchor - Vector2(0, _script_reference_tray.size.y + UiMetrics.scaled(4))
	_update_view_latest_button()


func _show_image_preview(record: Dictionary) -> void:
	_preview_text.hide()
	_preview_texture.show()
	_preview_texture.texture = ImageAttachments.texture(record)
	Localization.clear(_image_preview, &"title")
	_image_preview.title = str(record.get("name", "Image"))
	_image_preview.popup_centered_ratio(0.7)


func _show_text_preview(record: Dictionary) -> void:
	_preview_texture.hide()
	_preview_text.show()
	var pdf := TextAttachments.is_pdf(record)
	var media := TextAttachments.is_media(record)
	var asset := TextAttachments.is_asset(record)
	if record.get("kind") == FileReferences.KIND:
		var path: String = record.get("draft_path", "")
		if not path.is_empty():
			_expire_file_references()
			if not _draft_file_references.has(path):
				return
			var draft: Dictionary = _draft_file_references[path]
			var reason := _reference_freeze_reason(path, draft, _current_reference_profile())
			if reason.is_empty() and draft.get("state") != "ready":
				_show_reference_freeze(path, draft)
				return
			var detail := FileReferences.READY_DETAILS if draft.get("state") == "ready" else FileReferences.DETAILS
			_preview_text.text = Localization.message(detail) % int(record["bytes"])
			_preview_text.text += "\n\n" + path
			if not reason.is_empty():
				_preview_text.text += "\n\n" + Localization.message(reason)
		else:
			_preview_text.text = Localization.message(FileReferences.EXPIRED_DETAILS) % int(record["bytes"])
	elif pdf:
		var info := Localization.message("PDF · %d bytes") % TextAttachments.byte_count(record)
		var detail := AttachmentManager.EXPIRED_ERROR
		if record.has("snapshot"):
			detail = "PDFs are inspected on demand after Send. The model can request page metadata, text or selected page images during this turn. Image-only pages need vision or a searchable PDF; local OCR is unavailable."
		_preview_text.text = info + "\n\n" + Localization.message(detail)
	elif media:
		var info := Localization.message("Media · %d bytes") % TextAttachments.byte_count(record)
		var detail := AttachmentManager.EXPIRED_ERROR
		if record.has("snapshot"):
			detail = "Media is inspected locally after Send. A compatible Agent can request duration, streams and audio levels. Selected video frames require confirmed vision. The original file is never uploaded."
			if record["name"].get_extension().to_lower() == "wav":
				detail = "A compatible Agent can inspect this WAV locally. With OpenAI’s audio model, Orca asks before sending an eligible WAV in full."
		_preview_text.text = info + "\n\n" + Localization.message(detail)
	elif asset:
		var info := Localization.message("Structured asset · %d bytes") % TextAttachments.byte_count(record)
		var detail := Localization.message(AttachmentManager.EXPIRED_ERROR)
		if record.has("snapshot"):
			detail = Localization.message("Structural preview. Dependencies are not opened and nothing is imported or extracted.") \
				+ "\n\n" + JSON.stringify(record["snapshot"].structure["summary"], "  ")
		_preview_text.text = info + "\n\n" + detail
	elif record.has("snapshot"):
		var source: String = record["snapshot"].text
		_preview_text.text = source.left(8192) + ("\n…" if source.length() > 8192 else "")
	elif record.has("lines"):
		_preview_text.text = Localization.message(AttachmentManager.EXPIRED_ERROR)
	else:
		_preview_text.text = record["content"]
	_preview_text.clear_undo_history()
	_preview_text.scroll_vertical = 0
	_preview_text.scroll_horizontal = 0
	Localization.clear(_image_preview, &"title")
	if record.has("snapshot") and not pdf and not media and not asset:
		Localization.bind(_image_preview, &"title", "%s · Start of file", [record["name"]])
	else:
		_image_preview.title = record["name"]
	_image_preview.popup_centered_ratio(0.7)


func _add_message_images(label: RichTextLabel, images: Array) -> void:
	if images.is_empty():
		return
	var tray := ImageAttachmentTray.new()
	_response_panel(label).get_child(0).add_child(tray)
	tray.configure(images, false)
	tray.preview_requested.connect(_show_image_preview)


func _add_message_script_references(label: RichTextLabel, references: Array) -> void:
	if references.is_empty():
		return
	var tray := ScriptReferenceTray.new()
	_response_panel(label).get_child(0).add_child(tray)
	tray.configure(references, false)
	tray.open_requested.connect(_open_script_reference)
	tray.preview_requested.connect(_show_text_preview)


func _sync_send_availability() -> void:
	if task_list_panel != null:
		task_list_panel.set_resume_allowed(not _request_active and _session_resumable and prompt_input.text.is_empty() and not _has_draft_attachments())
	_pause_support_reminder()
	send_button.disabled = not _request_active and (not _session_resumable or (prompt_input.text.strip_edges().is_empty() and not _has_draft_attachments()))
	_sync_image_button(_selected_image_capability())
	_sync_send_icon_tint(_request_active)


func _sync_composer_availability() -> void:
	mode_button.disabled = _request_active or not _session_resumable
	prompt_input.editable = _session_resumable
	_sync_send_availability()


func _sync_image_button(capability: String) -> void:
	var text_full := _draft_files.size() + _draft_script_paths.size() >= TextAttachments.MAX_FILES
	var references_full := _draft_file_references.size() >= FileReferences.MAX_FILES
	image_button.disabled = not _session_resumable or (text_full and references_full and (capability != "supported" or _draft_images.size() >= ImageAttachments.MAX_IMAGES))
	image_icon_view.self_modulate = Color(0.34, 0.36, 0.39, 0.55) if image_button.disabled else Color(0.8, 0.82, 0.85)
	image_button.mouse_default_cursor_shape = Control.CURSOR_ARROW if image_button.disabled else Control.CURSOR_POINTING_HAND
	if not _session_resumable:
		Localization.bind(image_button, &"tooltip_text", "This saved conversation is view-only.")
		return
	var parts := [["Attach UTF-8 text up to 1 MiB. Files over 64 KiB require attachment tools and share excerpts for one turn. Drag project files from Godot's FileSystem.\nGodot imports desktop files dropped here and can overwrite project files with the same name.", []]]
	parts.append(["PDFs up to 8 MiB use attachment tools for one turn. Selected pages can be rendered for vision-capable models.", []])
	parts.append(["Choose All Files in the picker to add unfamiliar formats as local references.", []])
	if text_full:
		parts.append([TextAttachments.COUNT_ERROR, []])
	if capability == "unsupported":
		parts.append(["This model does not support image input.", []])
	elif capability != "supported":
		parts.append(["Image support is unconfirmed. Configure it in Provider settings.", []])
	elif _draft_images.size() >= ImageAttachments.MAX_IMAGES:
		parts.append(["Four images attached. Remove an image to add another.", []])
	else:
		parts.append(["Choose up to four images for %s (PNG, JPEG or WebP), or paste a screenshot.", [Config.get_model()]])
	if capability != "supported" and agent_controller != null and ImageAttachments.has_images(agent_controller.message_history):
		parts.append(["Previous session images are preserved. Text follow-ups send placeholders and any earlier descriptions instead of image pixels.", []])
	for index in range(parts.size() - 1, 0, -1):
		parts.insert(index, ["\n", []])
	Localization.bind_parts(image_button, &"tooltip_text", parts)


func _sync_send_icon_tint(request_active: bool) -> void:
	send_icon_view.modulate = Color.WHITE if request_active or not send_button.disabled else Color(0.42, 0.45, 0.5, 0.65)


func _queue_prompt_height_sync() -> void:
	if prompt_input.has_meta("height_sync_queued"):
		return
	prompt_input.set_meta("height_sync_queued", true)
	call_deferred("_sync_prompt_height")


func _sync_prompt_height() -> void:
	prompt_input.remove_meta("height_sync_queued")
	var visual_lines := 0
	for line in range(prompt_input.get_line_count()):
		visual_lines += 1 + prompt_input.get_line_wrap_count(line)
	var input_style := prompt_input.get_theme_stylebox("normal")
	var line_height := maxf(prompt_input.get_line_height(), _body_font_size + UiMetrics.scaled(3))
	var style_height := input_style.get_minimum_size().y
	var content_height := visual_lines * line_height + style_height
	var minimum_height := PROMPT_MIN_LINES * line_height + style_height
	var line_maximum := PROMPT_MAX_LINES * line_height + style_height
	var dock_maximum := maxf(minimum_height, size.y * PROMPT_MAX_DOCK_RATIO)
	prompt_input.custom_minimum_size.y = clampf(ceilf(content_height), ceilf(minimum_height), ceilf(minf(line_maximum, dock_maximum)))


func _clear_prompt_input() -> void:
	prompt_input.text = ""
	_queue_prompt_height_sync()


func _on_prompt_gui_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.keycode == KEY_TAB:
		if event.shift_pressed or event.ctrl_pressed or event.alt_pressed or event.meta_pressed or not prompt_input.has_focus() or not prompt_input.is_visible_in_tree():
			return
		# Consume repeats and locked-state presses too, without inserting draft tabs.
		prompt_input.accept_event()
		if event.echo or _request_active or not _session_resumable or mode_button.disabled or agent_controller == null:
			return
		var next_mode := AgentController.AgentMode.PLAN if agent_controller.get_mode() == AgentController.AgentMode.BUILD else AgentController.AgentMode.BUILD
		_on_mode_selected(next_mode, true)
		return
	if event is InputEventKey and event.pressed and (event.keycode == KEY_ENTER or event.keycode == KEY_KP_ENTER):
		if event.shift_pressed or _request_active:
			return
		get_viewport().set_input_as_handled()
		_on_send_button_pressed()


func _on_resume_remaining_work() -> void:
	# A user click is an ordinary new submission in this session, never a replay
	# or a way to resume view-only history or reacquire edit permission.
	if _request_active or not _session_resumable or agent_controller == null or agent_controller.is_busy() or task_list_panel == null or not task_list_panel.has_unfinished_tasks():
		return
	if not prompt_input.text.is_empty() or _has_draft_attachments():
		return
	prompt_input.text = Localization.message("Continue the unfinished tasks in the current checklist. Re-inspect the current project state before acting. Recheck contradicted items and do not repeat actions that are still confirmed. Reassess blocked tasks and use the current mode and normal edit permissions.")
	_on_send_button_pressed()


func _on_send_button_pressed(audio_confirmation: Dictionary = {}, cleanup_id: String = "") -> void:
	if audio_confirmation.is_empty() and is_instance_valid(_native_audio_dialog) and _native_audio_dialog.visible:
		return
	if _request_active:
		if agent_controller != null:
			agent_controller.cancel_current_request()
		return
	if not _session_resumable:
		return
	if _reference_copying or (_reference_snapshots != null and _reference_snapshots.busy()):
		_show_image_intake_error(FileReferences.BUSY_ERROR)
		return
	if not _draft_file_references.is_empty():
		var reference_count := _draft_file_references.size()
		_expire_file_references()
		if _draft_file_references.size() != reference_count:
			return
	var text := prompt_input.text.strip_edges()
	if not cleanup_id.is_empty():
		var target: Dictionary = agent_controller.removal_cleanup(cleanup_id)
		if target.is_empty(): return
		text = Localization.message("Continue cleanup after removing the instance from %s. Recheck references and propose deletion of %s and %s only if both are unused. Leave other files alone.") % [
			JSON.stringify(target.level), JSON.stringify(target.scene), JSON.stringify(target.image)]
		if target.no_run: text += " " + Localization.message("Do not run the game.")
	if text.is_empty() and not _has_draft_attachments():
		return
	if not _draft_file_references.is_empty() and _current_reference_profile().is_empty():
		_show_image_intake_error(FileReferences.PROFILE_ERROR)
		return
	var setup: Dictionary = agent_controller.connection_setup()
	if setup.get("status") != "ready":
		_show_connection_setup(setup)
		return
	_dismiss_connection_setup(false)
	var choice: Dictionary = agent_controller.workspace_choice() if cleanup_id.is_empty() else {}
	if not choice.is_empty():
		_workspace_binding = choice
		Localization.bind(_workspace_hint, &"text", "Blender Asset Studio · Revision %d\nPreview and export include the whole workspace. Which asset do you want to work on?", [int(choice["revision"])])
		_workspace_picker.show()
		_workspace_popup.popup_centered_clamped(UiMetrics.scaled_vector(Vector2(400, 260)), 0.85)
		return
	_dismiss_workspace_picker()
	var prepared := _prepare_script_references()
	if not prepared.get("success", false):
		_show_image_intake_error(str(prepared.get("error", "Could not prepare script references.")))
		return
	var references: Array = prepared["references"]
	var file_reference_draft := _draft_file_references
	var file_paths := file_reference_draft.keys()
	var file_records := file_reference_draft.values()
	var file_receipts := FileReferences.receipts(file_records)
	var inventory: Array = []
	var frozen_revisions: Array = []
	for index in file_receipts.size():
		var record: Dictionary = file_records[index]
		# The original row index stays bound to each selection when its peers expire.
		record["inventory_index"] = index
		var state: String = record.get("state", "metadata_only")
		inventory.append(file_receipts[index].merged({"state": state}))
		frozen_revisions.append({
			"broker": _reference_snapshots, "revision": record["selection"],
			"expires_at": int(record["selected_at"]) + FileReferences.DRAFT_TTL_MS,
			"local_path": file_paths[index],
		} if state == "ready" and record.has("selection") else {})
	var attachment_error: String = agent_controller.submission_error(_draft_images, references, _draft_files, audio_confirmation, inventory)
	if attachment_error == NativeAudio.CONSENT_ERROR:
		var confirmation: Dictionary = agent_controller.native_audio_confirmation(_draft_images, _draft_files)
		if not confirmation.is_empty():
			_show_native_audio_confirmation(confirmation)
			return
	if attachment_error.is_empty():
		attachment_error = session_store.image_storage_error(_session, _draft_images)
	if not attachment_error.is_empty():
		if attachment_error == PdfWorker.MISSING_ERROR:
			_prepare_pdf_worker(true)
			if _pdf_helper != null and _pdf_helper.busy():
				attachment_error = "Preparing Orca’s verified PDF worker. Send again when it’s ready."
		_add_message("Attachments", attachment_error, Color.INDIAN_RED, "error")
		return
	if text.is_empty() and not file_receipts.is_empty():
		text = FileReferences.DEFAULT_PROMPT
	var images := _draft_images.duplicate(true)
	var image_sources := _draft_image_sources.duplicate(true)
	var files := _draft_files.duplicate(true)
	var script_paths := _draft_script_paths.duplicate()
	var event := _message_event("User", text, "user", "complete")
	if not images.is_empty():
		event["images"] = images
	if not references.is_empty():
		event["script_references"] = references
	if not files.is_empty():
		event["text_attachments"] = AttachmentManager.receipts(files)
	if not file_receipts.is_empty():
		event[FileReferences.FIELD] = file_receipts
	# Keep the draft and its event private until the controller admits the send.
	_submitted_draft = {"text": prompt_input.text, "images": images, "script_paths": script_paths,
		"files": files, "references": file_reference_draft, "image_sources": image_sources, "event": event}
	_clear_prompt_input()
	prompt_input.placeholder_text = "Describe what you want to build or fix..."
	_turn_had_tools = false
	_turn_had_mode_request = false
	_following_latest = true
	_set_request_active(true)
	_show_working_indicator("Thinking")
	_draft_images.clear()
	_draft_image_sources.clear()
	_draft_script_paths.clear()
	_draft_files.clear()
	_draft_file_references = {}
	_refresh_attachment_tray()
	_refresh_script_reference_tray()
	if not agent_controller.send_user_message(text, images, references, files, audio_confirmation, inventory, frozen_revisions, image_sources, cleanup_id):
		_restore_submitted_draft()
		_submitted_draft.clear()
		_set_request_active(false)
		_remove_transient_card()
		if not cleanup_id.is_empty():
			_add_message("Scene Change", Localization.message("Cleanup could not start. Check the cleanup card and the current connection before trying again."), Color(0.78, 0.64, 0.36), "status")
		else:
			_add_message("Attachments", "Submission was not accepted. Your draft has been kept.", Color.INDIAN_RED, "error")


func _on_turn_submission_admitted(turn_id: int) -> void:
	if turn_id != _active_turn_id or not _submitted_draft.has("event"):
		return
	var event: Dictionary = _submitted_draft["event"]
	_submitted_draft.erase("event")
	var images: Array = event.get("images", [])
	var references: Array = event.get("script_references", [])
	var receipts: Array = event.get("text_attachments", [])
	var file_receipts: Array = event.get(FileReferences.FIELD, [])
	_active_file_references = _submitted_draft.get("references", {})
	_submitted_draft.erase("references") # Admitted references never return to a later draft.
	if not _active_file_references.is_empty():
		_expire_file_references()
	if images.is_empty() and references.is_empty() and receipts.is_empty() and file_receipts.is_empty():
		_submitted_draft.clear() # Only attachment drafts are recovered after admission.
	var text: String = event["text"]
	var user_label := _add_message("User", text, Color.LIGHT_SKY_BLUE, "user", event)
	_add_message_images(user_label, images)
	_add_message_script_references(user_label, references + receipts + file_receipts)
	if is_instance_valid(_transient_card):
		chat_feed.move_child(_response_panel(user_label), _transient_card.get_index())
	_ensure_session()
	var summary := text
	if summary.is_empty() and not references.is_empty():
		summary = references[0]["filepath"].get_file()
	if summary.is_empty() and not receipts.is_empty():
		summary = receipts[0]["name"].get_file()
	if summary.is_empty() and not file_receipts.is_empty():
		summary = file_receipts[0]["name"]
	if str(_session.get("last_prompt", "")).is_empty():
		_session["title"] = _session_title(summary)
	_session["last_prompt"] = summary.left(240)
	_session["mode"] = agent_controller.get_mode()
	_session["provider"] = Config.get_provider()
	_session["model"] = Config.get_model()
	_session["clean"] = false
	_session["resumable"] = not _session_resume_tainted
	_append_session_event(event)
	_sync_metrics_visibility()
	_save_current_session()


func _show_native_audio_confirmation(confirmation: Dictionary) -> void:
	if not is_instance_valid(_native_audio_dialog):
		_native_audio_dialog = preload("res://addons/orca/scripts/bounded_confirmation.gd").new()
		add_child(_native_audio_dialog)
		Localization.bind(_native_audio_dialog, &"title", "Send full WAV to OpenAI?")
		Localization.bind(_native_audio_dialog.get_ok_button(), &"text", "Send full WAV")
		_native_audio_dialog.confirmed.connect(_confirm_native_audio)
		_native_audio_dialog.canceled.connect(_clear_native_audio_confirmation)
	_native_audio_confirmation = {"route": confirmation, "session": _session.get("id")}
	var route: Dictionary = confirmation["route"]
	_native_audio_dialog.popup_message(
		"Local inspection is unavailable for this selection. Send the entire WAV “%s” (%d ms) to OpenAI at %s using %s? Orca requests a text reply with no tools. The recording is not saved in Orca History. Cancel to keep the draft.",
		[route["name"], route["duration_ms"], NativeAudio.BASE_URL, NativeAudio.MODEL])


func _confirm_native_audio() -> void:
	var pending := _native_audio_confirmation
	_clear_native_audio_confirmation(false)
	if not pending.is_empty() and pending["session"] == _session.get("id") and not _request_active:
		_on_send_button_pressed(pending["route"])
	if is_instance_valid(agent_controller): agent_controller.cancel_native_audio_confirmation()


func _clear_native_audio_confirmation(retire_offer: bool = true) -> void:
	_native_audio_confirmation = {}
	if retire_offer and agent_controller is AgentController: agent_controller.cancel_native_audio_confirmation()
	if is_instance_valid(_native_audio_dialog):
		_native_audio_dialog.hide()


func _setup_workspace_picker() -> void:
	# A separate scrollable surface keeps the chat/composer geometry fixed,
	# including at large editor scales and when the empty state is translated.
	_workspace_popup = PopupPanel.new()
	_workspace_popup.title = "Blender Asset Studio"
	add_child(_workspace_popup)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_workspace_popup.add_child(scroll)
	_workspace_picker = VBoxContainer.new()
	_workspace_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_workspace_picker.add_theme_constant_override("separation", UiMetrics.scaled_int(8))
	_workspace_picker.hide()
	scroll.add_child(_workspace_picker)
	_workspace_hint = Label.new()
	_workspace_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_workspace_picker.add_child(_workspace_hint)
	for item in [["continue", "Continue this workspace"], ["new", "Start a separate asset…"], ["omit", "Chat without Asset Studio"]]:
		var button := Button.new()
		button.text = item[1]
		button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		button.pressed.connect(_choose_workspace.bind(item[0]))
		_workspace_picker.add_child(button)
	_workspace_popup.popup_hide.connect(_dismiss_workspace_picker)
	main_content.visibility_changed.connect(_dismiss_workspace_picker)


func _dismiss_workspace_picker() -> void:
	_workspace_binding = {}
	if _workspace_popup != null and _workspace_popup.visible: _workspace_popup.hide()
	if _workspace_picker != null: _workspace_picker.hide()


func _choose_workspace(action: String) -> void:
	var choice := _workspace_binding
	_dismiss_workspace_picker()
	if choice.is_empty() or choice != agent_controller.workspace_choice() or not _session_resumable or not main_content.is_visible_in_tree(): return
	if action == "new":
		_open_settings(false)
		settings_view._show_section("extensions")
		if choice == agent_controller.workspace_choice(): settings_view.extensions_view.blender_panel._request("new")
	elif action in ["continue", "omit"] and agent_controller.select_workspace(choice, action == "continue"):
		_on_send_button_pressed()


func _on_turn_request_state_changed(turn_id: int, active: bool) -> void:
	if active:
		_dismiss_workspace_picker()
		if turn_id <= _active_turn_id:
			return
		_active_turn_id = turn_id
		_response_attribution.clear()
		_support_reminder.record_use(int(Time.get_unix_time_from_system()))
	elif turn_id != _active_turn_id:
		return
	_set_request_active(active)
	if not _has_session_content:
		_sync_metrics_visibility()
	if not active and agent_controller != null:
		for card in _turn_isolated_cards:
			if is_instance_valid(card): card.retire()
		_turn_isolated_cards.clear()
		_release_reference_records(_active_file_references.values())
		_active_file_references = {}
		_cancel_live_auto_apply_confirmation()
		if _live_auto_dialog != null: _live_auto_dialog.hide()
		agent_controller.queue_editor_scene_refresh()


func _on_turn_message_received(turn_id: int, role: String, content: String, attribution: Dictionary = {}) -> void:
	if turn_id != _active_turn_id:
		return
	_on_agent_message_received(role, content, attribution)
	if _active_turn_id == turn_id:
		_active_turn_id = 0
		_response_attribution.clear()


func _on_turn_error_occurred(turn_id: int, message: String) -> void:
	if turn_id != _active_turn_id:
		return
	_on_agent_error_occurred(message)
	if _active_turn_id == turn_id:
		_active_turn_id = 0
		_response_attribution.clear()


func _on_turn_request_cancelled(turn_id: int, recovery: AgentController.CancellationRecovery) -> void:
	if turn_id != _active_turn_id:
		return
	_on_agent_request_cancelled(recovery)
	if _active_turn_id == turn_id:
		_active_turn_id = 0
		_response_attribution.clear()


func _on_turn_message_stream_started(turn_id: int) -> void:
	if turn_id == _active_turn_id:
		_on_message_stream_started()


func _on_turn_message_stream_delta(turn_id: int, content: String) -> void:
	if turn_id == _active_turn_id:
		_on_message_stream_delta(content)


func _on_turn_tool_execution_started(turn_id: int, call_id: String, tool_name: String, arguments: Dictionary) -> void:
	if turn_id == _active_turn_id:
		_on_tool_execution_started(call_id, tool_name, arguments)
		if tool_name == FileReferences.TOOL and not _active_file_references.is_empty():
			# A list request can arrive after the deadline but before the next timer tick.
			_expire_file_references()


func _on_turn_tool_execution_completed(turn_id: int, call_id: String, tool_name: String, execution: Dictionary, duration_ms: int) -> void:
	if turn_id == _active_turn_id:
		_on_tool_execution_completed(call_id, tool_name, execution, duration_ms)


func _on_turn_edit_proposed(turn_id: int, proposal: Dictionary) -> void:
	if turn_id == _active_turn_id:
		_on_edit_proposed(proposal, turn_id)


func _on_turn_workflow_state_changed(turn_id: int, state: String, details: Dictionary) -> void:
	if turn_id == _active_turn_id:
		_on_workflow_state_changed(state, details)


func _on_startup_check_updated(turn_id: int, check: Dictionary) -> void:
	if turn_id != _active_turn_id: return
	if check.get("assessment_pending") == true: _finish_stream_before_activity()
	if not _startup_cards.has(turn_id) or not is_instance_valid(_startup_cards[turn_id]):
		_finish_stream_before_activity()
		_close_active_tool_group()
		var card := StartupCheckCard.new()
		card.set_meta("startup_event_id", Crypto.new().generate_random_bytes(16).hex_encode())
		chat_feed.add_child(card)
		_startup_cards[turn_id] = card
	_startup_cards[turn_id].configure(check)
	if check.get("status") == "running": chat_feed.move_child(_startup_cards[turn_id], chat_feed.get_child_count() - 1)
	var id: String = _startup_cards[turn_id].get_meta("startup_event_id")
	var receipt := {}
	for event in _session.get("events", []):
		if event is Dictionary and event.get("type") == "startup_check" and event.get("id") == id and event.get("turn_id") == turn_id:
			receipt = event
			break
	if receipt.is_empty():
		# Fitting can remove the original event. Record the current verdict,
		# without updating whichever other event now occupies its old index.
		receipt = {"type": "startup_check", "id": id, "turn_id": turn_id, "timestamp": Time.get_unix_time_from_system()}
		_append_session_event(receipt)
	for field in ["status", "reason", "reason_code", "scene_path", "changed_file_count", "scope"]:
		receipt[field] = check.get(field, "")
	_save_current_session()
	_scroll_to_bottom()


func _on_turn_work_mode_requested(turn_id: int, request: Dictionary) -> void:
	if turn_id == _active_turn_id:
		_on_work_mode_requested(request, turn_id)


func _on_tool_execution_started(call_id: String, tool_name: String, arguments: Dictionary) -> void:
	_finish_stream_before_activity()
	_remove_transient_card()
	if tool_name == AgentController.WORK_MODE_REQUEST_TOOL:
		_turn_had_mode_request = true
		_close_active_tool_group()
		return
	_turn_had_tools = true
	if tool_name == "update_tasks":
		_close_active_tool_group()
		_task_tool_arguments[call_id] = arguments.duplicate(true)
		return
	var card
	if GROUPABLE_TOOL_NAMES.has(tool_name):
		card = _add_grouped_tool_card(call_id, tool_name, arguments)
		_tool_groups_by_call_id[call_id] = _active_tool_group
	else:
		_close_active_tool_group()
		card = ToolActivityCard.new()
		chat_feed.add_child(card)
		card.configure(tool_name, arguments)
		card.open_requested.connect(_on_open_file_requested)
		card.help_requested.connect(_on_help_requested)
	_tool_cards[call_id] = card
	var event := {
		"type": "tool",
		"timestamp": Time.get_unix_time_from_system(),
		"id": call_id,
		"name": tool_name,
		"arguments": _safe_tool_arguments(arguments, tool_name),
		"outcome": "running",
		"summary": "Running",
		"duration_ms": 0
	}
	_tool_event_indices[call_id] = _session.get("events", []).size()
	_append_session_event(event)
	_scroll_to_bottom()


func _on_tool_execution_completed(call_id: String, tool_name: String, execution: Dictionary, duration_ms: int) -> void:
	if tool_name == AgentController.WORK_MODE_REQUEST_TOOL:
		if _tool_cards.has(call_id) and is_instance_valid(_tool_cards[call_id]):
			_tool_cards[call_id].complete(execution, duration_ms)
		var summary := "Switched to Work mode" if execution.get("success", false) and str(execution.get("content", "")).contains("approved Work mode") else "Stayed in Plan mode" if execution.get("success", false) else "Mode switch cancelled" if str(execution.get("outcome", "")) == "cancelled" else "Mode switch failed"
		_append_session_event({"type": "tool", "timestamp": Time.get_unix_time_from_system(), "id": call_id, "name": tool_name, "arguments": {}, "outcome": str(execution.get("outcome", "failed")), "summary": summary, "duration_ms": duration_ms})
		_save_current_session()
		_scroll_to_bottom()
		return
	if tool_name == "update_tasks":
		var arguments: Dictionary = _task_tool_arguments.get(call_id, {})
		_task_tool_arguments.erase(call_id)
		if not execution.get("success", false):
			var card = ToolActivityCard.new()
			chat_feed.add_child(card)
			card.configure(tool_name, arguments)
			card.complete(execution, duration_ms)
			var events: Array = _session.get("events", [])
			_tool_event_indices[call_id] = events.size()
			_append_session_event({
				"type": "tool",
				"timestamp": Time.get_unix_time_from_system(),
				"id": call_id,
				"name": tool_name,
				"arguments": {},
				"outcome": str(execution.get("outcome", "failed")),
				"summary": str(execution.get("content", "Task checklist update failed.")),
				"duration_ms": duration_ms
			})
		_save_current_session()
		_scroll_to_bottom()
		return
	if _tool_groups_by_call_id.has(call_id) and is_instance_valid(_tool_groups_by_call_id[call_id]):
		_tool_groups_by_call_id[call_id].complete_tool(call_id, execution, duration_ms)
		_tool_groups_by_call_id.erase(call_id)
	elif _tool_cards.has(call_id) and is_instance_valid(_tool_cards[call_id]):
		var card = _tool_cards[call_id]
		card.complete(execution, duration_ms)
		if tool_name == "propose_file_operation" and execution.get("outcome") == "blocked" and agent_controller is AgentController:
			var cleanup_id := str(execution.get("data", {}).get("cleanup_id", ""))
			if not cleanup_id.is_empty():
				var previous = _cleanup_activity_cards.get(cleanup_id)
				if is_instance_valid(previous): previous.set_file_cleanup({}, false)
				_cleanup_activity_cards[cleanup_id] = card
				card.cleanup_requested.connect(_on_file_cleanup_requested.bind(cleanup_id))
				_sync_cleanup_activity(cleanup_id)
	_update_tool_event(call_id, execution, duration_ms)
	if not execution.get("more_reads", false):
		_save_current_session()
	_scroll_to_bottom()


func _on_work_mode_requested(request: Dictionary, origin_turn_id: int) -> void:
	_close_active_tool_group()
	var activity_id := str(request.get("activity_id", request.get("call_id", "")))
	if activity_id.is_empty() or str(request.get("call_id", "")).is_empty():
		return
	var card := ModeSwitchCard.new()
	chat_feed.add_child(card)
	card.configure(request, origin_turn_id)
	card.decision_requested.connect(_on_work_mode_decision_requested)
	_tool_cards[activity_id] = card
	_scroll_to_bottom()


func _on_work_mode_decision_requested(call_id: String, origin_turn_id: int, approved: bool) -> void:
	agent_controller.resolve_work_mode_request(call_id, origin_turn_id, approved)


func _on_command_review_requested(turn_id: int, review: Dictionary) -> void:
	if turn_id != _active_turn_id: return
	var call_id: String = review["call_id"]
	if _tool_cards.has(call_id) and is_instance_valid(_tool_cards[call_id]):
		_tool_cards[call_id].queue_free()
	var card := ConfiguredCommandCard.new()
	chat_feed.add_child(card)
	card.configure(review, turn_id)
	card.decision_requested.connect(agent_controller.resolve_configured_command)
	card.stop_requested.connect(agent_controller.cancel_configured_command)
	_tool_cards[call_id] = card
	_scroll_to_bottom()


func _on_isolated_job_review_requested(turn_id: int, review: Dictionary, kind: String = "run") -> void:
	if turn_id != _active_turn_id or is_queued_for_deletion() or not _session_resumable:
		agent_controller.resolve_isolated_job_review(review["approval_id"], turn_id, false)
		return
	var id: String = review["activity_id"]
	if is_instance_valid(_tool_cards.get(id)):
		_tool_cards[id].queue_free()
	var card := IsolatedJobReviewCard.new()
	chat_feed.add_child(card)
	match kind:
		"share": card.configure_share(review, turn_id)
		"resource": card.configure_resource(review, turn_id)
		_: card.configure(review, turn_id)
	card.run_decision_requested.connect(agent_controller.resolve_isolated_job_review)
	_tool_cards[id] = card
	_turn_isolated_cards.append(card)
	_scroll_to_bottom()


func _on_isolated_job_progress(turn_id: int, id: String, stage: int) -> void:
	if turn_id == _active_turn_id and _tool_cards.get(id) is IsolatedJobReviewCard:
		_tool_cards[id].show_progress(stage)


func _on_mcp_read_requested(turn_id: int, request: Dictionary) -> void:
	if turn_id != _active_turn_id:
		return
	var call_id: String = request["call_id"]
	if _tool_cards.has(call_id) and is_instance_valid(_tool_cards[call_id]):
		_tool_cards[call_id].queue_free()
	var card = preload("res://addons/orca/scripts/blender_change_card.gd").new() if request.get("workspace_operation", false) or request.get("live_operation", false) else preload("res://addons/orca/scripts/mcp_read_card.gd").new()
	chat_feed.add_child(card)
	card.configure(request, turn_id)
	card.decision_requested.connect(agent_controller.resolve_mcp_read)
	if card.has_signal("preview_attachment_requested"):
		card.preview_attachment_requested.connect(_attach_blender_preview)
		card.auto_apply_requested.connect(_on_blender_auto_apply_requested.bind(call_id, turn_id))
	_tool_cards[call_id] = card
	_scroll_to_bottom()


func _attach_blender_preview(image: Dictionary) -> void:
	if agent_controller.is_busy() or ImageCapability.resolve(agent_controller._capture_provider_config()) != "supported" or not ImageAttachments.valid_record(image) or _draft_images.size() >= ImageAttachments.MAX_IMAGES: return
	_draft_images.append(ImageAttachments.sanitize_record(image))
	_refresh_attachment_tray()


func _on_tasks_changed(tasks: Array) -> void:
	_ensure_session()
	_session["tasks"] = tasks.duplicate(true)
	if task_list_panel != null:
		task_list_panel.set_tasks(tasks)
	_save_current_session()


func _on_workflow_state_changed(state: String, details: Dictionary) -> void:
	if state in ["thinking", "finalizing"]:
		_response_attribution = ResponseAttribution.sanitize(details.get("attribution", {}))
	match state:
		"thinking":
			_show_working_indicator("Preparing response" if bool(details.get("follow_up", false)) else "Thinking")
		"finalizing":
			_show_working_indicator("Finalizing safely")
			_working_status_label.tooltip_text = str(details.get("explanation", ""))
		"observing":
			_show_working_indicator("Observing game")
		"checking_completion":
			# The model's first ending was provisional. Retire the streamed
			# card so it is not mistaken for the eventual Work result.
			if is_instance_valid(_stream_label):
				var provisional := _response_panel(_stream_label)
				if is_instance_valid(provisional): provisional.queue_free()
			_stream_label = null
			_stream_content = ""
		"assessment_ready":
			if agent_controller.is_busy():
				_show_working_indicator("Assessing results")
			else:
				_remove_transient_card()
		_:
			_remove_transient_card()


func _on_edit_proposed(proposal: Dictionary, origin_turn_id: int = -1) -> void:
	_close_active_tool_group()
	var change_id: String = proposal.get("id", "")
	if origin_turn_id >= 0:
		_change_origin_turns[change_id] = origin_turn_id
	if _change_cards.has(change_id) and is_instance_valid(_change_cards[change_id]):
		_change_cards[change_id].configure(proposal)
		_update_staged_change_event(proposal)
		_sync_edit_permission_ui()
		_save_current_session()
		_scroll_to_bottom()
		return
	if _tool_cards.has(change_id) and is_instance_valid(_tool_cards[change_id]):
		_tool_cards[change_id].queue_free()
		_tool_cards.erase(change_id)
	var card
	match str(proposal.get("kind", "file_patch")):
		"input_map":
			card = InputMapChangeCard.new()
		"main_scene":
			card = MainSceneChangeCard.new()
		"project_settings":
			card = ProjectSettingsChangeCard.new()
		"scene":
			card = SceneChangeCard.new()
		"local_asset":
			card = LocalAssetImportCard.new()
		"external_text":
			card = ExternalTextSaveCard.new()
		"project_files":
			card = ProjectFileCard.new()
		_:
			card = ChangeCard.new()
	chat_feed.add_child(card)
	card.configure(proposal)
	card.action_requested.connect(_on_change_action_requested.bind(origin_turn_id))
	if card.has_signal("open_requested"):
		card.open_requested.connect(_on_open_file_requested)
	_change_cards[change_id] = card
	var diff: Dictionary = proposal.get("diff", {})
	var validation: Dictionary = proposal.get("validation", {})
	_append_session_event({
		"type": "change",
		"timestamp": Time.get_unix_time_from_system(),
		"id": change_id,
		"filepath": str(proposal.get("filepath", "")),
		"kind": str(proposal.get("kind", "file_patch")),
		"summary": _proposal_summary(proposal),
		"status": "pending",
		"additions": int(diff.get("additions", 0)),
		"deletions": int(diff.get("deletions", 0)),
		"validation_message": str(validation.get("message", "")),
		"existed": bool(proposal.get("existed", false))
	})
	if proposal.has("_checkpoint_id"):
		_session["events"].back()["checkpoint_id"] = proposal["_checkpoint_id"]
	_recount_changed_files()
	_save_current_session()
	_sync_edit_permission_ui()
	_scroll_to_bottom()


func _proposal_summary(proposal: Dictionary) -> String:
	if proposal.get("kind") == "project_files": return str(proposal.summary).left(512)
	if proposal.get("kind") == "external_text": return "Save outside project"
	if proposal.get("kind") == "local_asset":
		return ("Import local asset: " + str(proposal.get("filepath", ""))).left(512)
	if proposal.get("kind", "file_patch") == "scene":
		var root: Dictionary = proposal.get("scene_summary", {})
		var target := str(proposal.get("filepath", ""))
		match str(root.get("operation", "create_scene")):
			"add_sprite_2d":
				return ("Add Sprite2D: %s at %s - %s" % [target, str(root.get("node_path", "")), str(root.get("texture_path", ""))]).left(512)
			"assign_sprite_texture":
				return ("Assign Sprite2D texture: %s at %s - %s" % [target, str(root.get("node_path", "")), str(root.get("texture_path", ""))]).left(512)
			"attach_script", "detach_script":
				var verb := "Attach" if str(root.get("operation", "")) == "attach_script" else "Detach"
				var script_path := str(root.get("script_path", ""))
				if script_path.is_empty():
					script_path = str(root.get("after_script", "")) if not str(root.get("after_script", "")).is_empty() else str(root.get("before_script", ""))
				return ("%s script: %s - %s at %s" % [verb, target, script_path, str(root.get("node_path", ""))]).left(512)
			"add_node":
				var added: Dictionary = root.get("added_node", {})
				return ("Add node: %s - %s \"%s\" at %s" % [target, str(added.get("type", "")), str(added.get("name", "")), str(added.get("parent_path", ""))]).left(512)
			"set_property":
				return ("Set property: %s - %s.%s" % [target, str(root.get("node_path", "")), str(root.get("property_name", ""))]).left(512)
			"rename_node":
				return ("Rename node: %s - %s to %s" % [target, str(root.get("old_path", "")), str(root.get("new_name", ""))]).left(512)
			"remove_scene_instances":
				return ("Remove linked instances: %s - %s" % [target, ", ".join(root.get("paths", []))]).left(512)
			"remove_node":
				return ("Remove node: %s - %s" % [target, str(root.get("removed_node", {}).get("path", ""))]).left(512)
			"reparent_node":
				return ("Reparent node: %s - %s to %s" % [target, str(root.get("old_path", "")), str(root.get("new_parent_path", ""))]).left(512)
			"instantiate_child_scene":
				return ("Instantiate scene: %s - %s at %s" % [target, str(root.get("instance", {}).get("scene_path", "")), str(root.get("instance", {}).get("parent_path", ""))]).left(512)
			"connect_signal", "disconnect_signal":
				var connection: Dictionary = root.get("connection", {})
				var flag_suffix := ""
				if (int(connection.get("flags", 0)) & Object.CONNECT_DEFERRED) != 0:
					flag_suffix += " deferred"
				if (int(connection.get("flags", 0)) & Object.CONNECT_ONE_SHOT) != 0:
					flag_suffix += " one-shot"
				return ("%s signal: %s - %s.%s to %s.%s%s" % ["Connect" if str(root.get("operation")) == "connect_signal" else "Disconnect", target, str(connection.get("source", "")), str(connection.get("signal", "")), str(connection.get("target", "")), str(connection.get("method", "")), flag_suffix]).left(512)
		return ("Create scene: %s - %s \"%s\"" % [target, str(root.get("root_type", "")), str(root.get("root_name", ""))]).left(512)
	if proposal.get("kind", "file_patch") == "main_scene":
		return ("Main scene: " + str(proposal.get("new_scene_path", ""))).left(512)
	if proposal.get("kind", "file_patch") == "project_settings":
		var labels := PackedStringArray()
		for item in proposal.get("review", []):
			labels.append(str(item.get("label", item.get("setting_path", ""))))
		return ("Project settings: " + ", ".join(labels)).left(512)
	if proposal.get("kind", "file_patch") != "input_map":
		return "File patch"
	var names: Array = proposal.get("action_names", [])
	var shown := PackedStringArray()
	for index in range(mini(names.size(), 8)):
		shown.append(str(names[index]))
	var summary := "Input Map: " + ", ".join(shown)
	if names.size() > shown.size():
		summary += " and %d more" % (names.size() - shown.size())
	return summary.left(512)


func _on_edit_resolved(change_id: String, status: String, message: String) -> void:
	if _asset_import_picker != null and change_id == _asset_picker_change_id:
		_close_asset_picker(_asset_import_picker)
	if _external_text_picker != null and change_id == _external_text_picker_change_id:
		_close_external_text_picker(_external_text_picker)
	if _change_cards.has(change_id) and is_instance_valid(_change_cards[change_id]):
		var card = _change_cards[change_id]
		if card is LocalAssetImportCard:
			var copied_paths: Array = agent_controller._proposals.get(change_id, {}).get("changed_file_paths", []) if agent_controller is AgentController else []
			card.set_status(status, message, copied_paths)
		else:
			card.set_status(status, message)
		_sync_change_card_actions(card)
	_update_change_event(change_id, status, message)
	_change_origin_turns.erase(change_id)
	_recount_changed_files()
	_save_current_session()
	_sync_edit_permission_ui()
	if status not in ["applied_editor", "saved_editor", "saved_closed", "save_observed_editor", "undone_editor", "editor_changed"]:
		_scroll_to_bottom()


func _on_change_action_requested(change_id: String, action: String, origin_turn_id: int = -1) -> void:
	match action:
		"apply", "reject":
			if origin_turn_id == 0:
				agent_controller.resolve_texture_refresh(change_id, action == "apply")
			else:
				agent_controller.resolve_edit(change_id, origin_turn_id, action == "apply")
		"review_texture_refresh":
			var error: String = agent_controller.review_texture_refresh(change_id)
			if not error.is_empty():
				_add_message("Scene Change", error, Color(0.78, 0.64, 0.36), "status")
				_scroll_to_bottom()
		"continue_cleanup":
			_continue_cleanup(change_id)
		"revert":
			agent_controller.revert_edit(change_id)
		"choose_asset":
			_choose_asset_source(change_id, origin_turn_id)
		"choose_text_destination":
			_choose_external_text_destination(change_id, origin_turn_id)
		"inspect_recovery":
			agent_controller.inspect_script_change(change_id)
		"auto_apply":
			if change_id == agent_controller._pending_change_id and origin_turn_id == agent_controller._active_turn_id and agent_controller.can_authorize_pending_project_edits(): _show_edit_permission_confirmation(false, false)


func _on_texture_import_stale_changed(change_id: String, stale: bool) -> void:
	var card = _change_cards.get(change_id)
	if is_instance_valid(card) and card is SceneChangeCard:
		card.set_texture_import_stale(stale)
		_sync_change_card_actions(card)


func _on_linked_removal_refreshed(change_id: String) -> void:
	_sync_change_card_actions(_change_cards.get(change_id))
	_sync_cleanup_activity(change_id)


func _sync_cleanup_activity(change_id: String, check_revisions := false) -> void:
	var card = _cleanup_activity_cards.get(change_id)
	if not is_instance_valid(card): return
	var target: Dictionary = agent_controller.removal_cleanup(change_id, true, check_revisions)
	var idle_work: bool = _session_resumable and not _request_active and agent_controller.get_mode() == AgentController.AgentMode.BUILD
	card.set_file_cleanup(target, idle_work)
	if target.is_empty(): _cleanup_activity_cards.erase(change_id)


func _on_file_cleanup_requested(recheck_only: bool, change_id: String) -> void:
	if recheck_only:
		_sync_cleanup_activity(change_id, true)
	else:
		_continue_cleanup(change_id)


func _sync_change_card_actions(card) -> void:
	if not is_instance_valid(card) or not card.has_method("set_revert_available"): return
	var idle_work: bool = not _request_active and agent_controller != null and agent_controller.get_mode() == AgentController.AgentMode.BUILD
	card.set_revert_available(idle_work)
	if card is SceneChangeCard:
		card.set_texture_refresh_available(idle_work and _session_resumable)
		if card._proposal.get("editor_validation") == "instance_removal" and agent_controller is AgentController:
			card.set_cleanup_available(agent_controller.removal_cleanup(card._proposal.id), idle_work and _session_resumable)
			card.set_startup_status(agent_controller.removal_startup_status(card._proposal.id))


func _continue_cleanup(change_id: String) -> void:
	if _request_active or not _session_resumable or not agent_controller is AgentController \
			or agent_controller.get_mode() != AgentController.AgentMode.BUILD or agent_controller.is_busy():
		return
	var target: Dictionary = agent_controller.removal_cleanup(change_id, true, true)
	if target.is_empty() or not target.blocker.is_empty():
		_sync_cleanup_activity(change_id, true)
		var card = _change_cards.get(change_id)
		if is_instance_valid(card) and card is SceneChangeCard: card.set_cleanup_available(target, true)
		return
	if not prompt_input.text.is_empty() or _has_draft_attachments():
		_add_message("Scene Change", Localization.message("Finish or clear the current draft before continuing cleanup."), Color(0.78, 0.64, 0.36), "status")
		return
	# Keep the generated message out of the draft: retries must come through
	# this exact card again so they retain the restricted scope.
	_on_send_button_pressed({}, change_id)


func _choose_asset_source(change_id: String, turn_id: int) -> void:
	if _asset_import_picker != null or not agent_controller.can_choose_asset_source(change_id, turn_id):
		return
	var picker := FileDialog.new()
	Localization.bind(picker, &"title", "Choose a local asset to import")
	picker.access = FileDialog.ACCESS_FILESYSTEM
	picker.file_mode = FileDialog.FILE_MODE_OPEN_FILES if agent_controller.asset_picker_allows_multiple(change_id, turn_id) else FileDialog.FILE_MODE_OPEN_FILE
	picker.use_native_dialog = true
	picker.add_filter(LocalAssetImport.PICKER_FILTER, Localization.message("Supported assets"))
	picker.file_selected.connect(_on_asset_source_selected.bind(change_id, turn_id, picker))
	picker.files_selected.connect(_on_asset_sources_selected.bind(change_id, turn_id, picker))
	picker.canceled.connect(_close_asset_picker.bind(picker))
	_asset_import_picker = picker
	_asset_picker_change_id = change_id
	add_child(picker)
	picker.popup_centered_ratio(0.65)


func _close_asset_picker(picker: FileDialog) -> void:
	if picker != _asset_import_picker:
		return
	_asset_import_picker = null
	_asset_picker_change_id = ""
	picker.hide()
	picker.queue_free()


func _on_asset_source_selected(path: String, change_id: String, turn_id: int, picker: FileDialog) -> void:
	_on_asset_sources_selected(PackedStringArray([path]), change_id, turn_id, picker)


func _on_asset_sources_selected(paths: PackedStringArray, change_id: String, turn_id: int, picker: FileDialog) -> void:
	if picker != _asset_import_picker or change_id != _asset_picker_change_id:
		return
	_close_asset_picker(picker)
	if not agent_controller.can_choose_asset_source(change_id, turn_id):
		return
	# A folder review needs an explicit Import once the filenames are known,
	# even when the user picked a single file.
	var exact_destination: bool = not agent_controller.asset_picker_allows_multiple(change_id, turn_id)
	var error: String = agent_controller.select_asset_sources(change_id, turn_id, paths)
	var card = _change_cards.get(change_id)
	if not is_instance_valid(card):
		return
	if not error.is_empty():
		card.show_detail(error)
		return
	if exact_destination and paths.size() == 1:
		card.begin_import()
		agent_controller.resolve_edit(change_id, turn_id, true)


func _choose_external_text_destination(change_id: String, turn_id: int) -> void:
	if _external_text_picker != null or not agent_controller.can_choose_external_destination(change_id, turn_id): return
	var picker := FileDialog.new()
	Localization.bind(picker, &"title", "Choose where to save this text")
	picker.access = FileDialog.ACCESS_FILESYSTEM
	picker.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	picker.use_native_dialog = true
	picker.show_hidden_files = true
	var desktop := OS.get_system_dir(OS.SYSTEM_DIR_DESKTOP)
	if not desktop.is_empty(): picker.current_dir = desktop
	picker.current_file = "handover.md"
	picker.file_selected.connect(_on_external_text_destination.bind(change_id, turn_id, picker))
	picker.canceled.connect(_close_external_text_picker.bind(picker))
	_external_text_picker = picker
	_external_text_picker_change_id = change_id
	add_child(picker)
	picker.popup_centered_ratio(0.65)


func _close_external_text_picker(picker: FileDialog) -> void:
	if picker != _external_text_picker: return
	_external_text_picker = null
	_external_text_picker_change_id = ""
	picker.hide()
	picker.queue_free()


func _on_external_text_destination(path: String, change_id: String, turn_id: int, picker: FileDialog) -> void:
	if picker != _external_text_picker or change_id != _external_text_picker_change_id: return
	_close_external_text_picker(picker)
	var error: String = agent_controller.select_external_destination(change_id, turn_id, path)
	var card = _change_cards.get(change_id)
	if not error.is_empty() and is_instance_valid(card): card.show_detail(error)


func _on_open_file_requested(filepath: String, line: int, column: int) -> void:
	if not EditorContext.open_file(filepath, line, column):
		_add_message("System Error", "Could not open " + filepath, Color.INDIAN_RED, "error")


func _on_help_requested(topic: String) -> void:
	if not ToolActivityCard.is_safe_help_topic(topic) or not Engine.is_editor_hint():
		return
	EditorInterface.get_script_editor().goto_help(topic)


func _on_agent_message_received(_role: String, content: String, attribution: Dictionary = {}) -> void:
	var response_attribution := ResponseAttribution.sanitize(attribution)
	var color := _assistant_color_for_mode(response_attribution["mode"]) if not response_attribution.is_empty() else _assistant_color()
	var event := _message_event("Orca", content, "assistant", "complete", response_attribution) if not content.strip_edges().is_empty() else {}
	_submitted_draft.clear()
	_close_active_tool_group()
	_set_request_active(false)
	_remove_transient_card()
	if _stream_label != null and is_instance_valid(_stream_label):
		if event.is_empty():
			_response_panel(_stream_label).queue_free()
		else:
			_stream_content = content
			_finalize_assistant_message(_stream_label, "Orca", content, color, response_attribution, event)
		_stream_label = null
		_stream_content = ""
	elif not event.is_empty():
		_add_final_assistant_message("Orca", content, color, response_attribution, event)
	if not event.is_empty():
		_append_session_event(event)
	_session["clean"] = true
	_session["resumable"] = not _session_resume_tainted
	prompt_input.placeholder_text = "Describe what you want to build or fix..."
	_turn_had_tools = false
	_turn_had_mode_request = false
	_save_current_session()
	_scroll_to_bottom()


func _restore_submitted_draft() -> void:
	if _submitted_draft.is_empty() or _has_draft_attachments() or not prompt_input.text.is_empty():
		var unused: Dictionary = _submitted_draft.get("references", {})
		_release_reference_records(unused.values())
		return
	prompt_input.text = str(_submitted_draft.get("text", ""))
	_draft_images = _submitted_draft.get("images", []).duplicate(true)
	_draft_image_sources = _submitted_draft.get("image_sources", []).duplicate(true)
	_draft_script_paths = _submitted_draft.get("script_paths", []).duplicate()
	_draft_files = _submitted_draft.get("files", []).duplicate(true)
	_draft_file_references = _submitted_draft.get("references", {})
	_submitted_draft.erase("references")
	if not _draft_file_references.is_empty():
		_expire_file_references()
		if not _draft_file_references.is_empty() and _reference_expiry.is_stopped():
			_reference_expiry.start()
	_refresh_attachment_tray()
	_refresh_script_reference_tray()


func _on_agent_error_occurred(message: String) -> void:
	var rejected_locally := _submitted_draft.has("event")
	if not _turn_had_tools and not _turn_had_mode_request:
		_restore_submitted_draft()
	_submitted_draft.clear()
	_set_request_active(false)
	_remove_transient_card()
	var recovered: bool = (_turn_had_tools or _turn_had_mode_request) and agent_controller != null and agent_controller.has_method("last_failure_was_checkpointed") and bool(agent_controller.last_failure_was_checkpointed())
	var partial := _message_event("Orca (incomplete)", _stream_content, "assistant", "incomplete", _response_attribution) if not _stream_content.strip_edges().is_empty() else {}
	if _stream_label != null and is_instance_valid(_stream_label):
		if partial.is_empty():
			_response_panel(_stream_label).queue_free()
		else:
			_set_message_speaker(_stream_label.get_parent(), "Orca (incomplete)", Color(0.78, 0.64, 0.36))
			_set_message_timestamp(_stream_label.get_parent(), partial)
			_set_response_footer(_response_panel(_stream_label), _response_attribution)
	_stream_label = null
	_stream_content = ""
	_add_message("Recovery Ready" if recovered else "System Error", message, Color(0.78, 0.64, 0.36) if recovered else Color.INDIAN_RED, "status" if recovered else "error")
	if not rejected_locally:
		if not partial.is_empty():
			_append_session_event(partial)
		_append_session_event(_message_event("Recovery Ready" if recovered else "System Error", message, "status" if recovered else "error", "complete"))
		_session["clean"] = true
		if _turn_had_tools or _turn_had_mode_request:
			_set_interrupted_turn_resumability(recovered)
		_save_current_session()
	_turn_had_tools = false
	_turn_had_mode_request = false
	print("Orca Error: ", message)


func _set_interrupted_turn_resumability(recovered: bool) -> void:
	_session_resume_tainted = not recovered
	_session["resumable"] = recovered
	_session_resumable = recovered
	prompt_input.placeholder_text = "Describe unfinished work from the recovery checkpoint..." if recovered else "Start a new chat to continue after this interrupted tool turn"
	_sync_composer_availability()
	for card in _change_cards.values(): _sync_change_card_actions(card)
	_sync_edit_permission_ui()


func _on_message_stream_started() -> void:
	_stream_content = ""
	_stream_label = null


func _on_message_stream_delta(content: String) -> void:
	if content.is_empty():
		return
	if _stream_label == null or not is_instance_valid(_stream_label):
		_remove_transient_card()
		_stream_label = _add_message("Orca", "", _assistant_color(), "assistant")
	_stream_content += content
	_set_message_body(_stream_label, _stream_content)
	_scroll_to_bottom()


func _finish_stream_before_activity() -> void:
	if _stream_label == null or not is_instance_valid(_stream_label):
		return
	if _stream_content.strip_edges().is_empty():
		_response_panel(_stream_label).queue_free()
	else:
		var color := _assistant_color_for_mode(_response_attribution["mode"]) if not _response_attribution.is_empty() else _assistant_color()
		var event := _message_event("Orca", _stream_content, "assistant", "tool_preface", _response_attribution)
		_finalize_assistant_message(_stream_label, "Orca", _stream_content, color, _response_attribution, event)
		_append_session_event(event)
	_stream_label = null
	_stream_content = ""


func _on_agent_request_cancelled(recovery: AgentController.CancellationRecovery) -> void:
	var pending_admission := _submitted_draft.has("event")
	if pending_admission:
		_restore_submitted_draft()
	_submitted_draft.clear()
	_set_request_active(false)
	_remove_transient_card()
	var partial := _message_event("Orca", _stream_content, "assistant", "cancelled", _response_attribution) if not _stream_content.strip_edges().is_empty() else {}
	if is_instance_valid(_stream_label):
		var panel := _response_panel(_stream_label)
		if partial.is_empty():
			panel.queue_free()
		else:
			_set_message_timestamp(_stream_label.get_parent(), partial)
			_set_response_footer(panel, _response_attribution)
	_stream_label = null
	_stream_content = ""
	var recovered := recovery == AgentController.CancellationRecovery.CHECKPOINTED
	var sender := "Recovery Ready" if recovered else "Orca"
	_add_message(sender, "Response stopped.", Color(0.5, 0.53, 0.58), "status")
	_turn_had_tools = false
	_turn_had_mode_request = false
	if pending_admission:
		return
	if not partial.is_empty():
		_append_session_event(partial)
	_append_session_event(_message_event(sender, "Response stopped.", "status", "complete"))
	_session["clean"] = true
	if recovery != AgentController.CancellationRecovery.NOT_NEEDED:
		_set_interrupted_turn_resumability(recovered)
	_save_current_session()


func _set_request_active(active: bool) -> void:
	if settings_view != null and settings_view.extensions_view != null:
		settings_view.extensions_view.set_locked(active)
	_pause_support_reminder()
	_request_active = active
	send_icon_view.texture = _stop_icon if active else _send_icon
	send_button.tooltip_text = "Stop response (draft text is kept)" if active else "Send message"
	_sync_composer_availability()
	new_session_button.disabled = active
	history_button.disabled = active
	settings_button.disabled = active
	model_label.disabled = active
	mode_label.modulate = Color(1, 1, 1, 0.5) if active else Color.WHITE
	_refresh_connection_setup()
	_sync_edit_permission_ui()
	for card in _change_cards.values(): _sync_change_card_actions(card)
	for change_id in _cleanup_activity_cards.keys(): _sync_cleanup_activity(change_id)


func _setup_edit_permission_control() -> void:
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0.115, 0.12, 0.13)
	normal.border_color = Color(0.3, 0.31, 0.33)
	normal.set_border_width_all(UiMetrics.scaled_int(1))
	normal.set_corner_radius_all(UiMetrics.scaled_int(6))
	normal.content_margin_left = UiMetrics.scaled(9)
	normal.content_margin_right = UiMetrics.scaled(9)
	normal.content_margin_top = UiMetrics.scaled(4)
	normal.content_margin_bottom = UiMetrics.scaled(4)
	_edit_permission_button.add_theme_stylebox_override("normal", normal)
	_edit_permission_button.add_theme_stylebox_override("disabled", normal)
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = Color(0.16, 0.17, 0.19)
	hover.border_color = Color(0.55, 0.57, 0.6)
	_edit_permission_button.add_theme_stylebox_override("hover", hover)
	_edit_permission_button.add_theme_stylebox_override("pressed", hover)
	var focus := normal.duplicate() as StyleBoxFlat
	focus.bg_color = Color.TRANSPARENT
	focus.border_color = Color(0.5, 0.7, 0.81)
	_edit_permission_button.add_theme_stylebox_override("focus", focus)
	_edit_permission_button.add_theme_font_size_override("font_size", maxi(_meta_font_size - 1, 11))
	_edit_permission_button.icon = EditorInterface.get_editor_theme().get_icon("Edit", "EditorIcons")
	_edit_permission_button.add_theme_constant_override("icon_max_width", UiMetrics.scaled_int(14))
	_edit_permission_button.add_theme_constant_override("h_separation", UiMetrics.scaled_int(6))
	_edit_permission_button.add_theme_color_override("font_disabled_color", Color(0.46, 0.48, 0.51))
	_edit_permission_button.add_theme_color_override("icon_disabled_color", Color(0.46, 0.48, 0.51))
	_edit_permission_button.pressed.connect(_on_edit_permission_pressed)
	# A small native edit icon in the existing header keeps active permission
	# visible and revocable without drawing any control over conversation text.
	_edit_permission_status.custom_minimum_size = UiMetrics.scaled_vector(Vector2(24, 24))
	_edit_permission_status.icon = _edit_permission_button.icon
	_edit_permission_status.expand_icon = true
	_edit_permission_status.add_theme_constant_override("icon_max_width", UiMetrics.scaled_int(14))
	_edit_permission_status.add_theme_constant_override("h_separation", 0)
	var quiet := StyleBoxEmpty.new()
	quiet.set_content_margin_all(UiMetrics.scaled(4))
	for key in ["normal", "disabled"]:
		_edit_permission_status.add_theme_stylebox_override(key, quiet)
	var status_hover := StyleBoxFlat.new()
	status_hover.bg_color = hover.bg_color
	status_hover.set_corner_radius_all(UiMetrics.scaled_int(4))
	status_hover.set_content_margin_all(UiMetrics.scaled(4))
	for key in ["hover", "pressed"]:
		_edit_permission_status.add_theme_stylebox_override(key, status_hover)
	_edit_permission_status.add_theme_stylebox_override("focus", focus)
	_edit_permission_status.add_theme_color_override("icon_disabled_color", Color(0.46, 0.48, 0.51))
	_edit_permission_status.pressed.connect(_on_edit_permission_pressed)
	_edit_permission_button.minimum_size_changed.connect(_position_edit_permission_button)
	chat_scroll.item_rect_changed.connect(_position_edit_permission_button)
	var scrollbar := chat_scroll.get_v_scroll_bar()
	scrollbar.item_rect_changed.connect(_position_edit_permission_button)
	scrollbar.visibility_changed.connect(_position_edit_permission_button)
	call_deferred("_position_edit_permission_button")
	_edit_permission_dialog = ConfirmationDialog.new()
	_edit_permission_dialog.name = "EditPermissionDialog"
	_edit_permission_dialog.title = "Allow automatic script edits"
	# A non-fit-content body cannot grow the dialog from a stale wrapped-label
	# minimum on first open. AcceptDialog keeps its native actions below this area.
	_edit_permission_dialog_body = RichTextLabel.new()
	_edit_permission_dialog_body.name = "PermissionBody"
	_edit_permission_dialog_body.fit_content = false
	_edit_permission_dialog_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_edit_permission_dialog_body.selection_enabled = true
	_edit_permission_dialog_body.add_theme_font_size_override("normal_font_size", _body_font_size)
	_edit_permission_dialog_body.text = _project_edit_permission_text()
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", UiMetrics.scaled_int(8))
	_edit_permission_dialog.add_child(content)
	content.add_child(_edit_permission_dialog_body)
	_edit_permission_blender = CheckBox.new()
	_edit_permission_blender.text = "Include Blender workspace operations"
	_edit_permission_blender.clip_text = true
	_edit_permission_blender.tooltip_text = "Allow workspace help, inspection, modeling, previews and exports automatically. Project import and scene placement still require approval."
	content.add_child(_edit_permission_blender)
	_edit_permission_remember = CheckBox.new()
	_edit_permission_remember.name = "RememberProjectScriptEdits"
	_edit_permission_remember.text = "Remember for this project"
	_edit_permission_remember.accessibility_name = "Use Auto apply by default for this project"
	_edit_permission_remember.tooltip_text = "Use Auto apply by default for this project. This is saved locally, outside project files and conversation history."
	_edit_permission_remember.add_theme_font_size_override("font_size", _meta_font_size)
	content.add_child(_edit_permission_remember)
	_edit_permission_dialog.ok_button_text = "Allow edits"
	_edit_permission_dialog.confirmed.connect(_enable_session_edits)
	add_child(_edit_permission_dialog)
	_live_auto_dialog = preload("res://addons/orca/scripts/bounded_confirmation.gd").new()
	_live_auto_dialog.title = "Allow automatic live Blender operations"
	_live_auto_dialog.ok_button_text = "Allow live operations"
	_live_auto_dialog.confirmed.connect(_confirm_live_auto_apply)
	_live_auto_dialog.canceled.connect(_cancel_live_auto_apply_confirmation)
	add_child(_live_auto_dialog)


func _on_live_connection_changed() -> void:
	if agent_controller != null: agent_controller.refresh_live_auto_apply_bindings()
	_sync_edit_permission_ui()


func _on_blender_auto_apply_requested(call_id: String, turn_id: int) -> void:
	if agent_controller._pending_mcp_read.get("live_operation", false):
		_show_live_auto_apply_confirmation(call_id, turn_id)
	else:
		_show_blender_permission_confirmation(call_id, turn_id)


func _show_live_auto_apply_confirmation(call_id: String, turn_id: int) -> void:
	if not _session_resumable: return
	_live_auto_action = agent_controller.prepare_live_auto_apply_confirmation(call_id, turn_id)
	if _live_auto_action.is_empty(): return
	if _live_auto_action["resuming"]:
		_live_auto_dialog.title = "Resume live Auto apply"
		_live_auto_dialog.ok_button_text = "Inspect and resume"
		_live_auto_dialog.popup_message("Resume automatic operations through %s?\n\nDocument: %s\nScene: %s\nPaused: %s\n\nThis decision approves a fresh inspection of the current live scene, then resumes help, editing, preview and export for this session. Failed operations are not replayed. Edits retain validation and recovery copies. Godot import and placement still require review. Stop, conflicts or execution failures pause automation; New Session, Plan, reconnect and reload clear it.", [_live_auto_action["name"], _live_auto_action["document"], _live_auto_action["scene"], _live_auto_action["pause_reason"]])
		return
	_live_auto_dialog.title = "Allow automatic live Blender operations"
	_live_auto_dialog.ok_button_text = "Allow live operations"
	_live_auto_dialog.popup_message("Allow Orca to inspect, create, edit, preview and export automatically through %s?\n\nDocument: %s\nScene: %s\n\nThis permission is only for this live session. Edits still validate the current scene and create recovery copies. Conflicts, failures or Stop pause automation. New Session, Plan, reconnect and reload clear it.\n\nGodot import and placement always require review. This does not authorize script edits, other Blender sessions or arbitrary Python. Click the green edit icon beside ORCA to revoke Auto apply.", [_live_auto_action["name"], _live_auto_action["document"], _live_auto_action["scene"]])


func _cancel_live_auto_apply_confirmation() -> void:
	_live_auto_action.clear()
	if agent_controller != null: agent_controller.cancel_live_auto_apply_confirmation()


func _confirm_live_auto_apply() -> void:
	var action := _live_auto_action.duplicate(true)
	_live_auto_action.clear()
	if not action.is_empty(): agent_controller.authorize_pending_live_edits(action)


func _position_edit_permission_button() -> void:
	if not is_instance_valid(_edit_permission_button) or not _edit_permission_button.visible or not is_instance_valid(chat_scroll):
		return
	# The plain overlay host adds no header/feed minimum. Only the chip receives
	# mouse input; the conversation remains scrollable/selectable behind it.
	var inset := UiMetrics.scaled(4)
	var bounds := chat_scroll.get_global_rect()
	var right := bounds.end.x - inset
	var scrollbar := chat_scroll.get_v_scroll_bar()
	if scrollbar.is_visible_in_tree():
		right = minf(right, scrollbar.global_position.x - inset)
	# clip_text removes caption width from the minimum, letting unusually narrow
	# docks clip the text without widening the dock or covering the scrollbar.
	var minimum := _edit_permission_button.get_combined_minimum_size()
	var caption_width := _edit_permission_button.get_theme_font("font").get_string_size(_edit_permission_button.text, HORIZONTAL_ALIGNMENT_LEFT, -1, _edit_permission_button.get_theme_font_size("font_size")).x
	_edit_permission_button.size = Vector2(minf(minimum.x + caption_width, maxf(0.0, right - bounds.position.x - inset)), minimum.y)
	_edit_permission_button.global_position = Vector2(right - _edit_permission_button.size.x, bounds.position.y + inset)


func _on_edit_permission_pressed() -> void:
	if agent_controller == null:
		return
	if agent_controller.auto_apply_enabled() or agent_controller.blender_auto_apply_enabled() or agent_controller.live_auto_apply_enabled():
		agent_controller.set_auto_apply_enabled(false)
		_clear_project_edit_default()
		return
	if not agent_controller.blender_auto_apply_pause_reason().is_empty():
		_show_blender_permission_confirmation()
		return
	if not agent_controller.live_auto_apply_pause_reason().is_empty() and not agent_controller.is_busy():
		_open_settings(false)
		settings_view._show_section("extensions")
		return
	_show_edit_permission_confirmation(false, false)


func _clear_project_edit_default() -> void:
	if not Config.set_project_blender_edit_default(false):
		_add_message("Blender", "The Blender preference could not be saved. Automatic operations remain disabled.", Color.INDIAN_RED, "error")
	if not Config.set_project_script_edit_default(false):
		_add_message("Script edits", "Auto apply is off for this session, but its project default could not be saved.", Color.INDIAN_RED, "error")
	if settings_view != null:
		settings_view.sync_script_edit_default()
	_sync_edit_permission_ui()


func _on_script_edit_default_requested(enabled: bool) -> void:
	if agent_controller == null or agent_controller.is_busy():
		return
	if not enabled:
		agent_controller.set_auto_apply_enabled(false)
		_clear_project_edit_default()
	else:
		_show_edit_permission_confirmation(true, true)


func _show_edit_permission_confirmation(remember: bool, default_only: bool) -> void:
	if agent_controller == null:
		return
	var pending: bool = agent_controller.can_authorize_pending_project_edits()
	if default_only and agent_controller.is_busy():
		return
	if not default_only and ((_request_active and not pending) or not _session_resumable or agent_controller.get_mode() != AgentController.AgentMode.BUILD):
		return
	_hide_mode_menu()
	_dismiss_connection_setup(false)
	_ensure_session()
	_edit_permission_dialog_session_id = str(_session.get("id", ""))
	_edit_permission_dialog_project_root = ProjectSettings.globalize_path("res://").simplify_path()
	_edit_permission_dialog_preference_revision = Config.project_script_edit_preference()["revision"]
	_edit_permission_blender_preference_revision = Config.project_blender_edit_preference()["revision"]
	_edit_permission_blender_only = false
	_edit_permission_blender_call_id = ""
	_edit_permission_blender.show()
	_edit_permission_blender.set_pressed_no_signal(agent_controller.blender_auto_apply_enabled() or Config.project_blender_edit_preference()["enabled"])
	_edit_permission_dialog.title = "Allow automatic project edits"
	_edit_permission_dialog.ok_button_text = "Allow edits"
	Localization.clear(_edit_permission_dialog_body, &"text")
	_edit_permission_dialog_body.text = _project_edit_permission_text()
	var previous := Config.project_edit_preference()
	if (agent_controller.auto_apply_enabled() and not agent_controller.project_auto_apply_enabled()) or (previous["enabled"] and previous["scope"] == "scripts"):
		_edit_permission_dialog.title = "Upgrade Auto apply"
		Localization.bind_parts(_edit_permission_dialog_body, &"text", [["Your previous permission covered scripts only. This choice also includes supported scenes, resource references and project settings.", []], ["\n\n", []], [_project_edit_permission_text(), []]])
	_edit_permission_default_only = default_only
	_edit_permission_remember.set_pressed_no_signal(remember)
	_edit_permission_remember.disabled = default_only
	_edit_permission_dialog_revision = agent_controller._edit_permission_revision
	_edit_permission_dialog_change_id = agent_controller._pending_change_id if pending else ""
	_edit_permission_dialog_turn_id = agent_controller._active_turn_id if pending else 0
	_edit_permission_dialog.popup_centered(_edit_permission_dialog_size())


func _project_edit_permission_text() -> String:
	return "Orca can apply supported project edits automatically in Work: scripts, text files, scenes, resource references, Input Map and project settings. Godot may load and initialize the exact saved non-@tool scripts needed to prepare scene changes.\n\nDisk edits are validated and checkpointed. Editor changes use native Undo. Eligible scenes that were clean before Orca's edit are saved automatically; earlier unsaved work stays unsaved. Conflicts and recovery failures pause automation.\n\nPermission lasts for this session unless remembered for this exact project. Plan stays read-only. Click the green edit icon beside ORCA to revoke permission and clear the remembered choice."


func _show_blender_permission_confirmation(call_id: String = "", turn_id: int = 0) -> void:
	if agent_controller == null or not _session_resumable: return
	var pending: bool = agent_controller.can_authorize_pending_blender_edits()
	if not call_id.is_empty() and (not pending or call_id != agent_controller._pending_mcp_read.get("call_id") or turn_id != agent_controller._active_turn_id): return
	if call_id.is_empty() and agent_controller.is_busy(): return
	_ensure_session()
	_edit_permission_dialog_session_id = str(_session.get("id", ""))
	_edit_permission_dialog_project_root = ProjectSettings.globalize_path("res://").simplify_path()
	_edit_permission_dialog_revision = agent_controller._edit_permission_revision
	_edit_permission_dialog_preference_revision = Config.project_script_edit_preference()["revision"]
	_edit_permission_blender_preference_revision = Config.project_blender_edit_preference()["revision"]
	_edit_permission_blender_only = true
	_edit_permission_default_only = agent_controller.get_mode() != AgentController.AgentMode.BUILD
	_edit_permission_blender_call_id = call_id
	_edit_permission_dialog_turn_id = turn_id
	_edit_permission_blender.hide()
	_edit_permission_remember.set_pressed_no_signal(true)
	_edit_permission_remember.disabled = _edit_permission_default_only
	_edit_permission_dialog.title = "Allow automatic Blender operations"
	_edit_permission_dialog.ok_button_text = "Allow edits"
	Localization.clear(_edit_permission_dialog_body, &"text")
	_edit_permission_dialog_body.text = "Orca can inspect, model, preview and export assets automatically in your connected dedicated Blender workspace in Work mode. Edits are validated and saved as immutable recovery revisions.\n\nProject imports and scene placement still require their exact approval. This permission covers only Orca's fixed workspace commands. It does not start Blender or authorize arbitrary code or other MCP servers.\n\nRemember for this project enables this scope in future Work conversations and editor restarts. Plan stays read-only. Click the green edit icon beside ORCA to revoke automation and clear the remembered defaults."
	var pause_reason: String = agent_controller.blender_auto_apply_pause_reason()
	if not pause_reason.is_empty():
		_edit_permission_dialog.title = "Resume workspace Auto apply"
		_edit_permission_dialog.ok_button_text = "Resume Auto apply"
		Localization.bind_parts(_edit_permission_dialog_body, &"text", [["Workspace Auto apply paused: %s", [pause_reason]], ["\n\n", []], [_edit_permission_dialog_body.text, []]])
	_edit_permission_dialog.popup_centered(_edit_permission_dialog_size())


func _edit_permission_dialog_size() -> Vector2i:
	# Size against the owning editor and usable display, not the narrow dock.
	# Headless displays have no usable screen rectangle; the owner is the fallback.
	var available := get_window().size
	if DisplayServer.get_name() != "headless":
		var usable := DisplayServer.screen_get_usable_rect(get_window().current_screen).size
		if usable.x > 0 and usable.y > 0:
			available = available.min(usable)
	return Vector2i(
		mini(UiMetrics.scaled_int(480), maxi(1, int(available.x * 0.85))),
		mini(UiMetrics.scaled_int(320), maxi(1, int(available.y * 0.85)))
	)


func _enable_session_edits() -> void:
	if agent_controller == null or _edit_permission_dialog_session_id != str(_session.get("id", "")) or _edit_permission_dialog_revision != agent_controller._edit_permission_revision or _edit_permission_dialog_project_root != ProjectSettings.globalize_path("res://").simplify_path() or _edit_permission_dialog_preference_revision != Config.project_script_edit_preference()["revision"]:
		return
	if _edit_permission_blender_preference_revision != Config.project_blender_edit_preference()["revision"]: return
	if _edit_permission_blender_only:
		if _edit_permission_blender_call_id.is_empty():
			if agent_controller.is_busy(): return
		elif not agent_controller.can_authorize_pending_blender_edits() or _edit_permission_blender_call_id != agent_controller._pending_mcp_read.get("call_id") or _edit_permission_dialog_turn_id != agent_controller._active_turn_id: return
		var remembered := _edit_permission_remember.button_pressed
		if remembered and not Config.set_project_blender_edit_default(true):
			_add_message("Blender", "The Blender preference could not be saved. Automatic operations remain disabled.", Color.INDIAN_RED, "error")
			return
		if _edit_permission_dialog_revision != agent_controller._edit_permission_revision or _edit_permission_dialog_session_id != str(_session.get("id", "")): return
		if not _edit_permission_default_only:
			if _edit_permission_blender_call_id.is_empty(): agent_controller.set_blender_auto_apply_enabled(true, remembered)
			else: agent_controller.authorize_pending_blender_edits(_edit_permission_blender_call_id, _edit_permission_dialog_turn_id, _edit_permission_dialog_revision, remembered)
		settings_view.sync_script_edit_default()
		return
	if _edit_permission_default_only:
		if agent_controller.is_busy() or not _edit_permission_remember.button_pressed:
			return
	else:
		if not _session_resumable or agent_controller.get_mode() != AgentController.AgentMode.BUILD:
			return
		if not _edit_permission_dialog_change_id.is_empty():
			if not agent_controller.can_authorize_pending_project_edits() or _edit_permission_dialog_change_id != agent_controller._pending_change_id or _edit_permission_dialog_turn_id != agent_controller._active_turn_id:
				return
		elif _request_active or agent_controller.is_busy():
			return
	var remember := _edit_permission_remember.button_pressed
	if remember and not Config.set_project_edit_default(true):
		_add_message("Project edits", "The project preference could not be saved. No automatic edit permission was granted.", Color.INDIAN_RED, "error")
		return
	var include_blender := _edit_permission_blender.button_pressed
	if remember and not Config.set_project_blender_edit_default(include_blender):
		_add_message("Blender", "The Blender preference could not be saved. Automatic operations remain disabled.", Color.INDIAN_RED, "error")
		return
	if _edit_permission_dialog_revision != agent_controller._edit_permission_revision or _edit_permission_dialog_session_id != str(_session.get("id", "")): return
	if _edit_permission_default_only:
		agent_controller.apply_project_edit_default()
		settings_view.sync_script_edit_default()
		_sync_edit_permission_ui()
		return
	var expected_revision := _edit_permission_dialog_revision
	if include_blender:
		if not agent_controller.set_blender_auto_apply_enabled(true, remember): return
		expected_revision += 1
	elif agent_controller.blender_auto_apply_enabled():
		agent_controller.set_blender_auto_apply_enabled(false)
		expected_revision += 1
	# Scope/UI callbacks can revoke permission. Never bind to a newer revision
	# simply because this confirmation deliberately updated one scope itself.
	if agent_controller._edit_permission_revision != expected_revision or _edit_permission_dialog_session_id != str(_session.get("id", "")): return
	if not _edit_permission_dialog_change_id.is_empty():
		agent_controller.authorize_pending_project_edits(_edit_permission_dialog_change_id, _edit_permission_dialog_turn_id, expected_revision, remember)
	elif not _request_active:
		agent_controller.set_project_auto_apply_enabled(true, remember)


func _sync_edit_permission_ui(_enabled: bool = false) -> void:
	if _edit_permission_button == null or _edit_permission_status == null or agent_controller == null or not agent_controller.has_method("auto_apply_enabled"):
		return
	var enabled: bool = agent_controller.auto_apply_enabled() or agent_controller.blender_auto_apply_enabled() or agent_controller.live_auto_apply_enabled()
	var workspace_pause: String = agent_controller.blender_auto_apply_pause_reason()
	var live_pause: String = agent_controller.live_auto_apply_pause_reason()
	var paused := not workspace_pause.is_empty() or not live_pause.is_empty()
	var work: bool = agent_controller.get_mode() == AgentController.AgentMode.BUILD
	var compact := enabled or _has_session_content or not empty_state.visible
	_edit_permission_button.visible = not compact
	_edit_permission_status.visible = compact
	var caption := "Auto apply" if enabled else "Review edits"
	if paused: caption = "Auto apply · Blender paused" if enabled else "Auto apply paused"
	var disabled: bool = not enabled and ((_request_active and not agent_controller.can_authorize_pending_project_edits()) or not _session_resumable or not work)
	var parts: Array
	if enabled:
		var remembered: bool = agent_controller.auto_apply_uses_project_default() or (agent_controller.blender_auto_apply_enabled() and not agent_controller._blender_auto_apply_default_revision.is_empty())
		var scope := "Remembered for this project: new Work conversations and editor restarts use Auto apply." if remembered else "Auto apply is enabled for this session only."
		parts = [[scope, []], [" Click to revoke before the next write and clear the remembered default. Stop keeps completed edits; Revert is a separate action.", []]]
		parts.append([" Blender workspace Auto apply is enabled." if agent_controller.blender_auto_apply_enabled() else " Blender workspace operations still require review.", []])
		parts.append([" ", []])
		if agent_controller.project_auto_apply_enabled(): parts.append(["Supported Godot project edits and non-tool script preparation apply automatically. Eligible initially clean scenes are saved; earlier unsaved work is preserved.", []])
		elif agent_controller.auto_apply_enabled(): parts.append(["Scripts-only Auto apply is enabled. Choose Auto apply in System settings to upgrade it to supported Godot project edits.", []])
		else: parts.append(["Project edits still require review.", []])
		if agent_controller.live_auto_apply_enabled(): parts.append([" Live Blender Auto apply is enabled for the confirmed session only; import and placement still require review.", []])
	else:
		parts = [["Auto apply paused", []]] if paused else [["Review edits is active. Click in idle Work or while reviewing a supported project edit to allow Auto apply, optionally remembered for this project.", []]]
		if Config.project_script_edit_preference()["enabled"] or Config.project_blender_edit_preference()["enabled"]:
			parts.append([" The project default remains saved; Auto apply is paused here or unavailable in this mode/session.", []])
	if not workspace_pause.is_empty(): parts.append_array([[" ", []], ["Workspace Auto apply paused: %s", [workspace_pause]]])
	if not live_pause.is_empty(): parts.append_array([[" ", []], ["Live Blender Auto apply paused: %s", [live_pause]]])
	for control in [_edit_permission_button, _edit_permission_status]:
		Localization.bind(control, &"accessibility_name", "Project edit permission: %s", [Localization.source(caption)])
		control.disabled = disabled
		Localization.bind_parts(control, &"tooltip_text", parts)
		var color := Color(0.68, 0.9, 0.72) if enabled else Color(0.58, 0.61, 0.66) if control == _edit_permission_status else Color(0.7, 0.73, 0.78)
		if paused: color = Color(0.93, 0.73, 0.42)
		for key in ["font_color", "icon_normal_color"]:
			control.add_theme_color_override(key, color)
		for key in ["font_hover_color", "font_pressed_color", "font_focus_color", "icon_hover_color", "icon_pressed_color", "icon_focus_color"]:
			control.add_theme_color_override(key, color.lightened(0.12))
	_position_edit_permission_button()


func _setup_mode_menu() -> void:
	build_mode_icon.texture = _build_mode_icon
	build_mode_icon.self_modulate = Color(0.57, 0.84, 0.63)
	plan_mode_icon.texture = _plan_mode_icon
	plan_mode_icon.self_modulate = Color(0.94, 0.64, 0.35)
	mode_menu_heading.add_theme_font_size_override("font_size", _body_font_size + 1)
	mode_menu_help.add_theme_font_size_override("font_size", _meta_font_size)

	_mode_items.append(build_mode_button)
	_mode_items.append(plan_mode_button)
	_mode_panels.append(build_mode_panel)
	_mode_panels.append(plan_mode_panel)
	build_mode_button.set_meta("mode_id", AgentController.AgentMode.BUILD)
	build_mode_button.set_meta("accent_color", Color(0.57, 0.84, 0.63))
	plan_mode_button.set_meta("mode_id", AgentController.AgentMode.PLAN)
	plan_mode_button.set_meta("accent_color", Color(0.94, 0.64, 0.35))

	for panel in _mode_panels:
		var title: Label = panel.get_node("RowMargin/Row/Text/Title")
		var description: Label = panel.get_node("RowMargin/Row/Text/Description")
		title.add_theme_font_size_override("font_size", _body_font_size)
		description.add_theme_font_size_override("font_size", _meta_font_size)

	build_mode_button.pressed.connect(_on_mode_selected.bind(AgentController.AgentMode.BUILD))
	plan_mode_button.pressed.connect(_on_mode_selected.bind(AgentController.AgentMode.PLAN))
	mode_dismiss_button.pressed.connect(_hide_mode_menu)
	mode_button.pressed.connect(_on_mode_button_pressed)
	_sync_mode_ui(agent_controller.get_mode())

func _on_mode_button_pressed() -> void:
	if not _session_resumable:
		return
	_dismiss_connection_setup(false)
	if mode_overlay.visible:
		_hide_mode_menu()
	else:
		mode_overlay.show()
		_position_mode_menu()
		call_deferred("_position_mode_menu")


func _position_mode_menu() -> void:
	if not mode_overlay.visible:
		return
	var menu_minimum := mode_menu.get_combined_minimum_size()
	var edge_gap := UiMetrics.scaled(4)
	var menu_width := minf(maxf(menu_minimum.x, composer.size.x), size.x - edge_gap * 2.0)
	mode_menu.size = Vector2(menu_width, menu_minimum.y)
	var local_button_position := mode_selector.global_position - global_position
	var local_composer_position := composer.global_position - global_position
	var menu_x := clampf(local_composer_position.x, edge_gap, maxf(edge_gap, size.x - menu_width - edge_gap))
	var menu_y := local_button_position.y - mode_menu.size.y - edge_gap
	if menu_y < edge_gap:
		menu_y = local_button_position.y + mode_selector.size.y + edge_gap
	mode_menu.position = Vector2(menu_x, menu_y)


func _hide_mode_menu() -> void:
	mode_overlay.hide()
	mode_button.grab_focus()

func _on_mode_selected(mode: int, keep_prompt_focus: bool = false) -> void:
	if agent_controller.set_mode(mode):
		_sync_mode_ui(mode)
		if not _session.is_empty():
			_session["mode"] = mode
			_save_current_session()
	if keep_prompt_focus:
		mode_overlay.hide()
	else:
		_hide_mode_menu()

func _sync_mode_ui(mode: int) -> void:
	_dismiss_workspace_picker()
	var is_build := mode == AgentController.AgentMode.BUILD
	if not is_build and not _reference_profile.is_empty():
		_reset_reference_preparation()
	if not _draft_file_references.is_empty():
		_refresh_script_reference_tray()
	mode_label.text = "Work" if is_build else "Plan"
	mode_label.add_theme_color_override(
		"font_color",
		Color(0.68, 0.9, 0.72) if is_build else Color(0.97, 0.71, 0.43)
	)
	Localization.bind_parts(mode_button, &"tooltip_text", [["Work mode: Explore, run the game, and propose reviewed project changes" if is_build else "Plan mode: Analyze and design without changing files", []], ["\nTab to switch modes in the prompt box", []]])
	for index in range(_mode_items.size()):
		var btn := _mode_items[index]
		var panel := _mode_panels[index]
		var check: TextureRect = panel.get_node("RowMargin/Row/Check")
		var selected: bool = btn.get_meta("mode_id") == mode
		check.visible = selected
		if selected:
			var selected_style := StyleBoxFlat.new()
			var selected_color: Color = btn.get_meta("accent_color")
			selected_style.bg_color = Color(selected_color.r, selected_color.g, selected_color.b, 0.12)
			selected_style.set_corner_radius_all(UiMetrics.scaled_int(6))
			panel.add_theme_stylebox_override("panel", selected_style)
		else:
			panel.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	_sync_edit_permission_ui()
	if settings_view != null and settings_view.extensions_view != null:
		settings_view.extensions_view.refresh_blender_setup()
	for card in _change_cards.values(): _sync_change_card_actions(card)
	for change_id in _cleanup_activity_cards.keys(): _sync_cleanup_activity(change_id)


func _on_settings_saved(_provider_id: String, _model: String) -> void:
	_sync_model_ui()
	agent_controller.refresh_session_usage()
	_refresh_model_metadata()


func _on_settings_done() -> void:
	settings_view.hide()
	main_content.show()
	_refresh_connection_setup()
	prompt_input.grab_focus()


func _sync_model_ui() -> void:
	_cancel_attachment_intake()
	if agent_controller is AgentController:
		agent_controller.revoke_changed_file_reference_profile()
	if not _reference_profile.is_empty() and _reference_profile != _current_reference_profile():
		_reset_reference_preparation()
	if not _draft_file_references.is_empty():
		_refresh_script_reference_tray()
	var model := Config.get_model().strip_edges()
	model_label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	Localization.clear(model_label, &"text")
	model_label.text = model if not model.is_empty() else "No model"
	if model.is_empty():
		Localization.bind(model_label, &"text", "No model")
	Localization.bind(model_label, &"tooltip_text", "Current model: %s\nClick to configure", [model if not model.is_empty() else Localization.source("No model")])
	_sync_send_availability()
	_refresh_connection_setup()


func _refresh_model_metadata() -> void:
	match Config.get_provider():
		"orca_cloud":
			return
		"martllm", "aiapi_network":
			ProviderModelService.restore_cached_endpoint_context(Config.get_active_provider_config())
			_on_model_metadata_updated()
		_:
			model_catalog_service.refresh(Config.get_model(), Config.get_api_url())


func _on_account_state_changed() -> void:
	_refresh_connection_setup()
	if Config.get_provider() == "orca_cloud":
		_sync_model_ui()
		if not agent_controller.is_busy():
			agent_controller.refresh_session_usage()


func _on_model_metadata_updated() -> void:
	agent_controller.refresh_session_usage()
	_sync_send_availability()


func _on_new_session_pressed() -> void:
	if agent_controller == null or agent_controller.is_busy():
		return
	if _has_session_content:
		_new_session_dialog.popup_centered()
	else:
		_start_new_session()


func _start_new_session() -> void:
	_clear_native_audio_confirmation()
	_dismiss_workspace_picker()
	_cancel_live_auto_apply_confirmation()
	if _live_auto_dialog != null: _live_auto_dialog.hide()
	if blender_service != null:
		blender_service.last_import.clear()
	if _edit_permission_dialog != null:
		_edit_permission_dialog.hide()
	_cancel_attachment_intake()
	if agent_controller is AgentController: agent_controller.cancel_texture_refresh()
	if not _save_current_session():
		return
	if not session_store.set_active_session(""):
		_add_message("System Error", "Could not clear the active conversation checkpoint.", Color.INDIAN_RED, "error")
		return
	if not agent_controller.start_new_session():
		return
	_reset_reference_preparation()
	_session = session_store.create_session(agent_controller.get_mode(), Config.get_provider(), Config.get_model())
	_session_resumable = true
	_session_resume_tainted = false
	_last_usage_summary = {}
	_remove_transient_card()
	_stream_label = null
	_stream_content = ""
	_response_attribution.clear()
	_tool_cards.clear()
	_change_cards.clear()
	_startup_cards.clear()
	_tool_event_indices.clear()
	_task_tool_arguments.clear()
	_turn_had_tools = false
	_turn_had_mode_request = false
	_clear_chat_feed()
	if task_list_panel != null:
		task_list_panel.clear()
	_clear_prompt_input()
	_draft_images.clear()
	_draft_image_sources.clear()
	_draft_script_paths.clear()
	_draft_files.clear()
	_draft_file_references.clear()
	_refresh_script_reference_tray()
	_refresh_attachment_tray()
	_submitted_draft.clear()
	prompt_input.placeholder_text = "Describe what you want to build or fix..."
	_has_session_content = false
	_sync_metrics_visibility()
	if mode_overlay.visible:
		mode_overlay.hide()
	if history_view != null:
		history_view.hide()
	main_content.show()
	_sync_composer_availability()
	prompt_input.grab_focus()
	_sync_edit_permission_ui()


func _restore_active_session() -> void:
	var active: Dictionary = session_store.load_active_session()
	if active.is_empty():
		_session = session_store.create_session(agent_controller.get_mode(), Config.get_provider(), Config.get_model())
		if task_list_panel != null:
			task_list_panel.clear()
		agent_controller.apply_project_edit_default()
		return
	if not bool(active.get("clean", true)):
		active["resumable"] = false
		active["updated_at"] = Time.get_unix_time_from_system()
		session_store.save_session(active)
	_restore_session(active)


func _restore_session(session: Dictionary) -> bool:
	_clear_native_audio_confirmation()
	_cancel_live_auto_apply_confirmation()
	if _live_auto_dialog != null: _live_auto_dialog.hide()
	if _edit_permission_dialog != null:
		_edit_permission_dialog.hide()
	_cancel_attachment_intake()
	var resumable := bool(session.get("clean", true)) and bool(session.get("resumable", true)) and not bool(session.get("truncated", false))
	var previous_session_id := str(_session.get("id", ""))
	if not session_store.set_active_session(str(session.get("id", ""))):
		return false
	if not agent_controller.restore_session_state(int(session.get("mode", AgentController.AgentMode.BUILD)), session.get("continuation", []), session.get("usage", {}), session.get("tasks", []), resumable):
		session_store.set_active_session(previous_session_id)
		return false
	_reset_reference_preparation()
	_session = session.duplicate(true)
	agent_controller.restore_script_changes(_session.get("script_changes", []))
	agent_controller.restore_project_changes(_session.get("project_changes", []))
	_response_attribution.clear()
	_draft_images.clear()
	_draft_image_sources.clear()
	_draft_script_paths.clear()
	_draft_files.clear()
	_draft_file_references.clear()
	_refresh_script_reference_tray()
	_submitted_draft.clear()
	_refresh_attachment_tray()
	if task_list_panel != null:
		task_list_panel.set_tasks(_session.get("tasks", []))
	_session_resumable = resumable
	agent_controller.apply_project_edit_default()
	_session_resume_tainted = not resumable
	_tool_cards.clear()
	_change_cards.clear()
	_startup_cards.clear()
	_tool_event_indices.clear()
	_clear_chat_feed()
	for event in _session.get("events", []):
		_render_session_event(event)
	# Recovery survives fitted-out events and interrupted display persistence.
	for checkpoint in _session.get("script_changes", []):
		if not _change_cards.has(checkpoint["id"]):
			_render_script_checkpoint(checkpoint["id"])
	for checkpoint in _session.get("project_changes", []):
		if not _change_cards.has(checkpoint["id"]): _render_script_checkpoint(checkpoint["id"])
	_close_active_tool_group()
	_has_session_content = not _session.get("events", []).is_empty()
	_sync_metrics_visibility()
	if not _session_resumable:
		_add_message("History", "This interrupted or truncated session is view-only. Start a new chat to continue.", Color(0.78, 0.64, 0.36), "status")
	prompt_input.placeholder_text = "Describe what you want to build or fix..." if _session_resumable else "This saved session is view-only"
	_sync_composer_availability()
	_sync_edit_permission_ui()
	_scroll_to_bottom()
	return true


func _on_history_button_pressed() -> void:
	if agent_controller == null or agent_controller.is_busy():
		return
	if agent_controller is AgentController: agent_controller.cancel_texture_refresh()
	if not _save_current_session():
		return
	if mode_overlay.visible:
		mode_overlay.hide()
	settings_view.hide()
	history_view.set_sessions(session_store.list_sessions(), str(_session.get("id", "")))
	main_content.hide()
	history_view.show()


func _on_history_done() -> void:
	history_view.hide()
	main_content.show()
	if _session_resumable:
		prompt_input.grab_focus()


func _on_history_session_requested(session_id: String) -> void:
	if not _save_current_session():
		return
	var selected: Dictionary = session_store.load_session(session_id)
	if selected.is_empty() or not _restore_session(selected):
		history_view.set_sessions(session_store.list_sessions(), str(_session.get("id", "")))
		return
	history_view.hide()
	main_content.show()


func _on_history_delete_requested(session_id: String) -> void:
	var deleting_current := session_id == str(_session.get("id", ""))
	var result: Dictionary = session_store.delete_session(session_id)
	if not bool(result.get("committed", false)):
		return
	if deleting_current:
		_session.clear()
		_start_new_session()
	else:
		history_view.set_sessions(session_store.list_sessions(), str(_session.get("id", "")))
	_show_storage_cleanup_warning(result)


func _on_history_delete_all_requested() -> void:
	var result: Dictionary = session_store.delete_all_sessions()
	if not bool(result.get("committed", false)):
		return
	_session.clear()
	_start_new_session()
	_show_storage_cleanup_warning(result)


func _on_history_new_session_requested() -> void:
	_start_new_session()


func _ensure_session() -> void:
	if _session.is_empty():
		_session = session_store.create_session(agent_controller.get_mode(), Config.get_provider(), Config.get_model())


func _checkpoint_script_change(record: Dictionary) -> bool:
	if session_store == null or not ScriptChangeJournal.validate_record(record).is_empty():
		return false
	return _checkpoint_project_record(record, "script_changes")


func _checkpoint_project_change(record: Dictionary) -> bool:
	if session_store == null or not ProjectChangeJournal.validate_record(record).is_empty(): return false
	return _checkpoint_project_record(record, "project_changes")


func _checkpoint_project_record(record: Dictionary, collection: String) -> bool:
	_ensure_session()
	var candidate := _session.duplicate(true)
	var records: Array = candidate.get(collection, [])
	var replaced := false
	for index in records.size():
		if records[index].get("id") == record["id"]:
			records[index] = record.duplicate(true)
			replaced = true
			break
	if not replaced:
		records.append(record.duplicate(true))
	candidate[collection] = records
	var snapshot: Dictionary = agent_controller.snapshot_session_state()
	candidate["continuation"] = snapshot["continuation"]
	candidate["usage"] = snapshot["usage"]
	candidate["tasks"] = snapshot["tasks"]
	candidate["mode"] = snapshot["mode"]
	candidate["updated_at"] = Time.get_unix_time_from_system()
	if record["status"] in ["prepared", "reverting"]:
		candidate["clean"] = false
	elif not _request_active:
		candidate["clean"] = true
	var result: Dictionary = session_store.save_session(candidate)
	if not result.get("success", false):
		_add_message("Recovery storage", str(result.get("error", "Could not save the automatic-edit checkpoint.")), Color.INDIAN_RED, "error")
		return false
	_session = result.get("session", candidate)
	_has_session_content = true
	_rebuild_tool_event_indices()
	return true


func _save_current_session() -> bool:
	if session_store == null or _session.is_empty() or not _has_session_content:
		return true
	var snapshot: Dictionary = agent_controller.snapshot_session_state()
	_session["mode"] = snapshot.get("mode", agent_controller.get_mode())
	_session["continuation"] = snapshot.get("continuation", [])
	_session["usage"] = snapshot.get("usage", _last_usage_summary)
	_session["tasks"] = snapshot.get("tasks", _session.get("tasks", []))
	_session["updated_at"] = Time.get_unix_time_from_system()
	var result: Dictionary = session_store.save_session(_session)
	if bool(result.get("success", false)):
		_session = result.get("session", _session)
		_rebuild_tool_event_indices()
		if not str(result.get("warning", "")).is_empty():
			_add_message("Storage Warning", str(result["warning"]), Color(0.78, 0.64, 0.36), "status")
		return true
	else:
		var message := "Could not save this conversation: " + str(result.get("error", "Unknown error"))
		print("Orca session save failed: ", message)
		_add_message("System Error", message, Color.INDIAN_RED, "error")
		return false


func _append_session_event(event: Dictionary) -> void:
	_ensure_session()
	var events: Array = _session.get("events", [])
	events.append(event)
	_session["events"] = events
	_has_session_content = true


func _message_event(sender: String, text: String, kind: String, completion: String, attribution: Dictionary = {}) -> Dictionary:
	var event := {
		"type": "message",
		"timestamp": int(Time.get_unix_time_from_system()),
		"sender": sender,
		"text": text,
		"kind": kind,
		"mode": agent_controller.get_mode(),
		"completion": completion
	}
	if kind in ["user", "assistant"]:
		event["utc_offset_minutes"] = Time.get_time_zone_from_system().get("bias")
	if kind == "assistant":
		var response_attribution := ResponseAttribution.sanitize(attribution)
		if not response_attribution.is_empty():
			event["attribution"] = response_attribution
			event["mode"] = response_attribution["mode"]
	return event


func _safe_tool_arguments(arguments: Dictionary, tool_name: String = "") -> Dictionary:
	var result := {}
	if tool_name == AttachmentManager.NAME or tool_name in IsolatedJob.TOOL_NAMES: return {}
	if tool_name in ["inspect_mcp", "blender_workspace", "blender_session", "import_local_asset", "save_external_text"]:
		return result # External identities/URIs are not historical navigation.
	if tool_name == "inspect_animation":
		return preload("res://addons/orca/scripts/animation_inspector.gd").history_arguments(arguments)
	if tool_name in ["find_project_symbols", "find_symbol_references"]:
		for key in ["query", "symbol", "path"]:
			if typeof(arguments.get(key)) == TYPE_STRING:
				result[key] = str(arguments[key]).left(512 if key == "path" else 128)
		if typeof(arguments.get("kind")) == TYPE_STRING and arguments["kind"] in ["auto", "class", "function", "signal", "member", "constant", "enum"]:
			result["kind"] = arguments["kind"]
		if typeof(arguments.get("max_results")) in [TYPE_INT, TYPE_FLOAT]:
			var limit := float(arguments["max_results"])
			if is_finite(limit) and limit == floorf(limit):
				result["max_results"] = int(clampf(limit, 1, 100))
		if typeof(arguments.get("include_declarations")) == TYPE_BOOL:
			result["include_declarations"] = arguments["include_declarations"]
		return result
	if tool_name == "inspect_editor_scene":
		if typeof(arguments.get("scope")) == TYPE_STRING and str(arguments["scope"]) in ["selection", "scene", "subtree"]:
			result["scope"] = arguments["scope"]
		for key in ["node_path", "scene_path"]:
			if typeof(arguments.get(key)) == TYPE_STRING:
				result[key] = str(arguments[key]).left(512)
		for bounds in [["max_nodes", 1, 120], ["max_depth", 0, 16], ["max_properties_per_node", 0, 32]]:
			if typeof(arguments.get(bounds[0])) in [TYPE_INT, TYPE_FLOAT]:
				var limit := float(arguments[bounds[0]])
				if is_finite(limit) and limit == floorf(limit):
					result[bounds[0]] = int(clampf(limit, bounds[1], bounds[2]))
		if typeof(arguments.get("include_properties")) == TYPE_BOOL:
			result["include_properties"] = arguments["include_properties"]
		return result
	if tool_name in ["read_project_skill", "read_project_skill_file"]:
		if typeof(arguments.get("name")) == TYPE_STRING:
			result["name"] = str(arguments["name"]).left(128)
		if tool_name == "read_project_skill_file" and typeof(arguments.get("relative_path")) == TYPE_STRING: result["relative_path"] = str(arguments["relative_path"]).left(256)
		return result
	if tool_name == "inspect_godot_api":
		for key in ["class_name", "member_name"]:
			if typeof(arguments.get(key)) == TYPE_STRING:
				result[key] = str(arguments[key]).left(256)
		if typeof(arguments.get("member_kind")) == TYPE_STRING and str(arguments["member_kind"]) in ["auto", "method", "property", "signal", "constant", "enum"]:
			result["member_kind"] = arguments["member_kind"]
		if typeof(arguments.get("include_inherited")) == TYPE_BOOL:
			result["include_inherited"] = arguments["include_inherited"]
		return result
	if tool_name in ["read_gdscript_function", "discover_dependencies"]:
		return SessionStore.lookup_arguments(arguments, tool_name)
	if tool_name == "inspect_scene":
		for field in ["node_path", "property_filter"]:
			if typeof(arguments.get(field)) == TYPE_STRING: result[field] = str(arguments[field]).left(512 if field == "node_path" else 128)
		if typeof(arguments.get("scope")) == TYPE_STRING and arguments["scope"] in ["scene", "node", "subtree"]: result["scope"] = arguments["scope"]
		if typeof(arguments.get("max_depth")) in [TYPE_INT, TYPE_FLOAT] and is_finite(float(arguments["max_depth"])) and float(arguments["max_depth"]) == floorf(float(arguments["max_depth"])): result["max_depth"] = int(clampf(float(arguments["max_depth"]), 0, 16))
	if tool_name == "list_directory" and typeof(arguments.get("include_sidecars")) == TYPE_BOOL: result["include_sidecars"] = arguments["include_sidecars"]
	var keys := ["filepath", "path", "scene_path", "setting_path", "query", "pattern", "file_glob", "start_line", "end_line", "case_sensitive", "max_results", "include_properties", "max_nodes", "max_properties_per_node"]
	for key in keys:
		if arguments.has(key):
			result[key] = arguments[key]
	return result


func _update_tool_event(call_id: String, execution: Dictionary, duration_ms: int) -> void:
	if not _tool_event_indices.has(call_id):
		return
	var events: Array = _session.get("events", [])
	var index := int(_tool_event_indices[call_id])
	if index < 0 or index >= events.size():
		return
	var event: Dictionary = events[index]
	var outcome := str(execution.get("outcome", "failed"))
	event["outcome"] = outcome
	event["duration_ms"] = duration_ms
	var data: Dictionary = execution.get("data", {})
	var detail := SessionStore.activity_detail(event["name"], outcome)
	var has_detail: bool = not detail.is_empty() and data.get(detail) is bool and data[detail]
	if has_detail: event["activity_detail"] = detail
	if outcome == "failed" and AttachmentPaths.SceneProposal.PREPARATION_FAILURE_MESSAGES.has(data.get("scene_failure")):
		event["scene_operation"] = str(data.get("scene_operation", ""))
		event["scene_failure"] = data["scene_failure"]
		event["summary"] = AttachmentPaths.SceneProposal.PREPARATION_FAILURE_MESSAGES[data["scene_failure"]]
	elif has_detail:
		event["summary"] = {
			"confirmed_absent": "Historical inspection confirmed the removed node was absent from the editor. Recheck saved files separately.",
			"successful_retry": "The dependency lookup succeeded on retry. Inspect again for current references.",
			"unsupported_operation": "The saved scene operation was unsupported. No change was applied.",
		}[detail]
	elif event.get("name") == AttachmentManager.NAME:
		event["summary"] = AttachmentManager.EXPIRED_ERROR
	elif event.get("name") in IsolatedJob.TOOL_NAMES:
		event["summary"] = IsolatedJob.HISTORY_SUMMARY
	elif str(event.get("name", "")) in ["inspect_mcp", "blender_workspace", "blender_session"]:
		event["summary"] = "MCP inspection completed." if outcome == "completed" else "MCP inspection did not complete."
		if event["name"] == "blender_session": event["summary"] = "Live Blender operation completed." if outcome == "completed" else "Live Blender operation did not complete."
	elif str(event.get("name", "")) == "inspect_editor_scene":
		if outcome == "completed":
			var node_count := clampi(int(data.get("returned_node_count", 0)), 0, 120)
			var state_label := " with unsaved changes" if data.get("unsaved_changes", false) else ""
			var truncation_label := " (truncated)" if data.get("truncated", false) else ""
			event["summary"] = "Historical live-editor inspection: %d node(s)%s%s. Inspect again for current state." % [node_count, state_label, truncation_label]
		elif not data.get("missing_node", {}).is_empty():
			event["summary"] = "Historical inspection: no node existed at the exact path in the current editor scene."
		else:
			event["summary"] = "Live editor inspection did not complete."
	elif str(event.get("name", "")) in ["find_project_symbols", "find_symbol_references"] and outcome == "completed":
		event["summary"] = "Historical saved-code search: %d match(es)%s. Search again for current source." % [clampi(int(data.get("returned_match_count", 0)), 0, 100), " (incomplete)" if data.get("truncation", {}).get("truncated", false) else ""]
	elif str(event.get("name", "")) == "find_project_files" and outcome == "completed":
		event["summary"] = "Historical filename search: %d match(es). Search again for current files." % clampi(int(data.get("returned_match_count", 0)), 0, 100)
	elif str(event.get("name", "")) == "find_reference_assets":
		event["summary"] = str(data.get("history_summary", "Reference folders checked." if outcome == "completed" else "Reference search did not complete."))
	elif str(event.get("name", "")) == "run_configured_command":
		event["summary"] = str(execution.get("content", "The configured command did not complete."))
	elif str(event.get("name", "")) == LocalAssetImport.NAME and outcome == "no_changes":
		event["summary"] = str(execution["content"]).left(512)
	elif str(event.get("name", "")) == LocalAssetImport.NAME and outcome in ["asset_copied", "asset_partial", "applied_recovery"]:
		event["summary"] = {
			"asset_copied": "Copied; Godot import was not verified.",
			"asset_partial": "Some selected assets were not copied. See the import receipt.",
			"applied_recovery": "Asset copy completed with staging cleanup required.",
		}[outcome]
	elif str(event.get("name", "")) == "read_project_skill_file" and outcome == "completed":
		event["summary"] = "Historical skill supporting-file read. Load the skill again for current reference text."
	elif str(event.get("name", "")) == "verify_game_run" and outcome == "completed":
		event["summary"] = "Verification %s." % str(data.get("status", "unverified")).replace("_", " ")
		if data.get("status") in ["passed", "failed", "pending", "inconclusive", "unverified"]: event["verification_status"] = data["status"]
	elif str(event.get("name", "")) in ["run_current_scene", "run_main_scene", "stop_game"] and outcome == "completed":
		event["summary"] = "Game process: " + str(data.get("state", "updated")).replace("_", " ")
	elif event.get("name") == "propose_file_operation" and outcome == "blocked":
		event["summary"] = "File deletion was blocked before review. No project files were changed."
	else:
		if outcome in ["apply_recovery_required", "revert_recovery_required"]:
			event["summary"] = "Recovery required. See the associated change record."
		elif outcome in ["failed", "conflict"]:
			if data.get("change_phase") == "preparation":
				event["summary"] = "Change preparation failed before a proposal was applied."
			elif data.get("change_phase") == "decision":
				event["summary"] = "Change was not confirmed as applied. See the associated change record."
			else:
				event["summary"] = "Tool did not complete."
		elif outcome == "cancelled":
			event["summary"] = "Tool was cancelled."
		elif outcome == "rejected":
			event["summary"] = "Change rejected; not applied."
		elif outcome == "saved_editor":
			event["summary"] = "Applied and saved. Startup verification is separate."
		elif outcome in ["applied_recovery", "reverted_recovery"]:
			event["summary"] = "Completed with cleanup required."
		elif outcome == "applied_editor":
			event["summary"] = "Applied in the editor only; saving and startup verification are separate."
		else:
			event["summary"] = "Completed successfully."
	if data.has("open_path") and str(event.get("name", "")) != "read_project_skill_file":
		event["open_path"] = str(data.get("open_path", ""))
		event["open_line"] = maxi(1, int(data.get("open_line", 1)))
		event["open_column"] = maxi(1, int(data.get("open_column", 1)))
	var help_topic := str(data.get("help_topic", ""))
	if ToolActivityCard.is_safe_help_topic(help_topic):
		event["help_topic"] = help_topic
	events[index] = event
	_session["events"] = events


func _update_change_event(change_id: String, status: String, message: String = "") -> void:
	var events: Array = _session.get("events", [])
	for index in range(events.size() - 1, -1, -1):
		var event = events[index]
		if typeof(event) == TYPE_DICTIONARY and event.get("type") == "change" and (str(event.get("id", "")) == change_id or str(event.get("checkpoint_id", "")) == change_id):
			event["status"] = status
			if event.get("kind") == "external_text":
				event.erase("resolution_message")
			elif event.get("kind") == "local_asset":
				event["resolution_message"] = message.replace("\r", " ").replace("\t", " ").left(SessionStore.MAX_SUMMARY_CHARS)
			elif event.get("kind") == "project_files" or status in ["apply_recovery_required", "revert_recovery_required", "applied_editor", "saved_editor", "saved_closed", "save_observed_editor", "undone_editor", "reverted_editor", "editor_changed"] or (status == "failed" and event.get("kind") == "scene"):
				event["resolution_message"] = _persisted_recovery_message(message, 1536 if event.get("kind") == "project_files" else 512)
			else:
				event.erase("resolution_message")
			if event.get("kind") in ["local_asset", "project_files"] and agent_controller is AgentController:
				var paths = agent_controller._proposals.get(change_id, {}).get("changed_file_paths")
				if paths is Array: event["changed_file_paths"] = paths.duplicate()
			events[index] = event
			break
	_session["events"] = events


func _persisted_recovery_message(message: String, limit: int = 512) -> String:
	var project_root := ProjectSettings.globalize_path("res://")
	var sanitized := message.replace(project_root, "res://") if not project_root.is_empty() else message
	return sanitized.replace("\r", " ").replace("\n", " ").replace("\t", " ").left(limit)


func _update_staged_change_event(proposal: Dictionary) -> void:
	var events: Array = _session.get("events", [])
	for index in range(events.size() - 1, -1, -1):
		var event = events[index]
		if typeof(event) == TYPE_DICTIONARY and event.get("type") == "change" and str(event.get("id", "")) == str(proposal.get("id", "")):
			event["filepath"] = str(proposal.get("filepath", ""))
			event["summary"] = _proposal_summary(proposal)
			event["status"] = "pending"
			event["validation_message"] = str(proposal.get("validation", {}).get("message", ""))
			if proposal.has("_checkpoint_id"):
				event["checkpoint_id"] = proposal["_checkpoint_id"]
			else:
				event.erase("checkpoint_id")
			events[index] = event
			break
	_session["events"] = events


func _recount_changed_files() -> void:
	var changed: Dictionary = {}
	for event in _session.get("events", []):
		if not event is Dictionary or event.get("type") != "change" or event.get("kind") == "external_text":
			continue
		if event.has("changed_file_paths") and event.get("status") not in ["reverted", "reverted_recovery"]:
			for path in event["changed_file_paths"]: changed[path] = true
		elif event.get("status") in ["applied", "applied_recovery", "saved_editor", "saved_closed", "revert_failed"]:
			var path: String = event.get("filepath", "")
			if not path.is_empty() and not path.ends_with("/"): changed[path] = true
	_session["changed_file_count"] = changed.size()


func _rebuild_tool_event_indices() -> void:
	_tool_event_indices.clear()
	var events: Array = _session.get("events", [])
	for index in range(events.size()):
		var event = events[index]
		if typeof(event) == TYPE_DICTIONARY and event.get("type") == "tool":
			_tool_event_indices[str(event.get("id", ""))] = index


func _render_session_event(event: Dictionary) -> void:
	match str(event.get("type", "")):
		"startup_check":
			_close_active_tool_group()
			var card := StartupCheckCard.new()
			chat_feed.add_child(card)
			card.configure(event, true)
		"message":
			var kind := str(event.get("kind", "status"))
			var color := Color(0.5, 0.53, 0.58)
			if kind == "user":
				color = Color.LIGHT_SKY_BLUE
			elif kind == "assistant":
				color = _assistant_color_for_mode(int(event.get("mode", AgentController.AgentMode.BUILD)))
			elif kind == "error":
				color = Color.INDIAN_RED
			var sender := str(event.get("sender", ""))
			var text := str(event.get("text", ""))
			var completion := str(event.get("completion", "complete"))
			var attribution := ResponseAttribution.sanitize(event.get("attribution", {})) if kind == "assistant" else {}
			if not attribution.is_empty():
				color = _assistant_color_for_mode(attribution["mode"])
			if kind == "assistant" and completion in ["complete", "tool_preface"]:
				_add_final_assistant_message(sender, text, color, attribution, event)
			else:
				var label := _add_message(sender, text, color, kind, event)
				if kind == "assistant":
					_set_response_footer(_response_panel(label), attribution)
				if kind == "user":
					_add_message_images(label, event.get("images", []))
					_add_message_script_references(label, event.get("script_references", []) + event.get("text_attachments", []) + event.get(FileReferences.FIELD, []))
		"tool":
			var tool_name := str(event.get("name", ""))
			var call_id := str(event.get("id", ""))
			var card
			if GROUPABLE_TOOL_NAMES.has(tool_name):
				card = _add_grouped_tool_card(call_id, tool_name, event.get("arguments", {}))
			else:
				_close_active_tool_group()
				card = ToolActivityCard.new()
				chat_feed.add_child(card)
				card.configure(tool_name, event.get("arguments", {}))
				card.open_requested.connect(_on_open_file_requested)
				card.help_requested.connect(_on_help_requested)
			var outcome := str(event.get("outcome", "interrupted"))
			if outcome in CardHeader.ACTIVITY_BADGES: outcome = "failed"
			if outcome == "running":
				outcome = "interrupted"
			var summary := str(event.get("summary", ""))
			# Older imports used this generic receipt for unverified and partial
			# copies as well. Their per-file evidence remains on the change record.
			if tool_name == LocalAssetImport.NAME and outcome == "applied_recovery" and summary == "Completed with cleanup required.":
				outcome = "asset_copied"
				summary = "See the associated import receipt for per-file details."
			var data := {}
			if tool_name == "verify_game_run" and event.get("verification_status") in ["passed", "failed", "pending", "inconclusive", "unverified"]:
				data["status"] = event["verification_status"]
			if not str(event.get("open_path", "")).is_empty():
				data = {"open_path": str(event.get("open_path", "")), "open_line": int(event.get("open_line", 1)), "open_column": int(event.get("open_column", 1))}
			var detail := SessionStore.activity_detail(tool_name, outcome)
			if not detail.is_empty() and event.get("activity_detail") == detail:
				data[detail] = true
			for field in ["scene_operation", "scene_failure"]:
				if event.has(field): data[field] = event[field]
			if ToolActivityCard.is_safe_help_topic(str(event.get("help_topic", ""))):
				data["help_topic"] = str(event.get("help_topic", ""))
			var execution := {"content": summary, "outcome": outcome, "data": data}
			if GROUPABLE_TOOL_NAMES.has(tool_name):
				_active_tool_group.complete_tool(call_id, execution, int(event.get("duration_ms", 0)))
			else:
				card.complete(execution, int(event.get("duration_ms", 0)))
		"change":
			_close_active_tool_group()
			if _render_script_checkpoint(str(event.get("checkpoint_id", ""))):
				return
			var filepath := str(event.get("filepath", ""))
			var status := str(event.get("status", "unknown"))
			var resolution_message := str(event.get("resolution_message", ""))
			if event.get("kind") == "project_files":
				_add_message("Project files", str(event.get("summary", filepath)) + "\n" + (resolution_message if not resolution_message.is_empty() else status), Color(0.62, 0.78, 0.68), "status")
				return
			if event.get("kind") == "local_asset":
				_add_message("Import local asset", resolution_message if not resolution_message.is_empty() else filepath, Color(0.62, 0.78, 0.68), "status")
				return
			if event.get("kind") == "external_text":
				var outcome := {
					"applied": "Saved", "applied_recovery": "Saved; check cleanup",
					"apply_recovery_required": "Save not confirmed", "pending": "Interrupted",
				}.get(status, status.replace("_", " ").capitalize()) as String
				_add_message("Save outside project", outcome, Color(0.62, 0.78, 0.68), "status")
				return
			var summary := "%s\n+%d  -%d · %s" % [filepath, int(event.get("additions", 0)), int(event.get("deletions", 0)), status.replace("_", " ").capitalize()]
			if not resolution_message.is_empty():
				summary += "\n" + resolution_message
			_add_message("Change", summary, Color(0.62, 0.78, 0.68), "status")


func _render_script_checkpoint(checkpoint_id: String) -> bool:
	if checkpoint_id.is_empty() or agent_controller == null or not agent_controller.has_method("recovered_script_change"):
		return false
	if _change_cards.has(checkpoint_id):
		return true
	var proposal: Dictionary = agent_controller.recovered_script_change(checkpoint_id)
	if proposal.is_empty():
		return false
	# Checkpoints may outlive compacted visible events. Their review cards still
	# count as conversation content, rather than an empty-state permission prompt.
	empty_state.hide()
	_sync_edit_permission_ui()
	var card := ChangeCard.new()
	chat_feed.add_child(card)
	card.configure(proposal)
	card.set_status(str(proposal["status"]), "Restored script-change checkpoint. Changes are never replayed. Revert rechecks current disk and editor state.")
	card.set_revert_available(not _request_active and agent_controller.get_mode() == AgentController.AgentMode.BUILD)
	card.action_requested.connect(_on_change_action_requested.bind(-1))
	card.open_requested.connect(_on_open_file_requested)
	_change_cards[checkpoint_id] = card
	return true


func _clear_chat_feed() -> void:
	_following_latest = true
	_scroll_follow_frames = 0
	set_process(false)
	_view_latest_button.hide()
	_pause_support_reminder()
	_dismiss_connection_setup(false)
	_close_active_tool_group()
	_tool_groups_by_call_id.clear()
	_change_origin_turns.clear()
	_cleanup_activity_cards.clear()
	for child in chat_feed.get_children():
		if child != empty_state:
			child.queue_free()
	empty_state.visible = _session.get("events", []).is_empty()


func _add_grouped_tool_card(call_id: String, tool_name: String, arguments: Dictionary):
	# Older saved sessions can contain consecutive calls with the same ID.
	if is_instance_valid(_active_tool_group) and _active_tool_group.get_card(call_id) != null:
		_close_active_tool_group()
	if _active_tool_group == null or not is_instance_valid(_active_tool_group) or not _active_tool_group.can_append():
		_active_tool_group = ToolActivityGroup.new()
		chat_feed.add_child(_active_tool_group)
		_active_tool_group.open_requested.connect(_on_open_file_requested)
		_active_tool_group.help_requested.connect(_on_help_requested)
	return _active_tool_group.add_tool(call_id, tool_name, arguments)


func _close_active_tool_group() -> void:
	if _active_tool_group != null and is_instance_valid(_active_tool_group):
		_active_tool_group.close_for_appends()
	_active_tool_group = null


func _session_title(prompt: String) -> String:
	var title := prompt.replace("\n", " ").strip_edges()
	return title.left(64) + ("..." if title.length() > 64 else "")


func _show_storage_cleanup_warning(result: Dictionary) -> void:
	if bool(result.get("cleanup_complete", true)):
		return
	var message := str(result.get("error", "Some local session files could not be removed."))
	print("Orca session cleanup warning: ", message)
	if main_content.visible:
		_add_message("Storage Warning", message, Color(0.78, 0.64, 0.36), "status")


func _sync_session_usage(summary: Dictionary) -> void:
	_last_usage_summary = summary.duplicate(true)
	var context_tokens := int(summary.get("context_tokens", 0))
	var context_limit := int(summary.get("context_limit", 0))
	var completed_requests := int(summary.get("completed_requests", 0))
	var usage_complete := bool(summary.get("usage_complete", true))
	if context_tokens > 0 or completed_requests == 0:
		var parts: Array = [["Context %s", [_format_token_count(context_tokens)]]]
		if context_limit > 0:
			parts.append([" / %s", [_format_token_count(context_limit)]])
		Localization.bind_parts(context_label, &"text", parts)
	else:
		context_label.text = "Context --"
	var request_budget: Dictionary = summary.get("request_budget", {})
	if not request_budget.is_empty() and (request_budget.get("active", false) or request_budget.get("status") == "blocked"):
		var parts: Array = [["Request ~%s", [_format_token_count(int(request_budget.get("estimated_tokens", 0)))]]]
		if int(request_budget.get("context_limit", 0)) > 0:
			parts.append([" / %s", [_format_token_count(int(request_budget["context_limit"]))]])
		Localization.bind_parts(context_label, &"text", parts)
	var total_tokens := int(summary.get("input_tokens", 0)) + int(summary.get("output_tokens", 0))
	var tooltip_parts: Array = [[
		"Latest completed request (provider-reported): %s%s\nSession input: %s\nSession output: %s\nCached input: %s\nUsage reporting: %s",
		[
			_format_token_count(context_tokens),
			" / " + _format_token_count(context_limit) if context_limit > 0 else "",
			_format_token_count(int(summary.get("input_tokens", 0))),
			_format_token_count(int(summary.get("output_tokens", 0))),
			_format_token_count(int(summary.get("cached_tokens", 0))),
			Localization.source("complete" if usage_complete else "partial or unavailable")
		]
	]]
	if not request_budget.is_empty():
		tooltip_parts.append(["\n\nLocal request estimate: %d tokens (%s).\nSafe input budget: %d of %d tokens.\nReserved output: %d; future tool result: %d.\nIncludes request instructions, tool schemas/results, image reserves and private continuation when applicable. This estimate is separate from provider-reported usage and billing reservations.", [int(request_budget.get("estimated_tokens", 0)), Localization.source(str(request_budget.get("status", "prepared"))), int(request_budget.get("input_budget", 0)), int(request_budget.get("context_limit", 0)), int(request_budget.get("output_reserve", 0)), int(request_budget.get("tool_reserve", 0))]])
		if request_budget.get("evidence_tools_only", false):
			tooltip_parts.append(["\n\nContext pressure limited this turn to evidence tools. Start a new turn for project changes.", []])
		var pressure: Dictionary = request_budget.get("context_pressure", {})
		if not pressure.is_empty():
			tooltip_parts.append(["\n\nTool continuation stopped locally: estimate %d tokens exceeded safe input %d of %d. Reserved output: %d; future tool result: %d. The latest provider usage is a separate measurement.", [int(pressure.get("estimated_tokens", 0)), int(pressure.get("input_budget", 0)), int(pressure.get("context_limit", 0)), int(pressure.get("output_reserve", 0)), int(pressure.get("tool_reserve", 0))]])
	Localization.bind_parts(context_label, &"tooltip_text", tooltip_parts)
	if bool(summary.get("cost_available", false)):
		Localization.bind(cost_label, &"text", "Cost $%.4f", [float(summary.get("cost_usd", 0.0))])
	else:
		cost_label.text = "Cost --"
	var cost_source := "estimated from public model pricing" if bool(summary.get("cost_estimated", false)) else "reported by the provider"
	Localization.bind(cost_label, &"tooltip_text",
		"Session cost: %s\nModel: %s\nBillable tokens reported: %s\nCost source: %s.",
		["$%.4f" % float(summary.get("cost_usd", 0.0)) if bool(summary.get("cost_available", false)) else "--", str(summary.get("model", "")), _format_token_count(total_tokens), Localization.source(cost_source)]
	)


func _sync_metrics_visibility() -> void:
	var show_metrics: bool = _has_session_content or _request_active or _last_usage_summary.get("request_budget", {}).get("status") == "blocked"
	metrics_row.visible = show_metrics
	header_separator.visible = show_metrics
	_sync_edit_permission_ui()


func _format_token_count(tokens: int) -> String:
	if tokens >= 1000000:
		return "%.2fM" % (tokens / 1000000.0)
	if tokens >= 1000:
		return "%.1fk" % (tokens / 1000.0)
	return str(tokens)


func _on_dock_resized() -> void:
	_sync_localized_empty_state()
	_queue_prompt_height_sync()
	_position_connection_overlay()
	call_deferred("_position_support_overlay")
	if mode_overlay.visible:
		call_deferred("_position_mode_menu")


func _sync_localized_empty_state() -> void:
	if empty_title == null or chat_scroll == null:
		return
	var localized := Localization.language() != "en"
	empty_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if localized else TextServer.AUTOWRAP_OFF
	empty_content.custom_minimum_size.x = maxf(0, chat_scroll.size.x - UiMetrics.scaled(12)) if localized else 0.0


func _unhandled_key_input(event: InputEvent) -> void:
	if _support_card != null and _support_card.visible and event.is_action_pressed("ui_cancel"):
		_on_support_dismiss_requested(false)
		get_viewport().set_input_as_handled()
		return
	if _connection_overlay != null and _connection_overlay.visible and event.is_action_pressed("ui_cancel"):
		_dismiss_connection_setup()
		get_viewport().set_input_as_handled()
		return
	if mode_overlay.visible and event.is_action_pressed("ui_cancel"):
		_hide_mode_menu()
		get_viewport().set_input_as_handled()


func _assistant_color() -> Color:
	return _assistant_color_for_mode(agent_controller.get_mode() if agent_controller != null else AgentController.AgentMode.BUILD)


func _assistant_color_for_mode(mode: int) -> Color:
	if mode == AgentController.AgentMode.PLAN:
		return Color(1.0, 0.62, 0.25)
	return Color.LIGHT_GREEN


func _add_message(sender: String, message: String, color: Color, kind: String, event: Dictionary = {}) -> RichTextLabel:
	_close_active_tool_group()
	if empty_state != null:
		empty_state.hide()
	_sync_edit_permission_ui()
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var style := StyleBoxFlat.new()
	style.bg_color = _message_background(kind)
	style.set_corner_radius_all(UiMetrics.scaled_int(6))
	style.set_content_margin_all(UiMetrics.scaled(8))
	panel.add_theme_stylebox_override("panel", style)
	chat_feed.add_child(panel)

	var label := _create_message_text_label()
	if kind in ["user", "assistant"]:
		var content := VBoxContainer.new()
		content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		content.add_theme_constant_override("separation", UiMetrics.scaled_int(4))
		panel.add_child(content)
		# Move the text label's panel style to the common header/body surface so
		# the time shares the message inset without adding another padded row.
		var surface := PanelContainer.new()
		surface.add_theme_stylebox_override("panel", get_theme_stylebox("normal", "RichTextLabel"))
		content.add_child(surface)
		var message_content := VBoxContainer.new()
		message_content.add_theme_constant_override("separation", UiMetrics.scaled_int(4))
		surface.add_child(message_content)
		_add_message_header(message_content, sender, color)
		message_content.add_child(label)
		label.add_theme_stylebox_override("normal", _message_content_style)
		_set_message_body(label, message)
		_set_message_timestamp(message_content, event)
	else:
		panel.add_child(label)
		_set_notice_body(label, sender, message, color)
	_scroll_to_bottom()
	return label


func _add_message_header(content: VBoxContainer, sender: String, color: Color) -> void:
	var heading := HBoxContainer.new()
	heading.name = "MessageHeader"
	heading.add_theme_constant_override("separation", UiMetrics.scaled_int(8))
	content.add_child(heading)
	var speaker := Label.new()
	speaker.name = "Speaker"
	speaker.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	speaker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	speaker.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	speaker.add_theme_stylebox_override("normal", _message_content_style)
	speaker.add_theme_font_override("font", get_theme_font("bold_font", "RichTextLabel"))
	speaker.add_theme_font_size_override("font_size", _body_font_size)
	heading.add_child(speaker)
	_set_message_speaker(content, sender, color)
	heading.visible = not sender.is_empty()


func _set_message_speaker(content: VBoxContainer, sender: String, color: Color) -> void:
	var speaker := content.get_node("MessageHeader/Speaker") as Label
	var caption = Localization.source(sender) if sender in ["User", "Orca (incomplete)"] else sender
	Localization.bind(speaker, &"text", "%s" if sender.is_empty() else "%s:", [caption])
	speaker.add_theme_color_override("font_color", color)


func _set_message_timestamp(content: VBoxContainer, event: Dictionary) -> void:
	var recorded := SessionStore.sanitize_message_time(event)
	if recorded.is_empty():
		return
	var has_local_offset := recorded.has("utc_offset_minutes")
	var offset_minutes := int(recorded.get("utc_offset_minutes", 0))
	var seconds := int(recorded["timestamp"]) + offset_minutes * 60
	var date_and_time := Time.get_datetime_string_from_unix_time(seconds, true)
	var zone := "UTC" + Time.get_offset_string_from_offset_minutes(offset_minutes) if offset_minutes != 0 else "UTC"
	var clock := MessageTimestamp.new()
	clock.name = "Timestamp"
	clock.self_modulate.a = 0.0
	clock.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	clock.text = date_and_time.get_slice(" ", 1).left(5) + ("" if has_local_offset else " UTC")
	clock.tooltip_text = "%s %s" % [date_and_time, zone]
	clock.accessibility_name = clock.tooltip_text
	clock.focus_mode = Control.FOCUS_ACCESSIBILITY
	clock.mouse_filter = Control.MOUSE_FILTER_PASS
	clock.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	clock.add_theme_stylebox_override("normal", _message_content_style)
	clock.add_theme_font_size_override("font_size", maxi(_meta_font_size - 1, 11))
	clock.add_theme_color_override("font_color", Color(0.55, 0.59, 0.66))
	var heading := content.get_node("MessageHeader") as HBoxContainer
	heading.add_child(clock)
	heading.show()
	# The body, attachments and footer finish assembling after the header.
	clock.watch_card.call_deferred(_response_panel(content))


func _set_message_body(label: RichTextLabel, message: String) -> void:
	label.text = _parse_markdown_to_bbcode(message)
	_queue_message_label_fit(label)


func _set_notice_body(label: RichTextLabel, sender: String, message: String, color: Color) -> void:
	var body := Localization.source(_parse_markdown_to_bbcode(message))
	if sender.is_empty():
		Localization.bind(label, &"text", "[color=#%s]%s[/color]", [color.to_html(false), body])
	else:
		Localization.bind(label, &"text", "[b][color=#%s]%s:[/color][/b]\n%s", [color.to_html(false), Localization.source(_escape_bbcode(sender)) if sender in ["User", "Attachments", "System Error", "Storage Warning", "Recovery storage", "Recovery Ready", "History", "Change", "Script edits", "Save outside project", "Project files", "Import local asset", "Orca (incomplete)"] else _escape_bbcode(sender), body])
	_queue_message_label_fit(label)


func _add_final_assistant_message(sender: String, message: String, color: Color, attribution: Dictionary = {}, event: Dictionary = {}) -> void:
	var response_attribution := ResponseAttribution.sanitize(attribution)
	if not response_attribution.is_empty():
		color = _assistant_color_for_mode(response_attribution["mode"])
	var label := _add_message(sender, message, color, "assistant")
	_finalize_assistant_message(label, sender, message, color, response_attribution, event)


func _finalize_assistant_message(label: RichTextLabel, sender: String, message: String, color: Color, attribution: Dictionary, event: Dictionary) -> void:
	if not is_instance_valid(label):
		return
	var content := label.get_parent() as VBoxContainer
	var panel := _response_panel(label)
	_set_message_speaker(content, sender, color)
	_set_message_timestamp(content, event)
	var blocks := _split_final_message_blocks(message)
	if not blocks.any(func(block: Dictionary): return block.get("type") != "text"):
		_set_message_body(label, message)
		_set_response_footer(panel, attribution)
		return
	content.remove_child(label)
	label.queue_free()
	content.add_theme_constant_override("separation", UiMetrics.scaled_int(8))
	for block in blocks:
		if block.get("type") == "code":
			_add_code_block(content, str(block.get("language", "")), str(block.get("text", "")))
		elif block.get("type") == "table":
			var table := _create_message_text_label()
			table.add_theme_stylebox_override("normal", _message_content_style)
			table.set_meta("orca_markdown_table", block)
			table.add_theme_constant_override("table_h_separation", UiMetrics.scaled_int(12))
			table.add_theme_constant_override("table_v_separation", UiMetrics.scaled_int(6))
			content.add_child(table)
			_queue_message_label_fit(table)
		elif not str(block.get("text", "")).is_empty():
			var prose := _create_message_text_label()
			prose.add_theme_stylebox_override("normal", _message_content_style)
			prose.text = _parse_markdown_to_bbcode(str(block.get("text", "")))
			content.add_child(prose)
			_queue_message_label_fit(prose)
	_set_response_footer(panel, attribution)
	_scroll_to_bottom()


func _response_panel(control: Control) -> PanelContainer:
	var ancestor: Node = control.get_parent()
	while ancestor != null and ancestor.get_parent() != chat_feed:
		ancestor = ancestor.get_parent()
	return ancestor as PanelContainer


func _set_response_footer(panel: PanelContainer, raw_attribution: Dictionary) -> void:
	if panel == null:
		return
	var attribution := ResponseAttribution.sanitize(raw_attribution)
	var content := panel.get_child(0) as VBoxContainer
	for child in content.get_children():
		if child.has_meta("orca_response_footer"):
			content.remove_child(child)
			child.queue_free()
	if attribution.is_empty():
		return
	var footer := MarginContainer.new()
	footer.set_meta("orca_response_footer", true)
	footer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_theme_constant_override("margin_top", maxi(0, UiMetrics.scaled_int(8) - content.get_theme_constant("separation")))
	for edge in ["left", "right", "bottom"]:
		footer.add_theme_constant_override("margin_" + edge, 0)
	content.add_child(footer)
	var row := HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", UiMetrics.scaled_int(12))
	footer.add_child(row)
	var model := Label.new()
	model.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	model.set_meta("orca_response_model", true)
	model.text = attribution["model"]
	model.tooltip_text = attribution["model"]
	model.mouse_filter = Control.MOUSE_FILTER_PASS
	model.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	model.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	model.max_lines_visible = 2
	model.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	model.add_theme_font_size_override("font_size", _meta_font_size)
	model.add_theme_color_override("font_color", Color(0.62, 0.65, 0.7))
	row.add_child(model)
	var mode := Label.new()
	mode.set_meta("orca_response_mode", true)
	mode.text = "Plan" if attribution["mode"] == AgentController.AgentMode.PLAN else "Work"
	mode.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	mode.add_theme_font_size_override("font_size", _meta_font_size)
	mode.add_theme_color_override("font_color", _assistant_color_for_mode(attribution["mode"]))
	row.add_child(mode)
	_scroll_to_bottom()


func _create_message_text_label() -> RichTextLabel:
	var label := RichTextLabel.new()
	label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	label.set_meta("orca_message_text", true)
	label.bbcode_enabled = true
	label.fit_content = false
	label.selection_enabled = true
	label.scroll_active = false
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size = Vector2(0, 1)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.add_theme_font_size_override("normal_font_size", _body_font_size)
	label.add_theme_constant_override("line_separation", UiMetrics.scaled_int(4))
	label.resized.connect(_queue_message_label_fit.bind(label))
	return label


func _add_code_block(parent: VBoxContainer, language: String, code: String) -> void:
	var card := PanelContainer.new()
	card.set_meta("orca_code_block", true)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.045, 0.05, 0.06, 0.9)
	style.border_color = Color(0.2, 0.22, 0.25, 0.8)
	style.set_border_width_all(UiMetrics.scaled_int(1))
	style.set_corner_radius_all(UiMetrics.scaled_int(6))
	style.set_content_margin_all(UiMetrics.scaled(7))
	card.add_theme_stylebox_override("panel", style)
	parent.add_child(card)

	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", UiMetrics.scaled_int(4))
	card.add_child(column)
	var header := HBoxContainer.new()
	header.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_child(header)
	var language_label := Label.new()
	if not language.strip_edges().is_empty():
		language_label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	language_label.set_meta("orca_code_language", true)
	language_label.text = _display_code_language(language)
	language_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	language_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	language_label.add_theme_font_size_override("font_size", _meta_font_size)
	language_label.add_theme_color_override("font_color", Color(0.55, 0.59, 0.66))
	header.add_child(language_label)
	var copy_button := Button.new()
	copy_button.set_meta("orca_copy_button", true)
	copy_button.text = "Copy"
	copy_button.flat = true
	copy_button.focus_mode = Control.FOCUS_NONE
	copy_button.tooltip_text = "Copy code"
	copy_button.add_theme_font_size_override("font_size", _meta_font_size)
	copy_button.pressed.connect(_copy_code.bind(code))
	header.add_child(copy_button)

	var editor := CodeEdit.new()
	editor.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	editor.set_meta("orca_code_editor", true)
	editor.set_meta("orca_code_language", language.strip_edges().to_lower())
	editor.text = code
	editor.editable = false
	editor.context_menu_enabled = true
	editor.selecting_enabled = true
	editor.gutters_draw_line_numbers = editor.get_line_count() > 1
	editor.wrap_mode = TextEdit.LINE_WRAPPING_NONE
	editor.scroll_fit_content_height = false
	editor.scroll_past_end_of_file = false
	editor.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	editor.add_theme_font_size_override("font_size", _body_font_size)
	if Engine.is_editor_hint() and _is_gdscript_language(language):
		editor.syntax_highlighter = GDScriptSyntaxHighlighter.new()
	column.add_child(editor)
	call_deferred("_sync_code_edit_height", editor)


func _sync_code_edit_height(editor: CodeEdit) -> void:
	if not is_instance_valid(editor):
		return
	var visible_lines := clampi(editor.get_line_count(), CODE_MIN_VISIBLE_LINES, CODE_MAX_VISIBLE_LINES)
	var line_height := editor.get_line_height()
	if line_height <= 0:
		line_height = _body_font_size + 6
	var style := editor.get_theme_stylebox("normal")
	editor.custom_minimum_size.y = ceilf(visible_lines * line_height + style.get_minimum_size().y)


func _copy_code(code: String) -> void:
	DisplayServer.clipboard_set(code)


func _display_code_language(language: String) -> String:
	var normalized := language.strip_edges().to_lower()
	if _is_gdscript_language(normalized):
		return "GDScript"
	if normalized.is_empty():
		return "Code"
	return language.strip_edges().left(40)


func _is_gdscript_language(language: String) -> bool:
	return language.strip_edges().to_lower() in ["gd", "gdscript", "gd-script"]


func _queue_message_label_fit(label: RichTextLabel) -> void:
	if not is_instance_valid(label) or label.has_meta("fit_queued"):
		return
	label.set_meta("fit_queued", true)
	call_deferred("_fit_queued_message_label", weakref(label))


func _fit_queued_message_label(reference: WeakRef) -> void:
	_fit_message_label(reference.get_ref() as RichTextLabel)


func _fit_message_label(label: RichTextLabel) -> void:
	if not is_instance_valid(label):
		return
	label.remove_meta("fit_queued")
	if label.has_meta("orca_markdown_table"): _layout_message_table(label)
	var label_style := label.get_theme_stylebox("normal")
	var required_height := maxf(1.0, ceilf(label.get_content_height() + label_style.get_minimum_size().y))
	if not is_equal_approx(label.custom_minimum_size.y, required_height):
		label.custom_minimum_size.y = required_height


func _layout_message_table(label: RichTextLabel) -> void:
	var table: Dictionary = label.get_meta("orca_markdown_table")
	var headers: Array = table["headers"]
	var rows: Array = table["rows"]
	var font := label.get_theme_font("bold_font")
	var font_size := label.get_theme_font_size("bold_font_size")
	var min_width := float(label.get_theme_constant("table_h_separation") * headers.size())
	for header in headers:
		min_width += maxf(font_size * 7.0, minf(font_size * 15.0, font.get_string_size(header, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x))
	var grid := label.size.x >= min_width or rows.is_empty()
	if label.has_meta("orca_table_grid") and label.get_meta("orca_table_grid") == grid: return
	label.set_meta("orca_table_grid", grid)
	var text := PackedStringArray()
	if grid:
		text.append("[table=%d]" % headers.size())
		for header in headers:
			text.append("[cell expand=1][b]%s[/b][/cell]" % _parse_markdown_to_bbcode(header))
		for row in rows:
			for index in range(headers.size()):
				var alignment: String = table["align"][index]
				var value := _parse_markdown_to_bbcode(row[index])
				if alignment != "left": value = "[%s]%s[/%s]" % [alignment, value, alignment]
				text.append("[cell expand=1]%s[/cell]" % value)
		text.append("[/table]")
		label.text = "".join(text)
	else:
		for row in rows:
			var fields := PackedStringArray()
			for index in range(headers.size()):
				var header := _parse_markdown_to_bbcode(headers[index])
				var value := _parse_markdown_to_bbcode(row[index])
				fields.append(value if header.is_empty() else "[b]%s:[/b] %s" % [header, value])
			text.append("\n".join(fields))
		label.text = "\n\n".join(text)


func _message_background(kind: String) -> Color:
	match kind:
		"user":
			return Color(0.09, 0.16, 0.22, 0.8)
		"error":
			return Color(0.24, 0.1, 0.11, 0.75)
		"status":
			return Color(0.1, 0.105, 0.115, 0.65)
		_:
			return Color(0.08, 0.085, 0.095, 0.55)


func _show_working_indicator(status: String) -> void:
	if _transient_card != null and is_instance_valid(_transient_card) and _transient_card.has_meta("orca_working_indicator"):
		if _working_status_label != null and is_instance_valid(_working_status_label):
			_working_status_label.text = status
		return
	_remove_transient_card()
	_close_active_tool_group()
	if empty_state != null:
		empty_state.hide()

	var panel := PanelContainer.new()
	panel.set_meta("orca_working_indicator", true)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = _message_background("status")
	var accent := _assistant_color()
	panel_style.border_color = Color(accent.r, accent.g, accent.b, 0.28)
	panel_style.set_border_width_all(UiMetrics.scaled_int(1))
	panel_style.set_corner_radius_all(UiMetrics.scaled_int(6))
	panel_style.set_content_margin_all(UiMetrics.scaled(8))
	panel.add_theme_stylebox_override("panel", panel_style)
	chat_feed.add_child(panel)

	var content := VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", UiMetrics.scaled_int(5))
	panel.add_child(content)
	var heading := _create_message_text_label()
	heading.text = "[b][color=#%s]Orca:[/color][/b]" % accent.to_html(false)
	content.add_child(heading)
	_queue_message_label_fit(heading)

	var row := HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.alignment = BoxContainer.ALIGNMENT_BEGIN
	row.add_theme_constant_override("separation", UiMetrics.scaled_int(10))
	content.add_child(row)
	_working_status_label = Label.new()
	_working_status_label.set_meta("orca_working_status", true)
	_working_status_label.text = status
	_working_status_label.add_theme_font_size_override("font_size", _body_font_size)
	_working_status_label.add_theme_color_override("font_color", Color(0.68, 0.71, 0.76))
	row.add_child(_working_status_label)

	var square_row := HBoxContainer.new()
	square_row.set_meta("orca_working_squares", true)
	square_row.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	square_row.add_theme_constant_override("separation", UiMetrics.scaled_int(4))
	row.add_child(square_row)
	_working_squares.clear()
	for index in range(WORKING_SQUARE_COUNT):
		var square := Panel.new()
		square.set_meta("orca_working_square", index)
		var square_size := UiMetrics.scaled(7)
		square.custom_minimum_size = Vector2(square_size, square_size)
		square.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		square.mouse_filter = Control.MOUSE_FILTER_IGNORE
		square.pivot_offset = Vector2.ONE * square_size * 0.5
		var square_style := StyleBoxFlat.new()
		square_style.set_corner_radius_all(UiMetrics.scaled_int(1))
		square.add_theme_stylebox_override("panel", square_style)
		square_row.add_child(square)
		_working_squares.append(square)

	_working_timer = Timer.new()
	_working_timer.wait_time = WORKING_ANIMATION_INTERVAL
	_working_timer.timeout.connect(_advance_working_animation)
	panel.add_child(_working_timer)
	_working_phase = -1
	_transient_card = panel
	_advance_working_animation()
	_working_timer.start()
	_scroll_to_bottom()


func _advance_working_animation() -> void:
	if _transient_card == null or not is_instance_valid(_transient_card):
		return
	_working_phase = (_working_phase + 1) % WORKING_ANIMATION_PHASES
	var palette := _working_palette()
	for index in range(mini(_working_squares.size(), palette.size())):
		var square := _working_squares[index]
		if not is_instance_valid(square):
			continue
		var lit := false
		var active := false
		var crest := _working_phase == 5
		if _working_phase <= 4:
			lit = index <= _working_phase
			active = index == _working_phase
		elif _working_phase <= 9:
			var threshold := _working_phase - 5
			lit = index >= threshold
			active = index == threshold
		var color: Color = palette[index]
		color.a = 0.92 if crest else 1.0 if active else 0.66 if lit else 0.18
		var style := square.get_theme_stylebox("panel") as StyleBoxFlat
		if style != null:
			style.bg_color = color
		var target_scale := 1.08 if crest else 1.24 if active else 1.0 if lit else 0.82
		square.scale = Vector2.ONE * target_scale


func _working_palette() -> Array[Color]:
	if agent_controller != null and agent_controller.get_mode() == AgentController.AgentMode.PLAN:
		return [Color("b96a32"), Color("df853a"), Color("f2a348"), Color("f5bc63"), Color("ffd58a")]
	return [Color("3a78b8"), Color("71b5e6"), Color("62d6d2"), Color("74deb3"), Color("8fe39a")]


func _remove_transient_card() -> void:
	if _working_timer != null and is_instance_valid(_working_timer):
		_working_timer.stop()
	if _transient_card != null and is_instance_valid(_transient_card):
		_transient_card.queue_free()
	_transient_card = null
	_working_timer = null
	_working_status_label = null
	_working_squares.clear()
	_working_phase = -1


func _setup_chat_scroll() -> void:
	# The button's Node2D parent stays out of the ScrollContainer's layout while
	# leaving wheel events free to bubble up to the native scroll handler.
	_chat_scroll_end = _chat_scroll_bar.max_value - _chat_scroll_bar.page
	_chat_scroll_bar.value_changed.connect(_on_chat_scroll_moved)
	_chat_scroll_bar.changed.connect(_on_chat_scroll_range_changed)
	_chat_scroll_bar.item_rect_changed.connect(_update_view_latest_button)
	chat_scroll.item_rect_changed.connect(_update_view_latest_button)
	chat_scroll.visibility_changed.connect(_update_view_latest_button)
	mode_overlay.visibility_changed.connect(_update_view_latest_button)
	_view_latest_button.minimum_size_changed.connect(_update_view_latest_button)
	_view_latest_button.theme_changed.connect(_update_view_latest_button, CONNECT_DEFERRED)
	_view_latest_button.pressed.connect(_on_view_latest_pressed)


func _on_chat_scroll_moved(value: float) -> void:
	# Godot can clamp the value before emitting the new range. A clamp during
	# layout must not change whether the reader is following the conversation.
	if empty_state.visible or _chat_scroll_end != _chat_scroll_bar.max_value - _chat_scroll_bar.page:
		return
	_following_latest = value >= _chat_scroll_end - SCROLL_BOTTOM_EPSILON
	if not _following_latest:
		_scroll_follow_frames = 0
		set_process(false)
	_update_view_latest_button()


func _on_chat_scroll_range_changed() -> void:
	_chat_scroll_end = _chat_scroll_bar.max_value - _chat_scroll_bar.page
	if not empty_state.visible and _chat_scroll_bar.value < _chat_scroll_end:
		_scroll_to_bottom()
	_update_view_latest_button()


func _update_view_latest_button() -> void:
	if (_following_latest or _chat_scroll_bar.value >= _chat_scroll_end - SCROLL_BOTTOM_EPSILON
			or empty_state.visible or not chat_scroll.is_visible_in_tree() or mode_overlay.visible
			or (_connection_overlay != null and _connection_overlay.visible)):
		_view_latest_button.hide()
		return

	var bounds := chat_scroll.get_global_rect()
	var inset := UiMetrics.scaled(8)
	var left := bounds.position.x
	var right := bounds.end.x
	if _chat_scroll_bar.is_visible_in_tree():
		var rail := _chat_scroll_bar.get_global_rect()
		if chat_scroll.is_layout_rtl():
			left = maxf(left, rail.end.x)
		else:
			right = minf(right, rail.position.x)

	# The task list already sits below the chat viewport. Both draft trays can
	# float inside it, so keep the button above whichever tray is highest.
	var bottom := bounds.end.y
	for tray in [_attachment_tray, _script_reference_tray]:
		if tray != null and tray.is_visible_in_tree():
			bottom = minf(bottom, tray.global_position.y)
	var minimum := _view_latest_button.get_combined_minimum_size()
	var top := maxf(bounds.position.y, bottom - minimum.y - inset)
	if minimum.x > right - left or top + minimum.y > bottom:
		_view_latest_button.hide()
		return
	_view_latest_button.size = minimum
	_view_latest_button.global_position = Vector2((left + right - minimum.x) * 0.5, top).round()
	_view_latest_button.show()


func _on_view_latest_pressed() -> void:
	_following_latest = true
	_view_latest_button.hide()
	_scroll_to_bottom()
	_scroll_to_bottom_now()


func _scroll_to_bottom() -> void:
	if not _following_latest:
		return
	if _scroll_follow_frames == 0:
		set_process(true)
		call_deferred("_scroll_to_bottom_now")
	_scroll_follow_frames = SCROLL_FOLLOW_FRAMES


func _scroll_to_bottom_now() -> void:
	if _following_latest and _scroll_follow_frames > 0:
		_chat_scroll_bar.value = _chat_scroll_end


func _parse_markdown_to_bbcode(text: String) -> String:
	var bbcode := _escape_bbcode(text)
	var regex := RegEx.new()
	regex.compile("\\*\\*(.*?)\\*\\*")
	bbcode = regex.sub(bbcode, "[b]$1[/b]", true)
	regex.compile("\\*(.*?)\\*")
	bbcode = regex.sub(bbcode, "[i]$1[/i]", true)
	regex.compile("`(.*?)`")
	bbcode = regex.sub(bbcode, "[code]$1[/code]", true)
	regex.compile("### (.*?)\\n")
	bbcode = regex.sub(bbcode, "[b][u]$1[/u][/b]\n", true)
	regex.compile("## (.*?)\\n")
	bbcode = regex.sub(bbcode, "[b][u]$1[/u][/b]\n", true)
	regex.compile("# (.*?)\\n")
	bbcode = regex.sub(bbcode, "[b][u]$1[/u][/b]\n", true)
	return bbcode


func _escape_bbcode(text: String) -> String:
	return text.replace("[", "\u0001").replace("]", "\u0002").replace("\u0001", "[lb]").replace("\u0002", "[rb]")


static func _split_final_message_blocks(text: String) -> Array[Dictionary]:
	var normalized := text.replace("\r\n", "\n").replace("\r", "\n")
	var lines := normalized.split("\n", true)
	var blocks: Array[Dictionary] = []
	var text_start := 0
	var index := 0
	var table_count := 0
	while index < lines.size():
		var stripped := lines[index].strip_edges()
		if not stripped.begins_with("```"):
			if table_count < 12 and index + 1 < lines.size() and lines[index + 1].contains("-"):
				var table := _parse_message_table(lines, index)
				if not table.is_empty():
					if index > text_start: blocks.append({"type": "text", "text": "\n".join(lines.slice(text_start, index))})
					blocks.append(table)
					index = table["end"]
					text_start = index
					table_count += 1
					continue
			index += 1
			continue
		var closing := index + 1
		while closing < lines.size() and lines[closing].strip_edges() != "```":
			closing += 1
		if closing >= lines.size():
			break # An unfinished fence is literal, including table-like contents.
		if index > text_start:
			blocks.append({"type": "text", "text": "\n".join(lines.slice(text_start, index))})
		var language := stripped.substr(3).strip_edges().left(40)
		blocks.append({"type": "code", "language": language, "text": "\n".join(lines.slice(index + 1, closing))})
		index = closing + 1
		text_start = index
	if text_start < lines.size():
		blocks.append({"type": "text", "text": "\n".join(lines.slice(text_start))})
	if blocks.is_empty():
		blocks.append({"type": "text", "text": normalized})
	return blocks


static func _table_cells(line: String) -> Array[String]:
	var source := line.strip_edges()
	var cells: Array[String] = []
	if source.length() > 8192 or not source.contains("|"): return cells
	var cell := ""
	var index := 0
	var separators := 0
	var outer_at_end := false
	while index < source.length():
		var character := source[index]
		if character == "\\" and index + 1 < source.length() and source[index + 1] in ["\\", "|"]:
			cell += source[index + 1]
			index += 2
			continue
		if character == "|":
			separators += 1
			if index > 0: cells.append(cell.strip_edges())
			if cells.size() > 8: return []
			cell = ""
			outer_at_end = index == source.length() - 1
		else:
			cell += character
		index += 1
	if separators == 0: return []
	if not outer_at_end: cells.append(cell.strip_edges())
	return cells if cells.size() <= 8 else []


static func _parse_message_table(lines: PackedStringArray, start: int) -> Dictionary:
	var headers := _table_cells(lines[start])
	if headers.is_empty(): return {}
	var separator := _table_cells(lines[start + 1])
	if separator.size() != headers.size(): return {}
	var alignment: Array[String] = []
	for cell in separator:
		var dashes := cell.trim_prefix(":").trim_suffix(":")
		if dashes.is_empty() or not dashes.replace("-", "").is_empty(): return {}
		alignment.append("center" if cell.begins_with(":") and cell.ends_with(":") else "right" if cell.ends_with(":") else "left")
	var rows: Array = []
	var index := start + 2
	while index < lines.size() and rows.size() < 32 and not lines[index].strip_edges().begins_with("```"):
		var row := _table_cells(lines[index])
		if row.is_empty() or row.size() > headers.size(): break
		while row.size() < headers.size(): row.append("")
		rows.append(row)
		index += 1
	return {"type": "table", "headers": headers, "align": alignment, "rows": rows, "end": index}


func _setup_connection_overlay() -> void:
	if _connection_overlay != null:
		return
	# A positioned Control contributes no minimum size to the conversation or
	# composer. The normal empty state retains its original scene/theme layout.
	_connection_overlay = Control.new()
	_connection_overlay.name = "ConnectionOverlay"
	_connection_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_connection_overlay.hide()
	add_child(_connection_overlay)
	var dim := ColorRect.new()
	dim.name = "Dim"
	dim.color = Color(0, 0, 0, 0.38)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_connection_overlay.add_child(dim)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var margin := MarginContainer.new()
	_connection_overlay.add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_set_scaled_margins(margin, 12, 12, 12, 12)
	_connection_overlay_scroll = ScrollContainer.new()
	_connection_overlay_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	margin.add_child(_connection_overlay_scroll)
	var center := CenterContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_connection_overlay_scroll.add_child(center)
	_connection_setup_card = ConnectionSetupPanel.new()
	_connection_setup_card.name = "ConnectionSetup"
	_connection_setup_card.body_font_size = _body_font_size
	_connection_setup_card.meta_font_size = _meta_font_size
	_connection_setup_card.account_requested.connect(_on_connection_account_requested)
	_connection_setup_card.provider_requested.connect(_on_connection_provider_requested)
	_connection_setup_card.model_requested.connect(_on_model_button_pressed)
	_connection_setup_card.dismiss_requested.connect(_dismiss_connection_setup)
	center.add_child(_connection_setup_card)
	chat_scroll.resized.connect(_position_connection_overlay)
	chat_scroll.item_rect_changed.connect(_position_connection_overlay)
	_connection_overlay.visibility_changed.connect(_update_view_latest_button)
	visibility_changed.connect(_on_connection_view_visibility_changed)
	main_content.visibility_changed.connect(_on_connection_view_visibility_changed)
	_position_connection_overlay()


func notify_dock_opened() -> void:
	if _connection_overlay == null or not is_visible_in_tree() or not main_content.is_visible_in_tree():
		return
	_connection_dock_open_notified = true
	_connection_first_open_pending = true
	call_deferred("_maybe_show_first_connection_setup")


func _on_connection_view_visibility_changed() -> void:
	if not is_visible_in_tree() or not main_content.is_visible_in_tree():
		_dismiss_connection_setup(false)
	elif _connection_dock_open_notified:
		# Godot may restore dock visibility during initialization. Only an
		# explicit Orca opening arms subsequent visibility-driven notifications.
		notify_dock_opened()


func _maybe_show_first_connection_setup() -> void:
	if _connection_overlay == null or _connection_first_open_checked or not _connection_first_open_pending or not is_visible_in_tree() or not main_content.is_visible_in_tree() or agent_controller == null or agent_controller.is_busy():
		return
	# Wait for the vault restoration decision without changing the empty state
	# or consuming first-open intent while the dock is hidden.
	if account_service != null and account_service.onboarding_restoration_pending():
		return
	var setup: Dictionary = agent_controller.connection_setup()
	_connection_first_open_checked = true
	_connection_first_open_pending = false
	if setup.get("status") != "ready" and not agent_controller.has_configured_connection() and _session_resumable:
		_show_connection_setup(setup, true)


func _refresh_connection_setup() -> void:
	if _connection_overlay == null or agent_controller == null or not agent_controller.has_method("connection_setup"):
		return
	var setup: Dictionary = agent_controller.connection_setup()
	var connected: bool = account_service != null and account_service.connected()
	var account_state := str(account_service.state) if account_service != null else "signed_out"
	if _connection_overlay.visible:
		if setup.get("status") == "ready" or agent_controller.is_busy():
			_dismiss_connection_setup(false)
		else:
			_connection_setup_card.configure(setup, connected, account_state, false, _connection_setup_first_open)
	if _connection_first_open_pending and not _connection_first_open_checked:
		call_deferred("_maybe_show_first_connection_setup")


func _show_connection_setup(setup: Dictionary, first_open: bool = false) -> void:
	if _connection_overlay == null or agent_controller == null or agent_controller.is_busy() or not _session_resumable:
		return
	_connection_first_open_checked = true
	_connection_first_open_pending = false
	_connection_setup_first_open = first_open
	var connected: bool = account_service != null and account_service.connected()
	_connection_setup_card.configure(setup, connected, str(account_service.state) if account_service != null else "signed_out", false, first_open)
	mode_overlay.hide()
	_connection_overlay.show()
	_position_connection_overlay()
	_connection_overlay_scroll.scroll_vertical = 0
	call_deferred("_focus_connection_setup")


func _position_connection_overlay() -> void:
	if _connection_overlay == null:
		return
	_connection_overlay.position = chat_scroll.global_position - global_position
	_connection_overlay.size = chat_scroll.size
	var scrollbar_width := _connection_overlay_scroll.get_v_scroll_bar().get_combined_minimum_size().x
	_connection_setup_card.custom_minimum_size.x = minf(UiMetrics.scaled(360), maxf(0.0, chat_scroll.size.x - UiMetrics.scaled(24) - scrollbar_width))


func _focus_connection_setup() -> void:
	if _connection_overlay == null or not _connection_overlay.is_visible_in_tree():
		return
	var button: Button = _connection_setup_card.model_button if _connection_setup_card.model_button.get_parent().visible else _connection_setup_card.provider_button if _connection_setup_card.account_button.disabled else _connection_setup_card.account_button
	button.grab_focus()


func _dismiss_connection_setup(focus_prompt: bool = true) -> void:
	if _connection_overlay == null:
		return
	var was_visible := _connection_overlay.visible
	_connection_overlay.hide()
	if was_visible and focus_prompt and prompt_input.is_visible_in_tree():
		prompt_input.grab_focus()


func _on_connection_account_requested() -> void:
	_open_settings(false, "account")


func _on_connection_provider_requested() -> void:
	_open_settings(false, "provider")


func _on_settings_button_pressed() -> void:
	_open_settings(false)


func _on_model_button_pressed() -> void:
	_open_settings(true)


func _open_settings(focus_model: bool, setup_route: String = "") -> void:
	if agent_controller != null and agent_controller.is_busy():
		return
	_dismiss_connection_setup(false)
	if mode_overlay.visible:
		mode_overlay.hide()
	if history_view != null:
		history_view.hide()
	main_content.hide()
	if settings_view != null:
		var support_metadata: Dictionary = {}
		if agent_controller != null and agent_controller.has_method("support_request_metadata"):
			support_metadata = agent_controller.support_request_metadata()
		settings_view.set_support_request_metadata(support_metadata)
	if setup_route == "account":
		settings_view.open_account_setup()
	elif setup_route == "provider":
		settings_view.open_provider_setup()
	elif focus_model:
		settings_view.open_model_configuration()
	else:
		settings_view.open()


func _setup_support_reminder() -> void:
	_support_quiet_since = Time.get_ticks_msec()
	# Positioned outside the main containers: showing it cannot reflow the feed,
	# empty state or composer. Only the card's own rectangle receives mouse input.
	_support_overlay = Control.new()
	_support_overlay.name = "SupportOverlay"
	_support_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_support_overlay.hide()
	add_child(_support_overlay)
	_support_overlay_scroll = ScrollContainer.new()
	_support_overlay_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_support_overlay.add_child(_support_overlay_scroll)
	_support_overlay_margin = MarginContainer.new()
	_support_overlay_margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_set_scaled_margins(_support_overlay_margin, 6, 6, 6, 6)
	_support_overlay_scroll.add_child(_support_overlay_margin)
	_support_card = SupportCard.new()
	_support_card.name = "SupportCard"
	_support_card.body_font_size = _body_font_size
	_support_card.meta_font_size = _meta_font_size
	_support_card.hide()
	_support_overlay_margin.add_child(_support_card)
	_support_card.link_requested.connect(_on_support_link_requested)
	_support_card.dismiss_requested.connect(_on_support_dismiss_requested)
	_support_card.minimum_size_changed.connect(func(): call_deferred("_position_support_overlay"))
	chat_scroll.resized.connect(_position_support_overlay)
	chat_scroll.item_rect_changed.connect(_position_support_overlay)
	for surface in [self, main_content, mode_overlay, _connection_overlay, _edit_permission_dialog, _live_auto_dialog, _new_session_dialog, _workspace_popup, _image_preview]:
		if surface != null:
			surface.visibility_changed.connect(_pause_support_reminder)
	account_service.changed.connect(_pause_support_reminder)
	game_process_service.run_state_changed.connect(func(_snapshot): _pause_support_reminder())
	if update_service != null:
		update_service.changed.connect(_pause_support_reminder)
	var timer := Timer.new()
	timer.name = "SupportIdleTimer"
	timer.wait_time = 5.0
	timer.timeout.connect(_check_support_reminder)
	add_child(timer)
	timer.start()
	_position_support_overlay()


func _position_support_overlay() -> void:
	if _support_overlay == null:
		return
	_support_overlay.position = chat_scroll.global_position - global_position
	_support_overlay.size = chat_scroll.size
	var width := minf(UiMetrics.scaled(380), chat_scroll.size.x)
	# Reserve scrollbar space before content becomes tall. Caption widths must use
	# this offered viewport budget, not an already-expanded child minimum.
	var padding := _support_overlay_margin.get_theme_constant("margin_left") + _support_overlay_margin.get_theme_constant("margin_right")
	var scrollbar_width := _support_overlay_scroll.get_v_scroll_bar().get_combined_minimum_size().x
	var scroll_padding := _support_overlay_scroll.get_theme_stylebox("panel").get_minimum_size().x
	_support_card.set_available_width(maxf(0.0, width - padding - scrollbar_width - scroll_padding))
	_support_overlay_scroll.position = Vector2((chat_scroll.size.x - width) / 2.0, 0)
	_support_overlay_scroll.size = Vector2(width, minf(chat_scroll.size.y, _support_overlay_margin.get_combined_minimum_size().y))


func _input(event: InputEvent) -> void:
	if is_visible_in_tree() and (event is InputEventKey or event is InputEventMouseButton or event is InputEventMouseMotion) and (_support_card == null or not _support_card.visible):
		_support_quiet_since = Time.get_ticks_msec()


func _pause_support_reminder() -> void:
	_support_quiet_since = Time.get_ticks_msec()
	if is_instance_valid(_support_card):
		_support_card.hide()
	if is_instance_valid(_support_overlay):
		_support_overlay.hide()


func _support_idle() -> bool:
	if not is_visible_in_tree() or not main_content.is_visible_in_tree() or _request_active or _active_turn_id != 0 or not _session_resumable or agent_controller == null or agent_controller.is_busy() or agent_controller._committing_edit or agent_controller.api_client.is_requesting():
		return false
	if not agent_controller._pending_change_id.is_empty() or not agent_controller._pending_work_mode_call_id.is_empty() or prompt_input.has_focus() or not prompt_input.text.is_empty() or _has_draft_attachments():
		return false
	if _image_picker != null:
		return false
	for surface in [mode_overlay, _connection_overlay, _edit_permission_dialog, _live_auto_dialog, _new_session_dialog, _workspace_popup, _image_preview]:
		if surface != null and surface.visible:
			return false
	if account_service.state not in ["connected", "signed_out"] or account_service._refreshing or (update_service != null and update_service.busy()) or game_process_service.is_running():
		return false
	if update_notice != null and update_notice.visible:
		return false
	if Engine.is_editor_hint() and EditorInterface.is_playing_scene():
		return false
	# Headless fixtures have no OS focus. Graphical editors must be foreground.
	if DisplayServer.get_name() != "headless" and not get_window().has_focus():
		return false
	return true


func _check_support_reminder() -> void:
	if _support_card == null:
		return
	if not _support_idle():
		_pause_support_reminder()
		return
	if _support_card.visible:
		if _support_reminder.state()["stopped"]:
			_pause_support_reminder()
		return
	if _support_presented or Time.get_ticks_msec() - _support_quiet_since < SUPPORT_QUIET_MSEC:
		return
	# Do not jump someone away from older messages or add to a moving feed.
	var bar := chat_scroll.get_v_scroll_bar()
	if _scroll_follow_frames > 0 or bar.value < bar.max_value - bar.page - UiMetrics.scaled(4):
		return
	if not _support_reminder.mark_shown(int(Time.get_unix_time_from_system())):
		return
	_support_presented = true
	_support_card.show()
	_support_overlay.show()
	_position_support_overlay()
	call_deferred("_position_support_overlay")


func _on_support_dismiss_requested(permanent: bool) -> void:
	if permanent:
		_support_reminder.stop()
	_pause_support_reminder()


func _on_support_link_requested(url: String) -> void:
	if url not in [SupportCard.GITHUB, SupportCard.STORE] or not _support_idle() or not _support_card.visible:
		return
	# Opening a destination does not assert that the user starred/reviewed it.
	# It simply retires the invitation.
	_support_reminder.stop()
	_pause_support_reminder()
	if support_browser_opener.is_valid():
		support_browser_opener.call(url)
	else:
		OS.shell_open(url)
