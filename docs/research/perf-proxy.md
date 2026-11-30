# Performance proxy: memory and speed without an iPhone (2026-11-30)

No iPhone 16 Pro was available, so three complementary measurements stand in for it. Each is labelled with what it can and cannot say. **None of these numbers is a device measurement.** The device estimate at the end is reasoning from them and from published specifications.

Artifacts: the real layer-11 set `4addb00fe6ff` (contract 2). Input: the 4 Open Images sample photos (credited in About), replayed as a 30 fps feed. Host: Apple M4 Pro (12 cores, 24 GB), macOS 27.0.1, Xcode 27.1; simulator runtime iOS 26.5, iPhone 16 Pro device type.

| Measurement | Where | Models run on | What it stands for |
|-|-|-|-|
| A. Memory under a cap | iOS Simulator, Release build | Mac CPU (the simulator has no Neural Engine) | App memory over time, memory warnings, leaks |
| B. Latency and throughput | macOS, release build of the app's Swift pipeline | Neural Engine (`.cpuAndNeuralEngine`, and `.all`) | The closest proxy to the A18 Pro's Neural Engine |
| C. Full app loop, CPU only | iOS Simulator, Release build | Mac CPU only | Worst-case floor; not a device number |
| D. Device-like run of the native app | macOS, the shipping LiveScopeMac app (Release, team-signed), hidden | Neural Engine, as in the app | The whole app (models, rail, Metal frame, memory handling) for 10 min under phone-like constraints |

## Summary

| Quantity | A/C: simulator, CPU only | B: Mac, Neural Engine | iPhone 16 Pro (**estimate, not measured on device**) |
|-|-|-|-|
| Sustained analysis rate | 12 fps of 30 offered | 30.0 fps of 30 (1 frame dropped in 3601); saturates at 190 fps | 30 fps sustained |
| Encoder p50 / p95 / p99 | 74-76 / ~78 / ~85 ms | 4.0 / 7.9 / 8.4 ms | 5-8 ms p50, about 15 ms p99 |
| Whole frame (preprocess to rail) p50 / p95 / p99 | 81 / 85 / ~90 ms | 5.8 / 11.7 / 14.4 ms | pipeline alone 8-12 ms p50; full app with drawing about 15-20 ms p50, under 30 ms p99 (revised after D) |
| S5 tail, batch 3, p50 / p95 / p99 | (live S5 only, see C) | 1.2 / 1.5 / 1.6 ms | 2-4 ms |
| First model load in a fresh process | — | 2.0-2.6 s (same with the cache cleared); 70 ms when reloaded in-process | First launch 2-6 s (covered by "This happens once"); later launches well under 1 s |
| Peak phys_footprint | 105 MB (all screens), 67 MB (live only) | — | 150-350 MB with the camera |
| Under a 1.0 GB / 2.0 GB cap | never reached (peak 103 / 105 MB) | — | well inside either |
| Memory warning | crops released (about 100 per warning), app kept working | — | same code path (UIKit warning) |
| `leaks` after 3+ minutes | 3 leaks, 96 bytes, all system `IOSurfaceSharedEventListener` | — | — |
| App CPU | ~100 % (one core) live, ~93 % in the soak | — | low: models run on the Neural Engine |

## A. Memory under an iPhone-like cap (simulator, Release)

**Method.** Run with `app/scripts/perf-soak.sh <xctestrun> <cap MB> <out> soak 200` on a throwaway simulator; the script deletes the simulator afterwards.
- The app starts with `-livescopeDemo -livescopeReplay 30`: default settings, no HUD, and the sample photos replayed as a 30 fps live feed through the camera's own newest-only loop.
- The XCUITest `MemorySoakTests` drives it for 200 s. Each cycle goes through Coarse, Mid and Fine; taps a patch (S2); runs Ablate frozen and then Go live (S5); opens the browser and scrolls four pages (S3); then opens a detail (S4). That is 5 cycles per run.
- Every 2 s the host samples the app process's `phys_footprint` (`footprint <pid>`) and its CPU (`ps -o %cpu`).
- **Cap enforcement:** the simulator has no jetsam limit, so a watchdog in the script enforces the cap. If the footprint exceeds the cap, it kills the app with SIGKILL and records the time and footprint, as jetsam would on a device. `phys_footprint` is the number jetsam compares on iOS.
- **Caps:** a conservative 2.0 GB run and a strict 1.0 GB run, as requested. Apple does not publish the iPhone 16 Pro foreground limit; both values are deliberately below what an 8 GB iPhone allows.
- **Memory warnings** at 60 s and 120 s: `simctl spawn <udid> notifyutil -p com.apple.system.lowmemory`. The app listens to that notification as well as `UIApplication.didReceiveMemoryWarningNotification`, and logs what it released.
- **Leaks:** `leaks <pid>` at 190 s, while the soak is still running. It is retried when it suspends the app mid-allocation; the first two runs hit that enumeration error.

