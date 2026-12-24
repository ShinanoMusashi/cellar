#!/usr/bin/env bash
# Fetch a newer DXVK + matching MoltenVK for the open graphics backend.
# Source: metalsharp/DXVK-MacOS (upstream DXVK 3.1.1 + MoltenVK, MoltenVK gap fixes).
# Lands DLLs in backends/dxvk/dist/<ver>/{x64,x32} (the layout DXVKBackend expects)
# and a universal MoltenVK in backends/dxvk/dist/moltenvk-<ver>/.
#
# NOTE: DXVK 3.1 needs Vulkan 1.3 — it requires the newer MoltenVK here, not
# Whisky's bundled 1.2.11. Compatibility with the x86_64 Rosetta Wine is still
# being worked out (see docs/RESULTS.md). All assets are redistributable
# (zlib/Apache-2.0); they are gitignored, not committed.
set -euo pipefail
REL="${1:-v3.1.1-macos.5}"
REPO=metalsharp/DXVK-MacOS
DIST="$(cd "$(dirname "$0")" && pwd)/dist"
RAW="$DIST/raw"; mkdir -p "$RAW"

echo "==> downloading $REPO $REL (dxvk i386+x86_64, moltenvk universal)"
gh release download "$REL" -R "$REPO" -p "*i386*" -p "*x86_64*" -p "*moltenvk*" -D "$RAW" --clobber
cd "$RAW"; for f in *.tar.zst; do tar -xf "$f"; done

VER="metalsharp-${REL#v}"
mkdir -p "$DIST/$VER/x64" "$DIST/$VER/x32" "$DIST/moltenvk-${REL#v}"
cp dxvk-macos-*-x86_64/x86_64-windows/*.dll "$DIST/$VER/x64/"
cp dxvk-macos-*-i386/i386-windows/*.dll     "$DIST/$VER/x32/"
cp dxvk-macos-*-x86_64/dxvk.conf             "$DIST/$VER/" 2>/dev/null || true
cp moltenvk-*-universal/libMoltenVK.dylib    "$DIST/moltenvk-${REL#v}/"

# Write a MoltenVK ICD json pointing at the absolute dylib path.
ABS="$DIST/moltenvk-${REL#v}/libMoltenVK.dylib"
cat > "$DIST/moltenvk-${REL#v}/MoltenVK_icd.json" <<EOF
{ "file_format_version":"1.0.0",
  "ICD": { "library_path":"$ABS", "api_version":"1.4.0", "is_portability_driver":true } }
EOF

rm -rf "$RAW"
echo "==> done. DXVK: $DIST/$VER/{x64,x32}   MoltenVK: $ABS"
