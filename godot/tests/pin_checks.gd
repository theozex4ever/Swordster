class_name PinChecks
extends RefCounted
## Behavioural checks for pinning a spirit sword with a held slot key (issue #61, glossary term Pin). Like the earlier slices'
## checks they drive the real `GameRun` through `GameCommand`s (or the real Main scene with real key events), advance fixed
## ticks and observe outcomes. The rules come from the issue and docs/design/design-direction.md (S1, section 12 decision 3):
## docs/reference/pinning.md lists them with the departures from the prototype.

const CENTER: Vector2 = Vector2(1300.0, 900.0)
const PARKED: float = 99.0
## 0.2 s at 60 Hz, written out so a changed `PinSlot.HOLD_TICKS` is a failing check and not a shifted one.
const HOLD: int = 12
## Where the cursor points in most checks: 300 px east of the player, inside the 460 px clamp.
const EAST: Vector2 = Vector2(300.0, 0.0)
## A start cooldown that keeps a sword from attacking until after the 12 ticks a hold takes to be decided (it would otherwise
## strike what is beside the player before the pin begins, which is true to the rules and not what these checks look at).
const SLOW: float = 0.5

var _check: Callable
var _tree: SceneTree
var _serial: int = 5000


func _init(check_function: Callable, tree: SceneTree) -> void:
	_check = check_function
	_tree = tree


func run_all() -> void:
	if not CheckFocus.includes("pin"):
		return
	_check_tap_and_hold_split()
	_check_refused_tap_and_held_drop()
	_check_held_slot_never_swaps()
	_check_cursor_point()
	_check_touch_point()
	_check_attack_range_of_the_point()
	_check_hits_stay_within_range_of_the_point()
	_check_hover()
	_check_limit_and_recharge()
	_check_ultimate()
	_check_converge()
	_check_pause_death_and_cancel()
	_check_digest()
	_check_translator()
	await _check_main_scene()


# --------------------------------------------------------------- helpers
func _ok(label: String, condition: bool, detail: String = "") -> void:
	_check.call(label, condition, detail)


func _near(a: float, b: float, tolerance: float) -> bool:
	return absf(a - b) <= tolerance


func _near_point(a: Vector2, b: Vector2, tolerance: float) -> bool:
	return a.distance_to(b) <= tolerance


## A standing foe (900 HP, speed 0) `offset` from the player.
func _foe(offset: Vector2) -> EnemyPlacement:
	var placement: EnemyPlacement = EnemyPlacement.make(EnemyDefs.HUSK, CENTER + offset)
	placement.speed_scale = 0.0
	placement.hp = 900.0
	return placement


## Fang (slot 0), Warden (slot 1) and Colossus (slot 2), all Common, each with its own start cooldown (PARKED: it never attacks),
## the player at CENTER, standing foes where `foes` says (offsets from the player), no waves and no crits.
func _scenario(foes: Array = [], cooldowns: Array = [PARKED, PARKED, PARKED]) -> RunScenario:
	var scenario: RunScenario = RunScenario.new()
	scenario.seed = 61
	scenario.waves_enabled = false
	scenario.crit_chance = 0.0
	scenario.start_position = CENTER
	var loadout: Array[SwordSpec] = [SwordSpec.make(SwordDefs.FANG, 0, &"poison"), SwordSpec.make(SwordDefs.WARDEN, 0, &"ice"), SwordSpec.make(SwordDefs.COLOSSUS, 0, &"fire")]
	scenario.loadout = loadout
	var starts: Array[float] = []
	for value: Variant in cooldowns:
		starts.append(float(value))
	scenario.sword_start_cooldowns = starts
	var placements: Array[EnemyPlacement] = []
	for offset: Variant in foes:
		placements.append(_foe(offset as Vector2))
	scenario.initial_enemies = placements
	return scenario


func _run(foes: Array = [], cooldowns: Array = [PARKED, PARKED, PARKED]) -> GameRun:
	return GameRun.new(_scenario(foes, cooldowns))


func _steps(run: GameRun, count: int) -> void:
	for i: int in count:
		run.step()


## Puts a Mythic Frost Pike on the ground `offset` from the player, within swap reach.
func _drop(run: GameRun, offset: Vector2 = Vector2(20.0, -30.0)) -> PickupState:
	_serial += 1
	var pickup: PickupState = PickupState.make(SwordSpec.make(SwordDefs.PIKE, 2, &"ice"), run.position + offset, _serial)
	run.pickups.append(pickup)
	return pickup


func _press(run: GameRun, slot: int, offset: Vector2 = EAST) -> void:
	run.apply(GameCommand.slot_press(slot, run.position + offset))


func _release(run: GameRun, slot: int) -> void:
	run.apply(GameCommand.slot_release(slot))


func _types(run: GameRun) -> Array[StringName]:
	var types: Array[StringName] = []
	for sword: SwordState in run.swords:
		types.append(sword.spec.type_id)
	return types


func _pinned(run: GameRun) -> Array[bool]:
	var pinned: Array[bool] = []
	for pin: PinSlot in run.pin_slots:
		pinned.append(pin.pinned)
	return pinned


