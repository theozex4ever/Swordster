class_name PlaceholderEnemyVisual
extends EnemyVisual
## Temporary drawn enemies with a distinct silhouette per type, so a crowd reads
## at a glance without final art:
##   * husk   - mid-size red disc with two eyes (the baseline),
##   * runner - small orange disc ringed by spinning spikes (fast, fragile),
##   * spitter - mid-size green disc with a forward snout that swells and glows
##     (with a dashed aim line) while it winds up a shot,
##   * brute  - large dark-purple armoured body with a bright rim and horns.
## Every size here is the visual's own; none feeds collision or reach. A white
## dashed ring marks an enemy that is stunned or flying (knocked back).
## Conditions (read from a `ConditionView`): poison greens the body more with each
## stack, burning pulses the rim orange inside a warm glow, a chilled enemy's rim turns
## icy blue, a frozen one goes pale inside a hexagonal ice shell; small pips above the
## health bar mark fire and a freeze always, and poison and chill only from 2 stacks (see `condition_pips`). An armed enemy carries its sword beside it, bobbing,
## in the sword's element colour and size, with a glow in the sword's rarity colour (a miniature of the drop it will leave).

const HUSK_COLOR: Color = Color(0.84, 0.28, 0.34)
const RUNNER_COLOR: Color = Color(1.0, 0.55, 0.27)
const BRUTE_COLOR: Color = Color(0.67, 0.35, 0.86)
const SPITTER_COLOR: Color = Color(0.51, 0.82, 0.35)
## Warning glow of a spitter's shot; the orbs it fires share it (see EffectsLayer).
const SPIT_GLOW: Color = Color(0.78, 1.0, 0.45)
const EYE_COLOR: Color = Color(1.0, 0.94, 0.78)
## Condition palette: the elements' colours (the same ones a sword is tinted with).
const FIRE_COLOR: Color = Color(1.0, 0.46, 0.17)
const ICE_COLOR: Color = Color(0.47, 0.80, 1.0)
const POISON_COLOR: Color = Color(0.52, 0.90, 0.26)
const FROZEN_COLOR: Color = Color(0.82, 0.94, 1.0)
## Poison and chill get a pip only from this many stacks (one stack is just the body tint).
const PIP_MIN_STACKS: int = 2

var _kind: StringName = EnemyDefs.HUSK
var _body_radius: float = 16.0
var _facing: Vector2 = Vector2.LEFT
var _flash: float = 0.0
var _squash: float = 0.0
var _hp_fraction: float = 1.0
var _stunned: bool = false
var _telegraph: float = 0.0
var _conditions: ConditionView = ConditionView.new()
## The sword this enemy carries (null when unarmed): drawn beside it. Cosmetic: the drop is the simulation's.
var _armed: SwordSpec = null
## How many times the carried sword has been drawn (checks read it to prove an armed enemy really shows its sword).
var carried_draws: int = 0
## How many condition pips have been drawn (checks read it to prove the pips named by `condition_pips` really are drawn).
var pips_drawn: int = 0
## Cosmetic clock for spinning parts; advances once per fixed tick.
var _clock: float = 0.0


## Placeholder palette per enemy type (also tints spawn telegraphs).
static func color_of(kind: StringName) -> Color:
	match kind:
		EnemyDefs.RUNNER:
			return RUNNER_COLOR
		EnemyDefs.BRUTE:
			return BRUTE_COLOR
		EnemyDefs.SPITTER:
			return SPITTER_COLOR
		_:
			return HUSK_COLOR


## Placeholder body radius per enemy type: the prototype's drawn size, kept
## here as a plain visual setting rather than read from collision.
static func visual_radius_of(kind: StringName) -> float:
	match kind:
		EnemyDefs.RUNNER:
			return 11.0
		EnemyDefs.BRUTE:
			return 30.0
		EnemyDefs.SPITTER:
			return 15.0
		_:
			return 16.0


func _on_setup(kind: StringName) -> void:
	_kind = kind
	_body_radius = visual_radius_of(kind)


func _on_conditions(view: ConditionView) -> void:
	_conditions = view
	queue_redraw()


func _on_armed(spec: SwordSpec) -> void:
	_armed = spec
	queue_redraw()


func _on_pose(facing: Vector2, flash: float, squash: float, hp_fraction: float, stunned: bool, telegraph: float) -> void:
	_telegraph = telegraph
	_facing = facing
	_flash = flash
	_squash = squash
	_hp_fraction = hp_fraction
	_stunned = stunned
	_clock += GameRun.TICK_DT
	queue_redraw()


