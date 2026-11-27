# Architecture

```
 user's files (outside repo)             Defeat-Hazard
 ───────────────────────────             ─────────────────────────────────────────
 game assets ──────────────────────────► defeat-pipeline + defeat-game
                                         (defeat-formats, defeat-shader)
                                                    │
                                                    ▼
                                         cache_dir: converted data
                                                    │
 game executable ─► defeat-loader ─────► title code (native x86-64)
                    prepare, map, bind      │ imports
                                            ▼
                                         defeat-hle ── host Windows (shared APIs)
                                            │ D3D12.X
                                            ▼
                                         defeat-gpu ─► host D3D12 (NVIDIA Wave32)
                                            │ shaders at pipeline creation
                                            ▼
                                         defeat-shader ◄─► cache_dir
```

Shaders are translated when the title creates a pipeline, from the bytes it
passes, wherever it loaded them from (executable, archive, memory).
Precompiling them ahead of time (`defeat shaders` and `defeat warm --used`)
populates the versioned DXIL cache and `host-pipelines.bin` before the first frame.

## Crates

| Crate | Role |
|-------|------|
| `defeat-core` | config, asset-policy guard, logging |
| `defeat-pe` | read-only PE32+ and import-library analysis |
| `defeat-loader` | prepare, map, bind, binary patches and start the title image |
| `defeat-hle` | console API implementations, host pass-through policy |
| `defeat-gpu` | D3D12.X objects, command lists and GPU memory → host D3D12 |
| `defeat-shader` | Xbox RDNA2 shader containers → host DXIL SM 6.6+ shaders |
| `defeat-formats` | GPU texture layouts (sizes, tiling, detiling), BCPack, audio codecs |
| `defeat-pipeline` | converter trait, content-addressed cache |
| `defeat-game` | title-specific formats, build identities, hooks |
| `apps/defeat` | `defeat.exe` command-line front end |
| `xtask` | asset-policy check, documented-switch verification, git hooks |
| `tests/fixtures/hle-probe` | synthetic stand-in fixture for loader integration tests |

## Import resolution

For every `dll!function` the title imports, in order:

1. our implementation in `defeat-hle` (`victory_hle::modules`, always wins);
2. the host's own function, if `HostPolicy` allows that DLL;
3. an export of a DLL the title ships beside its executable, mapped like
   the executable (only DLLs neither of the above serves);
4. a generated stub that names the import when called (`--unimplemented
   trap` breaks into the debugger and aborts; `zero` logs once and returns 0).

`LoadLibrary*` of a console-only DLL we implement (e.g. `xgameruntime.dll`)
returns a pseudo handle; `GetProcAddress` on it finds our functions.
`QueryApiImpl` hands out runtime objects by provider and interface id; online
areas answer as an offline console. Game saves are stored under
`%LOCALAPPDATA%\defeat\data` (or `VICTORY_DATA_DIR`).

An executable's code reaches its static TLS as slot 0; mapped as a DLL it gets
another slot, so the loader redirects those loads (`tls`). `defeat run --execute`
installs a vectored crash reporter that formats faults as `module+rva` and
unwinds the faulting thread's stack.

## Shaders

`ir::build` lifts a native RDNA2 program into SSA, one instruction per machine
instruction. `structure` removes `EXEC`: lane masks become per-lane booleans,
wave-wide mask tests become per-lane branches, and vector instructions keep a
guard only where a lane can reach them with its `EXEC` bit clear. `resource`
traces each descriptor and scalar memory address to the root parameter it comes
from (table, heap, root descriptor or constant), lowering waterfall
`v_readfirstlane_b32` loops into single-pass `NonUniformResourceIndex` accesses
on 32-lane NVIDIA warps.
