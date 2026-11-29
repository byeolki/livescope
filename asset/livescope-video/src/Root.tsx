import React from "react";
import { Composition } from "remotion";
import { FPS, H, W } from "./look";
import { Probe } from "./scenes/Probe";

export const Root: React.FC = () => (
  <>
    <Composition id="Probe" component={Probe} durationInFrames={90} fps={FPS} width={W} height={H} />
  </>
);
