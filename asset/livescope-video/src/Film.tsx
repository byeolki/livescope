import React from "react";
import { Series } from "remotion";
import { Shot, type ShotSpec } from "./Shot";
import { useMonoFont } from "./parts";
import { Credits } from "./scenes/Credits";
import { NUMBERS_FRAMES, Numbers } from "./scenes/Numbers";
import { OUTRO_FRAMES, Outro } from "./scenes/Outro";
import { BROWSER, CAUSAL, COLD_OPEN, EXPLAIN, INSPECTOR, LEVELS } from "./scenes/shots";
import { TITLE_FRAMES, Title } from "./scenes/Title";
import { sec } from "./look";

export const CREDITS_FRAMES = sec(12);

const shotLength = (spec: ShotSpec): number => Math.max(...spec.layers.map((l) => l.until));

/** The film's order (08 section 1): cold open, title, how it works, levels, inspector and zoom, causal, numbers, browser, outro, credits. */
export const SCENES: readonly { id: string; frames: number; render: () => React.ReactNode }[] = [
  { id: "ColdOpen", frames: shotLength(COLD_OPEN), render: () => <Shot spec={COLD_OPEN} /> },
  { id: "Title", frames: TITLE_FRAMES, render: () => <Title /> },
  { id: "Explain", frames: shotLength(EXPLAIN), render: () => <Shot spec={EXPLAIN} /> },
  { id: "Levels", frames: shotLength(LEVELS), render: () => <Shot spec={LEVELS} /> },
  { id: "Inspector", frames: shotLength(INSPECTOR), render: () => <Shot spec={INSPECTOR} /> },
  { id: "Causal", frames: shotLength(CAUSAL), render: () => <Shot spec={CAUSAL} /> },
  { id: "Numbers", frames: NUMBERS_FRAMES, render: () => <Numbers /> },
  { id: "Browser", frames: shotLength(BROWSER), render: () => <Shot spec={BROWSER} /> },
  { id: "Outro", frames: OUTRO_FRAMES, render: () => <Outro /> },
  { id: "Credits", frames: CREDITS_FRAMES, render: () => <Credits /> },
];

export const FILM_FRAMES = SCENES.reduce((sum, s) => sum + s.frames, 0);

export const Film: React.FC = () => {
  useMonoFont();
  return (
    <Series>
      {SCENES.map((scene) => (
        <Series.Sequence key={scene.id} durationInFrames={scene.frames}>
          {scene.render()}
        </Series.Sequence>
      ))}
    </Series>
  );
};

/** One scene alone, for stills. */
export const SceneOnly: React.FC<{ id: string }> = ({ id }) => {
  useMonoFont();
  const scene = SCENES.find((s) => s.id === id);
  if (!scene) throw new Error(`[livescope-video] unknown scene ${id}`);
  return <>{scene.render()}</>;
};
