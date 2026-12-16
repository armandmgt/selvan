#!/usr/bin/env bash
# `mise run test` for iOS: every unit test on the pinned simulator, exit non-zero
# on any failure.
#
# Image snapshots (swift-snapshot-testing .image) are pixel-exact only on the
# Xcode + simulator pinned in .xcode-version / mise.toml. On anything else they
# are skipped with a loud warning (SELVAN_IMAGE_SNAPSHOTS=0 below); text .dump
# snapshots and every other test stay strict everywhere.
#
# Set SNAPSHOT_RECORD=all to re-record snapshots (`mise run test:record`).
set -euo pipefail
cd "$(dirname "$0")/.."

pin_xcode=$(tr -d '[:space:]' < .xcode-version)
actual_xcode=$(xcodebuild -version | awk '/^Xcode/ { print $2 }')

image_snapshots=1

case "$actual_xcode" in
  "$pin_xcode" | "$pin_xcode".*) ;;
  *)
    echo "warning: Xcode $actual_xcode is running but .xcode-version pins $pin_xcode." >&2
    echo "warning: image snapshots will be SKIPPED (text snapshots and logic tests still run)." >&2
    image_snapshots=0
    ;;
esac

simulator=$(scripts/pinned-simulator.sh)
read -r udid pinned <<< "$simulator"
if [ "$pinned" != "pinned" ]; then
  echo "warning: not running on the pinned simulator; image snapshots will be SKIPPED." >&2
  image_snapshots=0
fi

xcodegen generate

# xcodebuild forwards TEST_RUNNER_-prefixed variables to the test process, minus
# the prefix.
export TEST_RUNNER_SELVAN_IMAGE_SNAPSHOTS="$image_snapshots"
export TEST_RUNNER_SNAPSHOT_TESTING_RECORD="${SNAPSHOT_RECORD:-missing}"

xcodebuild test \
  -project Selvan.xcodeproj \
  -scheme Selvan \
  -destination "platform=iOS Simulator,id=$udid" \
  -derivedDataPath build
