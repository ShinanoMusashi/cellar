#!/usr/bin/env bash
# Cellar bootstrap — install the compatibility stack via Homebrew.
# NOTE: downloads several GB (Wine / game-porting-toolkit). Run deliberately.
set -euo pipefail

echo "==> Rosetta 2"
if ! /usr/bin/pgrep oahd >/dev/null 2>&1; then
  echo "Rosetta not detected. Installing (requires sudo/agreement):"
  softwareupdate --install-rosetta --agree-to-license
else
  echo "Rosetta present."
fi

echo "==> Wine (gcenx game-porting-toolkit build)"
# The gcenx tap provides an arm64 Wine suitable for the Rosetta hybrid path.
brew tap gcenx/wine || true
# brew install --cask --no-quarantine game-porting-toolkit   # enable once chosen

echo "==> Open graphics backend deps (Backend B)"
# MoltenVK provides Vulkan-on-Metal. DXVK / VKD3D-Proton release tarballs are
# fetched separately by backends/dxvk/fetch.sh (not from brew).
brew list molten-vk >/dev/null 2>&1 || echo "  (molten-vk not installed yet)"

echo "==> D3DMetal (Backend A) is NOT installed here."
echo "    It ships only inside Apple's Game Porting Toolkit and must be fetched"
echo "    from your own Apple Developer account. See backends/d3dmetal/README.md."

echo "Done. Next: 'swift build' then '.build/debug/cellar doctor'."
