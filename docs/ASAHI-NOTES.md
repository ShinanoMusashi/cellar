# Asahi Proton → macOS mapping

You run GE-Proton/Proton successfully on **Fedora Asahi Linux** on this same
machine. That stack is the best reference we have for "Proton on arm64", because
Asahi had to solve the exact same problem macOS has: **the CPU is no longer
x86**, so Proton's usual "x86 == x86, no CPU translation" shortcut is gone.

This doc maps each Asahi component to the macOS choice Cellar makes, and marks
what we borrow, skip, or keep as a future seam.

## Component-by-component

| Asahi (arm64 Linux) | Job | macOS (arm64) choice | Notes |
|---------------------|-----|----------------------|-------|
| **FEX-Emu** | x86-64 → arm64 JIT (the "direct translation" you see working) | **Rosetta 2** | Both are user-space x86-64 JITs. Rosetta is Apple's, deeply integrated, and is what GPTK/CrossOver already use successfully. FEX on macOS is immature — kept as a research seam, not the default. |
| **binfmt_misc** registering FEX | transparently run x86 ELF | Wine's new-WoW64 + Rosetta | macOS has no binfmt; instead Wine's arm64 host loads the x86-64 PE and Rosetta JITs it in-process. |
| **muvm** (microVM) | give the x86 world **4K pages** (Asahi kernel uses 16K) | *(not needed)* | Rosetta already reconciles page-size expectations for guest code on macOS. We skip the entire microVM layer. This is the single biggest simplification vs Asahi. |
| **Wine / Proton** | Win32/NT API translation | **Wine** (arm64, gcenx/CrossOver build) | Same role, same component family. |
| **DXVK / VKD3D-Proton** | DirectX → Vulkan | **DXVK / VKD3D-Proton** (Backend B) | Identical. The only difference is what consumes the Vulkan below. |
| **Mesa Asahi driver** | Vulkan → Apple GPU (native, open) | **MoltenVK** (Backend B) *or* **D3DMetal** (Backend A) | Asahi has a real native Vulkan driver for the Apple GPU. macOS has no Vulkan at all — only Metal. So Backend B adds a `Vulkan → Metal` hop via MoltenVK; Backend A (Apple's D3DMetal) skips Vulkan entirely and goes `DirectX → Metal`. |

## What this tells us to build

1. **Rosetta is the pragmatic FEX.** Don't fight it — the "direct translation on
   arm64" you value on Asahi (FEX) has a working, faster-integrated equivalent
   here (Rosetta). The `TranslationBackend` seam preserves the *option* to try a
   FEX/Hangover backend later as a learning/research exercise, but it is not the
   critical path.

2. **The real macOS-specific tax is graphics, not CPU.** Asahi gets native
   Vulkan from Mesa; macOS does not, so our open Backend B inherits one extra
   `Vulkan→Metal` hop. That is exactly why we make graphics the *pluggable*
   layer and offer D3DMetal (no Vulkan hop) as the alternative.

3. **We get to delete muvm.** A whole layer of Asahi complexity (page-size
   microVM) evaporates because Rosetta handles it. Good.

## Future research seam: a FEX/Hangover CPU backend on macOS

If the "learn the internals" goal wants to chase the *true* Asahi parallel:
- **Hangover** = Wine + an x86 emulator exposed as a WoW64 DLL backend
  (`libwow64fex.dll` on Linux ARM uses FEX). A macOS port would mean building
  FEX's thunk as a Mach-O dylib and wiring it as the Wine CPU backend instead of
  Rosetta. Non-trivial; no known production example on macOS today.
- Value: fully open CPU layer (no reliance on Apple's closed Rosetta), and a
  genuine apples-to-apples comparison with your Asahi stack.
- Parked until after PoC M4. Tracked as `FEXBackend` in the `TranslationBackend`
  seam.
