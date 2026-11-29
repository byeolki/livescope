import React from "react";
import { useCurrentFrame } from "remotion";
import { INK, INK_SOFT, SYSTEM, ramp, sec } from "../look";
import { Caption, Stage } from "../parts";

export const TITLE_FRAMES = sec(4);

/** The wordmark after the cold open. */
export const Title: React.FC = () => {
  const frame = useCurrentFrame();
  const mark = ramp(frame, 0, 18, "land");
  return (
    <Stage>
      <div style={{ position: "absolute", left: 0, width: 1920, top: 370, textAlign: "center", fontFamily: SYSTEM, fontSize: 190, fontWeight: 700, letterSpacing: "-0.035em", color: INK, opacity: mark, transform: `translateY(${(1 - mark) * 30}px)` }}>
        LiveScope
      </div>
      <Caption frame={frame} at={12} until={TITLE_FRAMES + 30} x={960} y={630} size={48} align="center" weight={500} color={INK_SOFT}>
        The features a vision model uses, patch by patch.
      </Caption>
    </Stage>
  );
};
