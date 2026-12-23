#!/bin/bash
# Does a click land in the right window? In each terminal this opens a few windows and tabs, each running a `sleep` of
# its own, jumps to every one of them in turn from another app, and asks the terminal which one is in front.
#
#   tests/terminals.sh build/DetroitRing.app terminal iterm ghostty tmux wezterm kitty
# WezTerm and kitty need a real graphics card, so not on GitHub's machines.
#
# Made for a throw-away machine (.github/workflows/terminals.yml): it opens windows and leaves them open.
set -uo pipefail
ring="$(cd "$1" && pwd)/Contents/MacOS/DetroitRing"; shift
out=build/terminals; mkdir -p "$out"
swiftc "$(dirname "$0")/hands.swift" -o build/hands
bad=0 good=0

within() { local s=$1; shift; perl -e 'alarm shift; exec @ARGV or die' "$s" "$@"; }      # a dialog nobody answers must not hang the run
ask() { within 20 osascript -e "$1" 2>/dev/null; }
pid_of() { pgrep -f "^-?([^ ]*/)?sleep $1\$" | head -1; }
# macOS hides the environment of its own programs, and in some terminals that is where the tab's number is
nap="$PWD/$out/sleep"; cp /bin/sleep "$nap"; codesign -f -s - "$nap" 2>/dev/null
wait_for() { for _ in $(seq 60); do pid_of "$1" >/dev/null && return 0; sleep 0.5; done; echo "  $2: nothing runs sleep $1"; return 1; }

# check <terminal> <app name in front> <command that prints what is in front> <expected for this sleep> <sleep …>
check() {
  local what=$1 app=$2 now=$3 want=$4 n=$5 pid said got
  pid=$(pid_of "$n") || { echo "  $what: sleep $n is gone"; bad=$((bad + 1)); return; }
  open -a Finder; sleep 1                                   # so that the terminal has to come forward
  if [ "${HIDDEN:-}" = 1 ]; then ask "tell application \"System Events\" to set visible of process \"$app\" to false"; sleep 1; what="$what (hidden)"; fi
  said=$(within 20 "$ring" jump "$pid" 2>&1); sleep 0.8
  got=$(eval "$now"); want=$(eval "$want")
  if [ "$(build/hands front)" = "$app" ] && [ "$(build/hands top)" = "$app" ] && [ -n "$got" ] && [ "$got" = "$want" ]; then
    good=$((good + 1)); echo "  ok   $what $n → $got ($said)"
  else
    bad=$((bad + 1)); echo "  FAIL $what $n: in front is $(build/hands front) $got, on top $(build/hands top), wanted $app $want ($said)"
    screencapture -x "$out/$what-$n.png"
  fi
}
tty_of='echo /dev/$(ps -o tty= -p $pid | tr -d " ")'
all() {
  local what=$1 app=$2 now=$3 want=$4 n; shift 4
  for n in "$@" "$1"; do check "$what" "$app" "$now" "$want" "$n"; done
  HIDDEN=1 check "$what" "$app" "$now" "$want" "$2"
  screencapture -x "$out/$what.png"
}

