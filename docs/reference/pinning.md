# Reference: pinning a spirit sword

Issue [#61](https://github.com/theozex4ever/Swordster/issues/61), the first system (S1) of the v1 design direction
(`docs/design/design-direction.md`, S1 and section 12 decision 3). The Python prototype has no pinning, so there is no reference capture:
the rules below are the issue's, and every one is asserted by `godot/tests/pin_checks.gd` (and the slot-button cases in
`touch_controls_checks.gd`) and attacked by the `pin` section of `tools/godot/mutation-check.sh`. Vocabulary follows `GLOSSARY.md`: a
**pin** holds one equipped **spirit sword** at a chosen point for a short time, where it attacks on its own; a **swap** puts a **sword
drop** into a **sword slot**; a **converge** releases every pin. (Avoid: lock, hold, focus.)

## The input

Keys **1 / 2 / 3** and the touch **SLOT 1 / 2 / 3** buttons are tap-or-hold.

| What the player does | What happens |
|---|---|
| Presses and releases within 0.2 s (under 12 fixed ticks) | a **swap**, exactly as before, **on the release**. With no drop within reach it is refused with the same cue as before. |
| Holds until 0.2 s (12 ticks) | the hold is **decided**: the pin starts on that tick. It never swaps, even beside a drop, however long it lasts. |
| Releases a hold | the pin ends at once. |

Commands (`GameCommand`): `SLOT_PRESS` (`slot_press(slot, cursor_world_point)`, touch: `slot_press_at_nearest(slot)`), `SLOT_RELEASE`
(`slot_release(slot, cancelled)`) and `PIN_AIM` (`pin_aim(cursor_world_point)`, sent each tick while a slot key is down). `SWAP` stays the
swap itself and is what a tap's release commands; keys and touch buttons no longer send it directly. A **cancelled** release (focus lost, the
page hidden, a finger taken by the system or slid off a button) ends a pin and swaps nothing.

## The rules (all in the simulation: `PinSlot`, `GameRun._update_pins`, `SwordState.update`)

- **Where it aims.** Keyboard and mouse: the cursor's world point, clamped to **460 px** from the player (`SwordDefs.CONVERGE_RANGE`, Converge's own
  clamp), re-read **every tick** while held (the clamp is measured from where the player is *now*). Touch: the point follows the **enemy nearest the
  player** every tick (a dead enemy is not a target), with the same clamp; with no enemy it is 300 px ahead of the player (`auto_aim`), where the
  sword hovers.
- **What it does there.** The sword moves to the point instead of orbiting the player. Its target search is the sword's normal one, but measured
  **from the point** (`SwordState.acquire(run, from_point)`): it attacks enemies within its own attack range of the point, with its normal cooldown,
  windup, damage and rarity scaling, and it does not chase targets near the player. Its blows obey the same limit: an attack that begins
  while the sword is pinned damages only enemies within the sword's attack range of the pin point (`SwordState.may_hit`), so a Fang passing a
  bystander on its way, a Warden's sweep, a Pike's thrust or a Colossus's slam area never hurts one that is out of range of the point. During a windup the sword's geometry (the Warden's pivot, the
  Pike's standoff, the Fang's pull) is taken from the point instead of the player. With nothing in range it hovers at the point.
- **Limits.** A pin lasts at most **2 s** from the tick the hold is decided. After any pin ends (release, the limit, Converge) that slot cannot pin
  again for **1 s**. Other slots are not held back.
- **Ultimates.** A sword cannot be pinned while its ultimate runs. The 2 s window runs on regardless, so a hold that is still going when the ultimate
  ends pins then, with whatever the window has left ("a late start"); a window that ran out entirely inside an ultimate never pins and starts no recharge. A hold that is **decided during the slot's 1 s recharge** is different: it opens no window, so it never pins (not even once the
  recharge ends); the player must release and press again.
- **Converge** releases every pin (starting each pinned slot's recharge) and sends all three swords as today. A key still down stays a hold: it never
  swaps and does not pin again. A Converge refused by its cooldown releases nothing.
- **Swapping.** Swapping into the slot being held is impossible (`SwapResult.HELD`). Other slots swap normally, even while one is pinned.
- **Pause, death, restart.** A paused run ignores a press and does not count a hold's time (a hold that straddles a pause carries on after it); a key
  released during a pause ends the pin. A dead player pins nothing. A restart forgets every key and pin, so an old key's late release does nothing.
- **Clocks.** The 0.2 s hold is counted in **real** ticks (hitstop included, pause not), the key being a real-time thing. The 2 s window and the 1 s
  recharge run on **gameplay** time like every other cooldown.
- **State.** `GameRun.pin_slots` (three `PinSlot`s, one per slot, not per sword, so a swap elsewhere never disturbs a pin) and `GameRun.pin_cursor` are
  ordinary script variables, so they are in the state digest and the per-tick fingerprint by reflection (`StateDigest`); a check pins both and changes
  each member in turn.

## Presentation (visual layer only, ADR 0003)

- A thin **tether**, 1.5 px, in the pinned sword's element colour, from the player to the sword: drawn only while pinned (`EffectsLayer`, counted as
  `pin_tether`). Nothing else is drawn on or beside the swords: no labels, no badges (PR #64 was rejected for them).
- The slot **card** (HUD) shows **PIN** in its top right corner while pinned, then a thin bar along its bottom edge that fills over the 1 s recharge.
- The touch Slot button says `swap/pin`, `PIN` while pinned and `recharge` while recharging.
- The **H help screen** has the lines "tap 1 / 2 / 3 swap a dropped sword into that slot (on release)" and "hold 1 / 2 / 3 pin that sword at the cursor (up
  to 2 s, then 1 s recharge)", and the one-line hint reads "1 / 2 / 3: tap swap, hold to pin". There is no tutorial popup.

## Deliberate departures from the prototype and from the port so far

1. **A swap lands on the key's release, not its press.** The prototype (and this port until #61) swapped on the press. A tap's release is the earliest
   moment a tap can be told from a hold; the design accepts the cost (design direction, S1) and the owner playtest checks the swaps still feel immediate.
2. **A new command pair.** `SLOT_PRESS` / `SLOT_RELEASE` (and `PIN_AIM`) replace `SWAP` as what keys 1 / 2 / 3 and the touch Slot buttons send;
   `SWAP` remains for scripted use and is what a tap's release calls.
3. **The touch swap buttons act on the lift, not the landing.** Every other touch button acts on the landing (`button_down`); a Slot button's landing
   only starts the press, because the same finger may be a hold.
4. **The Slot buttons are labelled `swap/pin`** and lit whenever the slot can pin or a drop is in reach (they used to be lit only for a drop in reach).
5. **A hold decided during a recharge never pins.** It is a plain hold: no swap, no pin, no window, however long the key stays down. Only the
   ultimate case has a late start (a hold that outlasts the ultimate pins with the window it has left, as the issue says).
6. **A sword already winding up or striking when a pin starts finishes that attack first**, unlimited by the pin; the pin governs the next target search, where the sword
   rests and (for attacks that begin pinned) which enemies the attack may damage. A sword with a cooldown of zero can still strike something near the player during the 12 ticks before the hold is decided.

## Not covered here

The issue's owner playtest (after ten minutes, do blind players use pinning unprompted and describe their role as directing? do swaps still feel
immediate?) is not a merge gate and is not asserted by any check. Physical Android checks of the Slot buttons are row B14 of
[the touch reference](android-touch.md).
