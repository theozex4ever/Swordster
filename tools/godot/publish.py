#!/usr/bin/env python3
"""Explicit itch.io publication of a pair the Build workflow retained (issue #7). Stdlib only.

  publish.py publish BUILD_ID [--allow-no-known-good]   push a CI pair to both channels
  publish.py rollback [BUILD_ID]                        re-push the retained known-good pair
  publish.py retain BUILD_ID                            keep a CI pair as the known-good pair
  publish.py verify-pair DIR BUILD_ID SOURCE_COMMIT     check a pair directory DIR/<BUILD_ID>/
  publish.py install-butler DEST                        install the butler pinned in butler.lock

Run by .github/workflows/publish-itch.yml; the procedure is docs/itchio-publish.md.
Nothing here builds: a pair is only ever taken from a successful Build run of this
repository (or from the known-good store, which only takes such pairs) and checked
before anything is pushed.

Environment: GITHUB_REPOSITORY, GITHUB_TOKEN, GITHUB_API_URL (GitHub access);
BUTLER_API_KEY, ITCH_TARGET (user/game), BUTLER (butler path) for pushes;
SWORDSTER_PUBLISH_WORK (scratch directory); ITCH_CONFIRM_TIMEOUT / ITCH_CONFIRM_INTERVAL
(seconds to wait for itch.io to report the pushed versions).

Exit codes:
  0  done (publish/rollback: both channels confirmed at the expected build)
  2  usage
  20 configuration, credentials or GitHub access missing/invalid; nothing was pushed
  21 the selected or known-good pair was rejected (provenance, contents); nothing was pushed
  23 a push failed; the known-good pair was re-pushed to both channels and confirmed
     (the requested publication did NOT happen)
  24 a push failed and the channels could not be restored: each may carry the new build
     or its previous one (act by hand)
  25 every push succeeded, but itch.io did not confirm the expected versions in time
  (22 is not used: a failed push may still have reached itch.io, so no push failure is
  ever reported as leaving the channels unchanged)
"""
import hashlib
import importlib.util
import json
import os
import re
import stat
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request
import zipfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
_spec = importlib.util.spec_from_file_location("swordster_pack", HERE / "pack.py")
pack = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(pack)

EXIT_OK, EXIT_USAGE = 0, 2
EXIT_CONFIG, EXIT_REJECTED, EXIT_RESTORED, EXIT_MIXED, EXIT_UNCONFIRMED = 20, 21, 23, 24, 25

BUILD_WORKFLOW = ".github/workflows/build.yml"
# Build IDs CI produces: UTC timestamp and 9 commit characters, never -dirty or custom.
CI_BUILD_ID = re.compile(r"^\d{8}-\d{6}-[0-9a-f]{9}$")
ITCH_TARGET_RE = re.compile(r"^[a-z0-9_-]+/[a-z0-9_-]+$")
# The two itch.io channels, in push order. "windows" gets itch.io's Windows tag from its
# name; "web" must be marked "playable in browser" once on the edit page (butler docs).
WEB_CHANNEL, WINDOWS_CHANNEL = "web", "windows"
KNOWN_GOOD_TAG = "itch-known-good-"
# Must equal WEB_EXPORT_FILES / WINDOWS_EXPORT_FILES in build-godot.sh (checked by test_publish.py).
WEB_EXPORT_FILES = ("index.html", "index.js", "index.wasm", "index.pck", "index.png", "index.icon.png",
                    "index.apple-touch-icon.png", "index.audio.worklet.js", "index.audio.position.worklet.js")
WINDOWS_EXPORT_FILES = ("Swordster.exe", "Swordster.pck")
WINDOWS_ZIP_FILES = WINDOWS_EXPORT_FILES + ("Swordster.ico", "READ-ME-FIRST.txt", "BUILD-INFO.json", "SHA256SUMS")


class Rejected(Exception):
    """The pair (or its provenance) is not acceptable; nothing has been pushed."""


class ConfigError(Exception):
    """Configuration or credentials are missing or invalid; nothing has been pushed."""


