# itch.io delivery evidence (issues #6 and #7)

Record for the real-device checks in [`itchio-setup.md`](itchio-setup.md) and the publication and
rollback checks in [`itchio-publish.md`](itchio-publish.md). Only the maintainer, who runs the
checks, changes a result, and only for something they personally observed. A target that is
unavailable stays `UNVERIFIED`; do not mark it `PASS` or `N/A`.

## Owner acceptance of #6 (2026-11-29)

The owner reported that all checks, and all features of the earlier tested Web artifact
`Swordster-20261116-121017-92c0c6f19-web`, were OK, with no blockers. That artifact is build
`20261116-121017-92c0c6f19`, source commit prefix `92c0c6f19`. On that report the owner accepted
the first manual upload/check gate (#6).

- This is **owner-reported, aggregate** acceptance, not an agent-run test. The owner did not supply
  device and browser versions, timings, sizes, warnings or per-row results, so those fields below
  stay `_not recorded_` / `UNVERIFIED`. Do not fill them in from this report.
- It covers that build only. The newest build (weapon sprites, base map) is not accepted; the owner
  will upload it and retest it (#22). The release, performance and soak evidence is #22. The
  publication and rollback evidence is #7 (last section of this file).
- Testers need a **basic itch.io account**. This owner decision replaces the original
  anonymous/no-login requirement. Browser play and the free Windows download stay required, with
  no payment. The page's exact visibility/access configuration was not supplied.

## Owner retest of the sprite build for #22 (2026-11-29)

Build `20261130-035047-bea811bc9`, source commit `bea811bc9794fa87c929ee89896f4de5de2c8376`
(`main` after PR #55: weapon sprites, base map), built locally with `./build-godot.sh` on a clean
tree (`dirty=false`, 2360 checks passed) and uploaded by hand with [`itchio-setup.md`](itchio-setup.md).

| Field | Value |
|---|---|
| Windows ZIP uploaded: name and bytes | `Swordster-20261130-035047-bea811bc9-windows.zip`, 39,591,010 bytes (byte-identical to `dist/<BUILD_ID>/`) |
| Web ZIP uploaded: name and bytes | `Swordster-20261130-035047-bea811bc9-web.zip`, 10,745,268 bytes, 11 entries, `index.html` at top level |
| Web ZIP contents verified against the pair's `SHA256SUMS` | PASS (`10 files listed, 0 problems`; manifest identical to the pair's Web manifest) |
| Both uploads come from the same `dist/<BUILD_ID>/`? | yes |
| Old manual uploads (`20261116-121017-92c0c6f19`) removed from the page | yes (owner-reported) |
| Result | the owner reported both channels live and the tests done, "all working as intended build wise", with rough edges still to work on, as expected; no blockers |

- The ZIP rows were observed by the agent that built and packaged the pair. The result row is
  **owner-reported and aggregate**: no device or browser versions, timings, frame times or per-row
  results were supplied, so the per-target tables below stay as they are. Do not fill them in from
  this report.
- The rough edges are gameplay and presentation follow-ups, not delivery blockers.
- This does not cover the rest of #22: named reference devices and frame-time measurements, the
  20-minute soak and restarts, and the hosted publish/rollback rehearsal (last section).

The per-target tables below are the #6 template. They describe the arena-only slice of that time
(see the dated note in `itchio-setup.md`, "Required interaction procedures"). Copy them for a
retest rather than editing the #6 record.

Result values: `UNVERIFIED` (default) · `PASS` · `FAIL` (describe it under Notes and in
"Delivery blockers"). Free-text fields start as `_not recorded_`.

How each check is defined (build id, movement, pause/resume, sound unlock, Web asset delivery,
startup times, warnings) and each interaction procedure (rows `D1`–`D3`, `D4`, `A1`–`A10`:
focus loss, resize, mouse, fullscreen, simultaneous touch, UI/arena separation, orientation,
pointer cancellation, background and explicit resume) is in section 6 of `itchio-setup.md`
("Required interaction procedures"), including which targets each applies to and what the
expected result is.

**A target is not complete until every required row for it is recorded.** A required row that is
still `UNVERIFIED` (not run, or the target was unavailable) keeps that target's Summary entry at
`UNVERIFIED`; set a target's Summary entry to `PASS` only when all of its rows are `PASS`.

## Run under test

| Field | Value |
|---|---|
| Build id (`<BUILD_ID>`) | `20261116-121017-92c0c6f19` (owner-reported) |
| Source commit (full, from `BUILD-INFO.json`) | _not recorded_ (owner supplied the prefix `92c0c6f19`) |
| `-dirty` in the build id? (must be no) | no (the ID carries no `-dirty`) |
| Page URL (`<PAGE_URL>`) | _kept out of this repository_ |
| Windows ZIP uploaded: name and bytes | _not recorded_ |
| Web ZIP uploaded: name and bytes | name `Swordster-20261116-121017-92c0c6f19-web` (owner-reported); bytes _not recorded_ |
| Web ZIP contents verified against the pair's `SHA256SUMS` (`0 problems`)? | UNVERIFIED |
| Both uploads come from the same `dist/<BUILD_ID>/`? | UNVERIFIED |
| Date(s) tested / by | _not recorded_ (owner reported the result on 2026-11-29) |

## Summary

| Target | Overall |
|---|---|
| Owner-reported aggregate acceptance (all checks and features OK, no blockers) | ACCEPTED by the owner, 2026-11-29; no per-row record |
| Page settings and tester access (basic itch.io account) | UNVERIFIED |
| Windows 10 x86_64 (no Python/Godot) | UNVERIFIED |
| Windows 11 x86_64 (no Python/Godot) | UNVERIFIED |
| Desktop Chrome | UNVERIFIED |
| Desktop Firefox | UNVERIFIED |
| Android Chrome (physical device) | UNVERIFIED |
| Mobile Friendly enabled and re-checked on Android | UNVERIFIED |

## Page settings and tester access

Checked signed in with a basic itch.io tester account (not the creator account). These rows
replace the original signed-out rows, which were superseded on 2026-11-29.

| Check | Result | Notes |
|---|---|---|
| Kind of project is HTML | UNVERIFIED | |
| Pricing is No payments | UNVERIFIED | |
| Visibility/access configuration (write down what is set; not supplied so far) | UNVERIFIED | |
| If unlisted: project not on the creator profile and not found by searching its title (say when) | UNVERIFIED | |
| Page opens and game launches for the basic tester account | UNVERIFIED | |
| Page opens and game launches with no payment/donation prompt | UNVERIFIED | |
| Windows file downloads for the basic tester account | UNVERIFIED | |
| Windows file downloads with no payment/donation prompt | UNVERIFIED | |
| Page offers both browser play and the Windows download | UNVERIFIED | |
| Web upload is the one marked playable; Windows upload is a platform download | UNVERIFIED | |
| Mobile Friendly enabled (after Android verification) | UNVERIFIED | |

## Windows 10 x86_64, machine without Python/Godot

| Field | Value |
|---|---|
| Machine model | _not recorded_ |
| Physical machine or VM | _not recorded_ |
| Windows version and build (`winver`) | _not recorded_ |
| How "no Python / no Godot" was checked | _not recorded_ |
| Build id seen in the game window | _not recorded_ |
| Build id matches the intended build (label, `READ-ME-FIRST.txt`, `BUILD-INFO.json`, file name) | UNVERIFIED |
| Windows ZIP size, as shown on the page / as downloaded | _not recorded_ |
| Cold startup (s) | _not recorded_ |
| Cached startup (s) | _not recorded_ |
| SmartScreen / unsigned / antivirus warning, exactly as shown | _not recorded_ |
| Basic movement (WASD/arrows) | UNVERIFIED |
| Pause / resume (P, Esc, button) | UNVERIFIED |
| Sound unlock | UNVERIFIED |
| D1 Focus loss with a key held (`Alt+Tab`/click away, key released while away): pauses, no stuck movement, resumes only by `Resume`/`P`/`Esc`; also key still held on return, and paused-then-away | UNVERIFIED |
| D2 Window resize and maximise/restore (idle, while moving, while paused): arena scales, buttons visible and working, no stuck movement | UNVERIFIED |
| D3 Mouse: `Pause`/`Resume`/`Restart` clicks work; clicks and drags in the arena move nothing | UNVERIFIED |
| Download from the page with the basic tester account | UNVERIFIED |
| Notes | |

Fullscreen (`D4`) is not applicable on Windows: the game has no fullscreen control or key in this
slice (`itchio-setup.md`, D4). It is not a result row. If you find a fullscreen control in the
build, say so in Notes and test it.

## Windows 11 x86_64, machine without Python/Godot

| Field | Value |
|---|---|
| Machine model | _not recorded_ |
| Physical machine or VM | _not recorded_ |
| Windows version and build (`winver`) | _not recorded_ |
| How "no Python / no Godot" was checked | _not recorded_ |
| Build id seen in the game window | _not recorded_ |
| Build id matches the intended build (label, `READ-ME-FIRST.txt`, `BUILD-INFO.json`, file name) | UNVERIFIED |
| Windows ZIP size, as shown on the page / as downloaded | _not recorded_ |
| Cold startup (s) | _not recorded_ |
| Cached startup (s) | _not recorded_ |
| SmartScreen / unsigned / antivirus warning, exactly as shown | _not recorded_ |
| Basic movement (WASD/arrows) | UNVERIFIED |
| Pause / resume (P, Esc, button) | UNVERIFIED |
| Sound unlock | UNVERIFIED |
| D1 Focus loss with a key held (`Alt+Tab`/click away, key released while away): pauses, no stuck movement, resumes only by `Resume`/`P`/`Esc`; also key still held on return, and paused-then-away | UNVERIFIED |
| D2 Window resize and maximise/restore (idle, while moving, while paused): arena scales, buttons visible and working, no stuck movement | UNVERIFIED |
| D3 Mouse: `Pause`/`Resume`/`Restart` clicks work; clicks and drags in the arena move nothing | UNVERIFIED |
| Download from the page with the basic tester account | UNVERIFIED |
| Notes | |

Fullscreen (`D4`) is not applicable on Windows: the game has no fullscreen control or key in this
slice (`itchio-setup.md`, D4). It is not a result row. If you find a fullscreen control in the
build, say so in Notes and test it.

## Desktop Chrome

| Field | Value |
|---|---|
| Computer model and OS version | _not recorded_ |
| Chrome version | _not recorded_ |
| Window / game viewport size | _not recorded_ |
| Build id seen in the game | _not recorded_ |
| Build id matches the intended build | UNVERIFIED |
| Web ZIP size, as shown on the page; `index.wasm` transferred size | _not recorded_ |
| Cold startup (s) | _not recorded_ |
| Cached startup (s) | _not recorded_ |
| Web asset delivery (all files 200, no 403/404 or console errors) | UNVERIFIED |
| Basic movement (WASD/arrows) | UNVERIFIED |
| Pause / resume (P, Esc, button) | UNVERIFIED |
| Sound unlock | UNVERIFIED |
| D1a Focus loss with a key held, tab switch (key released while away): pauses, no stuck movement, resumes only by `Resume`/`P`/`Esc`; also key still held on return, and paused-then-away | UNVERIFIED |
| D1b Focus loss with a key held, click outside the game frame / address bar / DevTools (same expectations) | UNVERIFIED |
| D2 Browser window narrow/wide, zoom and DevTools open/close (game viewport size before and after, or "did not change"): arena scales, buttons visible and working, no stuck movement | UNVERIFIED |
| D3 Mouse: `Pause`/`Resume`/`Restart` clicks work; clicks and drags in the arena move nothing | UNVERIFIED |
| D4 Fullscreen via the itch.io Fullscreen Button (or "button not offered"): label and buttons visible, keys and buttons work in and after fullscreen | UNVERIFIED |
| Access with the basic tester account, no payment prompt | UNVERIFIED |
| Notes | |

## Desktop Firefox

| Field | Value |
|---|---|
| Computer model and OS version | _not recorded_ |
| Firefox version | _not recorded_ |
| Window / game viewport size | _not recorded_ |
| Build id seen in the game | _not recorded_ |
| Build id matches the intended build | UNVERIFIED |
| Web ZIP size, as shown on the page; `index.wasm` transferred size | _not recorded_ |
| Cold startup (s) | _not recorded_ |
| Cached startup (s) | _not recorded_ |
| Web asset delivery (all files 200, no 403/404 or console errors) | UNVERIFIED |
| Basic movement (WASD/arrows) | UNVERIFIED |
| Pause / resume (P, Esc, button) | UNVERIFIED |
| Sound unlock | UNVERIFIED |
| D1a Focus loss with a key held, tab switch (key released while away): pauses, no stuck movement, resumes only by `Resume`/`P`/`Esc`; also key still held on return, and paused-then-away | UNVERIFIED |
| D1b Focus loss with a key held, click outside the game frame / address bar / DevTools (same expectations) | UNVERIFIED |
| D2 Browser window narrow/wide, zoom and DevTools open/close (game viewport size before and after, or "did not change"): arena scales, buttons visible and working, no stuck movement | UNVERIFIED |
| D3 Mouse: `Pause`/`Resume`/`Restart` clicks work; clicks and drags in the arena move nothing | UNVERIFIED |
| D4 Fullscreen via the itch.io Fullscreen Button (or "button not offered"): label and buttons visible, keys and buttons work in and after fullscreen | UNVERIFIED |
| Access with the basic tester account, no payment prompt | UNVERIFIED |
| Notes | |

## Android Chrome, physical device

Record the run with Mobile Friendly off first, then again after enabling it.

| Field | Mobile Friendly off | Mobile Friendly on |
|---|---|---|
| Phone model | _not recorded_ | _not recorded_ |
| Android version | _not recorded_ | _not recorded_ |
| Chrome version | _not recorded_ | _not recorded_ |
| Screen / game viewport size, portrait | _not recorded_ | _not recorded_ |
| Screen / game viewport size, landscape | _not recorded_ | _not recorded_ |
| Warning shown by itch.io, if any | _not recorded_ | _not recorded_ |
| Build id seen in the game | _not recorded_ | _not recorded_ |
| Build id matches the intended build | UNVERIFIED | UNVERIFIED |
| Web ZIP size, as shown on the page | _not recorded_ | _not recorded_ |
| Cold startup (s) | _not recorded_ | _not recorded_ |
| Cached startup (s) | _not recorded_ | _not recorded_ |
| Web asset delivery (reached the arena; network inspected or "not inspected") | UNVERIFIED | UNVERIFIED |
| Basic movement (left-area touch drag) | UNVERIFIED | UNVERIFIED |
| Pause / resume (on-screen button) | UNVERIFIED | UNVERIFIED |
| Sound unlock (first tap) | UNVERIFIED | UNVERIFIED |
| A1 Simultaneous: drag with one finger, second finger taps `Pause`, then `Resume` (and finger lifted while paused) | UNVERIFIED | UNVERIFIED |
| A2 A second finger in the arena is ignored while the first drives the stick | UNVERIFIED | UNVERIFIED |
| A3 UI/arena separation: touches starting on `Pause`/`Restart`, in the right ~45% and in the top strip never move the player; a touch in the left area does | UNVERIFIED | UNVERIFIED |
| A4 Rotate portrait ↔ landscape while idle: layout visible, buttons do not start the stick, fresh drag works in both | UNVERIFIED | UNVERIFIED |
| A5 Rotate during a drag: no stuck movement or ring after lifting; fresh drag works | UNVERIFIED | UNVERIFIED |
| A6 Rotate while paused: stays paused, `Resume` is explicit, movement works afterwards | UNVERIFIED | UNVERIFIED |
| A7 Pointer cancelled mid-drag (edge gesture started; notification shade): no stuck movement or ring, fresh touch works | UNVERIFIED | UNVERIFIED |
| A8 Background mid-drag (Home/app switch, 5 s): returns paused, no stuck movement, resumes only via `Resume` | UNVERIFIED | UNVERIFIED |
| A9 Screen lock and Chrome tab switch mid-drag: same expectations as A8 | UNVERIFIED | UNVERIFIED |
| A10 Fullscreen (itch.io button when off; forced fullscreen launch when on): label/buttons visible, touch works in and after fullscreen, or "not offered" | UNVERIFIED | UNVERIFIED |
| Access with the basic tester account, no payment prompt | UNVERIFIED | UNVERIFIED |
| Notes | | |

The touch controls added by issue #20 (buttons, arena-tap Converge, large Resume / Restart, safe areas, fullscreen button) have their own
physical checklist, B1-B13, in [`docs/reference/android-touch.md`](reference/android-touch.md#physical-android-checklist-6--22);
record those results in this table's notes or a copy of it.

## Delivery blockers

List anything that stops a tester from playing or downloading (asset errors, wrong or mismatched
build id, a payment prompt (or a login prompt for a signed-in tester), a Windows warning that blocks launch, no sound after unlock,
unusable touch layout, stuck movement or a stuck stick ring after backgrounding, rotating, focus
loss or a cancelled touch, a touch that begins on a button moving the player, missing Windows
download on the HTML page). Copy them to the issue under test.

| Blocker | Target | Status |
|---|---|---|
| _none recorded_ (owner reported no blockers for `20261116-121017-92c0c6f19`, 2026-11-29) | | |

## Publication and rollback (#7)

Hosted evidence for the explicit publish workflow ([`itchio-publish.md`](itchio-publish.md)).
**Nothing here has been run yet.** The offline tests (`tools/godot/test_publish.py`) are not
evidence for these rows. Use a basic itch.io tester account and the real page, not CI artifact
downloads. Copy the block for each rehearsal.

| Field | Value |
|---|---|
| One-time setup done (environment `itch-io`, secret, `ITCH_TARGET`, `web` marked playable, old manual uploads removed) | UNVERIFIED |
| Known-good pair retained: build ID, draft release tag, retain run URL | _not recorded_ |
| Publish run URL, build ID, exit code | _not recorded_ |
| Both channels confirmed in the job summary (`web`, `windows`) | UNVERIFIED |
| Browser play, cold client: build label matches, no payment prompt | UNVERIFIED |
| Browser play, cached client: build label matches | UNVERIFIED |
| Windows download: file names and `BUILD-INFO.json` match, no payment prompt | UNVERIFIED |
| Rollback run URL, exit code; both channels confirmed at the known-good build | UNVERIFIED |
| After rollback, cold and cached clients show the known-good build | UNVERIFIED |
| One-channel update rehearsal (only `web` pushed by hand, page mixed, then `rollback`): both channels back at known-good | UNVERIFIED |
| Date(s) / by | _not recorded_ |
| Notes | |