# ------------------------------------------------------------------ checks
func _check_tap_and_hold_split() -> void:
	print("pin: a tap released within 0.2 s swaps on release; a hold that reaches 0.2 s pins and never swaps")
	_ok("the split is 0.2 s: %d fixed ticks of %.4f s" % [PinSlot.HOLD_TICKS, GameRun.TICK_DT], PinSlot.HOLD_TICKS == HOLD and _near(float(HOLD) * GameRun.TICK_DT, 0.2, 1e-9))
	var tap: GameRun = _run()
	_drop(tap)
	_press(tap, 0)
	_ok("pressing a slot key does nothing yet: no swap, no refusal, no pin", _types(tap) == [SwordDefs.FANG, SwordDefs.WARDEN, SwordDefs.COLOSSUS] and tap.cue_count(SimCue.Kind.SWORD_SWAPPED) == 0 and tap.cue_count(SimCue.Kind.SWAP_REFUSED) == 0 and tap.pin_slots[0].down and not tap.pin_slots[0].pinned)
	_steps(tap, HOLD - 1)
	_ok("held for %d ticks (0.183 s) it is still undecided and not pinned" % (HOLD - 1), not tap.pin_slots[0].holding and not tap.pin_slots[0].pinned)
	_release(tap, 0)
	_ok("released after %d ticks (under 0.2 s) it is a tap: the drop is swapped into slot one on the release, and nothing is pinned or recharging" % (HOLD - 1), _types(tap) == [SwordDefs.PIKE, SwordDefs.WARDEN, SwordDefs.COLOSSUS] and tap.cue_count(SimCue.Kind.SWORD_SWAPPED) == 1 and not tap.pin_slots[0].down and not tap.pin_slots[0].pinned and tap.pin_slots[0].recharge_left == 0.0)
	var instant: GameRun = _run()
	_drop(instant)
	_press(instant, 1)
	_release(instant, 1)
	_ok("a press and release with no tick between is a tap too: slot two swaps", _types(instant) == [SwordDefs.FANG, SwordDefs.PIKE, SwordDefs.COLOSSUS])
	var hold: GameRun = _run()
	_drop(hold)
	_press(hold, 0)
	_steps(hold, HOLD - 1)
	_ok("one tick before 0.2 s the slot is not pinned", not hold.pin_slots[0].pinned)
	_steps(hold, 1)
	_ok("on the tick the hold reaches 0.2 s (%d ticks) it is decided and the sword is pinned" % HOLD, hold.pin_slots[0].holding and hold.pin_slots[0].pinned and _pinned(hold) == [true, false, false])
	_release(hold, 0)
	_ok("released after a hold the drop stays where it lies and no sword changes: a hold never swaps, even next to a drop", _types(hold) == [SwordDefs.FANG, SwordDefs.WARDEN, SwordDefs.COLOSSUS] and hold.pickups.size() == 1 and hold.cue_count(SimCue.Kind.SWORD_SWAPPED) == 0 and hold.cue_count(SimCue.Kind.SWAP_REFUSED) == 0)
	_ok("and releasing it ends the pin at once and starts the 1 s recharge (%.2f s)" % hold.pin_slots[0].recharge_left, not hold.pin_slots[0].pinned and not hold.pin_slots[0].down and _near(hold.pin_slots[0].recharge_left, PinSlot.RECHARGE_SECONDS, 1e-9))
	var again: GameRun = _run()
	_press(again, 0)
	_steps(again, 6)
	_press(again, 0)
	_steps(again, HOLD - 6)
	_ok("a second press while the key is already down does not restart its clock", again.pin_slots[0].pinned and again.pin_slots[0].held_ticks == HOLD)
	var long_hold: GameRun = _run()
	_drop(long_hold)
	_press(long_hold, 2)
	_steps(long_hold, 300)
	_release(long_hold, 2)
	_ok("a hold of five seconds (long past the 2 s limit) still never swaps on its release", _types(long_hold) == [SwordDefs.FANG, SwordDefs.WARDEN, SwordDefs.COLOSSUS] and long_hold.pickups.size() == 1)
	# a hitstop counts toward the hold: the key is held in real time
	var stopped: GameRun = _run()
	_drop(stopped)
	_press(stopped, 0)
	stopped.hitstop = 1.0
	_steps(stopped, HOLD)
	_release(stopped, 0)
	_ok("hold time is real time: a hold that lasted through a hitstop is still a hold, never a swap", _types(stopped) == [SwordDefs.FANG, SwordDefs.WARDEN, SwordDefs.COLOSSUS] and stopped.pin_slots[0].recharge_left == 0.0)


func _check_refused_tap_and_held_drop() -> void:
	print("pin: a tap with no drop within reach is refused as before")
	var run: GameRun = _run()
	_press(run, 0)
	_steps(run, 3)
	_ok("nothing is refused while the key is still down", run.cue_count(SimCue.Kind.SWAP_REFUSED) == 0)
	_release(run, 0)
	_ok("the tap's release is refused: one refusal cue, no sword changes, no recharge", run.cue_count(SimCue.Kind.SWAP_REFUSED) == 1 and _types(run) == [SwordDefs.FANG, SwordDefs.WARDEN, SwordDefs.COLOSSUS] and run.pin_slots[0].recharge_left == 0.0)
	var far: GameRun = _run()
	_drop(far, Vector2(400.0, 0.0))
	_press(far, 1)
	_release(far, 1)
	_ok("a drop out of reach is refused the same way", far.cue_count(SimCue.Kind.SWAP_REFUSED) == 1 and far.pickups.size() == 1 and far.cue_count(SimCue.Kind.SWORD_SWAPPED) == 0)


func _check_held_slot_never_swaps() -> void:
	print("pin: the slot being held cannot swap, the others swap normally")
	var run: GameRun = _run()
	_drop(run)
	_press(run, 0)
	_steps(run, HOLD + 2)
	_ok("a swap into the held slot is refused (HELD) and changes nothing", run.try_swap(0) == GameRun.SwapResult.HELD and _types(run) == [SwordDefs.FANG, SwordDefs.WARDEN, SwordDefs.COLOSSUS] and run.pickups.size() == 1)
	run.apply(GameCommand.swap(0))
	_ok("the swap command is refused on it too, and the pin goes on", _types(run)[0] == SwordDefs.FANG and run.pin_slots[0].pinned)
	_press(run, 1)
	_release(run, 1)
	_ok("meanwhile a tap on slot two swaps normally, and slot one stays pinned", _types(run) == [SwordDefs.FANG, SwordDefs.PIKE, SwordDefs.COLOSSUS] and run.pin_slots[0].pinned and run.cue_count(SimCue.Kind.SWORD_SWAPPED) == 1)
	var after: GameRun = _run()
	_drop(after)
	_press(after, 0)
	_steps(after, HOLD + 2)
	_release(after, 0)
	_ok("once the hold is released the slot swaps again: a swap command is no longer refused", after.try_swap(0) == GameRun.SwapResult.SWAPPED and _types(after)[0] == SwordDefs.PIKE)
	var other: GameRun = _run()
	_press(other, 0)
	_steps(other, HOLD)
	_press(other, 2)
	_steps(other, HOLD)
	_ok("two slots can be pinned at once", _pinned(other) == [true, false, true])


