class_name GameCommand
extends RefCounted
## One gameplay command. Keyboard and touch input both translate into these;
## automated checks submit the very same commands.

enum Kind { MOVE, PAUSE, RESUME, TOGGLE_PAUSE, DASH, RESTART, RESTART_FROM_KEY, DEV_SHOVE, TOGGLE_ENCOUNTER, ULTIMATE, CONVERGE, TOGGLE_RANGES, SWAP, TOGGLE_HELP, SLOT_PRESS, SLOT_RELEASE, PIN_AIM }

var kind: Kind = Kind.MOVE
## Only meaningful for MOVE. Magnitude is clamped to 1 by the run.
var axis: Vector2 = Vector2.ZERO
## Only meaningful for ULTIMATE and SWAP (and `point` / `at_nearest` for CONVERGE): the sword slot (ultimate: 0 = Q,
## 1 = E, 2 = R; swap: 0 = key 1, 1 = key 2, 2 = key 3), the world point an ULTIMATE or CONVERGE is aimed at, and
## whether to aim at the nearest enemy instead (touch).
var slot: int = 0
var point: Vector2 = Vector2.ZERO
var at_nearest: bool = false
## Only meaningful for SLOT_RELEASE: the key or finger was taken away (focus lost, a finger slid off, a restart) rather than
## lifted, so a tap does not swap.
var cancelled: bool = false


static func move_axis(axis_value: Vector2) -> GameCommand:
	var command: GameCommand = GameCommand.new()
	command.kind = Kind.MOVE
	command.axis = axis_value
	return command


static func pause() -> GameCommand:
	return _of(Kind.PAUSE)


static func resume() -> GameCommand:
	return _of(Kind.RESUME)


static func toggle_pause() -> GameCommand:
	return _of(Kind.TOGGLE_PAUSE)


static func dash() -> GameCommand:
	return _of(Kind.DASH)


## The on-screen Restart button: always restarts (and un-pauses), like the
## prototype's touch "restart" action.
static func restart() -> GameCommand:
	return _of(Kind.RESTART)


## The restart half of the R key: only restarts once the death screen is up and
## does nothing while alive. While alive R is the slot-three ultimate key; the
## input translator sends `ultimate(2, ...)` first and this after it, so a dead
## player's R can never start an ultimate on the freshly restarted run.
static func restart_from_key() -> GameCommand:
	return _of(Kind.RESTART_FROM_KEY)


## Triggers the ultimate of sword slot `slot_value` aimed at a world point (the
## mouse cursor in world coordinates). Refused while paused or dead, while that
## slot's ultimate is active or recharging, or when the slot holds no sword.
static func ultimate(slot_value: int, world_point: Vector2) -> GameCommand:
	var command: GameCommand = _of(Kind.ULTIMATE)
	command.slot = slot_value
	command.point = world_point
	return command


## Same, aimed at the nearest living enemy, or 300 px ahead of the player when
## there is none (the prototype's touch aiming, `Game.auto_aim`).
static func ultimate_at_nearest(slot_value: int) -> GameCommand:
	var command: GameCommand = _of(Kind.ULTIMATE)
	command.slot = slot_value
	command.at_nearest = true
	return command


## Converge: all equipped swords strike a world point (the mouse cursor in world coordinates, or a tapped
## arena point). Refused while paused or dead and while the shared cooldown runs; a point farther than the
## command's range is pulled back onto it, measured from the player.
static func converge(world_point: Vector2) -> GameCommand:
	var command: GameCommand = _of(Kind.CONVERGE)
	command.point = world_point
	return command


## Same, aimed at the nearest living enemy, or 300 px ahead of the player when there is none (the
## prototype's touch Converge button, `Game.auto_aim`).
static func converge_at_nearest() -> GameCommand:
	var command: GameCommand = _of(Kind.CONVERGE)
	command.at_nearest = true
	return command


## Shows or hides the attack ranges (Tab or G): a ring around the player per equipped sword. Ignored
## while paused or dead, as in the prototype.
static func toggle_ranges() -> GameCommand:
	return _of(Kind.TOGGLE_RANGES)


## Shows or hides the help overlay (H). Ignored while paused or dead, as in the prototype.
static func toggle_help() -> GameCommand:
	return _of(Kind.TOGGLE_HELP)


## Swaps the nearest pickup within reach into sword slot `slot_value` (keys 1 / 2 / 3 are slots 0 / 1 / 2). Keys and touch
## buttons no longer send this themselves (a tap's release does, through `slot_release`); it stays the swap itself. Refused
## while paused or dead, when the slot holds no sword and when no pickup is within reach (that one also produces a visible
## refusal cue). The old sword comes back as a pickup and the slot keeps its ultimate recharge.
static func swap(slot_value: int) -> GameCommand:
	var command: GameCommand = _of(Kind.SWAP)
	command.slot = slot_value
	return command


## A sword slot's key or button went down (issue #61: keys 1 / 2 / 3 and the touch SLOT buttons). Nothing happens yet: the
## run waits to see whether it comes up within PinSlot.HOLD_TICKS (a tap, which swaps on release) or is held (a pin that
## never swaps). `world_point` is the cursor in world coordinates, where a keyboard pin holds the sword until `pin_aim`
## moves it. Ignored while paused or dead, for a slot already down and for a slot the run has no card for.
static func slot_press(slot_value: int, world_point: Vector2) -> GameCommand:
	var command: GameCommand = _of(Kind.SLOT_PRESS)
	command.slot = slot_value
	command.point = world_point
	return command


## Same, for touch: a pin follows the enemy nearest the player (or hovers 300 px ahead of it), like STRIKE.
static func slot_press_at_nearest(slot_value: int) -> GameCommand:
	var command: GameCommand = _of(Kind.SLOT_PRESS)
	command.slot = slot_value
	command.at_nearest = true
	return command


## The slot's key or button came up. A tap (released before PinSlot.HOLD_TICKS) swaps now, exactly as `swap` does, and
## is refused the same way; a hold ends its pin and never swaps. `cancelled` is a release that is not a lift: nothing swaps.
## Ignored for a slot that is not down.
static func slot_release(slot_value: int, cancelled_value: bool = false) -> GameCommand:
	var command: GameCommand = _of(Kind.SLOT_RELEASE)
	command.slot = slot_value
	command.cancelled = cancelled_value
	return command


## Where the cursor is now, in world coordinates: every keyboard pin follows it, each tick, within PinSlot.RANGE of the
## player. Sent every tick while a slot key is held.
static func pin_aim(world_point: Vector2) -> GameCommand:
	var command: GameCommand = _of(Kind.PIN_AIM)
	command.point = world_point
	return command


## DEVELOPMENT FIXTURE: launches the enemies around the player like a heavy
## blow. Does nothing unless the scenario enables `dev_shove`.
static func dev_shove() -> GameCommand:
	return _of(Kind.DEV_SHOVE)


## DEVELOPMENT FIXTURE: cycles to the next dev encounter (normal -> crowd ->
## spitters -> normal) and restarts play in it.
static func toggle_encounter() -> GameCommand:
	return _of(Kind.TOGGLE_ENCOUNTER)


static func _of(kind_value: Kind) -> GameCommand:
	var command: GameCommand = GameCommand.new()
	command.kind = kind_value
	return command
