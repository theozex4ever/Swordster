class_name SwordVisual
extends Node2D
## Replaceable spirit-sword presentation contract (ADR 0003).
##
## The run hands a visual the sword's logical pose (position, blade angle) and
## action phase. Animation follows the phase; it never delivers damage, never
## advances the sword's state and never feeds anything back. Texture size,
## pivot, lift and orientation are local to the visual. Reach and hit geometry
## stay in `SwordState`.
##
## Readability cues (issue #60), for an EQUIPPED sword only (a dropped sword is never told them, so it shows none):
## `apply_slot` says which sword slot it fills (a badge number at its hilt) and `apply_ultimate_ready` whether that slot's
## ultimate may be triggered (a steady glow, plus one flash at the moment it becomes ready). The base class owns the
## transition logic so every visual set flashes at exactly the same moments; a set only decides how the glow, the flash
## and the badge look. Cosmetic: nothing here is read by the simulation.

## Seconds the one-off "ultimate ready" flash takes to fade, and the brightness of the steady glow and of the flash
## (`ready_glow_alpha` is what a set draws its glow with).
const READY_FLASH_TIME: float = 0.4
const READY_GLOW_ALPHA: float = 0.4
const READY_FLASH_ALPHA: float = 0.45
## The ready glow's colour: pale gold, so the sword's element colour (and its rarity ring) keep their own meaning.
const READY_COLOR: Color = Color(1.0, 0.93, 0.62)

## How many times the "ready" flash has started (checks read it: once per transition to ready, never on load).
var ready_flashes: int = 0
var _slot: int = -1
var _ultimate_ready: bool = false
var _ready_known: bool = false
## 1 right after the sword becomes ready, easing to 0 over `READY_FLASH_TIME`.
var _ready_flash: float = 0.0


## Called once when the sword is equipped.
func setup(spec: SwordSpec) -> void:
	_on_setup(spec)


## Called every fixed tick. `phase` is a `SwordState.Phase` value.
func apply_pose(world_position: Vector2, angle: float, phase: int) -> void:
	position = world_position
	_ready_flash = maxf(0.0, _ready_flash - GameRun.TICK_DT / READY_FLASH_TIME)
	_on_pose(angle, phase)


## Called every fixed tick with the sword's height above the ground, in px. Only a Colossus keeps one in
## the simulation (the prototype's `z`: it decides when its slam lands); it is read-only here, so a visual
## may draw its sword as high as it likes, or ignore it, without changing a single outcome.
func apply_altitude(height: float) -> void:
	_on_altitude(height)


## Called every fixed tick for an equipped sword with how strongly its slot has just been refreshed (1 right after a
## swap, easing to 0): a visual may brighten for it or ignore it. Cosmetic only.
func apply_flash(amount: float) -> void:
	_on_flash(amount)


## Called every fixed tick INSTEAD of `apply_altitude` for a sword that lies in the arena as a dropped pickup: the
## height, in px, it hovers above its shadow (bobbing). A pickup is posed point-down (`apply_pose` is given the angle).
func apply_hover(height: float) -> void:
	_on_hover(height)


## Called every fixed tick for an equipped sword with the sword slot it fills (0-based: slot 0 is key 1). The visual shows
## `slot + 1` as a badge at the hilt, so it follows the slot through swaps.
func apply_slot(slot: int) -> void:
	if slot != _slot:
		_slot = slot
		_on_slot(slot)


## Called every fixed tick for an equipped sword with `SwordState.ultimate_ready()`. The first call only learns the state (a
## sword that is ready when it first appears does not flash); after that, each change to ready starts one flash.
func apply_ultimate_ready(is_ready: bool) -> void:
	var became_ready: bool = _ready_known and is_ready and not _ultimate_ready
	_ready_known = true
	_ultimate_ready = is_ready
	if became_ready:
		_ready_flash = 1.0
		ready_flashes += 1
	_on_ultimate_ready(is_ready)


## The sword slot number the badge shows (1, 2, 3...), or 0 when this sword shows none (a dropped sword, or one never told).
func slot_number() -> int:
	return _slot + 1 if _slot >= 0 else 0


func is_ultimate_ready() -> bool:
	return _ultimate_ready


## How bright the ready glow is right now: 0 unless the ultimate is ready, a steady level while it is, and brighter
## during the flash.
func ready_glow_alpha() -> float:
	return READY_GLOW_ALPHA + READY_FLASH_ALPHA * _ready_flash if _ultimate_ready else 0.0


## Called when the visual is first shown so interpolation does not smear.
func snap() -> void:
	reset_physics_interpolation()


func _on_setup(_spec: SwordSpec) -> void:
	pass


func _on_pose(_angle: float, _phase: int) -> void:
	pass


func _on_altitude(_height: float) -> void:
	pass


func _on_flash(_amount: float) -> void:
	pass


func _on_hover(_height: float) -> void:
	pass


func _on_slot(_slot_index: int) -> void:
	pass


func _on_ultimate_ready(_is_ready: bool) -> void:
	pass
