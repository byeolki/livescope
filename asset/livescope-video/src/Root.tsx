import React from "react";
import { Composition } from "remotion";
import { FILM_FRAMES, Film, SCENES, SceneOnly } from "./Film";
import { FPS, H, W } from "./look";

export const Root: React.FC = () => (
  <>
    <Composition id="Film" component={Film} durationInFrames={FILM_FRAMES} fps={FPS} width={W} height={H} />
    {SCENES.map((scene) => (
      <Composition key={scene.id} id={`Scene-${scene.id}`} component={SceneOnly} defaultProps={{ id: scene.id }} durationInFrames={scene.frames} fps={FPS} width={W} height={H} />
    ))}
  </>
);