func _draw() -> void:
	var radius: float = _body_radius
	var base: Color = _condition_tint(color_of(_kind))
	draw_circle(Vector2(0.0, radius * 0.4), radius, Color(0.0, 0.0, 0.0, 0.35))
	if _conditions.burning:
		draw_circle(Vector2.ZERO, radius * 1.6, Color(FIRE_COLOR, 0.16))
	var stretch: float = 1.0 + _squash * 0.18
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(stretch, 1.0 / stretch))
	var rim: Color = base.lerp(Color.WHITE, clampf(_flash * 6.0, 0.0, 1.0))
	match _kind:
		EnemyDefs.RUNNER:
			_draw_runner(radius, rim)
		EnemyDefs.BRUTE:
			_draw_brute(radius, base, rim)
		EnemyDefs.SPITTER:
			_draw_spitter(radius, base, rim)
		_:
			draw_circle(Vector2.ZERO, radius, rim)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	_draw_eyes(radius)
	if _armed != null:
		_draw_carried_sword(radius)
	if _kind == EnemyDefs.SPITTER and _telegraph > 0.0:
		_draw_spit_telegraph(radius)
	if _conditions.frozen:
		_draw_ice_shell(radius)
	if _stunned:
		_draw_stun_ring(radius)
	if _hp_fraction < 1.0:
		var width: float = radius * 2.0
		draw_rect(Rect2(-width * 0.5, -radius - 10.0, width, 4.0), Color(0.0, 0.0, 0.0, 0.6))
		draw_rect(Rect2(-width * 0.5, -radius - 10.0, width * _hp_fraction, 4.0), Color(0.95, 0.35, 0.4))
	_draw_condition_pips(radius)


## The body colour under the enemy's conditions (prototype `draw_enemy`): poison
## greens it by stack, burning pulses it toward fire, a chill cools it, a freeze
## blanches it. Purely a look: nothing here reads back into the run.
func _condition_tint(color: Color) -> Color:
	var tinted: Color = color
	if _conditions.poison_stacks > 0:
		tinted = tinted.lerp(POISON_COLOR.darkened(0.3), 0.2 + 0.1 * float(_conditions.poison_stacks))
	if _conditions.burning:
		tinted = tinted.lerp(FIRE_COLOR, 0.5 + 0.2 * sin(_clock * 20.0))
	if _conditions.frozen:
		tinted = tinted.lerp(FROZEN_COLOR, 0.8)
	elif _conditions.chilled:
		tinted = tinted.lerp(ICE_COLOR, 0.6)
	return tinted


func _draw_ice_shell(radius: float) -> void:
	var shell: float = radius * 1.25
	var points: PackedVector2Array = PackedVector2Array()
	for corner: int in 7:
		points.append(SimMath.polar(float(corner % 6) * TAU / 6.0 + 0.3, shell * (1.0 if corner % 2 == 1 else 0.8)))
	draw_circle(Vector2.ZERO, radius * 1.4, Color(ICE_COLOR, 0.2))
	draw_polyline(points, Color(0.86, 0.96, 1.0), 2.0)


## The pips above the health bar, left to right: a burning enemy always shows a fire pip and a frozen one an ice pip with a
## pale ring; poison and chill show a (white-ringed) pip only from `PIP_MIN_STACKS` stacks, because a single stack already
## shows as the body tint. Each is `{"element", "color", "count"}`: `count` is the stacks (1 for fire and a freeze).
func condition_pips() -> Array[Dictionary]:
	var pips: Array[Dictionary] = []
	if _conditions.burning:
		pips.append({"element": &"fire", "color": FIRE_COLOR, "count": 1})
	if _conditions.poison_stacks >= PIP_MIN_STACKS:
		pips.append({"element": &"poison", "color": POISON_COLOR, "count": _conditions.poison_stacks})
	if _conditions.frozen:
		pips.append({"element": &"frozen", "color": ICE_COLOR, "count": 1})
	elif _conditions.chilled and _conditions.chill_stacks >= PIP_MIN_STACKS:
		pips.append({"element": &"chill", "color": ICE_COLOR, "count": _conditions.chill_stacks})
	return pips


func _draw_condition_pips(radius: float) -> void:
	var pips: Array[Dictionary] = condition_pips()
	var y: float = -radius - 16.0
	var x: float = -float(pips.size() - 1) * 6.0
	for pip: Dictionary in pips:
		pips_drawn += 1
		draw_circle(Vector2(x, y), 4.0, pip["color"])
		if pip["element"] == &"frozen":
			draw_arc(Vector2(x, y), 4.0, 0.0, TAU, 12, FROZEN_COLOR, 2.0)
		elif int(pip["count"]) > 1:
			draw_arc(Vector2(x, y), 4.0, 0.0, TAU, 12, Color.WHITE, 1.0)
		x += 12.0


func _draw_runner(radius: float, rim: Color) -> void:
	for spike: int in 5:
		var angle: float = _clock * 6.0 + float(spike) * TAU / 5.0
		draw_line(SimMath.polar(angle, radius * 0.8), SimMath.polar(angle, radius * 1.55), rim, 2.5)
	draw_circle(Vector2.ZERO, radius, rim)


func _draw_brute(radius: float, base: Color, rim: Color) -> void:
	draw_circle(Vector2.ZERO, radius, base.darkened(0.55).lerp(Color.WHITE, clampf(_flash * 6.0, 0.0, 1.0)))
	draw_arc(Vector2.ZERO, radius, 0.0, TAU, 40, rim, 4.0)
	draw_arc(Vector2.ZERO, radius * 0.6, 0.0, TAU, 28, base.darkened(0.2), 2.0)
	for side: float in [-1.0, 1.0]:
		var root: Vector2 = Vector2(side * radius * 0.6, -radius * 0.7)
		draw_line(root, root + Vector2(side * 8.0, -12.0), rim, 4.0)


