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

## Session 2 — performance + open-chain attempt

**Stutter fix (shipped).** User reported D3DMetal ran but stuttered (video + audio).
Root causes + fixes:
- **msync was off.** Now `WINEMSYNC=1` by default in `WineRuntime` (this Wine
  supports it; confirmed `msync: up and running` at launch). Mach-semaphore sync,
  kills micro-stutter. Override with `WINEMSYNC=0`.
- **Shader-compile stutter** is first-run only — DXVK and the engine persist a
  shader cache next to the game, so subsequent launches are smoother.
- DXVK backend now shows an on-screen HUD (`DXVK_HUD=fps,...`) for at-a-glance perf.

**Open-chain (DXVK) — diagnosed to a version-matching wall, not yet closed.**
Walked it step by step on the x86_64 Rosetta (Whisky) Wine:
1. old DXVK 1.10.3 → `PIPELINE_STATISTICS` query-pool crash
2. upgraded to **DXVK 3.1** (metalsharp fork, `backends/dxvk/fetch.sh`) → fixes the
   crash, but requires **Vulkan 1.3** (Whisky's bundled MoltenVK is 1.2.11)
3. injected **MoltenVK 3.1.1** (Vulkan 1.4, universal) non-invasively via
   `DYLD_LIBRARY_PATH` + `VK_ICD_FILENAMES` → Vulkan 1.3 satisfied
4. DXVK 3.1 then wants `VK_KHR_load_store_op_none`, which this MoltenVK doesn't
   expose → still fails to init
- **Conclusion:** metalsharp's DXVK 3.1 is tuned for their **arm64/ARM64X Wine**;
  it doesn't line up with the x86_64 Rosetta Wine (DXVK version ↔ MoltenVK
  extensions ↔ Wine arch must all match). Decision: pursue the open chain on an
  **arm64/FEX Wine** (the stack that DXVK targets, and closest to the user's Asahi
  setup). Snapshot `working-d3dmetal-msync` + `docs/RESTORE.md` taken first.