func _check_cursor_point() -> void:
	print("pin: a keyboard pin follows the cursor each tick, clamped to 460 px from the player")
	var run: GameRun = _run()
	_press(run, 0, EAST)
	_steps(run, HOLD)
	_ok("the pin point is the cursor (%s)" % run.pin_slots[0].point, _near_point(run.pin_slots[0].point, CENTER + EAST, 1e-6))
	run.apply(GameCommand.pin_aim(CENTER + Vector2(-120.0, 200.0)))
	_steps(run, 1)
	_ok("it follows the cursor every tick (now %s)" % run.pin_slots[0].point, _near_point(run.pin_slots[0].point, CENTER + Vector2(-120.0, 200.0), 1e-6))
	run.apply(GameCommand.pin_aim(CENTER + Vector2(PinSlot.RANGE, 0.0)))
	_steps(run, 1)
	_ok("a cursor exactly 460 px away is used as it is", _near_point(run.pin_slots[0].point, CENTER + Vector2(460.0, 0.0), 1e-6))
	run.apply(GameCommand.pin_aim(CENTER + Vector2(461.0, 0.0)))
	_steps(run, 1)
	_ok("one pixel farther is pulled back to 460 px", _near_point(run.pin_slots[0].point, CENTER + Vector2(460.0, 0.0), 1e-6))
	run.apply(GameCommand.pin_aim(CENTER + Vector2(1200.0, -1200.0)))
	_steps(run, 1)
	var pulled: Vector2 = run.pin_slots[0].point - run.position
	_ok("a cursor far away is clamped onto the same 460 px circle, along the same direction (%s)" % pulled, _near(pulled.length(), 460.0, 1e-4) and _near(pulled.angle(), Vector2(1.0, -1.0).angle(), 1e-6))
	run.apply(GameCommand.move_axis(Vector2.LEFT))
	_steps(run, 30)
	var from_player: float = (run.pin_slots[0].point - run.position).length()
	_ok("the clamp is measured from where the player is now (%.1f px after walking)" % from_player, _near(from_player, 460.0, 1e-4) and run.position.x < CENTER.x - 50.0)
	_ok("Converge's own range is the same 460 px", SwordDefs.CONVERGE_RANGE == PinSlot.RANGE and PinSlot.RANGE == 460.0)
	var held: GameRun = _run()
	_press(held, 0, Vector2(-200.0, 50.0))
	held.apply(GameCommand.pin_aim(CENTER + Vector2(10.0, 10.0)))
	_steps(held, HOLD)
	_ok("the pin_aim sent after the press is what a hold uses, not the point the press carried", _near_point(held.pin_slots[0].point, CENTER + Vector2(10.0, 10.0), 1e-6))
	_steps(held, 90)
	_ok("the sword hangs at the point (%s)" % held.swords[0].position, _near_point(held.swords[0].position, held.pin_slots[0].point, 6.0))


func _check_touch_point() -> void:
	print("pin: a touch pin follows the enemy nearest the player, or hovers ahead of the player with none")
	var run: GameRun = _run([Vector2(120.0, 0.0), Vector2(-300.0, 40.0)])
	run.apply(GameCommand.slot_press_at_nearest(0))
	_steps(run, HOLD)
	_ok("the pin point is the nearest enemy (%s, wanted %s)" % [run.pin_slots[0].point, run.enemies[0].position], _near_point(run.pin_slots[0].point, run.enemies[0].position, 1e-6))
	run.enemies[1].position = run.position + Vector2(0.0, -60.0)
	_steps(run, 1)
	_ok("and follows it every tick: when another enemy becomes the nearest the point moves to it", _near_point(run.pin_slots[0].point, run.enemies[1].position, 1e-6))
	run.enemies[1].dead = true
	_steps(run, 1)
	_ok("a dead enemy is not a target: back to the living one", _near_point(run.pin_slots[0].point, run.enemies[0].position, 1e-6))
	var far: GameRun = _run([Vector2(900.0, 0.0)])
	far.apply(GameCommand.slot_press_at_nearest(1))
	_steps(far, HOLD)
	_ok("an enemy beyond 460 px is reached only as far as the clamp (%s)" % far.pin_slots[1].point, _near_point(far.pin_slots[1].point, far.position + Vector2(460.0, 0.0), 1e-4))
	var empty: GameRun = _run()
	empty.apply(GameCommand.slot_press_at_nearest(2))
	_steps(empty, HOLD)
	_ok("with no enemy the point is %d px ahead of the player (%s)" % [GameRun.AUTO_AIM_AHEAD, empty.pin_slots[2].point], _near_point(empty.pin_slots[2].point, empty.position + empty.facing * GameRun.AUTO_AIM_AHEAD, 1e-6))
	_steps(empty, 120)
	_ok("and the sword hovers there (%s)" % empty.swords[2].position, _near_point(empty.swords[2].position, empty.pin_slots[2].point, 12.0))


