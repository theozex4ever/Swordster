#!/usr/bin/env node
// Plays the exported Web build in headless Chromium with phone emulation (touch events, device scale
// factor, portrait and landscape, a safe area, the page being hidden) and writes page screenshots.
// Evidence for issue #20 (Android touch controls); not part of the build. Physical Android checks are
// deferred to the device matrix (#6 / #22): this stands in for them and does not replace them.
//
//   node tools/godot/web-touch-capture.mjs <chrome-headless-shell> <web-bundle-dir> <out-dir>
//   CANCEL_ONLY=1 node tools/godot/web-touch-capture.mjs ...   only the cancel checks (and their screenshots)
//
// The cancel checks (a finger the browser takes: `touchcancel`) end the run: each prints PASS or FAIL,
// and the script exits 1 when any fails. They run twice, with the game's cancel hook and with it
// suppressed (the page flag set before boot), and the suppressed run must show the defect the hook fixes.
//
// The page is driven only through the Chrome DevTools Protocol: real touch events
// (`Input.dispatchTouchEvent` with several points at once), device metrics, safe-area insets and
// page events. Nothing touches the desktop and the game has no test hooks. Needs Node 22+.
import { spawn } from "node:child_process";
import { createServer } from "node:http";
import { mkdirSync, readFileSync, writeFileSync, existsSync } from "node:fs";
import { extname, join, normalize } from "node:path";

const [chrome, bundle, outDir] = process.argv.slice(2);
if (!chrome || !bundle || !outDir) {
  console.error("usage: web-touch-capture.mjs <chrome-headless-shell> <web-bundle-dir> <out-dir>");
  process.exit(2);
}
mkdirSync(outDir, { recursive: true });
const DPR = Number(process.env.DPR ?? 2);

const TYPES = { ".html": "text/html", ".js": "text/javascript", ".wasm": "application/wasm", ".pck": "application/octet-stream", ".png": "image/png", ".json": "application/json" };
const server = createServer((req, res) => {
  const path = normalize(decodeURIComponent(new URL(req.url, "http://x").pathname)).replace(/^\/+/, "") || "index.html";
  const file = join(bundle, path);
  if (!existsSync(file) || !file.startsWith(bundle)) { res.writeHead(404).end(); return; }
  res.writeHead(200, { "content-type": TYPES[extname(file)] ?? "application/octet-stream" }).end(readFileSync(file));
});
await new Promise((ok) => server.listen(0, "127.0.0.1", ok));
const base = `http://127.0.0.1:${server.address().port}/index.html`;

const port = 9400 + Math.floor(Math.random() * 400);
const proc = spawn(chrome, [
  `--remote-debugging-port=${port}`, "--no-sandbox", "--hide-scrollbars", "--mute-audio",
  "--use-gl=angle", "--use-angle=swiftshader", "--enable-unsafe-swiftshader", "--ignore-gpu-blocklist",
  "--window-size=1280,720", `--user-data-dir=${join(outDir, "profile")}`, "about:blank",
], { stdio: "ignore" });
const sleep = (ms) => new Promise((ok) => setTimeout(ok, ms));
let targets;
for (let i = 0; i < 100 && !targets; i++) {
  try { targets = await (await fetch(`http://127.0.0.1:${port}/json`)).json(); } catch { await sleep(100); }
}
const page = targets.find((t) => t.type === "page");
const ws = new WebSocket(page.webSocketDebuggerUrl);
await new Promise((ok) => ws.addEventListener("open", ok));
let nextId = 1;
const pending = new Map();
const consoleLines = [];
ws.addEventListener("message", (event) => {
  const msg = JSON.parse(event.data);
  if (msg.id && pending.has(msg.id)) { pending.get(msg.id)(msg); pending.delete(msg.id); }
  else if (msg.method === "Runtime.consoleAPICalled") consoleLines.push(`${msg.params.type}: ${msg.params.args.map((a) => a.value ?? a.description).join(" ")}`);
  else if (msg.method === "Runtime.exceptionThrown") consoleLines.push(`exception: ${msg.params.exceptionDetails.text} ${msg.params.exceptionDetails.exception?.description ?? ""}`);
});
const send = (method, params = {}) => new Promise((ok) => { const id = nextId++; pending.set(id, ok); ws.send(JSON.stringify({ id, method, params })); });
const shot = async (name) => {
  const { result } = await send("Page.captureScreenshot", { format: "png" });
  writeFileSync(join(outDir, `${name}.png`), Buffer.from(result.data, "base64"));
  console.log(`screenshot ${name}`);
};
const evaluate = async (expression) => (await send("Runtime.evaluate", { expression, returnByValue: true, awaitPromise: true })).result?.result?.value;

