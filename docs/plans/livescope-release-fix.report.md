# LiveScope Mac release fix and device-like run (app)

- Request: owner, via the conductor, 2026-11-30.
  - Drop the iOS-on-Mac path.
  - Fix the broken Mac release zip, verify it, and replace the v1.0.0 asset.
  - Measure the native Mac app under phone-like constraints, never launching anything unverified.
- Branch: `work/app` (rebased on `origin/main` 6f3b363), local commits only, not pushed.
- Status: **done.**
  - The v1.0.0 asset `LiveScope-mac-4addb00fe6ff.zip` is replaced. The downloaded copy passes every check below.
  - Four 10-minute device-like runs completed. Each launch was clean on the first verified try, with no dialog.
  - The runs found three app defects, all fixed.

## What was broken

The published zip carried **49 AppleDouble files** (`._Info.plist`, `.__CodeSignature`, `._Resources`, `SamplePhotos/._*.jpg`, ...):
- `package-mac.sh` zipped with `ditto -c -k --keepParent`, which stores extended attributes (provenance and similar) as `._*` entries.
- Any unzip other than `ditto -x` turns them into real files inside the signed bundle.

Reproduced on the old asset, downloaded fresh:

```
$ codesign --verify --deep --strict -vv LiveScopeMac.app
file added: .../LiveScopeMac.app/Contents/Resources/SamplePhotos/._4-snail.jpg
file added: .../LiveScopeMac.app/Contents/.__CodeSignature
file added: .../LiveScopeMac.app/Contents/._Resources
file added: .../LiveScopeMac.app/Contents/._Info.plist
$ spctl -a -t exec -vv LiveScopeMac.app        # with a quarantine attribute
LiveScopeMac.app: a sealed resource is missing or invalid
$ syspolicy_check distribution LiveScopeMac.app
Codesign Error  File: LiveScopeMac.app/Contents/MacOS/._LiveScopeMac  Severity: Fatal
  Full Error: File added after outer app bundle was codesigned.
```

"A sealed resource is missing or invalid" is what Gatekeeper shows as "damaged, can't be opened".

## The fix (c134bde)

`app/scripts/package-mac.sh`:
1. **Resources come from the build.** The sample photos and `attributions.json` are build resources (`Artifacts/SamplePhotos` in `project.yml`), checked inside the archived app. Nothing is added to the bundle afterwards.
2. **Extended attributes cleared** on every file (`find … -exec xattr -c`). This macOS's `xattr` has no `-r`.
3. **Signed last**, ad hoc and `--deep`, with the entitlements Xcode signed (app sandbox and camera). The flags are unchanged: ad hoc, no hardened runtime, as in the original archive.
4. **Zipped** with `ditto -c -k --norsrc --noextattr --keepParent`. Nothing touches the bundle after signing.
5. **Verification** by the new `app/scripts/verify-mac-zip.sh`. It fails the build unless a fresh `ditto -x -k` extraction passes all of these:
   - no `._*` or `__MACOSX` entries, in the archive listing or on disk;
   - `codesign --verify --deep --strict -vv`;
   - identifier `me.byeolki.livescope.mac`, with the sandbox and camera entitlements;
   - on a copy with a quarantine attribute, `spctl` rejects it with no "damaged" wording, and `syspolicy_check distribution` lists no codesign error (only the expected notarisation findings, ADR-022).

   It never opens or launches the app. It fails on the old asset, at the first check.

## Downloaded-asset verification

Uploaded with `gh release upload v1.0.0 … --clobber --repo byeolki/livescope`, under the same asset name. Then re-downloaded with `gh release download` into an empty temp dir:

```
local      ac09c28ec26015bad6667bac15bcdefcf4d36bc1158a8bf1b2d7d8ca746dfea7  build/mac-release/LiveScope-mac-4addb00fe6ff.zip
downloaded ac09c28ec26015bad6667bac15bcdefcf4d36bc1158a8bf1b2d7d8ca746dfea7  /tmp/livescope-rel/after/LiveScope-mac-4addb00fe6ff.zip
$ scripts/verify-mac-zip.sh /tmp/livescope-rel/after/LiveScope-mac-4addb00fe6ff.zip
== zip: /tmp/livescope-rel/after/LiveScope-mac-4addb00fe6ff.zip ( 81M, sha256 ac09c28ec26015ba)
ok: no ._* or __MACOSX entries in the archive listing
ok: no ._* or __MACOSX files after ditto -x -k
== codesign --verify --deep --strict -vv
.../x/LiveScopeMac.app: valid on disk
.../x/LiveScopeMac.app: satisfies its Designated Requirement
== codesign -dvv
Identifier=me.byeolki.livescope.mac
Format=app bundle with Mach-O thin (arm64)
CodeDirectory v=20400 size=3345 flags=0x2(adhoc) hashes=94+7 location=embedded
Signature=adhoc
TeamIdentifier=not set
Sealed Resources version=2 rules=13 files=30
ok: sandbox and camera entitlements signed
== Gatekeeper on a quarantined copy (assessment only, nothing is opened)
LiveScopeMac.app: rejected
ok: spctl rejects it only as an unidentified, unnotarised app
   1 App has failed one or more pre-distribution checks.
   1 Full Error: A Notarization ticket is not stapled to this application.
   1 Full Error: This app is adhoc signed. While it may run locally, adhoc
ok: syspolicy_check lists no codesign error (notarisation findings are expected: ADR-022)
PASS: /tmp/livescope-rel/after/LiveScope-mac-4addb00fe6ff.zip
```

