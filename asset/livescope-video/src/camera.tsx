// A flat camera over one world laid out in screen pixels of the phone capture (1206 x 2622).
// The capture is placed once and only transformed, so its text never re-lays out mid-move.

import React from "react";
import { EASE, H, W, mix, type Ease } from "./look";

/** Which world point stands at film point (fx, fy), and how many film pixels one world pixel takes. */
export type Cam = { x: number; y: number; px: number; fx: number; fy: number };
export type CamKey = Cam & { f: number; ease?: Ease };

/** Per frame on top of every key, so a hold never freezes (film-style rule 14). */
const DRIFT = 0.0002;

export const camAt = (keys: readonly CamKey[], frame: number): Cam => {
  const first = keys[0];
  const last = keys[keys.length - 1];
  const grow = Math.exp(DRIFT * (frame - first.f));
  if (frame <= first.f) return first;
  if (frame >= last.f) return { ...last, px: last.px * grow };
  const i = keys.findIndex((k) => k.f > frame);
  const [a, b] = [keys[i - 1], keys[i]];
  const p = EASE[b.ease ?? "move"]((frame - a.f) / (b.f - a.f));
  // Scale moves in log space so a big push feels even.
  const px = a.px * Math.pow(b.px / a.px, p);
  // Panning with the reciprocal of the scale keeps the point of interest fixed through a zoom.
  const q = Math.abs(b.px / a.px - 1) < 0.02 ? p : (1 / a.px - 1 / px) / (1 / a.px - 1 / b.px);
  return { x: mix(a.x, b.x, q), y: mix(a.y, b.y, q), fx: mix(a.fx, b.fx, p), fy: mix(a.fy, b.fy, p), px: px * grow };
};

/** Where a world point lands on film. */
export const onFilm = (cam: Cam, x: number, y: number) => ({ x: cam.fx + (x - cam.x) * cam.px, y: cam.fy + (y - cam.y) * cam.px });

/** The 0.003 degree turn keeps Chrome from snapping baselines to whole pixels during slow moves. */
export const World: React.FC<{ cam: Cam; children: React.ReactNode }> = ({ cam, children }) => (
  <div
    style={{
      position: "absolute",
      left: 0,
      top: 0,
      width: W,
      height: H,
      transformOrigin: "0 0",
      transform: `translate(${cam.fx}px, ${cam.fy}px) rotate(0.003deg) scale(${cam.px}) translate(${-cam.x}px, ${-cam.y}px)`,
    }}
  >
    {children}
  </div>
);
