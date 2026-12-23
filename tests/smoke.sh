#!/bin/bash
# Start the built app on this machine's desktop, with sessions of its own making, and look at the screen.
#   tests/smoke.sh build/DetroitRing.app
# It works in a throw-away home folder, so nothing of yours is read or changed.
set -euo pipefail
app=$(cd "$1" && pwd)
ring="$app/Contents/MacOS/DetroitRing"
out=build/smoke
mkdir -p "$out"
home=$(mktemp -d)
export HOME="$home" CFFIXED_USER_HOME="$home"
unset CLAUDE_CONFIG_DIR
mkdir -p "$home/.claude/sessions" "$home/.claude/projects/demo"

pids=() main=
finish() {
  for p in $main "${pids[@]}"; do kill "$p" 2>/dev/null || true; done
  rm -rf "$home"
}
trap finish EXIT

now=$(date +%s)
session() { # name status reason title
  sleep 240 </dev/null >/dev/null 2>&1 &
  local pid=$!
  disown "$pid"
  pids+=("$pid")
  printf '{"pid":%s,"sessionId":"%s","cwd":"/work/%s","startedAt":%s000,"kind":"interactive","entrypoint":"cli","status":"%s","waitingFor":%s,"statusUpdatedAt":%s000}' \
    "$pid" "$1" "$1" "$now" "$2" "$3" "$now" > "$home/.claude/sessions/$pid.json"
  printf '{"type":"ai-title","aiTitle":"%s"}\n' "$4" > "$home/.claude/projects/demo/$1.jsonl"
}
session api busy null "Fix the flaky checkout tests"
session docs waiting '"permission prompt"' "Rewrite the install guide"
session site idle null "Pick a color scheme"
session data shell null "Import the old orders"           # done talking, something still runs: one small light around it

"$ring" status > "$out/status.json"
test "$(grep -c '"pid"' "$out/status.json")" = 4

"$ring" </dev/null & main=$!
disown "$main"
sleep 5
kill -0 "$main"
shot() { screencapture -x "$out/$1.png" || echo "no screen to capture here"; }
shot 1-first-launch

"$ring" run sleep 2 &
"$ring" set deploy waiting "Deploy to staging?" "from a script"
sleep 1
test "$(ls "$home/.detroit-ring/rings" | wc -l)" -eq 2
sleep 7
kill -0 "$main"
shot 2-rings

# processor time over twenty quiet seconds, once every ring has settled into its loop
used() { ps -o time= -p "$main" | awk -F'[:.]' '{print ($1 * 60 + $2) * 100 + $3}'; }
sleep "${SETTLE:-15}"; before=$(used); sleep 20; after=$(used)
echo "six rings: $(( (after - before) / 2 ))‰ of one core, $(ps -o rss= -p "$main" | awk '{print int($1 / 1024)}') MB"
shot 2b-loops
[ "${SAMPLE:-}" = 1 ] && sample "$main" 8 -file "$out/sample.txt" >/dev/null 2>&1 || true      # where the time goes

# the rest needs a mouse and a keyboard that nobody is using
if [ "${HANDS:-}" = 1 ]; then
  swiftc tests/hands.swift -o build/hands
  hands() { build/hands "$@"; }
  x=$(osascript -e 'tell application "Finder" to get item 3 of (get bounds of window of desktop)')
  x=$((x - 45)); y=75; step=48                       # the first ring, in the top right corner
  hands move $x $((y + step)); sleep 1; shot 3-card
  # a pointer left on a ring must cost nothing, and the ring keeps turning when it comes and when it goes
  changes() { # does this spot of the screen look different half a second later?
    for i in 1 2; do screencapture -x -R "$(($1 - 22)),$(($2 - 22)),44,44" "$home/$i.png"; sips -s format bmp "$home/$i.png" --out "$home/$i.bmp" >/dev/null; sleep 0.5; done
    ! cmp -s "$home/1.bmp" "$home/2.bmp"
  }
  if changes 300 300; then echo "the empty desktop changes, so this would prove nothing"; exit 1; fi
  hands move $x $y; sleep 3
  before=$(used); sleep 10; resting=$(( $(used) - before )); echo "with the pointer left on a ring: ${resting}‰ of one core"
  changes $x $y || { echo "the ring under the pointer stands still"; exit 1; }
  [ "$resting" -le 20 ] || { echo "it is being drawn anew all the time"; exit 1; }       # 37 when it was, 5 when it is not
  hands move 300 500; sleep 1
  changes $x $y || { echo "the ring stands still once the pointer is gone"; exit 1; }
  hands move 300 500; sleep 1
  hands click $x $y; sleep 1; shot 4-no-window       # these sessions have no window: the ring says so
  hands move 300 500; sleep 7
  hands next; sleep 1; shot 5-next
  hands drag $x $y 420 260; sleep 1; hands move 300 600; sleep 1; shot 6-dragged
  hands right 420 260; sleep 1; shot 7-menu
  hands escape; sleep 1
  kill -0 "$main"
fi
"$ring" clear deploy
"$ring" quit
sleep 1
! kill -0 "$main" 2>/dev/null
main=
echo "smoke test passed"
