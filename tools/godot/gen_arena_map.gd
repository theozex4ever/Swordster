extends SceneTree
## Bakes the arena's base map, godot/art/map/arena_map.png, from the three 16 px tilesets in godot/art/map/tilesets/
## (grass, tilled dirt, hills; that folder has a .gdignore, so the sources are not imported or exported). The game draws
## the baked image as one texture (ArenaFloor), MAP_SCALE world pixels per image pixel, its top-left at
## MAP_ORIGIN; the values are repeated in ArenaFloor and must agree. Purely cosmetic: nothing here touches gameplay.
## The committed PNG is what the build uses; run this only to regenerate it:
##
##   godot --headless --script tools/godot/gen_arena_map.gd       (from the repository root)
##   godot --headless --path godot --import                        (then refresh the .import file)
##
## Output is deterministic (a fixed seed). Layout, in image pixels (world = image x 3 - 720):
##   grass everywhere, with sparse fill variants, tufts and flowers;
##   a tilled-dirt clearing at the centre and a few small dirt patches;
##   hills all around outside the walls, wide enough for a camera that follows the player right up to a wall (half a
##   1280 x 720 view past it): the north hill's cliff faces the arena, with a stair at its middle; a wood of trees and bushes
##   covers the hills beyond a clear strip along the walls. Nothing inside the arena looks solid.

const TILE: int = 16
const MAP_SCALE: int = 3
## The image's top-left in world pixels: MARGIN_CELLS tiles (240 image px, 720 world px) beyond the world's top-left corner.
const MARGIN_CELLS: int = 15
const MAP_ORIGIN: Vector2i = Vector2i(-720, -720)
const WORLD_SIZE: Vector2i = Vector2i(2600, 1800)
const SEED: int = 20261129

var _src: String = "godot/art/map/tilesets"
var _out: String = "godot/art/map/arena_map.png"
var _grass: Image
var _dirt: Image
var _hills: Image
var _map: Image
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _init() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.trim_prefix("--out=")
	_grass = _load("grass.png")
	_dirt = _load("tilled_dirt.png")
	_hills = _load("hills.png")
	_rng.seed = SEED
	var size: Vector2i = Vector2i(_to_image_x(WORLD_SIZE.x) + MARGIN_CELLS * TILE, _to_image_y(WORLD_SIZE.y) + MARGIN_CELLS * TILE)
	_map = Image.create_empty(size.x, size.y, false, Image.FORMAT_RGBA8)
	_lay_grass(size)
	_lay_dirt()
	_lay_hills(size)
	var error: Error = _map.save_png(_out)
	if error != OK:
		push_error("could not write %s (%s)" % [_out, error_string(error)])
		quit(1)
		return
	print("arena map: %s, %d x %d px" % [_out, size.x, size.y])
	quit(0)


func _load(file: String) -> Image:
	var image: Image = Image.load_from_file("%s/%s" % [_src, file])
	image.convert(Image.FORMAT_RGBA8)
	return image


static func _to_image_x(world_x: int) -> int:
	return roundi(float(world_x - MAP_ORIGIN.x) / float(MAP_SCALE))


static func _to_image_y(world_y: int) -> int:
	return roundi(float(world_y - MAP_ORIGIN.y) / float(MAP_SCALE))


## Blends tile `cell` of `sheet` onto the map with its top-left at `at` (image pixels).
func _put(sheet: Image, cell: Vector2i, at: Vector2i) -> void:
	_map.blend_rect(sheet, Rect2i(cell * TILE, Vector2i(TILE, TILE)), at)


## A weighted pick: `choices` is [[weight, cell], ...].
func _pick(choices: Array) -> Vector2i:
	var total: float = 0.0
	for choice: Array in choices:
		total += float(choice[0])
	var draw: float = _rng.randf() * total
	for choice: Array in choices:
		draw -= float(choice[0])
		if draw <= 0.0:
			return choice[1]
	return choices[choices.size() - 1][1]


