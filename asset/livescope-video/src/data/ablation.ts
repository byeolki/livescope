// The cold open's numbers, read from the app's own readout export for the ablation take
// (/tmp/livescope-qa/video/3AblationFrozen.json, copied by tools/sync-inputs.sh); code only formats.

import take from "./ablation-take.json";

const WATCHED_CLASS = "boxer";
const row = take.classes.indexOf(WATCHED_CLASS);
if (row < 0) throw new Error(`[livescope-video] ${WATCHED_CLASS} missing from the ablation take`);

const two = (p: number): string => p.toFixed(2);

export const ABLATION = {
  feature: take.feature.label,
  watchedClass: WATCHED_CLASS,
  withoutFeature: `${two(take.rows.original[row])} → ${two(take.rows.without_feature[row])}`,
  withoutControl: `${two(take.rows.original[row])} → ${two(take.rows.without_control[row])}`,
} as const;
