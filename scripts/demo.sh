#!/usr/bin/env bash
# Cellar demo — run the GravityMark benchmark through a graphics backend and show
# where to read performance. Demonstrates the pluggable-backend thesis:
#   dxvk    = correctness floor (DX→Vulkan→Metal), usually right, GPU-bound
#   mullion = DXMT (DX→Metal direct), fastest but can mis-render some apps
#   d3dmetal= Apple's (DX→Metal), great for normal games, may hang on extremes
#
# Usage:
#   scripts/demo.sh [backend] [prefix]
#   scripts/demo.sh                 # dxvk on prefix ms1 (default)
#   scripts/demo.sh mullion ms1
#   scripts/demo.sh all ms1         # run each backend in turn (press Ctrl-C between)
#
# Requires: a prefix with GravityMark installed (see README). On macOS 26 prefer
# 64-bit titles — 32-bit (WoW64) is Rosetta-CPU-bound. See docs/RESULTS.md.
set -euo pipefail
cd "$(dirname "$0")/.."

BACKEND="${1:-dxvk}"
PREFIX="${2:-ms1}"
CELLAR=.build/debug/cellar

echo "==> building cellar"
swift build >/dev/null
echo "==> doctor"
"$CELLAR" doctor

run_one() {
  local b="$1"
  echo
  echo "============================================================"
  echo " DEMO: GravityMark  ·  prefix=$PREFIX  ·  backend=$b"
  echo "============================================================"
  # DXVK writes a device/init log here; other backends show only the on-screen HUD.
  export DXVK_LOG_LEVEL=info
  export DXVK_LOG_PATH="$PWD/prefixes/$PREFIX/dxvklogs"
  mkdir -p "$DXVK_LOG_PATH"
  "$CELLAR" demo --prefix "$PREFIX" --backend "$b"
}

if [ "$BACKEND" = "all" ]; then
  for b in dxvk mullion d3dmetal; do run_one "$b"; done
else
  run_one "$BACKEND"
fi
