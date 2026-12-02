# Swordster design direction: a small roguelike with one satisfying loop

Status: **accepted 2026-12-01**, with the decisions in section 12. This document sets direction and scope. It is not a
commitment to ship every system below; each system still needs its own issue and
its own playtest before it is built.

Owner: Theo. Implementation reference: the Godot port in `godot/`, with the
Python prototype in `game/` remaining the behavioural reference.

## 1. Vision

**One sentence.** You are not the sword. You are the hand that points three
spirit swords at a crowd that keeps coming.

**The fantasy.** Three spirits fight for you. You choose where they go, when they
converge, and which sword you carry into the next wave. The pleasure is
*commanding*, not swinging.

**What kind of game this is.** A small, finishable arena roguelike: 10–12 minute
runs, one arena, four sword types, one elite archetype, decisions between waves.
The target is a loop that feels good on the tenth run, not a content volume that
takes a year to build.

## 2. Design pillars

1. **Command, not control.** The player's verbs are positioning, dash, and
   direction. Damage belongs to the spirit swords. Every new system must make
   *directing* richer, or it does not belong.
2. **One more wave.** Each wave break should leave the player wanting the next
   wave more than the last one. Decisions at the break are the retention
   mechanism, not unlocks or grind.
3. **Small and finished.** Scope is a design constraint, not an apology. A
   system that cannot be built, tuned and tested inside one milestone is out of
   scope for v1.

## 3. Where the game stands today

Facts from `game/main.py` at the time of writing, so proposals can be measured
against reality. The Godot port matches them except where noted.

- Player: 100 HP, 285 px/s, one dash (0.65 s cooldown, 0.24 s invincibility).
  A dash press during the cooldown is discarded, not queued. **No direct
  attack.**
- Sword slots: 3, each holding a spirit sword with a type, an element and a
  rarity.
- Sword types: Fang (0.30 s cooldown, 7 damage, 175 range), Warden
  (0.85 s, 17, 245), Pike (1.35 s, 24, 430), Colossus (2.1 s, 50, 330, plus
  118 px area damage).
- Elements: fire (burn, 3.0 s), poison (4.5 s, up to 6 stacks), ice (chill 2.5 s,
  frozen at 4 stacks for 1.6 s).
- Rarities: Common / Rare / Mythic, scaling damage ×1.0 / ×1.3 / ×1.75 and
  attack and ultimate cooldowns ×1.0 / ×0.87 / ×0.74.
- Converge: click, 2.5 s cooldown, aimed point clamped to 460 px.
- Ultimates: Q / E / R, cooldowns 9–14 s at Common. Each sword slot's HUD card
  already shows its ultimate's recharge bar and seconds left.
- Waves: `5 + 3w` enemies, health ×`1 + 0.1(w − 1)`, armed enemies ×1.35 health,
  a 3.2 s break between waves. Runners join at wave 2 and spitters at wave 3;
  brutes appear from wave 2 and their spawn weight keeps growing (`0.6 + 0.25w`),
  so after wave 3 composition only drifts toward more brutes. No new enemy type
  or behaviour arrives after wave 3.
