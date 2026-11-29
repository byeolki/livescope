#!/bin/sh
# Static app states held longer than the take shows them: exact frames of the 30 fps footage copies.
set -eu
cd "$(dirname "$0")/../public"
mkdir -p stills
grab() { ffmpeg -v error -y -i "footage/$1.mp4" -ss "$2" -frames:v 1 "stills/$3.png"; }
grab 3AblationFrozen 14.0 ablation-frozen
grab 6Settings 11.0 settings-about
grab 2Inspector 16.6 inspector-fine
grab 5BrowserDetailFind 21.0 browser-find
