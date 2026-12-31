@tool
extends "res://tests/editor_test_case.gd"

const Settings = preload("res://addons/orca/scripts/settings_view.gd")
const Account = preload("res://addons/orca/scripts/account_service.gd")
const Cloud = preload("res://addons/orca/scripts/providers/orca_cloud_provider.gd")
const Config = preload("res://addons/orca/scripts/config.gd")
const ChatScene = preload("res://addons/orca/scenes/chat_window.tscn")
const Images = preload("res://addons/orca/scripts/image_attachments.gd")
const Locale = preload("res://addons/orca/scripts/localization.gd")
var failures := 0

class FixtureAccount:
	extends Account
	var pairing_requests := 0
	func _ready() -> void: pass
	func refresh_account() -> void: pass
	func begin_pairing() -> void:
		pairing_requests += 1
		state = "connecting"
		changed.emit()

func _init() -> void:
	call_deferred("_run")

func check(value: bool, label: String) -> void:
	if not value:
		failures += 1
		push_error(label)

func _run() -> void:
	if not Engine.is_editor_hint():
		quit(1)
		return
	var editor := EditorInterface.get_editor_settings()
	var originals := {}
	for key in [Config.SETTING_PROVIDER, "orca/providers/orca_cloud/model", "orca/providers/orca_cloud/reasoning_effort", "orca/providers/orca_cloud/api_key", "orca/providers/orca_cloud/api_mode", "orca/providers/orca_cloud/continuation_style", "orca/providers/orca_cloud/base_url"]:
		originals[key] = {"exists": editor.has_setting(key), "value": editor.get_setting(key) if editor.has_setting(key) else null}
	editor.set_setting("orca/providers/orca_cloud/reasoning_effort", "high")
	editor.set_setting("orca/providers/orca_cloud/base_url", "http://127.0.0.1:8000/v1")
	editor.set_setting(Config.SETTING_PROVIDER, "openai")
	check(Config.get_provider_config("orca_cloud")["base_url"] == "https://cloud.aiorca.dev/v1", "managed configuration ignores a saved development origin after cutover")
	var account := FixtureAccount.new()
	var identity := {"id": "fixture-only", "display_name": "Developer", "allowance": {"available_units": 5000000, "reserved_units": 0}}
	var tokens := {"session_id": "fixture-session", "access_token": "fixture-access", "refresh_token": "fixture-refresh"}
	var data := []
	for allowed in [true, false]:
		data.append({"id": "managed-ready-fixture" if allowed else "managed-locked-fixture", "name": "Managed model", "context_window": 32768, "max_output_tokens": 8192, "effort": {"supported_levels": ["high"], "default_level": "high"}, "orca": {"protocol": "chat_completions", "tools": true, "continuation_style": "standard", "capability_version": "fixture-v1", "availability": "available", "recommendation": "recommended", "access": {"allowed": allowed}, "agent": {"status": "operator_verified", "capability_version": "fixture-v1", "tool_contract": "orca-tools-v1"}, "context_budget": {"version": "utf8-conservative-v2", "text_bytes_per_token": 3, "message_overhead": 32, "tool_overhead": 64, "image_tokens": 16384, "opaque_reasoning_bytes": false}}})
	for item in data:
		item["context_window"] = 1050000
		item["max_output_tokens"] = 128000
		item["orca"]["context_budget"]["max_input_tokens"] = 922000
		item["pricing"] = {"currency": "USD", "units_per_currency": 1000000, "input_units_per_million": 4000000, "output_units_per_million": 20000000, "cached_units_per_million": 200000, "context_tiers": [{"context_threshold": 272000, "input_units_per_million": 8000000, "output_units_per_million": 30000000, "cached_units_per_million": 400000}]}
	root.add_child(account)
	var view := Settings.new()
	view.account_service = account
	root.add_child(view)
	view.open()
	var picker := view.provider_selector
	check(picker.get_item_metadata(0) == "orca_cloud" and picker.get_item_icon(0) != null and picker.is_item_separator(1), "Orca Cloud leads the provider list above a separator with the imported fin icon")
	check(picker.get_item_metadata(picker.item_count - 3) == "trustedrouter" and picker.get_item_metadata(picker.item_count - 2) == "martllm" and picker.get_item_metadata(picker.item_count - 1) == "aiapi_network", "TrustedRouter, MartLLM and AI API are the final three providers, in that order")
	check(picker.get_selected_metadata() == "openai" and not view._cloud_sign_in_button.visible, "opening Settings keeps the saved third-party provider selected")
	picker.select(0)
	picker.item_selected.emit(0)
	check(Config.get_provider() == "openai" and account.pairing_requests == 0, "previewing Orca Cloud neither switches the active profile nor starts pairing")
	check(view._cloud_sign_in_button.visible and not view.model_search.visible and not view.api_key_label.visible, "signed-out Cloud offers sign-in in place of model and API-key settings")
	var original_locale := Locale.language()
	var sign_in_font_size := view._cloud_sign_in_button.get_theme_font_size("font_size")
	view._cloud_sign_in_button.add_theme_font_size_override("font_size", sign_in_font_size * 2)
	for locale in Locale.LOCALES:
		Locale.select_language(locale)
		await process_frame
		check(picker.get_selected_metadata() == "orca_cloud", "changing Settings language preserves the provider selection")
		var form_minimum: float = picker.get_parent().get_combined_minimum_size().x
		check(form_minimum <= 200 and view.get_combined_minimum_size().x <= 300, "%s signed-out Cloud settings fit a narrow dock (form minimum: %.0f)" % [locale, form_minimum])
	Locale.select_language(original_locale)
	view._cloud_sign_in_button.remove_theme_font_size_override("font_size")
	account.state = "restoring"
	account.changed.emit()
	check(view._cloud_sign_in_button.disabled, "Cloud sign-in cannot start while a connection restores")
	account.state = "signed_out"
	account.changed.emit()
	view._cloud_sign_in_button.pressed.emit()
	check(account.pairing_requests == 1 and view.account_scroll.visible, "explicit Cloud sign-in starts the Account pairing flow")
	account.account = identity.duplicate(true)
	account._tokens = tokens.duplicate(true)
	account.models = Cloud.normalize_catalog({"data": data})
	account.state = "connected"
	account.signed_in.emit()
	for frame in 4:
		await process_frame
	check(Config.get_provider() == "orca_cloud" and Config.get_model() == "managed-ready-fixture", "sign-in activates an included recommended model without setup")
	check(Config.get_api_url() == "https://cloud.aiorca.dev/v1" and Config.get_active_provider_config()["base_url"] == Cloud.BASE_URL, "active managed configuration uses production with stale saved settings")
	check(Config.get_reasoning_effort() == "default" and Config.get_api_key("orca_cloud").is_empty(), "managed defaults override stale effort and never save account credentials")
	_check_managed_controls_hidden(view, "sign-in")
	view.provider_tab_button.pressed.emit()
	check(not view._cloud_sign_in_button.visible and view.model_search.is_visible_in_tree() and view.model_selector.is_visible_in_tree(), "completed pairing restores model controls and hides the sign-in action")
	check(not view.effort_selector.visible and not view.effort_label.visible, "managed models have no reasoning configuration")
	check(view.metadata_label.text.contains("1.05M") and view.metadata_label.text.contains("922k") and view.metadata_label.text.contains("8.00"), "managed settings disclose full total/input capacity and long-context rates")
	var font_size := view.metadata_label.get_theme_font_size("font_size")
	for locale in Locale.LOCALES:
		Locale.select_language(locale)
		for scale in [1.0, 1.5, 2.0]:
			view.metadata_label.add_theme_font_size_override("font_size", roundi(font_size * scale))
			for width in [220, 300]:
				view.metadata_label.size.x = width - 40
				await process_frame
				await process_frame
				check(view.metadata_label.get_combined_minimum_size().x <= width, "long-context metadata fits narrow translated layouts")
	Locale.select_language(original_locale)
	view.metadata_label.remove_theme_font_size_override("font_size")
	check(view.model_selector.is_item_disabled(1) and not view.model_selector.is_item_disabled(0), "model choices follow account entitlement")
	view._on_agent_probe_pressed()
	check(not view._agent_probe.is_running(), "hidden managed probe cannot be started")
	view._select_provider("custom")
	check(view.agent_heading_label.visible and view.agent_probe_button.visible and view.agent_enable_toggle.visible, "editable providers retain compatibility controls")
	view._select_provider("orca_cloud")
	_check_managed_controls_hidden(view, "switching back from an editable provider")
	account.changed.emit()
	_check_managed_controls_hidden(view, "catalog refresh")
	account.state = "signed_out"
	account.account.clear()
	account._tokens.clear()
	account.models.clear()
	account.changed.emit()
	_check_managed_controls_hidden(view, "signed-out account")
	check(view._cloud_sign_in_button.visible and not view.model_search.visible, "sign-out restores the Cloud sign-in entry")
	account.state = "connected"
	account.account = identity
	account._tokens = tokens
	account.models = Cloud.normalize_catalog({"data": data})
	account.changed.emit()
	var chat = ChatScene.instantiate()
	chat.account_service = account
	chat.set_anchors_preset(Control.PRESET_TOP_LEFT)
	chat.size = Vector2(300, 800)
	root.add_child(chat)
	for frame in 4:
		await process_frame
	check(not chat.image_button.disabled and not chat._image_intake_error(1).is_empty(), "text-only hosted catalog allows text files and disables image intake")
	account.models[0]["image_input"] = true
	account.changed.emit()
	check(not chat.image_button.disabled and chat._image_intake_error(1).is_empty(), "hosted catalog refresh enables the selected vision model without a probe")
	var pixels := Image.create(32, 24, false, Image.FORMAT_RGB8)
	pixels.fill(Color.RED)
	var prepared := Images.prepare_image(pixels, "Managed fixture.png")
	check(chat._accept_prepared_images([prepared["image"]]) and chat._draft_images.size() == 1, "hosted vision model accepts a prepared image in the real composer")
	account.models[0]["image_input"] = false
	account.changed.emit()
	check(not chat.image_button.disabled and not chat._image_intake_error(1).is_empty() and chat._draft_images.size() == 1, "capability loss disables new images while retaining the draft image and text picker")
	chat.free()
	view.free()
	account.free()
	for key in originals:
		editor.set_setting(key, originals[key]["value"] if originals[key]["exists"] else null)
	print("Managed settings editor: " + ("PASS" if failures == 0 else "FAIL"))
	quit(0 if failures == 0 else 1)

func _check_managed_controls_hidden(view, stage: String) -> void:
	check(not view.agent_heading_label.visible and not view.agent_status_label.visible and not view.agent_probe_button.visible and not view.agent_enable_toggle.visible and not view.agent_warning_label.visible, "managed models have no compatibility controls after " + stage)