**Results**

| Run | Peak | Mean 30-90 s | Mean, last 60 s | Killed by the cap | App CPU (mean) |
|-|-|-|-|-|-|
| Soak, cap 2.0 GB | 105 MB | 90 MB | 100 MB | no | 93 % |
| Soak, cap 1.0 GB | 103 MB | 89 MB | 99 MB | no | 92 % |
| Soak, cap 2.0 GB (leaks run) | 103 MB | 90 MB | 99 MB | no | 94 % |
| Live loop only, 120 s | 67 MB | 65 MB | 65 MB | no | 102 % |

- **The footprint rises about 10 MB and then levels off** once the browser has been scrolled. That is the crop cache, now bounded at 400 crops, about 10 MB. Live-only runs stay flat at 65 MB.
- **Memory warnings:** each one released 101-112 decoded crops, and the app kept running. The UI test continued through all screens and passed in every run.
- **Leaks:** "3 leaks for 96 total leaked bytes", all `IOSurfaceSharedEventListener` objects created inside Apple's IOSurface/Metal frameworks. None are in LiveScope code.
- **What phys_footprint leaves out here:** the simulator's Core ML runs on the Mac CPU, and the model weights are memory-mapped clean pages, which phys_footprint does not count. On a device the Neural Engine programs live in the system's ANE service. In both cases, app-owned dirty memory is what counts toward jetsam.

**Found and fixed during A**
1. **Two view models.** SwiftUI built `RootView` more than once, and each build made a `LiveViewModel`. A second one stayed alive with its own Metal renderer and observers: the first memory warning reached two handlers, one of them never started. The App now owns the single view model (`214fab3`), and `start()` runs once.
2. **Unbounded crop cache.** Scrolling S3 decoded and kept every crop it showed, out of thousands of features. The cache now keeps the 400 most recent and purges on memory warnings (`412545c`).

## B. Latency and throughput on the Neural Engine (Mac)

**Method.** `PipelineBenchmarkTests` (opt-in, no window) runs the app's own Swift path on the real models:
- `ReplaySource` at 30 fps.
- `FeatureEngine` with `ModelFrameAnalyser`: preprocess, encoder, top-k, decode.
- `RailPresenter.update`: column reads from `z`, the stabiliser, then the rail items.
- Then the S5 tail at batch 3 (original, without the feature, without its matched control), 100 times.
- Release configuration (`swift test -c release`). A debug build is 20-90x slower in decode and rail; its first numbers (decode 9 ms, rail 3.8 ms) were a build artefact, not a bottleneck.
- Units:
  - `contract` uses ADR-019: encoder and tail on `.cpuAndNeuralEngine`, top-k `.cpuOnly`.
  - `.all` lets the encoder and tail use the GPU too. Top-k stays CPU-only because ADR-019 forbids the GPU for it.
- **Cold:** the test helper's own e5rt (compiled-model) cache was deleted before the first run. **Warm:** a later run without clearing it.
- Thermal state was sampled every second.

```
LIVESCOPE_PIPELINE_BENCH=1 LIVESCOPE_BENCH_UNITS=contract LIVESCOPE_BENCH_SECONDS=120 \
  swift test -c release -Xswiftc -enable-testing --filter PipelineBenchmarkTests
```

**Results, 120 s at 30 fps, ms p50 / p95 / p99**

| Stage | contract (ANE) | .all |
|-|-|-|
| preprocess (crop + scale, vImage) | 0.3 / 1.0 / 1.7 | 0.3 / 0.7 / 1.2 |
| encoder | 4.0 / 7.9 / 8.4 | 3.8 / 6.7 / 7.4 |
| top-k (CPU) | 1.0 / 2.3 / 3.7 | 1.0 / 1.9 / 3.0 |
| decode | 0.1 / 0.2 / 0.2 | 0.1 / 0.1 / 0.2 |
| rail (column reads + stabiliser + rail items) | 0.2 / 0.5 / 0.6 | 0.2 / 0.4 / 0.6 |
| whole frame | 5.8 / 11.7 / 14.4 | 5.4 / 9.0 / 12.0 |
| S5 tail, batch 3 | 1.2 / 1.5 / 1.6 | 1.3 / 1.6 / 1.8 |
| sustained | 30.0 fps; 3600 of 3601 frames analysed, 1 dropped | same |
| thermal state | nominal for all 118 samples | nominal |