- The release now lists `LiveScope-mac-4addb00fe6ff.zip`: 75,938,622 bytes, updated 2026-11-30T14:15:46Z.
- The zip contains `SamplePhotos/` with the four photos and `attributions.json`.

## Proposed README text: "Run on a Mac" (for the conductor; README not edited)

> **Run on a Mac** (Apple silicon, macOS 14 or later)
>
> 1. Download `LiveScope-mac-4addb00fe6ff.zip` from the v1.0.0 release and double-click it to unzip. Move `LiveScopeMac.app` to Applications if you like.
> 2. Open it. The app is not notarised (a hackathon build without a paid Developer ID), so macOS stops the first launch with "“LiveScopeMac” Not Opened: Apple could not verify it is free of malware". Click **Done**.
> 3. Open **System Settings > Privacy & Security**, scroll to **Security**, and click **Open Anyway** next to "“LiveScopeMac” was blocked". Confirm with your password, then click **Open**. macOS remembers this; later launches open normally.
>
> Terminal alternative: `xattr -d com.apple.quarantine /Applications/LiveScopeMac.app`, then open the app.
>
> On first **Start**, LiveScope asks for the camera; everything stays on your Mac. Without a camera, choose **Try the sample photos**.

The Settings path and the `xattr` command follow macOS's documented flow for unnotarised apps; neither was tried here, because that needs launching the app on the owner's screen.
- `xattr -d` (not `-dr`) is deliberate: on this Mac's macOS, `xattr` has no `-r` flag.
- Needs manual check: the owner runs both paths once on a downloaded copy.

## Device-like run of the native Mac app (D in docs/research/perf-proxy.md)

**A device-like environment, not the device.**
- Release, team-signed. `codesign --verify --deep --strict` passed before every launch.
- Launched hidden with `open -g -j`, and fed `-livescopeReplay 30` for 10 minutes per run.
- Runner: `app/scripts/perf-mac.sh`.
- **Memory warnings:** `notifyutil -p me.byeolki.livescope.qa.memorywarning` every 120 s, handled like UIKit's warning.
- **Cold cache:** run 1 was the app's first launch ever on this Mac. The sandbox container was empty, so there was no e5rt Neural Engine plan.
- **Warm cache:** runs 2-4 reuse it.

| | 1. Cold, normal | 2. Warm, normal | 3. Warm, `taskpolicy -b` | 4. Warm, normal, `-livescopeTour 20` |
|-|-|-|-|-|
| Cap (watchdog) | 1.0 GB | 1.0 GB | 1.0 GB | 2.0 GB |
| Sustained fps (30 offered) | 30.0 for 30 s, then about 14 (App Nap, fixed after this run) | **30.0** | 14.6 (12.8-17.4) | 30.0 live; lower in the frozen and sheet steps, by design |
| Analysed / delivered / dropped | 8876 / 17941 / 9065 | **17905 / 17906 / 1** | 8707 / 17907 / 9200 | 14411 / 18015 / 3607 |
| First analysed frame | about 1.8 s | under 0.1 s | (slow start: 81 of 140 dropped) | under 0.1 s |
| encoder p50/p95/p99 ms | 8.7 / 10.8 / 12.2 | 8.1 / 9.2 / 10.6 | 8.0 / 10.9 / 13.4 | 8.1 / 8.9 / 9.5 |
| top-k | 3.4 / 6.3 / 7.5 | 3.0 / 5.1 / 6.3 | 3.4 / 7.1 / 9.1 | 3.2 / 4.4 / 5.2 |
| preprocess | 1.4 / 2.9 / 4.8 | 1.3 / 2.0 / 2.2 | 1.4 / 3.4 / 5.0 | 1.4 / 2.0 / 2.4 |
| decode | 0.3 / 0.5 / 2.1 | 0.3 / 0.5 / 1.2 | 0.3 / 0.6 / 2.3 | 0.3 / 0.5 / 0.6 |
| rail | 0.6 / 1.1 / 3.2 | 0.6 / 1.0 / 1.2 | 0.6 / 1.6 / 3.4 | 0.7 / 1.0 / 1.1 |
| whole frame | 15.2 / 19.1 / 22.7 | **13.6 / 17.3 / 18.5** | 14.7 / 21.1 / 24.8 (worst p99 163) | 13.5 / 16.4 / 17.3 |
| phys_footprint steady / peak | 246 / 265 MB | 247 / 258 MB | 249 / 255 MB | 255-280 / 281 MB |
| Killed by the cap | no | no | no | no |
| Memory warnings | 4 sent, none received (bug, fixed) | 4: 19 crops each | 4: 19 crops each | 4: 66 / 36 / 65 / 42 crops |
| App CPU median / p95 | 18 / 36 % | 33 / 46 % | 18 / 34 % | 33 / 47 % |
| Thermal (`pmset -g therm`) | no warning | no warning | no warning | no warning |