// ---- fingers: every point that is down is sent with each start and move, like a real touchscreen.
// Chromium lifts the points a `touchEnd` NAMES (an in-page recorder showed it: `touchEnd` with finger 0
// listed while fingers 0 and 1 are down ends finger 0), so a lift sends only the finger that lifts, at
// its last place. A `touchCancel` cannot name points (CDP refuses any): it takes every finger at once.
const down = new Map(); // id -> {x, y}
const point = (id, p) => ({ x: p.x, y: p.y, id, radiusX: 8, radiusY: 8, force: 1 });
const points = () => [...down.entries()].map(([id, p]) => point(id, p));
const finger = {
  async start(id, x, y) { down.set(id, { x, y }); await send("Input.dispatchTouchEvent", { type: "touchStart", touchPoints: points() }); },
  async move(id, x, y) { down.set(id, { x, y }); await send("Input.dispatchTouchEvent", { type: "touchMove", touchPoints: points() }); },
  async end(id) {
    const lifted = down.get(id);
    down.delete(id);
    await send("Input.dispatchTouchEvent", { type: "touchEnd", touchPoints: lifted ? [point(id, lifted)] : [] });
  },
  async cancel() { down.clear(); await send("Input.dispatchTouchEvent", { type: "touchCancel", touchPoints: [] }); },
  async tap(id, x, y) { await finger.start(id, x, y); await sleep(60); await finger.end(id); },
};

// ---- where the controls are, from the layout the game documents (godot/scripts/input/touch_layout.gd)
let view = { w: 0, h: 0, vx: 0, vy: 0, s: 1 };
const setView = async (w, h) => {
  view.w = w; view.h = h;
  const portrait = h > w;
  view.s = portrait ? Math.min(w / 740, h / 1280) : Math.min(w / 1280, h / 720);
  view.vx = w / view.s; view.vy = h / view.s;
  await send("Emulation.setDeviceMetricsOverride", { width: w, height: h, deviceScaleFactor: DPR, mobile: true, screenWidth: w, screenHeight: h, screenOrientation: { type: portrait ? "portraitPrimary" : "landscapePrimary", angle: portrait ? 0 : 90 } });
};
const css = (lx, ly) => ({ x: Math.round(lx * view.s), y: Math.round(ly * view.s) });
const lift = () => (view.vx >= 1100 ? 0 : 126);
const where = {
  dash: () => css(view.vx - 128 + 52, view.vy - 128 + 52),
  converge: () => css(view.vx - 128 + 52, view.vy - 128 - 10 - 52),
  ultimate: (i) => css(view.vx - 128 - 120 - 10 - (3 - i) * 96 - (2 - i) * 10 + 48, view.vy - 24 - 96 - lift() + 48),
  swap: (i) => css(view.vx - 128 - 120 - 10 - (3 - i) * 96 - (2 - i) * 10 + 48, view.vy - 24 - 96 - lift() - 10 - 40),
  ranges: () => css(view.vx - 24 - 48, 116 + 40),
  full: () => css(view.vx - 24 - 96 - 10 - 48, 116 + 40),
  pause: () => css(view.vx - 176 + 36, 16 + 22),
  resume: () => css(view.vx * 0.4, view.vy * 0.5 + 130),
  arena: (dx, dy) => css(view.vx * 0.5 + dx, view.vy * 0.5 + dy),
};

