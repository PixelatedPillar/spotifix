#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUNDLE="${1:?expected a Retrine.bundle path}"
FILTERS=(--exclude=flags.plist)
SOURCES=("$ROOT/tweak/layout/Library/Application Support/Retrine.bundle/")
if [ "${CLOVER:-1}" = 1 ]; then
  SOURCES+=("$ROOT/tweak/CloverShaders")
else
  # Sender-only filters let --delete remove these packs when changing modes.
  FILTERS+=(--filter="H /ChromaShaders" --filter="H /CinemaCards" --filter="H /SpotifixLyrics")
fi
rsync -a --delete "${FILTERS[@]}" "${SOURCES[@]}" "$BUNDLE/"
if [ "${CLOVER:-1}" = 1 ]; then
  cp "$ROOT/vendor/clover-wgsl/THIRD_PARTY_LICENSES.txt" "$BUNDLE/Clover-THIRD_PARTY_LICENSES.txt"
fi
