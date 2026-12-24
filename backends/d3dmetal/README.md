# Backend A — D3DMetal (NOT redistributed)

D3DMetal translates DirectX 11/12 directly to Metal. It is **Apple's**, shipped
only inside the **Game Porting Toolkit**, and its license forbids
redistribution. Therefore:

- The binaries are **never committed** to this repo (`.gitignore`d).
- `fetch.sh` guides fetching GPTK from *your own* Apple Developer account and
  extracts D3DMetal into this directory for local use only.

If you want a repo that ships a working graphics backend out of the box, use
**Backend B (DXVK + VKD3D-Proton → MoltenVK)** in `../dxvk/`, which is fully
open-source and redistributable.
