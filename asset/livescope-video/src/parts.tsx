import React from "react";
import { AbsoluteFill, Img, OffthreadVideo, continueRender, delayRender, staticFile } from "remotion";
import { INK, INK_SOFT, MONO, SYSTEM, W, ramp } from "./look";

/** Native size of the simulator capture (iPhone 16 Pro, 3x). */
export const SCREEN = { w: 1206, h: 2622, radius: 165 } as const;

let monoRequested = false;
/** SF Mono is not reachable by name from headless Chrome, so it is loaded from a local copy (not committed). */
export const useMonoFont = (): void => {
  if (monoRequested || typeof document === "undefined") return;
  monoRequested = true;
  const handle = delayRender("load SF Mono");
  const face = new FontFace("LS Mono", `url(${staticFile("fonts/SFNSMono.ttf")})`);
  face
    .load()
    .then((loaded) => {
      document.fonts.add(loaded);
      continueRender(handle);
    })
    .catch((error: unknown) => {
      throw new Error(`[livescope-video] SF Mono failed to load from public/fonts: ${String(error)}`);
    });
};

/** Flat white stage, top to bottom, no glow (film-style rule 1). */
export const Stage: React.FC<{ children: React.ReactNode }> = ({ children }) => (
  <AbsoluteFill style={{ overflow: "hidden", background: "linear-gradient(180deg, #ffffff 0%, #fbfbfc 55%, #f5f5f7 100%)" }}>{children}</AbsoluteFill>
);

export type ScreenSource = { image: string } | { video: string; from?: number; rate?: number };

/**
 * The real app capture at its native pixels, placed at the world's origin. `px` is the camera's
 * film pixels per world pixel, so the shadows stay the same size on film; the close one softens
 * as the screen fills the frame (film-style rule 5).
 */
export const Screen: React.FC<{ source: ScreenSource; px: number; x?: number; y?: number; opacity?: number }> = ({ source, px, x = 0, y = 0, opacity = 1 }) => {
  const fill = Math.min(1, (SCREEN.h * px) / 1500);
  const close = 0.22 * (1 - 0.6 * fill);
  const shadow = `0 ${3 / px}px ${8 / px}px rgba(0,0,0,${close.toFixed(3)}), 0 ${30 / px}px ${90 / px}px rgba(0,0,0,0.16)`;
  return (
    <div style={{ position: "absolute", left: x, top: y, width: SCREEN.w, height: SCREEN.h, borderRadius: SCREEN.radius, overflow: "hidden", boxShadow: shadow, background: "#0b0b0c", opacity }}>
      {"image" in source ? (
        <Img src={staticFile(source.image)} style={{ width: "100%", height: "100%", display: "block" }} />
      ) : (
        <OffthreadVideo
          src={staticFile(source.video)}
          trimBefore={source.from ?? 0}
          playbackRate={source.rate ?? 1}
          muted
          style={{ width: "100%", height: "100%", display: "block" }}
        />
      )}
    </div>
  );
};

const CAPTION_IN = 16;
const CAPTION_OUT = 9;
export type CaptionProps = {
  frame: number;
  at: number;
  until: number;
  x: number;
  y: number;
  size?: number;
  align?: "left" | "center" | "right";
  color?: string;
  weight?: number;
  mono?: boolean;
  children: React.ReactNode;
};
/** One line that rises a little and stays (film-style rule 16); `y` is the top of its line box. */
export const Caption: React.FC<CaptionProps> = ({ frame, at, until, x, y, size = 150, align = "left", color = INK, weight = 600, mono = false, children }) => {
  if (frame < at || frame >= until + CAPTION_OUT) return null;
  const here = ramp(frame, at, at + CAPTION_IN, "land");
  const gone = ramp(frame, until, until + CAPTION_OUT, "even");
  const left = align === "left" ? x : align === "center" ? x - W : x - 2 * W;
  return (
    <div
      style={{
        position: "absolute",
        top: 0,
        left: 0,
        width: align === "left" ? undefined : 2 * W,
        textAlign: align,
        fontFamily: mono ? MONO : SYSTEM,
        fontWeight: weight,
        fontSize: size,
        lineHeight: 1.12,
        letterSpacing: mono ? "-0.01em" : size > 60 ? "-0.025em" : "-0.01em",
        color,
        whiteSpace: "nowrap",
        opacity: here * (1 - gone),
        transformOrigin: "0 0",
        transform: `translate(${left.toFixed(3)}px, ${(y + (1 - here) * size * 0.16).toFixed(3)}px) rotate(0.003deg)`,
      }}
    >
      {children}
    </div>
  );
};

/** A small, quiet line for provenance ("recorded in the iOS Simulator"). */
export const Note: React.FC<{ frame: number; at: number; until: number; x: number; y: number; align?: "left" | "right"; children: React.ReactNode }> = ({ frame, at, until, x, y, align = "left", children }) => (
  <Caption frame={frame} at={at} until={until} x={x} y={y} size={26} weight={500} color={INK_SOFT} align={align}>
    {children}
  </Caption>
);
