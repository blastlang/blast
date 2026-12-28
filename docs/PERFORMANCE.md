# Measuring Blast performance

## Sensor classification

```sh
./blast bench telemetry --seed 2147483646 --max-ns 500
./blast bench telemetry --seed 2147483646 --repeat 16 --max-ns 1500 --json --raw
./blast bench telemetry --seed 2147483646 --row 4229 --max-ns 500
```

The [calculation](../bench/sensor.blast) checks sequence, elapsed time, temperature and rate of change. Five integers go in and one status comes out. The timed section excludes parsing, file access and printing. Each process validates 892,928 results. The [input generator](../bench/samples.blast) assigns the answers as it constructs valid samples, violations and exact boundaries. [Mutation checks](../tests/check-telemetry.sh) replace the calculation with constant success and separately reject a faulty cutoff.

- **Individual readings** include one calculation, optimization barriers and clock overhead. Each of 8,192 observations has a separate timer-only control. No baseline subtraction, outlier removal or retry changes the result. When the clock reads the same value twice, `--raw` retains 0 and the summary counts the reading as below resolution. A median below resolution appears as `null` in JSON.
- **Independent batches** average 8,192 changing inputs with one pair of clock reads. In **dependent batches**, the previous status affects the next index. Each mode has three warmups and 51 measured batches. Every output is checked, including warmups. The timed batches require zero managed allocations, buffer copies and change in live object count.
- **Hard sample limit** uses `--max-ns N`. One observation above the limit makes the command fail. `--repeat N` still reports all N runs. Use `--json --raw` for one JSON record per run, with each `sampleAndControlNs` pair ordered as measurement then control. `--row N` repeats one zero-based source row for the individual samples and leaves the full batch workload intact.
- **Percentile limits** use `--enforce`. Individual p95 and p99 limits are 100 and 250 ns. The independent and dependent batch p95 limits are 25 and 50 ns per operation. A passing percentile does not establish a maximum.

### Reproduce a million individual timings

```sh
work="$(mktemp -d)"
./blast bench telemetry --sweep "$work/samples" --max-ns 500
./blast bench/sweep.blast "$work/samples" 500
```

Choose a new directory. The first command builds one optimized executable and runs it 16 times per seed for eight seeds. It saves the raw pairs in per-seed JSON Lines files, stderr, process outcomes, source and binary digests, platform and toolchain details, and `summary.json`. With `--json` the command also prints that summary on stdout. A missed limit still produces the complete data and a failing status. The [report reader](../bench/sweep.blast) checks the timing counts, percentiles, maxima, corresponding inputs, control readings and exit statuses. Missing or inconsistent runs fail the check. The second command reads the saved measurements again. Supply the original limit and append `enforce` if the run used `--enforce`. This checks consistency, without authenticating a report from an untrusted source.

### Local measurements

