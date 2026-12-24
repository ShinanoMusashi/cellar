# Cellar — Roadmap

**Strategy:** PoC-first. Prove the full translation chain end-to-end on *one*
known-good game before investing in breadth, GUI, or polish. Each milestone is
a falsifiable "can we see X on screen" checkpoint.

## Phase 0 — Scaffold & environment  ✅
- [x] Decide stack: Rosetta 2 (CPU) · Wine (OS) · pluggable D3DMetal **or** DXVK+MoltenVK (GPU)
- [x] Repo skeleton, docs, `.gitignore`, SwiftPM package
- [x] `cellar doctor`: verify Rosetta / Wine / D3DMetal / MoltenVK present — all ✅ on the M1 Max
- [~] `tools/bootstrap.sh`: NOT needed for M0 — we reuse Whisky's bundled GPTK Wine
      (`~/Library/Application Support/com.isaacmarovitz.Whisky/Libraries/Wine`,
      x86_64 wine-7.7 under Rosetta). D3DMetal.framework + MoltenVK already present.

## Phase 1 — PoC milestones (prove the chain)
Escalating; each must pass before the next.

- **M0 — Wine + prefix.**  ✅ `cellar create <name>` wineboots a prefix;
  `cellar run <name> cmd /c ver` executes a Windows PE. Proves prefix lifecycle
  + Wine. *(Reuses Whisky's x86_64 Wine run whole-process under Rosetta.)*
- **M1 — Rosetta CPU translation.**  ✅ (covered by M0: `cmd.exe` is an x86-64
  Windows PE JITed by Rosetta → prints `Microsoft Windows 10.0.19043`). A
  standalone third-party x86 exe would be a stronger confirmation (optional).
- **M2 — Graphics backend B (open).**  ✅ (chain proven) / ⚠️ (visible frame
  blocked by a MoltenVK gap). `cellar backend <p> dxvk` installs DXVK's 32/64-bit
  DLLs; Unigine Valley launched with `-video_app direct3d11` under DXVK:
  - DXVK v1.10.3-async (macOS) loaded; created a **D3D11 FEATURE_LEVEL_11_0**
    device on **`Apple M1 Max`** (via MoltenVK→Metal); built a 1280×720 swapchain
    and began presenting; compiled **thousands of DX11 shaders** → SPIR-V → Metal.
  - Then died on `DXVK: Failed to create query pool (type 1 = PIPELINE_STATISTICS)`
    → `winevulkan loader_thunks.c:5687` assert. MoltenVK reports
    `pipelineStatisticsQuery: 0`; DXVK requests it anyway. Classic MoltenVK gap.
  - Verdict: the open `DX11→DXVK→Vulkan→MoltenVK→Metal` path **works end-to-end up
    to a MoltenVK capability limit**. Exactly the "graphics is the macOS tax" the
    architecture predicted. Candidate fixes: newer dxvk-macOS, a DXVK config to
    avoid pipeline-statistics queries, or just use Backend A for this title.
- **M3 — Graphics backend A (D3DMetal) + pluggability.**  ✅ `cellar backend m0
  d3dmetal` flips the SAME Valley prefix to D3DMetal — **zero file changes, zero
  reinstall**: the Wine builtins already *are* D3DMetal, so it's just a
  WINEDLLOVERRIDES `=b` flip vs DXVK's `=n`. Result on the same installed game:
  - `Direct3D11 desc: Apple M1 Max`; loaded all materials/shaders **and**
    `valley.world` (5973ms) — i.e. past the `unigine.prop` point where DXVK died.
  - Monitor confirmed `WORLD_LOADED_PROCESS_ALIVE (rendering)`; Metal HUD fps /
    present-delay metrics active; no assert, no query-pool error. We stopped it
    ourselves (`wineserver -k`), so the end was deliberate, not a crash.
  - **Pluggability proven**: one backend (D3DMetal) works around the other's
    (DXVK/MoltenVK) limitation on the *same* installed game, switched by one
    command. This is the architecture's central thesis, demonstrated.
- **M4 — Real game end-to-end.** Install Steam into a prefix, launch one known
  GPTK-compatible title, reach interactive gameplay on at least one backend.

**PoC exit criteria:** M0–M4 all green on the M1 Max, with a one-command repro
for each, and a short compatibility note per backend.

## Phase 2 — Make it a tool
- `cellar install <installer.exe|steam>` flow, per-game config file
- Backend auto-selection heuristics (DX version → recommended backend)
- `winetricks`-style dependency installer (vcrun, dotnet, dxvk versions)
- Logging + crash capture; `cellar doctor` diagnostics expansion

## Phase 3 — Learn-the-internals deliverables
- `docs/` deep-dives: trace one DX call through DXVK→MoltenVK→Metal;
  trace one x86 syscall path through Rosetta+Wine
- Benchmark harness: D3DMetal vs DXVK+MoltenVK on the same scene, documented
- Research seam write-up: what it would take to add a FEX/Hangover CPU backend

## Phase 4 — Ship
- README quickstart, compatibility table, GitHub repo (public)
- CI: build the Swift CLI; smoke-test `doctor`
- Release: the open backend bundled; D3DMetal fetched by the user (never shipped)

---

## Risks / open questions (track here)
- **Wine source:** use `gcenx/wine` game-porting-toolkit build vs CrossOver
  sources vs build-from-scratch. Start with `gcenx`.
- **D3DMetal licensing:** GPTK EULA restricts redistribution → fetch-only, never
  commit. Confirm the fetch flow is legal for a public repo. (Backend B is the
  safe default for anything shipped.)
- **macOS 26 / newer GPTK:** verify current Rosetta + Wine hybrid still works on
  26.7.3 (this machine). D3DMetal version must match.
- **MoltenVK gaps:** some Vulkan features DXVK wants may be unsupported → per-game
  workarounds; document them.

## How we execute
- Orchestration by Claude; implementation chunks delegated to `codex exec`.
- Read-only probes run freely; anything that installs (brew), downloads GB, or
  touches the network is confirmed with the user first.