func _check_attack_range_of_the_point() -> void:
	print("pin: a pinned sword attacks only what is within its range of the pin point, and does not chase targets near the player")
	var fang_range: float = SwordDefs.FANG_RANGE
	var control: GameRun = _run([Vector2(60.0, 0.0)], [SLOW, PARKED, PARKED])
	_steps(control, 90)
	_ok("setup: unpinned, the Fang strikes an enemy 60 px from the player", control.enemies[0].hp < 900.0)
	var away: GameRun = _run([Vector2(60.0, 0.0)], [SLOW, PARKED, PARKED])
	_press(away, 0, Vector2(0.0, -400.0))
	_steps(away, 110)
	_ok("pinned 400 px away, it leaves the enemy beside the player alone (%.0f of 900 HP left)" % away.enemies[0].hp, away.enemies[0].hp == 900.0 and away.pin_slots[0].pinned and away.cue_count(SimCue.Kind.SWORD_STRIKE) == 0)
	var near: GameRun = _run([Vector2(0.0, -400.0 - fang_range * 0.5)], [SLOW, PARKED, PARKED])
	_press(near, 0, Vector2(0.0, -400.0))
	_steps(near, HOLD + 150)
	var hits_near: int = near.cue_count(SimCue.Kind.SWORD_STRIKE)
	_ok("an enemy within its range of the point (and %.0f px from the player, far beyond its own reach) is struck, again and again (%d strikes, %.0f HP left)" % [400.0 + fang_range * 0.5, hits_near, near.enemies[0].hp], hits_near >= 2 and near.enemies[0].hp < 900.0)
	var edge: GameRun = _run([Vector2(0.0, -400.0 - fang_range - 40.0)], [SLOW, PARKED, PARKED])
	_press(edge, 0, Vector2(0.0, -400.0))
	_steps(edge, HOLD + 150)
	_ok("an enemy just outside its range of the point is not struck", edge.cue_count(SimCue.Kind.SWORD_STRIKE) == 0 and edge.enemies[0].hp == 900.0)
	var slam: GameRun = _run([Vector2(0.0, -430.0), Vector2(30.0, -430.0)], [PARKED, PARKED, SLOW])
	_press(slam, 2, Vector2(0.0, -400.0))
	_steps(slam, HOLD + 100)
	_ok("a pinned Colossus slams a cluster near the point, 430 px from the player and far beyond its own %.0f px reach (%d slams, %.0f HP left)" % [SwordDefs.COLOSSUS_RANGE, slam.cue_count(SimCue.Kind.COLOSSUS_SLAM), slam.enemies[0].hp], slam.cue_count(SimCue.Kind.COLOSSUS_SLAM) >= 1 and slam.enemies[0].hp < 900.0)
	var released: GameRun = _run([Vector2(60.0, 0.0)], [SLOW, PARKED, PARKED])
	_press(released, 0, Vector2(0.0, -400.0))
	_steps(released, HOLD + 30)
	_release(released, 0)
	_steps(released, 120)
	_ok("released, the sword goes back to automatic targeting and strikes the enemy beside the player", released.enemies[0].hp < 900.0)
	# damage and cadence are the sword's own: compare the first hit with an unpinned strike on the same enemy
	var plain: GameRun = _run([Vector2(60.0, 0.0)], [SLOW, PARKED, PARKED])
	var first_plain: float = _first_hit_loss(plain, 300)
	var pinned: GameRun = _run([Vector2(0.0, -420.0)], [SLOW, PARKED, PARKED])
	_press(pinned, 0, Vector2(0.0, -400.0))
	var first_pinned: float = _first_hit_loss(pinned, 400)
	_ok("the first blow does the sword's own damage, pinned or not (%.2f vs %.2f)" % [first_pinned, first_plain], first_plain > 0.0 and _near(first_pinned, first_plain, 1e-6) and _near(first_plain, pinned.swords[0].damage, 1e-6))
	var rare_run: GameRun = GameRun.new(_rare_scenario())
	_press(rare_run, 0, Vector2(0.0, -400.0))
	var first_rare: float = _first_hit_loss(rare_run, 400)
	var rare_plain: GameRun = GameRun.new(_rare_scenario())
	rare_plain.enemies[0].position = rare_plain.position + Vector2(60.0, 0.0)
	var first_rare_plain: float = _first_hit_loss(rare_plain, 400)
	_ok("rarity scales it as always: a Mythic Fang pinned does %.2f, as it does unpinned (%.2f), more than the Common's %.2f" % [first_rare, first_rare_plain, first_pinned], first_rare > first_pinned and _near(first_rare, first_rare_plain, 1e-6) and _near(first_rare, rare_run.swords[0].damage, 0.5))
	# cadence: the gap between two strikes is the sword's own cooldown plus its windup and strike
	var cadence: GameRun = _run([Vector2(0.0, -420.0)], [SLOW, PARKED, PARKED])
	cadence.enemies[0].hp = 90000.0
	cadence.enemies[0].max_hp = 90000.0
	_press(cadence, 0, Vector2(0.0, -400.0))
	var strike_ticks: Array[int] = []
	var seen: int = 0
	for tick: int in 400:
		cadence.step()
		if cadence.cue_count(SimCue.Kind.SWORD_STRIKE) > seen:
			seen = cadence.cue_count(SimCue.Kind.SWORD_STRIKE)
			strike_ticks.append(cadence.tick)
	var plain_cadence: GameRun = _run([Vector2(60.0, 0.0)], [SLOW, PARKED, PARKED])
	plain_cadence.enemies[0].hp = 90000.0
	plain_cadence.enemies[0].max_hp = 90000.0
	var plain_ticks: Array[int] = []
	seen = 0
	for tick: int in 400:
		plain_cadence.step()
		if plain_cadence.cue_count(SimCue.Kind.SWORD_STRIKE) > seen:
			seen = plain_cadence.cue_count(SimCue.Kind.SWORD_STRIKE)
			plain_ticks.append(plain_cadence.tick)
	_ok("its cadence is the normal one: the gap between strikes pinned (%s) matches unpinned (%s) to within a few ticks" % [strike_ticks, plain_ticks], strike_ticks.size() >= 3 and plain_ticks.size() >= 3 and absi((strike_ticks[2] - strike_ticks[1]) - (plain_ticks[2] - plain_ticks[1])) <= 6)


## One pinned sword of `type_id` in slot 0 (Common, start cooldown `cooldown`), pinned at `point` after the 12-tick hold, with a target
## and a bystander placed as offsets from the player. Returns [target HP lost, bystander HP lost] after `ticks` ticks.
func _bystander_run(type_id: StringName, point: Vector2, target: Vector2, bystander: Vector2, cooldown: float, ticks: int) -> Array[float]:
	var scenario: RunScenario = _scenario([target, bystander], [cooldown, PARKED, PARKED])
	var loadout: Array[SwordSpec] = [SwordSpec.make(type_id, 0, &"poison"), scenario.loadout[1], scenario.loadout[2]]
	scenario.loadout = loadout
	var run: GameRun = GameRun.new(scenario)
	_press(run, 0, point)
	_steps(run, ticks)
	return [900.0 - run.enemies[0].hp, 900.0 - run.enemies[1].hp]


func _check_hits_stay_within_range_of_the_point() -> void:
	print("pin: a pinned sword's blows land only on enemies within its range of the pin point, whatever its strike passes through")
	# The reviewer's case: a Common Fang with a 0.2 s start cooldown (so it is ready the tick the pin begins), a pin 400 px east,
	# an enemy 450 px east (within its 175 px of the point) and a standing bystander 80 px east, over 317 px from the point.
	var fang: Array[float] = _bystander_run(SwordDefs.FANG, Vector2(400.0, 0.0), Vector2(450.0, 0.0), Vector2(80.0, 0.0), 0.2, 150)
	_ok("Fang: the enemy near the point is struck (%.0f lost) and the bystander 80 px from the player, in the way, takes nothing (%.0f lost)" % [fang[0], fang[1]], fang[0] > 0.0 and fang[1] == 0.0)
	var warden: Array[float] = _bystander_run(SwordDefs.WARDEN, Vector2(0.0, -400.0), Vector2(0.0, -640.0), Vector2(0.0, -680.0), 0.2, 200)
	_ok("Warden: the enemy near the point is swept (%.0f lost), the bystander beyond its %.0f px of the point takes nothing (%.0f lost)" % [warden[0], SwordDefs.WARDEN_RANGE, warden[1]], warden[0] > 0.0 and warden[1] == 0.0)
	var pike: Array[float] = _bystander_run(SwordDefs.PIKE, Vector2(0.0, -400.0), Vector2(0.0, -790.0), Vector2(0.0, -880.0), 0.2, 200)
	_ok("Pike: the enemy near the point is skewered (%.0f lost), the bystander in line beyond its %.0f px of the point takes nothing (%.0f lost)" % [pike[0], SwordDefs.PIKE_RANGE, pike[1]], pike[0] > 0.0 and pike[1] == 0.0)
	var colossus: Array[float] = _bystander_run(SwordDefs.COLOSSUS, Vector2(0.0, -400.0), Vector2(0.0, -700.0), Vector2(0.0, -780.0), 0.2, 200)
	_ok("Colossus: the slam on the target near the point lands (%.0f lost), a bystander in the slam's area beyond its %.0f px of the point takes nothing (%.0f lost)" % [colossus[0], SwordDefs.COLOSSUS_RANGE, colossus[1]], colossus[0] > 0.0 and colossus[1] == 0.0)


