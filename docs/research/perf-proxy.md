# Performance proxy: memory and speed without an iPhone (2026-11-30)

No iPhone 16 Pro was available, so three complementary measurements stand in for it. Each is labelled with what it can and cannot say. **None of these numbers is a device measurement.** The device estimate at the end is reasoning from them and from published specifications.

Artifacts: the real layer-11 set `4addb00fe6ff` (contract 2). Input: the 4 Open Images sample photos (credited in About), replayed as a 30 fps feed. Host: Apple M4 Pro (12 cores, 24 GB), macOS 27.0.1, Xcode 27.1; simulator runtime iOS 26.5, iPhone 16 Pro device type.

| Measurement | Where | Models run on | What it stands for |
|-|-|-|-|
| A. Memory under a cap | iOS Simulator, Release build | Mac CPU (the simulator has no Neural Engine) | App memory over time, memory warnings, leaks |
| B. Latency and throughput | macOS, release build of the app's Swift pipeline | Neural Engine (`.cpuAndNeuralEngine`, and `.all`) | The closest proxy to the A18 Pro's Neural Engine |
| C. Full app loop, CPU only | iOS Simulator, Release build | Mac CPU only | Worst-case floor; not a device number |

## Summary

| Quantity | A/C: simulator, CPU only | B: Mac, Neural Engine | iPhone 16 Pro (**estimate, not measured on device**) |
|-|-|-|-|
| Sustained analysis rate | 12 fps of 30 offered | 30.0 fps of 30 (1 frame dropped in 3601); saturates at 190 fps | 30 fps sustained |
| Encoder p50 / p95 / p99 | 74-76 / ~78 / ~85 ms | 4.0 / 7.9 / 8.4 ms | 5-8 ms p50, about 15 ms p99 |
| Whole frame (preprocess to rail) p50 / p95 / p99 | 81 / 85 / ~90 ms | 5.8 / 11.7 / 14.4 ms | 8-12 ms p50, under 25 ms p99 |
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
- **Whole frame.** About **8-12 ms p50** against the 33 ms budget of a 30 fps camera. Expect 30 fps sustained with 3-4x headroom while the phone is cool.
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
