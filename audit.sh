#!/bin/bash
# How often did Claude Code stop talking while the work was not over? Count it on your own Mac, without installing anything:
#   curl -fsSL https://raw.githubusercontent.com/lhysilicon/detroit-ring/main/audit.sh | bash
#
# It downloads the latest release of Detroit Ring into a temporary folder, checks it against the published checksum, and runs
# its `audit` command. That one reads the transcripts Claude Code keeps on this Mac, prints a few numbers, and never goes
# online. Then the folder is deleted. Nothing is installed, and nothing is opened.
set -euo pipefail

main() {
  local release=https://github.com/lhysilicon/detroit-ring/releases/latest/download tmp
  [ "$(uname -s)" = Darwin ] && [ "$(sw_vers -productVersion | cut -d. -f1)" -ge 13 ] || die "Detroit Ring needs a Mac with macOS 13 or later."
  tmp=$(mktemp -d)
  trap "rm -rf '$tmp'" EXIT                 # its value now: the name is gone when the trap runs
  curl -fsSL --retry 2 -o "$tmp/DetroitRing.zip" "$release/DetroitRing.zip"
  curl -fsSL --retry 2 -o "$tmp/DetroitRing.zip.sha256" "$release/DetroitRing.zip.sha256"
  (cd "$tmp" && shasum -a 256 -c DetroitRing.zip.sha256 >/dev/null) || die "The download does not match its checksum."
  ditto -x -k "$tmp/DetroitRing.zip" "$tmp"
  echo "Reading a week of transcripts. This can take a moment." >&2
  "$tmp/DetroitRing.app/Contents/MacOS/DetroitRing" audit "$@"
  echo "https://github.com/lhysilicon/detroit-ring"          # so that a picture of it says where it came from
}
die() { echo "$1" >&2; exit 1; }

# wrapped in a function, so that a download cut short runs nothing
main "$@"
