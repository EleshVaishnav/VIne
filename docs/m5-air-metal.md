# Apple M5 (16 GB) `VICTORY_HOST=metal` Hardware Notes

Reproducible hardware measurements on a fanless Apple Silicon 16 GB machine running VIne's direct D3D12-on-Metal host route (`VICTORY_HOST=metal`: `victory-d3d12` + `victory-dxgi` + `victorymsc` + `winemetal`, bypassing D3DMetal) compared against D3DMetal (`VICTORY_HOST=d3d12`) under identical switches (`tools/macos/sets/vine-m5-metal.txt`).

## Hardware & Build Configuration

| Field | Value |
| --- | --- |
| Machine | `Mac17,3` (Apple M5, 8 GPU cores, 16 GB unified memory) |
| OS | `macOS 26.4 (25E246)` |
| Branch / State | `main` (`VICTORY_HOST=metal` + `MTLBinaryArchive` runtime) |
| Profile / Output | `--console series-s`, `VICTORY_OUTPUT=1280x720`, `VICTORY_UPSCALER=6` |
| Input script | `tools/macos/bench/stand-still.json` (`input_script_sha256`: `bb0d15bcbbaa69d7fb51de6a017437cf69cec478ba629e45a5ec904671e20a23`) |
| Preset | `VICTORY_SET=vine-m5-metal` ([tools/macos/sets/vine-m5-metal.txt](../tools/macos/sets/vine-m5-metal.txt)) |

Whereas `VICTORY_GPU_BACKEND=metal` (`crates/victory-gpu/src/metal.rs`) is the separate trait-backend scaffold not yet executing command lists end-to-end, `VICTORY_HOST=metal` executes the full `victory-d3d12` + `victory-dxgi` + `victorymsc` + `winemetal` stack end-to-end, where `victory_gpu::host` verifies exported `victory-d3d12` hooks and logs:

```text
INFO victory_gpu::host: VICTORY_HOST=metal routes D3D12 calls through victory-d3d12 on Metal env="VICTORY_HOST" requested="metal" route="victory-d3d12"
INFO victory_gpu::host: selected host GPU backend backend="metal"
```

## Reproducing the Runs

Benchmark outputs and logs were written outside the repository under `~/Library/Caches/victory-bench/`:

```bash
# Direct Metal route (VICTORY_HOST=metal + persistent MTLBinaryArchive shards)
VICTORY_SET=vine-m5-metal \
VICTORY_SKIP_BINK=1 \
VICTORY_SILENT_AUDIO=1 \
VICTORY_KEYS='2-300/1:Enter' \
VICTORY_INPUT_REPLAY=tools/macos/bench/stand-still.json \
VICTORY_BENCH_WARMUP=180 \
VICTORY_BENCH_EXIT_FRAMES=60 \
VICTORY_BENCH_OUT="$HOME/Library/Caches/victory-bench/ab-pair/metal-01.json" \
tools/macos/victory.sh run --console series-s --execute <path-to-executable>

# Matched D3DMetal baseline (same switch set with VICTORY_HOST=d3d12 override)
VICTORY_HOST=d3d12 \
VICTORY_SET=vine-m5-metal \
VICTORY_SKIP_BINK=1 \
VICTORY_SILENT_AUDIO=1 \
VICTORY_KEYS='2-300/1:Enter' \
VICTORY_INPUT_REPLAY=tools/macos/bench/stand-still.json \
VICTORY_BENCH_WARMUP=180 \
VICTORY_BENCH_EXIT_FRAMES=60 \
VICTORY_BENCH_OUT="$HOME/Library/Caches/victory-bench/ab-pair/d3d12-01.json" \
tools/macos/victory.sh run --console series-s --execute <path-to-executable>
```

## Measured Frame-Time & Memory Results

All runs below recorded `zero_draw_world_frames: 0`, `black_frames: 0`, and `device_removed: false` with `stand-still.json` in the opening area at `~4,558–4,637` average draws per frame.

