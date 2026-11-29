#!/usr/bin/env python3
"""Offline tests for tools/godot/publish.py (issue #7). Stdlib unittest only.

  python3 tools/godot/test_publish.py        (add -v for each case)

GitHub is replaced by an in-memory fake (which enforces the documented create-release
rule on workflow files), butler by a small script that records pushes and can be told to
fail, before or after itch.io takes the build, and itch.io's version report by the fake's
record. These prove the tool's decisions (what it accepts, refuses, pushes and restores);
they are not evidence about the real GitHub API, butler or the itch.io page.
"""
import contextlib
import hashlib
import io
import json
import os
import shutil
import stat
import subprocess
import sys
import tempfile
import unittest
import urllib.error
import zipfile
from pathlib import Path
from unittest import mock

HERE = Path(__file__).resolve().parent
REPO = HERE.parent.parent
sys.path.insert(0, str(HERE))
import publish  # noqa: E402

pack = publish.pack
COMMIT = "5c8fe675214685f8cd52abbf8cd48929b68c2a83"
BID = "20261129-160926-5c8fe6752"
GOOD_COMMIT = "92c0c6f19aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
GOOD = "20261116-052412-92c0c6f19"
DEFAULT_BRANCH = "main"
REPO_ID = 1401186516
SECRET = "test-key-must-never-be-printed"

FAKE_BUTLER = r'''#!/usr/bin/env python3
import json, os, sys
state_path = os.environ["FAKE_BUTLER_STATE"]
args = sys.argv[1:]
if args == ["version"]:
    print(os.environ.get("FAKE_BUTLER_VERSION", "v15.32.0, built on test, ref test"))
    sys.exit(0)
state = json.load(open(state_path))
assert args[0] == "push" and args[3] == "--userversion", args
src, target, version = args[1], args[2], args[4]
channel = target.split(":", 1)[1]
state["pushes"].append([channel, version, os.path.basename(src), bool(os.environ.get("BUTLER_API_KEY"))])
count = sum(1 for p in state["pushes"] if p[0] == channel)
fail = [f.split(":") for f in os.environ.get("FAKE_BUTLER_FAIL", "").split(",") if f]
failed = any(ch == channel and (n == "*" or int(n) == count) for ch, n in fail)
# FAKE_BUTLER_FAIL_LATE=1: itch.io takes the build, then butler still exits 1 (lost response).
if not failed or os.environ.get("FAKE_BUTLER_FAIL_LATE") == "1":
    state["latest"][channel] = version
json.dump(state, open(state_path, "w"))
sys.exit(1 if failed else 0)
'''


def make_pair(parent: Path, bid: str, commit: str, dirty=False) -> Path:
    """A pair laid out exactly as build-godot.sh packages one (fake file contents)."""
    root = parent / bid
    web = root / f"Swordster-{bid}-web"
    win = parent / ".pkg" / f"Swordster-{bid}-windows"
    web.mkdir(parents=True)
    win.mkdir(parents=True)
    info = json.dumps({"build_id": bid, "source_commit": commit, "source_dirty": dirty,
                       "built_at_utc": "2026-11-29T16:09:26Z", "godot_version": "4.7.2",
                       "web_threads": False, "web_extensions": False}, indent=2, sort_keys=True) + "\n"
    for f in publish.WEB_EXPORT_FILES:
        (web / f).write_bytes(f"{bid} {f}".encode())
    (web / "BUILD-INFO.json").write_text(info)
    pack.write_manifest(web, web / "SHA256SUMS")
    for f in publish.WINDOWS_EXPORT_FILES + ("Swordster.ico", "READ-ME-FIRST.txt"):
        (win / f).write_bytes(f"{bid} {f}".encode())
    (win / "BUILD-INFO.json").write_text(info)
    pack.write_manifest(win, win.parent / "inner.sums")
    shutil.move(win.parent / "inner.sums", win / "SHA256SUMS")
    pack.zip_dir(win, root / f"Swordster-{bid}-windows.zip", win.name)
    shutil.rmtree(parent / ".pkg")
    (root / "BUILD-INFO.json").write_text(info)
    pack.write_manifest(root, parent / "outer.sums")
    shutil.move(parent / "outer.sums", root / "SHA256SUMS")
    return root