- **Saturation:** at 240 fps offered for 30 s, the pipeline analysed **190 fps**: frame 5.1 / 5.9 / 7.2 ms, encoder 3.6 / 3.9 / 4.5 ms. That is 6.3x headroom over the 30 fps camera.
- **Load:**
  - Compiling the packages took 49 ms (encoder), 18 ms (top-k) and 20 ms (tail).
  - The first load in a fresh process took 2.0-2.6 s, with no difference between a cleared and a warm e5rt cache: each run compiles to a new temporary path, and the Neural Engine plan is built per model path.
  - A reload in the same process took 70 ms. In the app the compiled models sit at a fixed bundle path, so the plan is built on the first launch and reused afterwards.
- `.all` is about 5-20 % faster at p95 on the Mac. The contract keeps `.cpuAndNeuralEngine` for the reasons in ADR-019. On the phone the GPU is busy drawing the frame, and top-k must not run there.

## C. Full app loop in the simulator, CPU only (worst-case floor)

**Method.** `perf-soak.sh … live 120`: the Release app on the replayed photos at 30 fps for 120 s, with no UI driving it. The app logs one `PERF` line every 5 s; the host samples CPU.

**Results (24 windows of 5 s)**
- **Throughput:** 11.3-12.3 fps analysed of 30 offered (about 60 analysed and 90 dropped per 5 s). The newest-only loop drops the rest, as designed.
- **Per-stage latency, ms p50 / p95 / p99** (typical window):

| Stage | Latency |
|-|-|
| encoder | 74-76 / 77-80 / 78-93 |
| top-k | 4.6 / 5.5-8 / 7-13 |
| preprocess | 0.7-0.8 / 1.2-4.6 / 2-5 |
| decode | 0.1 / 0.2 / 0.2-1 |
| rail | 0.2 / 0.2 / 0.2-0.3 |
| whole frame | 80-83 / 83-88 / 85-120 |

- **App CPU:** about 102 % (one core busy with the encoder on the CPU).
- This is the floor if the Neural Engine were unavailable. It is not what a device does: on the iPhone the encoder runs on the Neural Engine (B).

## D. Device-like run of the native Mac app (2026-12-01)

**A device-like environment, not the device.** The shipping LiveScopeMac app, which shares every line of `LiveScopeKit` with the iPhone app, runs for 10 minutes per condition on the M4 Pro under constraints that stand in for a phone.

**Method.** `app/scripts/perf-mac.sh <app> <cap MB> <out> <normal|efficiency> 600 [arguments]`.
- **Build.** Release, signed with the owner's team. `codesign --verify --deep --strict` must pass before every launch, and a failed launch is never retried. Every launch here was clean on the first try.
- **Launch.** `open -g -j`: hidden, in the background, no window shown, no focus taken. The app runs `-livescopeReplay 30` (the four sample photos as a 30 fps camera feed). It never touches the camera (fixed in 209af7a).
- **Memory cap.** macOS has no per-app jetsam limit. A watchdog samples phys_footprint (`footprint`) every 2 s and kills the app above the cap (1.0 GB, or 2.0 GB in run 4).
- **Memory warnings** every 120 s by `notifyutil -p me.byeolki.livescope.qa.memorywarning`. The app handles it like UIKit's warning and macOS's memory-pressure source (9ba89cc). macOS drops `com.apple.system.lowmemory` unless root posts it, so the app never saw a warning before that fix.
- **CPU.** `normal`, or `efficiency` (`taskpolicy -b -p <pid>`): Darwin's background band, which keeps the process on the efficiency cores and throttles its timers and I/O. This is harsher than anything a foreground iPhone app gets.
- **Core ML cache.**
  - Cold: run 1 was the app's first launch ever on this Mac, with an empty sandbox container, so there was no compiled Neural Engine plan (`~/Library/Containers/me.byeolki.livescope.mac/Data/Library/Caches/me.byeolki.livescope.mac/com.apple.e5rt.e5bundlecache`).
  - Warm: runs 2-4 reuse that cache.
  - The container is protected by macOS app-data protection, so a second cold run would need the cache removed by hand (in Finder). It was not cleared from the shell.
- **Logging.** The app's `PERF` lines every 5 s, app CPU every 2 s (`ps`) and `pmset -g therm` every 60 s.
- **Statistics.** Stage values are the median over the 5 s windows of each window's p50 / p95 / p99. "Worst p99" is the highest window p99. The first window, which includes model loading, is left out.

