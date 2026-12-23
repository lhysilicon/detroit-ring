#!/bin/bash
# Nobody can click "Allow" on GitHub's Macs. They may already control the Finder, and they are thrown away afterwards: give these
# apps the same entry.
#   tests/allow.sh com.apple.Terminal com.googlecode.iterm2
set -euo pipefail
[ "${GITHUB_ACTIONS:-}" = true ] || { echo "This changes what macOS allows. It is meant for a throw-away machine."; exit 1; }
db="$HOME/Library/Application Support/com.apple.TCC/TCC.db"
all=$(sudo sqlite3 "$db" "SELECT group_concat(name, ',') FROM pragma_table_info('access')")
for id in "$@"; do
  new=${all/indirect_object_identifier,/"'$id',"}
  new=${new/indirect_object_code_identity,/NULL,}
  sudo sqlite3 "$db" "INSERT OR REPLACE INTO access ($all) SELECT $new FROM access WHERE service = 'kTCCServiceAppleEvents' AND indirect_object_identifier = 'com.apple.finder'"
done
sudo sqlite3 "$db" "SELECT client, auth_value, indirect_object_identifier FROM access WHERE service = 'kTCCServiceAppleEvents'"
sudo pkill tccd || true          # it reads the list when it starts