def remanifest(root: Path) -> None:
    """Re-record a pair's manifests after a deliberate edit, so only deeper checks can notice."""
    web = next(root.glob("*-web"))
    (web / "SHA256SUMS").unlink()
    pack.write_manifest(web, root.parent / "w.sums")
    shutil.move(root.parent / "w.sums", web / "SHA256SUMS")
    (root / "SHA256SUMS").unlink()
    pack.write_manifest(root, root.parent / "o.sums")
    shutil.move(root.parent / "o.sums", root / "SHA256SUMS")


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


class FakeGitHub:
    """In-memory stand-in for publish.GitHub."""

    def __init__(self, files: Path):
        self.files, self.artifacts, self.runs, self.release_list = files, [], {}, []
        self.calls = 0
        # Commits whose .github/workflows differ from the default branch. The real GOOD commit
        # (92c0c6f19) has a different mutation.yml.
        self.other_workflow_commits = {GOOD_COMMIT}

    def _call(self):
        self.calls += 1

    def add_ci_pair(self, bid, commit, **override):
        src = self.files / f"src-{bid}-{len(self.artifacts)}"
        make_pair(src, bid, commit)
        art_zip = self.files / f"art-{bid}-{len(self.artifacts)}.zip"
        pack.zip_dir(src / bid, art_zip, bid)
        run_id = 1000 + len(self.artifacts)
        art = {"id": 50 + len(self.artifacts), "name": f"swordster-{bid}", "expired": False,
               "digest": f"sha256:{sha256(art_zip)}", "_file": art_zip,
               "workflow_run": {"id": run_id, "repository_id": REPO_ID, "head_repository_id": REPO_ID,
                                "head_sha": commit, "head_branch": "main"}}
        run = {"id": run_id, "path": ".github/workflows/build.yml", "status": "completed", "conclusion": "success",
               "event": "push", "head_branch": "main", "head_sha": commit, "html_url": f"https://example.invalid/{run_id}",
               "repository": {"id": REPO_ID}, "head_repository": {"id": REPO_ID}}
        art.update(override.pop("artifact", {}))
        run.update(override.pop("run", {}))
        self.artifacts.append(art)
        self.runs[run_id] = run
        return art, run, src / bid

    # --- the publish.GitHub interface
    def repo_id(self):
        self._call()
        return REPO_ID

    def artifacts_named(self, name):
        self._call()
        return [a for a in self.artifacts if a["name"] == name]

    def run(self, run_id):
        self._call()
        return self.runs[run_id]

    def download_artifact(self, artifact, dest):
        self._call()
        shutil.copy(artifact["_file"], dest)

    def releases(self):
        self._call()
        return list(self.release_list)

    def default_branch(self):
        self._call()
        return DEFAULT_BRANCH

    def create_draft_release(self, tag, name, body, target):
        self._call()
        # docs.github.com/rest/releases/releases#create-a-release: a target whose workflow
        # files differ from the default branch needs the workflows permission, which the
        # workflow's GITHUB_TOKEN cannot have; GitHub answers 403/404.
        if target in self.other_workflow_commits:
            raise urllib.error.HTTPError("https://api.invalid/releases", 403, "needs workflows permission", {}, None)
        rel = {"id": len(self.release_list) + 1, "tag_name": tag, "name": name, "body": body, "draft": True,
               "target_commitish": target, "created_at": f"2026-11-29T00:00:{len(self.release_list):02d}Z",
               "assets": [], "upload_url": "https://uploads.invalid/{?name}"}
        self.release_list.append(rel)
        return rel

    def upload_asset(self, release, name, path):
        self._call()
        stored = self.files / f"asset-{release['id']}-{name}"
        shutil.copy(path, stored)
        asset = {"id": release["id"] * 10, "name": name, "_file": stored}
        release["assets"].append(asset)
        return asset

    def download_asset(self, asset, dest):
        self._call()
        shutil.copy(asset["_file"], dest)


