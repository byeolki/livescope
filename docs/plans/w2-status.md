# Week 2 status (early start)

- Date: 2026-11-29 (conductor). Base: `main` 07161b5. Worker branches are local, not pushed, not merged (merge needs the owner's approval).

## Rental R1+R2 (one session, ADR-044)
- Instance 63039299 (South Korea RTX 5090, $0.656/h), 00:27-03:30 KST, destroyed; `vastai show instances` empty (checked by the conductor).
- Spend $2.126 of the $7.00 cap; credit $8.285 -> $6.159. Watchdog: no destroy events; stopped and removed afterwards.
- Report: `docs/plans/livescope-r1.report.md` on `work/ml`.

| Gate | Layer 10 (`0740cd2788a8`) | Layer 11 (`4addb00fe6ff`) |
|-|-|-|
| SC3 parity | pass (cos 0.9999, top-10 0.987, tail 24/24) | pass (0.9999, 0.985, 24/24) |
| SC4 EV_8192 / dead / time | 0.820 / 0% / 32 min (both) | 0.835 / 0% / 32 min (both) |
| SC9 | fail (0.520, margin ~0.0003) | fail (0.518, margin ~0.0011) |
| SC12 Map change / Fine-only | pass (0.71 / 0.18) | pass (0.65 / 0.18) |
| SC13 (target 0.85) | 0.766 | 0.816 |
| Shown labels at 0.75 | 971 | 1,244 |

Follow-ups done on the Mac: contract 2 (slots 26/15/7, ADR-046) applied to every set without changing encoder or tail weights; parity and bundle checks pass; top-k latency unchanged.

## livescope-ml (`work/ml`)
| Task | Status | Commits |
|-|-|-|
| w2-ml T1-T3, T6 (listing, grids, labeller and scorer, labelled bundle) | done in the rental | c4ebcea, f06fe19, 82f84df, 26cc9d5, f7fb7a8 |
| Contract 2 migration | done | ca57111, 486643c, 5febb42 |
| Sample grids with attribution | done | 4f68caf, 5fca0ef |
| w2-ml T4 (R2 run) | done (combined with R1) | report 2a8602e |
| w2-ml T5, T7 (labelled review, score, threshold) | waiting for the owner's review CSV | - |
| SC9b | waiting for the SC9 rule decision | - |

Suite: 114 passed, 2 skipped (owner fixtures).

## livescope-app (`work/app`)
| Task | Status | Commits |
|-|-|-|
| w2-app T1-T3 (catalog, stabiliser, rail + Map) | done | 13a6936, bc87204, 6ffd72e |
| Contract 2 + real layer-11 set integrated | done; iOS 98 MB, Mac 95 MB debug apps | 6ba9d3c, 1854889 |
| T4-T5 (inspector, level control) | done | 53a37f5 |
| T6-T7 (browser, detail, remaining S1 states, HUD counters) | done | cab41c4, c964bc0 |
| T8 Mac unsigned zip | archive built (ad-hoc signed, arm64, 80 MB zip, not launched); second-Mac check is the owner's | 33af140 |
| w2-app report | done | 83f5867 |
| T9 device check | owner (12/11) | - |

Suites: 109 kit + 19 snapshot tests pass on macOS and the iOS Simulator.

## Waiting for the owner
1. SC9 measurement rule (09 section 5, question 5) and the layer confirmation (question 6; layer 11 favoured).
2. 12/2: device install and SC1, photos with expected classes; signing xcconfig.
3. 12/5: unlabelled review sheets for both layers (SC5); 12/10: labelled review CSV (SC6, SC6b).
4. Second-Mac launch check of the unsigned zip.
5. Approval to merge the current `work/ml` and `work/app` into `main`.

## Update 2026-11-29 (after the owner's decisions)
- Merged the then-current `work/ml` and `work/app` into main (2e52ccb); on the merged tree ml 114 passed / 2 skipped, app 109 + 19 passed.
- ADR-047 (SC9 by class attribution), ADR-048 (layer 11), ADR-049 (residual slot overflow accepted) on main.
- SC9 re-run on the Mac (500 re-downloaded Open Images images, no rental): layer 11 share 0.986, median margin 0.143 (drop 0.155 vs control 0.001); layer 10 0.972 / 0.093. Pass. Report `docs/plans/livescope-sc9.report.md` on `work/ml`.
- Slot overflow at 26/15/7 (Open Images): layer 11 G0 0.6%, G1 10.1%, G2 6.7%; accepted for now (ADR-049).
- Signing: team <owner team id> is a free (Personal) team; signed iOS device build and team-signed Mac build succeed without installing or launching; provisioning expires 7 days after each install (current profile 12/6), so the owner re-runs `app/scripts/install-device.sh` at each device check.
- w3-app T1 (ablation, control, CausalEngine), T2 (S5), T3 (S0, S6), T5 (accessibility, size, contact sheets) done: SC10 allowlist empty, SC11 Release 94.2 MB; 129 + 29 tests pass. T1 readout matches the Core ML reference within 0.02 once the same input file is used.
- Not merged yet: `work/ml` up to b859996, `work/app` up to 012c34f (needs the owner's approval).
- Still the owner's: 12/2 device install (one command) and photos with expected classes; 12/5 SC5 review; 12/10 labelled review; second-Mac zip check; w3-app T4 tuning data and the 12/17 reinstall.

## Submission (2026-11-30)
- Submitted: https://devpost.com/software/livescope (Arbiter Hacks V1, General track; editable until 2026-12-21 14:00 KST).
- Public repo https://github.com/byeolki/livescope (main 6d2b5d7 at submission), release v1.0.0 with the model set and the Mac zip, video https://youtu.be/xaV33zHHZf8 (unlisted, 2:08).
- Details: `docs/plans/livescope-w4-ship.report.md` section 5.
- Remaining (owner): real-device check; optional real-device video to replace v1 before the deadline.