**Notes on the table**
- **Run 4** made 30 tour steps: 3 each of coarse, mid, fine, inspect, ablate (frozen), go live, back and resume, and 2 each of browser, detail and close.
- **Efficiency-core run (run 3):** the stage times hardly change, so the loss is scheduling in Darwin's background band. A foreground iPhone app is never put in that band, so read it as a stress bound.
- **Cold run 1 after the first 30 s:** its rate is App Nap, not the app. Its stage times are valid.
- **No second cold run:** the cache sits in the app's sandbox container, which macOS app-data protection blocks from the shell.

## Fixes found by the run

| Found | Fix | Commit |
|-|-|-|
| Replay sets `wantsCamera`, so the scene becoming active started the real camera beside the replay; on a Mac without camera access that raises the permission prompt | `resume()` does nothing while a replay feeds the app. Found by reading the code before the first launch, so no prompt ever appeared | 209af7a |
| The Mac app never got a memory warning: macOS delivers `com.apple.system.lowmemory` only when root posts it | Listen to the kernel's memory-pressure source (warning, critical) on macOS, plus an app-owned QA notify name; test `MemoryWarningsTests` | 9ba89cc |
| App Nap throttled the hidden app's replay timer after about 30 s, halving fps | Replay holds a `ProcessInfo` activity (`.userInitiated`, `.latencyCritical`); a camera session keeps the app awake on its own | 498c953 |

## Step 0: iOS-on-Mac path dropped

- Reverted everything that only served it: the host-test target, `QAArgumentTests` and the environment-variable launch arguments.
- Kept `-livescopeTour` (a80f75f).
- Deleted the iOS-on-Mac build products and the "Designed for iPad" wrapper LaunchServices records (6 paths). No iOS app process was launched again.

## Commits

| Commit | Subject |
|-|-|
| a80f75f | feat(app): walk every screen on the live feed for performance runs (-livescopeTour) |
| c134bde | fix(app): sign the Mac release last and zip it without AppleDouble files |
| 209af7a | fix(app): keep the camera off when the replayed feed becomes active |
| 9ba89cc | fix(app): release caches under memory pressure on macOS |
| 498c953 | fix(app): keep App Nap from throttling the replayed feed |
| 470cb3f | test(app): add a device-like perf runner for the native Mac app |
| f911c84 | docs(research): add the device-like run of the native Mac app |
| (this) | docs(plans): report the release fix and the device-like run |

## Tests

| Command | Result |
|-|-|
| `scripts/verify-mac-zip.sh <old asset>` | FAIL as expected (AppleDouble entries) |
| `scripts/package-mac.sh` (includes `verify-mac-zip.sh`) | PASS |
| `scripts/verify-mac-zip.sh <downloaded new asset>` | PASS (output above) |
| `cd app/Packages/LiveScopeKit && swift test` | pass: 135 tests / 32 suites + 40 / 18 (new `MemoryWarningsTests`, red before the fix) |
| `xcodebuild build -scheme LiveScope -destination 'generic/platform=iOS Simulator'` | build succeeded (the shared `MemoryWarnings` change) |
| `scripts/perf-mac.sh` × 4 | all launches clean on the first try; numbers above |

The iOS snapshot suite on the simulator was not re-run. The change touches no view, and the iOS branch of `MemoryWarnings` is unchanged apart from sharing the notify loop.

## Cleanup

- **Deleted:**
  - `app/build/mac-release` and `app/build/mac-perf`;
  - this worktree's DerivedData `LiveScope-ewmbphuz…`, from the release archive;
  - the iOS simulator build products;
  - `/tmp/livescope-rel`, `/tmp/livescope-macperf` and `/tmp/livescope-tools`.
- **LaunchServices:** unregistered every LiveScope record this work created, 11 paths including the 6 old iOS-on-Mac wrappers. The only LiveScope record left is the main checkout's release archive.
- **Processes:** none left (no LiveScopeMac, `log stream`, runner or `xcodebuild`).
- **Left in place:**
  - `~/Library/Containers/me.byeolki.livescope.mac`, created by the first launch. It holds the compiled Neural Engine cache and the "intro seen" setting.
  - macOS app-data protection blocks it from the shell. One `ls` and one `find` into it returned "Operation not permitted". If that showed an "access data from other apps" prompt on the owner's screen, it can be denied.
  - Remove it in Finder if wanted.

## Needs manual check

- The Gatekeeper first-launch flow on a downloaded copy (Settings > Open Anyway, and the `xattr -d` alternative), on the owner's screen.
- Everything in the iPhone estimate column of `docs/research/perf-proxy.md`, on the iPhone 16 Pro.

## Open questions

1. A second cold-cache run (efficiency cores, cold) needs the container's cache removed by hand. Recommended: skip it, since run 1 already gives the cold start (about 1.8 s to the first analysed frame).
2. README "Run on a Mac": use the proposed text above (the conductor edits README).