# ------------------------------------------------------------------ grass
const GRASS_FILL: Array = [
	[60.0, Vector2i(1, 1)],
	[5.0, Vector2i(0, 5)], [5.0, Vector2i(1, 5)], [5.0, Vector2i(2, 5)],
	[5.0, Vector2i(0, 6)], [5.0, Vector2i(1, 6)], [5.0, Vector2i(2, 6)],
	[2.0, Vector2i(3, 5)], [2.0, Vector2i(4, 5)], [2.0, Vector2i(3, 6)], [2.0, Vector2i(4, 6)],
	[1.5, Vector2i(5, 5)], [1.5, Vector2i(5, 6)],
]
## Transparent tufts and flowers laid over the grass.
const GRASS_DECOR: Array = [
	[3.0, Vector2i(6, 5)], [3.0, Vector2i(7, 5)], [2.0, Vector2i(8, 5)], [2.0, Vector2i(9, 5)],
	[3.0, Vector2i(6, 6)], [3.0, Vector2i(7, 6)], [2.0, Vector2i(8, 6)],
]
const GRASS_DECOR_CHANCE: float = 0.035


func _lay_grass(size: Vector2i) -> void:
	for y: int in range(0, size.y, TILE):
		for x: int in range(0, size.x, TILE):
			_put(_grass, _pick(GRASS_FILL), Vector2i(x, y))
	for y: int in range(0, size.y, TILE):
		for x: int in range(0, size.x, TILE):
			if _rng.randf() < GRASS_DECOR_CHANCE:
				_put(_grass, _pick(GRASS_DECOR), Vector2i(x, y))


# ------------------------------------------------------------------ dirt
const DIRT_FILL: Array = [
	[70.0, Vector2i(1, 1)],
	[5.0, Vector2i(0, 5)], [5.0, Vector2i(1, 5)], [5.0, Vector2i(2, 5)],
	[5.0, Vector2i(0, 6)], [5.0, Vector2i(1, 6)], [5.0, Vector2i(2, 6)],
]
## The dirt clearing and patches, in cells of 16 image px counted from the world's top-left corner (its far corner lies
## in cell (54, 37)): [top-left cell, size in cells]. The clearing is centred on the world's centre.
const DIRT_PATCHES: Array = [
	[Vector2i(21, 15), Vector2i(12, 8)],
	[Vector2i(7, 6), Vector2i(4, 3)],
	[Vector2i(44, 5), Vector2i(3, 3)],
	[Vector2i(5, 28), Vector2i(3, 3)],
	[Vector2i(43, 29), Vector2i(4, 3)],
]
## Capsules and round specks: [cell, sheet cell of its first tile, length, horizontal].
const DIRT_SMALL: Array = [
	[Vector2i(18, 4), Vector2i(0, 3), 3, true],
	[Vector2i(33, 32), Vector2i(0, 3), 3, true],
	[Vector2i(2, 16), Vector2i(3, 0), 3, false],
	[Vector2i(51, 15), Vector2i(3, 0), 3, false],
	[Vector2i(13, 21), Vector2i(3, 3), 1, true],
	[Vector2i(38, 10), Vector2i(3, 3), 1, true],
	[Vector2i(26, 29), Vector2i(3, 3), 1, true],
	[Vector2i(36, 23), Vector2i(3, 3), 1, true],
	[Vector2i(10, 13), Vector2i(3, 3), 1, true],
]


func _lay_dirt() -> void:
	var offset: Vector2i = Vector2i(MARGIN_CELLS, MARGIN_CELLS)
	for patch: Array in DIRT_PATCHES:
		_lay_blob(_dirt, offset + patch[0], patch[1], DIRT_FILL)
	for small: Array in DIRT_SMALL:
		var cell: Vector2i = offset + small[0]
		var first: Vector2i = small[1]
		var length: int = small[2]
		var step: Vector2i = Vector2i(1, 0) if small[3] else Vector2i(0, 1)
		for k: int in length:
			_put(_dirt, first + step * k, (cell + step * k) * TILE)


## A closed rectangle of a 3 x 3 autotile (corners, edges, centre at sheet cells (0..2, 0..2)), `fill` choosing each centre.
func _lay_blob(sheet: Image, top_left: Vector2i, cells: Vector2i, fill: Array) -> void:
	for j: int in cells.y:
		for i: int in cells.x:
			var piece: Vector2i = Vector2i(0 if i == 0 else (2 if i == cells.x - 1 else 1), 0 if j == 0 else (2 if j == cells.y - 1 else 1))
			var cell: Vector2i = piece if piece != Vector2i(1, 1) else _pick(fill)
			_put(sheet, cell, (top_left + Vector2i(i, j)) * TILE)


