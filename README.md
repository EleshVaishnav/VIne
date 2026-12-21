<h1 align="center">VIne</h1>

<p align="center">
VIne is a clean-room Win32 PE32+ / Direct3D 12-on-Metal compatibility runtime and shader translation layer for Apple Silicon.<br>
Focused on the direct Metal host route (<code>VICTORY_HOST=metal</code>: <code>victory-d3d12</code>, <code>victory-dxgi</code>, <code>victorymsc</code>, and <code>winemetal</code>) and 16 GB unified-memory tuning.
</p>

<p align="center">
<img alt="Apple Silicon M1 or newer" src="https://img.shields.io/badge/Apple%20Silicon-M1%2B-555555">
<img alt="macOS 15 or newer" src="https://img.shields.io/badge/macOS-15%2B-blue">
<img alt="GPL-3.0 licence" src="https://img.shields.io/badge/licence-GPL--3.0-lightgrey">
</p>

[![RepoRanker](https://reporanker.com/badge/EleshVaishnav/VIne)](https://reporanker.com/repos/EleshVaishnav/VIne)

<p align="center">
If you want to follow or contribute to the Apple Silicon runtime, please star the repo and read <a href="CONTRIBUTING.md">CONTRIBUTING.md</a>. Help is welcome at every level.
</p>

> [!IMPORTANT]
> **Runtime Status (`VICTORY_HOST=metal` & 16 GB Apple Silicon):** VIne executes x86-64 PE32+ / Direct3D 12.X workloads on Apple Silicon under Rosetta 2 and CrossOver Wine, with primary engineering focus on **`VICTORY_HOST=metal`** (`victory-d3d12` + `victory-dxgi` + `victorymsc` + `winemetal`) and persistent `MTLBinaryArchive` pipeline shards (`VICTORY_D3D12_PIPELINE_ARCHIVE`) to eliminate pipeline recompiles and reduce unified-memory pressure compared to D3DMetal.

## Subsystem Status

| Component | Role | Status on Apple Silicon |
| --- | --- | --- |
| Loader (`victory-loader`) | Maps x86-64 PE32+ executables, synthetic test workloads, and dependencies in-process | Works under Rosetta 2 |
| HLE Runtime (`victory-hle`) | Implements Direct3D 12.X memory, DirectStorage, file, audio, input, and networking APIs | Works under CrossOver Wine |
| Direct Metal Layer (`VICTORY_HOST=metal`) | Routes D3D12/DXGI through `victory-d3d12` (`d3d12.dll`), `victory-dxgi` (`dxgi.dll`), `victorymsc`, and `winemetal` | Works (primary focus) |
| D3DMetal Layer (`VICTORY_HOST=d3d12`) | Fallback desktop D3D12 route via Apple's Game Porting Toolkit (`D3DMetal.framework`) | Works |
| Shader Recompiler (`victory-shader`) | Translates RDNA2/GFX10 shaders to DXIL and Wave32-compatible Metal (`69/69` checks pass) | Works on Metal |
| Metal Test Suites | `victory-dxgi --test present`, `victory-d3d12 --test inplace`, `victory-metal --test framegen`, `victory-gpu` (`host_backend`) | Verified passing on `Mac17,3` |

## Hardware Benchmarks (`VICTORY_HOST=metal` vs `D3DMetal`)

Reproducible automated runs on `Mac17,3` (`Apple M5`, `8` GPU cores, `16 GB` unified memory, `macOS 26.4 (25E246)`), `--console series-s`, `1280x720`, `VICTORY_SET=vine-m5-metal`, `tools/macos/bench/stand-still.json` ([full report & methodology](docs/m5-air-metal.md)):

| Run | Host Backend | Warmup / Measured | Median Frame | Avg Frame | Avg Draws | Peak VRAM Used | Notes |
| --- | --- | --- | --- | --- | --- | --- | --- |
| `ab-pair/metal-06` (latest `main`, `0e4488c`) | `metal` (`victory-d3d12` + `useResidencySet:` + `MetalFX`) | `180 / 60` | **`206.89 ms`** (`4.83 fps`) | **`210.33 ms`** (`4.75 fps`) | `4,519.6` | `7,062.3 MB` | **`+41.5%` median FPS vs `D3DMetal`; `42.8 ms` CPU prepare (`heap views synced 11.9 ms`); `0` black / `0` OOM** |
| `ab-pair/metal-04` (`97adea8`) | `metal` (`victory-d3d12` + `MetalFX`) | `180 / 600` | `208.64 ms` (`4.79 fps`) | `215.21 ms` (`4.65 fps`) | `4,540.0` | `6,732.0 MB` | Sustained `600`-frame run; `-56.3%` CPU prepare (`45.1 ms`); `0` black / `0` OOM |
| `ab-pair/metal-02` | `metal` (`victory-d3d12`) | `180 / 60` | `243.72 ms` (`4.10 fps`) | `266.05 ms` (`3.76 fps`) | `4,563.7` | `6,606.3 MB` | `-47.3%` CPU prepare (`103.2 -> 54.4 ms`) |
| `vine-metal-run2` | `metal` (`victory-d3d12`) | `120 / 60` | `257.76 ms` (`3.88 fps`) | `261.47 ms` | `4,558.0` | **`6,037.3 MB`** | `0` black frames, `0` device removals |
| `ab-pair/metal-01` | `metal` (`victory-d3d12`) | `180 / 60` | `285.41 ms` (`3.50 fps`) | `311.50 ms` | `4,637.1` | `6,070.7 MB` | `2,655` `MTLBinaryArchive` hits (`0.62 ms` each) |
| `ab-pair/d3d12-01` | `d3d12` (`D3DMetal`) | `180 / 60` | `292.83 ms` (`3.41 fps`) | `303.54 ms` | `4,594.1` | `7,045.3 MB` | `~974 MB` higher peak VRAM vs `VICTORY_HOST=metal` |

> [!TIP]
> **Built for 16 GB Apple Silicon Macs too:** Unlike builds requiring `32–128 GB` unified memory, `VICTORY_SET=vine-m5-metal` runs cleanly inside a `16 GB` host memory envelope using Apple **`MTLFXTemporalScaler`** (`VICTORY_UPSCALER=7`, `VICTORY_METALFX=temporal`, ad-hoc signed Wine binaries), read-shared `VIEWS` / `BUFFER_VIEWS` locks, in-process App Nap suppression, bounded `WrapTable` span indexing (`O(log N)`), lockless `VICTORY_GUARD_FAST=1`, direct `VICTORY_DESCRIPTOR_STORES=1`, merged blit encoders, and `VICTORY_GRAPHICS_BUDGET_MS=20`. Independent second-Mac benchmarks (`M1`–`M5`, especially `24–64 GB` Pro/Max) are welcome in [#41](https://github.com/EleshVaishnav/VIne/issues/41)!

## How it works

VIne loads x86-64 Win32 / Direct3D 12.X PE32+ workloads under Rosetta 2 and Wine on macOS while implementing HLE runtime APIs, shader translation, and Direct3D 12-on-Metal translation in Rust:

- **Rosetta 2** executes x86-64 application instructions (including AVX2).
- **CrossOver Wine** supplies Win32 process/threading primitives.
- **Direct Metal Route (`VICTORY_HOST=metal`)** — VIne's primary focus: routes D3D12 and DXGI through `victory-d3d12` (`d3d12.dll`), `victory-dxgi` (`dxgi.dll`), Apple's Metal Shader Converter (`victorymsc`), and DXMT's `winemetal` straight to Metal, with persistent `MTLBinaryArchive` pipeline shards (`VICTORY_D3D12_PIPELINE_ARCHIVE`, enabled by default in `victory.sh` when `VICTORY_HOST=metal`).
- **D3DMetal (`VICTORY_HOST=d3d12`, fallback)** — Uses Apple's Game Porting Toolkit translation layer when `VICTORY_HOST=metal` is not active.

## Set it up

You need an Apple Silicon Mac (`M1` or newer) on `macOS 15` Sequoia or newer, [Homebrew](https://brew.sh), and about `15 GB` of free disk space.

**1. Get the code.**

```bash
git clone https://github.com/EleshVaishnav/VIne.git
cd VIne
```

**2. Apple Developer Tools.** Open [Apple Developer Downloads](https://developer.apple.com/download/all/?q=game%20porting%20toolkit), sign in with an Apple account, and place the **Game Porting Toolkit** `.dmg` (version `4.0 beta 3` or newer) and Apple's standalone **Metal Shader Converter** `.dmg` in `~/Downloads` without opening them (`setup.sh` extracts `D3DMetal.framework` and `victorymsc` dependencies automatically).

**3. Build with `VICTORY_HOST=metal` support.**

```bash
VICTORY_WINEMETAL=1 ./setup.sh
```

To rebuild `victorymsc` cleanly after pulling changes:

```bash
tools/macos/build-victorymsc.sh target/wine-cx
```

Verify both host routes (`tools/macos/vine.sh` wraps `tools/macos/victory.sh` cleanly):

```bash
tools/macos/vine.sh --version
VICTORY_HOST=metal tools/macos/vine.sh gpu-check
```

## Running workloads with `VICTORY_HOST=metal`

Point `game_dir` in `victory.toml` at your local test directory and launch a binary using VIne's 16 GB Apple Silicon `VICTORY_HOST=metal` preset (`tools/macos/sets/vine-m5-metal.txt`):

```bash
VICTORY_SET=vine-m5-metal tools/macos/vine.sh run --console series-s --execute <path-to-executable>
```

`victory.sh` automatically places `victory_d3d12.dll` (`d3d12.dll`) and `victory_dxgi.dll` (`dxgi.dll`), sets `WINEDLLOVERRIDES="d3d12,dxgi=n;d3d12core=b"`, and enables persistent `MTLBinaryArchive` shards at `~/Library/Caches/victory/metal-archives` (`VICTORY_D3D12_PIPELINE_ARCHIVE=0` to disable). See [docs/m5-air-metal.md](docs/m5-air-metal.md) for standalone `Mac17,3` benchmarks.

### Experimental far-layer skips

These optional switches omit selected shader pipelines cleanly for low-memory experiments. All are off by default (`0`).

| Switch | Layer |
| --- | --- |
| `VICTORY_SKIP_PROP_SLOD=1` | Prop SLOD |
| `VICTORY_SKIP_TERRAIN_SLOD=1` | Terrain SLOD |
| `VICTORY_SKIP_GRASS_IMPOSTERS=1` | Grass imposters/SLOD |
| `VICTORY_SKIP_DISTANT_LIGHTS=1` | Distant lights and emissive effects |
| `VICTORY_SKIP_PED_SLOD=1` | Character SLOD |
| `VICTORY_SKIP_WEAPON_SLOD=1` | Equipment SLOD |
| `VICTORY_SKIP_RIVER_SLOD=1` | Water SLOD |
| `VICTORY_SKIP_FAR_LAYERS=1` | Defaults all seven groups on; per-group switches can override |

See [Experimental far-layer skips](docs/far-layer-experiments.md) for usage and scope.

Set `VICTORY_WINDOW_SECONDARY=1` to open the output window on the only non-primary
display (requires two extended displays; otherwise hidden). With more than one extra display,
`VICTORY_WINDOW_SECONDARY=x,y` selects the display containing desktop coordinate `x,y`.
`VICTORY_WINDOW_MAX=WIDTHxHEIGHT` caps window dimensions without altering the render target.

For fullscreen on an external display, see [how to update or select the patched Wine build](docs/macos.md#fullscreen-on-external-displays).

## Running the tests

These commands run the native macOS suite, the Wine D3DMetal suite, and VIne's `VICTORY_HOST=metal` DLL suites (`zsh` required for `test-metal.sh`):

```bash
cargo test --workspace
WINEDLLOVERRIDES="d3d12,d3d12core,dxgi=b" tools/macos/test-wine.sh --workspace --no-fail-fast
tools/macos/test-metal.sh victory-dxgi --test present
tools/macos/test-metal.sh victory-d3d12 --test inplace
tools/macos/test-metal.sh victory-metal --test framegen
```

## Help test on your Mac

The project needs test results from as many Macs as possible. The [Mac test fleet](docs/fleet.md) runs synthetic test suites on your Mac and reports pass/fail counts to this repository without any third-party binaries. Paste this into an AI coding agent on your Mac, such as Claude Code, Codex or Cursor:

```text
Read https://raw.githubusercontent.com/EleshVaishnav/VIne/main/docs/fleet-join.md and follow it to help test VIne on my Mac. Ask me once before installing or posting anything, then keep going until I say stop.
```

Please read [docs/fleet-legal.md](docs/fleet-legal.md) first. You can also run the fleet by hand with `tools/fleet/fleet.sh`.

## Debugging switches

These require a diagnostics build (`VICTORY_DIAGNOSTICS=1 tools/macos/victory.sh ...`) for profiling and fault isolation.

A diagnostics build also logs one bounded line per submission that refreshes mapped target memory: the total range count and bytes, then the eight largest ranges' target start/length and host GPU address. It logs no memory contents. A batch combines requests from several lists, view heaps and page tables, so a range is not attributed to an individual descriptor or view.

| Variable | What it does |
| --- | --- |
| `VICTORY_STACKS=<seconds>,...` | Prints every thread's stack at those times after start. |
| `VICTORY_STACKS_FILE=<path>` | Writes those dumps to a file without taking locks, for freezes. |
| `VICTORY_SKIP_BINK=1` or `=all` | Skips Bink video playback. `1` skips non-looping clips, and `all` skips looping clips as well. |
| `VICTORY_SKIP_TITLE_INT3=<rva>,...` | Steps over `int3` traps at those hex RVAs and logs each one. Every other trap still stops execution. |
| `VICTORY_GPU_TIMING=1` | Submits and times each GPU list on its own. |
| `VICTORY_GPU_TIMING_CUTS=sweep` | GPU time per pipeline on a Mac, where GPU timestamps read 0: a few pipelines at a time get host lists of their own, timed by the clock, round all of them in a few minutes. `=<hash>,...` times the pipelines of those shaders only. Diagnostics builds. |

### Every variable

The on/off switches below (`...=1`) are off when unset or set to `0`.
The two [graphics experiments](docs/graphics-experiments.md) also work in
ordinary release builds and require an explicit `1`; no diagnostics build is needed for them.

| Variable | Effect |
|----------|--------|
| `VICTORY_LOG=<target>=debug,...` | debug and trace output |
| `VICTORY_STACKS=20,60` | every thread's stack at those seconds |
| `VICTORY_WATCH=<rva>,...` | logs a title u32 when it changes |
| `VICTORY_POKE=<rva>:<byte>,...` | writes a title byte twice a second (a hang watchdog's tick, say) |
| `VICTORY_KEYS=30:Enter,35:X,2-120/1:Down` | presses keys at those seconds, focus or not: `<from>-<to>:<key>` holds the key that whole time, `/<every>[+<hold>]:<key>` presses it again every `<every>` seconds (each press `<hold>` long, 0.2 s by default, bounds in front, e.g. `2-200/3+2.5:Enter`); times are seconds, scientific notation included (`1e-3:Enter`) |
| `VICTORY_KEYS_FILE=<path>` | one key name per line, each pressed 0.2 s once its line is newline-terminated, in order (`Add-Content <path> Enter`) |
| `VICTORY_FRAME_HZ=60` | tests a 60 Hz frame interval for the runtime's flip events |
| `VICTORY_CRASH_BREAKPOINTS=1` | appends first-chance breakpoints to `crashes.log`, including ones a handler may recover from |
| `VICTORY_CRASH_SAVE=<rva>:<len>,...` | saves title memory to the cache folder on a crash |
| `VICTORY_CAPTURE=<dir>` | saves presented frames (powers of two, or `VICTORY_CAPTURE_FRAMES=<list>`) |
| `VICTORY_DUMP_TARGETS=1` | with the two above, saves every render target of those frames |
| `VICTORY_PRESENT_TEST=1` | presents a solid magenta frame instead of the target frame, checking the swap chain and window without workload rendering |
| `VICTORY_CAPTURE_WORLD=<list>` | with `VICTORY_CAPTURE`, also saves (and with `VICTORY_DUMP_TARGETS` dumps) the frames at these offsets from the first frame that ran 500 draws (the scene's first; its number depends on how fast the target loaded) |
| `VICTORY_DUMP_WRITERS=<hash>,...` | with the two above, also the textures a pipeline containing a listed shader hash writes, the first frame it runs, and for its buffers a log line (dwords changed, dwords not zero) |
| `VICTORY_PEEK=<hex address>[:<bytes>],...` | in listed frames, those bytes of title memory logged after each submission. Listed frames also log targets of 16 texels or fewer as values, each table view's view words and whether its host slot is null, the host copy of every buffer of 64 bytes or fewer a draw reads (at submission and after its list), and each 1D or 3D texture a dispatch writes, read back right after it |
| `VICTORY_D3D12_DEBUG=1` | host debug layer |
| `VICTORY_D3D12_GBV=1` | with the above, GPU-based validation (bad descriptor use reported, not faulted; slow) |
| `VICTORY_D3D12_DRED=1` | on a GPU failure, the allocation hit and the commands in flight |
| `VICTORY_HIDRAW=1` | Keeps Wine's raw HID path for controllers. By default `victory.sh` sets `DisableHidraw=1` in the prefix once, so DualSense Bluetooth input routes via SDL cleanly. |
| `VICTORY_NO_DRAWS=1` | Makes no host pipeline and translates no shader, so every draw and dispatch is dropped and the output stays black while CPU/streaming/memory run normally, isolating host overhead. |
| `VICTORY_GUARD_LOOKUP=1` | Caps a hash-table lookup at RVA `0x50eb750` after 4 million passes to prevent spin-loop hangs under Rosetta when target bytes match. |
| `VICTORY_TIME_STEP_MAX=<seconds>` | Raises the clamped frame delta step cap up to `<seconds>` (`0.25` typical) when frames run slower than 15 fps. |
| `VICTORY_MAPDATA_BUDGET=<k>` | Multiplies the per-frame map-piece placement budget for slower Rosetta timings. |
| `VICTORY_SHADER_ARENA_420MIB=1` | Experimental: forces the shader-context arena capacity request from its 900/420 MiB selection to 420 MiB. Actual RAM savings and capacity sufficiency are unverified. Known original build and instruction signatures checked; changes only mapped code. Works in release builds. |
| `VICTORY_SUPPRESS_LIGHT_SHADOW_BITS=1` | Experimental: skips setting mask `0x140` in one light-property reader. Global shadow coverage is unverified; this is not flat lighting. Known original build and instruction signatures checked; changes only mapped code. Works in release builds. |
| `VICTORY_SKIP_PIPELINES=<hash>,...` | skip host pipeline creation and omit draws and dispatches, including indirect ones, when the pipeline contains a listed 16-digit shader hash |
| `VICTORY_GPU_TIMING=1` | with the above, each list of a submission run and timed on its own; slow lists logged with their slowest commands; a device removal names the list it happened in and lists all its commands |
| `VICTORY_GPU_TIMING_CUTS=sweep` | GPU time per pipeline without GPU timestamps (D3DMetal reads them all as 0): turns `VICTORY_GPU_TIMING` on, and a title list goes on in a fresh host list around the draws and dispatches of a few pipelines at a time, so each such list runs one pipeline and its wall time is that pipeline's; everything else stays together and the frame keeps its shape. `sweep` (or `sweep:<n>`, 16 by default) takes `n` at a time of the pipelines the title is drawing with, in the order it first drew with them, and moves on after every frame-rate line, so standing still for a few minutes times every pipeline of the scene; `<hash>,...` (16-digit shader hashes) takes the pipelines with a listed shader, for as long as the run lasts. Every frame-rate line is followed by `GPU wall time by pipeline`: lists and ms a frame, the lists' floor (tenth percentile, what an empty list costs), how far the sweep is, then the pipelines, each per frame it had lists in: ms, ms above the floor, lists, commands, and those frames |
| `VICTORY_TRACE_SHADERS=<hash>,...` | with `VICTORY_D3D12_DRED`, every draw and dispatch of a listed shader logged with what it binds (user data, heap slots, root views and their first dwords; the first 500, and all of them in listed capture frames); the records of its indirect executions are read back and logged in every frame (records with work, the first four, the frame) |
| `VICTORY_D3D12_WARP=1` | host device on the software adapter (slow; cannot reset the driver) |
| `VICTORY_RELEASE_COPIES=0` | disables releasing idle host copies of title memory under unified-memory pressure (enabled by default) |
| `VICTORY_PIPELINE_LOG=<file>` | a line per title pipeline created (key, shaders, state), first used, and made or loaded (library name); `translate --cache --pipelines` writes the last kind too |
| `VICTORY_PREBUILD_KEYS=<file>` | `translate --cache --pipelines` makes nothing and lists each pack record's key, shaders and state (or why it is skipped) |
| `VICTORY_SHADER_LOOP_LIMIT=<n>` | translated shader loops stop after `n` iterations per lane instead of 2^20 (own shader cache entries); if a lower `n` makes world frames much faster, loops hitting the limit are what makes them slow |
| `VICTORY_LITERAL_HALVES=0` | disable the literal translation retry for 64-thread wave64 compute shaders on 32-lane hosts (separate shader cache entries) |
| `VICTORY_AUDIO_CAPTURE=<file.wav>` | records what the title plays (our process only) |
| `VICTORY_XMA_DUMP=<dir>` | saves the first 32 XMA voices' context and input |

`VICTORY_KEYS` and `VICTORY_KEYS_FILE` work in ordinary Windows builds, no diagnostics needed: they press keys on the keyboard device and, through it, on the keyboard's stand-in pad. Injecting them into a connected XInput pad instead requires a diagnostics build.

## Where things are

| Path | What it holds |
| --- | --- |
| `setup.sh` | The one-step setup |
| `tools/macos/` | The Wine build, the library build, the launchers (`vine.sh` / `victory.sh`), and test runners |
| `tools/fleet/` | The Mac test fleet: the worker, the issue queue and its tests ([docs/fleet.md](docs/fleet.md)) |
| `docs/macos.md` | The macOS runtime engineering notes, issues solved, and switch reference |
| `crates/` | VIne's runtime: loader, console runtime, GPU layer, shader recompiler and formats |
| `docs/architecture.md` | How the runtime is structured internally |

The code is almost all Rust (~286,000 lines, 98% of the repository), alongside shell tooling (`setup.sh`, `tools/macos/`, `tools/fleet/`, verified via `tools/fleet/test.sh`) and internal HLSL helper shaders.

The HLSL snippets run on the host GPU, which Rust cannot compile directly. VIne translates target DXBC/GFX10 shaders into DXIL from Rust, alongside a small set of internal HLSL helpers (indirect argument clamping in `crates/victory-gpu/src/indirect-clamp.hlsl`, plane compositing, ambient estimation, and synthetic test shaders).

## Acknowledgement

This project builds on clean-room open-source Direct3D 12.X / Win32 PE32+ compatibility research. VIne extends the macOS runtime with 16 GB Apple Silicon tuning, direct `VICTORY_HOST=metal` (`victory-d3d12`, `victory-dxgi`, `victorymsc`, `winemetal`) presets, persistent `MTLBinaryArchive` shard defaults, and standalone M5 hardware benchmarks. Licensed under GPL-3.0.

Thanks also go to CodeWeavers for publishing CrossOver's source, to the Wine project, and to Apple for the Game Porting Toolkit.

## Legal

This project is an independent clean-room compatibility and graphics-translation research effort, not affiliated with or endorsed by Microsoft or Apple. This repository contains source code and synthetic test fixtures only—no third-party binaries, keys, or proprietary assets are included or distributed. It is designed for testing synthetic harnesses and user-owned local Win32 PE32+ binaries; Apple's developer frameworks are obtained separately under Apple's terms.

The code is licensed under the [GNU General Public License v3.0](LICENSE).