def log(msg: str) -> None:
    print(f"==> {msg}", flush=True)


def summary(line: str) -> None:
    """Append a line to the GitHub job summary when running in Actions."""
    path = os.environ.get("GITHUB_STEP_SUMMARY")
    if path:
        with open(path, "a", encoding="utf-8") as f:
            f.write(line + "\n")


def sha256_file(path: Path) -> str:
    return pack.sha256(path)


# ------------------------------------------------------------------ pair contents

class Pair:
    """A verified pair directory: <root>/{BUILD-INFO.json, SHA256SUMS, -web/, -windows.zip}."""

    def __init__(self, root: Path, build_id: str, info: dict):
        self.root, self.build_id, self.info = root, build_id, info

    @property
    def web_dir(self) -> Path:
        return self.root / f"Swordster-{self.build_id}-web"

    @property
    def windows_zip(self) -> Path:
        return self.root / f"Swordster-{self.build_id}-windows.zip"

    def channels(self):
        return ((WEB_CHANNEL, self.web_dir), (WINDOWS_CHANNEL, self.windows_zip))


def _manifest_problems(manifest: Path, root: Path) -> int:
    with open(os.devnull, "w") as quiet:
        old, sys.stdout = sys.stdout, quiet
        try:
            return pack.verify_manifest(manifest, root)
        finally:
            sys.stdout = old


def _read_info(path: Path) -> dict:
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError) as e:
        raise Rejected(f"{path.name} is unreadable: {e}")


def verify_pair(parent: Path, build_id: str, commit: str) -> Pair:
    """Check that `parent` holds exactly the pair <build_id>/ that build-godot.sh makes for `commit`."""
    entries = sorted(p.name for p in parent.iterdir())
    if entries != [build_id]:
        raise Rejected(f"expected exactly [{build_id}], found {entries}")
    root = parent / build_id
    web, win = f"Swordster-{build_id}-web", f"Swordster-{build_id}-windows"
    want = sorted(["BUILD-INFO.json", "SHA256SUMS", web, f"{win}.zip"])
    have = sorted(p.name for p in root.iterdir())
    if have != want:
        raise Rejected(f"pair holds {have}, expected {want}")
    if not (root / web).is_dir() or not (root / f"{win}.zip").is_file():
        raise Rejected("pair entries have the wrong kind (web must be a folder, windows a ZIP)")
    if _manifest_problems(root / "SHA256SUMS", root):
        raise Rejected("pair SHA256SUMS does not verify (changed, missing or unlisted files)")

    info = _read_info(root / "BUILD-INFO.json")
    if info.get("build_id") != build_id:
        raise Rejected(f"BUILD-INFO.json is for {info.get('build_id')!r}, not {build_id}")
    if info.get("source_commit") != commit:
        raise Rejected(f"BUILD-INFO.json names commit {info.get('source_commit')!r}, expected {commit}")
    if info.get("source_dirty") is not False:
        raise Rejected("BUILD-INFO.json does not say source_dirty=false")
    if info.get("web_threads") is not False or info.get("web_extensions") is not False:
        raise Rejected("BUILD-INFO.json does not describe a single-thread Web build without extensions")

    web_have = sorted(p.relative_to(root / web).as_posix() for p in (root / web).rglob("*"))
    web_want = sorted(WEB_EXPORT_FILES + ("BUILD-INFO.json", "SHA256SUMS"))
    if web_have != web_want:
        raise Rejected(f"web folder holds {web_have}, expected {web_want}")
    if _manifest_problems(root / web / "SHA256SUMS", root / web):
        raise Rejected("web SHA256SUMS does not verify")
    if _read_info(root / web / "BUILD-INFO.json") != info:
        raise Rejected("web BUILD-INFO.json differs from the pair's")

    try:
        with zipfile.ZipFile(root / f"{win}.zip") as z:
            names = z.namelist()
            want_names = sorted(f"{win}/{f}" for f in WINDOWS_ZIP_FILES)
            if sorted(names) != want_names or len(set(names)) != len(names):
                raise Rejected(f"Windows ZIP holds {sorted(names)}, expected {want_names}")
            if json.loads(z.read(f"{win}/BUILD-INFO.json")) != info:
                raise Rejected("Windows ZIP BUILD-INFO.json differs from the pair's")
            listed = {}
            for line in z.read(f"{win}/SHA256SUMS").decode("utf-8").splitlines():
                digest, _, rel = line.partition("  ")
                listed[rel] = digest
            members = set(WINDOWS_ZIP_FILES) - {"SHA256SUMS"}
            if set(listed) != members:
                raise Rejected("Windows ZIP SHA256SUMS does not list exactly its files")
            for rel, digest in listed.items():
                if hashlib.sha256(z.read(f"{win}/{rel}")).hexdigest() != digest:
                    raise Rejected(f"Windows ZIP member {rel} does not match its SHA256SUMS")
    except (zipfile.BadZipFile, KeyError, ValueError) as e:
        raise Rejected(f"Windows ZIP is unreadable: {e}")
    return Pair(root, build_id, info)


