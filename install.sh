#!/bin/bash
# Install Detroit Ring, or update it:
#   curl -fsSL https://raw.githubusercontent.com/lhysilicon/detroit-ring/main/install.sh | bash
#
# It downloads the latest release, checks it against the published checksum, puts DetroitRing.app in Applications,
# links the `detroit-ring` command if ~/.local/bin is on your PATH, and opens the app. It asks for no password and
# touches nothing else: no Claude Code settings, no hooks. To remove all of it: detroit-ring uninstall
set -euo pipefail

main() {
  local repo=https://github.com/lhysilicon/detroit-ring from="${1:-}" tmp dest app new link
  [ "$(uname -s)" = Darwin ] || die "Detroit Ring is a Mac app."
  [ "$(sw_vers -productVersion | cut -d. -f1)" -ge 13 ] || die "Detroit Ring needs macOS 13 or later."

  tmp=$(mktemp -d)
  trap "rm -rf '$tmp'" EXIT                 # its value now: the name is gone when the trap runs
  if [ -z "$from" ]; then
    echo "Downloading the latest release"
    curl -fsSL --retry 2 -o "$tmp/DetroitRing.zip" "$repo/releases/latest/download/DetroitRing.zip"
    curl -fsSL --retry 2 -o "$tmp/DetroitRing.zip.sha256" "$repo/releases/latest/download/DetroitRing.zip.sha256"
    (cd "$tmp" && shasum -a 256 -c DetroitRing.zip.sha256 >/dev/null) || die "The download does not match its checksum. Nothing was installed."
    ditto -x -k "$tmp/DetroitRing.zip" "$tmp"
    from="$tmp/DetroitRing.app"
  fi
  codesign --verify --strict "$from" || die "The app is damaged. Nothing was installed."

  # where a previous copy is, else /Applications, else your own Applications folder
  dest=/Applications
  [ -d "$HOME/Applications/DetroitRing.app" ] && dest="$HOME/Applications"
  [ -w "$dest" ] || { dest="$HOME/Applications"; mkdir -p "$dest"; }
  app="$dest/DetroitRing.app" new="$dest/.DetroitRing.new"
  if [ -d "$app" ] && [ "$(defaults read "$app/Contents/Info" CFBundleIdentifier 2>/dev/null)" != com.detroitring.app ]; then
    die "$app is a build of somebody's own, not this one. Move it away first. Nothing was changed."
  fi

  # the new copy is complete before the old one is touched, and the old one goes in a single step or not at all
  trap "rm -rf $(printf '%q ' "$tmp" "$new")" EXIT
  rm -rf "$new"
  ditto "$from" "$new"
  "$from/Contents/MacOS/DetroitRing" quit
  if [ -d "$app" ] && ! mv "$app" "$tmp/old.app" 2>/dev/null; then
    open "$app" || true
    die "$app cannot be replaced: it belongs to another user of this Mac, or macOS keeps this terminal from changing apps. Put it in the Trash and run this again. Nothing was changed."
  fi
  mv "$new" "$app"

  case ":$PATH:" in *":$HOME/.local/bin:"*)
    link="$HOME/.local/bin/detroit-ring"
    # never over something that is not ours; and if it cannot be made, the app does without
    if [ ! -e "$link" ] && [ ! -L "$link" ] || [[ "$(readlink "$link" || true)" == */DetroitRing.app/Contents/MacOS/DetroitRing ]]; then
      { mkdir -p "$HOME/.local/bin" && ln -sfn "$app/Contents/MacOS/DetroitRing" "$link"; } 2>/dev/null || true
    fi ;;
  esac

  open "$app" || echo "Open $app to start it."
  echo "Installed $("$app/Contents/MacOS/DetroitRing" version) in $dest."
  echo "Your Claude Code sessions (2.1.145 or later) have their rings now, at the top right of the screen. With none running, the strip hides until there is one."
  echo "Right-click the strip for options; to have it after a restart, tick Open at login there."
  if command -v detroit-ring >/dev/null; then echo "To remove it: detroit-ring uninstall"
  else echo "To remove it: \"$app/Contents/MacOS/DetroitRing\" uninstall"; fi
  if [ "$dest" != /Applications ] && [ -d /Applications/DetroitRing.app ]; then
    echo "There is another copy in /Applications. Put that one in the Trash, or it may be opened by mistake."
  fi
}
die() { echo "$1" >&2; exit 1; }

# wrapped in a function, so that a download cut short runs nothing
main "$@"