## A disc with a darker core and a snout pointing at the player, so a spitter
## reads as "faces me, shoots" even before it glows.
func _draw_spitter(radius: float, base: Color, rim: Color) -> void:
	var side: Vector2 = Vector2(-_facing.y, _facing.x)
	var snout: PackedVector2Array = PackedVector2Array([
		_facing * radius * 0.6 + side * radius * 0.55,
		_facing * radius * 1.55,
		_facing * radius * 0.6 - side * radius * 0.55,
	])
	draw_colored_polygon(snout, rim.darkened(0.2))
	draw_circle(Vector2.ZERO, radius, rim)
	draw_arc(Vector2.ZERO, radius * 0.55, 0.0, TAU, 20, base.darkened(0.45), 2.5)


## The shot's wind-up: a glow that swells at the muzzle, a ring tightening on the
## body and a dashed aim line growing toward the player. Pure presentation; the
## 0..1 progress comes from the simulation.
func _draw_spit_telegraph(radius: float) -> void:
	var muzzle: Vector2 = _facing * radius * 1.55
	draw_circle(muzzle, 5.0 + 11.0 * _telegraph, Color(SPIT_GLOW.r, SPIT_GLOW.g, SPIT_GLOW.b, 0.25 + 0.55 * _telegraph))
	draw_circle(muzzle, 2.0 + 4.0 * _telegraph, Color(1.0, 1.0, 0.9, 0.9))
	draw_arc(Vector2.ZERO, radius + 10.0 - 6.0 * _telegraph, 0.0, TAU, 28, Color(SPIT_GLOW.r, SPIT_GLOW.g, SPIT_GLOW.b, 0.35 + 0.5 * _telegraph), 2.0)
	var reach: float = 40.0 + 120.0 * _telegraph
	var dash: float = 10.0
	var at: float = radius * 1.9
	var on: bool = true
	while at < radius * 1.9 + reach:
		if on:
			draw_line(_facing * at, _facing * minf(at + dash, radius * 1.9 + reach), Color(SPIT_GLOW.r, SPIT_GLOW.g, SPIT_GLOW.b, 0.2 + 0.5 * _telegraph), 2.0)
		on = not on
		at += dash


## The sword an armed enemy carries (prototype: the sword drawn at 0.6 of its size beside the body, bobbing, in its element's
## colour inside a glow in its rarity's colour), so the choice a kill offers can be read before it is made.
func _draw_carried_sword(radius: float) -> void:
	carried_draws += 1
	var side: Vector2 = Vector2(-_facing.y, _facing.x)
	var at: Vector2 = side * (radius + 12.0) - Vector2(0.0, 10.0 + sin(_clock * 3.0) * 3.0)
	var rarity: int = _armed.rarity
	var tint: Color = PlaceholderSwordVisual.ELEMENT_COLORS.get(_armed.element, Color.WHITE)
	draw_circle(at, 22.0 + 6.0 * float(rarity), Color(SwordDefs.RARITY_COLORS[rarity], 0.3))
	var scale: float = 0.6 * SwordDefs.RARITY_SIZE[rarity]
	var length: float = SwordDefs.base_length(_armed.type_id) * scale
	var width: float = (14.0 if _armed.type_id == SwordDefs.COLOSSUS else 9.0 if _armed.type_id == SwordDefs.WARDEN else 6.0) * scale
	var heading: Vector2 = SimMath.polar(atan2(_facing.y, _facing.x) - 0.6)
	var across: Vector2 = Vector2(-heading.y, heading.x)
	var base: Vector2 = at - heading * length * 0.35
	var blade: PackedVector2Array = PackedVector2Array([
		base + across * width * 0.5,
		base + heading * length * 0.8 + across * width * 0.5,
		base + heading * length,
		base + heading * length * 0.8 - across * width * 0.5,
		base - across * width * 0.5,
	])
	draw_colored_polygon(blade, tint.lerp(Color.WHITE, 0.55))
	draw_line(base + across * width * 1.4, base - across * width * 1.4, tint, 2.0)
	draw_line(base, base - heading * length * 0.25, tint.darkened(0.55), 2.0)


func _draw_eyes(radius: float) -> void:
	var side: Vector2 = Vector2(-_facing.y, _facing.x)
	for sign_value: float in [-1.0, 1.0]:
		var at: Vector2 = _facing * radius * 0.45 + side * sign_value * radius * 0.32 - Vector2(0.0, radius * 0.1)
		draw_circle(at, maxf(2.0, radius * 0.14), EYE_COLOR)


func _draw_stun_ring(radius: float) -> void:
	var ring: float = radius + 6.0
	var dashes: int = 8
	for dash: int in dashes:
		var start: float = -_clock * 5.0 + float(dash) * TAU / float(dashes)
		draw_arc(Vector2.ZERO, ring, start, start + TAU / float(dashes) * 0.55, 6, Color(1.0, 1.0, 1.0, 0.85), 2.0)
