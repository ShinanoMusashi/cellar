# Rollback — restore the known-good D3DMetal + msync setup

Snapshot taken before switching to an arm64/FEX Wine (M2 open-chain experiment).
At this snapshot, **D3DMetal renders Unigine Valley with msync** (smooth path).

## What the snapshot is
- **Git tag `working-d3dmetal-msync`** — the Swift CLI + config at this point
  (Rosetta + Whisky's x86_64 Wine + pluggable D3DMetal/DXVK, msync on by default).
- **`backups/m0-working-d3dmetal/`** — an APFS clone of the working `m0` prefix
  (Valley installed, D3DMetal selected). Gitignored; copy-on-write, ~0 extra disk.
- **Untouched runtime**: Whisky's bundled GPTK Wine
  (`~/Library/Application Support/com.isaacmarovitz.Whisky/Libraries/Wine`). The
  arm64/FEX work is *additive* — it must NOT modify or delete this Wine.

## To roll back
```sh
cd ~/Developer/cellar
git checkout working-d3dmetal-msync        # restore code
swift build
rm -rf prefixes/m0                          # drop the experimental prefix
cp -c -R backups/m0-working-d3dmetal prefixes/m0   # restore working prefix
./.build/debug/cellar backend m0 d3dmetal   # ensure D3DMetal selected
./.build/debug/cellar run m0 \
  "$PWD/prefixes/m0/drive_c/Valley/bin/Valley.exe" \
  -data_path ../ -engine_config ../data/valley_1.0.cfg -system_script valley/unigine.cpp \
  -video_app direct3d11 -video_mode -1 -video_width 1280 -video_height 720 -video_fullscreen 0 \
  -extern_define RELEASE,QUALITY_HIGH       # should render valley.world again
```

## Golden rule for the arm64/FEX experiment
Add a *separate* Wine runtime (new dir + `$CELLAR_WINE_ROOT` / discovery), create a
*new* prefix for it. Never overwrite Whisky's Wine or the `m0` prefix in place.
