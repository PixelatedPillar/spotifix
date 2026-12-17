#!/bin/sh
set -eu
here=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/retrine-dropdown.XXXXXX")
device=
cleanup() {
    if [ -n "$device" ]; then python3 "$here/../sim-pool.py" release "$device"; fi
    rm -rf "$work"
}
trap cleanup EXIT
HARNESS_BUILD_DIR="$work/build" sh "$here/build.sh"
device=$(python3 "$here/../sim-pool.py" create "RetrineDropdown-$$" com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro com.apple.CoreSimulator.SimRuntime.iOS-26-5)
xcrun simctl install "$device" "$work/build/SystemMenuHarness.app"
python3 - "$device" "$here/../sim-launch.py" <<'PY'
import subprocess, sys
for args in (["beside"], ["star"], ["player-late-header"], ["player-late-header-pick"], ["player-late-header-close"],
             ["player-presenter"], ["delayed-menu-pick"], ["delayed-menu-close"], ["pinned-groups"], ["pinned-icons"], ["create"], ["layout-open"], *(
    ["-harness.below26", "YES", "-spotifyglass.redesign.untested", "YES", scenario]
    for scenario in ("legacy-create", "legacy-create-deferred", "legacy-create-replace", "legacy-create-naming",
                     "legacy-create-direct-naming", "legacy-create-direct-wrapped-naming", "legacy-create-direct-hold",
                     "legacy-create-direct-interrupt", "legacy-create-self-dismiss", "legacy-replace", "cover-repeat",
                     "legacy-reopen-album", "legacy-reopen-late", "legacy-reopen-player")
), ["pinned-icons"]):
    result = subprocess.run([sys.executable, sys.argv[2], "--timeout", "45", sys.argv[1],
                             "com.retrine.systemmenuharness", *args], stdout=subprocess.PIPE,
                            stderr=subprocess.STDOUT, text=True)
    log = result.stdout
    if result.returncode or "[harness] FAIL" in log or "[harness] done" not in log:
        sys.exit(f"{args[-1]}: app status {result.returncode}\n{log}")
    print("PASS", args[-1])
PY
