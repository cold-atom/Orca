@tool
extends "res://addons/orca/scripts/orca_logo.gd"

# Godot rasterizes CSS-animated SVGs, so this sheet is baked from the brand SVG.
const SPRITE_SHEET := preload("res://addons/orca/assets/orca-animated-sheet.png")
const FRAME_SIZE := Vector2i(194, 144)
const FRAME_COLUMNS := 10
const FRAME_COUNT := 140
const FRAMES_PER_SECOND := 10.0

# Frame, x, y in the source artwork. Continue below the water during the
# splash so the hat submerges and surfaces with the large fin.
const FIN_TIPS := [
	Vector3(0, 137, 8), Vector3(20, 129, 8), Vector3(30, 123, 7),
	Vector3(35, 118, 7), Vector3(40, 111, 11), Vector3(45, 104, 22),
	Vector3(50, 97, 39), Vector3(55, 91, 62), Vector3(60, 85, 91),
	Vector3(64, 82, 120), Vector3(68, 79, 156), Vector3(91, 181, 156),
	Vector3(96, 177, 114), Vector3(100, 172, 87), Vector3(105, 167, 60),
	Vector3(110, 163, 38), Vector3(115, 159, 23), Vector3(120, 154, 13),
	Vector3(125, 149, 9), Vector3(140, 138, 8),
]

var _elapsed := 0.0
var _frame := -1


func _ready() -> void:
	_atlas.atlas = SPRITE_SHEET
	_set_frame(0)
	super()


func _fin_tip() -> Vector2:
	var previous: Vector3 = FIN_TIPS[0]
	for point: Vector3 in FIN_TIPS:
		if point.x > _frame:
			var tip := previous.lerp(point, inverse_lerp(previous.x, point.x, _frame))
			return Vector2(tip.y, tip.z)
		previous = point
	return super()


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	_elapsed = fmod(_elapsed + delta, FRAME_COUNT / FRAMES_PER_SECOND)
	_set_frame(int(_elapsed * FRAMES_PER_SECOND))


func _set_frame(frame: int) -> void:
	if frame == _frame:
		return
	_frame = frame
	_atlas.region = Rect2i(
		(frame % FRAME_COLUMNS) * FRAME_SIZE.x,
		(frame / FRAME_COLUMNS) * FRAME_SIZE.y,
		FRAME_SIZE.x,
		FRAME_SIZE.y
	)
