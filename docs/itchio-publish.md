# Publishing a retained build to itch.io, and rolling back

Operator procedure for issue [#7](https://github.com/theozex4ever/Swordster/issues/7): promote a
Windows/Web pair that CI already built and retained to the existing itch.io tester page, keep a
known-good pair for rollback, and recover when an update fails. The first upload (issue #6) was
done by hand through the website ([`itchio-setup.md`](itchio-setup.md)); this is the path for later
updates.

**Status (2026-11-29):** the workflow and its checks are in the repository and tested offline
(`tools/godot/test_publish.py`, with a fake GitHub, butler and itch.io). It has **not** been run
against the real page: no secret or environment is configured, nothing has been published or
retained with it, and no publish/rollback rehearsal has happened. That hosted evidence is what
still keeps #7 open; record it in [`itchio-evidence.md`](itchio-evidence.md#publication-and-rollback-7).

Placeholders: `<BUILD_ID>`, `<ITCH_USER>/<PROJECT_SLUG>`. Real identifiers stay out of the repository.

## What it does

`.github/workflows/publish-itch.yml` (*Publish to itch.io*) runs only when someone starts it by
hand from `main` (`workflow_dispatch`). The Build workflow never publishes and holds no itch.io
credentials. The publish workflow never builds anything. It has three actions:

| Action | Input | What happens |
|---|---|---|
| `publish` | `build_id` (required) | Selects the CI pair `swordster-<build_id>`, checks where it came from and what it contains, then pushes it to the `web` and `windows` channels. If either push fails, it pushes the known-good pair back to both channels. |
| `rollback` | `build_id` (optional) | Pushes the retained known-good pair to both channels. By default that is the most recently retained pair; give `build_id` to pick a different retained one. |
| `retain` | `build_id` (required) | Keeps the CI pair `<build_id>` as a known-good pair, so it outlives the artifact's 90 days. Pushes nothing. |

What `tools/godot/publish.py` checks before anything is pushed:

- **The build ID.** It must be a CI build ID (`YYYYMMDD-HHMMSS-<9 hex>`). A `-dirty` ID or a custom
  ID is rejected.
- **The artifact.** There must be exactly one artifact `swordster-<build_id>`, and it must not have
  expired. It must have been made by `.github/workflows/build.yml` in a completed, **successful**
  run of **this repository**, built from this repository's own branches (a fork's pull request is
  rejected). The run's commit must be the commit the build ID names.
- **The download.** The downloaded ZIP must match the SHA-256 digest that GitHub recorded for the
  artifact.
- **The pair's contents.** The pair must hold exactly the four entries `build-godot.sh` produces,
  and both `SHA256SUMS` manifests must verify. `BUILD-INFO.json` must give this build ID and the
  run's commit, with `source_dirty=false`, single-thread and no extensions, and must be identical in
  the Web folder and the Windows ZIP. The Web folder must hold exactly the pinned export files.
  The Windows ZIP must hold exactly its six files, and they must match the ZIP's own `SHA256SUMS`.
- **The known-good pair.** It is downloaded and checked the same way, plus against the checksum
  recorded when it was retained. A known-good pair that fails this check blocks `publish` too.
- **The configuration.** `BUTLER_API_KEY` and `ITCH_TARGET` must be set, and butler must report
  the version pinned in `tools/godot/butler.lock`. This is checked first, before anything is
  downloaded.

**Publication is not atomic.** The two channels are pushed one after the other (`web`, then
`windows`) with `butler push … --userversion <build_id>`. Each push is live as soon as it finishes
(butler documentation), so for a short time testers can see a mixed pair. After pushing, the tool
polls itch.io's update-check API (`https://api.itch.io/wharf/latest`, documented in the butler
docs) until both channels report the expected build ID, for up to 30 minutes. It reports each
channel in the job summary.

**A failed push may still have changed its channel.** butler can exit with an error, or time out,
after itch.io has already taken the build (butler finalizes the build on itch.io before it reports
some failures). So the tool never treats a failed push as "nothing changed". After any failed push,
`publish` pushes the known-good pair back to both channels, once, and confirms it. If there is
nothing to restore (a publication with `allow_no_known_good`, or a failing `rollback`, which is
itself the restore) or that restore fails, it stops with exit 24: the channels may differ. It
does not retry further.

### Exit codes

