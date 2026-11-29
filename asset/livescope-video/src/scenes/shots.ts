// Every app scene as data: which capture plays when, where the camera looks, which captions show.
// Frames are local to the scene at 30 fps; footage times are seconds in the 30 fps copies of the
// simulator recordings (events measured from their frame timestamps, see the report).

import type { CamKey } from "../camera";
import { ABLATION } from "../data/ablation";
import { sec } from "../look";
import type { Line, ShotSpec } from "../Shot";

/** Every app scene says where its pixels come from, in the corner away from the phone. */
const simulator = (until: number, side: "left" | "right"): Line[] => [
  side === "left"
    ? { at: 0, until, x: 48, y: 1024, children: "Recorded in the iOS Simulator" }
    : { at: 0, until, x: 1872, y: 1024, align: "right", children: "Recorded in the iOS Simulator" },
];

const clip = (name: string, fromSeconds: number) => ({ video: `footage/${name}.mp4`, from: sec(fromSeconds) });
const still = (name: string) => ({ image: `stills/${name}.png` });

/** The whole phone screen, 1009 px tall, on the right or the left third of the frame. */
const FULL = { px: 0.385, x: 603, y: 1311, fy: 540 } as const;
const fullRight = (f: number): CamKey => ({ f, ...FULL, fx: 1390 });
const fullLeft = (f: number): CamKey => ({ f, ...FULL, fx: 530 });
/** A part of the screen read up close: screen point (x, y) at film point (fx, 540). */
const near = (f: number, y: number, px: number, fx: number, x = 603): CamKey => ({ f, x, y, px, fx, fy: 540 });

const BIG = 150;
const MID = 104;
const LEFT = 120;
const RIGHT = 1800;

/** Cold open: "dog nose" (#4432, Fine) removed on the frozen dog frame; the control row barely moves. */
export const COLD_OPEN: ShotSpec = {
  notes: simulator(600, "left"),
  // In the take S5 opens at 19.4 s; it stays frozen until 25.5 s.
  layers: [
    { source: clip("3AblationFrozen", 18.0), from: 0, until: 222 },
    { source: still("ablation-frozen"), from: 222, until: 600 },
  ],
  camera: [fullRight(0), fullRight(110), near(170, 1990, 0.72, 1420), near(320, 1990, 0.72, 1420), near(370, 2110, 0.72, 1420), near(530, 2110, 0.72, 1420), fullRight(600)],
  lines: [
    { at: 10, until: 150, x: LEFT, y: 360, size: 130, children: "Remove one\nfeature." },
    { at: 175, until: 330, x: LEFT, y: 300, size: MID, children: `Without\n"${ABLATION.feature}",\n${ABLATION.watchedClass} drops:` },
    { at: 190, until: 330, x: LEFT, y: 670, size: 84, mono: true, weight: 500, children: ABLATION.withoutFeature },
    { at: 375, until: 525, x: LEFT, y: 300, size: MID, children: `Without a\ncomparable\nfeature:` },
    { at: 390, until: 525, x: LEFT, y: 670, size: 84, mono: true, weight: 500, children: ABLATION.withoutControl },
  ],
};

/** How it works: the app's own About diagram, pushed in. */
export const EXPLAIN: ShotSpec = {
  notes: simulator(390, "right"),
  layers: [
    { source: clip("6Settings", 8.0), from: 0, until: 140 },
    { source: still("settings-about"), from: 140, until: 360 },
  ],
  camera: [fullLeft(0), fullLeft(45), near(110, 2010, 0.8, 640), near(360, 2010, 0.8, 640)],
  lines: [
    { at: 12, until: 100, x: RIGHT, y: 380, size: BIG, align: "right", children: "How it\nworks." },
    { at: 120, until: 345, x: RIGHT, y: 250, size: 92, align: "right", children: "DINOv2 reads\nevery patch.\nOur sparse\nautoencoder\nfinds the\nfeatures in it." },
  ],
};

