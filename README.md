# Cellar

A "Proton for macOS" — run Windows games on Apple Silicon by translating, not
emulating. Three layers: **Rosetta 2** (x86-64 → arm64), **Wine** (Win32 → macOS),
and a **pluggable graphics backend** — Apple's **D3DMetal** (DirectX → Metal) or
the open **DXVK + VKD3D-Proton → MoltenVK** (DirectX → Vulkan → Metal).

Inspired by how Proton/GE-Proton run on arm64 **Fedora Asahi Linux** (FEX-Emu +
Wine + DXVK + Mesa Vulkan). See [`docs/ASAHI-NOTES.md`](docs/ASAHI-NOTES.md) for
how that stack maps onto macOS.

> Status: **PoC M0–M3 green** on M1 Max / macOS 26.7.3. Unigine Valley (DX11)
> renders on the Apple GPU via D3DMetal; the open DXVK→MoltenVK chain reaches the
> GPU too but hits a MoltenVK query-pool gap — and flipping the *same* prefix
> between backends (no reinstall) is one command. See
> [`docs/RESULTS.md`](docs/RESULTS.md) and [`docs/ROADMAP.md`](docs/ROADMAP.md).
> Next: M4 (a real Steam title).

## Docs
- [Architecture](docs/ARCHITECTURE.md) — the layer model and the pluggable-backend design
- [Roadmap](docs/ROADMAP.md) — PoC-first milestones M0–M4
- [Asahi notes](docs/ASAHI-NOTES.md) — mapping the Asahi Proton stack to macOS

## Requirements
- Apple Silicon Mac, macOS 14+ (developed on M1 Max / macOS 26.7.3)
- Rosetta 2 (`softwareupdate --install-rosetta`)
- Homebrew, Swift 5.9+

## Quickstart (planned)
```sh
./tools/bootstrap.sh         # install Wine + open graphics backend deps
swift build                  # build the `cellar` CLI
.build/debug/cellar doctor   # verify the stack
.build/debug/cellar create poc
.build/debug/cellar run poc notepad
```

## Legal
The open graphics backend (DXVK, VKD3D-Proton, MoltenVK, Wine) is redistributable
under its respective licenses. **D3DMetal is Apple's and is NOT redistributed** —
Cellar only *fetches* it from your own Apple Developer account. It is never
committed to this repository.