class Base(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp(prefix="test-publish."))
        self.addCleanup(shutil.rmtree, self.tmp)
        self.gh = FakeGitHub(self.tmp)
        self.state = self.tmp / "butler-state.json"
        self.state.write_text(json.dumps({"pushes": [], "latest": {}}))
        butler = self.tmp / "butler"
        butler.write_text(FAKE_BUTLER)
        butler.chmod(0o755)
        env = {"BUTLER_API_KEY": SECRET, "ITCH_TARGET": "tester/swordster", "BUTLER": str(butler),
               "FAKE_BUTLER_STATE": str(self.state), "SWORDSTER_PUBLISH_WORK": str(self.tmp / "work"),
               "ITCH_CONFIRM_TIMEOUT": "0", "ITCH_CONFIRM_INTERVAL": "0", "GITHUB_STEP_SUMMARY": str(self.tmp / "sum.md")}
        patches = [mock.patch.dict(os.environ, env),
                   mock.patch.object(publish, "github_from_env", lambda: self.gh),
                   mock.patch.object(publish, "fetch_latest", self.latest)]
        for p in patches:
            p.start()
            self.addCleanup(p.stop)
        for k in ("FAKE_BUTLER_FAIL", "FAKE_BUTLER_FAIL_LATE", "FAKE_BUTLER_VERSION", "SWORDSTER_BUTLER_URL"):
            os.environ.pop(k, None)
        self.unconfirmed = False
        self.stale_reads = 0

    def latest(self, target, channel):
        if self.unconfirmed:
            return None
        if self.stale_reads:  # itch.io still processing: report the previous version for a while
            self.stale_reads -= 1
            return "previous"
        return json.loads(self.state.read_text())["latest"].get(channel)

    def pushes(self):
        return [tuple(p[:2]) for p in json.loads(self.state.read_text())["pushes"]]

    def run_main(self, *args):
        out, err = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            code = publish.main(["publish.py", *args])
        self.output = out.getvalue() + err.getvalue()
        self.assertNotIn(SECRET, self.output)
        self.assertNotIn(SECRET, (self.tmp / "sum.md").read_text() if (self.tmp / "sum.md").exists() else "")
        return code

    def retain_good(self, bid=GOOD, commit=GOOD_COMMIT):
        self.gh.add_ci_pair(bid, commit)
        self.assertEqual(self.run_main("retain", bid), 0, self.output)


class VerifyPair(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp(prefix="test-pair."))
        self.addCleanup(shutil.rmtree, self.tmp)
        self.root = make_pair(self.tmp, BID, COMMIT)
        self.web = self.root / f"Swordster-{BID}-web"
        self.zip = self.root / f"Swordster-{BID}-windows.zip"

    def rejects(self, fragment, commit=COMMIT):
        with self.assertRaises(publish.Rejected) as ctx:
            publish.verify_pair(self.tmp, BID, commit)
        self.assertIn(fragment, str(ctx.exception))

    def rewrite_zip(self, change):
        members = {}
        with zipfile.ZipFile(self.zip) as z:
            for n in z.namelist():
                members[n] = z.read(n)
        change(members)
        with zipfile.ZipFile(self.zip, "w") as z:
            for n, data in members.items():
                z.writestr(n, data)
        remanifest(self.root)

    def test_intact_pair_passes(self):
        pair = publish.verify_pair(self.tmp, BID, COMMIT)
        self.assertEqual(pair.build_id, BID)
        self.assertEqual([c for c, _ in pair.channels()], ["web", "windows"])

    def test_changed_web_file(self):
        (self.web / "index.wasm").write_bytes(b"tampered")
        self.rejects("SHA256SUMS does not verify")

    def test_extra_file_in_pair_root(self):
        (self.root / "notes.txt").write_text("x")
        self.rejects("pair holds")

    def test_missing_windows_zip(self):
        self.zip.unlink()
        remanifest(self.root)
        self.rejects("pair holds")

    def test_second_pair_beside_it(self):
        (self.tmp / "20200101-000000-0000000aa").mkdir()
        self.rejects("expected exactly")

    def test_extra_web_file_even_when_listed(self):
        (self.web / "index.worker.js").write_text("x")
        remanifest(self.root)
        self.rejects("web folder holds")

    def test_missing_web_file_even_when_unlisted(self):
        (self.web / "index.pck").unlink()
        remanifest(self.root)
        self.rejects("web folder holds")

    def test_build_id_mismatch(self):
        info = json.loads((self.root / "BUILD-INFO.json").read_text())
        info["build_id"] = "20261129-000000-5c8fe6752"
        (self.root / "BUILD-INFO.json").write_text(json.dumps(info))
        remanifest(self.root)
        self.rejects("BUILD-INFO.json is for")

    def test_commit_mismatch(self):
        self.rejects("names commit", commit="f" * 40)

    def test_dirty_build(self):
        shutil.rmtree(self.root)
        make_pair(self.tmp, BID, COMMIT, dirty=True)
        self.rejects("source_dirty")

    def test_web_info_differs(self):
        info = json.loads((self.web / "BUILD-INFO.json").read_text())
        info["built_at_utc"] = "later"
        (self.web / "BUILD-INFO.json").write_text(json.dumps(info))
        remanifest(self.root)
        self.rejects("web BUILD-INFO.json differs")

    def test_windows_member_swapped_with_manifests_redone(self):
        name = f"Swordster-{BID}-windows/Swordster.pck"
        self.rewrite_zip(lambda m: m.__setitem__(name, b"other game"))
        self.rejects("does not match its SHA256SUMS")

    def test_windows_zip_missing_pck(self):
        name = f"Swordster-{BID}-windows/Swordster.pck"
        self.rewrite_zip(lambda m: m.pop(name))
        self.rejects("Windows ZIP holds")

    def test_windows_info_differs(self):
        name = f"Swordster-{BID}-windows/BUILD-INFO.json"
        self.rewrite_zip(lambda m: m.__setitem__(name, b'{"build_id": "other"}'))
        self.rejects("Windows ZIP BUILD-INFO.json differs")


