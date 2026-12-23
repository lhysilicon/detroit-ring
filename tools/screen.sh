#!/bin/bash
# The recording of a real screen in the README: the real app, real Terminal windows, and sessions that are made up.
#   tools/screen.sh build/DetroitRing.app
# Made on GitHub's throw-away Macs (.github/workflows/terminals.yml): it rearranges the desktop and moves the mouse.
# Then, with the real.mov it leaves:  swift tools/frames.swift real.mov frames 20 0 22.4 214 0 1066 620
#                                     tools/film.py frames docs/screen.webp 50 14 88
set -euo pipefail
cd "$(dirname "$0")/.."
stage=$PWD/build/screen

# What runs in each window: it prints its lines, and keeps the status file and the transcript that Claude Code would keep.
if [ "${1:-}" = --session ]; then
  name=$2 title=$3 began=$(date +%s) sessions=$HOME/.claude/sessions log=$HOME/.claude/projects/demo/$2.jsonl
  mkdir -p "$sessions" "${log%.jsonl}/subagents"
  state() { # word, reason
    printf '{"pid":%s,"sessionId":"%s","cwd":"/work/%s","startedAt":%s000,"kind":"interactive","entrypoint":"cli","status":"%s","waitingFor":%s,"statusUpdatedAt":%s000}' \
      $$ "$name" "$name" "$began" "$1" "${2:-null}" "$(date +%s)" > "$sessions/.$$"; mv "$sessions/.$$" "$sessions/$$.json"
  }
  record() { printf '%s\n' "$1" >> "$log"; }
  until_told() { while [ ! -e "$stage/$1" ]; do sleep 0.05; done; }
  dot() { printf '\033[38;5;%sm●\033[0m %s\n\n' "$1" "$2"; }
  ready() { printf '❯ \033[7m \033[0m'; }
  prompt() { printf '\033[38;5;245m❯ %s\033[0m\n\n' "$1"; }
  printf '\033[?25l\033[2J\033[3J\033[H\n'
  record "{\"type\":\"ai-title\",\"aiTitle\":\"$title\"}"
  case $name in
  shop-api)
    prompt "fix the checkout"; dot 75 "Checkout is fixed."; ready; state busy
    ( until [ -e "$stage/finished" ]; do for k in 1 2; do echo '{"type":"assistant"}' >> "${log%.jsonl}/subagents/agent-$k.jsonl"; done; sleep 2; done ) &
    until_told finished
    record '{"type":"assistant","message":{"content":[{"type":"text","text":"So are the tests."}],"stop_reason":"end_turn"}}'
    printf '\r\033[K'; dot 78 "So are the tests."; ready; state idle ;;
  docs)
    prompt "rewrite the install guide, publish it"; dot 75 "The guide is now one page."; state busy
    until_told asks
    record '{"type":"assistant","message":{"content":[{"type":"tool_use","id":"t1","name":"Bash","input":{"command":"npm publish"}}],"stop_reason":"tool_use"}}'
    dot 220 "Run this command?   npm publish"; state waiting '"permission prompt"'
    choice=1
    answers() { if [ $choice = 1 ]; then printf '  ❯ 1. Yes\033[K\n    2. No\033[K\n'; else printf '    1. Yes\033[K\n  ❯ 2. No\033[K\n'; fi; }
    answers
    while IFS= read -rsn1 key; do                          # the arrows and Return, from the keyboard
      case "$key" in A) choice=1 ;; B) choice=2 ;; "") break ;; *) continue ;; esac
      printf '\033[2A'; answers
    done
    echo
    record '{"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"t1","content":"ok"}]}}'
    dot 75 "Publishing."; state busy ;;
  media)
    prompt "make the thumbnails load faster"; dot 75 "Measuring the page first."; state busy ;;
  esac
  while :; do sleep 1; done
fi

app=$(cd "$1" && pwd) ring="$(cd "$1" && pwd)/Contents/MacOS/DetroitRing"
[ "${GITHUB_ACTIONS:-}" = true ] || { echo "This rearranges the desktop. It is meant for a throw-away machine."; exit 1; }
rm -rf "$stage"; mkdir -p "$stage"
swiftc tests/hands.swift -o build/hands
hands() { build/hands "$@"; }

