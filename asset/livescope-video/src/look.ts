import { Easing, interpolate } from "remotion";

export const FPS = 30;
export const W = 1920;
export const H = 1080;

export const INK = "#1d1d1f";
export const INK_SOFT = "#6e6e73";
/** ADR-050's one warm accent; the film uses it only where the app does, plus the numbers card's index ticks. */
export const AMBER = "#f5b74a";
export const SYSTEM = '-apple-system, "SF Pro Display", "Helvetica Neue", sans-serif';
export const MONO = '"LS Mono", "SF Mono", ui-monospace, Menlo, monospace';

const clamp = { extrapolateLeft: "clamp", extrapolateRight: "clamp" } as const;
export const EASE = {
  /** A camera that starts and stops like a heavy head (film-style rule 14). */
  move: Easing.bezier(0.45, 0, 0.15, 1),
  /** Leaves at once and settles long. */
  land: Easing.bezier(0.16, 1, 0.3, 1),
  even: Easing.bezier(0.37, 0, 0.63, 1),
} as const;
export type Ease = keyof typeof EASE;

export const ramp = (frame: number, from: number, to: number, ease: Ease = "even"): number =>
  EASE[ease](interpolate(frame, [from, to], [0, 1], clamp));
export const mix = (a: number, b: number, p: number): number => a + (b - a) * p;
export const sec = (s: number): number => Math.round(s * FPS);
