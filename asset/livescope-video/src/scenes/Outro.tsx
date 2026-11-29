import React from "react";
import { useCurrentFrame } from "remotion";
import { INK, INK_SOFT, MONO, SYSTEM, ramp, sec } from "../look";
import { Caption, Stage } from "../parts";

export const REPO = "github.com/byeolki/livescope";
export const OUTRO_FRAMES = sec(7);

/** Wordmark and repository; the Mac shot, if it exists, comes before this in its own scene. */
export const Outro: React.FC = () => {
  const frame = useCurrentFrame();
  const out = OUTRO_FRAMES + 30;
  const mark = ramp(frame, 0, 18, "land");
  return (
    <Stage>
      <div style={{ position: "absolute", left: 0, width: 1920, top: 360, textAlign: "center", fontFamily: SYSTEM, fontSize: 190, fontWeight: 700, letterSpacing: "-0.035em", color: INK, opacity: mark, transform: `translateY(${(1 - mark) * 30}px)` }}>
        LiveScope
      </div>
      <Caption frame={frame} at={14} until={out} x={960} y={620} size={52} align="center" weight={500} color={INK_SOFT}>
        <span style={{ fontFamily: MONO }}>{REPO}</span>
      </Caption>
      <Caption frame={frame} at={26} until={out} x={960} y={700} size={34} align="center" weight={500} color={INK_SOFT}>
        Code, numbers and gallery
      </Caption>
    </Stage>
  );
};
