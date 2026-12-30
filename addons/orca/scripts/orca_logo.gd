@tool
extends TextureRect

# Both marks use 144 design units vertically, regardless of SVG import scale.
const DESIGN_HEIGHT := 144.0
const HAT_PATH := "res://addons/orca/assets/santa-hat.svg"
const HAT_SIZE := Vector2(96, 68)
const HAT_ANCHOR := Vector2(76, 33)
const HEADROOM := 30.0

var _atlas := AtlasTexture.new()
var _hat: Texture2D


func _ready() -> void:
	if texture != null:
		_atlas.atlas = texture
		_atlas.region = Rect2(Vector2.ZERO, texture.get_size())
	texture = _atlas
	visibility_changed.connect(_refresh_season)
	_refresh_season()


func _refresh_season() -> void:
	if is_visible_in_tree():
		var date := Time.get_date_dict_from_system()
		_set_date(date.month, date.day)


func _set_date(month: int, day: int) -> void:
	var show_hat := month == Time.MONTH_DECEMBER and day >= 24 and day <= 26
	if show_hat == (_hat != null):
		return
	# Optional artwork must never block the dock on a cold import.
	_hat = load(HAT_PATH) if show_hat and ResourceLoader.exists(HAT_PATH, "Texture2D") else null
	# AtlasTexture reports integer dimensions. Round the extra width so
	# proportional TextureRects keep their original layout at editor scale.
	var padding := (_atlas.region.size * (HEADROOM / DESIGN_HEIGHT)).round() if _hat else Vector2.ZERO
	_atlas.margin = Rect2(Vector2(padding.x * 0.5, padding.y), padding)
	queue_redraw()


func _fin_tip() -> Vector2:
	return Vector2(109, 8)


func _hat_rect() -> Rect2:
	var origin := _fin_tip() - HAT_ANCHOR
	# Crop at the surface of the waves as the fin dives.
	var height := clampf(122.0 - origin.y, 0.0, HAT_SIZE.y)
	return Rect2(origin, Vector2(HAT_SIZE.x, height))


func _draw() -> void:
	if _hat == null:
		return
	var rect := _hat_rect()
	if not rect.has_area():
		return
	var width := _atlas.region.size.aspect() * DESIGN_HEIGHT
	var ratio := size.y / (DESIGN_HEIGHT + HEADROOM)
	var offset := Vector2((size.x - width * ratio) * 0.5, HEADROOM * ratio)
	var dest := Rect2(offset + rect.position * ratio, rect.size * ratio)
	var source := Rect2(Vector2.ZERO, _hat.get_size() * rect.size / HAT_SIZE)
	# The site's shadow drops 1 px at 39 px wide. Shift the source so the
	# shadow shares the hat's waterline clip.
	var shadow := source
	shadow.position.y -= _hat.get_width() / 39.0
	draw_texture_rect_region(_hat, dest, shadow, Color("#18081146"))
	draw_texture_rect_region(_hat, dest, source)