def safe_extract(archive: Path, dest: Path) -> None:
    """Extract into an empty `dest`, refusing links, absolute paths and escapes."""
    dest.mkdir(parents=True, exist_ok=False)
    base = dest.resolve()
    try:
        with zipfile.ZipFile(archive) as z:
            names = z.namelist()
            if len(set(names)) != len(names):
                raise Rejected(f"{archive.name} has duplicate members")
            for info in z.infolist():
                mode = info.external_attr >> 16
                target = (dest / info.filename).resolve()
                if (info.filename.startswith(("/", "\\")) or "\\" in info.filename or stat.S_ISLNK(mode)
                        or (base not in target.parents and target != base)):
                    raise Rejected(f"{archive.name} has an unsafe member: {info.filename!r}")
            z.extractall(dest)
    except zipfile.BadZipFile as e:
        raise Rejected(f"{archive.name} is not a readable ZIP: {e}")


# ------------------------------------------------------------------ GitHub

class GitHub:
    """The few REST calls publication needs (docs.github.com/rest: artifacts, workflow runs, releases)."""

    def __init__(self, repo: str, token: str, api: str = "https://api.github.com"):
        self.repo, self.token, self.api = repo, token, api.rstrip("/")

    class _NoRedirect(urllib.request.HTTPRedirectHandler):
        def redirect_request(self, *args, **kwargs):
            return None

    def _open(self, method: str, url: str, data=None, headers=None, auth=True):
        h = {"Accept": "application/vnd.github+json", "X-GitHub-Api-Version": "2022-11-28",
             "User-Agent": "swordster-publish"}
        if auth:
            h["Authorization"] = f"Bearer {self.token}"
        h.update(headers or {})
        req = urllib.request.Request(url, data=data, method=method, headers=h)
        return urllib.request.build_opener(self._NoRedirect).open(req, timeout=120)

    def _json(self, method: str, path: str, body=None):
        url = path if path.startswith("https://") else f"{self.api}/{path.lstrip('/')}"
        data = json.dumps(body).encode() if body is not None else None
        with self._open(method, url, data, {"Content-Type": "application/json"} if data else None) as r:
            return json.loads(r.read() or b"null")

    def repo_id(self) -> int:
        return self._json("GET", f"repos/{self.repo}")["id"]

    def default_branch(self) -> str:
        return self._json("GET", f"repos/{self.repo}")["default_branch"]

    def artifacts_named(self, name: str) -> list:
        q = urllib.parse.urlencode({"name": name, "per_page": 100})
        return self._json("GET", f"repos/{self.repo}/actions/artifacts?{q}")["artifacts"]

    def run(self, run_id: int) -> dict:
        return self._json("GET", f"repos/{self.repo}/actions/runs/{run_id}")

    def download(self, url: str, dest: Path, accept: str = "application/vnd.github+json") -> None:
        """GET with the token; a redirect to storage is followed WITHOUT the token."""
        try:
            resp = self._open("GET", url, headers={"Accept": accept})
        except urllib.error.HTTPError as e:
            if e.code not in (301, 302, 303, 307, 308) or not e.headers.get("Location"):
                raise
            resp = self._open("GET", e.headers["Location"], auth=False)
        with resp, open(dest, "wb") as out:
            while chunk := resp.read(1 << 20):
                out.write(chunk)

    def download_artifact(self, artifact: dict, dest: Path) -> None:
        self.download(artifact["archive_download_url"], dest)

    def releases(self) -> list:
        out, page = [], 1
        while True:
            batch = self._json("GET", f"repos/{self.repo}/releases?per_page=100&page={page}")
            out += batch
            if len(batch) < 100:
                return out
            page += 1

    def create_draft_release(self, tag: str, name: str, body: str, target: str) -> dict:
        return self._json("POST", f"repos/{self.repo}/releases",
                          {"tag_name": tag, "name": name, "body": body, "target_commitish": target,
                           "draft": True, "prerelease": True})

    def upload_asset(self, release: dict, name: str, path: Path) -> dict:
        url = release["upload_url"].split("{", 1)[0] + "?" + urllib.parse.urlencode({"name": name})
        with self._open("POST", url, path.read_bytes(), {"Content-Type": "application/zip"}) as r:
            return json.loads(r.read())

    def download_asset(self, asset: dict, dest: Path) -> None:
        self.download(asset["url"], dest, accept="application/octet-stream")