defaults write com.apple.dock autohide -bool true; killall Dock || true
defaults write -g AppleShowScrollBars WhenScrolling
osascript -e 'tell application "System Events" to tell appearance preferences to set dark mode to true' || true
defaults write -g AppleInterfaceStyle Dark                 # for what is opened from here on, should that have been refused
swift tools/hidpi.swift || true                            # a wider screen, and twice the pixels if it can
swiftc tools/desk.swift -o build/desk && build/desk "$stage/desk.png" set || true
read -r width height < <(osascript -e 'tell application "Finder" to get (item 3 of (get bounds of window of desktop) as text) & " " & (item 4 of (get bounds of window of desktop) as text)')
echo "the desktop is $width × $height"

osascript -e 'tell application "Terminal" to activate' -e 'delay 2' -e 'tell application "Terminal"
  set s to settings set "Pro"
  set font name of s to "Menlo-Regular"
  set font size of s to 14
  set font antialiasing of s to true
  set background color of s to {4400, 5100, 6400}
  set normal text color of s to {60000, 61000, 62000}
end tell' -e 'tell application "Terminal" to quit' || true
sleep 2
# only the name in the title: read and written through the system, which would put its own copy back over an edited file
defaults export com.apple.Terminal "$stage/terminal.plist"
for k in RepresentedURL RepresentedURLPath ActiveProcess ActiveProcessArguments Dimensions ShellCommand TTYName WindowSettingsName; do
  plutil -replace "Window Settings.Pro.Show${k}InTitle" -bool NO "$stage/terminal.plist" || true
done
plutil -replace "Window Settings.Pro.ShowComponentsWhenTabHasCustomTitle" -bool NO "$stage/terminal.plist" || true
defaults import com.apple.Terminal "$stage/terminal.plist"
osascript -e 'tell application "Terminal" to activate' -e 'delay 3'
extra=$(osascript -e 'tell application "Terminal" to get id of front window')      # the empty one it opens with
window() { # name, title
  osascript -e "tell application \"Terminal\"
    set t to do script \"exec bash '$PWD/tools/screen.sh' --session $1 '$2'\"
    set current settings of t to settings set \"Pro\"
    set custom title of t to \"$1\"
  end tell"
  sleep 1.2
}
place() { osascript -e "tell application \"Terminal\" to set bounds of (first window whose name contains \"$1\") to {$2, $3, $4, $5}"; }
window shop-api "Fix the checkout"
window docs "Rewrite the install guide"
window media "Make thumbnails load faster"
osascript -e "tell application \"Terminal\" to close window id $extra" || true
sleep 1                                                    # a window takes its size from the profile first
place shop-api $((width - 620)) 58 $((width - 100)) 322
place docs $((width - 810)) 290 $((width - 246)) 600
place media $((width - 1040)) 104 $((width - 640)) 384
osascript -e 'tell application "Terminal" to get {name, bounds} of windows'

defaults write com.detroitring.app eggsOn -bool false      # none of its surprises in the middle of the picture
"$ring" </dev/null >/dev/null 2>&1 &
sleep 9                                                    # it greets everybody first
"$ring" status > "$stage/status.json"
hands move $((width / 2)) $((height - 90)) 0.3
osascript -e 'tell application "Terminal"' -e 'activate' -e 'delay 1' \
  -e 'repeat with n in {"shop-api", "docs", "media"}' -e 'set index of (first window whose name contains n) to 1' -e 'delay 0.3' -e 'end repeat' \
  -e 'end tell'                                            # from back to front
sleep 1; screencapture -x "$stage/before.png"

x=$((width - 45)) y=75 step=48
screencapture -v -C -V 23 "$stage/real.mov" & film=$!
sleep 4.5; touch "$stage/finished"                         # the reply was over long ago; now the subagents are back too
sleep 4.2; touch "$stage/asks"                             # two quiet seconds later the ring is green, and somebody else asks
sleep 1.2; hands move $x $((y + step)) 0.9
sleep 2.8; hands click $x $((y + step))
sleep 1.5; hands down; sleep 0.7; hands up; sleep 0.8; hands return          # the answer is given at the keyboard, not by the click
sleep 0.6; hands move $((x - 60)) $((y + 480)) 0.7
sleep 0.8; hands next                                      # ⌃⌥D: whoever is next
sleep 1.5; screencapture -x "$stage/after.png" || true
for _ in $(seq 40); do kill -0 $film 2>/dev/null || break; sleep 0.5; done; kill -INT $film 2>/dev/null || true      # it sometimes never ends
sleep 3
ls -la "$stage"
"$ring" quit
