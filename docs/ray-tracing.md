# GPU BVH Ray Tracing & Screen-Space Indirect Lighting

With `VICTORY_BVH_BUILDER=1`, rooms and interiors receive hardware-accelerated
ray-traced indirect illumination by translating the title's 52 compute BVH
builder shaders and emulating `image_bvh64_intersect_ray` /
`image_bvh_intersect_ray` in DXIL SM 6.6. By default ray tracing is kept off
and `VICTORY_AMBIENT=0.75` provides a fast screen-space directional indirect
lighting stand-in at minimal GPU cost.

## Architecture

1. **Compute-shader BVH traversal:** Traversal executes in compute shaders with
   a per-thread LDS stack and raw 40-bit virtual-address loads resolved through
   Defeat-Hazard's 64 KiB page directory on the GPU.
2. **Static & dynamic acceleration structures:** Static world BVHs arrive
   dehydrated (64-byte FP16 box nodes, 128-byte FP32 box nodes, triangle and
   instance nodes) and are rehydrated in place on the GPU; dynamic BVHs are
   built and compacted every frame by the translated `XboxBvhBuilder.dll`
   compute pipelines.
3. **DXIL slab & watertight triangle intersection (`bvh.rs`):** Emulated in DXIL
   via four slab tests plus a sorting network for box nodes and a watertight
   ray/triangle test verified bit-for-bit against the Rust reference.
4. **All-or-nothing builder gate:** Builder dispatches execute only when every
   created builder pipeline has a valid host PSO (`VICTORY_BVH_BUILDER=1`;
   `VICTORY_BVH_QUARANTINE=1` isolates builder writes from host title memory
   during diagnostics).

## Ray-Tracing Switches

| Variable | Effect |
|---|---|
| `VICTORY_BVH_BUILDER=1` | Enables BVH builder and ray-tracing dispatches |
| `VICTORY_BVH_FENCES=0` | Disables explicit fences around builder buffer atomics |
| `VICTORY_BVH_SIZES_WAIT=1` | Synchronizes submissions that query compacted BVH sizes |
| `VICTORY_BVH_BOUNDS=0` | Disables bounds clamping on builder copies |
| `VICTORY_BVH_TRACE=1` | Logs compacted size queries and copies (diagnostics) |
| `VICTORY_BVH_QUARANTINE=1` | Keeps builder stores on the GPU without writing back to title memory |
| `VICTORY_MEMORY_CARD_MB` | Cap in MiB for raw-address GPU memory arenas (default `4096`) |
| `VICTORY_MEMORY_DUMP=<folder>` | Dumps active arenas when a trigger file `go` appears (diagnostics) |
| `VICTORY_UPLOAD_LOW=0`, `VICTORY_LENT_HEAP=0` | Diagnostic switches for upload virtual range and fallback heaps |

## Screen-Space Indirect Lighting Stand-In (`ambient.rs`)

When `VICTORY_BVH_BUILDER` is off, `CS_ScreenProbes_TemporalResolve_*` has no
ray hits indoors. Immediately after that dispatch, Defeat-Hazard gathers
`CS_CacheScreenSpaceRadiance` from the previous frame across 64x36 cells into
first-order spherical harmonics over a 160x90 depth-aware grid with crease
shading:

| Variable | Effect |
|---|---|
| `VICTORY_AMBIENT=<share>` | Indirect light share (`0.75` default in RTX 3080 launcher; `0` disables) |
| `VICTORY_AMBIENT=constant:<level>` | Uniform constant ambient fallback |
| `VICTORY_AMBIENT_SETTLE=<ms>,<jump>` | Frame-rate-independent temporal adaptation (`250,3` default) |
| `VICTORY_AMBIENT_SHADE=<strength>,<metres>` | Depth crease occlusion (`1,0.6` default) |
| `VICTORY_AMBIENT_AIR=<multiple>` | Bounds indoor volumetric air scattering (`1.5` default) |
