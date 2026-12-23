#!/bin/bash
# Install a release the ways the README offers, use it, remove it again, and look for anything left behind.
#   tests/install.sh build/DetroitRing.zip
# It does all of this for real, so it only runs on GitHub's throw-away machines.
set -euo pipefail
[ "${GITHUB_ACTIONS:-}" = true ] || { echo "This installs and removes the app for real. It is meant for a throw-away machine."; exit 1; }
zip=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")
cd "$(dirname "$0")/.."
mkdir -p "$HOME/.local/bin"
export PATH="$HOME/.local/bin:$PATH"

fail() { echo "$1"; exit 1; }
up() { for _ in $(seq 40); do [ -z "$(running)" ] || return 0; sleep 0.5; done; fail "it did not start"; }
running() { pgrep -f '/DetroitRing\.app/Contents/MacOS/DetroitRing$' || true; }
gone() {
  sleep 10          # the system writes settings back late
  local left; left=$(ls -d {,"$HOME"}/Applications/{,.}DetroitRing.* "$HOME"/.local/bin/detroit-ring "$HOME"/.detroit-ring "$HOME"/Library/Preferences/com.detroitring.app.plist 2>/dev/null || true)
  [ -z "$(running)$left" ] || fail "left behind: $(running) $left"
}
use() {
  hash -r                                   # it is not where the last one was
  up; sleep 3
  [ "$(running | wc -l | tr -d ' ')" = 1 ] || fail "not one copy running: $(running)"
  detroit-ring version
  detroit-ring run true && detroit-ring set try waiting "Trying it out"
  sleep 1; screencapture -x "build/$1.png" || true
}

work=$(mktemp -d); ditto -x -k "$zip" "$work"
defaults delete com.detroitring.app 2>/dev/null || true          # what an earlier test left
rm -rf "$HOME/Library/Preferences/com.detroitring.app.plist" "$HOME/.detroit-ring"
gone
echo "== the installer"
./install.sh "$work/DetroitRing.app"; use installed; first=$(running)
echo "== again, over a running copy"
./install.sh "$work/DetroitRing.app"; use updated
[ "$(running)" != "$first" ] || fail "the old copy is still running"
echo "== when the one that is there belongs to somebody else"
sudo chown -R root:wheel /Applications/DetroitRing.app
if ./install.sh "$work/DetroitRing.app"; then fail "it should have refused"; fi
use refused; [ ! -e /Applications/.DetroitRing.new ] || fail "half an app left behind"
sudo chown -R "$(id -un)" /Applications/DetroitRing.app
echo "== when the command cannot be linked"
rm "$HOME/.local/bin/detroit-ring"; chmod 555 "$HOME/.local/bin"
./install.sh "$work/DetroitRing.app"; up; chmod 755 "$HOME/.local/bin"
[ ! -e "$HOME/.local/bin/detroit-ring" ] || fail "that was not a test"
./install.sh "$work/DetroitRing.app"; use linked
echo "== uninstall"
detroit-ring uninstall; gone

echo "== over version 1, which launchd brings back whenever it stops"
agent="$HOME/Library/LaunchAgents/com.detroitring.app.plist"; mkdir -p "$HOME/Applications" "$(dirname "$agent")"
ditto "$work/DetroitRing.app" "$HOME/Applications/DetroitRing.app"         # stands in for it
plutil -create xml1 "$agent"
plutil -insert Label -string com.detroitring.app "$agent"
plutil -insert ProgramArguments -json "[\"$HOME/Applications/DetroitRing.app/Contents/MacOS/DetroitRing\"]" "$agent"
plutil -insert RunAtLoad -bool true "$agent"
plutil -insert KeepAlive -json '{"SuccessfulExit":false}' "$agent"
launchctl bootstrap "gui/$(id -u)" "$agent"; up; first=$(running)
kill $first; sleep 1; up; sleep 1
[ "$(running)" != "$first" ] || fail "launchd did not bring it back, so this tests nothing"
./install.sh "$work/DetroitRing.app"; sleep 11; use over-version-1
[ ! -e "$agent" ] || fail "its entry is still there"
if launchctl print "gui/$(id -u)/com.detroitring.app" >/dev/null 2>&1; then fail "launchd still knows it"; fi
detroit-ring uninstall; gone

echo "== Homebrew"
export HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_INSTALL_CLEANUP=1
brew tap-new --no-git local/ring >/dev/null
taps=$(brew --repository local/ring); mkdir -p "$taps/Casks"
sed -e "s|url \".*\"|url \"file://$zip\"|" -e "s/sha256 \".*\"/sha256 \"$(shasum -a 256 "$zip" | cut -d' ' -f1)\"/" Casks/detroit-ring.rb > "$taps/Casks/detroit-ring.rb"
brew style "$taps/Casks/detroit-ring.rb"
brew install --cask local/ring/detroit-ring
if xattr -r /Applications/DetroitRing.app | grep quarantine; then fail "macOS would block it"; fi
open -a /Applications/DetroitRing.app; use brewed; first=$(running)
echo "== a newer version from Homebrew, over a running copy"
tests/allow.sh com.detroitring.app                                # Homebrew asks it to quit
sed -i '' 's/^  version ".*"/  version "99.0.0"/' "$taps/Casks/detroit-ring.rb"
brew upgrade --cask detroit-ring; use upgraded
[ "$(running)" != "$first" ] || fail "the old copy is still running"
detroit-ring uninstall; [ -d /Applications/DetroitRing.app ]      # the app itself is Homebrew's to remove
brew uninstall --cask --zap detroit-ring; gone
echo "installed, updated and removed without a trace"
