#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
args=(--app "${1%/}")
if [[ -n "${2:-}" ]]; then args+=(--primary "$2"); fi
exec python3 -B "$ROOT/scripts/icon_pack.py" "${args[@]}"