func _rare_scenario() -> RunScenario:
	var scenario: RunScenario = _scenario([Vector2(0.0, -420.0)], [SLOW, PARKED, PARKED])
	var loadout: Array[SwordSpec] = [SwordSpec.make(SwordDefs.FANG, 2, &"poison"), scenario.loadout[1], scenario.loadout[2]]
	scenario.loadout = loadout
	return scenario


## Steps until the first enemy has lost health and returns how much it lost on the tick it did (0 if it never did).
func _first_hit_loss(run: GameRun, limit: int) -> float:
	for i: int in limit:
		run.step()
		if run.enemies[0].hp < 900.0:
			return 900.0 - run.enemies[0].hp
	return 0.0


func _check_hover() -> void:
	print("pin: with nothing in range a pinned sword hovers at the point")
	var run: GameRun = _run([Vector2(-500.0, 0.0)], [SLOW, PARKED, PARKED])
	_press(run, 0, Vector2(0.0, -300.0))
	_steps(run, 100)
	_ok("no strike, the sword idle at the point (%s, phase %d)" % [run.swords[0].position, run.swords[0].phase], run.cue_count(SimCue.Kind.SWORD_STRIKE) == 0 and run.swords[0].phase == SwordState.Phase.IDLE and _near_point(run.swords[0].position, run.position + Vector2(0.0, -300.0), 6.0))
	run.apply(GameCommand.move_axis(Vector2.RIGHT))
	_steps(run, 20)
	_ok("walking does not drag it along: the cursor point is a world point, so the sword stays where the cursor is (player %s, sword %s, point %s)" % [run.position, run.swords[0].position, run.pin_slots[0].point], run.position.x > CENTER.x + 30.0 and _near_point(run.swords[0].position, run.pin_slots[0].point, 12.0))


func _check_limit_and_recharge() -> void:
	print("pin: a pin lasts at most 2 s, then the slot recharges for 1 s")
	var run: GameRun = _run()
	_drop(run)
	_press(run, 0)
	var pinned_ticks: int = 0
	var first_tick: int = -1
	var last_tick: int = -1
	for i: int in 200:
		run.step()
		if run.pin_slots[0].pinned:
			pinned_ticks += 1
			if first_tick < 0:
				first_tick = run.tick
			last_tick = run.tick
	_ok("held for 200 ticks it pinned for %d ticks (%.2f s), from tick %d to %d: at most 2 s from its start" % [pinned_ticks, float(pinned_ticks) / 60.0, first_tick, last_tick], first_tick == HOLD and pinned_ticks >= 118 and pinned_ticks <= 120)
	_ok("after the limit the sword is free again and the key is still down", not run.pin_slots[0].pinned and run.pin_slots[0].down and run.pin_slots[0].holding)
	_release(run, 0)
	_ok("the key stays a hold after the limit: releasing it later never swaps the drop beside the player", _types(run) == [SwordDefs.FANG, SwordDefs.WARDEN, SwordDefs.COLOSSUS] and run.pickups.size() == 1)
	# the limit starts the recharge, so by now it has run down
	_ok("the 1 s recharge started when the limit ended the pin and has run down by now (%.2f s left)" % run.pin_slots[0].recharge_left, run.pin_slots[0].recharge_left == 0.0)
	var recharge: GameRun = _run()
	_press(recharge, 1)
	_steps(recharge, HOLD + 20)
	_release(recharge, 1)
	var pin: PinSlot = recharge.pin_slots[1]
	_ok("a pin ended by release recharges for 1 s (%.2f s)" % pin.recharge_left, _near(pin.recharge_left, 1.0, 1e-9))
	_steps(recharge, 30)
	_ok("after half a second %.2f s are left" % pin.recharge_left, _near(pin.recharge_left, 0.5, 0.02))
	_press(recharge, 1)
	_steps(recharge, HOLD + 10)
	_ok("pressing again and holding during the recharge does not pin (%.2f s left)" % pin.recharge_left, not pin.pinned and pin.holding and pin.recharge_left > 0.0 and pin.window_left == 0.0)
	_steps(recharge, 40)
	_ok("and the recharge ending does not pin it late: still held, never pinned, no window (window %.2f s)" % pin.window_left, not pin.pinned and pin.holding and pin.recharge_left == 0.0 and pin.window_left == 0.0 and not pin.started)
	_steps(recharge, 120)
	_ok("however long it is held it never pins, never starts a new recharge and never swaps", not pin.pinned and pin.recharge_left == 0.0 and recharge.cue_count(SimCue.Kind.SWORD_SWAPPED) == 0)
	_release(recharge, 1)
	_steps(recharge, 61)
	_press(recharge, 1)
	_steps(recharge, HOLD)
	_ok("a second after the release a fresh hold pins on the tick it is decided", recharge.pin_slots[1].pinned)
	var tap: GameRun = _run()
	_press(tap, 2)
	_release(tap, 2)
	_ok("a tap starts no recharge", tap.pin_slots[2].recharge_left == 0.0)
	var other: GameRun = _run()
	_press(other, 0)
	_steps(other, HOLD + 5)
	_release(other, 0)
	_press(other, 1)
	_steps(other, HOLD)
	_ok("another slot is not held back by the first one's recharge", other.pin_slots[1].pinned and other.pin_slots[0].recharge_left > 0.0)


