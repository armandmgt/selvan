#!/usr/bin/env bash
# Boots the simulator pinned in mise.toml (SELVAN_SIM_DEVICE + SELVAN_SIM_OS) and
# prints "<udid> pinned" on stdout. Diagnostics go to stderr.
#
# Set SELVAN_SIM_UDID to use another simulator instead; the output is then
# "<udid> unpinned" and `mise run test` skips image snapshots (loudly).
#
# Exits non-zero with a clear message when the pinned simulator does not exist.
set -euo pipefail

device="${SELVAN_SIM_DEVICE:-iPhone 17}"
os="${SELVAN_SIM_OS:-27.0}"

if [ -n "${SELVAN_SIM_UDID:-}" ]; then
  echo "Using SELVAN_SIM_UDID=$SELVAN_SIM_UDID instead of the pinned $device (iOS $os)." >&2
  xcrun simctl boot "$SELVAN_SIM_UDID" 2>/dev/null || true
  xcrun simctl bootstatus "$SELVAN_SIM_UDID" -b >&2
  echo "$SELVAN_SIM_UDID unpinned"
  exit 0
fi

runtime="com.apple.CoreSimulator.SimRuntime.iOS-${os//./-}"

udid=$(xcrun simctl list devices available -j | python3 -c '
import json, sys
device, runtime = sys.argv[1], sys.argv[2]
for d in json.load(sys.stdin)["devices"].get(runtime, []):
    if d["name"] == device and d.get("isAvailable", True):
        print(d["udid"])
        break
' "$device" "$runtime")

if [ -z "$udid" ]; then
  {
    echo "error: pinned simulator \"$device\" (iOS $os) not found."
    echo "The pin lives in native/ios/mise.toml (SELVAN_SIM_DEVICE / SELVAN_SIM_OS)."
    echo "Create it with:  xcrun simctl create \"$device\" \"$device\" $runtime"
    echo "(install the runtime first in Xcode > Settings > Components if needed),"
    echo "or set SELVAN_SIM_UDID to run on another simulator without image snapshots."
    echo "Available simulators:"
    xcrun simctl list devices available
  } >&2
  exit 1
fi

xcrun simctl boot "$udid" 2>/dev/null || true
xcrun simctl bootstatus "$udid" -b >&2
echo "$udid pinned"