**Results**

| | 1. Cold cache, normal | 2. Warm, normal | 3. Warm, efficiency cores (`taskpolicy -b`) | 4. Warm, normal, `-livescopeTour 20` |
|-|-|-|-|-|
| Cap (watchdog) | 1.0 GB | 1.0 GB | 1.0 GB | 2.0 GB |
| Sustained fps (of 30 offered) | 30.0 for the first 30 s, then about 14 (App Nap, see below) | **30.0** (min window 30.0) | 14.6 median (12.8-17.4) | 30.0 while live; lower in the frozen and sheet steps (where no frames are analysed by design) |
| Frames analysed / delivered / dropped | 8876 / 17941 / 9065 | **17905 / 17906 / 1** | 8707 / 17907 / 9200 | 14411 / 18015 / 3607 (the frozen steps) |
| First analysed frame after launch | about 1.8 s (55 of the first 150 frames dropped) | about 0.03 s (1 dropped) | 81 of 140 dropped in the first 5 s | about 0.03 s |
| preprocess p50 / p95 / p99 ms | 1.4 / 2.9 / 4.8 | 1.3 / 2.0 / 2.2 | 1.4 / 3.4 / 5.0 | 1.4 / 2.0 / 2.4 |
| encoder (Neural Engine) | 8.7 / 10.8 / 12.2 | 8.1 / 9.2 / 10.6 (worst p99 12.5) | 8.0 / 10.9 / 13.4 (worst p99 149) | 8.1 / 8.9 / 9.5 |
| top-k (CPU) | 3.4 / 6.3 / 7.5 | 3.0 / 5.1 / 6.3 | 3.4 / 7.1 / 9.1 | 3.2 / 4.4 / 5.2 |
| decode | 0.3 / 0.5 / 2.1 | 0.3 / 0.5 / 1.2 | 0.3 / 0.6 / 2.3 | 0.3 / 0.5 / 0.6 |
| rail | 0.6 / 1.1 / 3.2 | 0.6 / 1.0 / 1.2 | 0.6 / 1.6 / 3.4 | 0.7 / 1.0 / 1.1 |
| whole frame | 15.2 / 19.1 / 22.7 | **13.6 / 17.3 / 18.5** (worst p99 21.6) | 14.7 / 21.1 / 24.8 (worst p99 163) | 13.5 / 16.4 / 17.3 (worst p99 25.4) |
| phys_footprint: steady / peak | 246 / 265 MB | 247 / 258 MB | 249 / 255 MB | 255-280 / **281 MB** |
| Killed by the cap | no | no | no | no |
| Memory warnings (each released crops; the app kept running) | 4 sent, none received (before 9ba89cc) | 4: 19 crops each | 4: 19 crops each | 4: 66, 36, 65 and 42 crops |
| App CPU, median / p95 | 18 / 36 % | 33 / 46 % | 18 / 34 % | 33 / 47 % |
| Thermal (`pmset -g therm`, every 60 s) | no warning recorded | no warning recorded | no warning recorded | no warning recorded |

**Reading it**
- **Steady state (run 2):** 30 fps for 10 minutes with 1 frame dropped in 17,906. A whole frame takes 13.6 ms p50 and 18.5 ms p99, half of the 33 ms budget.
  - The encoder takes 8 ms here against 4 ms in B, because the app also draws the Metal frame and the UI and the encoder shares the machine with them.
  - That is the closest number in this document to what the phone does in live use.
- **Tour (run 4):** 30 automated screen changes: levels, inspector, S5 frozen and live, browser and detail. The tour adds no latency to the live frames.
  - Memory peaks at 281 MB with the crop cache in use, and each warning released 36-66 crops.
  - Footprint fell to about 90 MB while a frozen step held no live frame (100-120 s).
  - Under the 2.0 GB cap, and under the 1.0 GB cap too, by a factor of 3.6.
- **Cold vs warm:**
  - The first launch built the Neural Engine plan and analysed its first frame about 1.8 s after launch; a warm launch did so within the first frame.
  - The model stages after loading are the same (encoder p50 8.7 vs 8.1 ms).
- **Efficiency cores (run 3):** about 15 fps of 30.
  - The stage times barely move (whole frame 14.7 ms p50), so the loss is scheduling: the background band delays the replay timer and the hand-offs between stages.
  - Its tail is long: a 163 ms worst p99 against 22 ms.
  - A foreground iPhone app is never put in that band, so this is a stress bound, not a phone estimate. The app degrades smoothly: no crash, steady memory, newest-only frames.