class Selection(Base):
    def assert_rejected_without_push(self, bid, fragment):
        self.retain_good()
        self.assertEqual(self.run_main("publish", bid), publish.EXIT_REJECTED, self.output)
        self.assertIn(fragment, self.output)
        self.assertEqual(self.pushes(), [])

    def test_not_a_ci_build_id(self):
        self.assert_rejected_without_push("latest", "not a CI build ID")

    def test_dirty_build_id(self):
        self.assert_rejected_without_push(BID + "-dirty", "not a CI build ID")

    def test_no_artifact(self):
        self.assert_rejected_without_push(BID, "found 0")

    def test_ambiguous_artifacts(self):
        self.gh.add_ci_pair(BID, COMMIT)
        self.gh.add_ci_pair(BID, COMMIT)
        self.assert_rejected_without_push(BID, "found 2")

    def test_expired(self):
        self.gh.add_ci_pair(BID, COMMIT, artifact={"expired": True})
        self.assert_rejected_without_push(BID, "expired")

    def test_fork_head(self):
        art, _, _ = self.gh.add_ci_pair(BID, COMMIT)
        art["workflow_run"]["head_repository_id"] = 42
        self.assert_rejected_without_push(BID, "not built from this repository")

    def test_failed_run(self):
        self.gh.add_ci_pair(BID, COMMIT, run={"conclusion": "failure"})
        self.assert_rejected_without_push(BID, "not completed/success")

    def test_other_workflow(self):
        self.gh.add_ci_pair(BID, COMMIT, run={"path": ".github/workflows/mutation-gate.yml"})
        self.assert_rejected_without_push(BID, "not .github/workflows/build.yml")

    def test_build_id_names_other_commit(self):
        other = "aaaaaaaaa" + COMMIT[9:]
        art, run, _ = self.gh.add_ci_pair(BID, COMMIT)
        art["workflow_run"]["head_sha"] = run["head_sha"] = other
        self.assert_rejected_without_push(BID, "build ID names commit")

    def test_digest_mismatch(self):
        self.gh.add_ci_pair(BID, COMMIT, artifact={"digest": "sha256:" + "0" * 64})
        self.assert_rejected_without_push(BID, "does not match its recorded digest")

    def test_digest_missing(self):
        self.gh.add_ci_pair(BID, COMMIT, artifact={"digest": None})
        self.assert_rejected_without_push(BID, "no sha256 digest")

    def test_tampered_artifact_with_matching_digest(self):
        art, _, src = self.gh.add_ci_pair(BID, COMMIT)
        (src / f"Swordster-{BID}-web" / "index.js").write_text("evil")
        pack.zip_dir(src, art["_file"], BID)
        art["digest"] = f"sha256:{sha256(art['_file'])}"
        self.assert_rejected_without_push(BID, "SHA256SUMS does not verify")

    def test_unsafe_member(self):
        art, _, _ = self.gh.add_ci_pair(BID, COMMIT)
        with zipfile.ZipFile(art["_file"], "a") as z:
            z.writestr("../escape.txt", "x")
        art["digest"] = f"sha256:{sha256(art['_file'])}"
        self.assert_rejected_without_push(BID, "unsafe member")


