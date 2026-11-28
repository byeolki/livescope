# 06 Causal demo

Part of the LiveScope design (index: [livescope-design.md](livescope-design.md)). Runtime steps are in [05-app-runtime.md](05-app-runtime.md) section 8; offline evaluation in [03-ml-pipeline.md](03-ml-pipeline.md) section 9.

## 1. The claim the demo makes

"This feature is not just correlated with what you see; the model actually uses it. Remove it and the model's own answer about the image changes, while removing a comparable feature does not."

## 2. Mechanism

1. The encoder returns the residual stream at layer 10 for all 261 tokens and the SAE activations `z` for every patch and feature.
2. The SAE explains each patch token as `x_p = sum_f z_pf * d_f + mu + b_dec / c + error_p`, where `d_f = W_dec[f] / c` is feature f's decoder direction in raw residual space (`decoder.f16`), `mu` and `c` are the input normalisation and `b_dec` the trained decoder bias. (From `x_n = c * (x - mu)` and `xhat_n = z @ W_dec + b_dec`.)
3. Ablating feature f means subtracting exactly its contribution, leaving everything else, including the constant terms and the SAE's reconstruction error, untouched: `x'_p = x_p - z_pf * d_f` for every patch p. The constants cancel out of the edit. The app reads f's full activation column, so every patch where f is active is edited, not only those where f made the per-patch top-k (ADR-024). CLS and register tokens are not edited.
4. The edited residual runs through the rest of the real network: blocks 11 and 12 (attention and MLP, so the edit can spread between patches and into CLS), the final norm and DINOv2's official ImageNet linear head.
5. The readout is the classifier's probability distribution over 1,000 ImageNet classes, original versus ablated versus control. Opened from the inspector, it is computed once on the frozen frame; in live mode, for every displayed frame (the batch-3 tail took 1.7 ms on the M4 Pro ANE in spike A).

Keeping the reconstruction error is what makes this an intervention on one feature rather than a comparison between "the model" and "the SAE's approximation of the model". Without the edit, the tail reproduces the unmodified network's output exactly (up to fp16 error, checked in parity tests).

## 3. The control

The third row removes something comparable at the same time (ADR-025):
- Matched feature: an active, non-dense feature whose total activation mass and number of active patches are both within 0.5x-2x of f's, nearest on mass. Matching on mass matches the size of the edit (every decoder row has the same length `1 / c`); matching on active patches matches its spread, since a concentrated and a diffuse edit of equal mass behave differently after two attention blocks.
- Fallback: when no feature qualifies (common when f is the strongest feature in view), a random direction of the same length applied with f's own per-patch coefficients. This keeps size and spread identical and removes only the meaning. The row is never empty.

## 4. Why it is credible

- Real downstream computation: the readout comes from two real transformer blocks and a head trained by Meta, not from a probe we fitted to our own features.
- Matched control on screen, matched on size and spread, with a fallback that is always available.
- The SAE preserves what the readout measures: classifier top-1 agreement with SAE-reconstructed patch tokens (SC13) is published next to the causal numbers.
- Offline numbers in the writeup (SC9, SC9b): effect sizes with their distribution (median probability drop for f and for the control, top-1 flip rates, control-available rate) on 500 held-out images, plus related-versus-unrelated features and the 30 curated demo features.
- Exactness: the edit is one axpy per patch with a stored direction and the full activation column; the writeup shows the formula of section 2 and the tail's no-edit parity.
- Honest limits stated in the About text and the writeup: the readout is an ImageNet classifier, so it only reflects features relevant to its 1,000 classes and is confident mostly on object-centred views; some features have no visible effect, and that is shown, not hidden.

## 5. Demo choreography (what the video shows)

1. Object-centred close-ups where the original top-1 probability is >= 0.6 (scenes chosen in w3-ml from the owner's photos and the causal eval), e.g. a keyboard, a mug, a plush toy.
2. Freeze on the object, tap a patch, choose the top feature (e.g. "keyboard keys") and press Ablate: S5 opens on the frozen frame, so the numbers are stable and reproducible.
3. "Model sees: computer keyboard 0.82"; "Without keyboard keys: computer keyboard 0.21, space bar 0.30"; "Without a comparable feature: computer keyboard 0.80" (illustrative numbers).
4. Optionally "Go live" to show it holds on the moving camera.

Exact objects and numbers come from the takes, after the causal evals (SC9 in w1-ml, SC9b in w2-ml) and w3-ml's demo-candidates sheet pick scenes where the effect is strong and the label is right; the video never shows a number that the app cannot reproduce on the same frame.

## 6. Rejected alternatives

- Ablating in a separate probe or a CLIP text similarity readout: the readout would be our own construction, which weakens the "the model uses it" claim (ADR-007).
- Zeroing patches (occlusion): measures where information is, not which feature carries it.
- Steering (adding a feature): more spectacular but needs a scale choice that is easy to tune into a misleading demo; out of scope.
- Re-running the whole backbone with an edit at layer 10 on device: identical maths but twice the encoder cost; splitting the network at the read point makes the edit cost only the two tail blocks.
- Ablating from the top-k slots only: cheaper but inexact wherever a feature is active outside its group's slots (replaced 2026-11-28, ADR-024).
- Control matched on mass only, with an empty row when nothing qualifies: matched size but not spread, and failed exactly when f was the strongest feature (replaced 2026-11-28, ADR-025).
