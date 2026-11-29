// Every number the film shows on its own cards is read here from numbers.json (copied from
// ml/results/numbers.json by tools/sync-inputs.sh); only rounding happens in code.

import numbers from "./numbers.json";

/** ADR-048: layer 11 is the read point the app ships. */
const READ_POINT = numbers.layers["4addb00fe6ff"];

const percent = (share: number, digits = 1): string => `${(share * 100).toFixed(digits)}%`;

export type Figure = { value: string; label: string; source: string };

const causal = READ_POINT.sc9_attribution_rule;
const sae = READ_POINT.sc4;
const mac = READ_POINT.mac_latency_ms;

export const FIGURES = {
  causalShare: {
    value: percent(causal.value.share_feature_beats_control),
    label: `of ${causal.value.images} images: removing the feature beats a matched control`,
    source: causal.source,
  },
  medianDrop: {
    value: `${causal.value.median_drop_feature.toFixed(3)} vs ${causal.value.median_drop_control.toFixed(3)}`,
    label: "median drop in the top class: feature vs control",
    source: causal.source,
  },
  explainedVariance: {
    value: sae.value.ev_coco_heldout[2].toFixed(3),
    label: "explained variance at Fine, COCO held-out",
    source: sae.source,
  },
  trainingCost: {
    value: `$${numbers.project.gpu_rental_total_cost_usd.value.toFixed(2)}`,
    label: `the whole GPU rental; both SAEs trained in ${Math.round(sae.value.train_seconds_both_layers / 60)} min`,
    source: `${sae.source}; ${numbers.project.gpu_rental_total_cost_usd.source}`,
  },
  macLatency: {
    value: `${mac.value.encoder_plus_topk_p50.toFixed(1)} ms`,
    label: "encoder + top-k p50 on a Mac (M4 Pro), not the phone",
    source: mac.source,
  },
  labelsShown: {
    value: READ_POINT.labelling.value.shown_in_catalog.toLocaleString("en-US"),
    label: `labelled features shown, confidence >= ${READ_POINT.labelling.value.catalog_threshold}`,
    source: READ_POINT.labelling.source,
  },
} satisfies Record<string, Figure>;