- **App Nap (run 1).** A hidden Mac app's timers are throttled after about 30 s, which halved run 1's rate. The camera keeps an app awake; the replay timer did not.
  - Fixed in 498c953: replay now holds a `ProcessInfo` activity. Runs 2-4 ran with the fix.
  - Run 1's model stage times and its first 30 s are still valid.
- **Leaks** were not run in D; A covers them.

## iPhone 16 Pro estimate (**estimate, not measured on device**)

**Inputs**
- **Neural Engine:**
  - A18 Pro: 16 cores, 35 trillion operations per second, as reported in coverage of Apple's announcement ([Tom's Hardware](https://www.tomshardware.com/phones/iphone/apples-a18-processor-powers-the-iphone-16-and-apple-intelligence), [TechCrunch](https://techcrunch.com/?p=2850909)).
  - M4 (the generation in M4 Pro): 38 trillion operations per second ([Apple Newsroom, M4](https://www.apple.com/newsroom/2024/05/apple-introduces-m4-chip/)).
  - Peak compute ratio: about 1.1x in the Mac's favour.
- **Memory bandwidth:**
  - M4 Pro: 273 GB/s ([Apple Newsroom, M4 Pro and M4 Max](https://www.apple.com/newsroom/2024/10/apple-introduces-m4-pro-and-m4-max/)).
  - A18 Pro: 8 GB LPDDR5X-7500. About 60 GB/s by third-party derivation ([LowEndMac](https://lowendmac.com/2026/apple-a18-pro-specs/), [MacRumors](https://www.macrumors.com/2024/09/10/a18-vs-a18-pro)); Apple states only "17 % more than A16".
  - Ratio: about 4.5x in the Mac's favour.
- **Thermals:** a phone has far less sustained thermal headroom than a Mac mini or MacBook Pro chassis. The Mac stayed `nominal` throughout.

**Reasoning**
- **Encoder.** DINOv2 ViT-S/14 at 224 px (261 tokens) up to the split after block 11 is about 5-6 GFLOPs per frame, with a 44 MB encoder package.
  - Streaming the weights once per frame at 60 GB/s costs at least about 0.7 ms.
  - The compute at 35 TOPS is well under a millisecond in theory. Measured on the Mac, it is about 4 ms, so the model does not reach peak (typical for transformers on the ANE).
  - Scaling the Mac's 4.0 ms p50 by the compute ratio (1.1x), and allowing 1.2-1.5x for lower bandwidth and the camera/render traffic that shares it, gives about **5-8 ms p50**. The p99 should be about 15 ms.
- **CPU stages.** Top-k, preprocess, decode and rail together take about 1.6 ms p50 on the Mac. The A18 Pro's performance cores are slightly behind the M4's in single-thread speed, so expect about **2-3 ms**.
- **Whole frame.** The pipeline alone (B) scales to about **8-12 ms p50**. In the full app (D) the encoder shares the chip with Metal drawing and the UI and took 8 ms instead of 4 ms on the M4 Pro, for a 13.6 ms p50 frame; scaled the same way (1.1-1.5x), the full app on the iPhone should take about **15-20 ms p50, under 30 ms p99** (revised 2026-12-01 after D). That is still inside the 33 ms budget of a 30 fps camera: expect 30 fps sustained with about 1.6-2x headroom while the phone is cool.
  - Camera capture and Metal drawing are not in B and add some CPU and GPU load.
  - The app's thermal policy (`ThermalPolicy`) lowers the analysis rate at `serious` or `critical`. Reaching those within minutes is unlikely at this duty cycle (about a quarter of each frame on the ANE).
  - Long demos in a warm room should still be checked on the device.
- **S5 tail.** Batch 3 should take **2-4 ms**, so live S5 keeps up with the camera.
- **First launch.** The Neural Engine plan is built on the first load; expect 2-6 s, which the first-launch loading screen covers ("This happens once"). Later launches should load in well under a second.
- **Memory.** The app's own dirty memory was about 100 MB in the simulator.
  - On a device the camera's capture buffers (IOSurfaces) and Metal drawables add tens of MB, which gives **150-350 MB**.
  - That is far below either test cap (1.0 GB strict, 2.0 GB conservative) and the foreground limit of an 8 GB iPhone.
  - Memory warnings release the crop cache.

**What to check on the device** (owner, 12/2), with the Debug HUD and Instruments:
- fps, model p50/p95 and thermal state over 10 minutes of live use;
- the first-launch load time;
- phys_footprint in Xcode's memory gauge while scrolling S3 and in live S5.