def github_from_env() -> GitHub:
    repo, token = os.environ.get("GITHUB_REPOSITORY", ""), os.environ.get("GITHUB_TOKEN", "")
    if not re.fullmatch(r"[\w.-]+/[\w.-]+", repo) or not token:
        raise ConfigError("GITHUB_REPOSITORY and GITHUB_TOKEN must be set")
    return GitHub(repo, token, os.environ.get("GITHUB_API_URL", "https://api.github.com"))


# ------------------------------------------------------------------ CI pair selection

def select_ci_pair(gh, build_id: str):
    """Find the one live Build artifact for build_id and prove it came from a successful
    Build run of this repository at the commit the build ID names. Returns (artifact, run)."""
    if not CI_BUILD_ID.fullmatch(build_id):
        raise Rejected(f"{build_id!r} is not a CI build ID (YYYYMMDD-HHMMSS-<9 hex>, never -dirty)")
    name = f"swordster-{build_id}"
    found = [a for a in gh.artifacts_named(name) if a.get("name") == name]
    if len(found) != 1:
        raise Rejected(f"expected exactly one artifact {name}, found {len(found)}")
    art = found[0]
    if art.get("expired"):
        raise Rejected(f"artifact {name} has expired; an expired pair cannot be published")
    repo_id, wr = gh.repo_id(), art.get("workflow_run") or {}
    if wr.get("repository_id") != repo_id or wr.get("head_repository_id") != repo_id:
        raise Rejected(f"artifact {name} was not built from this repository's own branches (fork or unknown run)")
    run = gh.run(wr.get("id"))
    problems = []
    if run.get("path") != BUILD_WORKFLOW:
        problems.append(f"made by {run.get('path')!r}, not {BUILD_WORKFLOW}")
    if run.get("status") != "completed" or run.get("conclusion") != "success":
        problems.append(f"run is {run.get('status')}/{run.get('conclusion')}, not completed/success")
    if (run.get("repository") or {}).get("id") != repo_id or (run.get("head_repository") or {}).get("id") != repo_id:
        problems.append("run does not belong to this repository")
    sha = run.get("head_sha") or ""
    if sha != wr.get("head_sha") or not re.fullmatch(r"[0-9a-f]{40}", sha):
        problems.append("run and artifact disagree on the commit")
    elif not sha.startswith(build_id[-9:]):
        problems.append(f"build ID names commit {build_id[-9:]}, run built {sha[:9]}")
    if problems:
        raise Rejected(f"artifact {name}: " + "; ".join(problems))
    return art, run


