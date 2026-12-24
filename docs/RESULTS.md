# Cellar — PoC Results (M0–M3)

Machine: Apple **M1 Max**, macOS **26.7.3** (arm64). All milestones reproduced
through the `cellar` CLI, reusing Whisky's bundled GPTK Wine (x86_64 `wine-7.7`
under Rosetta) + its DXVK and D3DMetal.

## What's proven

| Milestone | Result |
|-----------|--------|
| **M0** Wine + prefix | ✅ `cellar create` wineboots a prefix; `cellar run … cmd /c ver` → `Microsoft Windows 10.0.19043` |
| **M1** Rosetta CPU translation | ✅ guest x86-64 PE runs under Rosetta (`dxdiag` reported `VirtualApple @ 2.50GHz`) |
| **M2** Open graphics chain (DXVK→MoltenVK) | ✅ chain works / ⚠️ one MoltenVK gap — see below |
| **M3** D3DMetal backend + pluggability | ✅ same game, flip backend, renders past M2's failure point |

## The headline comparison — same Unigine Valley, two backends

Switched with a single command (`cellar backend m0 <dxvk|d3dmetal>`), **no
reinstall, no file churn** — only the WINEDLLOVERRIDES mode flips (`=n` native
DXVK DLLs vs `=b` builtin D3DMetal).

| | **Backend B: DXVK** (`DX11→Vulkan→MoltenVK→Metal`) | **Backend A: D3DMetal** (`DX11→Metal`) |
|---|---|---|
| D3D11 device | ✅ `Apple M1 Max`, FEATURE_LEVEL_11_0 | ✅ `Direct3D11 desc: Apple M1 Max` |
| Swapchain / present | ✅ 1280×720, presenting | ✅ Metal HUD fps/present-delay active |
| Shader compilation | ✅ thousands of DX11 shaders → SPIR-V | ✅ thousands of DX11 shaders → Metal |
| `valley.world` scene load | ❌ **crashes before** it | ✅ **loads fully** (5973 ms) |
| Failure | `DXVK: Failed to create query pool (type 1 = PIPELINE_STATISTICS)` → `winevulkan loader_thunks.c:5687` assert. MoltenVK reports `pipelineStatisticsQuery: 0`. | none — sustained rendering, stopped deliberately via `wineserver -k` |

### Why this matches the architecture's predictions
- **CPU is not the bottleneck.** Rosetta carried guest x86-64 fine through both
  runs (incl. thousands of shader compiles). The "direct translation on arm64"
  the Asahi FEX stack provides has a working equivalent here.
- **Graphics is the macOS tax.** The only real wall was a MoltenVK capability
  gap — exactly the layer Asahi gets for free from a native Mesa Vulkan driver.
- **So graphics must be pluggable.** Proven literally: D3DMetal's extra
  completeness rescued a title DXVK couldn't finish, on the same prefix.

## Known gaps / follow-ups
- **Make the fully-open path (DXVK) finish Valley.** Try a newer dxvk-macOS or a
  DXVK config that avoids pipeline-statistics queries. Tracked for after M4.
- **M4** — a real Steam title end-to-end.
- Harden prefix path handling (done: `cellar run` now sets the child working
  directory to the game folder; prefixes still default to `./prefixes`,
  overridable with `$CELLAR_PREFIXES`).
