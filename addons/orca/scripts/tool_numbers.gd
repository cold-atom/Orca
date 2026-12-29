@tool
extends RefCounted

const MAX_SAFE_INTEGER := 9007199254740991


static func is_safe_integer(value: Variant) -> bool:
	# Godot parses JSON numbers as floats. Never coerce a string, bool,
	# fraction or imprecise large number into an integer tool argument.
	return typeof(value) in [TYPE_INT, TYPE_FLOAT] and is_finite(value) and value == floorf(value) \
		and value >= -MAX_SAFE_INTEGER and value <= MAX_SAFE_INTEGER