await send("Runtime.enable");
await send("Page.enable");
// an observer on every page: what the game asks of the Fullscreen API (a request and whether the browser granted it, an exit)
await send("Page.addScriptToEvaluateOnNewDocument", { source: `window.__fs = { calls: 0, results: [], exits: 0 };
  const original = Element.prototype.requestFullscreen;
  Element.prototype.requestFullscreen = function (...args) {
    window.__fs.calls++;
    const outcome = original.apply(this, args);
    Promise.resolve(outcome).then(() => window.__fs.results.push("granted"), (e) => window.__fs.results.push("refused: " + e));
    return outcome;
  };
  const originalExit = Document.prototype.exitFullscreen;
  Document.prototype.exitFullscreen = function (...args) { window.__fs.exits++; return originalExit.apply(this, args); };` });
await send("Emulation.setTouchEmulationEnabled", { enabled: true, maxTouchPoints: 5 });
await send("Emulation.setEmitTouchEventsForMouse", { enabled: false });

const boot = async (w, h, query = "") => {
  await setView(w, h);
  await send("Page.navigate", { url: `${base}${query}` });
  for (let i = 0; i < 1200 && !consoleLines.some((l) => l.includes("Build configuration")); i++) await sleep(20);
  await sleep(4000);
};

if (process.env.CANCEL_ONLY !== "1") {
// 1. portrait phone, no touch yet: the platform reports a touchscreen, so the controls are already up
await boot(412, 915);
console.log("touch available in the page:", await evaluate("'ontouchstart' in window && navigator.maxTouchPoints"));
await shot("01-portrait-first-screen");
await finger.tap(0, ...Object.values(where.arena(60, -120)));
await sleep(150); await shot("02-portrait-tap-converge");

// 2. the same phone turned sideways, under the running game
await setView(915, 412);
await sleep(1500);
await shot("03-landscape-after-turn");

// 3. a tap on the arena aims Converge at the tapped world point; a tap on a button never does
await sleep(2600); // the Converge cooldown (2.5 s) ends
const tapAt = where.arena(230, -90);
await finger.tap(0, tapAt.x, tapAt.y);
await sleep(120); await shot("04-landscape-tap-converge-at-point");
await sleep(2600);
const converge = where.converge();
await finger.tap(0, converge.x, converge.y);
await sleep(120); await shot("05-landscape-converge-button-nearest");

// 4. simultaneous: the left thumb steers, a second finger dashes, a third presses an ultimate
const stick = css(260, 420);
await finger.start(0, stick.x, stick.y);
for (let i = 1; i <= 6; i++) { await finger.move(0, stick.x + i * 10, stick.y - i * 4); await sleep(60); }
await sleep(500);
await shot("06-landscape-stick-held");
const dash = where.dash();
await finger.start(1, dash.x, dash.y);
const ult = where.ultimate(0);
await finger.start(2, ult.x, ult.y);
await sleep(120); await shot("07-landscape-stick-dash-ultimate-together");
await finger.end(2); await finger.end(1);
await sleep(300); await shot("08-landscape-stick-still-steering");
await finger.end(0);

// 5. the page is hidden (another tab, the app sent to the background): the run pauses and waits for an explicit resume
await evaluate("Object.defineProperty(document, 'hidden', {configurable: true, get: () => true}); document.dispatchEvent(new Event('visibilitychange'))");
await sleep(400); await shot("09-page-hidden-paused");
await evaluate("Object.defineProperty(document, 'hidden', {configurable: true, get: () => false}); document.dispatchEvent(new Event('visibilitychange'))");
await sleep(1500); await shot("10-page-back-still-paused");
const resume = where.resume();
await finger.tap(0, resume.x, resume.y);
await sleep(600); await shot("11-resumed-by-tap");

// 5b. a finger on Resume when the page is suspended never reports its lift: the next press on Resume must still work
await evaluate("window.__swordsterSuspend()");
await sleep(300);
await shot("11b-paused-again-before-held-resume");
await finger.start(0, resume.x, resume.y); // resumes, and the finger stays down
await sleep(200);
await evaluate("window.__swordsterSuspend()"); // the page is suspended with that finger still on Resume
await sleep(300);
await shot("11c-suspended-with-finger-on-resume");
// finger 0's lift is never delivered; a second finger lands on Resume
await finger.start(1, resume.x, resume.y);
await sleep(600);
await shot("11d-second-press-on-resume-works");
await finger.end(1);
await finger.end(0);

// 6. a window blur and a cancelled touch
await finger.start(0, stick.x, stick.y);
await finger.move(0, stick.x + 60, stick.y);
await sleep(300);
await finger.cancel();
await sleep(500); await shot("12-touch-cancelled-stopped");

// 7. fullscreen: the browser says it is available (document.fullscreenEnabled), so the Full button is shown, and a tap on it asks
console.log("document.fullscreenEnabled:", await evaluate("document.fullscreenEnabled"));
await boot(915, 412);
await shot("13-landscape-full-button-shown");
const full = where.full();
await finger.start(0, full.x, full.y);
await sleep(100);
console.log("Fullscreen requests while the finger is still down:", await evaluate("window.__fs.calls"));
await finger.end(0);
await sleep(600);
console.log("Fullscreen requests after the lift:", await evaluate("window.__fs.calls"), "results:", await evaluate("JSON.stringify(window.__fs.results)"), "document.fullscreenElement:", await evaluate("String(document.fullscreenElement)"));
await shot("14-landscape-after-full-tap");

// 8. a notch: safe-area insets given by the browser (CDP env()), then the same numbers given as ?safe= (CSS pixels both ways)
await send("Emulation.setSafeAreaInsetsOverride", { insets: { top: 24, left: 48, right: 48, bottom: 20 } });
console.log("env() probe after the override:", await evaluate("(function(){var d=document.createElement('div');d.style.cssText='position:fixed;padding:env(safe-area-inset-top,0px) env(safe-area-inset-right,0px) env(safe-area-inset-bottom,0px) env(safe-area-inset-left,0px)';document.body.appendChild(d);var s=getComputedStyle(d);var r=[s.paddingTop,s.paddingRight,s.paddingBottom,s.paddingLeft].join(',');document.body.removeChild(d);return r;})()"));
await boot(915, 412);
await shot("15-landscape-safe-area-from-browser");
await send("Emulation.setSafeAreaInsetsOverride", { insets: { top: 0, left: 0, right: 0, bottom: 0 } });
await boot(915, 412, "?safe=24,48,20,48");
await shot("16-landscape-safe-area-from-query");

// 8. portrait again with the notch in the other direction, and a tablet shape
await boot(412, 915, "?safe=40,0,30,0");
await shot("17-portrait-safe-area");
await boot(768, 1024);
await shot("18-tablet-portrait");
await send("Emulation.setSafeAreaInsetsOverride", { insets: { top: 0, left: 0, right: 0, bottom: 0 } });
}

