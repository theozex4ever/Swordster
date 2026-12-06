class_name SwordBadge
extends Node2D
## The slot badge of an equipped sword: a small white number on a dark disc, upright whatever way the blade points, so it
## reads over any sword art (issue #60). A sword visual places it at the hilt and tells it the number (0 hides it). Purely
## cosmetic; shared by every visual set so the badges look alike.

const RADIUS: float = 7.0
const FONT_SIZE: int = 11

## The number shown, or 0 for no badge.
var number: int = 0
## How many times the badge has been drawn (checks read it to prove a shown badge really is drawn and a hidden one is not).
var draws: int = 0


func _init() -> void:
	name = "SlotBadge"
	visible = false
	# Crisp at this size even under a pixel-art (nearest) parent.
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR


func show_number(value: int) -> void:
	number = maxi(value, 0)
	visible = number > 0
	queue_redraw()


func _draw() -> void:
	if number <= 0:
		return
	draws += 1
	draw_circle(Vector2.ZERO, RADIUS + 1.0, Color(1.0, 1.0, 1.0, 0.85))
	draw_circle(Vector2.ZERO, RADIUS, Color(0.06, 0.06, 0.1, 0.92))
	var font: Font = ThemeDB.fallback_font
	var text: String = str(number)
	var width: float = font.get_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, -1.0, FONT_SIZE).x
	var ascent: float = font.get_ascent(FONT_SIZE)
	var height: float = font.get_height(FONT_SIZE)
	draw_string(font, Vector2(-width * 0.5, (ascent - height * 0.5)), text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, FONT_SIZE, Color.WHITE)
