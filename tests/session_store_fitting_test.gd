extends SceneTree

const Store = preload("res://addons/orca/scripts/session_store.gd")
const ImageAttachments = preload("res://addons/orca/scripts/image_attachments.gd")

var _failures := PackedStringArray()


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var store := Store.new("user://orca_session_fitting_%d" % Time.get_ticks_usec())
	_check_exact_cutoff(store)
	_check_duplicate_images(store)
	_check_small_payload(store)
	var deleted := store.delete_all_sessions()
	_expect(deleted.get("committed") and deleted.get("cleanup_complete"), "the fitting fixture should clean up")
	var storage_path := ProjectSettings.globalize_path(store.storage_root())
	DirAccess.remove_absolute(storage_path.path_join("index.json"))
	DirAccess.remove_absolute(storage_path)
	for failure in _failures:
		printerr("session_store_fitting_test: ", failure)
	if _failures.is_empty():
		print("session_store_fitting_test: PASS")
	quit(0 if _failures.is_empty() else 1)


func _check_exact_cutoff(store: Store) -> void:
	var session := _dense_session(store)
	session["events"] = [_message("old \"\\\n"), _message("new")]
	session = store._sanitize_session(session)
	_pad_last_message(session, Store.MAX_SESSION_BYTES - _legacy_payload(session).size())
	_expect(_legacy_payload(session).size() == Store.MAX_SESSION_BYTES, "fixture should sit exactly at the UTF-8 cap")
	_expect(store._fit_session(session) == session and not session["truncated"], "an exact fit should keep both events")
	session["continuation"][-1]["content"] += "x"
	var fitted := store._fit_session(session)
	_expect(fitted["truncated"] and fitted["events"] == [session["events"][-1]]
		and fitted["continuation"] == session["continuation"] and not session["truncated"] and session["events"].size() == 2,
		"one byte over must still drop the oldest visible event even when the truncation flag would make room")


func _check_duplicate_images(store: Store) -> void:
	var session := _dense_session(store)
	var expired := _image(Color.RED, "expired")
	var short_record := _image(Color.BLUE, "s")
	var retained_record := short_record.duplicate()
	retained_record["name"] = "💡".repeat(128)
	var duplicate := short_record.duplicate()
	duplicate["name"] = "first duplicate"
	session["events"] = [_message("drop this", [expired]), _message("keep this", [duplicate, retained_record])]
	session["continuation"].push_front({"role": "assistant", "content": "\\\"\n".repeat(80)})
	session["continuation"].push_front({"role": "user", "content": "drop duplicate", "images": [duplicate, short_record]})
	var after_duplicate := store._sanitize_session(session)
	after_duplicate["truncated"] = true
	after_duplicate["events"].pop_front()
	after_duplicate["continuation"].pop_front()
	_pad_last_message(session, Store.MAX_SESSION_BYTES + 400 - _legacy_payload(after_duplicate).size())

	# The last visible event keeps the shared ID. Restoring its longer name
	# makes dropping just the first continuation message insufficient.
	var expected := _legacy_fit(store._sanitize_session(session))
	_expect(expected["events"].size() == 1 and expected["continuation"].size() == session["continuation"].size() - 2,
		"fixture should drop an event and two continuation messages")
	var saved := store.save_session(session)
	_expect(saved.get("success") and saved.get("session") == expected, "the saved suffix should match sequential eviction")
	var path := store._session_path(session["id"])
	_expect(FileAccess.get_file_as_bytes(path) == _legacy_payload(expected), "packed file should match the legacy bytes")
	var loaded := store.load_session(session["id"])
	var events: Array = loaded.get("events", [])
	_expect(events.size() == 1 and events[0]["images"] == [retained_record, retained_record],
		"both references should restore the last retained record for the shared image")


func _check_small_payload(store: Store) -> void:
	var session := store.create_session(0, "local_openai", "fixture")
	var text := "literal \", braces {[]}, tab\t and Unicode 🦭\n  \"events\": []\n"
	session["events"] = [_message(text)]
	session["continuation"] = []
	session["tasks"] = [{"content": text, "status": "pending"}]
	var expected := store._sanitize_session(session)
	var saved := store.save_session(session, false)
	_expect(saved.get("success") and saved.get("session") == expected and not expected["truncated"],
		"small histories with empty collections and escaped text must still save")
	_expect(FileAccess.get_file_as_bytes(store._session_path(session["id"])) == _legacy_payload(expected),
		"an untrimmed history must use the same UTF-8 bytes and formatting")


func _dense_session(store: Store) -> Dictionary:
	var session := store.create_session(1, "local_openai", "fixture")
	var content := "🦭".repeat(65000)
	for index in 64:
		session["continuation"].append({"role": "user" if index % 2 == 0 else "assistant", "content": content})
	session["continuation"].append({"role": "user", "content": ""})
	return session


func _pad_last_message(session: Dictionary, bytes: int) -> void:
	session["continuation"][-1]["content"] = "🦭".repeat(floori(bytes / 4.0)) + "x".repeat(bytes % 4)


func _message(text: String, images: Array = []) -> Dictionary:
	return {"type": "message", "kind": "user", "sender": "User", "text": text, "images": images}


func _image(color: Color, name: String) -> Dictionary:
	var image := Image.create_empty(1, 1, false, Image.FORMAT_RGBA8)
	image.fill(color)
	return ImageAttachments.prepare_image(image, name)["image"]


func _legacy_fit(session: Dictionary) -> Dictionary:
	var fitted := session.duplicate(true)
	while _legacy_payload(fitted).size() > Store.MAX_SESSION_BYTES:
		fitted["truncated"] = true
		if fitted["events"].size() > 1:
			fitted["events"].pop_front()
		elif fitted["continuation"].size() > 1:
			fitted["continuation"].pop_front()
		else:
			break
	return fitted


func _legacy_payload(session: Dictionary) -> PackedByteArray:
	var packed := session.duplicate(true)
	var records := {}
	for collection in [packed["events"], packed["continuation"]]:
		for entry in collection:
			if not entry.has("images"):
				continue
			var ids := []
			for record in entry["images"]:
				records[record["id"]] = record
				ids.append(record["id"])
			entry.erase("images")
			entry["image_ids"] = ids
	packed["image_records"] = records
	return JSON.stringify(packed, "  ").to_utf8_buffer()


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