def fetch_ci_pair(gh, build_id: str, work: Path):
    art, run = select_ci_pair(gh, build_id)
    zpath = work / f"artifact-{build_id}.zip"
    gh.download_artifact(art, zpath)
    digest = art.get("digest") or ""
    if not digest.startswith("sha256:"):
        raise Rejected(f"artifact {art['name']} has no sha256 digest to check the download against")
    if f"sha256:{sha256_file(zpath)}" != digest:
        raise Rejected(f"downloaded {art['name']} does not match its recorded digest")
    safe_extract(zpath, work / f"ci-{build_id}")
    pair = verify_pair(work / f"ci-{build_id}", build_id, run["head_sha"])
    provenance = {"build_id": build_id, "source_commit": run["head_sha"], "run_id": run.get("id"),
                  "run_url": run.get("html_url"), "event": run.get("event"), "head_branch": run.get("head_branch"),
                  "artifact_id": art.get("id"), "artifact_digest": digest}
    log(f"Selected {build_id}: commit {run['head_sha']}, {run.get('event')} on {run.get('head_branch')}, "
        f"run {run.get('html_url')}")
    summary(f"- Pair `{build_id}`: commit `{run['head_sha']}`, {run.get('event')} on `{run.get('head_branch')}`, "
            f"[Build run]({run.get('html_url')}), artifact digest `{digest}`")
    return pair, provenance


# ------------------------------------------------------------------ known-good store (draft releases)

def known_good_releases(gh) -> list:
    """Draft releases tagged itch-known-good-<id> holding exactly their pair asset, newest first.
    Drafts are only listed to users with push access (GitHub REST docs), so the store stays private."""
    out = []
    for rel in gh.releases():
        tag = rel.get("tag_name") or ""
        bid = tag[len(KNOWN_GOOD_TAG):]
        if not rel.get("draft") or not tag.startswith(KNOWN_GOOD_TAG) or not CI_BUILD_ID.fullmatch(bid):
            continue
        assets = [a for a in rel.get("assets", []) if a.get("name") == f"swordster-{bid}-pair.zip"]
        if len(assets) == 1 and len(rel.get("assets", [])) == 1:
            out.append((rel, assets[0], bid))
    return sorted(out, key=lambda t: t[0].get("created_at") or "", reverse=True)


def _provenance_of(rel: dict) -> dict:
    m = re.search(r"```json\n(.*?)\n```", rel.get("body") or "", re.S)
    try:
        return json.loads(m.group(1)) if m else {}
    except ValueError:
        return {}


def fetch_known_good(gh, work: Path, build_id=None):
    """Download and verify the retained known-good pair (newest, or the one for build_id).
    Returns a Pair or None when nothing is retained."""
    found = known_good_releases(gh)
    if build_id is not None:
        found = [t for t in found if t[2] == build_id]
        if not found:
            raise Rejected(f"no retained known-good pair for {build_id}")
    if not found:
        return None
    rel, asset, bid = found[0]
    prov = _provenance_of(rel)
    if prov.get("build_id") != bid or not re.fullmatch(r"[0-9a-f]{40}", prov.get("source_commit") or ""):
        raise Rejected(f"known-good release {rel.get('tag_name')} has no usable provenance record")
    zpath = work / f"known-good-{bid}.zip"
    gh.download_asset(asset, zpath)
    if sha256_file(zpath) != prov.get("pair_zip_sha256"):
        raise Rejected(f"known-good pair {bid} does not match the checksum recorded when it was retained")
    safe_extract(zpath, work / f"kg-{bid}")
    pair = verify_pair(work / f"kg-{bid}", bid, prov["source_commit"])
    log(f"Known-good pair {bid} (commit {prov['source_commit']}) verified")
    summary(f"- Known-good rollback pair: `{bid}` (commit `{prov['source_commit']}`)")
    return pair


# ------------------------------------------------------------------ itch.io

