class_name ArenaFloor
extends Node2D
## Draws the arena's base map: one baked image (art/map/arena_map.png, made from the grass, tilled-dirt and hills tilesets
## by tools/godot/gen_arena_map.gd), MAP_SCALE world pixels per image pixel with its top-left at MAP_ORIGIN, nearest-
## neighbour filtered. It covers the world and hills half a view beyond every wall, so the camera can follow the player
## right up to one. Purely cosmetic; MAP_ORIGIN and MAP_SCALE must agree with the generator's.

const MAP: Texture2D = preload("res://art/map/arena_map.png")
const MAP_ORIGIN: Vector2 = Vector2(-720.0, -720.0)
const MAP_SCALE: float = 3.0
## Behind the map, should anything ever show past it.
const BACKDROP_COLOR: Color = Color(0.29, 0.42, 0.2)


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


## The world rectangle the map covers.
static func map_rect() -> Rect2:
	return Rect2(MAP_ORIGIN, MAP.get_size() * MAP_SCALE)


func _draw() -> void:
	draw_rect(map_rect().grow(2000.0), BACKDROP_COLOR)
	draw_texture_rect(MAP, map_rect(), false)