On macOS arm64 with Apple Clang 21, `-O2` and the [Darwin monotonic clock](../library/llvm/platform/darwin.ll), 16 runs of each seed produced the following observations. Seeds were 1, 17, 42, 8192, 12345, 87654321, 90000003 and 2147483646. Timings include all interruptions during the interval. Apple’s [nanosecond clock API](https://github.com/apple-oss-distributions/Libc/blob/main/gen/clock_gettime.c) avoids splitting and recombining seconds and nanoseconds. This machine often reports increments of 41 or 42 ns.

Each row covers **1,048,576 individual calls** and as many controls. All four sets had a 42 ns classifier p99. The last two used the same executable digest. The requested limit only affects how a result is judged.

| Measurement | Above 500 ns | Above 1,500 ns | Below clock resolution | Maximum | Timer control maximum |
|---|---:|---:|---:|---:|---:|
| Initial eight seeds | 2 | 2 | 814,195 | 6,709 ns | 2,083 ns |
| After native async support | 0 | 0 | 800,237 | 333 ns | 167 ns |
| `--sweep` with a 500 ns limit | 1 | 0 | 829,664 | 1,291 ns | 208 ns |
| `--sweep` with a 1,500 ns limit | 0 | 0 | 834,279 | 250 ns | 1,292 ns |

The 500 ns sweep failed on seed 12345, run 15, row 3941. Repeating that row 8,192 times yielded a 42 ns maximum. On seed 2147483646 the two sweeps reached 125 and 250 ns respectively. The median of independent batch medians was about 1.93 ns/op in both sweeps and the dependent figure was about 2.14 ns/op.

The original 6,792 ns observation predates row tracking. Its exact input is unknown. The initial eight-seed run recorded 4,083 ns on seed 8192, row 4832 and 6,709 ns on seed 2147483646, row 4229. Repeating each row separately yielded a 42 ns maximum for each. Replays leave the original misses in the results.

In separate comparisons of compiler changes, the unchanged build had three readings over 500 ns across 3,932,160 calls. One reached 11,500 ns on seed 2147483646, row 2479. That input reached 83 ns in an 8,192-call replay. Neither the controls nor a replay can establish the cause of a particular delay. The [bounded build](BOUNDED.md) restricts the work in the source. Neither build guarantees a wall-clock deadline.

## File access

```sh
./blast bench files
./blast bench files --json
```

The [driver](../bench/run.sh) creates private temporary data, builds an optimized native [benchmark written in Blast](../bench/files.blast), runs it, and removes the data. It uses the same native compiler as ordinary programs.

| Operation | What the timer includes |
|---|---|
| `readText(path)` | Open, allocate, read through EOF, close and validate UTF-8. One prior read warms the filesystem cache. The complete string is checked after each measurement. |
| `loadTextFiles(paths)` | A single separate measurement of reading, validating and indexing 256 files of 4 KiB each. |
| `files[path]` | Hash a separately allocated path, check its contents against the stored key, retrieve the preloaded text, read a changing byte and accumulate it. |
| `files[index]` | Bounds-check the index, retrieve the preloaded text in the input order, read a changing byte and accumulate it. |

The input files were just written. These numbers do not predict uncached disk latency. A snapshot retains its initial bytes until the program releases it. An ordinary read observes later edits. Choose a snapshot explicitly when that behavior is useful.

```blast
import { loadTextFiles } from "std:fs";

const files = loadTextFiles(["examples/hello.blast", "examples/laps.blast"]);
print(files["examples/hello.blast"]);
print(files[1]);
```

A path lookup hashes the full key and may visit multiple occupied slots. A known integer index has constant-time addressing. Reading a whole file scales with its byte count. Scanning can return early with `fileContains`. Use `readRange(path, offset, count)` for an exact byte window.

### One local run

On a Darwin arm64 development host with Apple Clang 21 and `-O2`, one run with the native Blast compiler gave the following observations. These are local samples. Rerun the command on the target workload and hardware before setting a budget.

| Operation | Median | p95 |
|---|---:|---:|
| Warm 4 KiB read | 9,625 ns | 10,875 ns |
| Warm 4 MiB ASCII read | 153,833 ns | 162,542 ns |
| Warm 4 MiB mixed UTF-8 read | 827,208 ns | 890,917 ns |
| Snapshot by path, batch average | 5.84 ns/op | 6.15 ns/op |
| Snapshot by index, batch average | 1.73 ns/op | 1.80 ns/op |

Preloading the full 1 MiB corpus took 3,153,625 ns in that run. The [path index](../library/llvm/files.ll) reads complete eight-byte chunks and verifies candidate names byte for byte. For short keys it stays within the supplied bytes. [Independent filename checks](../tests/path-inputs.sh) include 200 names and 18,528 one-byte changes. Each lookup figure is the [median or nearest-rank p95](../bench/stats.blast) of 51 batch averages. Each batch runs 65,536 operations. This measures throughput with a hot working set. An individual call can take longer than these averages. Time is recorded in nanoseconds. The monotonic clock has platform-specific resolution.

### What keeps a broken reader from winning

- [Whole reads](../bench/read.blast) compare every byte against a separately constructed pattern. A wrong first read cannot become the expected output.
- Before timing, compare all 256 preloaded files against their original contents using both key types. For each of the three warm-ups and 51 timed batches per mode, compute an independent expected sum from the original pages with a different address recurrence. A substituted constant file index must fail.
- [The timed loop](../bench/lookup.blast) passes changing indexes through an optimization barrier. The control write to a shared list must produce one measured allocation and one copy. The lookup loop must leave the tracked allocation, copy and live-object counters unchanged. These counters cover the Blast runtime. They cannot observe every OS or third-party allocation.
- [File contract tests](../tests/check-files.sh) cover key collisions, invalid bytes, exact ranges, updates after preload and searches that straddle chunk boundaries.