def load_itch_config() -> dict:
    """Everything a push needs, checked before anything is downloaded or pushed."""
    key, target = os.environ.get("BUTLER_API_KEY", ""), os.environ.get("ITCH_TARGET", "")
    butler = os.environ.get("BUTLER", "butler")
    if not key.strip():
        raise ConfigError("BUTLER_API_KEY is not set (an environment secret of the itch-io environment)")
    if not ITCH_TARGET_RE.fullmatch(target):
        raise ConfigError("ITCH_TARGET must be the lower-case itch.io project as user/game "
                          "(the ITCH_TARGET variable of the itch-io environment)")
    want = read_lock()["BUTLER_VERSION"]
    try:
        got = subprocess.run([butler, "version"], capture_output=True, text=True, timeout=60)
    except (OSError, subprocess.SubprocessError) as e:
        raise ConfigError(f"cannot run butler at {butler!r}: {e}")
    reported = (got.stdout + got.stderr).strip().splitlines()[:1]
    if got.returncode != 0 or not reported or not reported[0].startswith(f"v{want},"):
        raise ConfigError(f"butler reports {reported!r}, expected v{want} (tools/godot/butler.lock)")
    return {"key": key, "target": target, "butler": butler}


def butler_push(cfg: dict, src: Path, channel: str, build_id: str) -> bool:
    log(f"Pushing {src.name} to channel {channel} as {build_id}")
    env = dict(os.environ, BUTLER_API_KEY=cfg["key"])
    cmd = [cfg["butler"], "push", str(src), f"{cfg['target']}:{channel}", "--userversion", build_id]
    try:
        rc = subprocess.run(cmd, env=env, timeout=1800).returncode
    except (OSError, subprocess.SubprocessError) as e:
        print(f"butler push failed to run: {e}", file=sys.stderr)
        return False
    if rc != 0:
        print(f"butler push to {channel} exited with {rc}", file=sys.stderr)
    return rc == 0


def fetch_latest(target: str, channel: str):
    """User version itch.io reports for a channel: the documented update-check API
    (https://itch.io/docs/butler/pushing.html). Returns None when it cannot say."""
    q = urllib.parse.urlencode({"target": target, "channel_name": channel})
    try:
        with urllib.request.urlopen(f"https://api.itch.io/wharf/latest?{q}", timeout=30) as r:
            return json.loads(r.read()).get("latest")
    except (OSError, ValueError):
        return None


def confirm(cfg: dict, expected: dict) -> bool:
    timeout = float(os.environ.get("ITCH_CONFIRM_TIMEOUT", "1800"))
    interval = float(os.environ.get("ITCH_CONFIRM_INTERVAL", "30"))
    deadline = time.monotonic() + timeout
    while True:
        seen = {ch: fetch_latest(cfg["target"], ch) for ch in expected}
        if seen == expected or time.monotonic() >= deadline:
            break
        time.sleep(interval)
    for ch, want in expected.items():
        state = "confirmed" if seen[ch] == want else "NOT confirmed"
        log(f"channel {ch}: itch.io reports {seen[ch]!r}, expected {want} ({state})")
        summary(f"- Channel `{ch}`: itch.io reports `{seen[ch]}`, expected `{want}` ({state})")
    return seen == expected


def push_pair(cfg: dict, pair: Pair, restore=None) -> int:
    """Push both channels of `pair`. Not atomic, and a failed push proves nothing about its
    channel: butler can exit non-zero or time out after itch.io has already taken the build
    (butler's push reports failures after finalizing). So after ANY failed push, re-push
    `restore` (the known-good pair) to both channels once; without one, or if that fails
    too, report that the channels may differ. Never retries further."""
    for channel, src in pair.channels():
        if butler_push(cfg, src, channel, pair.build_id):
            continue
        log(f"{channel} push of {pair.build_id} failed; it may still have reached itch.io, "
            "so the channels may now differ")
        if restore is None:
            summary(f"- Result: `{channel}` push of `{pair.build_id}` failed and there is no pair to restore; "
                    f"a failed push may still have reached itch.io, so each channel may carry `{pair.build_id}` "
                    f"or its previous build (exit {EXIT_MIXED})")
            return EXIT_MIXED
        log(f"Restoring the known-good pair {restore.build_id} to both channels")
        for ch, s in restore.channels():
            if not butler_push(cfg, s, ch, restore.build_id):
                summary(f"- Result: restore of `{restore.build_id}` failed on `{ch}`; channels may differ "
                        f"(exit {EXIT_MIXED})")
                return EXIT_MIXED
        ok = confirm(cfg, {ch: restore.build_id for ch, _ in restore.channels()})
        code = EXIT_RESTORED if ok else EXIT_UNCONFIRMED
        summary(f"- Result: publication of `{pair.build_id}` failed; known-good `{restore.build_id}` "
                f"re-pushed to both channels (exit {code})")
        return code
    ok = confirm(cfg, {ch: pair.build_id for ch, _ in pair.channels()})
    summary(f"- Result: `{pair.build_id}` pushed to both channels; "
            + ("confirmed by itch.io (exit 0)" if ok else f"not confirmed by itch.io (exit {EXIT_UNCONFIRMED})"))
    return EXIT_OK if ok else EXIT_UNCONFIRMED


