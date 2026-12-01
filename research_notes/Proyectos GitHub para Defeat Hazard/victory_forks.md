# Forks and sibling projects of VIctory / foxhound (state as of 29 Nov 2026)

Scope: forks not already examined (trustno1-coder/VIctory-NVIDIA, DexNom, Marvisak, readmet3xt-lab/foxhound, Belobug, fxceless, skornuta, Steenax6, rorodev6, ItsMK1, Defeat-Hazard). Everything comes from GitHub README pages and fork listings fetched on 2026-11-29. I did not read source code, so claims are the authors' own and come from a single machine each.

## Which forks of the VIctory/foxhound family exist beyond the known list?

### Takeaway
The network is large. trustno1-coder/VIctory-NVIDIA has about 39 pages of forks (about 25 per page), and foxhound has 25 forks, nearly all of them updated 27-29 Nov 2026. Most are unmodified clones. About ten have real, documented performance work, and almost all of them have been rebased on foxhound since 2026-11-26.

### Cited Findings
- foxhound has 25 forks, all updated 27-29 Nov 2026. Two were renamed and have content: **Nixitov/Riptide** (1 star) and **aphamtech/nova-foxhound-nvidia**. The rest are named `<user>/foxhound` and have no description. — [foxhound forks](https://github.com/readmet3xt-lab/foxhound/forks)
- trustno1-coder/VIctory-NVIDIA forks, page 1 of 39: Kemerd/VIctory-NVIDIA-RT-fork (371 stars), asdaasdsaddf/VIctory-NVIDIA (64), pepezin-ai/VIctory-NVIDIA (52), Rafa23xz/AconteseNvidia (10), BackseatDrivers-Unbound/VIctory-AMD (9), MystifiedSky/VIctory-NVIDIA-Improved (7), Zeitad/VIctory-NVIDIA-MemoryStack (6), game6coder/VIctory-4-All, LightYearZh/VIctory-NVIDIA-8GB, mravatins/VIctory-NVIDIA-HwRT, rxmanocontact-del/VIctory-LimberDev, SXM081115/Victory-LowVRAM, CreepyTobi/VIctory-NVIDIA-Linux, MahanYTT/VIctory-NVIDIA-Next, CuteBooty/VIctory-RT8, among others. — [VIctory-NVIDIA forks p1](https://github.com/trustno1-coder/VIctory-NVIDIA/forks)
- Page 2 has only names that point to hardware or frame generation (VIctory-NVIDIA-FG, -FG-Budget-Build, -Light, -experimental, VIctory-RTX5070Ti, Victory-Intel, and so on). None says it does CPU, VRAM or pipeline work. — [VIctory-NVIDIA forks p2](https://github.com/trustno1-coder/VIctory-NVIDIA/forks?page=2)
- Kemerd/VIctory-NVIDIA-RT-fork (1,447 commits) is now a stub that says it moved to **Kemerd/Broadside-RT**. Broadside-RT is Rust, GPL-3.0, updated 29 Nov 2026, with 39 stars, 9 forks and 256 commits. — [Kemerd repos](https://github.com/Kemerd?tab=repositories); [VIctory-NVIDIA-RT-fork](https://github.com/Kemerd/VIctory-NVIDIA-RT-fork)
- Riptide credits other sibling forks that were not on our list: **Peppacodes/playablegames-peppa** (allocator, retire/land-aside, descriptor lock), **avatarmanz/VIctory-7900XTX** (port ordering, RT stand-in) and **TaynanGT/Vice-Tay** (fill read-through, NVIDIA memory profiles). It also credits contributors edsuuu, JokerAttack and MrEjecutor (`THIN_BAKE`, pre.5). — [Riptide README](https://raw.githubusercontent.com/Nixitov/Riptide/main/README.md)
- Web search for "VIctory Xbox D3D12" returns nothing useful (only vkd3d-proton). The ecosystem is visible only through GitHub fork listings. — [WebSearch results, e.g. vkd3d-proton](https://github.com/HansKristian-Work/vkd3d-proton)

### Inferences
- With almost 1,000 forks, finding unusual code means walking all 39 pages. I covered pages 1-2 plus the projects credited by Riptide and Broadside-RT. Those credits work as a list of the forks that have useful work, curated by people already doing ports.

### Gaps
- Pages 3-39 of the VIctory-NVIDIA fork list were not reviewed, nor the forks of Marvisak/VIctory, DexNom or Broadside-RT.
- I did not reach Reddit or Discord pages that link repos.
- I did not open asdaasdsaddf (64 stars), pepezin-ai (52), BackseatDrivers-Unbound/VIctory-AMD, mravatins HwRT, avatarmanz/VIctory-7900XTX or nova-foxhound-nvidia in detail. The last one only got a summary.

## What does each relevant fork offer (license, date, claims, numbers, leaked GDK)?

### Takeaway
Every fork I reviewed declares GPL-3.0(-or-later), which is compatible with ours. None of the READMEs mentions d3d12_xs.h, xg_xs.h, devpctools or GDKX. **None claims to implement 0x1c8/0x218 (DeserializeGraphics/ComputePipelineStateX).** The work most relevant to our bottlenecks (about 21 ms of CPU command-list prep, VRAM over budget) is in Broadside-RT (thin lists, send thread, 4 KiB page tracking), playablegames-peppa (mimalloc and a list of measured switches), Riptide (cutting write-back from 22.3 to 1.2 MB per frame), and the low-VRAM forks (SXM081115, LightYearZh).

### Cited Findings
**Kemerd/Broadside-RT**: GPL-3.0, Rust, updated 29 Nov 2026, 256 commits. — [Broadside-RT](https://github.com/Kemerd/Broadside-RT)
- Median fps on an RTX 5090 at 1440p in the open world went from 11.8 to 21.9, and best from 18.3 to 31.9. On an RTX 5070 in the opening rooms it gets 26-30 fps (33-38 ms).
- CPU work:
  - `VICTORY_THIN=1` records list calls as compact words and turns them into D3D12 calls on the layer's own threads, so title threads never wait on D3D12.
  - The submitting thread does one refresh per list instead of about 52,000 single steps per frame, and only merges what changed.
  - `VICTORY_SEND_THREAD=1` moves ExecuteCommandLists and fence signals to their own thread.
- Memory: title writes are tracked per 4 KiB page and only touched pages are copied. Buffers the card writes and reads stay on the card (`VICTORY_CARD_STEPS`). Textures upload in order of use, with room reserved for DLSS and frame generation.
- Pipelines: it builds "pipelines from pieces" (loose stage code plus register packets for blend, depth, cull and export format). A piece that fails to translate refuses its pipeline so the title falls back. Graphics-from-pieces is done; compute-from-pieces is still being fixed. Static samplers in the pipeline library avoid about 1,100 driver rebuilds of 1.4 s each.
- Precompile: 28,121 shaders in 34 s and 9,384 pipelines in 25 s.
- Microsoft material: only the Agility SDK D3D12Core.dll from nuget.org, which is legitimate. No GDK mention.

**Nixitov/Riptide** (foxhound fork): GPL-3.0, 5 commits, updated 29 Nov 2026, RTX 5070 12 GB at 1080p. — [Riptide](https://github.com/Nixitov/Riptide)
- Open world at 6,000-9,000 draws: 24.8 fps versus 18.9 on pre.5. At 9,000+ draws: 20.8 versus 14.5.
- Recorded 0 VRAM warnings over 188 samples.
- v0.8 with its default settings drops to 7.9 fps because of write-back: 30.7 ms and 22.3 MB per frame, versus 1.2 MB with Riptide's set of 19 keys. The keys are documented in docs/riptide-journal.md, which I did not read.
- It says one thread of the layer is the bottleneck, and most of it goes to keeping the card's copy of title memory current ("The GPU is not the problem").
- Its roadmap estimates `VICTORY_PORT_CONSTANTS=1` would save 8-12 ms per frame (about 17 MB less refresh), but this is not measured. The submitting thread spends about 61 ms at 9k+ draws. `VICTORY_GPU_ONLY_COPYBACK` is rejected (ceiling of 4-5 ms). — [Riptide roadmap](https://raw.githubusercontent.com/Nixitov/Riptide/main/docs/riptide-roadmap.md)

**Peppacodes/playablegames-peppa**: GPL-3.0-or-later, 762 commits, status dated 2026-11-27, RTX 5080 with a 5700X3D. It went from 7.2 fps (25 Nov tree) to 23.5 fps (median 42.5 ms). — [playablegames-peppa](https://github.com/Peppacodes/playablegames-peppa)
- Allocator: mimalloc on the Rust side, on by default. It cuts about 2 ms off the median and time inside ntdll falls from 42-44% to 32-34%.
- Measured switches:

  | Switch | Measured effect |
  |---|---|
  | `VICTORY_BURY_ASIDE=1` | about -23 ms mean |
  | `VICTORY_FILL_TITLE=2` | -11 ms |
  | `VICTORY_PORT_GUARD=1` (shared lock for faults and refreshes) | -3 to -4 ms |
  | `VICTORY_SKIP_WC_BACK=1` with `VICTORY_SKIP_WC_KEEP=1048576` | -3.9 ms |
  | `VICTORY_LAND_ASIDE=1` | -2 to -4 ms |
  | `VICTORY_PLACED_ORDER=1` | -2 ms |
  | `VICTORY_MERGE_SUBMISSIONS=1` | -1.9 ms |
  | `PORT_DESCRIPTORS` | no gain |

- About 28 GB of private RAM in use. No VRAM figure.

**TaynanGT/Vice-Tay**: GPL-3.0-or-later, 1,280 commits. — [Vice-Tay](https://github.com/TaynanGT/Vice-Tay)
- Has `-Machine` presets: 4090, 4070, 4070tisuper, 7900xtx, laptop and 3060. The 4070 Ti SUPER preset uses Resizable BAR to move up to 4 GB of shader-read windows from RAM into VRAM.
- Descriptor-heap reclamation reduces dropped draws.
- Frame time 47.3 ms median, of which 33.7 ms is CPU submission and 12.6 ms GPU read-back.
- 4K Series S boat test: 16.12 to 26.72 rendered fps. On an RTX 5080, the 16 GB preset gives 27 fps versus 16 with the 4090 settings.

**SXM081115/Victory-LowVRAM** (low-vram branch, 1,547 commits): GPL-3.0-or-later, foxhound base, aimed at 8 GB laptops. — [Victory-LowVRAM](https://github.com/SXM081115/Victory-LowVRAM)
- Low-VRAM set: `VICTORY_VRAM_BUDGET_MB=5632`, `VICTORY_WINDOW_KB=512`, `VICTORY_WINDOW_TAILS=1`, `VICTORY_WINDOW_GROW=1`, `VICTORY_SOFT_VIEWS=` (off), `VICTORY_PIPELINE_WORKERS=3`, `VICTORY_LAZY_COMPARE_MB=8`, `VICTORY_TEXTURE_ROOM_PERCENT=78`.
- 25 fps on an RTX 5070 Laptop 8 GB at 720p. Memory compares on the GPU go from about 11 to about 22 fps.

**LightYearZh/VIctory-NVIDIA-8GB** (1,493 commits): GPL-3.0-or-later, RTX 3060 Ti with a 5600X. — [VIctory-NVIDIA-8GB](https://github.com/LightYearZh/VIctory-NVIDIA-8GB)
- `VICTORY_TEXTURE_MIP_DROP` (0..3) drops top mips from host copies and frees 100-150 MB, but gives no fps gain, so it is off by default.
- `-Tune8GB` (4 pipeline workers, `VICTORY_TEXTURE_ROOM_PERCENT=92`) raises p10 from 3.4 to 11.7 fps. The median is unchanged at about 15.5.
- Prepare is about 44 ms (CPU-bound).
- On Windows 10 it loads D3D12Core.dll 1.614.1, since 1.618 and 1.620 fail with 0x887E0003.
- 24 wave64 compute programs do not translate on 32-lane hosts.

**Zeitad/VIctory-NVIDIA-MemoryStack**: GPL-3.0-or-later, 1,424 commits. — [MemoryStack](https://github.com/Zeitad/VIctory-NVIDIA-MemoryStack)
- Description: "D3D12 allocator trimming and buffer packing from Victory Memory Stack", which is probably a port of skornuta's work, though it does not link it.
- Reworked the descriptor slot pool so few draws are dropped on NVIDIA.
- Water at 30 instead of 25 fps.

**MystifiedSky/VIctory-NVIDIA-Improved** (1,808 commits) and **MahanYTT/VIctory-NVIDIA-Next** (3,194 commits): both GPL-3.0-or-later and repackagings of foxhound.
- They fix skipped draws on NVIDIA, add an F1/F3 menu and DLSS frame generation 2x-6x, and cite 26-30 fps on an RTX 5070.
- The two water light programs cost about 15 ms of GPU time.
- They add no CPU or pipeline work of their own. — [Improved](https://github.com/MystifiedSky/VIctory-NVIDIA-Improved); [Next](https://github.com/MahanYTT/VIctory-NVIDIA-Next)

**aphamtech/nova-foxhound-nvidia**: GPL-3.0-or-later, 2 commits, RTX 4070 SUPER with a 7800X3D. — [nova-foxhound-nvidia](https://github.com/aphamtech/nova-foxhound-nvidia)
- 30 fps (the title's own cap) on the first boat ride.
- Uses 11.9 GB of VRAM out of 12 GB and 20 GB of RAM.
- Records pipelines and compiles them ahead on the next launch.
- Users report 10-15 fps with an i5-12600KF versus about 30 with a 7800X3D, so it is CPU-bound.

**Leaked GDK material**: none of the READMEs above mentions d3d12_xs.h, xg_xs.h, devpctools or GDKX headers. This is only a README check; I did not review source code. — (all the pages above)

### Inferences
- The forks agree with our own diagnosis: one CPU thread (prepare or submission) is the limit, more than the GPU. That points to porting CPU-side work, not GPU-side work.
- Our i7-12700F sits close to the i5-12600KF reported as slow in nova-foxhound, so the cache-heavy X3D chips explain part of the gap with other forks' numbers.
- Our pipeline bottleneck: the closest thing to an alternative is Broadside-RT's "pipelines from pieces" (building the PSO from the loose stage code and register packets instead of deserializing). That could cover graphics; compute is still in progress there.

### Gaps
- No fork says it implements DeserializeGraphicsPipelineStateX or DeserializeComputePipelineStateX (0x1c8/0x218). It may exist in code without being in the README; that needs a code search (for example the strings "0x1c8" or "Deserialize" in Broadside-RT, foxhound and Peppa).
- Riptide's 19-key list (docs/riptide-journal.md) was not read.
- I did not check the LICENSE file of each repo. The license comes from the README and the GitHub sidebar.
- The excluded file named in docs/asset-policy.md (several forks inherit it) is not identified. It should be checked before porting.

## Which commits or files look worth porting?

### Takeaway
Ranked by fit with our bottlenecks:
1. Broadside-RT: thin lists, send thread, per-list refresh and 4 KiB page tracking (CPU about 21 ms).
2. playablegames-peppa: mimalloc and the BURY_ASIDE / FILL_TITLE / PORT_GUARD / SKIP_WC_BACK switches.
3. Riptide: its set of keys that cuts write-back to 1.2 MB per frame.
4. Broadside-RT's "pipelines from pieces" as a route to the dropped draws.
5. For VRAM, the budget and window keys from Victory-LowVRAM plus texture-room tuning, and Vice-Tay's Resizable BAR and descriptor reclamation.

### Cited Findings
- Thin lists (`VICTORY_THIN`), `VICTORY_SEND_THREAD`, one refresh per list instead of about 52k steps, per-4 KiB tracking and `VICTORY_CARD_STEPS`. — [Broadside-RT](https://github.com/Kemerd/Broadside-RT)
- mimalloc (-2 ms, ntdll 42-44% down to 32-34%) and the switches with measured deltas listed above. Peppa has 7 open PRs, so look in the PR and commit history. — [playablegames-peppa](https://github.com/Peppacodes/playablegames-peppa)
- Riptide: the write-back at 22.3 MB / 30.7 ms per frame versus 1.2 MB is the most specific number on CPU cost; the recipe is in docs/riptide-journal.md. Also `VICTORY_PORT_CONSTANTS` (estimated 8-12 ms). — [Riptide README](https://raw.githubusercontent.com/Nixitov/Riptide/main/README.md); [roadmap](https://raw.githubusercontent.com/Nixitov/Riptide/main/docs/riptide-roadmap.md)
- `VICTORY_VRAM_BUDGET_MB`, `VICTORY_WINDOW_KB/TAILS/GROW`, `VICTORY_LAZY_COMPARE_MB` and `VICTORY_TEXTURE_ROOM_PERCENT`. — [Victory-LowVRAM](https://github.com/SXM081115/Victory-LowVRAM)
- Descriptor-heap reclamation and Resizable BAR for shader-read windows. — [Vice-Tay](https://github.com/TaynanGT/Vice-Tay)
- Descriptor slot pool rework for NVIDIA. — [MemoryStack](https://github.com/Zeitad/VIctory-NVIDIA-MemoryStack)

### Inferences
- Many of these switches probably already exist in foxhound or VIctory-NVIDIA, since the forks share a base. Before porting, check whether Defeat-Hazard already has the switch and only needs a different value.
- This matches the "one change per switch" approach from our runs: each candidate already ships as a `VICTORY_*` switch.

### Gaps
- I have no direct links to specific commits; I did not open commit pages. Next step: /commits on Broadside-RT (256 commits) and Peppa's PRs.
- The numbers come from different hardware (5070/5080/5090 and X3D chips). None are on an RTX 3080 10 GB with an i7-12700F.