| Run | Host Backend | Warmup / Measured | Median Frame | Avg Frame | p95 / p99 Frame | Avg Draws | Peak VRAM Used | Peak Working Set |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Run 6 (`ab-pair/metal-06.json`, `useResidencySet:` + 8-entry `HullCache`, `0e4488c`) | `metal` (`victory-d3d12`) | `180 / 60` | **`206.89 ms`** (`4.83 fps`) | **`210.33 ms`** (`4.75 fps`) | **`241.02` / `258.28 ms`** | `4,519.6` | `7,062.3 MB` | `5,010.5 MB` |
| Run 5 (`ab-pair/metal-04.json`, `MetalFX` Temporal + `VIEWS` `RwLock` + App Nap) | `metal` (`victory-d3d12`) | `180 / 600` | `208.64 ms` (`4.79 fps`) | `215.21 ms` (`4.65 fps`) | `268.96` / `309.12 ms` | `4,540.0` | `6,732.0 MB` | `5,254.0 MB` |
| Run 4 (`ab-pair/metal-02.json`, tuned preset + indexed `WRAPS`) | `metal` (`victory-d3d12`) | `180 / 60` | `243.72 ms` (`4.10 fps`) | `266.05 ms` (`3.76 fps`) | `381.80` / `580.20 ms` | `4,563.7` | `6,606.3 MB` | `3,858.4 MB` |
| Run 2 (`vine-metal-run2.json`) | `metal` (`victory-d3d12`) | `120 / 60` | `257.76 ms` (`3.88 fps`) | `261.47 ms` | `307.74 / 355.21 ms` | `4,558.0` | **`6,037.3 MB`** | `3,411.0 MB` |
| Run 3 (`ab-pair/metal-01.json`) | `metal` (`victory-d3d12`) | `180 / 60` | `285.41 ms` (`3.50 fps`) | `311.50 ms` | `462.92 / 574.84 ms` | `4,637.1` | `6,070.7 MB` | `3,670.2 MB` |
| Baseline (`ab-pair/d3d12-01.json`) | `d3d12` (`D3DMetal`) | `180 / 60` | `292.83 ms` (`3.41 fps`) | `303.54 ms` | `392.20 / 464.36 ms` | `4,594.1` | `7,045.3 MB` | `3,455.1 MB` |

### Key Observations

1. **Per-command-buffer `useResidencySet:` + 8-entry `HullCache` (`ab-pair/metal-06.json`, `0e4488c`):** Binding residency sets per command buffer (`[MTLCommandBuffer useResidencySet:]`) instead of queue-wide `addResidencySet:` alongside the 8-entry associative `HullCache` and small-batch `resolve_views` fast path improved M5 performance to **`206.89 ms` median (`4.83 fps`)** and **`210.33 ms` average (`4.75 fps`, `3.61 fps` 1% low, `3.80 fps` 5% low, `p95: 241.02 ms`, `p99: 258.28 ms`)**, cutting `heap views synced` to **`11.9 ms`** (`-15.6%` vs `14.1 ms`), `host preparing` to **`42.8 ms`**, and `host GPU idle before them` to **`74.0 ms`** (`0` black frames, `0` device removals).
2. **`MetalFX` Temporal + Read-Shared View Caching + App Nap (`ab-pair/metal-04.json` vs `ab-pair/metal-01.json`):** Switching `vine-m5-metal.txt` to Apple's hardware **`MTLFXTemporalScaler`** (`VICTORY_UPSCALER=7`, `VICTORY_METALFX=temporal` with automatic ad-hoc Wine binary signing in `tools/macos/victory.sh`), converting `VIEWS` / `BUFFER_VIEWS` in `victory-d3d12/src/textures.rs` from exclusive `Mutex` to read-shared `RwLock`, and adding in-process `NSProcessInfo` App Nap suppression in `victorymsc-unix` pushed sustained `600`-frame performance to **`208.64 ms` median (`4.79 fps`)** and **`215.21 ms` average (`4.65 fps`, `+44.8%` avg FPS over `metal-01`, `+40.5%` median FPS over `D3DMetal`)**. Host preparing dropped **`-56.3%`** (`103.2 ms -> 45.1 ms`), with `0` black frames, `0` OOMs, and `0` device removals across all `600` measured world frames (`2.79 fps` 1% low, `3.33 fps` 5% low).
2. **Host prepare cut by `47.3%` (`ab-pair/metal-02.json` vs `ab-pair/metal-01.json`):** Adding an `O(log N)` bounded address index (`WrapTable`) in `victory-d3d12/src/memheap.rs`, tightening `schedule.rs` polling (`2 ms`) + configurable graphics wait budgets (`VICTORY_GRAPHICS_BUDGET_MS=20`), reducing `BTreeSet` churn in `watch.rs`, and enabling `VICTORY_GUARD_FAST=1`, `VICTORY_DESCRIPTOR_STORES=1`, `VICTORY_PIPELINE_AHEAD=1`, and `VICTORY_D3D12_COPY_ENCODERS=merge` in `vine-m5-metal.txt` lowered median frame time from `285.41 ms` (`3.50 fps`) to `243.72 ms` (`4.10 fps`, `+17.1%`) and cut host preparing from `103.2 ms` to `54.4 ms` (`heap views synced`: `35.2 -> 16.9 ms`, `refreshes`: `33.5 -> 18.6 ms`, `uploads`: `12.3 -> 4.1 ms`).
3. **`~313–974 MB` lower peak VRAM pressure under `VICTORY_HOST=metal`:** At identical 720p Series S settings (`12,124.2 MB` VRAM budget on 16 GB unified memory), `victory-d3d12` peaked at `6,037–6,732 MB` VRAM used against `7,045 MB` on `D3DMetal`.
4. **Settled phase breakdown (`metal-04` warm tail vs `metal-01` & `d3d12-01`):**
   - `VICTORY_HOST=metal` + `MetalFX` (`200.2–202.2 ms/frame`): preparing `45.1 ms` (`heap views synced 14.1 ms`, `refreshes 14.0 ms`, `list steps 5.8 ms`, `uploads 5.0 ms`), GPU `98.6–108.4 ms`.
   - Earlier `VICTORY_HOST=metal` (`265.0–279.2 ms/frame`): preparing `66.2–69.8 ms` (copies `34.4–37.2 ms`, textures `11.3–14.9 ms`), GPU `147.0–154.9 ms`, copy-back `36.6–39.8 ms`.
   - `VICTORY_HOST=d3d12` (`296.6–338.4 ms/frame`): preparing `77.8–95.0 ms` (copies `37.6–44.2 ms`, textures `8.2–11.8 ms`), GPU `157.3–169.6 ms`, copy-back `45.3–56.4 ms`.