# ------------------------------------------------------------------ commands

def work_dir() -> Path:
    base = os.environ.get("SWORDSTER_PUBLISH_WORK")
    if base:
        Path(base).mkdir(parents=True, exist_ok=True)
    return Path(tempfile.mkdtemp(prefix="publish.", dir=base or None))


def cmd_publish(build_id: str, allow_no_known_good: bool) -> int:
    summary(f"### Publish `{build_id}`")
    cfg = load_itch_config()
    gh, work = github_from_env(), work_dir()
    pair, _ = fetch_ci_pair(gh, build_id, work)
    known = fetch_known_good(gh, work)
    if known is None and not allow_no_known_good:
        raise ConfigError("no known-good pair is retained; retain one first (action retain), or confirm "
                          "a first publication without one (allow_no_known_good)")
    if known is None:
        log("WARNING: no known-good pair retained; a partial failure cannot be restored automatically")
        summary("- No known-good pair retained (allowed explicitly)")
    return push_pair(cfg, pair, restore=known)


def cmd_rollback(build_id) -> int:
    summary("### Roll back to the known-good pair")
    cfg = load_itch_config()
    gh, work = github_from_env(), work_dir()
    known = fetch_known_good(gh, work, build_id)
    if known is None:
        raise Rejected("no known-good pair is retained; nothing to roll back to")
    return push_pair(cfg, known)


def cmd_retain(build_id: str) -> int:
    summary(f"### Retain `{build_id}` as the known-good pair")
    gh, work = github_from_env(), work_dir()
    tag = f"{KNOWN_GOOD_TAG}{build_id}"
    if any(bid == build_id for _, _, bid in known_good_releases(gh)):
        log(f"{build_id} is already retained ({tag})")
        fetch_known_good(gh, work, build_id)
        return EXIT_OK
    if any(r.get("tag_name") == tag for r in gh.releases()):
        raise Rejected(f"a release tagged {tag} exists but is not a complete draft known-good pair; "
                       "inspect it by hand")
    pair, prov = fetch_ci_pair(gh, build_id, work)
    zpath = work / f"swordster-{build_id}-pair.zip"
    pack.zip_dir(pair.root, zpath, build_id)
    prov["pair_zip_sha256"] = sha256_file(zpath)
    body = ("Known-good Swordster pair kept for itch.io rollback (docs/itchio-publish.md). "
            "Draft on purpose: never publish this release.\n\n```json\n"
            + json.dumps(prov, indent=2, sort_keys=True) + "\n```\n")
    # The release is storage only; the pair's commit is in the provenance above. Its target is
    # the default branch because a target commit whose workflow files differ from the default
    # branch needs the workflows permission, which GITHUB_TOKEN cannot have
    # (docs.github.com/rest/releases/releases#create-a-release).
    rel = gh.create_draft_release(tag, f"Known-good itch.io pair {build_id}", body, gh.default_branch())
    gh.upload_asset(rel, zpath.name, zpath)
    log(f"Uploaded {zpath.name} to draft release {tag}; reading it back")
    fetch_known_good(gh, work_dir(), build_id)
    summary(f"- Retained `{build_id}` as draft release `{tag}`")
    return EXIT_OK


