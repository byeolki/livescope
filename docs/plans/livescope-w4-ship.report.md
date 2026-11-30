# Report: livescope-w4-ship (preparation only)

- Date: 2026-11-29. Author: conductor.
- Status: **submitted** (2026-11-30 KST). Every publishing step ran after the owner's explicit yes; see section 5.

## 1. GitHub Release draft

Tag `v1.0.0-rc1` on the merged `main` commit (filled in when the owner says go).

**Title:** LiveScope v1.0.0-rc1: a live microscope for what a vision model sees

**Notes:**
> LiveScope runs DINOv2 ViT-S/14 with a Matryoshka BatchTopK sparse autoencoder (8,192 features, trained by us) live on an iPhone camera, with coarse-to-fine zoom and an on-device causal check. This release holds the model set for layer 11 (`4addb00fe6ff`, contract 2) and an unsigned Mac build.
>
> - `livescope-layer11-4addb00fe6ff.zip`: Core ML encoder, top-k and tail models, `sae.safetensors`, `config.json`, metrics, and the labelled feature catalog (Open Images CC BY 2.0 crops with per-image attribution in `FeatureCatalog/attributions.json`). Unpack to `artifacts/4addb00fe6ff/`.
> - `LiveScope-mac-4addb00fe6ff.zip`: Mac app (Apple silicon, macOS 14+), ad-hoc signed, not notarised, with the four Open Images sample photos credited in About. Right-click `LiveScopeMac.app` > Open, or `xattr -dr com.apple.quarantine LiveScopeMac.app`.
>
> Results and sources: `ml/results/results.md`. Licences and attribution: README. Google makes no representations or warranties regarding the license status of each Open Images image.

**Assets** (built from the gitignored main-checkout `artifacts/` and `app/build/`; sizes re-measured when packaged):

| Asset | Contents | Approx. size |
|-|-|-|
| `livescope-layer11-4addb00fe6ff.zip` | `LiveScopeEncoder/TopK/Tail.mlpackage`, `sae.safetensors`, `config.json`, `metrics*.json`, `causal.json`, `zoom.json`, `parity.json`, `FeatureCatalog/` | ~160 MB unpacked |
| `LiveScope-mac-4addb00fe6ff.zip` | ad-hoc/team-signed `LiveScope.app` (sandbox, camera, no network) | ~80 MB |

Not in the release: training data, activations, `ml/runs/`, owner photos. The release Mac zip must be rebuilt for release either without the 4 Open Images QA sample photos, or with them plus their attribution shown in About (checklist item 9).

## 2. Public-repo checklist (run before flipping visibility)

