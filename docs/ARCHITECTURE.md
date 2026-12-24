# Cellar — Architecture

Cellar is a macOS (Apple Silicon) compatibility toolkit for running Windows
games — a "Proton for macOS". It does **not** emulate a PC. Like Proton on
Linux, it is a stack of *translation* layers plus an orchestrator that wires
them together per game.

## The core idea (same as Proton)

A Windows game is x86-64 machine code that calls the Win32 API and DirectX.
To run it on an arm64 Mac we translate three distinct things, at three layers:

| Layer | What is translated | Proton (Linux x86) | Proton (Asahi arm64) | **Cellar (macOS arm64)** |
|-------|--------------------|--------------------|-----------------------|--------------------------|
| CPU   | x86-64 → host ISA  | *nothing* (same ISA) | **FEX-Emu** (JIT)   | **Rosetta 2** (JIT)      |
| OS API| Win32/NT → host OS | Wine               | Wine/Proton           | Wine (arm64 host)        |
| GPU   | DirectX → host GPU | DXVK/VKD3D → Vulkan| DXVK/VKD3D → Vulkan (Mesa) | **pluggable** (see below) |

The whole premise of Proton-on-Linux-x86 is that the CPU layer is a no-op
(x86 == x86). On **both** Asahi (arm64 Linux) and macOS (arm64) that assumption
breaks, so a real instruction translator is required. Asahi uses FEX-Emu;
macOS has Apple's Rosetta 2, which already JITs x86-64 → arm64 and is what
Apple's own Game Porting Toolkit relies on. Cellar uses Rosetta 2 as the
default CPU layer, keeping a seam so a FEX/Hangover backend can slot in later
(see `ASAHI-NOTES.md`).

## Layer detail

### 1. CPU translation — Rosetta 2 (default)
The game's x86-64 PE code is JIT-translated to arm64 by Rosetta. Wine itself is
built as a native arm64 binary; only the guest PE code goes through Rosetta.
This "new WoW64 + Rosetta" hybrid is the same mechanism GPTK/CrossOver use.

*Abstraction seam:* `TranslationBackend` protocol. Implementations:
`RosettaBackend` (default), future `FEXBackend` / `HangoverBackend` (research).

### 2. OS-API translation — Wine (arm64 host)
Wine provides arm64-native replacements for `ntdll`, `kernel32`, `user32`, the
registry, the filesystem mapping, etc. Each game lives in its own **prefix**
(a `WINEPREFIX` directory = a fake `C:\` drive + registry). We consume a
prebuilt Wine (the `gcenx/wine` game-porting-toolkit build, or CrossOver's
sources) rather than building Wine from scratch — that is not where the
interesting work is.

### 3. GPU translation — PLUGGABLE (the design centerpiece)
Two interchangeable graphics backends, selectable per prefix:

- **Backend A — D3DMetal** (`backends/d3dmetal/`)
  Apple's GPTK translator: `DirectX 11/12 → Metal` directly. Best performance,
  fewest hops. **Closed source, redistribution-restricted** — Cellar scripts
  *fetch* it from the user's Apple Developer account; the binaries are never
  committed to the repo.

- **Backend B — DXVK + VKD3D-Proton → MoltenVK → Metal** (`backends/dxvk/`)
  The open path: `DirectX 9/10/11 → Vulkan` (DXVK), `DirectX 12 → Vulkan`
  (VKD3D-Proton), then `Vulkan → Metal` (MoltenVK). One extra hop vs D3DMetal,
  but fully open-source and redistributable — this is the conceptual twin of
  the Asahi Proton graphics chain (which ends in Mesa's Vulkan driver instead
  of MoltenVK).

*Abstraction seam:* `GraphicsBackend` protocol — `install(into:prefix)`,
`dllOverrides()`, `env()`. Swapping a backend = dropping the right DLLs into
the prefix and setting Wine DLL overrides + env vars. No game reinstall.

## The orchestrator (Swift)

A Swift SwiftPM executable (`cellar`) + a `CellarCore` library. Responsibilities:

- **Prefix lifecycle**: create / list / delete `WINEPREFIX`es, per-game config.
- **Backend management**: install/select translation + graphics backends into a
  prefix, write DLL overrides, registry keys, env.
- **Launch**: assemble the environment (Rosetta flags, `WINEPREFIX`,
  `WINEDLLOVERRIDES`, `DXVK_*` / `MTL_*`, `DYLD_*` for MoltenVK) and exec Wine.
- **Doctor**: verify Rosetta, Wine, backends, Metal/MoltenVK are all present.

```
cellar/
  Package.swift
  Sources/
    cellar/           # CLI entry (swift-argument-parser): doctor/create/install/run/backend
    CellarCore/       # Prefix, TranslationBackend, GraphicsBackend, Launcher
  backends/
    dxvk/             # fetch+install scripts for DXVK / VKD3D-Proton / MoltenVK (open)
    d3dmetal/         # fetch script for GPTK's D3DMetal (NOT committed — legal)
  tools/
    bootstrap.sh      # brew taps + deps
  prefixes/           # (gitignored) runtime game prefixes
  docs/
```

## What we deliberately DON'T do (vs Asahi)

- **No microVM / page-size shim.** Asahi needs `muvm` because Apple Silicon
  Linux uses 16K pages while x86 games expect 4K. On macOS, Rosetta already
  resolves the page-size mismatch for guest code, so we skip this entire layer.
- **No reimplementation of Wine or the x86 JIT.** We integrate proven
  components. The "learn the internals" goal is served by the explicit layer
  seams + docs, not by rewriting Wine.

See `ROADMAP.md` for the build order and `ASAHI-NOTES.md` for how each Asahi
component maps onto a macOS choice.
