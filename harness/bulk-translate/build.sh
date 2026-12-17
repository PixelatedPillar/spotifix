#!/bin/sh
set -eu
cd "$(dirname "$0")"
mkdir -p build
SRC=../../tweak/Sources
xcrun --sdk macosx clang -fobjc-arc -Wall -Werror -target "$(uname -m)-apple-macos13.0" -I"$SRC" \
    check.m "$SRC/Redesigned/BulkTranslation/BulkSession.m" "$SRC/Redesigned/BulkTranslation/BulkTracks.m" \
    "$SRC/Redesigned/BulkTranslation/BulkLyrics.m" "$SRC/Shared/LyricsSources/LyricsRequest.m" \
    "$SRC/Shared/Lyrics/KaraokeTiming.m" "$SRC/Shared/AdBlock/Protobuf.m" \
    "$SRC/Shared/ContextMenu/MenuLayout.m" -framework Foundation -o build/bulk-translate-check
build/bulk-translate-check
