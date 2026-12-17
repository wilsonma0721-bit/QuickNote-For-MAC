#!/bin/bash
# Run from a logged-in macOS desktop. No system screen capture or AX prompts.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
swiftc -O QuickNote/{NoteStore,FileShelfStore,L10n,ExportName,Workspaces}.swift Tests/main.swift -o "$tmp/regression"
"$tmp/regression"
mkdir -p "$tmp/src" "$tmp/home/Downloads" "$tmp/home/Library"
cp QuickNote/*.swift "$tmp/src/"
# Same-file private access for UI tests, no test code in the release.
cat Tests/Integration/Checks.swift >> "$tmp/src/NoteContentView.swift"
cat Tests/Integration/Tools.swift >> "$tmp/src/NoteContentView.swift"
cat Tests/Integration/Services.swift >> "$tmp/src/AppDelegate.swift"
cat Tests/Integration/HistoryChecks.swift >> "$tmp/src/HistoryDialog.swift"
cp Tests/Integration/{main,ResizeChecks,UpdaterChecks}.swift "$tmp/src/"
export QUICKNOTE_TEST_VERSION=$(/usr/bin/plutil -extract CFBundleShortVersionString raw QuickNote/Info.plist)
swiftc -j 5 -O -target arm64-apple-macos13.0 "$tmp/src/"*.swift -o "$tmp/integration"
export CFFIXED_USER_HOME="$tmp/home"
cd "$tmp/home/Downloads"
"$tmp/integration" "$@"