func _check_ultimate() -> void:
	print("pin: no pin during the sword's ultimate, and a late start after it ends")
	var run: GameRun = _run()
	_press(run, 0)
	_steps(run, HOLD + 5)
	_ok("setup: slot one is pinned", run.pin_slots[0].pinned)
	run.try_ultimate(0, run.position + Vector2(100.0, 0.0))
	_steps(run, 1)
	_ok("the ultimate starts and the pin lets go for as long as it runs", run.swords[0].phase == SwordState.Phase.ULTIMATE and not run.pin_slots[0].pinned and run.pin_slots[0].holding)
	var pinned_during: bool = false
	var ticks: int = 0
	while run.swords[0].phase == SwordState.Phase.ULTIMATE and ticks < 400:
		run.step()
		ticks += 1
		pinned_during = pinned_during or run.pin_slots[0].pinned
	_ok("it is never pinned while the ultimate runs (%d ticks)" % ticks, not pinned_during and ticks > 30)
	_steps(run, 1)
	var window: float = run.pin_slots[0].window_left
	_ok("when the ultimate ends the hold still has time left and the pin starts late (%.2f s of the window left)" % window, run.pin_slots[0].pinned and window > 0.0 and window < PinSlot.PIN_SECONDS - 1.0)
	var last_pinned: int = run.tick
	for i: int in 200:
		run.step()
		if run.pin_slots[0].pinned:
			last_pinned = run.tick
	_ok("the late pin ends with the window it had: the 2 s are counted from the hold's decision (tick %d), not from the ultimate's end (last pinned tick %d)" % [HOLD, last_pinned], last_pinned <= HOLD + 120 and not run.pin_slots[0].pinned)
	var started: GameRun = _run()
	started.try_ultimate(0, started.position + Vector2(100.0, 0.0))
	_press(started, 0)
	_steps(started, HOLD + 10)
	_ok("holding a key that went down during an ultimate: decided, but not pinned while it runs", started.pin_slots[0].holding and not started.pin_slots[0].pinned and started.swords[0].phase == SwordState.Phase.ULTIMATE)
	var late: bool = false
	for i: int in 200:
		started.step()
		late = late or started.pin_slots[0].pinned
	_ok("it pins after the ultimate if the window has time left (and releasing it never swaps)", late)
	var blocked: GameRun = _run()
	blocked.try_ultimate(1, blocked.position + Vector2(100.0, 0.0))
	blocked.swords[1].ultimate_time_left = 10.0
	_drop(blocked)
	_press(blocked, 1)
	_steps(blocked, 200)
	_ok("a hold that outlasts its window inside a long ultimate never pins and starts no recharge", not blocked.pin_slots[1].pinned and blocked.pin_slots[1].recharge_left == 0.0 and blocked.pin_slots[1].window_left == 0.0 and blocked.swords[1].phase == SwordState.Phase.ULTIMATE)
	_release(blocked, 1)
	_ok("and its release swaps nothing", _types(blocked)[1] == SwordDefs.WARDEN and blocked.pickups.size() == 1)


func _check_converge() -> void:
	print("pin: Converge releases every pin, sends all three swords and starts the recharges")
	var run: GameRun = _run([Vector2(200.0, 0.0)])
	_press(run, 0)
	_press(run, 1)
	_press(run, 2)
	_steps(run, HOLD + 5)
	_ok("setup: all three are pinned", _pinned(run) == [true, true, true])
	var result: GameRun.ConvergeResult = run.try_converge(run.enemies[0].position)
	_ok("Converge is commanded and every pin is released at once", result == GameRun.ConvergeResult.COMMANDED and _pinned(run) == [false, false, false])
	var all_struck: bool = true
	for sword: SwordState in run.swords:
		all_struck = all_struck and sword.phase == SwordState.Phase.WINDUP and sword.boost == SwordDefs.CONVERGE_BOOST
	_ok("all three swords took the command as they do today (a boosted windup each)", all_struck and run.cue_count(SimCue.Kind.CONVERGE) == 1)
	_ok("each slot's recharge started: %s" % [run.pin_slots.map(func(pin: PinSlot) -> float: return pin.recharge_left)], run.pin_slots.all(func(pin: PinSlot) -> bool: return _near(pin.recharge_left, 1.0, 1e-9)))
	_steps(run, 30)
	_ok("the keys are still down but do not pin again, and the recharge runs", _pinned(run) == [false, false, false] and run.pin_slots.all(func(pin: PinSlot) -> bool: return pin.down and pin.recharge_left < 0.6))
	for slot: int in 3:
		_release(run, slot)
	_ok("and releasing them never swaps or refuses", run.cue_count(SimCue.Kind.SWORD_SWAPPED) == 0 and run.cue_count(SimCue.Kind.SWAP_REFUSED) == 0)
	var cooling: GameRun = _run()
	_press(cooling, 0)
	_steps(cooling, HOLD + 5)
	cooling.converge_cooldown_left = 1.0
	_ok("a Converge refused by its cooldown does not release the pin", cooling.try_converge(cooling.position) == GameRun.ConvergeResult.COOLING_DOWN and cooling.pin_slots[0].pinned)
	var unheld: GameRun = _run()
	unheld.try_converge(unheld.position + Vector2(100.0, 0.0))
	_ok("with nothing pinned, Converge starts no recharge", unheld.pin_slots.all(func(pin: PinSlot) -> bool: return pin.recharge_left == 0.0))


