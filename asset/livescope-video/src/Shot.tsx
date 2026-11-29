import React from "react";
import { Sequence, useCurrentFrame } from "remotion";
import { World, camAt, type CamKey } from "./camera";
import { Caption, Note, Screen, Stage, type CaptionProps, type ScreenSource } from "./parts";

export type Line = Omit<CaptionProps, "frame">;
export type Layer = { source: ScreenSource; from: number; until: number; fade?: number };

/** A covered region of the capture in screen pixels, e.g. the Debug HUD's simulator timings. */
export type Cover = { x: number; y: number; w: number; h: number; radius: number; color: string };

export type ShotSpec = {
  layers: readonly Layer[];
  camera: readonly CamKey[];
  lines: readonly Line[];
  notes?: readonly Line[];
  covers?: readonly Cover[];
};

/** One scene: the app capture(s) on the white stage under a flat camera, with its captions. */
export const Shot: React.FC<{ spec: ShotSpec }> = ({ spec }) => {
  const frame = useCurrentFrame();
  const cam = camAt(spec.camera, frame);
  return (
    <Stage>
      <World cam={cam}>
        {spec.layers.map((layer, i) => {
          if (frame < layer.from || frame >= layer.until) return null;
          const fade = layer.fade ?? 0;
          const opacity = fade === 0 ? 1 : Math.min(1, (frame - layer.from) / fade);
          return (
            <Sequenced key={i} from={layer.from}>
              <Screen source={layer.source} px={cam.px} opacity={opacity} />
            </Sequenced>
          );
        })}
        {spec.covers?.map((c, i) => (
          <div key={`cover-${i}`} style={{ position: "absolute", left: c.x, top: c.y, width: c.w, height: c.h, borderRadius: c.radius, background: c.color }} />
        ))}
      </World>
      {spec.lines.map((line, i) => (
        <Caption key={i} frame={frame} {...line} />
      ))}
      {spec.notes?.map((note, i) => (
        <Note key={`note-${i}`} frame={frame} at={note.at} until={note.until} x={note.x} y={note.y} align={note.align === "right" ? "right" : "left"}>
          {note.children}
        </Note>
      ))}
    </Stage>
  );
};

/** Starts a video layer's own clock at its first frame, so `trimBefore` is measured from there. */
const Sequenced: React.FC<{ from: number; children: React.ReactNode }> = ({ from, children }) => (
  <Sequence from={from} layout="none">
    {children}
  </Sequence>
);
