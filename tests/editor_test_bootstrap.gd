@tool
extends EditorPlugin

## Installed and enabled only by run_editor_test.py in a disposable project.
const CASES := ["project_auto_apply_editor_test.gd", "scene_instance_editor_test.gd", "practical_authoring_editor_test.gd", "startup_verification_editor_test.gd", "editor_transform_test.gd", "editor_scene_property_test.gd", "editor_scene_script_test.gd", "task_resume_editor_test.gd", "card_status_editor_test.gd", "auto_apply_editor_test.gd", "editor_ui_scale_test.gd", "remembered_edit_editor_test.gd", "update_editor_test.gd", "localization_editor_test.gd", "project_inspection_editor_test.gd", "support_reminder_editor_test.gd", "editor_unsaved_state_test.gd", "editor_scene_inspector_editor_test.gd", "diagnostics_editor_integration_test.gd", "plugin_lifecycle_test.gd", "managed_settings_editor_test.gd", "onboarding_editor_test.gd", "native_helper_editor_test.gd", "isolated_job_review_editor_test.gd"]
const Config = preload("res://addons/orca/scripts/config.gd")
const ModelMetadata = preload("res://addons/orca/scripts/model_metadata.gd")
var _finished := false


func _enter_tree() -> void:
	var case_name := OS.get_environment("ORCA_EDITOR_TEST_CASE")
	if case_name.is_empty():
		return # The runner's initial import must not execute a case.
	if case_name not in CASES and case_name not in ["platformer_exit_editor_test.gd", "cloud_context_editor_test.gd", "analytics_editor_test.gd", "provider_settings_editor_test.gd", "provider_adapter_editor_test.gd", "mistral_provider_editor_test.gd", "zhipu_provider_editor_test.gd", "mcp_editor_test.gd", "blender_workspace_editor_test.gd", "blender_session_editor_test.gd", "local_asset_import_editor_test.gd", "asset_cleanup_editor_test.gd", "image_placement_editor_test.gd", "configured_command_editor_test.gd", "project_files_editor_test.gd", "disk_helper_editor_test.gd", "image_picker_editor_test.gd", "file_reference_editor_test.gd", "file_reference_stress_editor_test.gd", "pdf_attachment_editor_test.gd", "media_attachment_editor_test.gd", "asset_attachment_editor_test.gd", "native_audio_editor_test.gd", "native_image_dock_test.gd", "isolated_workflow_editor_test.gd", "isolated_project_results_editor_test.gd", "isolated_python_editor_test.gd"]:
		push_error("Unsupported isolated editor test case.")
		get_tree().quit(2)
		return
	# Both the startup dock and synthetic chats can request public metadata.
	# Seed the two standard models in the disposable editor before either opens.
	for model in ["gpt-4o", "gpt-4o-mini"]:
		if Config.get_cached_model_metadata("openai", model).is_empty():
			Config.set_cached_model_metadata("openai", model, ModelMetadata.resolve(model, "https://api.openai.com/v1"))
	call_deferred("_run_case", case_name)


func _run_case(case_name: String) -> void:
	var case_script := load("res://tests/" + case_name) as Script
	if case_script == null or not case_script.can_instantiate():
		push_error("Could not load the isolated editor test case.")
		get_tree().quit(2)
		return
	var test := case_script.new() as Node
	if test == null or not test.has_signal("completed"):
		push_error("Editor tests must extend editor_test_case.gd.")
		if test != null: test.free()
		get_tree().quit(2)
		return
	test.completed.connect(func(): _finished = true)
	add_child(test)
	get_tree().create_timer(90).timeout.connect(func():
		if not _finished:
			push_error("Isolated editor test exceeded its completion deadline.")
			get_tree().quit(2)
	)
