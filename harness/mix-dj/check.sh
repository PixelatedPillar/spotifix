#!/bin/sh
# Run Echo's playback identity checks on macOS without Spotify or a simulator.
set -eu
cd "$(dirname "$0")"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
xcrun clang -fobjc-arc -Wall -Wextra -Werror -I ../../tweak/Sources -framework Foundation check.m -o "$out/check"
"$out/check"