5. **Persistent `MTLBinaryArchive` effect (`VICTORY_D3D12_PIPELINE_ARCHIVE`):**
   - Cold archive pass (Run 1, interrupted at frame `1258` while testing experimental `VICTORY_DESCRIPTOR_STORES=1` / `VICTORY_GUARD_FAST=1` / `VICTORY_PIPELINE_AHEAD=1` without `VICTORY_GUARD_LOOKUP=1`) compiled and saved `1,412` pipelines into `MTLBinaryArchive` shards (`~476 MB`). Enabling `VICTORY_GUARD_LOOKUP=1` resolved the stall completely.
   - Run 2 reused `1,673` pipelines (`0.62 ms` each) and compiled `986` (`547 ms` each).
   - Run 3 opened `10` archive shards in `1,268 ms`, served **`2,655` pipelines from archive (`0.62 ms` each)**, and compiled only `12` (`304 ms` each), eliminating pipeline-compile drops in settled world frames (`made 0.0 (0.0 ms)`).
6. **16 GB safety constraint:** Keep direct-memory flags (`VICTORY_DIRECT_MEMORY`, `VICTORY_PHYSICAL_TILES`, `VICTORY_ALIAS_BUFFERS`, `VICTORY_HEAP_WORKER`, `VICTORY_GPU_HEAPS`) off in `vine-m5-metal.txt`, with `VICTORY_RAM_LOW=0.15`, `VICTORY_RAM_FREE=0.20`, `VICTORY_EVICT_HEAP_UAV=1`, and `VICTORY_SPILL_SHADERS=1`.

## Verified Test Suites (`VICTORY_HOST=metal`)

- `cargo test -p victory-gpu --lib`: `312 passed; 0 failed; 2 ignored`
- `sh tools/macos/test-switch-set.sh`: exit `0`
- `tools/macos/test-metal.sh victory-d3d12 --lib memheap`: `1 passed; 0 failed` (`0.01 s`)
- `tools/macos/test-metal.sh victory-dxgi --test present`: `6 passed; 0 failed`
- `tools/macos/test-metal.sh victory-d3d12 --test inplace`: `7 passed; 0 failed`
- `tools/macos/test-metal.sh victory-metal --test framegen`: `4 passed; 0 failed` (`6.55 s`)
- `tools/macos/test-metal.sh victory-gpu --lib host_backend`: `2 passed; 0 failed`
- `VICTORY_HOST=metal sh tools/macos/victory.sh gpu-check`: exit `0` (`Mesh shaders: supported`, `Shader model 6.6: supported`)
