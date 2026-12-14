#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
export PATH="$HOME/.local/bin:$PATH"

OUT_BIN="${TMPDIR:-/tmp}/kui-site-bin"
k build "$ROOT/website/site/main.k" -o "$OUT_BIN"
rm -rf "$ROOT/website/dist"
"$OUT_BIN" --root "$ROOT"
rm -f "$OUT_BIN"
