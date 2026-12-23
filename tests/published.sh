#!/bin/bash
# Install the published release in one of the ways the README offers, word for word, look at it, and remove it again.
#   tests/published.sh line|homebrew|hand|source
# For real, so only on GitHub's throw-away machines (.github/workflows/published.yml, after every release).
set -euo pipefail
[ "${GITHUB_ACTIONS:-}" = true ] || { echo "This installs and removes the app for real. It is meant for a throw-away machine."; exit 1; }
cd "$(dirname "$0")/.."
way=$1 out=$PWD/build/published want=$(sed -n 's/.*static let version = "\(.*\)".*/\1/p' src/CommandLineTool.swift) app=
mkdir -p "$out"

fail() { echo "$1"; exit 1; }
# the commands come out of the README itself, so that what is tried here is what people paste
readme=$PWD/README.md commands='^(curl|brew|git clone|tests/run.sh) '
[ "$(grep -E "$commands" "$readme")" = "$(grep -E "$commands" README.zh-CN.md)" ] || fail "the two READMEs tell people different things"
says() { local lines; lines=$(grep -E "^($1) " "$readme") || fail "the README has no line for $1"; echo "$lines"; eval "$lines"; }
running() { pgrep -f '/DetroitRing\.app/Contents/MacOS/DetroitRing$' || true; }
draws() { [ "$(uname -m)" = arm64 ]; }          # GitHub's Intel Macs crash on any SwiftUI Canvas, so there the app cannot stay up

# two sessions, so that there is something to see: one at work, one waiting
mkdir -p ~/.claude/sessions ~/.claude/projects/demo
now=$(date +%s)
session() { # name status reason title
  sleep 900 </dev/null >/dev/null 2>&1 & local pid=$!; disown $pid
  printf '{"pid":%s,"sessionId":"%s","cwd":"/work/%s","startedAt":%s000,"kind":"interactive","entrypoint":"cli","status":"%s","waitingFor":%s,"statusUpdatedAt":%s000}' \
    $pid "$1" "$1" $now "$2" "$3" $now > ~/.claude/sessions/$pid.json
  printf '{"type":"ai-title","aiTitle":"%s"}\n' "$4" > ~/.claude/projects/demo/$1.jsonl
}
session api busy null "Fix the flaky checkout tests"
session docs waiting '"permission prompt"' "Rewrite the install guide"

look() { # the folder it should be in
  app=$1; local bin="$app/Contents/MacOS/DetroitRing"
  for _ in $(seq 40); do [ -n "$(running)" ] || ! draws && break; sleep 0.5; done; sleep 4
  [ "$("$bin" version)" = "$want" ] || fail "this is $("$bin" version), not $want"
  codesign --verify --strict "$app"
  lipo -archs "$bin"
  if xattr -r "$app" | grep quarantine; then fail "macOS would block it"; fi
  ! draws || [ "$(running | wc -l | tr -d ' ')" = 1 ] || fail "not one copy running: $(running)"
  [ "$("$bin" status | grep -c '"pid"')" = 2 ] || fail "it does not see the two sessions"
  screencapture -x "$out/$way.png" || true
}
gone() {
  sleep 10          # the system writes settings back late
  local left; left=$(ls -d {,"$HOME"}/Applications/{,.}DetroitRing.* ~/.local/bin/detroit-ring ~/.detroit-ring ~/Library/Preferences/com.detroitring.app.plist 2>/dev/null || true)
  [ -z "$(running)$left" ] || fail "left behind: $(running) $left"
}

case $way in
line)
  echo "== counting without installing"
  says 'curl .*/audit.sh' | tee "$out/audit.txt"; grep -q 'Claude Code turns\|times Claude stopped talking' "$out/audit.txt" || fail "it did not count"
  gone
  echo "== the installer"
  says 'curl .*/install.sh'
  look /Applications/DetroitRing.app; before=$(running)
  echo "== the same line again: an update"
  says 'curl .*/install.sh'
  look /Applications/DetroitRing.app
  ! draws || [ "$(running)" != "$before" ] || fail "the old copy is still running"
  if command -v detroit-ring; then detroit-ring uninstall; else "$app/Contents/MacOS/DetroitRing" uninstall; fi
  gone ;;
homebrew)
  says brew
  open -a /Applications/DetroitRing.app
  look /Applications/DetroitRing.app
  detroit-ring version; detroit-ring uninstall
  brew uninstall --cask detroit-ring
  gone ;;
hand)
  curl -fsSL -o "$out/DetroitRing.zip" https://github.com/lhysilicon/detroit-ring/releases/latest/download/DetroitRing.zip
  gh attestation verify "$out/DetroitRing.zip" --repo lhysilicon/detroit-ring
  ditto -x -k "$out/DetroitRing.zip" /Applications
  xattr -w com.apple.quarantine "0081;$(printf %x "$now");Safari;" /Applications/DetroitRing.app         # as a browser leaves it
  if spctl --assess --type execute /Applications/DetroitRing.app; then echo "macOS would let it through"; else echo "blocked, as the README says"; fi
  xattr -dr com.apple.quarantine /Applications/DetroitRing.app
  open -a /Applications/DetroitRing.app
  look /Applications/DetroitRing.app
  "$app/Contents/MacOS/DetroitRing" quit
  echo "== the very file people download, with a mouse on it"
  HANDS=1 tests/smoke.sh "$app"
  "$app/Contents/MacOS/DetroitRing" uninstall
  gone ;;
source)
  cd "$(mktemp -d)"
  says 'git clone|tests/run.sh'
  look /Applications/DetroitRing.app
  "$app/Contents/MacOS/DetroitRing" uninstall
  gone ;;
*) fail "line, homebrew, hand or source?" ;;
esac
echo "$way: installed, seen and removed without a trace"
