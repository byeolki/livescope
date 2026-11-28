# 06 Causal demo

Part of the LiveScope design (index: [livescope-design.md](livescope-design.md)). Runtime steps are in [05-app-runtime.md](05-app-runtime.md) section 8; offline evaluation in [03-ml-pipeline.md](03-ml-pipeline.md) section 9.

## 1. The claim the demo makes

"This feature is not just correlated with what you see; the model actually uses it. Remove it and the model's own answer about the image changes, while removing a comparable random feature does not."

## 2. Mechanism

1. The encoder returns the residual stream at layer 10 for all 261 tokens and the SAE activations (per-patch top-k slots after `LiveScopeTopK`).
2. The SAE explains each patch token as `x_p = sum_f z_pf * d_f + mu + error_p`, where `d_f` is feature f's decoder direction in raw residual space (`decoder.f16`).
3. Ablating feature f means subtracting exactly its contribution, leaving everything else, including the SAE's reconstruction error, untouched: `x'_p = x_p - z_pf * d_f` for every patch p. CLS and register tokens are not edited.
4. The edited residual runs through the rest of the real network: blocks 11 and 12 (attention and MLP, so the edit can spread between patches and into CLS), the final norm and DINOv2's official ImageNet linear head.
5. The readout is the classifier's probability distribution over 1,000 ImageNet classes, original versus ablated, computed live on the phone for every displayed frame (the batch-3 tail took 1.7 ms on the M4 Pro ANE in spike A).

Keeping the reconstruction error is what makes this an intervention on one feature rather than a comparison between "the model" and "the SAE's approximation of the model". Without the edit, the tail reproduces the unmodified network's output exactly (up to fp16 error, checked in parity tests).

## 3. Why it is credible

- Real downstream computation: the readout comes from two real transformer blocks and a head trained by Meta, not from a probe we fitted to our own features.
- Matched control on screen: the third row ablates a random active feature with similar total activation mass at the same time, so viewers see that "removing something" alone does not explain the change.
- Offline numbers in the writeup: on 500 held-out images, how often ablating the top feature hurts the predicted class more than the matched control (SC9), with medians and examples.
- Exactness: the edit is one axpy per patch with a stored direction; the writeup shows the formula and the tail's no-edit parity.
- Honest limits stated in the UI's About text and the writeup: the readout is an ImageNet classifier, so it only reflects features relevant to its 1,000 classes; some features have no visible effect, and that is shown, not hidden.

## 4. Demo choreography (what the video shows)

1. Point at a dog toy, a coffee mug or a keyboard (scenes picked in w3 where the classifier is confident and the top feature has a clear label).
2. Open the top feature (e.g. "keyboard keys") and press Ablate.
3. "Model sees: computer keyboard 0.82"; "Without keyboard keys: computer keyboard 0.21, space bar 0.30"; "Without a random feature: computer keyboard 0.80".
4. Hold to compare: heatmap of the removed contribution on the keys.

Exact objects and numbers are filled in after w2-ml's offline causal eval picks scenes where the effect is strong and the label is right; the video never shows a cherry-picked number that the app cannot reproduce live.

## 5. Rejected alternatives

- Ablating in a separate probe or a CLIP text similarity readout: the readout would be our own construction, which weakens the "the model uses it" claim (ADR-007).
- Zeroing patches (occlusion): measures where information is, not which feature carries it.
- Steering (adding a feature): more spectacular but needs a scale choice that is easy to tune into a misleading demo; it is on the cut list anyway.
- Re-running the whole backbone with an edit at layer 10 on device: identical maths but twice the encoder cost; splitting the network at the read point makes the edit cost only the two tail blocks.
