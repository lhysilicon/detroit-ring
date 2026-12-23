#!/bin/bash
# Redraw the pictures in docs/, except the easter eggs, from the app's own views, off screen. Needs Pillow for the animations: pip3 install Pillow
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

class Reel(Image.Image):
    """A film whose frames stay on disk until their turn: all at once they would take gigabytes."""
    def __init__(self, files, mode, lead):
        super().__init__()
        # the frames before the start are faded into the end, so that it closes
        self.files, self.before, self.n_frames = files[lead:], files[:lead], len(files) - lead
        self._mode, self._size = mode, Image.open(files[0]).size
        self.seek(0)
    def seek(self, i):
        frame = Image.open(self.files[i]).convert(self.mode)
        k = i - (self.n_frames - len(self.before))
        if k >= 0:
            frame = Image.blend(frame, Image.open(self.before[k]).convert(self.mode), (k + 1) / (len(self.before) + 1))
        self.im = frame.im

def movie(name, ms, quality, lead=8):
    files = sorted(glob.glob(f"{work}/{name}/f*.png"))
    Reel(files, "RGBA" if name.startswith("ring") else "RGB", lead).save(f"docs/{name}.webp", save_all=True, duration=ms, loop=0, quality=quality, method=4)

for r in ("working", "lights", "waiting", "done", "error", "idle"):
    movie(f"ring-{r}", 50, 82)
movie("demo", 50, 76)
movie("demo.zh", 50, 76)
for lang, suffix in (("en", ""), ("zh", ".zh")):
    for n in ("names", "cards"):
        Image.open(f"{work}/{lang}/{n}.png").save(f"docs/{n}{suffix}.webp", quality=92, method=6)
Image.open(f"{work}/en/social.png").convert("RGB").save("docs/social.png")
PY
ls -la docs/*.webp docs/social.png | awk '{print $5, $9}'
