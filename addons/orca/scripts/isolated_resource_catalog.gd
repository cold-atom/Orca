@tool
extends RefCounted

# Keep the fixed public routes and pins in sync with isolated_resources.py.
const DOCUMENTATION_URL := "https://docs.python.org/3.12/_sources/library/"
const DOCUMENTATION_TOPICS := ["struct", "csv", "json", "wave", "zipfile", "zlib"]
const MAX_EXCERPT_BYTES := 1024
const MAX_DOWNLOAD_KIB := 64


static func dependency() -> Dictionary:
	return {
		"id": "kaitaistruct",
		"version": "0.11",
		"bytes": 34260,
		"sha256": "27715071dc49dc915efeed1f61fd61233bec5a6ad2afc6a067aa607b0c691a30",
		"license": "MIT",
		"requires": "python3",
		"requires_version": "3.12.3",
		"mount": "/fixture/dependency.py",
		"url": "https://raw.githubusercontent.com/kaitai-io/kaitai_struct_python_runtime/ae1225d184ad9f888449509f6d32d0b9c8955ba9/kaitaistruct.py"
	}


static func documentation() -> Array[Dictionary]:
	var offered: Array[Dictionary] = []
	for topic in DOCUMENTATION_TOPICS:
		offered.append({"topic": topic, "url": DOCUMENTATION_URL + topic + ".rst.txt", "max_bytes": MAX_EXCERPT_BYTES})
	return offered
