import React from "react";
import { useCurrentFrame } from "remotion";
import { FIGURES, type Figure } from "../data/numbers";
import { INK, INK_SOFT, MONO, SYSTEM, ramp, sec } from "../look";
import { Stage } from "../parts";

export const NUMBERS_FRAMES = sec(7);
const SHOWN: readonly Figure[] = [FIGURES.causalShare, FIGURES.explainedVariance, FIGURES.labelsShown, FIGURES.trainingCost];
const STAGGER = 8;

/** The numbers card: four measured numbers, each with a plain label, read from numbers.json. */
export const Numbers: React.FC = () => {
  const frame = useCurrentFrame();
  return (
    <Stage>
      <div style={{ position: "absolute", left: 170, top: 230, display: "grid", gridTemplateColumns: "800px 800px", rowGap: 110, columnGap: 40 }}>
        {SHOWN.map((figure, i) => {
          const here = ramp(frame, i * STAGGER, i * STAGGER + 16, "land");
          return (
            <div key={figure.label} style={{ opacity: here, transform: `translateY(${(1 - here) * 22}px)` }}>
              <div style={{ fontFamily: MONO, fontSize: 124, fontWeight: 600, letterSpacing: "-0.04em", color: INK, lineHeight: 1 }}>{figure.value}</div>
              <div style={{ fontFamily: SYSTEM, fontSize: 30, fontWeight: 500, color: INK_SOFT, marginTop: 22, width: 720, lineHeight: 1.3 }}>{figure.label}</div>
            </div>
          );
        })}
      </div>
      <div style={{ position: "absolute", left: 170, bottom: 70, fontFamily: SYSTEM, fontSize: 22, color: INK_SOFT, opacity: ramp(frame, 30, 46) }}>
        Offline measurements at the layer-11 read point. iPhone latency and fps are not measured yet.
      </div>
    </Stage>
  );
};