// ---- cancel checks: a finger the browser takes (`touchcancel`) must never act like a lift
// The HUD's Converge cooldown bar (godot/scripts/hud.gd: x 150-300, y 146-150 logical px, light blue on a dark track) is full
// while Converge is ready and nearly empty just after one: the share of its middle row that is lit, read from a screenshot clip.
const convergeBar = async () => {
  const clip = { x: 152 * view.s, y: 146 * view.s, width: 146 * view.s, height: 4 * view.s, scale: 1 };
  const { result } = await send("Page.captureScreenshot", { format: "png", clip });
  return evaluate(`(async () => {
    const image = new Image(); image.src = "data:image/png;base64,${result.data}"; await image.decode();
    const canvas = document.createElement("canvas"); canvas.width = image.width; canvas.height = image.height;
    const g = canvas.getContext("2d"); g.drawImage(image, 0, 0);
    const row = g.getImageData(0, Math.floor(image.height / 2), image.width, 1).data;
    let lit = 0;
    for (let i = 0; i < image.width; i++) if (row[4 * i] > 150 && row[4 * i + 1] > 180 && row[4 * i + 2] > 200) lit++;
    return lit / image.width;
  })()`);
};
const FULL_BAR = 0.9, SPENT_BAR = 0.6;
const results = [];
const verdict = (name, pass, detail) => { results.push(pass); console.log(`${pass ? "PASS" : "FAIL"} ${name}: ${detail}`); };
const quickCancelInStickZone = async (shotName) => {
  const stickAt = css(260, 420);
  const before = await convergeBar();
  await finger.start(0, stickAt.x, stickAt.y);
  await sleep(60);
  await finger.cancel();
  await sleep(250);
  const after = await convergeBar();
  await shot(shotName);
  return { before, after };
};
const cancelOnFull = async (shotName) => {
  const fullAt = where.full();
  await finger.start(0, fullAt.x, fullAt.y);
  await sleep(100);
  await finger.cancel();
  await sleep(600);
  const fs = JSON.parse(await evaluate("JSON.stringify(window.__fs)"));
  await shot(shotName);
  return fs;
};