| Code | Meaning | What to do |
|---|---|---|
| 0 | Done. For `publish` and `rollback`, itch.io confirmed both channels at the expected build. | Do the tester checks below. |
| 20 | The configuration, credentials or GitHub access is missing or wrong. Nothing was pushed. | Fix the setup, then run again. |
| 21 | The selected pair or the known-good pair was rejected (provenance or contents). Nothing was pushed. | Read the message. Pick another build, or retain a new known-good pair. |
| 23 | A push failed (it may or may not have reached itch.io). The known-good pair was pushed back to both channels and confirmed. **The requested build is not live.** | Find the cause, then publish again. |
| 24 | A push failed and the channels could not be restored: there was no known-good pair to restore, or the restore (or a `rollback`) push failed too. Each channel may carry the new build or its previous one. | Check the channel list on the itch.io edit page. Run `rollback`. If that also fails, restore by hand (see *Manual recovery*). |
| 25 | Every push succeeded, but itch.io did not report the expected versions in time. | Check the channel list on the itch.io edit page. Run `rollback` if a channel is wrong. |

There is no exit 22: no push failure is reported as leaving the channels unchanged.

## One-time setup (repository and itch.io owner only)

No agent or pull request does these steps. They need the owner's accounts.

1. **API key.** Use an itch.io API key whose source is `wharf`. It is printed by `butler login` on
   your own machine, and it also appears on itch.io's API keys settings page (see the butler login
   docs). Never put it in the repository, an issue, a pull request or a chat. If it ever appears in
   a log, revoke it.
2. **GitHub environment.** Go to *Settings → Environments → New environment* and name it
   `itch-io`. Add:
   - the environment **secret** `BUTLER_API_KEY` (the key from step 1);
   - the environment **variable** `ITCH_TARGET`, set to the lower-case project as
     `<ITCH_USER>/<PROJECT_SLUG>`.
   Two protections are optional but recommended: **Required reviewers** (yourself), and
   **Deployment branches and tags** set to `main` only. The workflow also refuses to run from
   any ref other than `main`.
3. **Channels on the page.** The first `publish` creates two new butler channels, `web` and
   `windows`. They are separate from the files uploaded by hand for #6. On the itch.io edit
   page, mark the `web` upload as played in the browser; itch.io only lets you do this after the
   channel's first push. Check that the `windows` upload carries the Windows tag; butler sets it
   from the channel name. Then remove or hide the old hand-uploaded files, so that testers do not
   see two builds. Keep the existing kind, pricing (no payments) and access settings. This
   procedure does not change them, and they were not recorded in this repository.
4. **The first known-good pair.** The build the owner accepted for #6,
   `20261116-121017-92c0c6f19`, was built locally and has no CI artifact, so the workflow cannot
   retain it. There is a CI pair of the same commit, `20261116-052412-92c0c6f19`, from a
   successful Build run on `main`. It is a **different build**, and nobody has checked it on the
   page. To get a first known-good pair:
   1. Choose a CI pair (that one, or a newer one).
   2. Publish it with `allow_no_known_good` ticked.
   3. Check it on the page (*Verify* below).
   4. Run `retain` for it.
   After that, `publish` refuses to run unless a known-good pair is retained.

## Select

Pick a successful Build run, usually a push to `main`. Its job summary names the build ID and the
artifact (`swordster-<BUILD_ID>`). From a shell:

```bash
gh run list --repo theozex4ever/Swordster --workflow build.yml --branch main --status success --limit 5
gh api "repos/theozex4ever/Swordster/actions/artifacts?name=swordster-<BUILD_ID>" \
  --jq '.artifacts[] | {name, expired, expires_at, digest, run: .workflow_run.id, sha: .workflow_run.head_sha}'
```

Only a pair whose artifact has not yet expired can be published or retained. Expiry is 90 days
after the build.

## Promote

Actions → *Publish to itch.io* → *Run workflow* (branch `main`), action `publish`, build ID
`<BUILD_ID>`. Or from a shell:

```bash
gh workflow run publish-itch.yml --repo theozex4ever/Swordster --ref main -f action=publish -f build_id=<BUILD_ID>
```

If the `itch-io` environment requires a reviewer, approve the job. The job summary lists the
pair's provenance (commit, branch, event, Build run, artifact digest), the known-good pair and each
channel's confirmed version.

## Verify

A job that exits with 0 only proves that itch.io reports the build ID for both channels. Then
check what testers actually get. Use a **basic itch.io account**: one that is not the creator
account and has no purchases on this project. Testers need such an account (owner decision,
2026-11-29). Do these checks on the real page, not on a CI artifact download:

