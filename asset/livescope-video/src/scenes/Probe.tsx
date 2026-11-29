import React from "react";
import { useCurrentFrame } from "remotion";
import { World, camAt } from "../camera";
import { Caption, Screen, Stage, useMonoFont } from "../parts";

export const Probe: React.FC = () => {
  useMonoFont();
  const frame = useCurrentFrame();
  const cam = camAt([{ f: 0, x: 603, y: 1311, px: 0.38, fx: 1360, fy: 540 }], frame);
  return (
    <Stage>
      <World cam={cam}>
        <Screen source={{ image: "shots/09-S5-dog-ablate.png" }} px={cam.px} />
      </World>
      <Caption frame={frame} at={0} until={200} x={140} y={380} size={150}>Remove one feature.</Caption>
      <Caption frame={frame} at={0} until={200} x={140} y={560} size={48} mono weight={500}>0.59 → 0.60</Caption>
    </Stage>
  );
};