// with the game's hook (the shipped page)
await boot(915, 412);
const cancelled = await quickCancelInStickZone("19-cancel-in-stick-zone-no-converge");
verdict("a quick cancel in the stick zone commands no Converge", cancelled.before >= FULL_BAR && cancelled.after >= FULL_BAR,
  `Converge bar lit ${cancelled.before.toFixed(2)} before, ${cancelled.after.toFixed(2)} after the cancel (full >= ${FULL_BAR})`);
const tapAtStick = css(260, 420);
await finger.tap(0, tapAtStick.x, tapAtStick.y);
await sleep(250);
const tapped = await convergeBar();
await shot("20-tap-in-stick-zone-converges");
verdict("control: a real quick tap at the same place does command one (the bar reads it)", tapped <= SPENT_BAR,
  `Converge bar lit ${tapped.toFixed(2)} after the tap (spent <= ${SPENT_BAR})`);
await boot(915, 412); // a fresh page: no fullscreen yet, no earlier activation
const fullCancelled = await cancelOnFull("21-cancel-on-full-asks-nothing");
verdict("a cancel on Full (fresh page) makes no requestFullscreen and no exitFullscreen", fullCancelled.calls === 0 && fullCancelled.exits === 0,
  `requests ${fullCancelled.calls}, exits ${fullCancelled.exits}`);

// control run: the hook suppressed (its install flag already set before the game boots), the defect must show
const { identifier: suppress } = (await send("Page.addScriptToEvaluateOnNewDocument", { source: "window.__swordsterCancelHookInstalled = true;" })).result;
await boot(915, 412);
const unhooked = await quickCancelInStickZone("22-hook-suppressed-cancel-converges");
verdict("control run, hook suppressed: the same cancel is the engine's plain lift, a tap, so a Converge", unhooked.before >= FULL_BAR && unhooked.after <= SPENT_BAR,
  `Converge bar lit ${unhooked.before.toFixed(2)} before, ${unhooked.after.toFixed(2)} after`);
await boot(915, 412);
const unhookedFull = await cancelOnFull("23-hook-suppressed-cancel-on-full-asks");
verdict("control run, hook suppressed: a cancel on Full asks for fullscreen", unhookedFull.calls >= 1,
  `requests ${unhookedFull.calls}, exits ${unhookedFull.exits}, results ${JSON.stringify(unhookedFull.results)}`);
await send("Page.removeScriptToEvaluateOnNewDocument", { identifier: suppress });

writeFileSync(join(outDir, "console.log"), consoleLines.join("\n"));
const errors = consoleLines.filter((l) => /error|exception/i.test(l));
console.log(errors.slice(0, 10).join("\n") || "no console errors");
const failed = results.filter((pass) => !pass).length;
console.log(`cancel checks: ${results.length - failed} of ${results.length} pass`);
proc.kill();
server.close();
process.exit(failed || errors.length ? 1 : 0);
