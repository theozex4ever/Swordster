class_name PinSlot
extends RefCounted
## One sword slot's pin state (issue #61, glossary term Pin): whether the slot key or button is down, how long, and the pin
## it earned. The run owns three of them (`GameRun.pin_slots`), one per slot rather than per sword, so a swap into a
## neighbouring slot never disturbs a pin. Every member is deterministic simulation state and is in the state digest by
## reflection (ADR 0003: the tether, the PIN tag and the recharge bar are drawn from it, never the other way round).
##
## A key goes through: down (a tap if it comes up within HOLD_TICKS) -> held (HOLD_TICKS reached: it will never swap) ->
## pin window (PIN_SECONDS from the moment the hold is decided, none if the slot is recharging then) -> up. The sword is
## actually pinned (`pinned`) while the window runs and the sword's ultimate is not running; the window keeps running through
## an ultimate, so a hold that outlasts one pins late, with whatever time the window has left. A hold decided during the
## recharge never pins.

## A key released before this many fixed ticks (0.2 s at 60 Hz) is a tap and swaps; one held this long pins and never swaps.
## The count is of real ticks (hitstop included), like the key itself.
const HOLD_TICKS: int = 12
## The longest a pin lasts, in gameplay seconds from the moment the hold is decided.
const PIN_SECONDS: float = 2.0
## After a pin that took hold ends (release, limit or Converge) the slot cannot pin again for this long.
const RECHARGE_SECONDS: float = 1.0
## The pin point is pulled back to this far from the player (the same clamp as Converge).
const RANGE: float = SwordDefs.CONVERGE_RANGE
## Pin windows end at this much time left or less, so float residue cannot buy an extra tick.
const WINDOW_EPSILON: float = 1e-6

## The key or button is down.
var down: bool = false
## Real ticks since it went down, counted until the hold is decided.
var held_ticks: int = 0
## The hold is decided: it reached HOLD_TICKS, so releasing it never swaps.
var holding: bool = false
## Touch: the point follows the enemy nearest the player. Otherwise it follows the run's pin cursor.
var at_nearest: bool = false
## Gameplay seconds the pin window has left (0 outside a hold, or once it ran out or was ended).
var window_left: float = 0.0
## The sword is pinned right now (read by the sword each tick, by the HUD and by the tether).
var pinned: bool = false
## The sword has been pinned at some point in this window, so ending it starts the recharge.
var started: bool = false
## Gameplay seconds until this slot can pin again.
var recharge_left: float = 0.0
## Where the pinned sword is held: already clamped to RANGE from the player. Meaningful while `pinned`.
var point: Vector2 = Vector2.ZERO


## Ends the pin window: the sword is free again and, if it had been pinned, the recharge starts. The key may still be
## down; it stays a hold (no swap on release) and cannot pin again until it is released and pressed anew.
func end_window() -> void:
	if started:
		recharge_left = RECHARGE_SECONDS
	window_left = 0.0
	started = false
	pinned = false


## The key came up (or was cancelled): everything but the recharge is forgotten.
func release() -> void:
	end_window()
	down = false
	held_ticks = 0
	holding = false
	at_nearest = false


## Whether a pin window is running (the hold decided and its time not used up), pinned or waiting for the ultimate to be over.
func window_open() -> bool:
	return holding and window_left > WINDOW_EPSILON


## 0..1 progress of the recharge for the HUD (1 = ready to pin).
func recharge_progress() -> float:
	return 1.0 - clampf(recharge_left / RECHARGE_SECONDS, 0.0, 1.0)
