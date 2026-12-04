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
| Run 4 (`ab-pair/metal-02.json`, tuned preset + indexed `WRAPS`) | `metal` (`victory-d3d12`) | `180 / 60` | **`243.72 ms`** (`4.10 fps`) | **`266.05 ms`** (`3.76 fps`) | **`381.80` / `580.20 ms`** | `4,563.7` | `6,606.3 MB` | `3,858.4 MB` |
| Run 2 (`vine-metal-run2.json`) | `metal` (`victory-d3d12`) | `120 / 60` | `257.76 ms` (`3.88 fps`) | `261.47 ms` | `307.74 / 355.21 ms` | `4,558.0` | **`6,037.3 MB`** | `3,411.0 MB` |
| Run 3 (`ab-pair/metal-01.json`) | `metal` (`victory-d3d12`) | `180 / 60` | `285.41 ms` (`3.50 fps`) | `311.50 ms` | `462.92 / 574.84 ms` | `4,637.1` | `6,070.7 MB` | `3,670.2 MB` |
| Baseline (`ab-pair/d3d12-01.json`) | `d3d12` (`D3DMetal`) | `180 / 60` | `292.83 ms` (`3.41 fps`) | `303.54 ms` | `392.20 / 464.36 ms` | `4,594.1` | `7,045.3 MB` | `3,455.1 MB` |

### Key Observations

1. **Host prepare cut by `47.3%` (`ab-pair/metal-02.json` vs `ab-pair/metal-01.json`):** Adding an `O(log N)` bounded address index (`WrapTable`) in `victory-d3d12/src/memheap.rs`, tightening `schedule.rs` polling (`2 ms`) + configurable graphics wait budgets (`VICTORY_GRAPHICS_BUDGET_MS=20`), reducing `BTreeSet` churn in `watch.rs`, and enabling `VICTORY_GUARD_FAST=1`, `VICTORY_DESCRIPTOR_STORES=1`, `VICTORY_PIPELINE_AHEAD=1`, and `VICTORY_D3D12_COPY_ENCODERS=merge` in `vine-m5-metal.txt` lowered median frame time from `285.41 ms` (`3.50 fps`) to **`243.72 ms` (`4.10 fps`, `+17.1%`)** and cut host preparing from `103.2 ms` to **`54.4 ms`** (`heap views synced`: `35.2 -> 16.9 ms`, `refreshes`: `33.5 -> 18.6 ms`, `uploads`: `12.3 -> 4.1 ms`).
2. **`~974 MB` lower peak VRAM pressure under `VICTORY_HOST=metal`:** At identical 720p Series S settings (`12,124.2 MB` VRAM budget on 16 GB unified memory), `victory-d3d12` peaked at `6,037–6,606 MB` VRAM used against `7,045 MB` on `D3DMetal`.
3. **Settled phase breakdown (Run 3 warm tail vs `d3d12-01` tail):**
   - `VICTORY_HOST=metal` (`265.0–279.2 ms/frame`): preparing `66.2–69.8 ms` (copies `34.4–37.2 ms`, textures `11.3–14.9 ms`), GPU `147.0–154.9 ms`, copy-back `36.6–39.8 ms`.
   - `VICTORY_HOST=d3d12` (`296.6–338.4 ms/frame`): preparing `77.8–95.0 ms` (copies `37.6–44.2 ms`, textures `8.2–11.8 ms`), GPU `157.3–169.6 ms`, copy-back `45.3–56.4 ms`.
   - On consecutive back-to-back runs on a fanless MacBook Air chassis, early warm frames (`180` warmup) pull the average up when memory/thermal pressure settles, while settled tail frames run at **`3.6–4.1 fps`** on `VICTORY_HOST=metal` vs **`3.0–3.4 fps`** on `D3DMetal`.
4. **Persistent `MTLBinaryArchive` effect (`VICTORY_D3D12_PIPELINE_ARCHIVE`):**
   - Cold archive pass (Run 1, interrupted at frame `1258` while testing experimental `VICTORY_DESCRIPTOR_STORES=1` / `VICTORY_GUARD_FAST=1` / `VICTORY_PIPELINE_AHEAD=1` without `VICTORY_GUARD_LOOKUP=1`) compiled and saved `1,412` pipelines into `MTLBinaryArchive` shards (`~476 MB`). Enabling `VICTORY_GUARD_LOOKUP=1` resolved the stall completely.
   - Run 2 reused `1,673` pipelines (`0.62 ms` each) and compiled `986` (`547 ms` each).
   - Run 3 opened `10` archive shards in `1,268 ms`, served **`2,655` pipelines from archive (`0.62 ms` each)**, and compiled only `12` (`304 ms` each), eliminating pipeline-compile drops in settled world frames (`made 0.0 (0.0 ms)`).
5. **16 GB safety constraint:** Keep direct-memory flags (`VICTORY_DIRECT_MEMORY`, `VICTORY_PHYSICAL_TILES`) off in `vine-m5-metal.txt`, with `VICTORY_RAM_LOW=0.15`, `VICTORY_RAM_FREE=0.20`, `VICTORY_EVICT_HEAP_UAV=1`, and `VICTORY_SPILL_SHADERS=1`.

## Verified Test Suites (`VICTORY_HOST=metal`)

- `cargo test -p victory-gpu --lib`: `312 passed; 0 failed; 2 ignored`
- `sh tools/macos/test-switch-set.sh`: exit `0`
- `tools/macos/test-metal.sh victory-d3d12 --lib memheap`: `1 passed; 0 failed` (`0.01 s`)
- `tools/macos/test-metal.sh victory-dxgi --test present`: `6 passed; 0 failed`
- `tools/macos/test-metal.sh victory-d3d12 --test inplace`: `7 passed; 0 failed`
- `tools/macos/test-metal.sh victory-metal --test framegen`: `4 passed; 0 failed` (`6.55 s`)
- `tools/macos/test-metal.sh victory-gpu --lib host_backend`: `2 passed; 0 failed`
- `VICTORY_HOST=metal sh tools/macos/victory.sh gpu-check`: exit `0` (`Mesh shaders: supported`, `Shader model 6.6: supported`)