- Progression inside a run: killing an armed enemy drops its sword; swapping is
  the only way to change your loadout. The Godot port halves the chance that an
  enemy is armed (PR #55), keeping wave 1's two guaranteed armed enemies. There is
  no between-wave choice, no elite, no boss and no meta-progression.

The loop that exists is already the right loop. What is missing is a **shape**
(a run that builds), a **spine** (something that tests the player) and a
**decision** (a reason the next run differs).

## 4. Core loop

Four nested loops, shortest first.

**Moment (0.3–2 s).** Position, dash, watch a sword swing, see a condition stack.
Feedback must make every hit legible: hit stop, shake, condition icon.

**Wave (20–40 s).** Enemies queue and arrive one by one behind spawn markers.
The player reads the crowd, spends Converge to break a cluster, saves ultimates
for a brute or an armed enemy.

**Break (8 s).** The wave clears, the arena goes quiet, three cards are offered,
one is taken. This is the only place the run offers a *choice* of upgrade. Swaps
stay as they are: a sword drop can still be swapped in during a wave, including
the elite's Mythic drop (S3), so the build is shaped by choices at the break and
by opportunities during the wave.

**Run (10–12 min).** Waves 1–12 with an elite at 5 and 10, and a final wave at 12
that uses the elite archetype with two escorts. Death ends the run; the run-end
screen shows wave reached, kills, best chain, and the loadout carried.

## 5. Systems

Each system below states what changes, why it serves a pillar, its cost, and how
it will be judged. Systems are ordered by recommended build order, not by
importance.

### S1. Command layer: pin a sword (pillar 1)

**Change.** Holding a slot's pin input sends that slot's sword to the cursor and
keeps it there while held, up to 2 s; releasing returns it to automatic
targeting. Converge stays the all-at-once finisher on a 2.5 s cooldown.

**Input conflict.** `1`, `2` and `3` already swap a nearby sword drop into that
slot, and touch has SLOT 1/2/3 buttons for the same thing. Pinning must not
change what a swap does. Decision (section 12): the same keys, where a short tap
(released within 0.2 s) swaps as today and a longer hold pins. A hold never
swaps, so a pin next to a sword drop cannot replace the sword by accident; the
cost is that a swap lands on release instead of on press.

**Why.** Today the only direction the player gives is Converge (2.5 s) and three
ultimates (9–14 s). Between them the player kites and waits. Pinning converts
the fantasy from "three swords happen near me" into "I place three swords".

**Cost.** Medium. `Sword.begin()` already accepts an aim point, so the targeting
hook exists; the work is in the release/return transition and in the HUD
affordance that teaches it.

**Judged by.** After ten minutes, can a blind player describe their role as
directing rather than dodging? If not, the system failed regardless of how it
feels to the designer.

**Risk.** Four direction verbs plus movement plus dash may exceed what a small
game should ask. Mitigation: pinning is one hold, not a mode; test before
adding anything else to the command layer.

### S2. Wave-break choice (pillar 2)

**Change.** At wave clear, offer three cards and take one. The pool starts at
twelve cards in three families:

- **Sword cards** — a sword of a type or element the loadout lacks, at a rarity
  scaled to the wave.
- **Infusion cards** — change one slot's element, or add a second condition
  interaction (for example: frozen enemies take extra damage from Colossus).
- **Spirit cards** — a passive boon: a second Converge charge with a longer
  cooldown, +1 ultimate charge, a small dash-cooldown reduction, or a starting
  shield.

Eight seconds to choose; ignoring the cards takes the middle one. The break
pauses the arena, so the choice costs no combat time.

**Why.** The 3.2 s break is currently dead time, and the only progression is a
random drop. A choice per wave gives the run a build, and gives the player a
reason to start another run with a different plan.

**Cost.** Medium, and the largest scope risk in this document. Twelve cards is
the ceiling for v1; each card must be implementable as a modifier, not as new
content.

**Judged by.** Do players describe a run by its build ("I went ice Colossus")
rather than by its wave number? Do two runs in five differ in loadout?

**Risk.** Card pools grow. Rule: no card that needs new art, a new enemy or a new
sword type. If a card cannot be expressed as a number change or an existing
condition interaction, it is out of scope.

### S3. Elite cadence (pillar 2, spine)

**Change.** Waves 5 and 10 spawn one **sword-bearer**: an armed brute with a
telegraphed three-hit pattern, a visible wind-up, and a punish window after the
third hit. It always drops a Mythic sword. Wave 12 reuses the same archetype
with two escorts as the run's final test.

**Why.** Health grows 10 % per wave, and after wave 3 composition only drifts
toward more brutes, so late waves become sponges rather than threats. A predictable, learnable
pattern gives ultimates something to be saved for and gives the run a shape.

**Cost.** Medium-high: one new state machine and one new attack pattern, reused
three times.

**Judged by.** Do players reach the elite and remember it? Does saving an
ultimate for it feel like a decision?

**Risk.** A single pattern becomes trivial once learned. Mitigation: the escorts
and the arena position vary; the pattern does not.

### S4. Readability pass (pillars 1 and 2)

**Change.** Persistent slot colour on each sword; a faint tether from a pinned
sword to its target; condition icons only at two or more stacks; the ultimate's
readiness shown on the sword itself, so the player need not look away to the
slot card (which keeps its recharge bar).

**Why.** Three swords, four enemy types, three elements, particles and shake is
a lot of simultaneous motion. If the player cannot tell which sword is doing
what, the command layer is invisible.

**Cost.** Low.

**Judged by.** Can a player say which sword killed the enemy that just died?

**Risk.** More on-screen markers add to the clutter this pass exists to reduce,
and PR #55 just trimmed the HUD. Mitigation: each addition replaces or tones
down something already drawn; nothing is added that a blind tester does not
use.

### S5. Dash buffer (pillar 1)

**Change.** A dash press made in the last 0.1 s of the dash cooldown is
remembered and fires on the first frame the dash is ready; it is cleared when it
fires. The 0.24 s invincibility window stays as it is.

**Why.** The dash is the only defensive verb. A press during the 0.65 s cooldown
is currently discarded, so a press a few frames early does nothing, which reads
as unresponsive rather than difficult.

**Cost.** Low.

**Judged by.** Dash presses per minute and "I pressed dash and nothing happened"
reports during playtests.

**Risk.** A buffered dash fires after the player has already changed their mind
and walks them into danger. Mitigation: keep the window at 0.1 s and dash in the
movement direction at the moment it fires, not at the moment it was pressed.

### S6. Scale behaviour, not health (pillar 3)

**Change.** Reduce per-wave health growth from 10 % to about 5 %, and put the
pressure into composition instead: simultaneous spawns, spitters arriving behind
brutes, runners flanking during a Colossus wind-up.

**Why.** Health scaling is the cheapest difficulty knob and the least
interesting. Composition scaling produces situations; health scaling produces
waiting.

**Cost.** Low to medium, mostly tuning.

**Judged by.** Time-to-kill per enemy type and wave reached, before and after.

**Risk.** Composition pressure is harder to tune than one health number, and
simultaneous spawns can produce unfair deaths that read as random. Mitigation:
every spawn keeps its marker telegraph, change one composition rule at a time,
and compare against the same seeded waves.

## 6. Content budget for v1

This table is the scope contract. Numbers may move down, not up, without a new
decision recorded here.

| Element | v1 budget | Notes |
| --- | --- | --- |
| Arenas | 1 | The existing arena. No biomes, no procedural layouts. |
| Sword types | 4 | Fang, Warden, Pike, Colossus. No fifth type in v1. |
| Elements | 3 | Fire, ice, poison. |
| Enemy types | 4 | Husk, runner, spitter, brute. |
| Elite archetypes | 1 | The sword-bearer, reused at waves 5, 10 and 12. |
| Cards | 12 | Three families, no card requiring new art or content. |
| Waves per run | 12 | Plus the final wave as wave 12. |
| Run length | 10–12 min | Measured, not designed to. |
| Meta-progression | none | See section 7. |
| Story, cutscenes, voice | none | — |
| Platforms | Web + Windows | Per ADR 0001. |

## 7. Progression and retention policy

**v1 is mastery-based.** A run is self-contained: the build is chosen inside the
run and does not persist. Retention comes from the loop being good and from
builds differing between runs.

**Meta-progression is deliberately deferred.** It is the most common way a small
roguelike grows into a large one. It may be added after v1 only if playtests show
players want a reason to return *and* the content budget can absorb it without
new art, enemies or sword types. Until then, no unlock currency, no permanent
upgrades, no account state.

## 8. How this will be judged

Five playtest sessions per milestone: three blind (no explanation, observe only)
and two informed. Record, per session:

- time to first death
- wave reached
- Converge presses per minute
- swaps per run
- cards taken and whether the player can name their build
- verbatim quotes about what the player thought their role was

Thresholds for calling a milestone good enough to build on:

- Blind players survive at least 90 s on their first run.
- At least 70 % reach wave 3; at least 40 % reach wave 5.
- Converge is used at least four times per minute by wave 3.
- Players describe their role in terms of directing, not surviving.

These are targets, not evidence. A telemetry pattern indicates something worth
investigating; it does not establish the cause.

## 9. Milestones

**M1 — Feel (S4, S5).** Readability and dash buffer. Exit: the existing loop is
legible and responsive in a blind test.

**M2 — Command (S1).** Sword pinning plus the HUD affordance. Exit: blind players
use pinning unprompted and describe themselves as directing.

**M3 — Shape (S2, S3, S6).** Wave-break choice, elite cadence, composition
scaling. Exit: runs differ by build; players remember the elite.

**M4 — Validation.** Five sessions, thresholds in section 8, one change at a
time.

**M5 — Ship.** Store page, browser build, Windows build, trailer captured from
real play.

## 10. Explicit non-goals

- No fifth sword type, no fourth element, no second arena in v1.
- No bosses with unique arenas; the elite is the boss.
- No meta-progression, unlock currency or account state in v1.
- No narrative, cutscenes, voice acting or lore codex.
- No multiplayer, co-op, leaderboards or cloud saves.
- No controller support, localization or accessibility suite in v1 (revisit
  after ship; touch input already exists for the browser build).
- No procedural arena generation.
- No Steam achievements, trading cards or workshop support at v1.

## 11. Risks

| Risk | Likelihood | Response |
| --- | --- | --- |
| Command layer overwhelms a small game | Medium | One hold verb only; test at M2 before adding more. |
| Pin input breaks swapping | Medium | Tap swaps, hold pins, a hold never swaps (section 12); test swaps in the S1 playtest. |
| Card pool grows past the budget | High | Twelve-card ceiling; cards must be modifiers, not content. |
| Elite pattern trivialised | Medium | Vary escorts and arena pressure, not the pattern. |
| HP scaling hides a weak difficulty curve | Medium | Measure time-to-kill, not just wave reached. |
| Design doc becomes a wish list | High | Every system needs an issue, a budget line and a playtest. |

## 12. Owner decisions (2026-12-01)

The owner accepted the recommended answer to each open question.

1. **Run end: twelve waves and out.** Clearing wave 12 wins the run. A finite run
   can be finished, measured against the 10–12 minute target and remembered by
   its build. An endless mode is deferred until after v1 and needs its own
   decision.
2. **Meta-progression: deferred,** as section 7 says. Nothing persists between
   runs in v1.
3. **Pin input (S1): tap swaps, hold pins, on `1`/`2`/`3`.** A tap released within
   0.2 s swaps as today; a longer hold pins and never swaps. On touch, the SLOT
   buttons behave the same way and a pin aims at the nearest enemy, like STRIKE.
   The S1 playtest checks that swaps still feel immediate.
4. **Failure cost: a short results screen with an instant restart.** The run-end
   screen shows wave reached, kills, best chain and the loadout carried (section
   4), and one key or tap restarts at once. This keeps the learning without
   slowing the loop.
5. **Art direction: keep the PR #55 sprites and arena map as the working look**
   through M3. Decide the final direction at M4, in time for the trailer at M5.

## 13. References

- `GLOSSARY.md` — canonical terms used above (spirit sword, sword slot, converge,
  ultimate, condition, armed enemy, sword drop, swap, wave, chain).
- ADR 0001 — browser and Windows builds are both required.
- ADR 0002 — typed GDScript.
- ADR 0003 — combat rules are separate from replaceable visuals, which is what
  makes the readability pass in S4 cheap.
- `docs/reference/` — per-slice reference values and tolerances.
- `docs/godot-port-plan.md` — port sequencing.