# ------------------------------------------------------------------ hills
const HILL_FILL: Array = [[1.0, Vector2i(1, 1)]]
## Trees and bushes, each a single transparent tile, stood only on the hills.
const HILL_PROPS: Array = [[1.0, Vector2i(6, 6)], [1.0, Vector2i(7, 6)]]
## The clear strip along the walls (image px, about 80 world px) and how full the wood beyond it is.
const WOOD_CLEARANCE: int = 26
const WOOD_DENSITY: float = 0.72


func _lay_hills(size: Vector2i) -> void:
	var west: int = _to_image_x(0)
	var north: int = _to_image_y(0)
	var east: int = _to_image_x(WORLD_SIZE.x)
	var south: int = _to_image_y(WORLD_SIZE.y)
	# north: one long hill whose cliff (its last row) ends at the world's top edge; west and east hills stand under it, and
	# a south hill between them. Each is a closed blob with rounded ends, so where two meet they read as neighbouring hills.
	_hill(Vector2i(0, 0), Vector2i(size.x, north))
	_hill(Vector2i(0, north), Vector2i(west, size.y - north))
	_hill(Vector2i(east, north), Vector2i(size.x - east, size.y - north))
	_hill(Vector2i(west, south), Vector2i(east - west, size.y - south))
	# a stair down the north cliff, at the arena's middle
	var middle: int = _to_image_x(WORLD_SIZE.x / 2) - TILE
	for j: int in 2:
		for i: int in 2:
			_put(_hills, Vector2i(9 + i, 5 + j), Vector2i(middle + i * TILE, north - 2 * TILE + j * TILE))
	# the wood: a jittered grid of trees and bushes over the hills, clear of a strip along the walls and of the stair
	var arena: Rect2i = Rect2i(west, north, east - west, south - north)
	var stair: Rect2i = Rect2i(middle - 2 * TILE, north - 6 * TILE, 6 * TILE, 6 * TILE)
	var spots: Array[Vector2i] = []
	for y: int in range(-8, size.y, 20):
		for x: int in range(-8, size.x, 22):
			var spot: Vector2i = Vector2i(x + _rng.randi_range(-6, 6) + (11 if (y / 20) % 2 == 1 else 0), y + _rng.randi_range(-5, 5))
			var foot: Vector2i = spot + Vector2i(TILE / 2, TILE)
			if arena.grow(WOOD_CLEARANCE).has_point(foot) or stair.has_point(foot):
				continue
			# nothing on the north cliff or the rim just under it, nor across the edges where the hills meet
			var body: Rect2i = Rect2i(spot, Vector2i(TILE, TILE))
			if body.intersects(Rect2i(0, north - TILE, size.x, 2 * TILE)) or body.intersects(Rect2i(west - 4, north, 8, size.y)) or body.intersects(Rect2i(east - 4, north, 8, size.y)):
				continue
			if _rng.randf() < WOOD_DENSITY:
				spots.append(spot)
	# drawn top to bottom, so each tree stands in front of the ones behind it
	spots.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.y < b.y or (a.y == b.y and a.x < b.x))
	for spot: Vector2i in spots:
		_put(_hills, _pick(HILL_PROPS), spot)


## A closed hill blob covering `rect` (position, size) in image pixels: the 3 x 3 pieces at sheet cells (0..2, 0..2),
## whose last row carries the cliff. Sizes need not be whole tiles: the last column and row are pulled back to end exactly.
func _hill(at: Vector2i, size: Vector2i) -> void:
	var xs: Array[int] = _steps(at.x, size.x)
	var ys: Array[int] = _steps(at.y, size.y)
	for j: int in ys.size():
		for i: int in xs.size():
			var piece: Vector2i = Vector2i(0 if i == 0 else (2 if i == xs.size() - 1 else 1), 0 if j == 0 else (2 if j == ys.size() - 1 else 1))
			_put(_hills, piece, Vector2i(xs[i], ys[j]))


## Tile positions from `start` covering `length` pixels, the last one ending exactly at start + length.
static func _steps(start: int, length: int) -> Array[int]:
	var found: Array[int] = []
	var at: int = start
	while at + TILE < start + length:
		found.append(at)
		at += TILE
	found.append(start + length - TILE)
	return found