class Config(Base):
    def assert_config_error(self, *args):
        self.gh.add_ci_pair(BID, COMMIT)
        code = self.run_main(*args)
        self.assertEqual(code, publish.EXIT_CONFIG, self.output)
        self.assertEqual(self.pushes(), [])
        return code

    def test_missing_key_fails_before_github(self):
        os.environ["BUTLER_API_KEY"] = ""
        self.assert_config_error("publish", BID)
        self.assertEqual(self.gh.calls, 0)
        self.assertIn("BUTLER_API_KEY", self.output)

    def test_bad_target(self):
        os.environ["ITCH_TARGET"] = "https://example.invalid/swordster"
        self.assert_config_error("rollback")
        self.assertEqual(self.gh.calls, 0)

    def test_unpinned_butler(self):
        os.environ["FAKE_BUTLER_VERSION"] = "v15.99.0, built on later"
        self.assert_config_error("publish", BID)
        self.assertEqual(self.gh.calls, 0)

    def test_missing_butler(self):
        os.environ["BUTLER"] = str(self.tmp / "no-such-butler")
        self.assert_config_error("publish", BID)

    def test_no_known_good_needs_explicit_permission(self):
        self.assert_config_error("publish", BID)
        self.assertIn("no known-good pair is retained", self.output)

    def test_github_failure_is_not_a_push(self):
        import urllib.error

        def broken(*a):
            raise urllib.error.URLError("offline")
        self.gh.repo_id = broken
        self.gh.add_ci_pair(BID, COMMIT)
        self.assertEqual(self.run_main("publish", BID), publish.EXIT_CONFIG, self.output)
        self.assertEqual(self.pushes(), [])

    def test_usage(self):
        self.assertEqual(self.run_main("publish"), publish.EXIT_USAGE)
        self.assertEqual(self.run_main("publish", BID, "--force"), publish.EXIT_USAGE)


