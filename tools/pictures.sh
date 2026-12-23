#!/bin/bash
# Redraw the pictures in docs/, except the easter eggs, from the app's own views, off screen. Needs Pillow and numpy for the animations: pip3 install Pillow numpy
#   tools/pictures.sh            all of them
#   RENDER=path tools/pictures.sh    with a render tool that is already built
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/detroit-ring-pictures.XXXX"); trap 'rm -rf "$work"' EXIT
if [ -z "${RENDER:-}" ]; then
  RENDER="$work/render"; cp tools/render.swift "$work/main.swift"
  swiftc -O ${SWIFT_FLAGS:-} $(ls src/*.swift | grep -v '/main.swift$') tools/demo.swift "$work/main.swift" -o "$RENDER"
fi
"$RENDER" stills en "$work/en"
"$RENDER" stills zh "$work/zh"
for r in working lights waiting done error idle; do "$RENDER" $r en "$work/ring-$r"; done
"$RENDER" demo en "$work/demo"
"$RENDER" demo zh "$work/demo.zh"

python3 - "$work" <<'PY'
import glob, sys
from PIL import Image
work = sys.argv[1]
for r in ("working", "lights", "waiting", "done", "error", "idle"):
    frames = [Image.open(f).convert("RGBA") for f in sorted(glob.glob(f"{work}/ring-{r}/f*.png"))]
    before, frames = frames[:8], frames[8:]
    for k, f in enumerate(before):                       # what comes before the start is faded into the end, so that it closes
        frames[k - 8] = Image.blend(frames[k - 8], f, (k + 1) / 9)
    frames[0].save(f"docs/ring-{r}.webp", save_all=True, append_images=frames[1:], duration=50, loop=0, quality=82, method=4)
for lang, suffix in (("en", ""), ("zh", ".zh")):
    for n in ("names", "cards"):
        Image.open(f"{work}/{lang}/{n}.png").save(f"docs/{n}{suffix}.webp", quality=92, method=6)
Image.open(f"{work}/en/social.png").convert("RGB").save("docs/social.png")
PY
for film in demo demo.zh; do python3 tools/film.py "$work/$film" "docs/$film.webp" 40 22; done
ls -la docs/*.webp docs/social.png | awk '{print $5, $9}'
