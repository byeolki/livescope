# LiveScope perf proxy report (app)

- Request: owner, via the conductor, 2026-11-30: "limit RAM in the simulator and test performance in a similar environment" (no iPhone yet).
- Branch: `work/app` (rebased on `origin/main` a130993), local commits only, not pushed.
- Status: **done.** All three measurements ran. Two memory defects found during them are fixed. Every suite is green, with no reference changes. Full method and numbers: [docs/research/perf-proxy.md](../research/perf-proxy.md).

## Summary

| Quantity | A/C: simulator, CPU only (Release) | B: Mac M4 Pro, Neural Engine (release) | iPhone 16 Pro (**estimate, not measured on device**) |
|-|-|-|-|
| Sustained analysis rate | 12 fps of 30 | 30.0 fps of 30 (1 drop in 3601); saturates at 190 fps | 30 fps |
| Encoder p50 / p95 / p99 | 74-76 / ~78 / ~85 ms | 4.0 / 7.9 / 8.4 ms | 5-8 ms p50, ~15 ms p99 |
| Whole frame p50 / p95 / p99 | 81 / 85 / ~90 ms | 5.8 / 11.7 / 14.4 ms | 8-12 ms p50, under 25 ms p99 |
| S5 tail, batch 3 | — | 1.2 / 1.5 / 1.6 ms | 2-4 ms |
| First load, fresh process | — | 2.0-2.6 s; 70 ms reload in-process | 2-6 s on first launch only |
| Peak phys_footprint | 105 MB (all screens), 67 MB (live) | — | 150-350 MB |
| 1.0 GB / 2.0 GB cap (watchdog) | never reached | — | well inside |
| Memory warnings | ~100 crops released each time; the app kept working | — | same path |
| `leaks` at 190 s | 3 leaks, 96 bytes, all system `IOSurfaceSharedEventListener` | — | — |
| App CPU | ~100 % live, ~93 % in the soak | — | low (Neural Engine) |
| Thermal | — | nominal throughout (118 / 118 samples) | check on device |

## Method

**A. Memory soak.** `app/scripts/perf-soak.sh` on a throwaway iPhone 16 Pro simulator, Release build.
- The app runs with `-livescopeDemo -livescopeReplay 30`.
- `MemorySoakTests` (XCUITest) cycles levels → S2 → S5 frozen → S5 live → S3 scroll → S4 for 200 s.
- The host samples `footprint` and `ps` every 2 s.
- A watchdog kills the app with SIGKILL above the cap; the simulator has no jetsam. Runs at 2.0 GB and 1.0 GB.
- Memory warnings via `notifyutil -p com.apple.system.lowmemory` at 60 s and 120 s, and `leaks` at 190 s with retries.

**B. Mac pipeline benchmark.** `PipelineBenchmarkTests`: opt-in, no window, `swift test -c release`.
- The app's own engine and stabiliser on the real models, at 30 fps for 120 s, then the S5 tail at batch 3.
- Variants: `contract` (cold: the test helper's e5rt cache cleared), `.all`, `contract` warm, and saturation at 240 fps.

**C. Simulator CPU only.** `perf-soak.sh … live 120`: the Release app alone on the replayed feed, with `PERF` log lines every 5 s and host CPU sampling.

**New QA hooks in the app** (launch arguments only; nothing changes in normal use):
- `-livescopeReplay <fps>` replays the sample photos as a camera feed through the camera's newest-only loop.
- In that mode the app logs one `PERF` line every 5 s: fps, delivered and dropped frames, and p50/p95/p99 for each stage.

## Fixes

| Found | Fix | Commit |
|-|-|-|
| Two `LiveViewModel`s alive: SwiftUI rebuilt `RootView`, and a second, never-started instance kept a Metal renderer and observers (the first memory warning reached two handlers) | The App owns one view model and passes it to `RootView`; `start()` runs once; regression test that a dropped view model is freed | 214fab3, 0b56f65 |
| Crop cache unbounded: scrolling S3 kept every decoded crop | LRU of 400 crops (about 10 MB) and `purge()` on UIKit memory warnings and the system low-memory notification; tests | 412545c, 0b56f65 |
| (no fix needed) Debug-build decode 9 ms and rail 3.8 ms | Not a bottleneck: 0.1 and 0.2 ms in release, which is what ships; the benchmark runs in release | — |

No pipeline bottleneck: in release the CPU stages total about 1.6 ms p50 on the Mac, and the encoder dominates.

## Commits

| Commit | Subject |
|-|-|
| 214fab3 | fix(app): own one view model per process |
| 412545c | fix(app): bound the crop cache and release it on memory warnings |
| 0b56f65 | feat(app): replay the sample photos as a live feed with a perf log (-livescopeReplay) |
| 8accec1 | test(app): add an opt-in Mac pipeline benchmark on the Neural Engine |
| d5f13c7 | test(app): add the simulator memory soak and its capped-footprint watchdog script |
| d007aa9 | test(app): retry leaks when it lands mid-allocation in the perf soak |
| a9ff27c | docs(research): measure memory and speed without an iPhone and estimate the iPhone 16 Pro |
| (this) | docs(plans): report the perf proxy |

## Tests

| Command | Result |
|-|-|
| `cd app/Packages/LiveScopeKit && swift test` | pass: 135 tests / 32 suites + 39 / 17 snapshot and UI tests |
| `xcodebuild test -scheme LiveScopeKit -destination 'platform=iOS Simulator,id=76755624-…'` | pass, same counts; no reference changed |
| `LiveScopeUITests/EndToEndTests` on the Release build (throwaway simulator) | 13 / 13 steps pass |
| `LiveScopeUITests/MemorySoakTests` (3 runs) | pass, 5 cycles each |
| `PipelineBenchmarkTests` (4 runs, release) | pass; numbers above |

New tests:
- `PerfWindowTests`: percentiles and the summary line.
- `CatalogImagesTests`: LRU eviction, purge and re-decode.
- `ViewModelLifetimeTests`: a dropped view model is freed.

## Needs manual check

On the owner's iPhone 16 Pro, everything in the estimate column:
- fps, model p50/p95 and thermal state over about 10 minutes of live use (Debug HUD);
- the first-launch load time;
- phys_footprint in Xcode's memory gauge while scrolling S3 and in live S5.

## Open questions

None. The 2.0 GB and 1.0 GB caps are the conductor's. Apple does not publish the iPhone 16 Pro foreground limit, and the app peaks at about 100 MB of its own memory either way.
