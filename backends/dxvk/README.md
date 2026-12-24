# Backend B — DXVK + VKD3D-Proton → MoltenVK (open)

The open graphics path, conceptual twin of the Asahi Proton chain:

```
DirectX 9/10/11  --DXVK-->          Vulkan  --MoltenVK-->  Metal
DirectX 12       --VKD3D-Proton-->  Vulkan  --MoltenVK-->  Metal
```

`fetch.sh` (TODO, M2) downloads pinned DXVK / VKD3D-Proton release tarballs into
`dist/` and MoltenVK comes from Homebrew (`molten-vk`). `install(into:)` in
`CellarCore` copies the right DLLs into a prefix and sets `WINEDLLOVERRIDES`.

All components here are redistributable (DXVK: zlib/libpng; VKD3D-Proton: LGPL-2.1;
MoltenVK: Apache-2.0).