1. **Browser, cold client.** Use a fresh browser profile or a private window, signed in with the
   basic account. Open the page and launch the game. It must start with no payment or donation
   prompt. The top-left label must read `Build <BUILD_ID> (<commit prefix>)`.
2. **Browser, cached client.** Reload in the same profile with the cache enabled. The same build
   label must appear.
3. **Windows download.** Download the Windows file from the page with the basic account. There
   must be no payment prompt. Extract it. `READ-ME-FIRST.txt` and `BUILD-INFO.json` must name
   `<BUILD_ID>`. Launching it on Windows is part of the device matrix in #22.
4. **Record it.** Put the run URL and the results in
   [`itchio-evidence.md`](itchio-evidence.md#publication-and-rollback-7).

Game controls and the device matrix for a release are not part of this check. See
[`godot/README.md`](../godot/README.md#controls), the
[Android touch reference](reference/android-touch.md) and #22.

## Retain a known-good pair

Once a published pair passes *Verify*, run the workflow with action `retain` and that build ID.
This makes a **draft** release tagged `itch-known-good-<BUILD_ID>`, holding one asset,
`swordster-<BUILD_ID>-pair.zip`: the CI pair exactly as the artifact held it. The release notes
record the provenance and the asset's SHA-256. The tool then downloads the asset again and
verifies it. Running `retain` again for the same build ID changes nothing.

- **Keep it a draft.** The repository is public, and only users with push access can list draft
  releases (GitHub REST docs). A published release would expose the build publicly. Never press
  *Publish release* on it.
- **Draft tags.** GitHub's documentation does not say whether a draft release creates its git tag.
  The release's target is the repository's default branch, because it is only storage: the pair's
  own commit is in the provenance record in the release notes, and the read-back check uses that.
  A target at the pair's commit would fail for any pair built from a commit whose workflow files
  differ from the default branch (such as `20261116-052412-92c0c6f19`): GitHub then requires the
  *workflows* permission, which the workflow's `GITHUB_TOKEN` cannot have (GitHub REST docs,
  *Create a release*). So a tag, if one is created, marks the default branch, not the build.
- **The default for `rollback`** is the most recently retained draft. Delete old drafts in the
  Releases page once you no longer want them.

## Roll back

Run the workflow with action `rollback`. It pushes the newest retained known-good pair, or the
one given as `build_id`, to both channels and confirms them. It does not depend on the Build
artifact still existing. Afterwards, do *Verify* with the known-good build ID.

### Rehearsal required for #7

The acceptance criteria ask for a rehearsal on the real page. Record each step in the evidence
file.

1. Publish a newer pair. Verify it on a cold client and on a cached client.
2. Run `rollback`. Verify that both channels and both clients show the known-good build again.
3. **Recover from a one-channel update.** Using your own butler login, push only the newer pair's
   Web folder:
   `butler push Swordster-<NEW>-web <ITCH_USER>/<PROJECT_SLUG>:web --userversion <NEW>`.
   Confirm that the page now shows mixed builds. Run `rollback`, then confirm both channels are back
   at the known-good build. (The automatic restore after a failed push, exit 23, including a push
   that failed after itch.io took the build, is covered only by the offline tests.)

### Manual recovery

Use this if the workflow itself cannot run. From a machine with butler logged in, download the
known-good asset from the draft release. Extract it into an empty folder. Run:

```bash
python3 -I tools/godot/publish.py verify-pair <folder> <BUILD_ID> <commit>
```

Then push `Swordster-<BUILD_ID>-web/` to `:web` and `Swordster-<BUILD_ID>-windows.zip` to
`:windows`, each with `--userversion <BUILD_ID>`.

## Maintenance and limits

- **butler pin.** butler is pinned in `tools/godot/butler.lock`. itch.io documents only a `LATEST`
  download URL and publishes no checksums, so the pin is the archive's SHA-256 plus the reported
  version. When itch.io releases a new butler, the install step fails with exit 20 rather than
  run an unreviewed binary. To fix it, review the new version and update all three values
  together.
- **Version checks.** If the page's access settings stop the public update-check API from
  answering, publications end with exit 25 even though the pushes worked. Confirm the channels on
  the edit page instead.
- **Offline tests.** Run `python3 tools/godot/test_publish.py` after changing the tool. CI does
  not run it, the same as `test-build-failures.sh`. Its fakes prove the tool's decisions; they are
  not evidence about GitHub, butler or the page.
