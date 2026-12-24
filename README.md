# Cellar

A "Proton for macOS" — run Windows games on Apple Silicon by translating, not
emulating. Three layers: **Rosetta 2** (x86-64 → arm64), **Wine** (Win32 → macOS),
and a **pluggable graphics backend** — Apple's **D3DMetal** (DirectX → Metal) or
the open **DXVK + VKD3D-Proton → MoltenVK** (DirectX → Vulkan → Metal).

Inspired by how Proton/GE-Proton run on arm64 **Fedora Asahi Linux** (FEX-Emu +
Wine + DXVK + Mesa Vulkan). See [`docs/ASAHI-NOTES.md`](docs/ASAHI-NOTES.md) for
how that stack maps onto macOS.

> Status: **PoC M0–M3 green** on M1 Max / macOS 26.7.3. Two Wine runtimes:
> **Whisky GPTK** (wine 7.7; D3DMetal/DXVK via DLL copy) and **MetalSharp Wine 12**
> (`GRAPHICS_BACKEND=dxvk|vkd3d|mullion|d3dmetal`). The **open chain now renders
> correctly** (DXVK 3.2.1 → MoltenVK → Metal). Key finding: on macOS 26 perf is
> Rosetta-CPU-bound and **64-bit games run many times faster than 32-bit** (e.g.
> GravityMark 64-bit ~35–79 fps vs 32-bit Valley ~1–10 fps). A real 64-bit UE4
> game (ENDER LILIES) runs at a **locked 60 fps** via `cellar run`. Native
> arm64/FEX (no Rosetta) needs macOS 27. See [`docs/RESULTS.md`](docs/RESULTS.md).

## Commands
```sh
cellar doctor                         # check runtimes (whisky / metalsharp) + backends
cellar create <name> [--runtime ms|whisky]
cellar backend <name> dxvk|vkd3d|mullion|d3dmetal
cellar run|launch <name> <exe> [args] # applies the prefix's graphics backend
cellar demo [--prefix p] [--backend b] # run the bundled GravityMark benchmark
./scripts/demo.sh [backend] [prefix]   # standalone demo wrapper
```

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
