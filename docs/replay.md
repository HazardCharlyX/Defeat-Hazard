# Frame Capture and Deterministic Replay (`defeat replay`)

Diagnostics builds (`cargo build --locked --profile diag --features diagnostics --bin defeat`)
can capture a single frame's D3D12 work and replay it standalone without the
title to profile GPU bottlenecks and validate shader changes in seconds.

## Recording

Off unless `VICTORY_RECORD` is set:

| Variable | Meaning |
|---|---|
| `VICTORY_RECORD=<folder>` | Output root `<folder>\capture-<n>` (must be outside the repository) |
| `VICTORY_RECORD_AT=<seconds>` or `f<frame>` | Trigger after `<seconds>` or `<frame>` presents |
| file `<folder>\go` | Manual trigger file watched at runtime |
| `VICTORY_RECORD_FRAMES=<n>` | Number of frames to capture (`1` default) |
| `VICTORY_RECORD_ALWAYS=1` | Record command lists from startup |

## Running a Capture

```powershell
.\target\diag\defeat.exe replay <folder> [--loops 5] [--timing detailed]
```

| Switch | Effect |
|---|---|
| `--compare` | Alternates baseline and experimental runs, reporting deltas |
| `--batch-clamps` / `--batch-clamps 2` | Batches indirect argument clamps (`VICTORY_INDIRECT_BATCH=2` / `=1`) |
| `--skip-clamps` | Skips indirect argument clamps and scratch barriers |
| `--skip-hash-passes` | Skips GPU hash/compare passes |
| `--merge-barriers` | Coalesces adjacent barriers |
| `--buffers vram` / `sysmem` | Forces buffers into dedicated VRAM or system memory |
| `--shaders <folder>` | Overrides shaders from `<hash>.dxil` files |
| `--retranslate <folder>` | Re-emits the capture's shaders with current `VICTORY_*` flags |
| `--awake` | Keeps GPU clocks boosted (`VICTORY_CARD_AWAKE=1`) |
| `--breadcrumbs` | Enables DRED breadcrumbs (`VICTORY_D3D12_DRED=light`) |
| `--debug-layer` | Enables D3D12 debug layer (`VICTORY_TEST_D3D_DEBUG=1` in tests) |
| `--upcopies` | Checks CPU->GPU buffer upload overwrites (live equivalent: `VICTORY_UPCOPY_CHECK=1`) |

## Pixel Inspection

```powershell
.\target\diag\defeat.exe replay <folder> --pixel 1234,567 [--of 1920x1080]
```

Traces every draw, dispatch, clear, or copy that modifies the target pixel and
reports the pipeline id, DXIL hashes, and before/after texel values.