class Publication(Base):
    def setUp(self):
        super().setUp()
        self.retain_good()
        self.gh.add_ci_pair(BID, COMMIT)

    def test_publishes_both_channels_web_first(self):
        self.assertEqual(self.run_main("publish", BID), 0, self.output)
        self.assertEqual(self.pushes(), [("web", BID), ("windows", BID)])
        pushes = json.loads(self.state.read_text())["pushes"]
        self.assertEqual([p[2] for p in pushes], [f"Swordster-{BID}-web", f"Swordster-{BID}-windows.zip"])
        self.assertTrue(all(p[3] for p in pushes), "butler must receive BUTLER_API_KEY")

    def live(self, web, windows):
        state = json.loads(self.state.read_text())
        state["latest"] = {"web": web, "windows": windows}
        self.state.write_text(json.dumps(state))

    def latest_versions(self):
        return json.loads(self.state.read_text())["latest"]

    def test_first_push_fails_known_good_restored(self):
        os.environ["FAKE_BUTLER_FAIL"] = "web:1"
        self.assertEqual(self.run_main("publish", BID), publish.EXIT_RESTORED, self.output)
        self.assertEqual(self.pushes(), [("web", BID), ("web", GOOD), ("windows", GOOD)])
        self.assertEqual(self.latest_versions(), {"web": GOOD, "windows": GOOD})

    def test_first_push_fails_after_itch_took_it_is_restored(self):
        # The web build is live, but butler exits 1: a failure is never "unchanged".
        self.live(GOOD, GOOD)
        os.environ.update(FAKE_BUTLER_FAIL="web:1", FAKE_BUTLER_FAIL_LATE="1")
        self.assertEqual(self.run_main("publish", BID), publish.EXIT_RESTORED, self.output)
        self.assertEqual(self.pushes(), [("web", BID), ("web", GOOD), ("windows", GOOD)])
        self.assertEqual(self.latest_versions(), {"web": GOOD, "windows": GOOD})
        self.assertNotIn("unchanged", self.output + (self.tmp / "sum.md").read_text())

    def test_first_push_times_out_after_itch_took_it_is_restored(self):
        self.live(GOOD, GOOD)
        real_run = subprocess.run

        def run(cmd, **kw):
            result = real_run(cmd, **kw)
            if cmd[1:2] == ["push"] and cmd[3].endswith(":web") and cmd[-1] == BID:
                raise subprocess.TimeoutExpired(cmd, kw.get("timeout"))
            return result
        with mock.patch.object(publish.subprocess, "run", run):
            self.assertEqual(self.run_main("publish", BID), publish.EXIT_RESTORED, self.output)
        self.assertEqual(self.pushes(), [("web", BID), ("web", GOOD), ("windows", GOOD)])
        self.assertEqual(self.latest_versions(), {"web": GOOD, "windows": GOOD})

    def test_restore_after_first_push_failure_also_fails_is_mixed(self):
        self.live(GOOD, GOOD)
        os.environ.update(FAKE_BUTLER_FAIL="web:*", FAKE_BUTLER_FAIL_LATE="1")
        self.assertEqual(self.run_main("publish", BID), publish.EXIT_MIXED, self.output)
        self.assertEqual(self.pushes(), [("web", BID), ("web", GOOD)], "no retry beyond one restore")
        self.assertIn("channels may differ", (self.tmp / "sum.md").read_text())

    def test_second_push_fails_known_good_restored(self):
        os.environ["FAKE_BUTLER_FAIL"] = "windows:1"
        self.assertEqual(self.run_main("publish", BID), publish.EXIT_RESTORED, self.output)
        self.assertEqual(self.pushes(), [("web", BID), ("windows", BID), ("web", GOOD), ("windows", GOOD)])
        self.assertEqual(json.loads(self.state.read_text())["latest"], {"web": GOOD, "windows": GOOD})

    def test_restore_also_fails_is_reported_mixed(self):
        os.environ["FAKE_BUTLER_FAIL"] = "windows:*"
        self.assertEqual(self.run_main("publish", BID), publish.EXIT_MIXED, self.output)
        self.assertEqual(json.loads(self.state.read_text())["latest"], {"web": GOOD})

    def test_unconfirmed_versions(self):
        self.unconfirmed = True
        self.assertEqual(self.run_main("publish", BID), publish.EXIT_UNCONFIRMED, self.output)
        self.assertIn("NOT confirmed", self.output)

    def test_waits_for_itch_to_report_the_new_versions(self):
        os.environ["ITCH_CONFIRM_TIMEOUT"] = "60"
        self.stale_reads = 5
        self.assertEqual(self.run_main("publish", BID), 0, self.output)
        self.assertEqual(self.stale_reads, 0)

    def test_swapped_known_good_pair_blocks_publication(self):
        # A different, internally consistent pair under the same name: only the checksum
        # recorded at retention time can tell.
        asset = self.gh.release_list[0]["assets"][0]["_file"]
        other = self.tmp / "other"
        make_pair(other, GOOD, GOOD_COMMIT)
        (other / GOOD / f"Swordster-{GOOD}-web" / "index.js").write_text("different build")
        remanifest(other / GOOD)
        pack.zip_dir(other / GOOD, asset, GOOD)
        self.assertEqual(self.run_main("publish", BID), publish.EXIT_REJECTED, self.output)
        self.assertIn("checksum recorded when it was retained", self.output)
        self.assertEqual(self.pushes(), [])

    def test_tampered_known_good_blocks_publication(self):
        rel = self.gh.release_list[0]
        with zipfile.ZipFile(rel["assets"][0]["_file"], "a") as z:
            z.writestr(f"{GOOD}/extra.txt", "x")
        self.assertEqual(self.run_main("publish", BID), publish.EXIT_REJECTED, self.output)
        self.assertEqual(self.pushes(), [])


