#!/usr/bin/env node
// Prints each scene's start, length and the film's total from one bundle.
import { bundle } from "@remotion/bundler";
import { getCompositions } from "@remotion/renderer";
import path from "node:path";

const serveUrl = await bundle({ entryPoint: path.resolve("src/index.ts"), onProgress: () => {} });
const comps = await getCompositions(serveUrl);
let start = 0;
const fmt = (f) => `${Math.floor(f / 30 / 60)}:${(f / 30 % 60).toFixed(1).padStart(4, "0")}`;
for (const c of comps.filter((c) => c.id.startsWith("Scene-"))) {
  console.log(`${c.id.padEnd(16)} ${fmt(start)}-${fmt(start + c.durationInFrames)}  ${c.durationInFrames} f`);
  start += c.durationInFrames;
}
const film = comps.find((c) => c.id === "Film");
console.log(`Film total ${film.durationInFrames} f = ${fmt(film.durationInFrames)}`);
