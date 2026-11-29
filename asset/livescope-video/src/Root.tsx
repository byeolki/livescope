import React from "react";
import { Composition } from "remotion";
import { FPS, H, W, sec } from "./look";
import { Credits } from "./scenes/Credits";
import { NUMBERS_FRAMES, Numbers } from "./scenes/Numbers";
import { OUTRO_FRAMES, Outro } from "./scenes/Outro";

export const Root: React.FC = () => (
  <>
    <Composition id="Scene-Numbers" component={Numbers} durationInFrames={NUMBERS_FRAMES} fps={FPS} width={W} height={H} />
    <Composition id="Scene-Outro" component={Outro} durationInFrames={OUTRO_FRAMES} fps={FPS} width={W} height={H} />
    <Composition id="Scene-Credits" component={Credits} durationInFrames={sec(9)} fps={FPS} width={W} height={H} />
  </>
);
