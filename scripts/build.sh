#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/swift-env.sh
configuration="${1:-release}"
swift build "${swift_args[@]}" -c "$configuration" -debug-info-format none --product FocusRide
binary_dir="$(swift build "${swift_args[@]}" -c "$configuration" --show-bin-path)"
# A synced Documents folder can attach FinderInfo to the bundle before
# codesign finishes. Sign and strictly verify on local temporary storage.
stage="$(mktemp -d "${TMPDIR:-/tmp}/FocusRide-build.XXXXXXXX")"
trap 'rm -rf "$stage"' EXIT
app="$stage/FocusRide.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp -X "$binary_dir/FocusRide" "$app/Contents/MacOS/FocusRide"
cp -X Sources/RideCore/Resources/* "$app/Contents/Resources/"
cp -X scripts/Info.plist "$app/Contents/"
cp -X scripts/FocusRide.icns "$app/Contents/Resources/"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
# Replace changed files by rename so a running process keeps its executable.
mkdir -p dist
rsync -a --checksum "$app" dist/
codesign --verify dist/FocusRide.app
echo "Built $PWD/dist/FocusRide.app"
