#!/bin/sh
# Run Echo's playback, playlist and offline OpenAI checks on macOS without Spotify or a simulator.
set -eu
cd "$(dirname "$0")"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
xcrun clang -fobjc-arc -Wall -Wextra -Werror -I ../../tweak/Sources -framework Foundation check.m \
    ../../tweak/Sources/Shared/MixDJ/EchoPlaylist.m ../../tweak/Sources/Shared/MixDJ/MixDJOpenAI.m -o "$out/check"
"$out/check"