class FirstPublication(Base):
    def test_allowed_explicitly_and_partial_failure_is_mixed(self):
        self.gh.add_ci_pair(BID, COMMIT)
        os.environ["FAKE_BUTLER_FAIL"] = "windows:1"
        self.assertEqual(self.run_main("publish", BID, "--allow-no-known-good"), publish.EXIT_MIXED, self.output)
        self.assertEqual(self.pushes(), [("web", BID), ("windows", BID)])

    def test_allowed_explicitly(self):
        self.gh.add_ci_pair(BID, COMMIT)
        self.assertEqual(self.run_main("publish", BID, "--allow-no-known-good"), 0, self.output)

    def test_first_push_failure_without_known_good_is_mixed_not_unchanged(self):
        self.gh.add_ci_pair(BID, COMMIT)
        os.environ.update(FAKE_BUTLER_FAIL="web:1", FAKE_BUTLER_FAIL_LATE="1")
        self.assertEqual(self.run_main("publish", BID, "--allow-no-known-good"), publish.EXIT_MIXED, self.output)
        self.assertEqual(self.pushes(), [("web", BID)])
        self.assertEqual(json.loads(self.state.read_text())["latest"], {"web": BID}, "the failed push did land")
        self.assertIn("may still have reached itch.io", (self.tmp / "sum.md").read_text())


class Retention(Base):
    def test_retain_makes_one_private_draft_with_provenance(self):
        self.retain_good()
        [rel] = self.gh.release_list
        self.assertTrue(rel["draft"])
        self.assertEqual(rel["tag_name"], f"itch-known-good-{GOOD}")
        self.assertEqual(rel["target_commitish"], DEFAULT_BRANCH, "storage anchor, not the pair's commit")
        self.assertEqual([a["name"] for a in rel["assets"]], [f"swordster-{GOOD}-pair.zip"])
        prov = publish._provenance_of(rel)
        self.assertEqual((prov["build_id"], prov["source_commit"]), (GOOD, GOOD_COMMIT))
        self.assertEqual(prov["pair_zip_sha256"], sha256(rel["assets"][0]["_file"]))
        self.assertEqual(self.pushes(), [], "retaining never pushes")

    def test_retains_a_commit_whose_workflows_differ_from_the_default_branch(self):
        newer = "20261129-061146-8e27fdbe3"
        commit = "8e27fdbe3" + "b" * 31
        self.gh.other_workflow_commits.add(commit)  # e.g. a same-repo branch that edits a workflow
        self.retain_good(newer, commit)
        rel = self.gh.release_list[-1]
        self.assertEqual(publish._provenance_of(rel)["source_commit"], commit)
        self.assertEqual(self.run_main("rollback", newer), 0, self.output)

    def test_retain_is_idempotent(self):
        self.retain_good()
        self.assertEqual(self.run_main("retain", GOOD), 0, self.output)
        self.assertEqual(len(self.gh.release_list), 1)

    def test_retain_rejects_bad_pair(self):
        self.gh.add_ci_pair(GOOD, GOOD_COMMIT, run={"conclusion": "cancelled"})
        self.assertEqual(self.run_main("retain", GOOD), publish.EXIT_REJECTED, self.output)
        self.assertEqual(self.gh.release_list, [])

    def test_retained_pair_outlives_its_ci_artifact(self):
        self.retain_good()
        self.gh.artifacts.clear()  # the Build artifact expired and is gone
        self.assertEqual(self.run_main("rollback"), 0, self.output)
        self.assertEqual(self.pushes(), [("web", GOOD), ("windows", GOOD)])

    def test_rollback_uses_newest_retained_or_the_named_one(self):
        self.retain_good()
        newer = "20261129-061146-8e27fdbe3"
        self.retain_good(newer, "8e27fdbe3" + "b" * 31)
        self.assertEqual(self.run_main("rollback"), 0, self.output)
        self.assertEqual(self.pushes()[-2:], [("web", newer), ("windows", newer)])
        self.assertEqual(self.run_main("rollback", GOOD), 0, self.output)
        self.assertEqual(self.pushes()[-2:], [("web", GOOD), ("windows", GOOD)])

    def test_rollback_without_retained_pair(self):
        self.assertEqual(self.run_main("rollback"), publish.EXIT_REJECTED, self.output)
        self.assertEqual(self.pushes(), [])

    def test_published_or_incomplete_releases_are_not_known_good(self):
        self.retain_good()
        self.gh.release_list[0]["draft"] = False
        self.gh.release_list.append({"tag_name": f"itch-known-good-{BID}", "draft": True, "assets": [],
                                     "created_at": "2026-12-01T00:00:00Z"})
        self.assertEqual(self.run_main("rollback"), publish.EXIT_REJECTED, self.output)
        self.assertEqual(self.pushes(), [])

    def test_rollback_partial_failure_is_mixed(self):
        self.retain_good()
        os.environ["FAKE_BUTLER_FAIL"] = "windows:1"
        self.assertEqual(self.run_main("rollback"), publish.EXIT_MIXED, self.output)

    def test_rollback_first_push_failure_is_mixed(self):
        self.retain_good()
        os.environ["FAKE_BUTLER_FAIL"] = "web:1"
        self.assertEqual(self.run_main("rollback"), publish.EXIT_MIXED, self.output)
        self.assertEqual(self.pushes(), [("web", GOOD)])


