import React from "react";
import { useCurrentFrame } from "remotion";
import { MODEL_CREDITS, OPEN_IMAGES_NO_WARRANTY, PHOTO_CHANGES, PHOTO_LICENCE, SAMPLE_PHOTOS } from "../data/credits";
import { INK, INK_SOFT, MONO, SYSTEM, ramp } from "../look";
import { Stage } from "../parts";

const Row: React.FC<{ left: string; right: string; leftWidth: number; mono?: boolean }> = ({ left, right, leftWidth, mono }) => (
  <div style={{ display: "flex", gap: 28, fontSize: 25, lineHeight: 1.5 }}>
    <div style={{ width: leftWidth, color: INK, fontWeight: 500 }}>{left}</div>
    <div style={{ color: INK_SOFT, fontFamily: mono ? MONO : SYSTEM, fontSize: mono ? 22 : 25 }}>{right}</div>
  </div>
);

/** The last card: photo credits for the four sample photos and credits for the models and data. */
export const Credits: React.FC = () => {
  const frame = useCurrentFrame();
  const shown = ramp(frame, 0, 14, "land");
  return (
    <Stage>
      <div style={{ position: "absolute", left: 160, top: 120, fontFamily: SYSTEM, opacity: shown, transform: `translateY(${(1 - shown) * 12}px)` }}>
        <div style={{ fontSize: 40, fontWeight: 600, color: INK, marginBottom: 18 }}>Sample photos · Open Images V7 · {PHOTO_LICENCE}</div>
        <div style={{ fontSize: 25, color: INK_SOFT, marginBottom: 10 }}>{PHOTO_CHANGES}</div>
        {SAMPLE_PHOTOS.map((p) => (
          <Row key={p.imageId} left={`${p.subject} — ${p.author}`} right={p.originalUrl} leftWidth={560} mono />
        ))}
        <div style={{ fontSize: 22, color: INK_SOFT, marginTop: 14, width: 1600, lineHeight: 1.4 }}>
          Example crops in the app are Open Images photos too ({PHOTO_LICENCE}, cropped and resized); every author is listed in the app&apos;s About screen and the README. {OPEN_IMAGES_NO_WARRANTY}
        </div>
        <div style={{ fontSize: 40, fontWeight: 600, color: INK, marginTop: 56, marginBottom: 18 }}>Models and data</div>
        {MODEL_CREDITS.map((c) => (
          <Row key={c.name} left={c.name} right={c.terms} leftWidth={860} />
        ))}
        <div style={{ fontSize: 22, color: INK_SOFT, marginTop: 40 }}>App screens recorded in the iOS Simulator. All LiveScope code written during Arbiter Hacks V1, from 2026-11-28.</div>
      </div>
    </Stage>
  );
};
