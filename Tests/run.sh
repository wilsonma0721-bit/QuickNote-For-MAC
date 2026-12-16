#!/bin/bash
# Run from a logged-in macOS desktop. No system screen capture or AX prompts.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
swiftc -O QuickNote/{NoteStore,FileShelfStore,L10n,ExportName}.swift Tests/main.swift -o "$tmp/regression"
"$tmp/regression"
mkdir -p "$tmp/src" "$tmp/home/Downloads" "$tmp/home/Library"
cp QuickNote/*.swift "$tmp/src/"
# Same-file private access for UI tests, no test code in the release.
cat Tests/Integration/Checks.swift >> "$tmp/src/NoteContentView.swift"
cat Tests/Integration/Services.swift >> "$tmp/src/AppDelegate.swift"
cp Tests/Integration/main.swift "$tmp/src/main.swift"
swiftc -j 5 -O -target arm64-apple-macos13.0 "$tmp/src/"*.swift -o "$tmp/integration"
export CFFIXED_USER_HOME="$tmp/home"
cd "$tmp/home/Downloads"
"$tmp/integration" "$@"
