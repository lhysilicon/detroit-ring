#!/bin/bash
# Build the tests with the app's own sources (everything but its entry point) and run them.
set -euo pipefail
cd "$(dirname "$0")/.."
out="${TMPDIR:-/tmp}/detroit-ring-tests.$$"
mkdir -p "$out"; trap 'rm -rf "$out"' EXIT
swiftc -Onone ${SWIFT_FLAGS:-} $(ls src/*.swift | grep -v '/main.swift$') tests/main.swift -o "$out/tests"
"$out/tests"