func _check_pause_death_and_cancel() -> void:
	print("pin: pause, death, a cancelled key and a restart")
	var paused: GameRun = _run()
	paused.apply(GameCommand.pause())
	_press(paused, 0)
	_steps(paused, HOLD)
	_ok("a key pressed while paused is ignored, and a paused run does not count a hold", not paused.pin_slots[0].down and not paused.pin_slots[0].holding)
	paused.apply(GameCommand.resume())
	_press(paused, 0)
	_steps(paused, HOLD - 2)
	paused.apply(GameCommand.pause())
	_steps(paused, 100)
	_ok("pausing in the middle of a hold freezes its clock (%d of %d ticks)" % [paused.pin_slots[0].held_ticks, HOLD], paused.pin_slots[0].held_ticks == HOLD - 2 and not paused.pin_slots[0].holding)
	paused.apply(GameCommand.resume())
	_steps(paused, 2)
	_ok("it goes on after the resume and pins", paused.pin_slots[0].pinned)
	paused.apply(GameCommand.pause())
	_release(paused, 0)
	_ok("a key released while paused ends the pin and swaps nothing", not paused.pin_slots[0].pinned and not paused.pin_slots[0].down and paused.cue_count(SimCue.Kind.SWORD_SWAPPED) == 0)
	var paused_tap: GameRun = _run()
	_drop(paused_tap)
	_press(paused_tap, 0)
	paused_tap.apply(GameCommand.pause())
	_release(paused_tap, 0)
	paused_tap.apply(GameCommand.swap(1))
	_ok("a tap whose key comes up while the run is paused swaps nothing and refuses nothing, and neither does a swap command", _types(paused_tap) == [SwordDefs.FANG, SwordDefs.WARDEN, SwordDefs.COLOSSUS] and paused_tap.pickups.size() == 1 and paused_tap.cue_count(SimCue.Kind.SWAP_REFUSED) == 0 and paused_tap.cue_count(SimCue.Kind.SWORD_SWAPPED) == 0)
	var dead_tap: GameRun = _run()
	_drop(dead_tap)
	_press(dead_tap, 0)
	dead_tap.hurt_player(1000, dead_tap.position + Vector2(50.0, 0.0))
	_release(dead_tap, 0)
	dead_tap.apply(GameCommand.swap(1))
	_ok("a tap whose key comes up after the player died swaps nothing and refuses nothing, and neither does a swap command", dead_tap.dead and _types(dead_tap) == [SwordDefs.FANG, SwordDefs.WARDEN, SwordDefs.COLOSSUS] and dead_tap.pickups.size() == 1 and dead_tap.cue_count(SimCue.Kind.SWAP_REFUSED) == 0)
	var cancelled: GameRun = _run()
	_drop(cancelled)
	_press(cancelled, 0)
	cancelled.apply(GameCommand.slot_release(0, true))
	_ok("a cancelled tap (focus lost, a finger slid off) swaps nothing and refuses nothing", _types(cancelled) == [SwordDefs.FANG, SwordDefs.WARDEN, SwordDefs.COLOSSUS] and cancelled.cue_count(SimCue.Kind.SWAP_REFUSED) == 0 and not cancelled.pin_slots[0].down)
	var cancelled_hold: GameRun = _run()
	_press(cancelled_hold, 1)
	_steps(cancelled_hold, HOLD + 3)
	cancelled_hold.apply(GameCommand.slot_release(1, true))
	_ok("a cancelled hold ends its pin and starts the recharge", not cancelled_hold.pin_slots[1].pinned and _near(cancelled_hold.pin_slots[1].recharge_left, 1.0, 1e-9))
	var stray: GameRun = _run()
	_drop(stray)
	_release(stray, 0)
	_ok("a release for a slot that is not down does nothing (no swap, no refusal)", stray.cue_count(SimCue.Kind.SWORD_SWAPPED) == 0 and stray.cue_count(SimCue.Kind.SWAP_REFUSED) == 0)
	var dying: GameRun = _run()
	_press(dying, 0)
	_steps(dying, HOLD + 3)
	dying.hurt_player(1000, dying.position + Vector2(50.0, 0.0))
	_steps(dying, 12)
	_ok("a dead player pins nothing", dying.dead and _pinned(dying) == [false, false, false])
	var restarted: GameRun = _run()
	_press(restarted, 0)
	_steps(restarted, HOLD + 3)
	restarted.apply(GameCommand.restart())
	_ok("a restart forgets every key and pin", restarted.pin_slots.all(func(pin: PinSlot) -> bool: return not pin.down and not pin.pinned and pin.recharge_left == 0.0 and pin.held_ticks == 0))
	_release(restarted, 0)
	_ok("and the old key's late release does nothing", restarted.cue_count(SimCue.Kind.SWAP_REFUSED) == 0)


func _check_digest() -> void:
	print("pin: every pin member is in the state digest")
	_ok("the run's pin members are not in the digest's exclusion list", not GameRun.STATE_DIGEST_EXCLUDED.has("pin_slots") and not GameRun.STATE_DIGEST_EXCLUDED.has("pin_cursor"))
	var plain: GameRun = _run()
	var held: GameRun = _run()
	_press(held, 0)
	_steps(plain, HOLD + 10)
	_steps(held, HOLD + 10)
	_ok("a pinned run and an unpinned one have different fingerprints and digests", plain.state_fingerprint() != held.state_fingerprint() and JSON.stringify(plain.state_digest()) != JSON.stringify(held.state_digest()))
	var digest: Dictionary = held.state_digest()
	var slots: Array = digest["pin_slots"] as Array
	var first: Dictionary = slots[0] as Dictionary
	_ok("the digest carries each slot's key, hold, pin, window, recharge and point", slots.size() == 3 and first.has("down") and first.has("holding") and first.has("pinned") and first.has("window_left") and first.has("recharge_left") and first.has("point") and first.has("held_ticks") and first.has("started") and first.has("at_nearest") and bool(first["pinned"]) and digest.has("pin_cursor"))
	var twin: GameRun = _run()
	_press(twin, 0)
	_steps(twin, HOLD + 10)
	_ok("the same commands give the same fingerprint: pin state is deterministic", twin.state_fingerprint() == held.state_fingerprint())
	for change: int in 4:
		var probe: GameRun = _run()
		_press(probe, 0)
		_steps(probe, HOLD + 10)
		var before: int = probe.state_fingerprint()
		match change:
			0:
				probe.pin_slots[0].window_left += 0.5
			1:
				probe.pin_slots[0].recharge_left += 0.5
			2:
				probe.pin_cursor += Vector2(1.0, 0.0)
			3:
				probe.pin_slots[1].held_ticks += 1
		_ok("changing a single pin member (%d) changes the fingerprint" % change, probe.state_fingerprint() != before)


func _check_translator() -> void:
	print("pin: the keyboard translator sends the slot press and release, and keeps the pins on the cursor")
	var translator: InputTranslator = InputTranslator.new()
	translator.pointer = Vector2(640.0, 360.0)
	_ok("no slot key down: nothing to aim", translator.pin_aim_command() == null and not translator.slot_key_held())
	var down: Array[GameCommand] = translator.handle_event(_key_event(KEY_2, true))
	_ok("key 2 down is a slot press for slot two carrying the cursor's world point", down.size() == 1 and down[0].kind == GameCommand.Kind.SLOT_PRESS and down[0].slot == 1 and down[0].point == translator.aim_world() and not down[0].at_nearest)
	var aim: GameCommand = translator.pin_aim_command()
	_ok("while it is down the translator offers a pin_aim at the cursor", aim != null and aim.kind == GameCommand.Kind.PIN_AIM and aim.point == translator.aim_world())
	var echo: InputEventKey = _key_event(KEY_2, true)
	echo.echo = true
	_ok("a key repeat sends nothing", translator.handle_event(echo).is_empty())
	var up: Array[GameCommand] = translator.handle_event(_key_event(KEY_2, false))
	_ok("key 2 up is a slot release for slot two", up.size() == 1 and up[0].kind == GameCommand.Kind.SLOT_RELEASE and up[0].slot == 1 and not up[0].cancelled and translator.pin_aim_command() == null)
	translator.handle_event(_key_event(KEY_3, true))
	translator.release_all()
	_ok("after release_all (focus lost) a late key-up is not a release: it can never become a tap", translator.handle_event(_key_event(KEY_3, false)).is_empty() and translator.pin_aim_command() == null)
	_ok("no other key sends a slot command", translator.handle_event(_key_event(KEY_Q, true)).all(func(command: GameCommand) -> bool: return command.kind != GameCommand.Kind.SLOT_PRESS))