class GitHubRequests(unittest.TestCase):
    """The real publish.GitHub class, with only the HTTP layer replaced."""

    def setUp(self):
        self.gh = publish.GitHub("o/r", "token")
        self.sent = []

        def fake_open(method, url, data=None, headers=None, auth=True):
            self.sent.append((method, url, json.loads(data) if data else None))
            reply = {"id": 7, "default_branch": "trunk"} if method == "GET" else {"id": 1}
            return io.BytesIO(json.dumps(reply).encode())
        self.gh._open = fake_open

    def test_release_target_is_the_default_branch_from_the_repository(self):
        self.assertEqual(self.gh.default_branch(), "trunk")
        self.gh.create_draft_release("itch-known-good-x", "n", "b", self.gh.default_branch())
        method, url, body = self.sent[-1]
        self.assertEqual((method, url), ("POST", "https://api.github.com/repos/o/r/releases"))
        self.assertEqual((body["target_commitish"], body["draft"]), ("trunk", True))


class InstallButler(Base):
    def fake_archive(self):
        archive = self.tmp / "butler-archive.zip"
        with zipfile.ZipFile(archive, "w") as z:
            info = zipfile.ZipInfo("butler")
            info.external_attr = 0o755 << 16
            z.writestr(info, FAKE_BUTLER)
            z.writestr("7z.so", b"lib")
        os.environ["SWORDSTER_BUTLER_URL"] = archive.as_uri()
        return archive

    def test_checksum_mismatch_installs_nothing(self):
        self.fake_archive()
        dest = self.tmp / "inst"
        self.assertEqual(self.run_main("install-butler", str(dest)), publish.EXIT_CONFIG, self.output)
        self.assertIn("does not match butler.lock", self.output)
        self.assertFalse((dest / "butler").exists())

    def test_pinned_archive_installs(self):
        archive = self.fake_archive()
        lock = dict(publish.read_lock(), BUTLER_ZIP_SHA256=sha256(archive))
        with mock.patch.object(publish, "read_lock", lambda: lock):
            self.assertEqual(self.run_main("install-butler", str(self.tmp / "inst")), 0, self.output)
        self.assertTrue(os.stat(self.tmp / "inst" / "butler").st_mode & stat.S_IXUSR)

    def test_lock_is_complete(self):
        lock = publish.read_lock()
        self.assertEqual(set(lock), {"BUTLER_URL", "BUTLER_ZIP_SHA256", "BUTLER_VERSION"})
        self.assertRegex(lock["BUTLER_ZIP_SHA256"], r"^[0-9a-f]{64}$")


class Consistency(unittest.TestCase):
    def bash_array(self, name):
        text = (REPO / "build-godot.sh").read_text()
        start = text.index(f"{name}=(") + len(name) + 2
        return tuple(text[start:text.index(")", start)].split())

    def test_file_sets_match_build_script(self):
        self.assertEqual(publish.WEB_EXPORT_FILES, self.bash_array("WEB_EXPORT_FILES"))
        self.assertEqual(publish.WINDOWS_EXPORT_FILES, self.bash_array("WINDOWS_EXPORT_FILES"))

    def test_publication_is_manual_only_and_build_holds_no_itch_secret(self):
        wf = (REPO / ".github/workflows/publish-itch.yml").read_text()
        on_block = wf[wf.index("\non:\n"):wf.index("\npermissions:")]
        self.assertIn("workflow_dispatch:", on_block)
        for trigger in ("push:", "pull_request", "schedule:", "workflow_run:", "release:"):
            self.assertNotIn(trigger, on_block)
        build = (REPO / ".github/workflows/build.yml").read_text()
        self.assertNotIn("BUTLER", build)
        self.assertNotIn("secrets.", build)


if __name__ == "__main__":
    unittest.main()
