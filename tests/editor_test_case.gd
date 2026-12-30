@tool
extends Node

## Editor cases run inside the editor's existing tree, never as --editor --script
## main loops. Godot 4.7.2 leaks the initial editor tree when replacing its loop.
signal completed

class AttachmentFixtureAccount extends "res://addons/orca/scripts/account_service.gd":
	func _ready() -> void: pass
	func connected() -> bool: return true
	func identity() -> String: return "attachment-fixture-account"
	func authorization(expected: String = "") -> Dictionary:
		return {"success": true, "token": "synthetic-attachment-token"} if identity() == expected else {}
	func refresh_account() -> void: pass

var root: Window:
	get: return get_tree().root
var process_frame: Signal:
	get: return get_tree().process_frame


func get_root() -> Window:
	return get_tree().root


func create_timer(seconds: float) -> SceneTreeTimer:
	return get_tree().create_timer(seconds)


func use_managed_attachment_fixture(view: Node, client: Node, model: String) -> void:
	if OS.get_environment("ORCA_TEST_MANAGED_ATTACHMENTS") != "1":
		return
	var cloud = preload("res://addons/orca/scripts/providers/orca_cloud_provider.gd")
	var account := AttachmentFixtureAccount.new()
	var catalog := []
	for id in ["gpt-4o", "gpt-3.5-turbo"]:
		var metadata := {
			"protocol": "chat_completions", "continuation_style": "standard", "tools": true,
			"capability_version": "attachment-fixture-v1", "availability": "available",
			"access": {"allowed": true},
			"context_budget": {"version": "utf8-conservative-v2", "text_bytes_per_token": 3,
				"message_overhead": 32, "tool_overhead": 64, "image_tokens": 16384, "opaque_reasoning_bytes": false},
			"agent": {"status": "operator_verified", "capability_version": "attachment-fixture-v1", "tool_contract": "orca-tools-v1"},
		}
		for capability in cloud.ATTACHMENT_CAPABILITIES:
			metadata[capability] = true
		catalog.append({"id": id, "context_window": 262144, "max_output_tokens": 8192, "orca": metadata,
			"effort": {"supported_levels": ["default"]}, "input_modalities": ["text", "image"] if id == "gpt-4o" else ["text"]})
	account.models = cloud.normalize_catalog({"data": catalog})
	view.add_child(account)
	view.account_service = account
	view.agent_controller.account_service = account
	client.account_service = account
	var settings := EditorInterface.get_editor_settings()
	settings.set_setting("orca/providers/orca_cloud/model", model)
	settings.set_setting("orca/providers/selected", "orca_cloud")
	view._sync_model_ui()


func quit(code: int = 0) -> void:
	completed.emit()
	get_tree().quit(code)