terminal() {
  for n in 7101 7102 7103; do ask "tell application \"Terminal\" to do script \"exec sleep $n\"" >/dev/null; done
  for n in 7101 7102 7103; do wait_for $n terminal || return 1; done
  local now='ask "tell application \"Terminal\" to get tty of selected tab of front window"'
  all terminal Terminal "$now" "$tty_of" 7101 7103 7102
  # hidden one by one, as "Hide all terminal windows" does it: that window comes back, and no other
  ask 'tell application "Terminal"
    repeat with wid in (get id of every window)
      try
        set visible of window id (contents of wid) to false
      end try
    end repeat
  end tell' >/dev/null; sleep 1
  check "terminal (its windows hidden)" Terminal "$now" "$tty_of" 7102
  local back; back=$(ask 'tell application "Terminal" to count (windows whose visible is true)')
  [ "$back" = 1 ] || { echo "  FAIL $back windows came back"; bad=$((bad + 1)); }
}
iterm() {
  open -a /Applications/iTerm.app; sleep 6                  # a fresh install has to be opened once before scripts find it
  ask 'tell application "iTerm" to create window with default profile command "/bin/sleep 7111"' >/dev/null; sleep 2
  ask 'tell application "iTerm" to tell current window to create tab with default profile command "/bin/sleep 7112"' >/dev/null
  ask 'tell application "iTerm" to create window with default profile command "/bin/sleep 7113"' >/dev/null
  for n in 7111 7112 7113; do wait_for $n iterm || return 1; done
  all iterm iTerm2 'ask "tell application \"iTerm\" to get tty of current session of current window"' "$tty_of" 7111 7113 7112
}
ghostty() {
  open -a Ghostty; sleep 4
  local make='tell application "Ghostty"
    set c to new surface configuration
    set command of c to "/bin/sleep NUMBER"
    WHERE with configuration c
  end tell'
  local at
  for n in 7121 7122 7123; do
    at="new window"; [ $n = 7122 ] && at="new tab in front window"
    within 20 osascript -e "$(printf %s "$make" | sed -e "s/NUMBER/$n/" -e "s/WHERE/$at/")" 2>&1 | grep -i error; sleep 1
  done
  for n in 7121 7122 7123; do wait_for $n ghostty || return 1; done
  all ghostty Ghostty 'ask "tell application \"Ghostty\" to get tty of focused terminal of selected tab of front window"' "$tty_of" 7121 7123 7122
}
wezterm() {
  local tool=/Applications/WezTerm.app/Contents/MacOS/wezterm
  # without a real graphics card it has to draw in software
  "$tool" --config 'front_end="Software"' start --always-new-process -- "$nap" 7131 >"$out/wezterm.log" 2>&1 &
  wait_for 7131 wezterm || { tail -5 "$out/wezterm.log"; return 1; }
  # its command line looks for some WezTerm; ours says which one in the environment of what runs in it
  export WEZTERM_UNIX_SOCKET WEZTERM_PANE=0
  WEZTERM_UNIX_SOCKET=$(ps -E -ww -o command= -p "$(pid_of 7131)" | tr ' ' '\n' | sed -n 's/^WEZTERM_UNIX_SOCKET=//p')
  within 20 "$tool" cli --no-auto-start spawn -- "$nap" 7132 >/dev/null; within 20 "$tool" cli --no-auto-start spawn --new-window -- "$nap" 7133 >/dev/null
  for n in 7132 7133; do wait_for $n wezterm || return 1; done
  pane() { within 20 "$tool" cli --no-auto-start list-clients --format json | python3 -c 'import json,sys; print(json.load(sys.stdin)[0]["focused_pane_id"])'; }
  all wezterm WezTerm pane "ps -E -ww -o command= -p \$pid | tr ' ' '\n' | sed -n 's/^WEZTERM_PANE=//p'" 7131 7133 7132
}
kitty() {
  local tool=/Applications/kitty.app/Contents/MacOS/kitten to=unix:/tmp/detroit-ring-kitty
  /Applications/kitty.app/Contents/MacOS/kitty -o allow_remote_control=yes --listen-on "$to" "$nap" 7141 >"$out/kitty.log" 2>&1 &
  wait_for 7141 kitty || { tail -5 "$out/kitty.log"; return 1; }
  within 20 "$tool" @ --to "$to-$(pgrep -x kitty | head -1)" launch --type=tab "$nap" 7142 >/dev/null 2>&1 || within 20 "$tool" @ --to "$to" launch --type=tab "$nap" 7142 >/dev/null
  local s; s=$(ls /tmp/detroit-ring-kitty* | head -1)
  within 20 "$tool" @ --to "unix:$s" launch --type=os-window "$nap" 7143 >/dev/null
  for n in 7142 7143; do wait_for $n kitty || return 1; done
  shown() { local s; s=$(ls /tmp/detroit-ring-kitty* | head -1)
    within 20 "$tool" @ --to "unix:$s" ls | python3 -c 'import json,sys
print([p["id"] for o in json.load(sys.stdin) if o["is_focused"] for t in o["tabs"] if t["is_active"] for p in t["windows"] if p["is_active"]][0])'; }
  all kitty kitty shown "ps -E -ww -o command= -p \$pid | tr ' ' '\n' | sed -n 's/^KITTY_WINDOW_ID=//p'" 7141 7143 7142
}
tmux() {
  local tool; tool=$(type -P tmux) || { echo "  tmux is not installed"; bad=$((bad + 1)); return; }
  ask "tell application \"Terminal\" to do script \"exec $tool new-session -s ring '/bin/sleep 7151' \\\\; new-window '/bin/sleep 7152' \\\\; split-window '/bin/sleep 7153'\"" >/dev/null
  for n in 7151 7152 7153; do wait_for $n tmux || return 1; done
  all tmux Terminal "$tool display-message -p -t ring '#{pane_tty}'" "$tty_of" 7151 7153 7152
}

for t in "$@"; do
  echo "$t, $(date +%T)"
  $t || { bad=$((bad + 1)); screencapture -x "$out/$t-stuck.png"; }
done
echo "$good jumps right, $bad wrong"
[ "$bad" = 0 ] && [ "$good" -gt 0 ]