1. **Secrets scan of full history** (done 2026-11-29 on main, pattern scan; `gitleaks` is not installed): no private keys, API tokens (OpenAI, GitHub, AWS, Hugging Face, Slack) or vast.ai key material found in any commit. Re-run after the final merge.
2. **Personal data in history:** commit author e-mail (git metadata, as on any public repo); the Apple team id appears in 4 places in plan/status docs; one report names a local SSH key file (`~/.ssh/...`). The current files are redacted in the final merge; the strings remain in older commits. Owner decision: accept, or squash/rewrite history before going public (rewriting is irreversible for anyone who cloned).
3. **No keys or local config tracked:** `app/Config/Signing.local.xcconfig` is gitignored (only the `.example` is tracked); no `.env`, no `vast_api_key`.
4. **No owner photos** in git (`ml/.cache/owner-photos/` is gitignored and empty); no camera captures.
5. **Large artifacts not tracked:** no `.mlpackage`, `.safetensors`, `.npy`, `.parquet`; `artifacts/`, `ml/runs/`, `app/Artifacts/`, `app/build/` are gitignored. `.git` is ~35 MB.
6. **Licences in place:** `LICENSE` (MIT), README credits (DINOv2 Apache-2.0, COCO terms, Open Images CC BY 2.0 with per-image attribution and Google's no-warranty sentence, Qwen3-VL Apache-2.0), `docs/gallery/ATTRIBUTION.md`, `docs/plans/livescope-w2-ml.shots/ATTRIBUTION.md`.
7. **Open Images imagery in the repo:** `docs/gallery/` (13 derived JPEGs of 4 CC BY 2.0 photos) and 3 sample VLM grids, each with attribution files. The app QA's 4 sample photos are not committed. Owner decision: keep the gallery (recommended; CC BY 2.0 allows it with attribution) or replace it with the owner's own photos.
8. **Build-start statement** in README: all code written during the hackathon from the first commit on 2026-11-28.
9. **Sample photos in the Mac zip:** the current local zip was built for QA. Default: rebuild the release zip after `app/scripts/fetch-sample-photos.sh` (copies the 4 photos and their `attributions.json` into the gitignored `app/Artifacts/SamplePhotos/`); About then lists each photo's author, links, CC BY 2.0 and the modification note (implemented and tested in the QA batch).

## 3. Devpost form text

- **Title:** LiveScope
- **Tagline (<= 60 chars):** A live microscope for what a vision model sees
- **What it does / How we built it / Challenges / Accomplishments / What we learned / What's next:** from `docs/writeup.md` (same headings).
- **Built with:** swift, swiftui, metal, core-ml, avfoundation, python, pytorch, coremltools, vllm, dinov2, qwen3-vl, sparse-autoencoders, vast-ai
- **Links:** GitHub repository (after it is public); demo video on YouTube or Vimeo (owner uploads `/tmp/livescope-video/livescope-v1.mp4`); GitHub Release.
- **Track:** General.

## 4. Steps waiting for the owner's yes (in order)

1. Approve the final merge and push of the QA batch (conductor runs it).
2. Decide checklist items 2 and 7.
3. Upload the video v1 (`/tmp/livescope-video/livescope-v1.mp4`, 2:07.6, 55 MB, captions only, iOS Simulator footage labelled as such) to YouTube or Vimeo (owner's account) and paste the link into the README and Devpost.
4. Create the GitHub Release with the two assets (conductor can run `gh release create` after the yes).
5. Make the repository public.
6. Submit on Devpost with the text above.

## 5. Execution record (T6 acceptance)

All steps below ran with the owner's explicit approval on 2026-11-30 KST.

| Step | Result |
|-|-|
| Final merge and secrets scan | QA batch merged into `main`; full-history scan (167 commits): 0 secret-pattern hits, 0 key/certificate/profile/signing files, no blob over 5 MB. Owner kept the history as is (checklist item 2) and the Open Images gallery (item 7). |
| Release Mac zip | Rebuilt with `app/scripts/package-mac.sh`, which now runs `fetch-sample-photos.sh`; the 4 Open Images sample photos and their credits are in the app and shown in About (item 9). |
| GitHub Release | https://github.com/byeolki/livescope/releases/tag/v1.0.0 (tag v1.0.0 = 6d2b5d7): `livescope-layer11-4addb00fe6ff.zip` (97.4 MB), `LiveScope-mac-4addb00fe6ff.zip` (75.9 MB). |
| Demo video | https://youtu.be/xaV33zHHZf8 (YouTube, unlisted, 2:08, uploaded by the owner's Aside session); linked in the README and `docs/writeup.md`. |
| Repository public | https://github.com/byeolki/livescope, PUBLIC; anonymous checks: repo page 200, release page 200, Mac zip downloadable. Licence MIT. |
| Devpost submission | https://devpost.com/software/livescope, submitted to Arbiter Hacks V1 on 2026-11-30 KST by the owner: General track noted at the top of the story, the video link, the repo link, 13 built-with tags, 6 gallery images with captions. Editable until 2026-12-21 14:00 KST. |

Remaining owner items before the deadline:
1. Real-device check on the iPhone 16 Pro (latency, fps, rail stability, haptics, VoiceOver); results go into README, writeup and Devpost.
2. Optional real-device video to replace v1 (the conductor re-renders from the Remotion project with the new takes).