/** The Map at three levels on the dog, then the other sample photos. */
export const LEVELS: ShotSpec = {
  notes: simulator(654, "left"),
  layers: [
    { source: clip("1SampleModeLevels", 10.4), from: 0, until: 450 },
    { source: clip("1SampleModeLevels", 25.4), from: 450, until: 654 },
  ],
  camera: [fullRight(0), near(60, 1150, 0.56, 1350), near(654, 1150, 0.56, 1350)],
  lines: [
    { at: 0, until: 26, x: LEFT, y: 420, size: BIG, children: "Every patch." },
    // Level changes in the take: Coarse 11.39 s, Mid 13.79 s, Fine 16.14 s (clip starts at 10.4 s).
    { at: 30, until: 98, x: LEFT, y: 420, size: 200, children: "Coarse." },
    { at: 102, until: 168, x: LEFT, y: 420, size: 200, children: "Mid." },
    { at: 172, until: 236, x: LEFT, y: 420, size: 200, children: "Fine." },
    // Then Mid 18.55 s, Coarse 20.93 s, Fine 23.32 s.
    { at: 245, until: 440, x: LEFT, y: 400, size: 130, children: "Switch levels\nany time." },
    { at: 462, until: 640, x: LEFT, y: 400, size: 130, children: "Any photo,\nany patch." },
  ],
};

/** Tap a patch: the inspector, then the same patch at Mid and Fine. */
export const INSPECTOR: ShotSpec = {
  notes: simulator(390, "right"),
  layers: [
    { source: clip("2Inspector", 8.2), from: 0, until: 264 },
    { source: still("inspector-fine"), from: 264, until: 390 },
  ],
  camera: [fullLeft(0), fullLeft(76), near(126, 1960, 0.7, 640), near(390, 1960, 0.7, 640)],
  lines: [
    { at: 4, until: 70, x: RIGHT, y: 400, size: BIG, align: "right", children: "Tap a patch." },
    { at: 84, until: 150, x: RIGHT, y: 400, size: MID, align: "right", children: "See what\nfires there." },
    { at: 162, until: 378, x: RIGHT, y: 380, size: MID, align: "right", children: "Same patch,\nCoarse\nto Fine." },
  ],
};

/** The causal view in full on the same take: find "dog nose", open its patch, ablate it at Fine, read the control. */
export const CAUSAL: ShotSpec = {
  notes: simulator(474, "left"),
  // In the take: Spotlight 10.21 s, inspector 13.19 s, Fine group 17.3-18.4 s, S5 19.4 s (clip starts at 9.6 s).
  layers: [{ source: clip("3AblationFrozen", 9.6), from: 0, until: 474 }],
  camera: [
    fullRight(0), fullRight(16), near(60, 760, 0.7, 1390), near(100, 760, 0.7, 1390),
    near(150, 2050, 0.7, 1390), near(270, 2050, 0.7, 1390),
    fullRight(310), near(350, 1990, 0.72, 1420), near(390, 1990, 0.72, 1420), near(420, 2110, 0.72, 1420), near(474, 2110, 0.72, 1420),
  ],
  lines: [
    { at: 20, until: 105, x: LEFT, y: 380, size: MID, children: `Tap "${ABLATION.feature}":\nwhere it fires.` },
    { at: 120, until: 280, x: LEFT, y: 340, size: MID, children: "Open the patch,\nablate it\nat Fine." },
    { at: 300, until: 395, x: LEFT, y: 340, size: MID, children: "One feature,\nsubtracted\nexactly." },
    { at: 405, until: 470, x: LEFT, y: 330, size: MID, children: "Control:\nsame size,\nsame spread." },
  ],
};

/** Feature browser, search, detail with its held-out check, Find in camera. */
export const BROWSER: ShotSpec = {
  notes: simulator(450, "right"),
  layers: [
    { source: clip("5BrowserDetailFind", 8.6), from: 0, until: 372 },
    { source: still("browser-find"), from: 372, until: 450 },
  ],
  // In the take: browser 9.21 s, search 11.08 s, detail 16.9-17.2 s, Find in camera 20.6 s (clip starts at 8.6 s).
  camera: [fullLeft(0), fullLeft(250), near(290, 880, 0.75, 640), near(345, 880, 0.75, 640), fullLeft(385), fullLeft(450)],
  lines: [
    { at: 20, until: 240, x: RIGHT, y: 380, size: MID, align: "right", children: "Browse every\nlabelled\nfeature." },
    { at: 262, until: 350, x: RIGHT, y: 360, size: MID, align: "right", children: "Each label\nchecked on\nheld-out\nexamples." },
    { at: 366, until: 440, x: RIGHT, y: 400, size: MID, align: "right", children: "Find it in\nthe camera." },
  ],
};