func _key_event(code: Key, pressed: bool) -> InputEventKey:
	var event: InputEventKey = InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = pressed
	return event


func _main_with(scenario: RunScenario) -> Main:
	var main: Main = (load("res://scenes/main.tscn") as PackedScene).instantiate() as Main
	main.sword_visual = load("res://scenes/placeholder_sword.tscn") as PackedScene
	main.scenario = scenario
	_tree.root.add_child(main)
	main.set_physics_process(false)
	return main


func _tick_main(main: Main, count: int) -> void:
	for i: int in count:
		main._physics_process(GameRun.TICK_DT)


func _check_main_scene() -> void:
	print("pin: the real scene (keys, cursor, HUD card, tether, focus loss)")
	var main: Main = _main_with(_scenario())
	await _tree.process_frame
	var run: GameRun = main.run
	var hud: Hud = main._hud
	var effects: EffectsLayer = main._presenter._effects
	main.input.pointer = Vector2(900.0, 360.0)
	_tick_main(main, 3)
	await _tree.process_frame
	_ok("before any key the cards show no PIN, no recharge and nothing is tethered", [0, 1, 2].all(func(slot: int) -> bool: return not hud.pin_tag_visible(slot) and not hud.pin_recharge_visible(slot)) and effects.draw_counts.get(&"pin_tether", 0) == 0)
	_ok("the one-line hint says hold to pin and the help screen has a line for it", hud._hint_label.text.contains("hold to pin") and Hud.HELP_LINES.any(func(line: String) -> bool: return line.begins_with("hold 1 / 2 / 3") and line.contains("pin")))
	main._input(_key_event(KEY_1, true))
	_tick_main(main, HOLD - 1)
	await _tree.process_frame
	_ok("%d ticks into a hold the card has no PIN yet and nothing is tethered" % (HOLD - 1), not hud.pin_tag_visible(0) and effects.draw_counts.get(&"pin_tether", 0) == 0)
	_tick_main(main, 2)
	await _tree.process_frame
	var tethers_after_pin: int = effects.draw_counts.get(&"pin_tether", 0)
	var wanted: Vector2 = main._world_at(main.input.pointer)
	_ok("held, slot one's card shows PIN (and the others do not), and the pin point is the cursor's world point (%s, wanted %s)" % [run.pin_slots[0].point, wanted], hud.pin_tag_visible(0) and not hud.pin_tag_visible(1) and not hud.pin_tag_visible(2) and hud._pin_tags[0].text == "PIN" and _near_point(run.pin_slots[0].point, run.position + (wanted - run.position).limit_length(PinSlot.RANGE), 1e-3))
	_ok("the tether is drawn while pinned (%d strokes)" % tethers_after_pin, tethers_after_pin >= 1)
	_tick_main(main, 2)
	await _tree.process_frame
	_ok("and is drawn again every frame it stays pinned", effects.draw_counts.get(&"pin_tether", 0) > tethers_after_pin)
	main.input.pointer = Vector2(400.0, 500.0)
	_tick_main(main, 1)
	var moved: Vector2 = main._world_at(main.input.pointer)
	_ok("moving the mouse moves the pin on the next tick (%s)" % run.pin_slots[0].point, _near_point(run.pin_slots[0].point, run.position + (moved - run.position).limit_length(PinSlot.RANGE), 1e-3))
	main._input(_key_event(KEY_1, false))
	_tick_main(main, 2)
	await _tree.process_frame
	var tethers_after_release: int = effects.draw_counts.get(&"pin_tether", 0)
	_tick_main(main, 3)
	await _tree.process_frame
	_ok("released: the PIN tag is gone, the recharge bar is up and the tether is no longer drawn (%d strokes before, %d after)" % [tethers_after_release, effects.draw_counts.get(&"pin_tether", 0)], not hud.pin_tag_visible(0) and hud.pin_recharge_visible(0) and effects.draw_counts.get(&"pin_tether", 0) == tethers_after_release)
	var early: float = hud.pin_recharge_fraction(0)
	_tick_main(main, 30)
	await _tree.process_frame
	var later: float = hud.pin_recharge_fraction(0)
	_ok("the recharge bar fills over the 1 s (%.2f, then %.2f half a second later)" % [early, later], early > 0.0 and early < 0.4 and _near(later, early + 0.5, 0.05))
	_tick_main(main, 40)
	await _tree.process_frame
	_ok("and disappears once the slot can pin again", not hud.pin_recharge_visible(0) and hud.pin_recharge_fraction(0) == 0.0)
	# the PIN tag clears the ultimate's name on every card
	var font: Font = hud._ult_names[0].get_theme_font("font")
	var widest: float = 0.0
	for type_id: StringName in [SwordDefs.FANG, SwordDefs.WARDEN, SwordDefs.PIKE, SwordDefs.COLOSSUS]:
		widest = maxf(widest, font.get_string_size(SwordDefs.ultimate_name(type_id), HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x)
	var tag_width: float = font.get_string_size("PIN", HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
	var tag_left: float = Hud.ULT_CARD_SIZE.x - 8.0 - tag_width
	_ok("the PIN tag (from x %.0f) clears the longest ultimate name (to x %.0f) on the card" % [tag_left, hud._ult_names[0].position.x + widest], hud._ult_names[0].position.x + widest + 4.0 <= tag_left)
	# focus loss while a key is held ends the pin and swaps nothing
	main.input.pointer = Vector2(900.0, 360.0)
	main._input(_key_event(KEY_3, true))
	_tick_main(main, HOLD + 2)
	_ok("slot three is pinned", run.pin_slots[2].pinned)
	main.release_input_and_pause()
	_ok("losing focus ends the pin, lets the key go and pauses (no swap, no refusal)", not run.pin_slots[2].pinned and not run.pin_slots[2].down and run.paused and run.cue_count(SimCue.Kind.SWORD_SWAPPED) == 0 and run.cue_count(SimCue.Kind.SWAP_REFUSED) == 0)
	main._input(_key_event(KEY_3, false))
	_ok("and the key's later release does nothing", run.cue_count(SimCue.Kind.SWAP_REFUSED) == 0)
	main.queue_free()
	await _tree.process_frame