def read_lock() -> dict:
    out = {}
    for line in (HERE / "butler.lock").read_text().splitlines():
        if line.strip() and not line.startswith("#"):
            k, _, v = line.partition("=")
            out[k.strip()] = v.strip()
    return out


def cmd_install_butler(dest: Path) -> int:
    lock = read_lock()
    url = os.environ.get("SWORDSTER_BUTLER_URL", lock["BUTLER_URL"])
    if dest.exists() and any(dest.iterdir()):
        raise ConfigError(f"{dest} is not empty")
    dest.mkdir(parents=True, exist_ok=True)
    zpath = dest.parent / f".{dest.name}.download.zip"
    log(f"Downloading butler from {url}")
    try:
        with urllib.request.urlopen(url, timeout=120) as r, open(zpath, "wb") as out:
            while chunk := r.read(1 << 20):
                out.write(chunk)
    except OSError as e:
        raise ConfigError(f"butler download failed: {e}")
    got = sha256_file(zpath)
    if got != lock["BUTLER_ZIP_SHA256"]:
        zpath.unlink()
        raise ConfigError(f"butler archive checksum {got} does not match butler.lock "
                          f"({lock['BUTLER_ZIP_SHA256']}); itch.io may have released a new butler")
    try:
        dest.rmdir()
        safe_extract(zpath, dest)
    except Rejected as e:
        raise ConfigError(str(e))
    finally:
        zpath.unlink(missing_ok=True)
    exe = dest / "butler"
    exe.chmod(exe.stat().st_mode | stat.S_IXUSR | stat.S_IXGRP | stat.S_IXOTH)
    try:
        reported = subprocess.run([str(exe), "version"], capture_output=True, text=True, timeout=60).stdout.strip()
    except (OSError, subprocess.SubprocessError) as e:
        raise ConfigError(f"installed butler does not run: {e}")
    if not reported.startswith(f"v{lock['BUTLER_VERSION']},"):
        raise ConfigError(f"installed butler reports {reported!r}, expected v{lock['BUTLER_VERSION']}")
    log(f"butler {reported}")
    return EXIT_OK


USAGE = __doc__.split("\n\n")[0]


def main(argv) -> int:
    args = argv[1:]
    try:
        if len(args) in (2, 3) and args[0] == "publish" and args[2:] in ([], ["--allow-no-known-good"]):
            return cmd_publish(args[1], args[2:] == ["--allow-no-known-good"])
        if len(args) in (1, 2) and args[0] == "rollback":
            return cmd_rollback(args[1] if len(args) == 2 else None)
        if len(args) == 2 and args[0] == "retain":
            return cmd_retain(args[1])
        if len(args) == 4 and args[0] == "verify-pair":
            pair = verify_pair(Path(args[1]), args[2], args[3])
            log(f"pair {pair.build_id} verified")
            return EXIT_OK
        if len(args) == 2 and args[0] == "install-butler":
            return cmd_install_butler(Path(args[1]))
    except ConfigError as e:
        print(f"publish: configuration error (exit {EXIT_CONFIG}), nothing was pushed: {e}", file=sys.stderr)
        summary(f"- Result: configuration error, nothing was pushed: {e}")
        return EXIT_CONFIG
    except urllib.error.URLError as e:  # every GitHub call happens before the first push
        print(f"publish: GitHub request failed (exit {EXIT_CONFIG}), nothing was pushed: {e}", file=sys.stderr)
        summary(f"- Result: GitHub request failed, nothing was pushed: {e}")
        return EXIT_CONFIG
    except Rejected as e:
        print(f"publish: rejected (exit {EXIT_REJECTED}), nothing was pushed: {e}", file=sys.stderr)
        summary(f"- Result: rejected, nothing was pushed: {e}")
        return EXIT_REJECTED
    print(USAGE, file=sys.stderr)
    return EXIT_USAGE


if __name__ == "__main__":
    sys.exit(main(sys.argv))
