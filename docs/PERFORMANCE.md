# Measuring Blast performance

## Checked integer workloads

```sh
./blast bench kernels
work="$(mktemp -d)"
./blast bench kernels --json --record "$work/native"
./blast bench/check-kernels.blast --json blast < "$work/native/blast.samples"
```

The [workload](../bench/kernels.blast) reads a seed at runtime. Each of six processes creates three lists of 262,144 signed 64-bit integers. It performs three warmups and 15 recorded samples per task. A sample times the calculation and one result barrier. Setup, formatting, printing and validation are outside those intervals. Every row, including warmups, must agree with the [independent checks](../bench/check-kernels.blast).

| Task | Work per timed sample | Independent check |
|---|---|---|
| Generate | One million steps of a multiplicative recurrence modulo 2,147,483,647 | Apply the million-step multiplier 1,263,606,197 once to the initial state. |
| Scan | Sum readings in a changing half-open interval over 262,144 elements | An odd stride visits each 16-bit value four times. Sum the selected arithmetic progression. |
| Follow | Perform 524,287 dependent, bounds-checked list accesses | The next position after the answer must equal the starting position. The permutation has one cycle of length 262,144. |
| Update | Multiply each of 262,144 values by three, add a changing increment in place and sum | Update the aggregate from its previous value and the count. |

### Compare native programs

The Blast workload and checker run on their own. For a three-language comparison, supply installed `rustc` and `blood` commands, or set `RUSTC` and `BLOOD` to absolute paths. The [runner](../bench/kernels.sh) reads the original [comparison programs](https://github.com/blastlang/blast/tree/454962412cc16a7e6c4772e2d7577d3e143ba4e6/bench/reference) from local Git history. It checks each file against its recorded digest and builds both programs offline in a temporary directory.

```sh
work="$(mktemp -d)"
./blast bench kernels --compare "$work/runs" --json
cat "$work/runs/environment.txt"
cat "$work/runs/order.txt"
```

For a shallow checkout or standalone distribution, export the three files once in a full checkout. Copy that directory to the machine running the comparison and set `BLAST_KERNEL_REFERENCES` to its location. The runner checks an explicit directory even when local Git history is available.

```sh
refs="$(mktemp -d)"
git archive 454962412cc16a7e6c4772e2d7577d3e143ba4e6:bench/reference | tar -x -C "$refs"
export BLAST_KERNEL_REFERENCES="$refs"
```

Each seed runs once per language. The six seeds in order are 1, 17, 65521, 90000003, 12345 and 2147483600. The runner uses all six permutations of the language order. Each `.samples` file retains the seed, minimum positive increment observed in 10,000 clock reads, sample number, four result and nanosecond pairs, and whole-process peak RSS in bytes. A clock step or RSS reported as 0 means the measurement was unavailable. Timed zeroes stay in the sample count and can be below clock resolution.

The [process monitor](../bench/run-kernel.blast) appends a `usage` row for each job. Its columns are the reported clock resolution in nanoseconds, user and system CPU time in microseconds, instructions, cycles and estimated energy in nanojoules. Each job includes launch, list construction, warmups, all timed samples, printing and exit. Compilation and validation run separately. Peak RSS and CPU time come from `wait4`. On macOS the runner also reads the child's `RUSAGE_INFO_V6` counters before reaping it. Missing counters appear as `-` in the recording and `null` in JSON. The [checker](../bench/check-kernels.blast) accepts older recordings without `usage` and rejects incomplete sets of readings.

The `perItemPs` values divide elapsed batch time by the item count and convert nanoseconds to picoseconds before rounding. This measures throughput. The clock still times whole batches. Independent operations can overlap, while each link in Follow depends on the preceding read. Compare the slowest batch as well as the mean, and use the same inputs and build flags across runs.

### Starting measurements

The compiler at `b09c8e9` ran on an Apple M4 Max, macOS 27.2.1 arm64. The host clock reported 42 ns resolution and the smallest observed increment was 41 ns in all 18 processes. Blast used native code with Apple Clang 21 for the runtime (`-std=c11 -O2 -fno-strict-aliasing`) and managed memory accounting disabled. Rust 1.100.1 used `--edition=2021 -C opt-level=3 -C overflow-checks=yes`. [Blood 0.0.26](https://github.com/anomalyco/blood/releases/tag/v0.0.26) used `build --offline --release --opt 3` with its default checked arithmetic.

Each time is **mean / slowest** in microseconds over 90 measured samples. RSS is mean / largest in bytes over six processes. All three implementations passed all 432 result checks. No recorded duration was zero.

| Workload | Blast | Rust | Blood |
|---|---:|---:|---:|
| Generate | 4,224.35 / 4,316.25 | 3,081.55 / 3,119.46 | 3,082.02 / 3,137.83 |
| Scan | 247.59 / 390.17 | 89.74 / 94.71 | 89.51 / 96.83 |
| Follow | 4,110.62 / 5,281.92 | 3,702.00 / 4,511.54 | 3,725.70 / 4,523.33 |
| Update | 448.75 / 476.54 | 108.61 / 142.92 | 113.12 / 144.42 |
| Peak RSS | 10,600,448 / 10,600,448 | 8,388,608 / 8,388,608 | 8,421,376 / 8,421,376 |

Blast took the most time on all four tasks in this run. The largest gap was the in-place update. These small, single-threaded loops measure a narrow part of a language implementation. They leave I/O, startup cost, large applications and other CPU families unmeasured.

### Keeping loop variables in registers

This run used the same host, versions, build options, inputs and check counts as the starting measurements. The clock again reported 42 ns resolution with a 41 ns minimum step in all processes. The [allocator](../compiler/src/codegen/allocation.blast) kept private one-word locals in registers across loop iterations when space allowed. Taking a mutable reference still required a stable address. Half-open range loops could advance without checking for a final closed endpoint.

| Workload | Blast | Rust | Blood |
|---|---:|---:|---:|
| Generate | 3,727.86 / 4,587.42 | 2,739.34 / 4,205.25 | 2,805.63 / 3,957.25 |
| Scan | 125.91 / 157.83 | 80.41 / 124.42 | 80.52 / 108.88 |
| Follow | 3,367.94 / 4,614.42 | 3,087.52 / 4,504.96 | 3,198.40 / 4,273.42 |
| Update | 120.63 / 145.29 | 103.87 / 138.71 | 98.62 / 135.08 |
| Peak RSS | 8,366,763 / 8,372,224 | 8,388,608 / 8,388,608 | 8,421,376 / 8,421,376 |

Times show mean / slowest in microseconds for 90 measured samples. RSS shows mean / largest in bytes for six processes, rounded to whole bytes. All answers matched and all times were positive. Rust and Blood also ran faster on several workloads in this session. Compare languages within a run. The average Blast update went from about four times the Rust time in the starting measurements to 1.16 times here. The small differences in RSS between languages are close to the size of a few memory pages.

### Fixed divisors and indexed loops

At `46bdc95` the compiler could lower [constant remainders](../compiler/src/codegen/division.blast) with multiplication and shifts. It could also fold a [single-use address](../compiler/src/codegen/allocation.blast) into a load. This run includes both changes and the intervening compiler work. It does not isolate the effect of any one edit.

The six seeds and four workloads above ran on the same Apple M4 Max, macOS 27.2.1 arm64. Blast used native output, Apple Clang 21 with `-std=c11 -O2 -fno-strict-aliasing` for the runtime and managed accounting disabled. Rust 1.100.1 used `--edition=2021 -C opt-level=3 -C overflow-checks=yes`. Blood 0.0.26 used `build --offline --release --opt 3`. The clock reported 42 ns resolution with 41 ns minimum positive steps in all 18 processes.

| Workload | Blast | Rust | Blood |
|---|---:|---:|---:|
| Generate | 3,130.95 / 3,972.58 | 3,061.20 / 3,197.04 | 3,059.75 / 3,372.71 |
| Scan | 88.79 / 111.92 | 89.07 / 98.92 | 86.73 / 96.58 |
| Follow | 3,563.34 / 4,500.25 | 3,562.89 / 4,027.63 | 3,549.98 / 3,890.38 |
| Update | 112.87 / 177.08 | 113.17 / 143.21 | 109.33 / 161.29 |
| Peak RSS | 8,377,685 / 8,388,608 | 8,404,992 / 8,404,992 | 8,421,376 / 8,421,376 |

Each time is mean / slowest in microseconds over 90 timed samples. RSS is mean / largest in bytes over six processes, rounded to whole bytes. All 432 results per language matched. Every timed sample was positive. Blast's means were within 3.3% of the lowest mean on each task. Its slowest observations were the largest on all four. The scan and update means were within 0.4% of Rust's. Differences this small need repeated runs on more hosts before drawing conclusions.

### Repeating the comparison

Two complete runs at `fd6ebd1` used all six seeds and all six language orders each time. The Apple M4 Max ran macOS 27.2.1 arm64 with a 42 ns clock resolution. Every process observed a minimum positive step of 41 ns. Blast used native output and Apple Clang 21.0.0 with `-std=c11 -O2 -fno-strict-aliasing` and managed accounting off. Rust 1.100.1 used `--edition=2021 -C opt-level=3 -C overflow-checks=yes`. Blood 0.0.26 used `build --offline --release --opt 3`.

| Workload | Blast | Rust | Blood |
|---|---:|---:|---:|
| Generate | 3,123.75 / 3,234.21 | 3,082.55 / 3,457.96 | 3,071.97 / 3,605.00 |
| Scan | 88.55 / 103.75 | 88.36 / 104.92 | 87.07 / 108.38 |
| Follow | 3,547.11 / 3,953.13 | 3,565.10 / 3,992.46 | 3,572.47 / 4,946.50 |
| Update | 125.47 / 148.17 | 114.07 / 144.33 | 114.06 / 146.54 |
| Peak RSS | 8,355,840 / 8,355,840 | 8,395,435 / 8,404,992 | 8,421,376 / 8,421,376 |

Times are **mean / slowest** in microseconds across all 180 recorded samples per task and language. Peak RSS is mean / largest in bytes for twelve processes per language. All 864 results per language matched and no measured duration was zero. All three means were within 2% of one another on each of generate, scan and follow. The gap on update was larger. Blast took about 10% longer on average than the other two implementations.

### After indexed writes and checked products

At `cc8714a` the same four workloads ran twice with the same source fixtures, six seeds and six language orders. The Apple M4 Max ran macOS 27.2.1 arm64. The clock reported 42 ns resolution and all 36 processes observed a 41 ns minimum positive step. Blast used native output with managed accounting disabled and Apple Clang 21.0.0 with `-std=c11 -O2 -fno-strict-aliasing` for the runtime. Rust 1.100.1 used `--edition=2021 -C opt-level=3 -C overflow-checks=yes`. Blood 0.0.26 used `build --offline --release --opt 3`.

| Workload | Blast | Rust | Blood |
|---|---:|---:|---:|
| Generate | 3,105.79 / 3,654.63 | 3,045.77 / 3,589.33 | 3,043.02 / 3,188.25 |
| Scan | 87.93 / 105.63 | 88.09 / 113.88 | 87.77 / 101.33 |
| Follow | 3,470.13 / 3,899.38 | 3,476.60 / 3,955.04 | 3,476.72 / 3,818.13 |
| Update | 118.60 / 145.63 | 112.63 / 147.96 | 108.47 / 139.08 |
| Peak RSS | 8,358,571 / 8,372,224 | 8,396,800 / 8,404,992 | 8,421,376 / 8,421,376 |

Times are **mean / slowest** in microseconds over 180 samples per task and language. Peak RSS is mean / largest in bytes over twelve processes per language. All 864 results per language matched and every timed observation was positive. On this host the three scan means and the three follow means were within 0.4% of each other. The update took 5.3% longer on average in Blast than in Rust and 9.3% longer than in Blood. The small sample of machines and the spread within each run limit what we can infer from these comparisons.

### Loop constants and repeatability

At `701907d`, the Arm64 [constant pass](../compiler/src/codegen/invariants.blast) moved seven instructions out of each iteration of the generator and one out of the update. To check whether this mattered, we ran the comparison eight times. A used Blast `ff09d09` and B used `701907d`. We ran A B B A, then B A A B. All eight runs used identical workload files, seeds and language orders.

The host was an Apple M4 Max, macOS 27.2.1 arm64. Clock resolution was 42 ns. Every process observed a 41 ns minimum positive increment. Blast used native output, managed accounting off, with Apple Clang 21.0.0 and `-std=c11 -O2 -fno-strict-aliasing` for the runtime. Rust 1.100.1 used `--edition=2021 -C opt-level=3 -C overflow-checks=yes`. Blood 0.0.26 used `build --offline --release --opt 3`.

Each cell shows **mean / slowest** in microseconds across 360 timed samples per task, language and group. Peak RSS shows mean / largest bytes across 24 processes. Each language passed all 1,728 result checks per group, including warmups. No timed observation was zero.

| Group and workload | Blast | Rust | Blood |
|---|---:|---:|---:|
| A · Generate | 2,838.34 / 3,993.88 | 2,768.89 / 3,979.13 | 2,741.78 / 3,820.46 |
| A · Scan | 81.67 / 114.83 | 78.82 / 109.25 | 78.07 / 108.71 |
| A · Follow | 3,135.86 / 4,246.54 | 3,130.29 / 4,441.88 | 3,096.06 / 4,088.33 |
| A · Update | 99.98 / 160.08 | 102.16 / 165.42 | 100.80 / 145.17 |
| A · Peak RSS | 8,355,840 / 8,355,840 | 8,396,800 / 8,404,992 | 8,420,011 / 8,421,376 |
| B · Generate | 2,813.55 / 3,935.58 | 2,757.04 / 4,223.46 | 2,735.32 / 3,670.50 |
| B · Scan | 79.94 / 109.00 | 78.09 / 124.25 | 79.70 / 479.25 |
| B · Follow | 3,121.08 / 4,431.75 | 3,114.28 / 4,519.04 | 3,084.67 / 4,127.21 |
| B · Update | 96.74 / 153.21 | 101.09 / 175.17 | 101.36 / 168.75 |
| B · Peak RSS | 8,356,523 / 8,372,224 | 8,400,896 / 8,404,992 | 8,421,376 / 8,421,376 |

The checked update in B had the lowest mean in 16 of the 24 same-seed comparisons. Across all its samples Blast took 4.3% less time on average than Rust and 4.6% less than Blood. Rust and Blood both had lower means on generation, scan and follow. The unusually long 479.25 µs scan stayed in the results. Even the unchanged reference builds varied across runs, and the earlier comparison at `cc8714a` put the update in a different order. Recheck on another machine before generalizing.

### Summing an interval

These measurements used the initial interval implementation before the Arm64 allocator reserved `x8` for temporary results. The [scan](../bench/kernels.blast) adds the readings in a half-open interval over 262,144 integers. The [Arm64 loop](ARCHITECTURE.md#closures-and-lazy-values) checks an upper bound for every partial sum once, before it processes groups of eight. We ran `./blast bench kernels --compare` four times with the original inputs, reference programs and order rotations. Builds and guest tests ran in the background.

The host was an Apple M4 Max on macOS 27.2.1 arm64. Clock resolution was 42 ns with a minimum observed increment of 41 ns. Blast used native output with managed accounting off. Apple Clang 21.0.0 built its runtime with `-std=c11 -O2 -fno-strict-aliasing`. Rust 1.100.1 used `--edition=2021 -C opt-level=3 -C overflow-checks=yes`. Blood 0.0.26 used `build --offline --release --opt 3`.

Each cell shows **mean / slowest** in microseconds over 360 timed samples per task and language. Peak RSS is mean / largest in bytes over 24 processes. All 1,728 results per language matched, including warmups.

| Task | Blast | Rust | Blood |
| --- | ---: | ---: | ---: |
| Generate | 3,336.91 / 8,473.08 | 3,251.00 / 4,816.75 | 3,261.93 / 7,841.75 |
| Scan | 40.07 / 149.25 | 98.42 / 245.42 | 99.83 / 350.13 |
| Follow | 4,454.00 / 19,141.67 | 4,234.47 / 10,758.42 | 4,212.74 / 13,250.50 |
| Update | 118.89 / 890.38 | 129.41 / 429.08 | 134.16 / 4,208.13 |
| Peak RSS | 8,318,976 / 8,323,072 | 8,400,896 / 8,404,992 | 8,420,693 / 8,421,376 |

Blast had the lowest mean scan time for all 24 paired seeds. Its overall mean was lower on update and higher on generate and follow. The slowest follow sample took more than four times the mean. These numbers cover one machine under load.

### Repeated indexed reads

The [follow loop](../tests/compiler/indexed-loops.blast) makes 524,287 dependent reads from 262,144 integers. A reloads the length and forms the data address at every read. B does that work on loop entry. Both check every index and retain each original failure location. Both use the allocator with `x8` reserved for temporary results.

Each comparison used `./blast bench kernels --compare` in order A B B A, then B A A B. We repeated the sequence with a compiler rebuilt from the new seed. The two B compilers emitted identical assembly. Both runs used the Apple M4 Max on macOS 27.2.1 arm64, native Blast with accounting off and Apple Clang 21.0.0 with `-std=c11 -O2 -fno-strict-aliasing` for the runtime. Clock resolution was 42 ns and the minimum observed step was 41 ns. Guest tests and builds shared the host.

| Run | A mean / slowest (µs) | B mean / slowest (µs) | Lower mean with B |
| --- | ---: | ---: | ---: |
| First | 5,034.43 / 27,140.46 | 4,663.81 / 42,642.58 | 19 of 24 pairs |
| Repeat | 4,375.54 / 6,906.67 | 4,244.74 / 5,790.67 | 13 of 24 pairs |

Each cell covers 360 recorded samples over 24 processes. Each build passed 1,728 result checks per run. The mean fell by 7.36% in the first run and 2.99% in the repeat. The largest delay occurred in B on the first run. Variation between runs exceeded the average gain.

### Repeated products

The [generator](../bench/kernels.blast) does one million signed updates per sample. A computes a checked product and remainder at every step. B preserves the first checked product and [folds later products](ARCHITECTURE.md#checked-native-loops) using their high and low parts. Both use the same inputs and keep the indexed read optimization.

Each run used `./blast bench kernels --compare` in order A B B A, then B A A B. The six process orders and seeds matched in each pair. Each cell shows **mean / slowest** in microseconds over 360 timed samples per task, implementation and run. Peak RSS is mean / largest in bytes over 24 processes. All 1,728 checks per language and build passed in each run. Guest tests and builds shared the host.

The host was an Apple M4 Max on macOS 27.2.1 arm64. The clock reported 42 ns resolution and all processes observed a 41 ns minimum step. Native Blast used managed accounting off. Apple Clang 21.0.0 built the runtime with `-std=c11 -O2 -fno-strict-aliasing`. Rust 1.100.1 used `--edition=2021 -C opt-level=3 -C overflow-checks=yes`. Blood 0.0.26 used `build --offline --release --opt 3`.

| Generate | Blast A | Blast B | Rust alongside B | Blood alongside B |
| --- | ---: | ---: | ---: | ---: |
| First | 3,325.69 / 4,320.04 | 1,369.09 / 2,401.46 | 3,242.22 / 4,295.08 | 3,244.56 / 4,347.67 |
| Repeat | 3,197.50 / 4,366.33 | 1,340.34 / 2,317.58 | 3,168.85 / 4,285.67 | 3,150.96 / 4,125.25 |

The generator mean fell by 58.83% and 58.08% respectively. B had the lower mean in all 48 paired comparisons against A. The table below includes the other workloads from the repeat.

| Repeat | Blast A | Blast B | Rust alongside B | Blood alongside B |
| --- | ---: | ---: | ---: | ---: |
| Scan | 36.83 / 54.17 | 39.05 / 223.63 | 95.96 / 391.13 | 94.10 / 217.71 |
| Follow | 4,067.78 / 6,613.58 | 3,968.64 / 10,376.21 | 4,142.42 / 8,933.63 | 4,130.18 / 15,388.88 |
| Update | 115.00 / 206.42 | 113.59 / 331.33 | 128.69 / 483.92 | 120.86 / 247.58 |
| Peak RSS | 8,323,072 / 8,323,072 | 8,332,629 / 8,339,456 | 8,400,896 / 8,404,992 | 8,421,376 / 8,421,376 |

Only the generator uses the new arithmetic. The other means varied between builds, and B had larger delays than A in all three of those tasks. The scan mean rose by 6.04% while its median moved from 35.71 to 36.06 µs. Small differences on these workloads need more machines and quieter conditions.

### Native runtime selection

These two runs used the compiler with [runtime selection](ARCHITECTURE.md#small-native-calls) and the argument pass. Each run repeated `./blast bench kernels --compare` three times with fresh output directories. Each repetition rotated all six language orders over seeds 1, 17, 65521, 90000003, 12345 and 2147483600. The workloads and input sizes are listed [above](#checked-integer-workloads). All 7,776 result checks passed, including warmups.

The shared host was an Apple M4 Max running macOS 27.2.1 arm64 with other builds and tests active. The system reported 42 ns clock resolution. Every process observed a minimum positive step of 41 ns. No timed samples were zero. Blast emitted native objects with managed accounting off, cache disabled and Apple Clang 21.0.0 driving the system linker. Rust 1.100.1 used `--edition=2021 -C opt-level=3 -C overflow-checks=yes`. Blood 0.0.26 used `build --offline --release --opt 3`.

Time cells show **mean / slowest** in microseconds over 270 recorded samples per language and workload in each run. Each process warmed up three times and supplied 15 timed samples. Peak RSS cells show **mean / largest** in bytes over 18 processes rounded to whole bytes.

| Run | Workload | Blast | Rust | Blood |
| --- | --- | ---: | ---: | ---: |
| First | Generate | 1,393.95 / 7,835.96 | 3,314.49 / 8,092.21 | 3,244.57 / 8,014.17 |
| First | Scan | 35.68 / 75.42 | 99.19 / 376.46 | 97.28 / 275.67 |
| First | Follow | 3,893.75 / 10,756.33 | 4,109.16 / 11,509.75 | 4,041.42 / 9,970.13 |
| First | Update | 120.26 / 367.00 | 131.79 / 536.42 | 122.12 / 357.38 |
| First | Peak RSS | 8,313,970 / 8,323,072 | 8,393,159 / 8,404,992 | 8,421,376 / 8,421,376 |
| Repeat | Generate | 1,583.11 / 11,440.13 | 3,596.37 / 37,389.83 | 3,411.06 / 8,918.50 |
| Repeat | Scan | 36.75 / 73.38 | 95.97 / 354.54 | 97.35 / 234.88 |
| Repeat | Follow | 4,337.53 / 43,013.71 | 4,292.57 / 20,881.00 | 4,430.29 / 22,796.21 |
| Repeat | Update | 126.27 / 3,312.33 | 122.79 / 356.96 | 132.59 / 370.58 |
| Repeat | Peak RSS | 8,319,431 / 8,323,072 | 8,394,069 / 8,404,992 | 8,421,376 / 8,421,376 |

Generate and Scan had lower means for Blast in all 36 pairs of processes against each reference. The other two workloads were closer. The repeat includes a 43 ms Follow sample and a 3.3 ms Update sample. Rust had lower means on both in that run. These measurements do not isolate the effect of individual compiler changes or predict performance on another machine.

### Checked in-place updates

The [update pass](../compiler/src/codegen/updates.blast) checks a bound before editing groups of eight words on Arm64. The [workload](../bench/kernels.blast) edits 262,144 integers in place, tripling each value, adding a changing offset and summing the new values. The same list goes through all 18 edits in a process. A [separate calculation](../bench/check-kernels.blast) checks every result, including warmups.

The [preceding experiment](#native-runtime-selection) gives the host, flags, six seeds, build commands and process order. On the same shared M4 Max, I alternated the preceding compiler A and the new compiler B in order A B B A B A A B. Each set rebuilt and ran all three programs. All 10,368 result checks passed. The clock reported 42 ns and every process observed a minimum step of 41 ns. Each cell gives **mean / slowest** in microseconds over 360 samples per language and workload per compiler, keeping every observation after the three warmups per process.

| Compiler | Workload | Blast | Rust | Blood |
| --- | --- | ---: | ---: | ---: |
| A | Generate | 1,507.33 / 3,899.58 | 3,537.82 / 6,079.58 | 3,543.64 / 5,799.50 |
| A | Scan | 41.61 / 131.13 | 106.73 / 334.88 | 109.30 / 1,124.42 |
| A | Follow | 4,567.04 / 21,062.96 | 4,648.06 / 16,291.25 | 4,594.18 / 17,308.42 |
| A | Update | 129.43 / 613.63 | 140.35 / 392.13 | 138.17 / 461.04 |
| B | Generate | 1,442.49 / 3,303.08 | 3,393.39 / 20,048.08 | 3,441.91 / 41,803.71 |
| B | Scan | 39.18 / 128.96 | 100.70 / 665.96 | 97.58 / 235.00 |
| B | Follow | 4,017.19 / 13,212.08 | 4,168.54 / 10,169.17 | 4,154.30 / 17,758.50 |
| B | Update | 65.23 / 197.38 | 132.97 / 382.92 | 127.71 / 448.88 |

With B, Update had a lower mean for Blast in all 24 paired processes against each reference. Dividing the batch time by the element count gives **249 / 753 ps per item** for Update and **149 / 492 ps per item** for Scan. These figures measure throughput. Each Follow lookup depends on the previous one. It took **7.66 / 25.20 ns per link**, with lower means in only 15 of 24 pairs against Rust and 12 of 24 against Blood. Other builds were running throughout.

The Blast executable grew from 20,520 to 20,844 bytes of instructions. Its file size held at 60,056 bytes before stripping and 53,624 after. Peak RSS over 24 processes averaged 8,315,563 bytes for A and 8,317,611 for B. Both peaked at 8,323,072 bytes.

### Energy per completed job

Two runs of four comparison sets each used an Apple M4 Max on macOS 27.2.1 arm64, shared with other builds. Each set ran `./blast bench kernels --compare` in all six orders on the [inputs above](#checked-integer-workloads). Blast used native objects with managed accounting and caching off and Apple Clang 21.0.0 as linker driver. Rust 1.100.1 used `--edition=2021 -C opt-level=3 -C overflow-checks=yes`. Blood 0.0.26 used `build --offline --release --opt 3`. The clock reported 42 ns resolution. The smallest observed step was 41 ns.

Each entry shows **mean / largest** for 24 whole processes in that run. CPU time adds user and system time. The energy figures are operating system estimates for each job, in millijoules. They do not include the rest of the machine. All 10,368 independent result checks passed.

| Run | Language | Energy (mJ) | CPU time (ms) | Million instructions | Million cycles |
| --- | --- | ---: | ---: | ---: | ---: |
| First | Blast | 180.507 / 208.356 | 105.685 / 124.870 | 237.373 / 238.501 | 385.797 / 424.036 |
| First | Rust | 235.419 / 268.660 | 142.775 / 155.807 | 334.286 / 336.115 | 521.435 / 574.012 |
| First | Blood | 230.923 / 259.599 | 141.214 / 152.877 | 332.384 / 334.487 | 516.752 / 548.001 |
| Repeat | Blast | 199.797 / 214.383 | 113.817 / 136.615 | 238.082 / 239.722 | 429.949 / 509.986 |
| Repeat | Rust | 264.656 / 276.321 | 149.909 / 180.615 | 335.233 / 337.314 | 569.290 / 651.140 |
| Repeat | Blood | 254.949 / 268.410 | 150.126 / 177.588 | 333.261 / 336.127 | 568.997 / 653.630 |

Blast had the lower energy estimate in every pairing by seed and set. Mean energy was 23.3% and 24.5% lower than Rust, and 21.8% and 21.6% lower than Blood. Absolute values rose for all three in the repeat. These jobs mix all four workloads. The readings cannot assign energy to a single operation or predict another machine's consumption.

## Building a list from a range

The [range map](../bench/range-maps.blast) builds 262,144 signed integers with `(i * 73 + seed) % 65_536`. The timer includes the last checked read and a compiler barrier. After each reading, the program checks length, sum and every item in order using repeated addition and wraparound. Run `./blast bench/range-maps.blast 3717` to print the clock resolution followed by 56 elapsed times in nanoseconds.

An Apple M4 Max running macOS 27.2.1 arm64 built the same program with the native compiler before and after direct indexed writes, using the Apple Clang 21 linker driver, `BLAST_MEMORY_AUDIT=0` and `BLAST_NO_CACHE=1`. Each set ran the order A B B A B A A B twice, with A the ordinary builder. Each side used starting seeds `3717 * k` for `k` from 1 through 8 and incremented the seed per list. Discarding the first five lists of each process left 408 readings per side per set. The reported clock resolution was 42 ns. No elapsed time was zero.

| Set | Builder | Mean µs | Median µs | Slowest µs |
| --- | --- | ---: | ---: | ---: |
| First | Ordinary | 496.117 | 528.562 | 1,785.541 |
| First | Indexed | 158.631 | 146.500 | 662.958 |
| Repeat | Ordinary | 489.480 | 528.105 | 1,110.833 |
| Repeat | Indexed | 170.681 | 147.750 | 3,304.000 |

The mean dropped by 68.0% and 65.1%. All 16 paired process means improved. The slowest indexed observation in the repeat was nearly three times the slowest ordinary one. These measurements on a shared host give no upper bound on latency.

## Executable size

These are complete executable files in bytes on an Apple M4 Max running macOS 27.2.1 arm64. Each cell shows **linked / stripped** for one build. Byte counts use `stat -f %z`. No timing is involved. All executables linked only to the system's `libSystem.B.dylib`.

| Build | No output | [Hello, World!](../examples/hello.blast) | [Checked integers](../bench/kernels.blast) |
| --- | ---: | ---: | ---: |
| Blast baseline | 80,776 / 70,824 | 80,920 / 70,904 | 85,256 / 71,448 |
| Select error descriptions | 57,496 / 54,344 | 57,768 / 54,424 | 61,720 / 54,984 |
| Fold startup flags | 39,912 / 36,856 | 40,184 / 36,936 | 60,648 / 54,024 |
| Follow emitted references | 39,640 / 36,568 | 39,896 / 36,648 | 60,056 / 53,624 |
| Validate unused arguments in place | 39,592 / 36,536 | 39,864 / 36,616 | 60,056 / 53,624 |
| Blood 0.0.26 | 85,427 / 85,480 | 85,651 / 85,688 | 119,107 / 119,144 |
| Rust 1.100.1 | 390,104 / 286,024 | 392,072 / 286,040 | 413,368 / 302,760 |

Blast changes are cumulative. Each used `./blast build` with the native backend, `BLAST_NO_CACHE=1` and `BLAST_MEMORY_AUDIT=1`. Blood used `build --offline --release --opt z --lto full`. Rust used `--edition=2021 -C opt-level=z -C lto=fat -C codegen-units=1 -C panic=abort -C overflow-checks=yes`. Each linked file went through `strip -x -S` into a separate file and an ad hoc signature was renewed if needed. This step made the already compact Blood files slightly larger.

The no-output case uses `const n = 0` in Blast and empty entry points in Rust and Blood. The greeting prints one line through each language's standard output. The integer programs use the [comparison fixtures](../bench/kernels.sh) and seed 12345. Both forms of every program ran. The text outputs and the four checksums in each of 18 benchmark rows matched. The size advantage here depends on these programs, compiler settings and the platform's segment alignment.

Hello World's instruction section fell from 20,380 to 16,168 bytes. Its constant section fell from 17,976 to 5,160 bytes. The compiler keeps descriptions for errors that can arise in the selected runtime as well as those in the program. A separate check compared the complete text and JSON diagnostics for all 63 defined codes and four unknown codes across all five Blast runtimes.

Using the entry point's startup flags removed worker shutdown and thread-local lookups from the greeting. Its 14,940 bytes of instructions and 180 bytes of import stubs fit into one 16 KiB text segment. The integer benchmark still needs two segments. Both programs retained their memory audits. The [runtime checks](../tests/check-core.sh) inject a nonzero object count and a nonzero byte count separately in sequential and parallel programs. Each must report `BLAST_MEMORY` and exit with status 70.

Following [emitted references](ARCHITECTURE.md#small-native-calls) removed seven unused helper bodies from the greeting. The instruction section shrank by 564 bytes. The code still fit in the same segment. The file shrank by 288 bytes, all in `__LINKEDIT` where the linker records exports, function starts and symbols. The signature size stayed at 440 bytes.

The [argument check](../tests/check-codegen.sh) uses the empty string, a two-word argument and a Unicode string. On this host, a separate run with `"e e"`, `""` and `"水"` went from four managed allocations and 162 live bytes to zero allocations and zero live bytes at script startup. The benchmark reads the argument list to choose a seed, so its file size stayed the same.

## Starting the compiler

A plain hosted `check` reads the program once and reports the result directly. It still verifies the intermediate representation before and after simplification. A JSON check can test a suggested edit in a separate compilation and uses temporary files. The launcher also looks up the host and selects the compiler with fewer child processes.

To compare two checkouts, set `before` and `after` to their absolute directories. Run this from the newer checkout. Both compilers must support the [diagnostic fixture](../tests/ui/functions/optional.blast) and agree on the expected output.

```sh
work="$(mktemp -d)"
"$before/blast" bootstrap --check-seed -o "$work/old"
"$after/blast" bootstrap --check-seed -o "$work/new"
./blast build bench/launch.blast -o "$work/launch"
"$work/launch" "$before/blast" "$after/blast" "$work/old" "$work/new" 48 > "$work/launch.jsonl"
```

The [benchmark](../bench/launch.blast) times each fresh invocation through `std:process`, including process creation, I/O and waiting for exit. It checks the output streams, exit code and termination signal on every invocation. The input files are shared. Both tools use explicit native compilers with `BLAST_NO_CACHE=1` and `BLAST_MEMORY_AUDIT=0`. The launcher runs in the order ABBA BAAB for each input. After four warmups per version, 48 rounds give 192 samples per input and version. Each result line names the round, input index, version (0 or 1) and elapsed nanoseconds.

On an Apple M4 Max running macOS 27.2.1 Arm64 the monotonic clock reported 42 ns resolution. Each cell gives the mean and slowest observation in milliseconds. The first two comparisons used a development compiler built from the preceding seed. The third used both rebuilt, verified seeds. Compiler tests and Linux guests ran concurrently.

| Command | First A | First B | Repeat A | Repeat B | Rebuilt A | Rebuilt B |
|---|---:|---:|---:|---:|---:|---:|
| `check examples/hello.blast` | 59.781 / 132.769 | 26.404 / 69.121 | 55.490 / 103.374 | 26.019 / 116.648 | 38.380 / 96.890 | 17.432 / 35.937 |
| `check` on the invalid callback | 58.611 / 149.128 | 24.752 / 79.950 | 52.827 / 117.356 | 22.590 / 49.803 | 40.079 / 133.718 | 17.514 / 56.708 |
| `check -` with `print(1)` | 62.073 / 159.669 | 24.600 / 56.472 | 60.612 / 143.244 | 24.615 / 69.656 | 40.227 / 71.536 | 17.138 / 30.066 |
| `check std:bigint` | 63.103 / 153.406 | 31.408 / 73.492 | 61.045 / 117.269 | 30.374 / 94.871 | 44.598 / 87.198 | 23.066 / 66.698 |
| `test` on the invalid callback | 58.866 / 167.950 | 33.711 / 110.267 | 54.884 / 129.113 | 32.846 / 83.881 | 39.451 / 81.648 | 23.770 / 54.587 |

The mean fell on every input. On the repeat, the slowest check of the hello program rose from 103.374 to 116.648 ms. Compare A and B within a run. These measurements include scheduling delays and do not predict latency on a quiet machine.

### Checking the compiler itself

Add `compiler` to time `./blast check --frozen compiler` on the same sources in both runs. With the paths set above, use this command.

```sh
"$work/launch" "$after/blast" "$after/blast" "$work/old" "$work/new" 5 compiler > "$work/check.jsonl"
```

On an Apple M4 Max running macOS 27.2.1 Arm64, the [short key change](#short-table-keys) sped up lookups of temporary names in the compiler. The benchmark used Blast native objects, the system linker, no cache, managed accounting off and a 42 ns monotonic clock. Both builds checked the same frozen compiler project and verified the intermediate representation before and after optimization. Other builds and guest tests were active on this host.

Each pair gives mean / slowest time in seconds. Every build took four warmups. The first check used a development build for the new code. The repeat rebuilt both compilers from their seeds.

| Checks per build | Original | New |
|---|---:|---:|
| 8 | 1.856 / 1.924 | 1.113 / 1.209 |
| 20 | 1.830 / 2.228 | 1.097 / 1.433 |

## Conditional values

Run `./blast bench choices --json` for the [choice benchmark](../bench/choices.blast). Each pass sums 131,072 weights. A value below 1,073,741,824 contributes 7. Every other value contributes 19.

- Mixed inputs start with 1 and repeatedly multiply by 16,807 modulo 2,147,483,647. The first input is 16,807. The expected sum is 1,706,720.
- Alternating inputs switch between 0 and the threshold. The expected sum is 1,703,936.
- Predictable inputs run from 0 through 131,071. The expected sum is 917,504.

The driver prepares the inputs before timing. Each process takes four warmups followed by 51 timed observations per pattern. The [report checker](../tests/oracles/choices.blast) verifies the ranks, input count, operation order and zero managed allocations, copies and retained bytes. A reading of zero can be below the clock resolution.

The table compares the previous compiler and the [selection pass](../compiler/src/ir/branches.blast) on an Apple M4 Max running macOS 27.2.1 Arm64. Both used default native objects, the system linker, `BLAST_NO_CACHE=1` and `BLAST_MEMORY_AUDIT=1`. The monotonic clock reported a resolution of 42 ns. Eight pairs of processes alternated the starting build. Each cell covers 408 timed observations. Other compilation and verification work continued on the host.

| Pattern | Previous mean | Previous slowest | Selection mean | Selection slowest |
|---|---:|---:|---:|---:|
| Mixed | 367.77 µs | 450.04 µs | 55.53 µs | 151.88 µs |
| Alternating | 70.78 µs | 203.04 µs | 55.59 µs | 131.54 µs |
| Predictable | 70.46 µs | 134.79 µs | 55.64 µs | 124.50 µs |

These results cover a choice between two constants. If either arm requires a calculation, read, write or call, the compiler preserves its control flow. Check the [generated instruction tests](../tests/check-codegen.sh) alongside timings.

## Counting integers

Run `./blast bench counts --json | ./blast tests/oracles/counts.blast` to time the [seven queries](../bench/counts.blast). Each reads 131,072 signed 64-bit values. Setup and result checking are outside the timer. The first three measure `count` directly.

- The signed comparison counts negative entries. The list permutes the integers from −65,536 through 65,535. Two input indices produce outputs whose difference modulo 131,072 is their difference times an odd number. This keeps all entries distinct and gives exactly 65,536 matches.
- Equality counts ones in a repeating cycle from 0 through 126. There are 1,032 full cycles plus eight elements, so 1,033 entries match.
- The control counts multiples of three in the first list. Its remainder calculation keeps the scalar loop. There are 21,845 matches on either side of zero, plus zero itself.

The comparison used an Apple M4 Max on macOS 27.2.1 Arm64. Both builds used native objects, the system linker, `BLAST_NO_CACHE=1` and `BLAST_MEMORY_AUDIT=1`. The monotonic clock reported 42 ns resolution. Other builds and emulators were active. Each of 36 pairs alternated the starting build. After four warmups, each process took 51 measurements per query. Each cell shows **mean / slowest in microseconds** over 1,836 samples per build.

| Query | Scalar compiler | With [packed comparisons](../compiler/src/codegen/counts.blast) | Pairs with lower mean |
|---|---:|---:|---:|
| Signed | 87.52 / 317.38 | 11.20 / 79.50 | 36 of 36 |
| Equal | 79.89 / 1,390.08 | 12.20 / 1,811.33 | 36 of 36 |
| Remainder | 143.39 / 1,164.75 | 145.81 / 1,808.04 | 24 of 36 |

All results matched. Every measured query ran without managed allocations, copies or retained bytes. The equality mean fell while its slowest observation rose. Long observations also affected the control. All samples are included. These timings cover this Arm64 host only.

### Measuring a selection

A list or table followed immediately by `.select { ... }.length` or `.reject { ... }.empty?` can be measured without storing the selected items. Either operation accepts either property. The predicate still runs in order for every item up to the first error. Use `.any?` or `.none?` for a search that can stop early. A saved selection still produces a collection. See the [query checks](../tests/compiler/queries.blast).

The [count benchmark](../bench/counts.blast) also measures three selections over the same permutation. The first keeps values above 16,383, giving 49,152 items. The second discards values below −8,192, leaving 73,728. The last checks whether the selection of 65,536 is empty. That value lies just beyond the maximum. A separate loop counts values above 16,383.

The same benchmark source ran with the previous compiler and the new compiler on a shared Apple M4 Max running macOS 27.2.1 Arm64. Both produced native objects with Apple Clang 21.0.0 as the linker driver, `BLAST_NO_CACHE=1` and `BLAST_MEMORY_AUDIT=1`. The clock reported 42 ns resolution. Both sets alternated which compiler's program ran first over 36 pairs, reversing the initial order in the repeat. Each process skipped four warmups and recorded 51 observations per query. Each cell shows **mean / slowest in microseconds** over 1,836 observations per build per set. No observations were discarded after warmup.

| Query | First before | First after | Repeat before | Repeat after |
| --- | ---: | ---: | ---: | ---: |
| Select, length | 211.595 / 801.625 | 10.774 / 53.375 | 218.838 / 14417.125 | 10.892 / 88.042 |
| Reject, length | 255.360 / 870.166 | 10.804 / 86.042 | 256.591 / 1023.000 | 10.853 / 33.542 |
| Select, empty? | 65.220 / 93.042 | 10.755 / 62.750 | 65.047 / 440.041 | 10.882 / 30.000 |
| Explicit loop | 36.456 / 57.916 | 36.261 / 129.916 | 36.596 / 106.958 | 36.468 / 101.792 |
| Count negative | 10.876 / 48.833 | 10.805 / 54.750 | 11.005 / 160.416 | 10.933 / 39.750 |
| Count ones | 11.041 / 66.792 | 10.663 / 68.375 | 11.029 / 66.041 | 10.811 / 28.334 |
| Count multiples | 149.055 / 1309.125 | 143.951 / 369.167 | 147.437 / 544.833 | 144.729 / 429.417 |

Each of the three selections had a lower mean in every pair. Their managed allocations per query fell from 14, 15 and 1 respectively to zero. Buffer copies and retained bytes stayed at zero. The explicit loop's mean changed little and its slowest sample rose in the first set. The repeat includes a 14.417 ms pause in the earlier build. This comparison concerns these fixed list queries on one machine.

## Checked integer sums

Run `./blast bench sums --json | ./blast tests/oracles/sums.blast`. The [benchmark](../bench/sums.blast) builds each list of 131,072 signed integers before timing. Each individual result must match an independently calculated total.

- Mixed values use the permutation from the signed count benchmark. Opposite terms cancel except for −65,536.
- Alternating the maximum and minimum integers gives −1 per pair and −65,536 in total. This input needs ordered addition from the first block.
- The last pair consists of the minimum and maximum. The first element is 17 and the rest are zeros, giving 16. The first large value requires the loop to recover a nonzero sum near the end.
- The indexed control adds the position to each mixed value before summing. Its result is 131,072 × 131,071 / 2 − 65,536 = 8,589,803,520.

An Apple M4 Max on macOS 27.2.1 Arm64 ran both builds with native objects, the system linker, `BLAST_NO_CACHE=1` and `BLAST_MEMORY_AUDIT=1`. The monotonic clock reported 42 ns resolution. Other builds and emulators were active. The first build alternated over 36 pairs of processes. Each process ran four warmups and 51 timed samples per workload. The table shows **mean / slowest in microseconds** over 1,836 measured samples per cell.

| Input | Scalar loop | With [checked vector sums](ARCHITECTURE.md) | Pairs with lower mean |
|---|---:|---:|---:|
| Mixed | 48.96 / 1,080.08 | 15.50 / 178.71 | 36 of 36 |
| Alternating extremes | 47.85 / 384.79 | 39.72 / 555.13 | 30 of 36 |
| Large final pair | 47.94 / 872.63 | 15.61 / 75.29 | 36 of 36 |
| Indexed control | 54.55 / 339.46 | 58.17 / 612.92 | 18 of 36 |

The alternating input had a lower mean and a higher maximum. The indexed control had higher mean and maximum times, with each compiler ahead in half of the pairs. The table includes every timed observation. All workloads returned the expected results with zero managed allocations, copies or retained bytes per call. These measurements cover this Arm64 host only.

### Adding the results of an eager query

A plain `.sum` after a list or table query can use the running total without creating the intermediate collection. This applies to `select` and `reject` with integer elements and to `map` and `mapValues` with integer results. A separately saved collection is still available for later use.

`prices.map(charge).sum` must finish applying `charge` before reporting an overflow in `sum`. In `prices.sum(charge)`, addition happens after each charge and can fail before a later call. The [query emitter](../compiler/src/ir/queries.blast) remembers whether any signed addition overflowed and checks that flag after a successful traversal. A later cancellation cannot hide an overflow. The [tests](../tests/compiler/eager-sums.blast) also check the source location, keys and positions, nested sums and cleanup after failures.

The next four [sum workloads](../bench/sums.blast) reuse the mixed input of 131,072 integers. Positive values total 2,147,450,880. Rejecting nonnegative entries gives −2,147,516,416. The last two workloads apply `3n + 17` to each input. The total is 131,072 × 17 − 3 × 65,536 = 2,031,616. One builds a projection then sums it. The control passes the same expression to `sum`.

Two sets of 36 paired processes ran on a shared Apple M4 Max with macOS 27.2.1 Arm64. The previous compiler and the compiler with deferred overflow checks produced native objects with Apple Clang 21.0.0 as the linker driver. Both used `BLAST_NO_CACHE=1` and `BLAST_MEMORY_AUDIT=1`. The monotonic clock reported 42 ns resolution. Process order alternated and reversed in the repeat. Each cell shows **mean / slowest in microseconds** for 1,836 timed observations per build per set, keeping all 51 samples per process after four warmups.

| Query | First before | First after | Repeat before | Repeat after |
| --- | ---: | ---: | ---: | ---: |
| Positive values | 277.892 / 994.792 | 109.643 / 230.583 | 277.708 / 854.791 | 110.671 / 268.958 |
| Negative values | 281.451 / 610.958 | 110.254 / 726.917 | 283.714 / 1595.417 | 110.489 / 293.417 |
| Map, then sum | 117.343 / 366.792 | 102.375 / 1166.500 | 119.436 / 2218.750 | 102.881 / 387.792 |
| Sum with a block | 74.935 / 486.666 | 74.099 / 217.792 | 75.272 / 308.083 | 74.968 / 273.208 |

The selection means fell in all 72 pairs. The projection mean fell in 70 of 72 pairs. The first set's slowest negative selection and projection were slower with the change. Managed allocations fell from 15 per selection and one per projection to zero. All four workloads had zero buffer copies and zero retained bytes per result.

### Summing simple selections

When the block reads integers and compares them, later evaluations cannot raise an error. The [emitter](../compiler/src/ir/queries.blast) can check each addition directly. For a single comparison against an invariant bound the [native backend](../compiler/src/codegen/counts.blast) can then apply the existing checked vector sum to matching values. More complex blocks keep deferred checks. The [failure tests](../tests/compiler/eager-sums.blast) cover these paths side by side.

I repeated the previous four queries on the same permutation of 131,072 integers. Both builds skip the intermediate collection. The second can also use the vector sum. As before, both used native objects, Apple Clang 21.0.0 as linker driver, `BLAST_NO_CACHE=1` and `BLAST_MEMORY_AUDIT=1` on a shared M4 Max running macOS 27.2.1 Arm64. The clock reported 42 ns resolution. Each cell shows **mean / slowest in microseconds** for 1,836 observations across 36 alternating pairs, with four warmups and 51 measurements per process. The repeat reversed the starting order.

| Query | First before | First after | Repeat before | Repeat after |
| --- | ---: | ---: | ---: | ---: |
| Positive values | 115.011 / 939.917 | 23.116 / 172.541 | 118.324 / 1404.958 | 23.352 / 96.250 |
| Negative values | 113.873 / 383.667 | 23.042 / 130.166 | 117.403 / 1307.417 | 24.812 / 2366.292 |
| Map, then sum | 107.633 / 786.125 | 107.465 / 1063.416 | 110.034 / 480.667 | 109.930 / 899.167 |
| Sum with a block | 78.458 / 778.500 | 77.902 / 500.834 | 80.447 / 1111.000 | 80.477 / 598.666 |

The positive and negative selections had lower means in every pair. The largest negative selection delay grew to 2,366.292 µs in the repeat. Neither control has a consistent improvement. The projection can overflow during multiplication, so it still uses deferred checks. The last query has a single block and no intermediate collection in either build.

## Sample quantiles

Run `./blast bench quantiles --json | ./blast tests/oracles/quantiles.blast`. The [driver](../bench/quantiles.blast) uses the 65,536 integers from 0 through 65,535 as floats. An odd stride permutes them for the single query and the distribution build. The ordered input keeps them increasing. A separate sample repeats 0, 1, 2 and 3. The benchmark checks the 87.5th percentile against 57,343.125, the median of the repeated values against 1.5 and the fraction at or below the percentile against 0.875.

These two runs used an Apple M4 Max on macOS 27.2.1 Arm64. Both used the default native build, system linker, disabled build cache and managed memory accounting. Each row in each run had four warmups and 51 samples. The monotonic clock reported 42 ns resolution. All timings are nanoseconds.

| Operation | First mean | First slowest | Repeat mean | Repeat slowest | Allocations per call | Buffer copies per call |
|---|---:|---:|---:|---:|---:|---:|
| Select one rank | 342,524.51 | 847,375 | 297,553.14 | 352,292 | 1 | 1 |
| Select an ordered rank | 78,132.33 | 139,542 | 67,642.24 | 71,959 | 0 | 0 |
| Median with ties | 254,809.61 | 1,582,625 | 187,240.22 | 205,875 | 1 | 1 |
| Build a distribution and query it | 2,764,223.84 | 11,473,041 | 2,016,133.94 | 2,100,583 | 4 | 0 |
| Reuse the distribution for one rank | 115.96 | 708 | 118.47 | 500 | 0 | 0 |
| Reuse it for a cumulative frequency | 96.53 | 583 | 91.41 | 375 | 0 | 0 |

The [report checker](../tests/oracles/quantiles.blast) verified all 612 measurements. Each timed operation left zero extra managed bytes. The two reuse rows start with the sorted snapshot already resident. The fastest lookups measured 41 ns, within one clock tick. The runs shared the machine with other work, and the first run had a much slower distribution build. Keep the raw reports when comparing machines or testing a change.

## Matrix products

Run `./blast bench matrices --json | ./blast tests/oracles/matrices.blast`. Each [workload](../bench/matrices.blast) calls [matrix multiplication](TENSORS.md#multiply-vectors-and-matrices), adds up the 16,384 outputs and converts the exact integer sum back to `int`. The left input at flat index `i` is `float(i % 17 - 8)`. The right input uses `float(i % 11 - 5)`. Input construction, answer checks and reporting are outside the timer.

An ordinary product can go straight to a row and a column. In a batch, Blast identifies contiguous runs of repeated matrices once per input. The last case needs a separate coordinate lookup for the left input because two varying axes surround a repeated one.

The same benchmark ran before and after this change on an Apple M4 Max, macOS 27.2.1 Arm64. Both used the same compiler, default native build flags and the system linker with `BLAST_NO_CACHE=1` and `BLAST_MEMORY_AUDIT=1`. The monotonic clock reported 42 ns resolution. Across 12 process pairs, each build ran first six times. Four warmups and 51 timed observations per workload per process gave 612 timed observations per cell. Times are **mean / slowest in microseconds**.

| Input | Left shape | Right shape | Sum | Before | After |
|---|---|---|---:|---:|---:|
| Short | `[4096,3]` | `[3,4]` | 14 | 217.03 / 238.83 | 151.92 / 186.00 |
| Wide | `[4096,64]` | `[64,4]` | −164 | 1,174.46 / 1,317.63 | 1,096.46 / 1,384.96 |
| Paired | `[4096,1,3]` | `[4096,3,4]` | 26 | 221.12 / 274.79 | 196.42 / 254.83 |
| Crossed | `[64,1,1,3]` | `[1,64,3,4]` | 214 | 323.73 / 400.13 | 195.79 / 222.75 |
| Gaps | `[16,1,16,1,3]` | `[1,16,1,3,4]` | 111 | 367.88 / 641.17 | 319.97 / 356.00 |

The wide product had a slower maximum despite its lower mean. Both builds used three managed allocations per product, copied no buffers and retained no managed bytes. The [report checker](../tests/oracles/matrices.blast) verifies these counts and recomputes the timing summaries from the observations.

### Comparing with a captured integer

The [query emitter](../compiler/src/ir/queries.blast) can read an outer integer just before visiting a list. This lets a count or sum in a `try` block use the same packed operations as a query with an ordinary parameter. An assignment between queries takes effect before the next read. An index changes on each visit. The [tests](../tests/compiler/query-bounds.blast) cover both, including an empty input and failures at the sum.

The last two [workloads](../bench/sums.blast) run in a `try` block over the mixed input. Summing values above 4,095 gives 2,139,064,320. Summing those below −4,095 gives −2,139,129,856. The difference in magnitude comes from the extra negative value −65,536. The controls use zero as a constant outside the block.

On a shared M4 Max with macOS 27.2.1 Arm64, both compilers produced native objects linked with Apple Clang 21.0.0. I used `BLAST_MEMORY_AUDIT=1`, `BLAST_NO_CACHE=1` and a 42 ns clock. Each cell gives **mean / slowest in microseconds** over 1,836 observations on 131,072 integers. I alternated the two builds for 36 pairs with four warmups and 51 measurements per process, then repeated in the opposite starting order.

| Query | First before | First after | Repeat before | Repeat after |
| --- | ---: | ---: | ---: | ---: |
| Above 4,095 | 46.602 / 148.542 | 22.318 / 232.666 | 48.700 / 66.167 | 23.031 / 45.209 |
| Below −4,095 | 46.178 / 142.208 | 22.342 / 322.500 | 48.244 / 71.042 | 22.963 / 46.583 |
| Positive control | 22.176 / 77.125 | 22.271 / 52.667 | 23.199 / 39.000 | 23.023 / 86.625 |
| Negative control | 22.192 / 56.959 | 22.264 / 82.166 | 23.182 / 36.583 | 22.970 / 40.291 |

The two captured queries had a lower mean in all 72 pairs. Their slowest observations increased in the first set and decreased in the repeat. The controls had little change in mean time. Neither executable made managed allocations during the measured queries. Both were 84,520 bytes.

### Checking the final dot product

The [native loop](ARCHITECTURE.md#checked-native-loops) can check a dot product once at the end when the compiler has proved both index ranges. Only the wide workload above crosses the threshold of 32. The four short workloads serve as controls. On an Apple M4 Max running Darwin 27.2.0 Arm64, both compilers built the same benchmark with default native settings and `BLAST_NO_CACHE=1`. Each process ran with `BLAST_MEMORY_AUDIT=1` alongside other verification jobs. The monotonic clock reported 42 ns resolution. Three runs of 12 alternating process pairs with four warmups and 51 timed observations per workload gave 1,836 samples per cell. Times are **mean / slowest in microseconds**.

| Workload | Per-operation checks | Final check | Pairs with lower mean |
|---|---:|---:|---:|
| Short | 192.82 / 499.96 | 192.69 / 1,034.79 | 20 of 36 |
| Wide | 867.44 / 3,392.54 | 521.15 / 16,305.58 | 35 of 36 |
| Paired | 220.00 / 1,638.25 | 221.60 / 3,379.63 | 17 of 36 |
| Crossed | 221.61 / 1,056.17 | 218.39 / 1,386.08 | 21 of 36 |
| Gaps | 383.31 / 8,794.50 | 375.59 / 3,496.46 | 17 of 36 |

Each product used three allocations with no buffer copies or retained results. The wide mean fell by about 40%. Its slowest observation took 16.31 ms, and three control maxima also increased. All samples are included. The benchmark uses finite products. It does not measure the cost of replay on overflow.

The [loop guard](ARCHITECTURE.md#checked-native-loops) checks both index ranges once for a long inner product. A second comparison used the same host, inputs, flags, linker, audit settings and 42 ns clock. The two compilers differ by the guard. Each ran first in eight of 16 pairs, with four warmups and 51 timed observations per process. Each cell shows **mean / slowest in microseconds** across 816 observations.

| Input | Original loop | With guard |
|---|---:|---:|
| Short | 185.67 / 533.42 | 189.87 / 453.96 |
| Wide | 1,211.57 / 1,671.71 | 810.27 / 1,814.29 |
| Paired | 206.23 / 247.88 | 204.63 / 572.96 |
| Crossed | 207.57 / 1,133.50 | 204.57 / 1,060.00 |
| Gaps | 334.87 / 1,209.42 | 337.13 / 406.04 |

Only the wide input reached the threshold. Its mean fell by 33%, while its slowest run took 9% longer. The four shorter inputs used the scalar loop. Their means moved in both directions by less than 3%.

## Packed pixels

```sh
./blast test bench/pixels.blast
./blast bench pixels
./blast bench pixels --json | ./blast tests/oracles/pixels.blast
```

The [pixel workload](../bench/pixels.blast) expands all 65,536 RGB565 words into RGB888 and packs the expanded colors back. Expansion replicates the high bits into the unused low bits of each channel. Before timing, a calculation using integer division and place values checks each expanded pixel. Each independently computed color must pack back to the original word. Packing an arbitrary 24-bit color discards the low bits.

Each pass adds its converted values. Complementary pairs sum to the maximum color in the destination format. With 32,768 pairs, the checksums are 549,755,781,120 and 2,147,450,880. The two passes alternate order. Both input lists are built outside the timed region. The [report checker](../tests/oracles/pixels.blast) recalculates the summary statistics for 51 samples after four warmups in each direction and checks for managed allocations, copies and retained bytes.

### Using shifted registers

The Arm64 backend can combine a shift with a bitwise operation that consumes its result. On the expansion loop it combines four shift and OR pairs. Both builds passed the independent color checks for every 16-bit input. The conversion loops allocated and copied no managed storage.

The host was an Apple M4 Max running macOS 27.2.1 on Arm64. Both builds used Blast native objects, the system linker, managed accounting and a clock with 42 ns resolution. Each process discarded four warmups per direction and retained 51 samples. A pilot ran the original and updated builds in the order ABBA BAAB. A second run reversed the order and repeated it three times. Verification jobs were running concurrently. Each timing below is in microseconds for one pass over 65,536 pixels.

| Run | Conversion | Samples per build | Mean before | Mean after | Median before | Median after | Slowest before | Slowest after |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Pilot | Expand | 204 | 55.976 | 44.304 | 49.708 | 43.875 | 193.791 | 49.959 |
| Pilot | Pack | 204 | 30.206 | 27.954 | 26.250 | 26.916 | 112.333 | 34.167 |
| Repeat | Expand | 612 | 51.555 | 44.902 | 50.833 | 44.417 | 176.000 | 79.875 |
| Repeat | Pack | 612 | 28.247 | 28.232 | 27.000 | 27.167 | 93.000 | 34.042 |

Expansion was faster in both runs. Packing showed no consistent improvement. The same builds also ran the [table workload](#table-operations) with the same schedule. It included long pauses on both sides. For 32,768 hits and 32,768 misses, one text sample took almost 160 ms. The lookup measurements below include every pause. They do not establish a consistent speedup.

| Run | Keys | Samples per build | Mean before | Mean after | Median before | Median after | Slowest before | Slowest after |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Pilot | Integer | 204 | 2117.082 | 1792.518 | 925.250 | 912.666 | 48526.125 | 71747.000 |
| Pilot | Text | 204 | 4442.904 | 4147.214 | 1778.375 | 1772.438 | 159884.875 | 107209.542 |
| Repeat | Integer | 612 | 1897.472 | 1659.732 | 897.958 | 904.917 | 101663.458 | 96228.042 |
| Repeat | Text | 612 | 2854.823 | 3021.898 | 1724.188 | 1756.875 | 127113.708 | 123174.416 |

### Measuring constant folding

The [same workload](../bench/pixels.blast) and runtime from `914a03c` ran with the compiler from `2fb2c15` and then with checked constant folding from `06315b9`. Two native builds per compiler each ran six times, alternating compiler order. The host was an Apple M4 Max, macOS 27.2.1 arm64. Apple Clang 21.0.0 built the runtime with `-std=c11 -O2 -fno-strict-aliasing`. Managed accounting was enabled and clock resolution was 42 ns.

| Pass over 65,536 pixels | Before | With folding |
|---|---:|---:|
| Expand RGB565 | 142.08 / 551.21 | 109.95 / 127.38 |
| Pack RGB565 | 131.36 / 508.54 | 99.72 / 116.75 |

Times are **mean / slowest** in microseconds over 612 samples per direction and compiler. All 24 reports passed. Every measured duration was positive. Both builds recorded zero managed allocations, buffer copies and retained bytes inside the measured passes. The two unusually long maximum times in the earlier build are included.

### Logical immediates and inlining

Two separate comparisons used the same exhaustive 65,536-word input and checker. Within each pair we built each program twice, ran each binary six times and alternated which compiler went first. The host was an Apple M4 Max on macOS 27.2.1 arm64. Blast used native code with managed accounting enabled. The runtime used Apple Clang 21.0.0 with `-std=c11 -O2 -fno-strict-aliasing`. The clock reported 42 ns resolution.

| Change and compiler | Expand RGB565 | Pack RGB565 | Executable bytes |
|---|---:|---:|---:|
| Before masks · `c47c960` | 119.92 / 439.00 | 107.55 / 335.71 | 195,912 |
| With masks · `3e076f3` | 108.73 / 128.38 | 92.32 / 109.83 | 194,744 |
| Before inlining · `3e076f3` | 117.22 / 442.25 | 99.53 / 376.25 | 194,744 |
| With inlining · `ff09d09` | 49.98 / 69.38 | 27.07 / 34.08 | 194,696 |

Times are **mean / slowest** in microseconds over 612 measured passes per direction and row. All 48 reports passed. All observations were positive. The measured conversions allocated and copied no managed buffers and retained zero extra bytes. The two rows for `3e076f3` show how much the same compiler varied between pairs. In the second pair, the mean fell by 57% for expansion and 73% for packing. The [inliner](ARCHITECTURE.md#small-native-calls) could put each converter directly inside its loop.

## Indexed updates and stable sorting

```sh
./blast bench ordering
./blast bench ordering --json | ./blast tests/oracles/ordering.blast
```

The [workload](../bench/ordering.blast) visits 65,536 indexes in the order `(i * 97391 + 371) % 65536`. The odd stride covers every slot. Each sample times one operation and a result barrier, then checks the whole result outside the interval.

| Task | Input | Required answer |
|---|---|---|
| `scatter` | A uniquely owned integer list, written once at every index | Each element equals its index plus the sample number, with zero managed allocations. |
| `sort` | The permutation shifted down by 32,768 | Every integer from −32,768 through 32,767 in ascending order. |
| `sortBy` | The original row indexes with 257 possible scores | All indexes present once, increasing by score and then by original position. |

The JSON report keeps four warmups and 51 measured observations per operation. The [checker](../tests/oracles/ordering.blast) recalculates the mean and checks the ranks of the median, 95th percentile and maximum. Counts of managed allocations and buffer copies cover the 51 measured runs. `resultBytes` is the change in managed bytes held while one result remains live. It excludes scratch storage that the operation already released. The report includes the build flags, host, clock resolution and C compiler. A zero duration can be below clock resolution.

### Measured changes to indexed writes and integer ordering

The table gives mean / slowest time in microseconds for one 65,536-row operation. All three builds ran the same [benchmark](../bench/ordering.blast) from `5fb8dad`. Each of six rounds used a different permutation of execution order. Each process performed four warmups and 51 timed samples per task, for 306 observations per cell. All 18 reports passed the [independent check](../tests/oracles/ordering.blast).

| Compiler and library | Scatter | Sort signed integers | Stable rank by 257 scores |
|---|---:|---:|---:|
| Initial sort `f7602b9` | 153.38 / 187.38 | 4,757.13 / 5,545.92 | 4,883.87 / 5,373.92 |
| Inline writes `433cb0c` | 69.73 / 90.25 | 2,234.72 / 2,957.96 | 2,396.98 / 3,065.75 |
| Radix sort `542427f` | 70.78 / 119.17 | 758.33 / 1,179.13 | 453.77 / 707.63 |

The host was an Apple M4 Max running macOS 27.2.1, Darwin 27.2.0 Arm64. All builds used Blast native code with managed accounting enabled and Apple Clang 21.0.0 for the runtime with `-std=c11 -O2 -fno-strict-aliasing`. The clock reported 42 ns resolution.

Each signed sort allocated three managed buffers. Each ranking allocated four. Both originally copied one buffer per operation. The radix version copied zero. All three retained 524,321 bytes per result. Scatter used no managed allocations in any build.

Across six processes per build, mean / largest peak resident memory from `/usr/bin/time -l` was 6,635,520 / 8,011,776 bytes for the initial sort, 6,548,139 / 7,487,488 for inline writes and 5,865,472 / 5,881,856 for radix sort. The executable grew from 171,592 to 188,104 to 190,520 bytes. Scatter's slowest sample increased between the last two measurements. These inputs cover a limited set of key distributions on one machine.

## Table operations

```sh
./blast bench tables
./blast bench tables --json | ./blast tests/oracles/tables.blast
```

The [workload](../bench/tables.blast) visits 32,768 keys in the order `(i * 97391 + 371) % 32768`. It builds tables from integer keys and text names, then checks every row and its original position. Text conversion happens before timing.

For `uniqueInt` every value is distinct. For `uniqueText` and `uniqueBy`, taking the remainder modulo 8192 repeats each key four times. The first quarter of the input is the expected result. For `removeTail` the benchmark removes the last 16 keys from a shared table and checks every lookup in both the new and original versions. Timings end before validation.

The [report checker](../tests/oracles/tables.blast) verifies the mean, median, p95 and maximum against 51 readings after four warmups per operation. The JSON report includes the raw nanoseconds and host clock resolution. Allocation and copy counts cover the 51 timed samples. Result bytes measure the increase in managed storage while one result is live. They exclude released temporary buffers and any shared input storage.

### Copying short arithmetic into table operations

The [runtime index](../library/tables.blast) mixes an integer or a word computed from the bytes of a text key. The compiled table workload used to call that five-operation helper at five sites. After [inlining](ARCHITECTURE.md#small-native-calls), those sites contain the arithmetic and the runtime still exports the helper.

The comparison used an Apple M4 Max running macOS 27.2.1 on Arm64, native Blast objects, the system linker, managed accounting enabled and a monotonic clock with 42 ns resolution. One lookup sample covers 32,768 hits and 32,768 misses on a table of 32,768 rows. A hit on text uses an independently created name with the same bytes. The machine was also running verification jobs.

Each process discarded four warmups and recorded 51 observations per operation. A pilot alternated the original and updated builds in the order ABBA BAAB. The second run reversed that order and repeated it three times. The [table checker](../tests/oracles/tables.blast) accepted each report. Times below are microseconds per batch.

| Run | Keys | Samples per build | Mean before | Mean after | Median before | Median after | Slowest before | Slowest after |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Pilot | Integer | 204 | 947.058 | 908.101 | 927.875 | 898.000 | 1680.250 | 1571.500 |
| Pilot | Text | 204 | 1785.158 | 1740.825 | 1732.062 | 1699.167 | 4098.041 | 3146.084 |
| Repeat | Integer | 612 | 948.827 | 929.923 | 930.604 | 896.646 | 2826.542 | 8522.125 |
| Repeat | Text | 612 | 1793.980 | 1742.653 | 1733.917 | 1692.354 | 5482.625 | 3995.125 |

The means and medians fell in both runs. The slowest integer batch in the second run took 8.52 ms with the updated build. These observations leave worst-case latency open.

### Removing a block of rows

`removeMiddle` and `removeNames` delete the 16 rows starting at index 16,384 in reverse order. Each run starts with a shared table of 32,768 integer keys or their `asset/` names. After timing, the benchmark checks every position and lookup against the input and checks the original snapshot. `removeTail` uses the same loop at the end of the integer table.

When capacity stays fixed, the [runtime](../library/tables.blast) repairs one chain and updates the row numbers in the index. The old version rebuilt the entire index after each middle removal. Both retained 786,588 managed bytes and made four managed allocations per result. Middle removal now detaches the shared index, for four buffer copies in place of three. Removing the last rows took four copies on both builds.

We used Blast native objects with the system linker and managed accounting on an Apple M4 Max running macOS 27.2.1 Arm64. The monotonic clock reported 42 ns resolution. A is the earlier version. The pilot ran A B B A B A A B. The repeat reversed that order and ran it three times. Each process discarded four warmups and kept 51 observations per workload. The table gives mean / slowest time in microseconds over 204 or 612 measurements per build. Other verification jobs were running.

| Removed rows | A, 204 | B, 204 | A, 612 | B, 612 |
|---|---:|---:|---:|---:|
| Last 16 integers | 14.68 / 21.54 | 14.71 / 37.17 | 17.78 / 101.58 | 17.64 / 98.79 |
| Middle 16 integers | 1,933.00 / 2,393.50 | 327.53 / 351.17 | 2,038.16 / 5,141.58 | 352.49 / 635.29 |
| Middle 16 names | 3,323.12 / 4,820.00 | 371.75 / 491.04 | 3,571.83 / 6,114.00 | 402.35 / 2,226.17 |

Tail removal kept a similar mean and had a higher maximum in the pilot. Middle removal still takes time proportional to table size because it preserves row order.

### Compact table indexes

The [table index](../library/tables.blast) uses four bytes per bucket through 2,147,483,648 rows. A full table of 32,768 integers retained 786,588 managed bytes, down from 1,048,732. A table of 1,048,576 integer keys and values retained 25,165,980 bytes, down from 33,554,588. Each key was `131071 * i - 43` and each value was `2 * i`. We checked every lookup. These totals cover the table and its buffers. They exclude the input keys and any short-lived storage.

The [table benchmark](../bench/tables.blast) also checks 32,768 hits interleaved with 32,768 misses. It looks up text keys built separately from the stored keys. Both lookup workloads had zero managed allocations and copies. Inserting 32,768 keys used 45 managed allocations and zero buffer copies per table on both builds.

We used an Apple M4 Max running macOS 27.2.1 Arm64, Blast native objects, the system linker, managed accounting and a monotonic clock with 42 ns resolution. A is the previous index. B is the compact version. Each process discarded four warmups and kept 51 samples per workload. We ran B A A B A B B A three times, then A B B A B A A B four times. Each cell gives mean / median / slowest time in microseconds over the indicated samples per build. Other builds and tests were active.

| Operation | A, 612 | B, 612 | A, 816 | B, 816 |
|---|---:|---:|---:|---:|
| Insert integers | 923.54 / 913.65 / 1136.13 | 715.64 / 710.52 / 886.79 | 987.46 / 959.25 / 2965.83 | 787.40 / 738.69 / 9302.00 |
| Insert names | 1337.62 / 1329.44 / 1632.17 | 1112.99 / 1099.38 / 1934.79 | 1457.70 / 1395.48 / 7974.88 | 1216.38 / 1152.10 / 14661.71 |
| Distinct integers | 747.15 / 737.94 / 1015.42 | 659.11 / 652.44 / 1306.92 | 808.94 / 778.69 / 6710.33 | 712.87 / 681.60 / 5117.75 |
| Distinct text | 703.85 / 696.77 / 1049.33 | 689.75 / 683.75 / 908.29 | 757.50 / 734.17 / 3908.46 | 745.24 / 714.58 / 6618.17 |
| Distinct by remainder | 427.61 / 421.48 / 765.21 | 404.77 / 399.27 / 720.92 | 462.52 / 440.25 / 8353.75 | 446.33 / 416.85 / 3754.71 |
| Remove last 16 | 19.68 / 19.33 / 51.54 | 53.28 / 15.21 / 23046.21 | 21.53 / 19.60 / 549.29 | 16.45 / 15.17 / 158.83 |
| Insert registers | 35.26 / 34.23 / 47.67 | 28.78 / 28.04 / 38.83 | 37.65 / 35.58 / 952.25 | 30.90 / 28.96 / 682.04 |
| Insert doubled names | 31.14 / 30.38 / 44.58 | 25.46 / 24.79 / 36.79 | 32.90 / 32.17 / 128.21 | 27.28 / 26.21 / 284.42 |
| Lookup integers | 953.78 / 942.85 / 1726.50 | 958.25 / 954.60 / 1340.88 | 1063.35 / 996.23 / 18184.00 | 1038.40 / 996.44 / 5311.63 |
| Lookup text | 1912.95 / 1905.29 / 3195.00 | 1892.46 / 1848.23 / 19372.25 | 2081.81 / 1950.44 / 10675.08 | 1989.48 / 1894.90 / 7794.71 |

Average insertion time fell in both runs. Integer lookup changed little. The slowest tail removal in the first run was 23.05 ms, enough to raise the mean above the earlier version despite a lower median. The repeat had a lower mean. Several other maxima increased as well.

We kept the three pilots below. The first used helpers to access each bucket. The second moved the width choice into the rebuild loop. The third also skipped reservation for privately owned columns with spare capacity, as in the two longer runs. Each pilot used A B B A B A A B with four processes per build. Each cell gives mean / slowest time in microseconds over 204 samples.

| Operation | A1 | B1 | A2 | B2 | A3 | B3 |
|---|---:|---:|---:|---:|---:|---:|
| Insert integers | 902.11 / 2442.17 | 981.87 / 2590.92 | 868.29 / 956.67 | 865.21 / 994.42 | 944.64 / 3864.00 | 733.98 / 3059.21 |
| Insert names | 1288.02 / 2802.71 | 1374.21 / 3171.00 | 1259.82 / 1341.00 | 1268.60 / 1393.13 | 1346.65 / 3032.21 | 1542.55 / 35689.08 |
| Distinct integers | 729.35 / 1678.71 | 795.68 / 1659.42 | 701.61 / 762.46 | 719.71 / 827.75 | 769.25 / 5789.75 | 755.20 / 14113.96 |
| Distinct text | 689.39 / 1474.96 | 723.18 / 2909.83 | 659.55 / 709.50 | 676.96 / 1638.92 | 705.79 / 2117.38 | 784.89 / 12838.96 |
| Distinct by remainder | 421.67 / 932.88 | 440.84 / 956.83 | 397.52 / 462.17 | 408.03 / 459.92 | 426.11 / 1231.67 | 434.69 / 4188.33 |
| Remove last 16 | 18.99 / 47.13 | 14.47 / 42.63 | 17.59 / 49.50 | 13.50 / 59.83 | 20.71 / 109.58 | 16.44 / 99.08 |
| Insert registers | 33.52 / 93.21 | 34.58 / 83.83 | 32.27 / 51.42 | 32.00 / 39.96 | 34.80 / 72.92 | 30.22 / 288.17 |
| Insert doubled names | 29.98 / 66.33 | 32.06 / 78.29 | 28.90 / 34.54 | 29.65 / 40.88 | 31.18 / 68.17 | 26.92 / 210.92 |
| Lookup integers | 932.50 / 1846.42 | 986.27 / 10684.67 | 893.63 / 987.71 | 898.05 / 958.46 | 952.05 / 1582.38 | 1067.84 / 10965.96 |
| Lookup text | 1858.86 / 4836.58 | 1867.57 / 4369.88 | 1766.65 / 2091.00 | 1724.62 / 2471.46 | 2029.94 / 11737.71 | 2193.57 / 17032.33 |

### Rebuilding a table

Growth, shrinking and partial slices rebuild the lookup index. The keys are already distinct. The [runtime](../library/tables.blast) now skips occupied buckets without comparing their keys. A new insertion still checks for an existing key before adding a row.

We ran the same table workloads on an Apple M4 Max running macOS 27.2.1 Arm64, using native objects, the system linker and managed accounting. The monotonic clock resolution was 42 ns. Each process discarded four warmups and kept 51 observations per workload. The pilot ran A B B A B A A B with the old version first. The repeat reversed the order and ran it twice. Each cell gives mean / slowest time in microseconds.

| Operation | Pilot old, 204 | Pilot new, 204 | Repeat old, 408 | Repeat new, 408 |
|---|---:|---:|---:|---:|
| Insert 32,768 integers | 974.42 / 2,299.00 | 922.48 / 2,105.96 | 974.74 / 5,368.08 | 895.91 / 2,128.17 |
| Insert 32,768 names | 1,433.91 / 3,463.67 | 1,360.87 / 2,963.13 | 1,446.76 / 6,054.71 | 1,330.66 / 3,323.96 |
| Distinct integers | 803.31 / 2,446.17 | 758.62 / 3,282.21 | 782.75 / 1,735.38 | 728.29 / 1,629.17 |
| Distinct names | 706.05 / 1,559.71 | 704.40 / 1,584.04 | 696.06 / 2,707.58 | 677.93 / 1,351.21 |
| Distinct by remainder | 431.72 / 925.13 | 421.44 / 926.50 | 421.70 / 1,129.21 | 417.10 / 1,237.21 |
| Remove last 16 rows | 19.50 / 70.50 | 19.47 / 61.00 | 18.56 / 75.67 | 19.22 / 121.92 |
| Insert 900 register names | 37.03 / 110.42 | 34.48 / 51.29 | 36.27 / 384.50 | 33.33 / 108.75 |
| Insert 900 doubled names | 32.97 / 67.25 | 30.86 / 35.88 | 32.55 / 129.25 | 30.02 / 71.67 |

Both insertion workloads improved on average in both runs. Several maxima rose. Removing the last 16 rows keeps the index size and skips rebuilding. This control was slightly slower on the repeat. Other builds and tests were active during measurement.

### Short table keys

The compiler creates names such as `r100`. The [table index](../library/tables.blast) reads the first and last four bytes of a short text key. For a four-byte key the two reads are identical. Combining the upper and lower halves at bit 32 cancelled the varying low bits. With 2,048 slots all 900 names from `r100` through `r999` started at the same slot. Folding at bit 29 spreads these names over the table. The lookup still compares complete keys and preserves insertion order.

Two workloads of `./blast bench tables` insert those 900 names and 900 doubled names such as `r100r100`. Each builds a fresh table. After timing, the benchmark checks every key, value and position. To compare older releases, build the same benchmark source with both runtime versions.

We ran four processes per build on an Apple M4 Max running macOS 27.2.1 Arm64 with Blast native objects, the system linker, managed accounting on and a 42 ns monotonic clock. The order was A B B A B A A B. Each process discarded four warmups and kept 51 observations per workload. Each cell below gives mean / slowest time in microseconds over all 204 observations. The short tables each took 30 managed allocations and zero buffer copies on both builds.

| Operation | Original | New |
|---|---:|---:|
| Insert 900 register names | 2,081.72 / 13,723.29 | 36.42 / 87.38 |
| Insert 900 doubled names | 1,518.06 / 11,812.17 | 32.46 / 208.00 |
| Insert 32,768 integers | 1,060.00 / 3,436.54 | 988.16 / 3,853.38 |
| Insert 32,768 asset names | 1,556.52 / 7,480.96 | 1,461.98 / 4,415.92 |
| Distinct integers | 908.76 / 7,754.33 | 901.70 / 5,964.17 |
| Distinct text | 727.26 / 5,601.46 | 711.29 / 3,676.04 |
| Distinct by key | 455.26 / 4,089.21 | 439.35 / 1,468.00 |
| Remove last 16 rows | 21.01 / 135.21 | 19.61 / 116.63 |

Other jobs were running. The small differences in the six controls include a higher maximum for integer insertion. The clearest improvement is for the two repeated patterns.

### Table measurements

On the 32,768 inputs above, removing the last 16 rows from a shared table averaged 18.54 µs after the changes. The original implementation rebuilt its index on every removal and averaged 1,864.42 µs. The smaller columns reduced retained storage, with a cost on insertion compared with bucket reuse alone.

Each cell shows mean / maximum in microseconds for 612 measured operations. All three checkouts used the same workload. We ran all six possible orders twice with one process per build in each round. Each process discarded four warmups and retained all 51 timings, including interruptions.

| Operation | Original `a31b813` | Reuse buckets `203ba63` | Smaller columns `1c8a73d` |
|---|---:|---:|---:|
| Insert integers | 726.58 / 1,307.83 | 669.63 / 1,281.63 | 707.82 / 1,254.42 |
| Insert text | 1,127.70 / 2,262.92 | 1,010.88 / 1,836.38 | 1,049.65 / 1,821.92 |
| Distinct integers | 720.70 / 1,330.42 | 676.78 / 1,869.83 | 596.58 / 1,181.21 |
| Distinct text | 618.48 / 1,136.04 | 447.09 / 1,015.08 | 401.35 / 899.58 |
| Distinct by key | 387.33 / 870.29 | 357.38 / 841.17 | 316.77 / 842.58 |
| Remove last 16 | 1,864.42 / 2,918.71 | 17.86 / 177.42 | 18.54 / 83.88 |

The host was an Apple M4 Max running macOS 27.2.1, Darwin 27.2.0 Arm64. Blast used native code with managed accounting enabled. The runtime used Apple Clang 21.0.0 with `-std=c11 -O2 -fno-strict-aliasing`. The reported clock resolution was 42 ns.

| Operation | Allocations before / after | Retained bytes before / after |
|---|---:|---:|
| Insert integers or text | 45 / 45 | 1,572,892 / 1,048,732 |
| Distinct integers | 45 / 31 | 524,257 / 262,177 |
| Distinct text | 39 / 27 | 131,041 / 65,569 |
| Distinct by key | 51 / 39 | 131,041 / 65,569 |
| Remove last 16 | 19 / 4 | 1,048,732 / 1,048,732 |

Removal detached four buffers in the final build. The original detached three and allocated fresh indexes. The other operations made zero buffer copies in all three builds. Across 12 processes per build, mean / largest peak resident memory from `/usr/bin/time -l` was 11,631,275 / 13,254,656 bytes, 11,494,741 / 13,221,888 bytes and 10,102,101 / 11,485,184 bytes in commit order.

## Integer sets

```sh
./blast test --mutate bench/sets.blast
./blast bench sets
./blast bench sets --json | ./blast tests/oracles/sets.blast
```

The [set workload](../bench/sets.blast) compares [insertion-ordered sets](../library/README.md#sets) and [bit sets](../library/README.md#bit-sets) for IDs from 0 through 65,535. The input maps each index `i` to `(40503 * i + 7) % 65536`. It checks that every ID occurs exactly once.

- Full construction starts with an empty set and inserts all 65,536 IDs. Sparse construction inserts the first 32 IDs into a fresh set. Both timings include construction and exclude validation. The bit sets reserve the entire domain in both cases.
- Each lookup pass visits the full permutation in a set containing all even IDs. Half the lookups succeed. The benchmark checks every expected membership before timing and the sum of matching IDs, 1,073,709,056, after each timed pass.

The two representations alternate order. The [report checker](../tests/oracles/sets.blast) verifies 51 measurements after four warmups per operation, including allocation and copy counts. Reported bytes cover the managed storage retained by one result. Inputs and lookup tables built before timing are excluded. Peak process memory includes other storage such as the stack, executable and allocator.

### Set measurements

At `cc8714a`, twelve native processes ran on an Apple M4 Max with macOS 27.2.1 arm64. Apple Clang 21.0.0 built the runtime with `-std=c11 -O2 -fno-strict-aliasing`. Managed accounting was enabled. The clock reported 42 ns resolution.

| Operation | Mean / slowest (µs) | Allocations | Retained bytes |
|---|---:|---:|---:|
| Insert 65,536 into Set | 1,720.15 / 2,115.17 | 50 | 2,097,349 |
| Insert 65,536 into BitSet | 500.87 / 615.04 | 3 | 8,282 |
| Insert 32 into Set | 1.76 / 11.75 | 17 | 1,221 |
| Insert 32 into BitSet | 0.53 / 6.33 | 3 | 8,282 |
| Scan 65,536 in Set | 787.97 / 1,010.17 | 0 | 0 |
| Scan 65,536 in BitSet | 221.94 / 264.29 | 0 | 0 |

Each row has 612 timed observations with no zero readings. Allocations and retained bytes are per operation. No measured pass copied a buffer. At full density the packed representation used about 1/253 of the managed storage of the ordered set. At 32 members the ordered set used about 1/7 of the packed set's storage. A set that must preserve insertion order also needs different behavior from a bit set.

## JSON

```sh
./blast bench json
./blast bench json --json | ./blast tests/oracles/json.blast
```

The [workload](../bench/json.blast) uses 2,048 records with signed integers, Booleans and four kinds of labels. The labels exercise ASCII, multibyte text, a line break and a quote with a backslash. It constructs both the compact reference and the indented input without using the JSON reader or writer.

Each run records four warmups and 51 samples per operation. Encoding measures `toJSON(entries)`. Validation parses the indented document into `JSON` and reads the compact byte length. Typed decoding parses the same input into `Entry[]`. Each interval includes one result barrier. After each interval the program compares all bytes or checks each field in order.

The [report checker](../tests/oracles/json.blast) verifies the sample counts, ranks, means and memory accounting. Allocation and copy counts sum the 51 measured samples. Retained storage describes one result, including spare capacity. The encoder can grow the output buffer. A separate allocation per record fails the check.

On this input validation has a budget of 32 managed allocations and one buffer copy per document. Typed decoding allows two allocations per row and 32 for the whole document. The [reader checks](../tests/compiler/decoding.blast) also reverse the keys of 512 records and require identical allocation counts. These limits apply to the two fixtures. Larger records, defaults and nested collections can require more work.

### JSON measurements

The same program read 96,405 indented bytes and produced 88,213 compact bytes from the 2,048 records above. Each build used its own compiler and library. Runs rotated through all five starting positions twice. All 50 reports passed the result and measurement checks. The last two builds also passed the current allocation limits.

The host was an Apple M4 Max running macOS 27.2.1 arm64 with a 42 ns clock resolution. Blast emitted native instructions. Apple Clang 21.0.0 built the runtime with `-std=c11 -O2 -fno-strict-aliasing`. Managed accounting was on. Each time is **mean / slowest** in microseconds across 510 timed samples per operation, 51 after four warmups in each of ten processes. Peak RSS is mean / largest in bytes from `/usr/bin/time -l` for those ten processes.

| Compiler and library | Encode | Validate | Decode into `Entry[]` | Peak RSS |
|---|---:|---:|---:|---:|
| `803cbb4` | 305.68 / 402.46 | 2,266.46 / 2,911.50 | 4,877.48 / 5,838.00 | 3,686,400 / 3,801,088 |
| `1a7fd26` | 143.58 / 180.79 | 1,757.13 / 2,420.25 | 4,172.01 / 5,302.42 | 3,712,614 / 3,850,240 |
| `2d6d5c4` | 142.92 / 183.38 | 983.74 / 1,280.38 | 3,302.52 / 4,311.33 | 3,848,602 / 3,948,544 |
| `0e574dc` | 145.53 / 223.13 | 996.26 / 1,427.54 | 2,232.27 / 3,149.29 | 3,747,021 / 3,768,320 |
| `7304585` | 144.86 / 175.00 | 981.36 / 1,187.38 | 2,212.66 / 2,563.96 | 3,740,467 / 3,768,320 |

The following counts are **managed allocations / buffer copies per operation**. The output bytes and decoded fields matched throughout. The largest reductions came from writing directly to the output, compacting each input once and sharing a checked field layout across records. Process memory also includes the executable, runtime and allocator. The smallest mean peak RSS was in the first build.

| Compiler and library | Encode | Validate | Decode into `Entry[]` |
|---|---:|---:|---:|
| `803cbb4` | 11,278 / 2,049 | 77,844 / 24,577 | 144,416 / 34,817 |
| `1a7fd26` | 14 / 1 | 45,588 / 16,385 | 100,384 / 26,625 |
| `2d6d5c4` | 14 / 1 | 8,205 / 2,049 | 61,977 / 5,121 |
| `0e574dc` and `7304585` | 14 / 1 | 8,205 / 2,049 | 23,065 / 5,121 |

### Short object keys

The [validator](../library/formats/json.blast) can hold four names of up to seven UTF-8 bytes each in local integers. A leading one preserves the length even for the empty name or one containing zero bytes. Escapes are decoded before comparison. Longer names and additional keys use the existing list and index. The [boundary tests](../tests/compiler/json-input.blast) include escaped duplicates on both paths.

The same 2,048 records ran on an Apple M4 Max with macOS 27.2.1 arm64, Blast native objects, the system linker and managed accounting enabled. The clock reported 42 ns resolution. Twelve processes per build each ran four warmups and 51 measured iterations per operation. The order was old, new, new, old repeated six times. Other verification suites were running.

| Operation | Previous mean / slowest (µs) | Short keys mean / slowest (µs) | Allocations before / after | Copies before / after |
|---|---:|---:|---:|---:|
| Encode | 269.78 / 16,347.08 | 248.13 / 4,523.58 | 14 / 14 | 1 / 1 |
| Validate | 1,279.45 / 33,535.58 | 951.11 / 24,219.42 | 8,205 / 13 | 2,049 / 1 |
| Decode | 2,457.57 / 15,936.83 | 2,281.03 / 31,228.17 | 23,065 / 14,873 | 5,121 / 3,073 |

Each time covers 612 samples. Allocation and copy counts are per operation. The encoder was unchanged, so its timing variation gives a sense of run-to-run noise. Validation and decoding used fewer allocations in every process. Decoding had a larger worst sample in this run.

### Typed JSON arrays

The [decoder](../compiler/src/ir/decoding.blast) reads each child from the validated source as it fills the result. It formats the array index only when an error or a nested path needs it. The [regression tests](../tests/compiler/decoding.blast) check that an invalid third item leaves 4,096 later numbers untouched and a late error releases the decoded prefix. The reader still validates the entire document before applying the schema.

On the same 2,048 records, the following run used an Apple M4 Max on macOS 27.2.1 arm64, default Blast native objects, the system linker, `BLAST_NO_CACHE=1` and `BLAST_MEMORY_AUDIT=1`. The clock resolution was 42 ns. Twelve process pairs alternated which build ran first, each with four warmups and 51 timed samples per operation. Other tests were running on the host.

| Typed decode | Previous reader | One child at a time |
|---|---:|---:|
| Mean of 612 samples (µs) | 2,068.29 | 1,897.55 |
| Slowest sample (µs) | 20,466.33 | 18,650.17 |
| Managed allocations per call | 14,872 | 12,824 |
| Buffer copies per call | 3,073 | 1,025 |
| Result bytes | 213,537 | 213,537 |

For a separate memory check, each fresh process decoded an already validated array of 65,536 copies of `{"id":12345,"name":"oak","ok":true}` into records with integer, text and Boolean fields. The three runs per build agreed on every count. Peak managed storage fell from 14,483,699 to 8,980,693 bytes. Both readers retained 6,619,169 bytes for the completed list. These counts exclude the native stack and the allocator's bookkeeping.

### Scalar fields in records

For records consisting of `int`, `bool` and `text` fields, the [decoder](../compiler/src/ir/decoding.blast) keeps byte offsets into the validated document. One index serves the entire array. The [reader](../library/json.blast) clears the index before each object and checks all its field names before converting values in declaration order. An omitted field can use its default. An explicit `null` still produces a type error at that field.

The [JSON workload](../bench/json.blast) above ran on an Apple M4 Max with macOS 27.2.1 arm64, default native objects, the system linker, `BLAST_NO_CACHE=1` and `BLAST_MEMORY_AUDIT=1`. The clock resolution was 42 ns. Twelve pairs of processes alternated launch order. Each process recorded four warmups and 51 measured calls per operation. Other checks ran on the same host.

| 2,048 records | Before (`9cb0f87`) | Shared index |
|---|---:|---:|
| Mean decode time across 612 samples (µs) | 1,508.17 | 1,012.03 |
| Slowest decode (µs) | 1,659.75 | 1,122.83 |
| Managed allocations per decode | 12,824 | 4,633 |
| Buffer copies per decode | 1,025 | 1,025 |
| Result bytes | 213,537 | 213,537 |
| Benchmark executable bytes | 130,408 | 127,672 |

The mean decode time fell in all 12 pairs. Validation alone averaged 699.24 and 704.98 µs with slowest samples of 808.67 and 1,531.33 µs. Encoding averaged 211.75 and 211.86 µs with slowest samples of 245.71 and 241.75 µs. The measurements include the result barrier. Field comparisons run after each timed decode.

The later [direct scalar append](ARCHITECTURE.md#building-text) removed 512 temporary strings from this workload. Each of the 512 labels containing an escaped line break now appends its code point directly to the label buffer.

### Nested records and JSON strings

A typed child record now starts at its position in the original document. It can read its own fields without copying the rest of the subtree. A fresh process reading 96 linked records with a 131,072-byte payload at the end used 162,607 extra managed bytes at peak, down from 12,695,541. The input occupied 132,700 bytes. Both versions kept 136,577 bytes while the result was live and released them after use. The [storage test](../tests/compiler/nested-storage.blast) also checks every level and the full Unicode payload. Managed bytes exclude stack and operating system storage.

The separate timing comparison below uses that record reader in both builds. It changes the [string scan](../library/field_scan.blast) in validation, reading and writing. The scanner finds control bytes, quotes and backslashes eight bytes at a time. Only the final short span uses individual byte loads. The [diagnostic tests](../tests/compiler/json-input.blast) check every control byte at 32 positions.

The host was an Apple M4 Max running macOS 27.2.1 Arm64. Both builds used native Blast objects, the system linker, `BLAST_NO_CACHE=1` and `BLAST_MEMORY_AUDIT=1`. The monotonic clock reported 42 ns resolution. Thirty-two process pairs alternated which version ran first. Each process used four warmups and 15 timed operations per input, giving 480 samples per build and input. The inputs were already in memory. Other checks ran on this host.

| Input and operation | Earlier mean / slowest (µs) | Word scan mean / slowest (µs) |
|---|---:|---:|
| Decode 64 linked records, sum their IDs and count the final payload bytes, 132,156 bytes | 13,395.74 / 16,778.71 | 1,556.20 / 2,728.08 |
| Decode one string, 131,074 bytes | 197.40 / 293.08 | 47.61 / 132.50 |
| Encode the same text, 131,072 bytes | 90.93 / 217.13 | 24.76 / 46.04 |
| Decode consecutive escapes, 65,538 bytes | 758.04 / 2,855.67 | 759.97 / 1,014.08 |
| Encode consecutive special bytes, 16,384 bytes | 244.23 / 341.71 | 247.27 / 313.67 |
| Decode 8,192 short strings and sum their byte lengths, 54,273 bytes | 932.07 / 2,204.33 | 889.49 / 2,201.50 |

The long text repeated `λ📕{}` 16,384 times. The dense input repeated backslash, quote, U+001F and U+0000. The array repeated `["Tea","茶","","€9","Plan A","🪐","a","12345678"]` in one flat list. The earlier prototype slowed both dense operations by over 10% on average. Handling neighboring escapes directly narrowed those regressions to 0.25% for reading and 1.24% for writing. The final benchmark executable grew from 106,712 to 106,904 bytes. Nested scans can still visit a long string at each level.

### Lists of scalar values

The [array readers](../library/json.blast) can read an integer, Boolean or string directly from a validated document. The [tests](../tests/compiler/decoding.blast) include the two signed integer limits, wrong types, oversized numbers, fractions and exponents. The integer reader accepts only the same whole-number spelling as `JSON.int()`.

Each input below held 4,096 values. The timer covered `decode` through reading the list length. Every result was compared with the original list outside the timer. Both builds ran on an Apple M4 Max with macOS 27.2.1 arm64, default native objects, the system linker, `BLAST_NO_CACHE=1` and `BLAST_MEMORY_AUDIT=1`. The clock resolution was 42 ns. Twelve process pairs alternated which build ran first. Each process ran four warmups and 51 measured samples per operation while other suites ran.

| Input | Prior mean / slowest (µs) | Direct mean / slowest (µs) | Allocations before / after |
|---|---:|---:|---:|
| Eight integers repeated, including zero and both signed limits | 330.18 / 1,090.29 | 66.48 / 396.46 | 4,108 / 12 |
| Alternating true and false | 185.21 / 1,929.46 | 20.09 / 191.58 | 12 / 12 |
| Eight strings repeated, including empty, escaped and Unicode text | 469.73 / 3,209.38 | 218.74 / 2,134.58 | 8,204 / 4,108 |

Each timing covers 612 samples. Allocation counts are per call and include result growth. Both string readers made 1,024 managed buffer copies per call. Neither of the other inputs required a copy.

## Managed storage

### Starting with an empty list

```sh
BLAST_MEMORY_AUDIT=1 ./blast test tests/compiler/formula-defaults.blast
BLAST_MEMORY_AUDIT=1 ./blast test tests/compiler/parallel-buffers.blast
./blast emit tests/compiler/formula-defaults.blast
```

The [empty-list test](../tests/compiler/formula-defaults.blast) creates `int[]`, `text[]` and `bool?[]` and saves two snapshots. Creating the three empty lists took three managed allocations before the change and zero afterwards. Appending one item to each needs three allocations in total, with no buffers copied. Appending again after saving a nonempty snapshot keeps the old contents intact. The [parallel test](../tests/compiler/parallel-buffers.blast) checks each row after up to 513 tasks start from the same empty list.

In the emitted instructions, `user_empty_words` and `user_empty_refs` hold the two layouts. The [runtime](../library/storage.blast) uses the layout to decide whether a later write must retain an element. The empty list stays distinct from a missing optional list.

### Starting with an empty table

The [table tests](../tests/compiler/table-edits.blast) start four tables with integer and text keys and values in all four combinations. Keeping snapshots, looking up a missing key and removing a missing key require no managed storage. Before sharing empty tables, construction alone used 16 allocations for those four tables. After one insertion per table the total fell from 24 to 16. Each table needs a header, two columns and a bucket index. No existing rows need copying.

```sh
BLAST_MEMORY_AUDIT=1 ./blast test tests/compiler/table-edits.blast
./blast emit tests/compiler/table-edits.blast
```

The [growth checks](../tests/compiler/table-edits.blast) also verify retained bytes for populated tables at capacity boundaries, including 65,537 rows. A table that becomes empty after removal can still own allocated storage.

### Empty slices

A valid empty slice has a value. For example, `[1, 2].get(2..)` gives `[]` while `[1, 2].get(3..)` gives `nil`. A partial slice with zero items can use immutable storage. The first write chooses a fresh buffer with the correct layout, even for a list of lists or a table with text keys.

```sh
BLAST_MEMORY_AUDIT=1 ./blast test tests/compiler/slices.blast
BLAST_MEMORY_AUDIT=1 ./blast test tests/compiler/table-edits.blast
```

The [slice test](../tests/compiler/slices.blast) reads empty slices of two lists, text and bytes, packs an empty list, joins empty byte buffers and maps an empty range to zeroes. Those reads take zero managed allocations. Writing once to each of the four slices takes four allocations in total. The [table test](../tests/compiler/table-edits.blast) slices all four combinations of key and value layout. Reading takes zero allocations and the four first inserts take 16. Both tests keep snapshots across the writes and check the original inputs.

### Asking for the length of a slice

```sh
./blast bench slices
./blast bench slices --json | ./blast tests/oracles/slices.blast
```

The [benchmark](../bench/slices.blast) starts with 4,096 records or integers. `middle` reads the endpoint fields and checks the length of the intervening list in 4,096 matches. `windows` reads 4,098 optional widths, from the full list through empty intervals and one invalid range. `portions` adds the lengths of both halves at each of 4,096 split points. The [compiler](../compiler/src/ir/slice_lengths.blast) can answer all three without allocating a slice. A program that reads or edits the selected elements still needs their contents.

On an Apple M4 Max running macOS 27.2.1 arm64, both compilers used `./blast build`, native objects, the system linker, `BLAST_NO_CACHE=1` and `BLAST_MEMORY_AUDIT=1`. The monotonic clock reported 42 ns resolution. Twenty alternating pairs of processes each discarded four warmups and kept 51 observations per workload. Times are **mean / slowest in µs per batch**, from 1,020 observations per build and workload on a shared host. The linked binaries both occupied 64,888 bytes.

| Workload | Before | With the slice pass | Managed allocations per batch |
| --- | ---: | ---: | ---: |
| Middle of a record list | 33,312.492 / 40,791.708 | 3.457 / 35.375 | 4,096 → 0 |
| Optional integer windows | 487.498 / 576.459 | 8.941 / 177.542 | 2,047 → 0 |
| Take and drop | 1,775.213 / 8,487.750 | 4.284 / 73.500 | 8,190 → 0 |

Every paired process mean fell. The large difference for records comes from skipping copies and reference count updates for 4,094 inner records each time. It measures repeated reads of the same input. It says little about the cost of producing the records or processing their contents.

An initial 16 pairs on the same host used only 128 matches per record batch. For those 816 observations per build the record times were 1,084.840 / 1,925.833 and 0.119 / 0.209 µs. The new mean spanned fewer than three clock ticks, so the benchmark now runs the longer batch. The original windows measured 475.511 / 2,776.416 and 8.345 / 9.458 µs. Take and drop measured 1,794.678 / 1,983.583 and 3.939 / 4.958 µs.

### Chained lengths and table pages

The same `slices` command now includes two more workloads. `pages` reads the length of `rows.drop(offset).take(256)` at all 4,096 offsets of an integer table. `narrow` reads the final length after eight alternating calls to `drop` and `take` at each offset of a 4,096-item integer list. The sums must be 1,015,936 and 130,160 respectively. The table version avoids rebuilding a lookup index for every page.

On an Apple M4 Max running macOS 27.2.1 arm64, both compilers used `./blast build`, native objects, the system linker, `BLAST_NO_CACHE=1` and `BLAST_MEMORY_AUDIT=1`. The clock resolution was 42 ns. Each of 20 process pairs alternated which executable ran first. Each process discarded four warmups and kept 51 observations per workload. Results below are **mean / slowest in µs per batch** across 1,020 measured batches per build. The benchmark executables occupied 83,160 and 82,888 bytes.

| Workload | Before | After | Managed allocations per batch |
| --- | ---: | ---: | ---: |
| Table pages | 25,288.493 / 143,847.083 | 3.974 / 13.750 | 31,740 → 0 |
| Eight list operations | 2,664.738 / 50,436.959 | 17.838 / 83.417 | 28,170 → 0 |
| Rest of a record list | 4.621 / 23.291 | 4.052 / 32.042 | 0 → 0 |
| Optional integer windows | 10.581 / 24.750 | 10.615 / 31.334 | 0 → 0 |
| Take and drop | 5.131 / 36.958 | 5.077 / 33.041 | 0 → 0 |

Table pages and the eight-operation chain had lower means in all 20 pairs. The optional windows mean rose 0.32% and its slowest observation also rose. Other checks were running on this machine. The timings include scheduling delays. Any code that looks up a row, saves a slice or reads its elements needs the actual data.

An earlier run on this host used 512 table offsets spaced eight apart. With the same 20-pair protocol, the page times were 2,845.698 / 3,984.458 and 0.485 / 0.750 µs. That last mean spanned about 12 ticks, so the longer run uses every offset. The same earlier run measured the list chain at 2,013.711 / 2,424.584 and 14.332 / 56.333 µs, the record rest at 3.412 / 16.875 and 3.216 / 22.625 µs, optional windows at 8.384 / 24.958 and 8.443 / 30.250 µs and take and drop at 3.957 / 25.500 and 3.933 / 18.583 µs.

### Reading one field from a returned record

In [Time Trial](../examples/workspace/apps/time-trial/src/drive.blast), steering needs just `this.position().lane`. Reading the whole position twice per update used to allocate two records. The [compiler](../compiler/src/ir/projections.blast) can now generate a version of the function that returns the lane directly. It still evaluates the other fields in order. A failure in the distance calculation still stops the call.

This works for a single immediate read from a small function that constructs a record of unmanaged fields or forwards such a call. Calls that keep the record use the original function. The compiler limits each function to two extra versions. It leaves managed records, debug routines and uncertain ownership alone.

```sh
BLAST_MEMORY_AUDIT=1 ./blast test tests/compiler/projections.blast
./blast emit tests/compiler/projections.blast
```

The [test program](../tests/compiler/projections.blast) checks that 1,200 lane reads through two calls allocate no records. It also keeps snapshots in closures, transfers complete records between workers and checks a failing field for exactly one visit. Look for calls beginning with `field_0_blast_f` in the emitted instructions.

For the driving measurement, we made a fresh driver on the Ridge course and reused an empty key list. We timed 1,200 calls to `driver.update` from 50 to 60,000 ms in 50 ms steps. Driver construction, terminal input, drawing, and reading the final position were outside the timer. Every run ended in lane 3 at 1,260 meters with 21 gates passed and 16 cones hit. After each batch, the change in live objects and managed bytes was zero.

| Compiler | Managed allocations per run | Mean | Slowest | Executable bytes |
|---|---:|---:|---:|---:|
| Before (`cf87541`) | 2,423 | 99.31 µs | 130.25 µs | 310,648 |
| With single-field returns | 23 | 47.23 µs | 57.25 µs | 310,712 |

We alternated which build went first across 20 pairs. Each process ran five warmups and 51 timed samples, for 1,020 samples per build. The host was an Apple M4 Max running macOS 27.2.1 Arm64, with 42 ns clock resolution and a Linux guest running concurrently. Both used native Blast code with managed accounting enabled. Apple Clang 21.0.0 built the runtime with `-std=c11 -O2 -fno-strict-aliasing`. The timing applies to the idle update loop with accounting enabled.

### Local optionals

```sh
./blast test bench/optionals.blast
./blast bench optionals
./blast bench optionals --json | ./blast tests/oracles/optionals.blast
```

Each [workload](../bench/optionals.blast) runs 100,000 iterations. `lookups` combines successful and missing lookups in a list, an integer table and a range. `ranges` uses literal ranges through indexing, endpoints and length. `history` reassigns an optional integer in a loop. `returns` keeps four optional results live across calls. The inputs and callbacks are ready before timing. Each workload checks its sum after every measurement. The [report checker](../tests/oracles/optionals.blast) checks the four warmups and 51 timed observations per loop and requires zero managed allocations, buffer copies and retained bytes.

The [lifetime tests](../tests/compiler/scalars.blast) also keep results across closures, writes and errors. The [compiler rules](ARCHITECTURE.md#local-scalar-optionals) preserve normal ownership when a result escapes.

The same source at `fd6ebd1` ran against each compiler and its matching library. The twelve pairs of processes alternated which build ran first. These are **mean / slowest** times in microseconds for 612 measured samples per loop and build, with four additional warmups per process. The host was an Apple M4 Max, macOS 27.2.1 arm64, 42 ns clock resolution. Both used native Blast and Apple Clang 21.0.0 with `-std=c11 -O2 -fno-strict-aliasing` for the runtime. Managed accounting was on.

| Compiler | Six lookups per iteration | Seven range operations per iteration | Peak RSS in bytes, mean / largest |
|---|---:|---:|---:|
| `2eed5f0` | 9,065.38 / 10,529.88 | 18,652.51 / 21,395.29 | 2,032,981 / 2,048,000 |
| `7304585` | 1,013.18 / 1,330.50 | 488.66 / 605.75 | 1,981,099 / 1,982,464 |

The lookup and range loops returned 580,000 and 2,024,992 in every sample. The earlier compiler made 560,000 and 1,062,500 managed allocations per sample. The later one made zero in both loops. Neither copied buffers or retained additional managed bytes. Peak RSS includes the entire process and comes from `/usr/bin/time -l` for twelve processes per build. Inputs, including the table and list, were already live before measurement.

#### Replacing an optional in a loop

The `history` loop keeps the preceding value while switching between a present zero, the current index, `nil`, a negative index and the previous value. Each group of five iterations beginning at `5k` contributes `13 - 10k`, with an extra 5 for the initial missing predecessor. Over 100,000 steps the required total is −1,999,639,995.

We ran the same three workloads with the compiler from `855305d` and with local assignments analyzed together. Across 18 pairs of processes each build ran first nine times. Each process had four warmups and 51 timed samples per workload. The table gives **mean / slowest** in microseconds over 918 timed samples per cell.

| Workload | Before | After |
|---|---:|---:|
| Optional history | 1,279.69 / 1,526.00 | 153.42 / 199.42 |
| Lookups | 1,129.43 / 1,338.50 | 1,126.95 / 1,617.25 |
| Ranges | 528.11 / 641.08 | 528.64 / 622.08 |

The host was an Apple M4 Max running macOS 27.2.1 Arm64 with 42 ns clock resolution. Both builds used native Blast, managed accounting on, and Apple Clang 21.0.0 with `-std=c11 -O2 -fno-strict-aliasing` for the runtime. Linux guests were running at the same time.

History went from 60,000 managed allocations per sample to zero. Both builds made zero buffer copies and retained zero bytes. Every sample matched its expected sum. Lookups and ranges used no managed allocations in either build. Their means changed by less than 0.3%, and the slowest lookup took longer after the change. Both executables were 212,104 bytes.

#### Returning an optional from a helper

The `returns` loop combines a forwarded reading, an even sample, a correction and a lookup in `[1, 0, -7]`. Over 100,000 iterations their sums, including fallback values, are 6,666,433,340, 2,500,500,000, −1,250,024,993 and 125,000. Every sample returned 7,917,033,347.

We compiled the same four workloads with `ee2a943` and with private scalar returns. In 18 pairs of processes each build ran first nine times. Each process ran four warmups and 51 timed samples per workload. The table shows **mean / slowest** in microseconds over 918 timed samples per cell.

| Workload | Before | After |
|---|---:|---:|
| Returned optionals | 5,632.85 / 6,390.13 | 1,240.88 / 1,442.29 |
| Optional history | 159.13 / 240.25 | 157.19 / 201.33 |
| Lookups | 1,178.67 / 1,496.92 | 1,142.54 / 1,451.79 |
| Ranges | 539.79 / 706.58 | 543.66 / 673.71 |

The host was an Apple M4 Max running macOS 27.2.1 Arm64 with 42 ns clock resolution. Both builds used native Blast, managed accounting on, and Apple Clang 21.0.0 with `-std=c11 -O2 -fno-strict-aliasing` for the runtime. Linux guests were running concurrently.

Returned optionals went from 291,665 managed allocations per sample to zero. The other loops had zero managed allocations throughout. Both builds copied zero buffers and retained zero additional bytes. The executable grew from 213,144 to 213,192 bytes. These results describe this loop with local consumers. A caller that stores a result in a collection still needs an ordinary managed value.

### Local scalar records

```sh
./blast test bench/records.blast
./blast bench records
./blast bench records --json | ./blast tests/oracles/records.blast
```

The first four [workloads](../bench/records.blast) each process 100,000 vectors with fields `i`, `2 * i` and `i % 5`, starting at zero. The direct loop constructs each vector locally. The next reads the fields through a wrapper. The third keeps the previous vector while replacing the current one. The fourth receives `nil` at every index where `i % 4 === 1` and adds 31 there.

Every sample checked its sum. In order, the results were −4,999,750,000, 25,000,350,000, 4,999,949,998 and 11,250,850,000. The [report checker](../tests/oracles/records.blast) checks the sample counts, timings and storage counters. The [lifetime tests](../tests/compiler/projections.blast) also cover values that escape, coexist with a different record width or throw during construction.

We built the same source with `d3acc8b` and with [local scalar records](ARCHITECTURE.md#local-scalar-optionals). In 18 pairs of processes each build ran first nine times. Each process ran four warmups and 51 timed samples per workload. The table shows **mean / slowest** in microseconds over all 918 timed samples per cell. Allocation counts are per sample.

| Workload | Before | After | Managed allocations before | After |
|---|---:|---:|---:|---:|
| Construct locally | 1,502.82 / 7,239.25 | 68.48 / 6,205.08 | 100,000 | 0 |
| Return through a wrapper | 1,797.54 / 8,759.58 | 360.33 / 4,728.83 | 100,000 | 0 |
| Carry a previous value | 1,910.18 / 10,161.04 | 232.36 / 3,669.83 | 100,001 | 0 |
| Return an optional | 1,419.92 / 6,770.13 | 337.54 / 3,138.54 | 75,000 | 0 |

The host was an Apple M4 Max running macOS 27.2.1 Arm64 with 42 ns clock resolution. Both builds used native Blast with managed accounting enabled. Apple Clang 21.0.0 built the runtime with `-std=c11 -O2 -fno-strict-aliasing`. Linux guests ran concurrently. Individual samples took several milliseconds in both builds. Both copied zero buffers and retained zero additional bytes. The executable grew from 212,440 to 212,456 bytes.

#### Keeping a snapshot during updates

In the fifth workload, `updates`, a point starts at `(1, 3, 0)`. Each of 100,000 steps saves the previous point, increments `x`, decrements `y` and sets `z` to the previous `x` modulo five. The new `x` and previous `y` always sum to five. The five possible residues add ten every five steps. The expected total is 700,000.

We compiled the same five workloads with `693079a` and with [local field updates](ARCHITECTURE.md#updating-a-local-record). The host was an Apple M4 Max running macOS 27.2.1 Arm64, with 42 ns clock resolution and Linux guests running concurrently. Both builds used native Blast with managed accounting enabled and Apple Clang 21.0.0 with `-std=c11 -O2 -fno-strict-aliasing` for the runtime.

Each build ran first nine times in 18 pairs of processes. Every process ran four warmups and 51 timed samples per workload. Times show **mean / slowest** in microseconds over all 918 timed samples per cell.

| Workload | Before | After |
|---|---:|---:|
| Update fields | 2,957.49 / 7,463.17 | 75.09 / 256.67 |
| Construct locally | 64.61 / 231.38 | 64.08 / 554.67 |
| Return through a wrapper | 364.11 / 1,067.29 | 361.28 / 1,417.29 |
| Carry a previous value | 233.41 / 704.38 | 232.00 / 781.25 |
| Return an optional | 369.60 / 1,901.38 | 342.14 / 1,648.58 |

Each update sample went from 100,001 managed allocations and 100,000 buffer copies to zero of each. Both builds retained zero extra bytes. The other four loops made zero allocations and copies throughout. Three of their slowest samples took longer after the change. The executable shrank from 213,064 to 212,952 bytes.

#### Reading the last column of a transform

The sixth [record workload](../bench/records.blast) requests 100,000 optional 4×4 integer translation matrices. Every fifth call starting at index 1 returns `nil`. The other calls contribute the last column `[i, 2 * i, -i, 1]`. All odd numbers from 1 through 199,999 sum to 10,000,000,000. Skipping the 20,000 terms averaging 99,998 gives the expected sum of 8,000,040,000.

Both compilers built the same source with `./blast build`, native objects, the system linker, `BLAST_NO_CACHE=1` and `BLAST_MEMORY_AUDIT=1`. The host was an Apple M4 Max running macOS 27.2.1 Arm64. Clock resolution was 42 ns. We alternated which compiler's executable ran first in each pair. Each process ran four warmups and 51 measured samples per workload. Numbers below are **mean / slowest** in microseconds.

| Workload | Prior, concurrent builds | Wider records, concurrent builds | Prior, lighter load | Wider records, lighter load |
|---|---:|---:|---:|---:|
| Transform column | 2,913.66 / 39,408.88 | 357.98 / 16,461.50 | 2,163.47 / 2,592.46 | 251.72 / 680.58 |
| Construct locally | 63.33 / 1,747.33 | 78.54 / 4,319.42 | 56.98 / 170.54 | 56.21 / 170.42 |
| Return through a wrapper | 361.01 / 17,637.25 | 388.61 / 11,172.50 | 270.13 / 725.54 | 270.19 / 758.25 |
| Carry a previous value | 215.57 / 6,361.92 | 250.74 / 8,887.00 | 180.16 / 493.92 | 180.31 / 500.29 |
| Return an optional | 379.37 / 40,390.08 | 338.07 / 7,975.04 | 255.80 / 672.54 | 256.64 / 671.79 |
| Update fields | 78.54 / 2,671.46 | 81.45 / 1,615.83 | 65.12 / 191.17 | 65.48 / 191.08 |

The first run had 16 pairs and 816 samples per cell. The second had 24 pairs and 1,224 samples per cell. We kept every timed observation. The five smaller loops and their three vector helpers emitted identical Arm64 assembly. Their averages varied more during concurrent builds.

The transform loop used 80,000 managed allocations per sample before and zero after. The complete executable went from 83,032 to 83,016 bytes. The caller reads words 3, 7, 11 and 15 from its [return area](ARCHITECTURE.md#local-scalar-optionals). The [floating-point tests](../tests/compiler/projections.blast) also check independent workers, saved values and matrix edits.

### Collection blocks and exact durations

```sh
./blast bench expressions
./blast bench expressions --json | ./blast tests/oracles/expressions.blast
```

The [three workloads](../bench/expressions.blast) run 1,200 iterations per sample.

- `sales` scans prices 1 through 64 twice. It adds a fee of four to each sale above a rotating threshold. The four thresholds give 2,336, 2,331, 2,325 and 2,318. Repeating this cycle 300 times gives 2,793,000.
- `playback` takes two frames of preroll from a one-second clip at 60,000/1,001 Hz. Each clip has 57 whole frames left. Offsets from 0 through 12 repeat 92 times, followed by 0 through 3. The total is 75,582. A compiler can calculate the frame count before the loop.
- `adjustments` computes an interval, a decimal price in quarter units and a signed remainder from each index. Inputs 3 through 1,199 contribute `8i + 12 - (i % 7)` each. The total is 5,765,949. These operands change during the loop.

Every sample checks the answer. The [report checker](../tests/oracles/expressions.blast) checks the sample counts, summary statistics and managed storage counters. The [distribution tests](../tests/check-distribution.sh) feed it incorrect names, counts, ranks and allocation totals to check its rejection paths.

All compiler revisions used identical inputs, source and the runtime from `3c9f315` on an Apple M4 Max running macOS 27.2.1 Arm64. Native builds used Apple Clang 21.0.0 with `-std=c11 -O2 -fno-strict-aliasing` for the C runtime. The clock reported 42 ns resolution. Seven rotations and their reversals gave each build two turns in each position. Each process skipped four warmups and kept 51 samples, for **714 measured samples per workload per configuration**. No measured observations were filtered.

Managed allocations per sample fell in separate steps. All seven builds reported zero buffer copies and no retained bytes. The earlier compilers ran with their own expected allocation counts. The current checker requires zero for all three operations.

| Compiler | Sales | Playback | Adjustments |
|---|---:|---:|---:|
| `03e3cf7` | 4,800 | 15,600 | 46,800 |
| `360259e` | 0 | 15,600 | 46,800 |
| `d7e58c0` | 0 | 15,600 | 46,800 |
| `36c7590` | 0 | 1,200 | 16,800 |
| `8a5f94e` | 0 | 0 | 16,800 |
| `9a40ed6` | 0 | 0 | 16,800 |
| `3c9f315` | 0 | 0 | 0 |

Times below give **mean / slowest in microseconds per 1,200 iterations**. The last column gives **mean / largest peak resident size in KiB** across 14 processes from `/usr/bin/time -l`. It includes startup, all three workloads and reporting.

The normal benchmark includes managed accounting.

| Compiler | Sales | Playback | Adjustments | Peak KiB |
|---|---:|---:|---:|---:|
| `03e3cf7` | 377.83 / 557.00 | 576.92 / 931.96 | 1295.70 / 1867.92 | 2104 / 2144 |
| `360259e` | 296.75 / 552.54 | 579.42 / 1090.21 | 1300.84 / 1624.25 | 2014 / 2048 |
| `d7e58c0` | 295.48 / 482.13 | 574.97 / 878.46 | 1291.98 / 1887.33 | 2023 / 2048 |
| `36c7590` | 296.87 / 410.00 | 127.61 / 219.71 | 817.54 / 1228.58 | 2032 / 2080 |
| `8a5f94e` | 301.68 / 470.58 | 0.60 / 1.88 | 810.55 / 950.04 | 2047 / 2080 |
| `9a40ed6` | 300.44 / 479.96 | 0.60 / 1.79 | 805.31 / 986.17 | 2041 / 2080 |
| `3c9f315` | 296.05 / 423.88 | 0.60 / 11.92 | 653.83 / 836.71 | 1951 / 1952 |

A second build omitted the counter reads and accumulation from [the measurement helper](../bench/series.blast) and set `BLAST_MEMORY_AUDIT=0`. It kept the same timed calls, result barrier, checks and timing statistics. The two builds alternated which ran first.

| Compiler | Sales | Playback | Adjustments | Peak KiB |
|---|---:|---:|---:|---:|
| `03e3cf7` | 394.25 / 533.63 | 575.39 / 6089.04 | 1259.36 / 1844.88 | 2072 / 2112 |
| `360259e` | 296.36 / 440.38 | 569.40 / 899.29 | 1254.64 / 1509.04 | 1987 / 2016 |
| `d7e58c0` | 295.72 / 533.25 | 567.92 / 753.04 | 1256.43 / 1551.13 | 1985 / 2016 |
| `36c7590` | 296.54 / 573.67 | 126.40 / 344.79 | 804.04 / 1157.67 | 2003 / 2016 |
| `8a5f94e` | 296.96 / 672.88 | 0.60 / 1.83 | 818.90 / 6277.08 | 2021 / 2048 |
| `9a40ed6` | 295.48 / 434.33 | 0.60 / 2.71 | 803.01 / 1118.83 | 2034 / 2080 |
| `3c9f315` | 296.36 / 440.08 | 0.60 / 0.92 | 655.47 / 879.25 | 1935 / 1936 |

Reusing stack storage for temporary numbers reduced the mean adjustment time by 18.4% with accounting off. The sales loop changed by less than 1% between the last two revisions. A slowest observation can move independently of the mean, as in the playback column with accounting on.

See the [query](../tests/compiler/query-blocks.blast), [constant calculation](../tests/compiler/fractions.blast), [recovery](../tests/compiler/roots.blast) and [temporary storage](../tests/compiler/temporary-numbers.blast) tests for results that must survive the call and for exceptional paths.

### Multiplying a large count by an integer

Each sample starts with `bigInt(1)` and performs 512 multiplications. The factorial loop uses the integers from 1 through 512. The other loops repeatedly apply the same signed factor. The timed region includes checking the complete result against a decimal value computed independently with JavaScript BigInt. Parsing that reference happens before timing.

Both builds used native Blast objects with the system linker and `BLAST_MEMORY_AUDIT=1` on an Apple M4 Max running Darwin 27.2.0 Arm64. The monotonic clock reported 42 ns resolution. Twelve pairs alternated the starting build, with four warmups and 51 measured samples per workload in each process. The table includes all 612 measured samples per build and workload, with other verification jobs running on the host.

| Input | Earlier mean / slowest (µs) | Scaled mean / slowest (µs) | Earlier / scaled allocations |
|---|---:|---:|---:|
| `total *= i` | 321.140 / 411.750 | 143.703 / 177.333 | 2,563 / 1,025 |
| `total = -3 * total` | 113.395 / 147.416 | 58.279 / 77.958 | 2,563 / 1,027 |
| `total *= 1000000001` | 1,356.140 / 1,694.959 | 515.951 / 635.375 | 2,563 / 1,027 |

The earlier build converted each factor to a separate `BigInt`. The [scaling loop](../library/bigint.blast) uses the integer directly when a digit times the factor plus the incoming carry fits in signed 64 bits. Larger factors use the full multiplication routine. All samples had zero buffer copies and zero retained bytes. The [boundary tests](../tests/compiler/bigint.blast) cover the largest direct factor, its neighbors and both signed endpoints.

### Range maps and counters

A sequential range map reserves up to 1 MiB before running the first transformation. For a larger result that fits in 8 MiB, it waits for the first transformation to succeed before reserving the full result. Larger outputs grow incrementally. Each resize accounts for the remaining items and stops at the endpoint. The [range tests](../tests/compiler/ranges.blast) check both thresholds, partial failures and the extremes of signed arithmetic.

In a separate alternating comparison of the same six seeds, capping only the final resize left process peak RSS at 10,600,448 / 10,616,832 bytes. Earlier allocations can contribute to the peak. With the deferred reservation, mean / largest peak RSS was 8,366,763 / 8,372,224 bytes against 10,608,640 / 10,616,832 bytes for the original growth policy. Both builds used the new allocator and the same build options as above.

### Nested equality

The [recursive tests](../tests/compiler/recursive.blast) build equal values separately. The comparison can finish a link without saving a continuation when one identical word or one repeated pair of managed children remains. A wider tree still needs both a stack and a table of pairs. Temporary heap storage for very deep or highly shared comparisons now contributes to the managed memory counters.

On an Apple M4 Max running macOS 27.2.1 Arm64, six alternating pairs of native builds with memory auditing used Apple Clang 21.0.0 and `-std=c11 -O2 -fno-strict-aliasing` for the runtime. Clock resolution was 42 ns. Each process warmed up four times then timed 51 comparisons per input, giving 306 samples per build and input. Each measurement compared previously constructed left and right values and checked the result.

| Equal values | Earlier mean | Earlier slowest | Revised mean | Revised slowest |
| --- | ---: | ---: | ---: | ---: |
| 20,000 links above a terminal node | 205,172 ns | 249,583 ns | 138,868 ns | 205,833 ns |
| 4,096 levels with two references to the same child at each level | 198,425 ns | 299,709 ns | 31,335 ns | 40,917 ns |
| Text forms of the integers 0 through 19,999 | 189,664 ns | 237,208 ns | 107,871 ns | 140,083 ns |
| Integers 0 through 19,999 | 3,336 ns | 9,750 ns | 3,235 ns | 4,000 ns |

The revised comparisons made zero managed allocations on these four inputs. The earlier implementation counted zero managed allocations but used uncounted native storage for pending work. An intermediate version that saved every unfinished continuation allocated 11 managed buffers for the chain and 18 for the repeated tree. These counts describe comparison alone. Building the inputs requires separate storage.

### Exact arithmetic

Run `./blast bench exact --json | ./blast tests/oracles/exact.blast`. The [six workloads](../bench/exact.blast) each take 20,000 inputs. The first four calculate a duration in milliseconds, divide a price by eight with ties rounded to even, add two halves of a duration close to the largest signed integer, and take a remainder modulo seven. The last two total prices and time intervals. Each workload checks its answer. The [checker](../tests/oracles/exact.blast) validates the statistics and allocation totals. It rejects buffer copies and retained storage in all six workloads.

An Apple M4 Max running macOS 27.2.1 Arm64 ran pairs of native processes in alternating order alongside other verification work. Both builds used managed accounting and Apple Clang 21.0.0 with `-std=c11 -O2 -fno-strict-aliasing` for the platform runtime. Clock resolution was 42 ns. Each process discarded four warmups and kept 51 observations per loop. The table compares the earlier arithmetic with the Blast implementation including temporary storage across cleanup branches. Each column covers 12 processes and 612 observations per row.

| 20,000 inputs | Earlier mean | Earlier slowest | Revised mean | Revised slowest |
| --- | ---: | ---: | ---: | ---: |
| Millisecond arithmetic | 9,208,974 ns | 47,192,500 ns | 2,682,389 ns | 22,693,084 ns |
| Divide and round | 4,589,656 ns | 42,091,541 ns | 1,295,238 ns | 18,542,542 ns |
| Restore a large duration | 2,714,062 ns | 34,857,709 ns | 968,091 ns | 13,352,625 ns |
| Remainders | 3,675,372 ns | 41,008,625 ns | 1,160,194 ns | 17,851,584 ns |

The large duration exposed a regression in the first implementation. Eight pairs under the same protocol gave 408 observations per build. Its mean rose from 2,074,144 ns to 3,605,663 ns, with slowest times of 14,708,584 ns and 8,127,875 ns. A direct path for equal denominators brought the mean to 1,291,045 ns and the slowest time to 3,937,500 ns across ten pairs. The paired baseline averaged 2,314,386 ns with a slowest time of 34,110,166 ns. Both experiments still allocated once per input. Moving the last temporary to the stack removed all 20,000 allocations per measurement. Other loads on the machine varied, so compare within each pair of builds.

#### Summing prices and time intervals

The price list repeats `[0.125, 0.25, -0.14, 0.015]` 5,000 times. Each group adds 25 cents. The time list repeats `[1 / 120.hz, 1 / 60.hz, -5.ms, 0.ms]` 5,000 times. Each group adds 20 milliseconds. Both inputs are built before timing. Each sample includes checking the result against 1,250 or 100 seconds respectively.

The compiler keeps a running numerator and denominator in local storage. It still checks every addition in source order. The first overflow stops the sum even if a later credit would have brought the total back in range. These two sums each allocate one managed result per sample, down from 20,000. The checker expects 51 allocations per sum across the measured samples and zero for each of the first four workloads. Empty sums and sums that cancel to zero reuse a constant.

An Apple M4 Max on macOS 27.2.1 Arm64 ran 12 pairs of native builds in alternating order alongside other verification work. Blast compiled the program and runtime to native objects with `BLAST_MEMORY_AUDIT=1 BLAST_NO_CACHE=1 ./blast build bench/exact.blast`. The driver linked them through Apple Clang 21.0.0. The monotonic clock resolution was 42 ns. Each process ran four warmups and recorded 51 samples per workload, giving 612 observations per build in each row.

| 20,000 inputs | Earlier mean | Earlier slowest | Local sums mean | Local sums slowest |
| --- | ---: | ---: | ---: | ---: |
| Prices | 690,476 ns | 2,066,542 ns | 374,876 ns | 1,212,583 ns |
| Time intervals | 847,291 ns | 2,081,917 ns | 505,970 ns | 1,212,416 ns |

Each of these two sums had a lower median in all 12 pairs. The four other workloads had slightly higher means in this run. Both benchmark executables occupied 83,256 bytes on this host.

#### Integer scaling

An integer with a unit such as `i.ms` now goes straight to the reduced fraction. The compiler uses the same operation for an integer times a known decimal such as `i * 0.01`. Applying a base unit such as `s` to a decimal can share its storage. The [ownership tests](../tests/compiler/temporary-numbers.blast) check that a later assignment leaves the earlier value intact.

On macOS 27.2.1 Arm64, an Apple M4 Max ran the four loops above in 36 pairs, alternating which build ran first. Both used the native defaults with `BLAST_NO_CACHE=1` and `BLAST_MEMORY_AUDIT=1`. Each process discarded four warmups and recorded 51 samples with a 42 ns clock, giving 1,836 observations per build and loop. The host also ran other checks. Neither build allocated managed storage or copied buffers in the timed sections.

| 20,000 inputs | Previous mean | Previous slowest | With scaling mean | With scaling slowest |
|---|---:|---:|---:|---:|
| Millisecond arithmetic | 2,375,169 ns | 2,858,000 ns | 2,233,666 ns | 5,280,958 ns |
| Divide and round | 1,075,406 ns | 1,810,333 ns | 960,149 ns | 1,788,166 ns |
| Restore a large duration | 860,249 ns | 1,119,708 ns | 516,997 ns | 617,334 ns |
| Remainders | 1,076,437 ns | 2,107,375 ns | 965,781 ns | 1,865,667 ns |

Every pair improved on the mean for all four loops. The slowest millisecond sample increased. An earlier version that handled only units made the rounding loop slower in 34 of 36 pairs. On the same host with the same settings, its mean rose from 1,080,738 ns to 1,104,026 ns and its slowest time changed from 2,094,292 ns to 2,073,417 ns.

### Floating-point input and output

Run `./blast bench floats --json | ./blast tests/oracles/floats.blast`. The [benchmark](../bench/floats.blast) cycles through eight fixed-point spellings, eight spellings spanning the binary64 range and eight output values. The decimal inputs are cents from 0 through 8,190 and 8,191 consecutive integers ending at the maximum signed word, scaled by 10^-18. The first four loops sum the unsigned halves of every result word. The print loop checks every string. The [checker](../tests/oracles/floats.blast) expects one allocation for each printed result and none in the other loops. No loop should copy a buffer or retain managed storage.

Two more loops process 8,191 pairs of floats. At index `i` their values are `(i % 23 - 11) / 4` and `(i % 11 - 5) / 2`. The unscaled integer products sum to 156. The dot product must return exactly 19.5 and a loop subtracting each product from an initial 1 must return exactly -18.5. The input lists are built before timing starts.

An Apple M4 Max running macOS 27.2.1 Arm64 ran ten pairs of native processes in alternating order. Each build used managed accounting and Apple Clang 21.0.0 with `-std=c11 -O2 -fno-strict-aliasing` for the platform runtime. Clock resolution was 42 ns. Each process kept 51 observations after four warmups, for 510 measurements per loop and build. The earlier build parsed text with `strtod`, converted decimals through text and printed with repeated precision trials. The revised build uses the Blast scanner, direct decimal conversion and interval printer.

| 8,191 inputs | Earlier mean | Earlier slowest | Revised mean | Revised slowest |
| --- | ---: | ---: | ---: | ---: |
| Read fixed-point text | 193,262 ns | 255,458 ns | 173,959 ns | 248,708 ns |
| Read mixed exponents | 218,217 ns | 272,167 ns | 211,512 ns | 823,042 ns |
| Convert prices | 634,258 ns | 765,500 ns | 229,104 ns | 409,375 ns |
| Convert 18-place decimals | 2,167,844 ns | 2,577,917 ns | 1,301,514 ns | 1,525,958 ns |
| Print and compare | 8,971,264 ns | 10,547,959 ns | 658,826 ns | 799,125 ns |

Mixed exponents had a smaller mean and a larger maximum in this run. The sample includes the smallest subnormal and largest finite binary64 values. The first scanner sent more short inputs to the exact midpoint comparison than necessary. In a preliminary run with an exclusive-or checksum and six pairs, mixed exponents averaged 365,365 ns with a slowest time of 880,250 ns. Its baseline averaged 210,793 ns with a slowest time of 235,167 ns. Converting prices with full integer division also regressed to 1,119,413 ns on average and 1,880,125 ns at worst. The corresponding baseline took 635,223 ns on average and 700,458 ns at worst. Those preliminary figures cover 306 observations per loop and build with the same inputs, host, flags and clock resolution.

### Stored calls and cached reads

Run `./blast bench calls --json | ./blast tests/oracles/calls.blast`. The [workload](../bench/calls.blast) adds a captured offset of seven to each integer from 0 through 149,999. A second loop sums 150,000 reads of a shared `Lazy<int>` that holds ten. Each loop checks its sum. The [checker](../tests/oracles/calls.blast) recomputes the reported statistics and rejects any managed allocation, buffer copy or retained storage in the measured iterations.

An Apple M4 Max running macOS 27.2.1 Arm64 ran ten pairs of native processes in alternating order. Each used memory auditing and Apple Clang 21.0.0 with `-std=c11 -O2 -fno-strict-aliasing` for the runtime. Clock resolution was 42 ns. Each process warmed up four times before collecting 51 observations per loop, for 510 measurements per input and build.

| 150,000 operations | Earlier mean | Earlier slowest | Revised mean | Revised slowest |
| --- | ---: | ---: | ---: | ---: |
| Captured integer adjustment | 411,731 ns | 487,667 ns | 210,960 ns | 252,875 ns |
| Cached scalar read | 535,524 ns | 1,168,458 ns | 159,646 ns | 197,250 ns |

The native writers load the captured environment and call the stored entry directly. A cached read checks publication before entering the loader. Both builds used zero managed allocations for these loops. An earlier experiment put the status check in the same routine as initialization. Under the same protocol its cached reads averaged 619,621 ns with a slowest time of 907,542 ns. Its paired baseline averaged 558,329 ns with a slowest time of 1,191,666 ns. These timings cover local calls and reads after initialization. They exclude the cost of racing to load a shared value.

### Releasing returned text

Run `./blast bench storage --json | ./blast tests/oracles/storage.blast`. Each label read calls a function that returns one element of a list. The caller adds its byte count and releases the returned value. The list still owns the element. The `labels` workload uses the decimal spellings of 0 through 149,999 (788,890 bytes). The `states` workload alternates the literals `open` and `closed` 75,000 times (750,000 bytes). We build both lists before timing. Neither loop may allocate a buffer, copy one or retain a result.

We measured on an Apple M4 Max running macOS 27.2.1 Arm64, with Blast native objects, the system linker, managed accounting on and a 42 ns monotonic clock. Other builds and guest tests were running. Each process measured 51 batches after four warmups. The pilot ran A B B A B A A B. The repeat added the reverse order. Each cell gives mean / slowest batch in microseconds.

| Operation | Pilot A, 204 | Pilot B, 204 | Repeat A, 408 | Repeat B, 408 |
|---|---:|---:|---:|---:|
| Numeric labels | 902.296 / 1,449.000 | 721.117 / 2,726.167 | 918.250 / 5,727.958 | 707.296 / 8,163.292 |
| Literal states | 799.838 / 1,214.125 | 537.274 / 994.000 | 825.461 / 7,156.666 | 523.411 / 4,893.417 |
| Grow | 276.653 / 446.417 | 291.338 / 650.292 | 283.093 / 2,807.625 | 271.207 / 991.541 |
| Detach | 423.249 / 579.959 | 415.763 / 1,595.292 | 398.301 / 1,044.792 | 363.367 / 1,886.750 |
| Map | 260.174 / 770.209 | 264.387 / 513.417 | 266.346 / 4,167.417 | 245.145 / 1,414.166 |
| Zeros | 6.578 / 7.542 | 6.914 / 25.208 | 6.629 / 126.167 | 6.839 / 119.292 |

A passed the root through a one-element temporary to the child traversal. B releases the root directly and visits children only for the final owner. In both runs the mean fell for both label workloads. The longest numeric label batch took more time with B. The four other operations provide context for run-to-run variation.

On the same host we timed `./blast check --frozen compiler` with managed accounting and caching off. We kept every observation, including interruptions, and used the same eight-process order after four warmups per build. In eight rounds (32 checks per build) the mean / slowest time was 882.0 / 1,013.7 ms for A and 840.7 / 1,314.4 ms for B. In twelve more rounds (48 checks per build) it was 845.8 / 1,124.5 ms for A and 803.5 / 1,028.7 ms for B.

#### Reading the length in the caller

We repeated both label workloads after adding [inlining for checked reads](ARCHITECTURE.md#small-native-calls). Each batch reads 150,000 labels. The read helper returns one label, then its caller reads the length and releases it. The original list stays live. This permits the caller to skip the retain and release. The benchmark invokes the loop through a callback, so the caller must check depth before checking the index.

We used the same Apple M4 Max on macOS 27.2.1 Arm64, native objects, the system linker, managed accounting on, a 42 ns monotonic clock and concurrent builds and guest tests. The pilot and repeat used the process orders above, with four warmups and 51 timed batches per process. Each cell gives mean / slowest batch in microseconds.

| Operation | Pilot, call | Pilot, inline | Repeat, call | Repeat, inline |
|---|---:|---:|---:|---:|
| Numeric labels | 683.821 / 1,386.458 | 109.222 / 2,403.125 | 670.526 / 1,245.375 | 90.901 / 240.625 |
| Literal states | 528.533 / 1,028.125 | 88.054 / 214.625 | 500.480 / 1,038.083 | 82.910 / 174.083 |

The pilot kept 204 batches per build and workload. The repeat kept 408. The longest numeric label batch in the pilot was slower after inlining. Both means fell in both runs. Inspection of the generated assembly confirmed that the bounds and depth checks remain inside the loop.

An earlier prototype required a known call depth. It produced byte-identical benchmark binaries. In 204 batches per copy the two mean / slowest readings were 740.823 / 5,928.333 and 706.701 / 1,605.250 µs for numeric labels, and 526.734 / 1,518.709 and 519.489 / 992.292 µs for literal states. These differences illustrate measurement noise.

Building the compiler from the same sources with and without the new read optimization also produced identical executables. With caching and managed accounting off, 48 checks per copy of `./blast check --frozen compiler` averaged 766.6 and 768.6 ms. The slowest checks took 800.4 and 822.3 ms. The label results describe this particular access pattern.

### List growth and range maps

Run `./blast bench storage --json | ./blast tests/oracles/storage.blast`. The [workload](../bench/storage.blast) grows an empty integer list to 150,000 entries, appends one borrowed string to a shared list of 150,000 strings and maps `0..<150000` to the next integer or to zero. Each operation returns a checked scalar. The [checker](../tests/oracles/storage.blast) recalculates the timing statistics and checks allocation, copying and cleanup.

#### Initializing a list with zeros

The compiler checks the whole block before deciding whether it can clear a buffer in one operation. The [zero map tests](../tests/compiler/zero-maps.blast) cover `0`, `0f` and `false`. A block that emits instructions still runs for each item. A cursor still advances even when its items are ignored. When the entire range can be cleared at once, the result length uses the same overflow check as `range.length`.

On an Apple M4 Max running Darwin 27.2.0 Arm64, both default native builds used the system linker and `BLAST_MEMORY_AUDIT=1` while other verification ran. Clock resolution was 42 ns. Twelve pairs alternated order, with four warmups and 51 timed observations per process. Each column covers 612 timed samples per row. The baseline checker allowed two allocations for zeros. The revised checker requires one. Neither build copied a buffer in either map.

| 150,000 integers | Loop mean | Loop slowest | Revised mean | Revised slowest | Allocations before / after |
| --- | ---: | ---: | ---: | ---: | ---: |
| `(0..<n).map { \|i\| 0 }` | 256,453 ns | 1,504,542 ns | 6,823 ns | 126,250 ns | 2 / 1 |
| `(0..<n).map { \|i\| i + 1 }` | 290,898 ns | 2,709,959 ns | 264,912 ns | 1,405,458 ns | 2 / 2 |

The second row runs the ordinary map in both builds. Other measurements varied too. Detaching the shared list averaged 402,181 ns before and 395,471 ns after, with slowest times of 1,740,000 and 3,698,709 ns. Growth averaged 276,775 and 263,776 ns, with slowest times of 732,125 and 563,000 ns.

#### Earlier growth measurements

On an Apple M4 Max running macOS 27.2.1 Arm64, each build used native Blast with memory auditing and Apple Clang 21.0.0 `-std=c11 -O2 -fno-strict-aliasing` for the runtime. The clock resolution was 42 ns. Eight pairs alternated the order of the builds. Each process recorded four warmups followed by 51 samples, for 408 measurements per operation and build.

| Operation | Earlier mean | Earlier slowest | Revised mean | Revised slowest | Allocations per run | Buffer copies |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Grow | 253,360 ns | 359,125 ns | 254,021 ns | 351,167 ns | 16 | 0 |
| Detach | 402,879 ns | 927,125 ns | 396,697 ns | 618,708 ns | 1 | 1 |
| Map | 457,662 ns | 704,500 ns | 279,354 ns | 377,292 ns | 2 | 0 |

All operations released the temporary storage. Allocation and copy counts stayed the same. An earlier attempt moved growth to Blast but still called a helper for every mapped item. Over four alternating pairs on the same setup (204 samples per build), that version raised mean map time from 475,214 to 589,784 ns and the slowest time from 565,833 to 710,375 ns. The revised compiler checks capacity at the append site and calls the [storage routines](../library/storage.blast) when it needs more space.

Import `managedBytes` and `peakManagedBytes` from `std:perf` to observe the bytes requested for live managed buffers and their high-water mark since startup. Each buffer includes its 32-byte header, element capacity and one trailing byte. Only the last owner releases the storage. Growing a buffer adds the difference in capacity. A copy adds the entire new buffer. A static literal outside the managed heap contributes zero. Allocator bookkeeping, temporary storage inside reallocations, stacks, external libraries and OS resources are outside these counters.

The compiler enables accounting for tests, for programs that read the counters and for builds with `BLAST_MEMORY_AUDIT=1`. The counters are process-wide. Read them after joining workers if you need a stable value. Counting adds work to allocations and releases. Use a separate build to assess timings without accounting.

The [display reader check](TENSORS.md#verify-every-score) ran with the row count supplied as a command-line argument on an Apple M4 Max, macOS 27.2.1 arm64. Blast generated native code with memory accounting enabled and Apple Clang 21 built the runtime with `-std=c11 -O2 -fno-strict-aliasing`. Five fresh processes per batch ran under `/usr/bin/time -l`. These are storage observations, with no elapsed-time measurement.

| Rows | Logical tensor peak | Managed peak through prediction | Mean process peak RSS | Largest process peak RSS |
|---:|---:|---:|---:|---:|
| 128 | 33,840 B | 36,055 B | 2,031,616 B | 2,031,616 B |
| 8,192 | 2,033,712 B | 2,035,928 B | 4,099,276.8 B | 4,112,384 B |

The managed peak was identical across all five runs of each size. RSS covers the whole process, including setup and validation. A process may retain memory after the last managed owner drops it.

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

Choose a new directory. The first command builds one optimized executable and runs it 16 times per seed for eight seeds. It saves the raw pairs in per-seed JSON Lines files, stderr, process outcomes, source and binary digests, platform and toolchain details, and `summary.json`. With `--json` the command also prints that summary on stdout. A missed limit still produces the complete data and a failing status. The [report reader](../bench/sweep.blast) checks the timing counts, percentiles, maxima, corresponding inputs, control readings and exit statuses. Missing or inconsistent runs fail the check. Each schema 3 report includes the clock resolution and the measured mean and maximum for each mode. Raw `batchNs` and `dependentNs` contain 54 durations each, with the first three serving as warmups. The reader recomputes the batch means, percentiles and maxima from those totals, and checks the verdict against the unrounded p95 totals. It still accepts schema 2 reports, which lack the raw batch timings needed for that check. The second command reads the saved measurements again. Supply the original limit and append `enforce` if the run used `--enforce`. This checks consistency, without authenticating a report from an untrusted source.

### Native measurements

One run of the eight-seed sweep used an Apple M4 Max on macOS 27.2.1 arm64. Blast generated the machine code. Apple Clang 21 built the runtime with `-std=c11 -O2 -fno-strict-aliasing`. The [monotonic clock](../library/clocks.blast) reported 42 ns resolution. The seeds were 1, 17, 42, 8192, 12345, 87654321, 90000003 and 2147483646. Each seed ran 16 times.

| Measurement | Samples | Mean | p95 | Slowest | Below resolution |
|---|---:|---:|---:|---:|---:|
| Individual call including timer | 1,048,576 | 10.80 ns | 42 ns | 5,000 ns | 777,442 |
| Paired timer control | 1,048,576 | 9.87 ns | 42 ns | 209 ns | 800,444 |
| Independent batch, per operation | 6,528 | 5.22 ns | 5.49 ns | 40.80 ns | 0 |
| Dependent batch, per operation | 6,528 | 5.47 ns | 5.85 ns | 48.04 ns | 0 |

Individual means include every zero. A zero indicates that the two clock reads were indistinguishable. A batch divides one measured interval by 8,192. This gives a throughput estimate even when most individual readings fall below the clock resolution.

**The sweep missed its budget.** On seed 2147483646, run 1, the independent batch p95 reached 29.73 ns/op against a 25 ns/op budget. The other 127 runs passed. The slowest single call occurred on seed 12345, run 1, row 0. The paired control was below resolution. A separate 16-run replay of seed 2147483646 passed, with a mean of 5.02 ns/op and a slowest batch average of 6.27 ns/op across 816 independent batches. Replaying an input leaves the original observation in the result.

### Earlier observations

For the previous backend on macOS arm64 with Apple Clang 21, `-O2` and the [Darwin monotonic clock](../library/clocks.blast), 16 runs of each seed produced the following observations. Seeds were 1, 17, 42, 8192, 12345, 87654321, 90000003 and 2147483646. Timings include all interruptions during the interval. Apple’s [nanosecond clock API](https://github.com/apple-oss-distributions/Libc/blob/main/gen/clock_gettime.c) avoids splitting and recombining seconds and nanoseconds. This machine often reports increments of 41 or 42 ns.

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

## Variable frame rates

```sh
./blast test --mutate bench/frames.blast
./blast bench frames
./blast bench frames --json | ./blast tests/oracles/frames.blast
```

The [simulation](../bench/frames.blast) replays ten seconds of timestamped impulses on a moving body with gravity. The [standard library clock](../library/README.md#simulation-clocks) takes a simulation frequency, a step budget and an exact elapsed duration per frame. A tick consumes every input up to and including its deadline. A later input waits. At most eight updates run in one call. Extra work and fractional time carry forward. The final calls add zero elapsed time to finish any overdue steps.

The trajectory test checks all 28,614 states against integrated intervals of constant horizontal velocity and constant vertical acceleration. It combines six simulation rates with six display patterns. The same simulation rate must give the same trajectory regardless of display cadence. Changing the simulation rate changes the units of this example's per-tick acceleration.

The two timed simulation rates are 120 and 60,000/1,001 Hz. The latter produces 599 whole steps in ten seconds with 401/60,000 seconds left over. The variable display repeats 4, 8, 17, 9, 23, 35 and 4 ms. The stall pattern repeats 0, 4, 8, 17, 9, 23, 35 and 404 ms. It needs six final catch-up calls at 120 Hz and two at the fractional rate. The [report checker](../tests/oracles/frames.blast) checks these counts, both final states and all timing statistics.

These native builds ran on an Apple M4 Max, macOS 27.2.1 Arm64, with Apple Clang 21.0.0 for the C runtime and `-std=c11 -O2 -fno-strict-aliasing`. Managed accounting was off. The clock reported 42 ns resolution. Each cell gives **mean / slowest in microseconds** for one ten-second replay. Twelve processes per version ran in rotating order with four warmups and 51 recorded samples per schedule, for **612 measurements per cell**. All measurements are included. Timing covers simulation and scheduling on the CPU. It excludes display pattern construction, rendering, waiting, validation and reporting.

The first build uses the benchmark's original local clock. The second switches to the library clock. The third also uses temporary number storage on the stack.

| Display input | Frames | Simulation Hz | `8a5f94e` | `9a40ed6` | `3c9f315` |
|---|---:|---:|---:|---:|---:|
| 30 Hz | 300 | 120 | 147.67 / 178.83 | 134.98 / 163.75 | 120.11 / 244.29 |
| 30 Hz | 300 | 60,000/1,001 | 183.84 / 266.83 | 157.56 / 191.88 | 149.73 / 178.88 |
| 60,000/1,001 Hz | 600 | 120 | 245.53 / 508.63 | 233.25 / 409.00 | 216.39 / 270.63 |
| 60,000/1,001 Hz | 600 | 60,000/1,001 | 217.42 / 313.29 | 97.78 / 122.92 | 90.84 / 116.83 |
| 144 Hz | 1440 | 120 | 271.17 / 379.21 | 218.88 / 365.13 | 205.39 / 451.50 |
| 144 Hz | 1440 | 60,000/1,001 | 464.41 / 636.58 | 313.69 / 413.92 | 306.03 / 375.83 |
| 240 Hz | 2400 | 120 | 351.09 / 580.50 | 192.51 / 297.17 | 178.43 / 293.54 |
| 240 Hz | 2400 | 60,000/1,001 | 634.85 / 761.21 | 381.29 / 496.13 | 375.03 / 468.38 |
| Variable | 700 | 120 | 232.17 / 331.29 | 204.19 / 291.54 | 190.15 / 288.21 |
| Variable | 700 | 60,000/1,001 | 278.36 / 443.88 | 208.87 / 315.17 | 203.41 / 306.46 |
| Stalls | 160 | 120 | 151.80 / 320.96 | 149.88 / 205.58 | 134.96 / 169.21 |
| Stalls | 160 | 60,000/1,001 | 139.90 / 242.21 | 126.55 / 187.04 | 120.57 / 250.38 |

The last build had a lower mean across these schedules. It also had a slower worst observation than the previous build on three schedules, including the 144 Hz display with 120 Hz simulation.

## Parallel updates

```sh
BLAST_THREADS=1 ./blast bench replay
BLAST_THREADS=4 ./blast bench replay --json | ./blast tests/oracles/replay.blast
BLAST_THREADS=12 ./blast test bench/replay.blast
```

The [replay workload](../bench/replay.blast) updates velocity and position for 128 or 4,096 records. Each sample covers 32 complete `parallel for mut` loops. Each update adds the next of five repeating impulses, from −2 through 2. A separate calculation checks every row in exact quarter units after each timed batch. The test restores a saved list and checks all 61 updates individually. It also checks the original snapshot after both runs.

Each process keeps all four warmups and 51 samples per input. The [report checker](../tests/oracles/replay.blast) verifies the dimensions and memory counters and [recomputes the statistics](../tests/oracles/series.blast). Times include coordination and the updates themselves. They exclude setup, validation and reporting. A zero clock reading could be below resolution.

This comparison used one native program object and the same core library with three builds of the [worker pool](../library/workers.blast). The original started and joined helpers for every group. The first revision reused them and read the thread limit once. The third revision also kept the bounds and stride local while running the callbacks.

The host was an Apple M4 Max, macOS 27.2.1 arm64, Apple Clang 21.0.0, `-std=c11 -O2 -fno-strict-aliasing`, reported clock resolution 42 ns. Linux emulation ran on the same host. Four processes per build ran in interleaved order, giving **204 measured batches per cell**. Every cell shows **mean / slowest**, in microseconds per batch of 32 updates. No measured samples were removed.

| Rows | Threads including caller | Original | Reused helpers | Current |
|---:|---:|---:|---:|---:|
| 128 | 1 | 38.75 / 44.25 | 30.02 / 45.54 | 28.71 / 32.21 |
| 128 | 4 | 899.61 / 1,205.75 | 247.46 / 372.58 | 245.23 / 368.04 |
| 128 | 12 | 2,020.47 / 2,973.92 | 855.39 / 1,032.21 | 841.55 / 937.21 |
| 4,096 | 1 | 950.35 / 982.75 | 977.81 / 1,043.46 | 933.00 / 1,117.54 |
| 4,096 | 4 | 1,120.33 / 1,385.75 | 669.19 / 804.00 | 620.89 / 763.58 |
| 4,096 | 12 | 2,423.30 / 3,109.54 | 995.86 / 1,274.04 | 977.90 / 1,066.12 |

One thread was fastest on 128 rows. Four threads were fastest on 4,096. In the single-threaded 4,096-row case the current mean fell slightly and the slowest batch took longer. These measurements give no latency guarantee.

An earlier comparison on this host, also with 204 samples per cell, prompted the second change. On 4,096 rows with one thread the mean rose from 954.77 to 972.19 µs, with maxima of 1,586.63 and 1,008.00 µs. With four threads the mean fell from 1,129.10 to 659.39 µs, with maxima of 2,529.17 and 783.50 µs.

With an explicit thread count the original runtime allocated one managed string per loop. Both revisions recorded zero managed allocations and zero buffer copies in the measured loops. The counters exclude OS thread resources. The first write to a saved list can still copy shared records.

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
import "std:fs" { loadTextFiles }

const files = loadTextFiles(["examples/hello.blast", "examples/laps.blast"])

print(files["examples/hello.blast"])
print(files[1])
```

A path lookup hashes the full key and may visit multiple occupied slots. A known integer index has constant-time addressing. Reading a whole file scales with its byte count. Scanning can return early with `fileContains`. Use `readRange(path, offset, count)` for an exact byte window.

### Importing paid invoices

```sh
./blast bench imports
./blast bench imports --json | ./blast tests/oracles/imports.blast
```

The [benchmark](../bench/imports.blast) reads 8,192 invoices from the filesystem cache, totals payments by customer and serializes the result to JSON. Each scan opens the file again. Fixture creation, checking the output and printing the report run outside the timer. The [checker](../tests/oracles/imports.blast) verifies all 204 measurements, checks the allocation budgets and rejects storage copies or retained results.

Both files contain 2,048 groups of four invoices. Each group includes two payments of 10 and 20 cents from Oak, an unpaid invoice from Pine and a paid zero from Elm. Every result must match `{"Oak":614.4,"Elm":0}` byte for byte. CSV puts the date first, uses CRLF and leaves unpaid dates empty. JSON Lines uses LF, date objects and explicit nulls.

- `batchCSV` and `batchJSONL` use [readRecords](FILES.md) followed by selection, grouping and summation as in the [invoice example](../examples/invoices.blast).
- `streamCSV` and `streamJSONL` pull one record at a time and update the two customer totals directly. This bounds live storage even as the input grows. The managed allocation count includes short-lived values.

#### Field decoding

A separate paired experiment isolates reading and decoding. Each scan read 8,192 invoices and counted the 5,462 with a payment date. The input included nine customer names, Unicode, quotes, tabs, embedded line breaks, signed decimal amounts and null dates. Timing included opening the file. The last row used the resident compact document and summed the byte lengths of its lines.

Both native builds used Blast objects and the system linker on an Apple M4 Max running macOS 27.2.1 with `BLAST_NO_CACHE=1` and `BLAST_MEMORY_AUDIT=1`. The monotonic clock reported 42 ns resolution. Each of 32 pairs alternated which executable ran first. Each process took four warmups and 15 measured samples per input, for 480 samples per build and input. Times are in nanoseconds.

| Input | Earlier mean | Earlier slowest | With field ranges, mean | With field ranges, slowest | Managed allocations per scan, earlier → with ranges |
|---|---:|---:|---:|---:|---:|
| Compact JSON Lines, 594,518 bytes | 10,525,345 | 15,672,916 | 9,166,951 | 10,235,625 | 106,513 → 76,478 |
| Spaced JSON Lines, 635,480 bytes | 12,429,677 | 17,835,833 | 11,003,910 | 21,762,292 | 136,496 → 106,461 |
| CSV, 199,211 bytes | 2,721,214 | 4,481,917 | 2,747,675 | 5,736,541 | 50,999 → 50,999 |
| Resident lines, 594,518 bytes | 465,579 | 3,140,084 | 464,479 | 1,466,250 | 8,203 → 8,203 |

The [decoder](../compiler/src/ir/decoding.blast) reads decimal fields directly from the original JSON text. Both JSON inputs saved 30,035 managed allocations. The benchmark executable shrank from 172,360 to 153,480 bytes. The spaced input had a higher maximum. CSV and resident line splitting do not use this path. The CSV mean increased by about 1%.

### Streaming reads

```sh
./blast bench streams
./blast bench streams --json | ./blast tests/oracles/streams.blast
```

Each [workload](../bench/streams.blast) opens a fresh reader and consumes 2 MiB from the filesystem cache. Short records have 31 ASCII bytes and LF. Long records have 1,023 four-byte scalars, two ASCII bytes and CRLF. A third scan reads the long input in 64 KiB blocks. Fixture creation and report generation run outside the timed region. The [checker](../tests/oracles/streams.blast) verifies the samples, summaries and storage counts.

We compared the C reader in `985d7fb` with the [Blast cursor](../library/cursors.blast) on an Apple M4 Max, macOS 27.2.1, Darwin 27.2.0 arm64, with Blast native code, Apple Clang 21.0.0, `-std=c11 -O2 -fno-strict-aliasing` for the platform runtime and managed accounting enabled. Clock resolution was 42 ns. Ten pairs alternated execution order. Each process discarded four warmups and measured 51 scans per input, for 510 samples per input and build. Times below are nanoseconds per scan.

| Input | Earlier mean | Earlier slowest | Blast mean | Blast slowest | Managed allocations per scan, earlier → Blast |
|---|---:|---:|---:|---:|---:|
| 65,536 short lines | 5,676,245 | 6,634,084 | 4,264,256 | 5,417,167 | 131,074 → 65,538 |
| 512 long lines | 994,886 | 1,739,209 | 755,847 | 1,009,500 | 1,026 → 514 |
| 32 binary blocks | 103,445 | 190,042 | 84,941 | 133,125 | 34 → 35 |

Plain lines no longer allocate a row wrapper. A line straddling two refills may still need to grow. After a full buffer, a whole block can go directly into the result. The extra allocation probes for EOF. In an earlier ten-pair comparison under the same conditions, copying each block out of the buffer averaged 105,800 ns with a slowest scan of 149,000 ns. The corresponding C runs averaged 102,955 ns with a slowest scan of 310,958 ns. These counts describe the fixed fixtures. Short device reads can change how many allocations occur.

### Reading CSV fields

The [field scanner](../library/field_scan.blast) skips complete eight-byte words within unquoted fields. A candidate word still gets a byte check. Quoted fields search for the next quote, count doubled quotes and allocate the unescaped text once. Both [row framing](../library/cursors.blast) and [field extraction](../library/formats/delimited.blast) stop at the supplied byte limit.

We compared `3e3adcf` and this scanner on an Apple M4 Max running macOS 27.2.1 Arm64. Both used `./blast build` with the native backend and system linker, `BLAST_NO_CACHE=1` and `BLAST_MEMORY_AUDIT=1`. The monotonic clock reported 42 ns resolution. Across ten process pairs, the builds took turns running first. Each process discarded four warmups and measured 21 opens and complete scans from the filesystem cache. All 210 measurements per cell include checking every field against the input and counting rows. Each cell shows mean / slowest in µs. Other work was running on the host.

The header was `site,count,code` with CRLF. The last two cells were `42` and `π`. Each row ended with CRLF. The first cell was quoted when it contained a comma, line break or quote. Quotes inside were doubled. The paths were `csvRows`, `records<Entry>` and `readRecords<Entry[]>` for a record with fields of type `text`, `int` and `text`.

| First cell | Rows | Bytes | Raw before | Raw after | Typed stream before | Typed stream after | Whole file before | Whole file after |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `x` | 14,563 | 131,084 | 4,218 / 5,145 | 3,945 / 4,476 | 7,082 / 15,874 | 7,624 / 29,589 | 6,235 / 19,330 | 5,613 / 13,422 |
| `oak blvd, #7` | 5,957 | 131,071 | 1,911 / 2,121 | 1,665 / 1,798 | 2,582 / 3,362 | 2,322 / 2,633 | 1,672 / 1,861 | 1,511 / 1,708 |
| `ELMß` × 8 | 2,730 | 131,057 | 1,208 / 1,436 | 993 / 1,166 | 1,338 / 1,817 | 1,136 / 1,322 | 846 / 990 | 744 / 923 |
| `abcdefgh` × 512 | 31 | 127,241 | 221 / 273 | 86 / 104 | 219 / 316 | 93 / 128 | 153 / 205 | 75 / 172 |
| `aπ,🍵` × 512 | 31 | 127,303 | 221 / 297 | 54 / 67 | 230 / 610 | 59 / 100 | 119 / 168 | 57 / 186 |
| `abc`, CRLF and two quotes × 512 | 28 | 129,321 | 606 / 749 | 366 / 439 | 617 / 721 | 372 / 469 | 532 / 707 | 226 / 284 |
| One quote × 4,096 | 15 | 123,047 | 807 / 914 | 376 / 500 | 804 / 914 | 390 / 470 | 760 / 915 | 153 / 184 |

The last two typed streams used 531 → 307 and 312 → 177 managed allocations per scan. The other five had unchanged allocation counts. The measurement executable went from 154,696 to 154,088 bytes.

Short rows were sensitive to host load. For the one-byte first cell, typed streaming had a higher mean and slowest time above. A repeat with 12 alternating pairs of 23 measured scans each, reversing the initial order, gave 7,670 / 20,555 µs before and 7,243 / 38,948 µs after. An earlier run during concurrent builds (six pairs of 13) had higher means for the new raw and whole-file readers on that input and for the raw reader on `ELMß` × 8. These results give no reliable speedup for every small input.

### Mapping a header once

`records<Entry>` now keeps the source column for each declared field. The [stream reader](../library/streams.blast) checks each row's width and the [decoder](../compiler/src/ir/decoding.blast) reads the original cells. The two extra managed allocations at setup save one list per data row. A scan of 14,563 rows went from 131,091 to 116,530 allocations. Empty and one-row files pay more for setup. The measurement executable grew from 154,344 to 154,600 bytes.

We compared this change to its parent on the same seven inputs above, including opening the file, checking all three fields and counting rows. Both builds used the native backend and system linker on an Apple M4 Max, macOS 27.2.1 Arm64, with `BLAST_NO_CACHE=1` and `BLAST_MEMORY_AUDIT=1`. The monotonic clock reported 42 ns resolution. Process pairs alternated order. Each process discarded four warmups. The first run overlapped other tests and used ten pairs of 21 measured scans (210 per cell). The repeat started in reverse order after those tests finished and used twelve pairs of 23 (276 per cell). Each entry gives mean / slowest in µs.

| First cell | First run before | First run after | Repeat before | Repeat after |
|---|---:|---:|---:|---:|
| `x` | 6,442 / 38,979 | 6,364 / 82,791 | 4,857 / 10,034 | 4,261 / 10,017 |
| `oak blvd, #7` | 3,055 / 53,543 | 2,855 / 62,699 | 2,057 / 2,271 | 1,794 / 4,771 |
| `ELMß` × 8 | 1,433 / 3,538 | 1,351 / 7,351 | 1,018 / 1,290 | 889 / 998 |
| `abcdefgh` × 512 | 203 / 1,223 | 192 / 700 | 89 / 109 | 87 / 102 |
| `aπ,🍵` × 512 | 80 / 206 | 86 / 407 | 57 / 76 | 55 / 78 |
| `abc`, CRLF and two quotes × 512 | 533 / 3,271 | 592 / 4,026 | 374 / 412 | 362 / 405 |
| One quote × 4,096 | 694 / 4,603 | 534 / 1,678 | 368 / 407 | 370 / 419 |

The repeated measurements show the largest savings on the three inputs with thousands of rows. The slowest observation increased on several inputs. For a few large rows, the allocation savings were small and the timings mixed. The [regression check](../tests/check-streams.sh) bounds allocations after reading the header on 2,048 payments and checks each count, buffer copies and retained objects.

### Reading a fragmented HTTP line

An HTTP reply can deliver a single line across thousands of packets. The reader now keeps one growing prefix. The remaining line and response limits bound spare capacity. A large declared body takes space as its bytes arrive.

The [fragment checks](../tests/check-http.sh) construct one unterminated line from repetitions of `A`, a zero byte and `☕xyZ!@`. They compare every printed byte, including the final newline. The [client](../tests/runtime/held-requests.blast) checks the length, end of stream and peak managed storage. Its input cursor uses a 64 KiB buffer.

An Apple M4 Max running macOS 27.2.1 Arm64 ran 12 alternating pairs of fresh native processes per input with the system linker, `BLAST_NO_CACHE=1` and `BLAST_MEMORY_AUDIT=1`. Both builds used the default line and body limits. The probe measured peak managed bytes after reading the line and counted allocations during the read. The mean and maximum were identical in every group. These are storage counters, independent of clock resolution. They exclude OS buffers and allocator bookkeeping.

| Body bytes | Read size | Peak bytes at `cc36a55` | Peak bytes with one prefix | Allocations before | Allocations after |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 60,000 | 1 | 2,691,245 | 127,022 | 60,016 | 60,014 |
| 32,768 | 8,192 | 132,789 | 116,084 | 9 | 9 |

The one-byte source still produces one allocation per packet. Releasing each packet as the prefix grows accounts for most of the difference in peak memory.

### Native file measurements

Four runs per build on the same M4 Max, OS, compiler flags and 42 ns clock produced 204 samples per input per build. Each pair alternated the two executables. The [reader](../library/input.blast) checks all the bytes with a [UTF-8 validator](../library/validation.blast) that skips complete ASCII blocks and uses 16-byte comparisons where available. Both paths have tests for [truncated and invalid input](../tests/compiler/utf8.blast).

| Input | Earlier mean | Earlier maximum | Updated mean | Updated maximum |
|---|---:|---:|---:|---:|
| 4 MiB ASCII | 1.305 ms | 3.622 ms | 0.178 ms | 0.240 ms |
| 4 MiB mixed UTF-8 | 2.302 ms | 2.409 ms | 0.729 ms | 0.780 ms |

A separate comparison measured [path lookup](../library/tables.blast) using the same host and build settings. Each sample covered 65,536 operations on 256 preloaded files. With 204 samples per build, direct comparison of short keys lowered the mean from 19.66 to 13.50 ns/op. The slowest batches averaged 20.48 and 15.77 ns/op respectively. Indexed lookups on the latter build averaged 4.08 ns/op and peaked at a batch average of 4.50 ns/op.

### Earlier file observations

For the previous backend on a Darwin arm64 development host with Apple Clang 21 and `-O2`, one run with the native Blast compiler gave the following observations. These are local samples. Rerun the command on the target workload and hardware before setting a budget.

| Operation | Median | p95 |
|---|---:|---:|
| Warm 4 KiB read | 9,625 ns | 10,875 ns |
| Warm 4 MiB ASCII read | 153,833 ns | 162,542 ns |
| Warm 4 MiB mixed UTF-8 read | 827,208 ns | 890,917 ns |
| Snapshot by path, batch average | 5.84 ns/op | 6.15 ns/op |
| Snapshot by index, batch average | 1.73 ns/op | 1.80 ns/op |

Preloading the full 1 MiB corpus took 3,153,625 ns in that run. The [path index](../library/tables.blast) reads complete eight-byte chunks and verifies candidate names byte for byte. For short keys it stays within the supplied bytes. [Independent filename checks](../tests/path-inputs.sh) include 200 names and 18,528 one-byte changes. Each lookup figure is the [median or nearest-rank p95](../bench/stats.blast) of 51 batch averages. Each batch runs 65,536 operations. This measures throughput with a hot working set. An individual call can take longer than these averages. Time is recorded in nanoseconds. The monotonic clock has platform-specific resolution.

### What keeps a broken reader from winning

- [Whole reads](../bench/read.blast) compare every byte against a separately constructed pattern. A wrong first read cannot become the expected output.
- Before timing, compare all 256 preloaded files against their original contents using both key types. For each of the three warm-ups and 51 timed batches per mode, compute an independent expected sum from the original pages with a different address recurrence. A substituted constant file index must fail.
- [The timed loop](../bench/lookup.blast) passes changing indexes through an optimization barrier. The control write to a shared list must produce one measured allocation and one copy. The lookup loop must leave the tracked allocation, copy and live-object counters unchanged. These counters cover the Blast runtime. They cannot observe every OS or third-party allocation.
- [File contract tests](../tests/check-files.sh) cover key collisions, invalid bytes, exact ranges, updates after preload and searches that straddle chunk boundaries.

## Text and pattern matching

```sh
./blast bench text
./blast bench text --json | ./blast tests/oracles/text.blast
```

The [benchmark](../bench/text.blast) counts Unicode scalars in one MiB of ASCII, mixed UTF-8 and four-byte scalars. It reads one scalar near the end of each input and takes a six-scalar slice across two repetitions of the mixed pattern. It also tests three searches that must fail and a named capture at the end of a mixed input. Each pattern is compiled before the clock starts. Each workload checks all 55 answers. The first four are warmups. The [independent checker](../tests/oracles/text.blast) verifies the remaining 51 observations against the reported mean, median, p95 and maximum without calling the benchmark’s statistics code. A reading of zero can be below the resolution of the clock.

### Matching short literals

For a present value compared with a known text literal of up to eight bytes, both native targets check the length first. An empty literal needs no further read. One or two reads cover every other byte. For a seven-byte literal the two four-byte reads overlap by one byte. If only the next branch consumes the answer, the comparison can branch directly. Longer literals and dynamic comparisons keep the [shared operation](../library/tables.blast).

The `literal tokens` workload visits 65,536 tokens (249,856 bytes) per batch. Each group contains eight matching strings of lengths one through eight and eight misses. The strings are copied before timing. A match contributes its length and a miss contributes zero. The total must be 147,456.

We used an Apple M4 Max on macOS 27.2.1 Arm64, Blast native objects, the system linker and a monotonic clock with 42 ns resolution. Builds and guest tests ran concurrently. The benchmark used managed accounting. Each process kept 51 timed batches after four warmups. The pilot used process order A B B A B A A B. Each three-way comparison used all six orders once. Each cell gives mean / slowest batch in microseconds, including interruptions.

| Run and observations per build | Shared operation | Inline lengths 0, 1, 2, 4, 8 | Inline lengths 0 through 8 | Also branch directly |
|---|---:|---:|---:|---:|
| Pilot, 204 | 778.111 / 1,882.083 | 543.134 / 958.541 | | |
| All lengths, 306 | 797.035 / 2,114.834 | 570.253 / 667.958 | 349.676 / 538.417 | |
| Branches, 306 | 1,000.039 / 24,200.125 | | 388.531 / 3,222.208 | 247.645 / 757.500 |

We also ran `./blast check --frozen compiler` with caching and managed accounting off on the same host. Each row used one input tree for all builds. The pilot used four rounds of the eight-process order after four warmups per build. Later rows used four rounds of all six orders after six warmups per build. Cells give mean / slowest check in milliseconds.

| Run and observations per build | Shared operation | Inline lengths 0, 1, 2, 4, 8 | Inline lengths 0 through 8 | Also branch directly |
|---|---:|---:|---:|---:|
| Pilot, 32 | 904.8 / 969.4 | 871.3 / 977.0 | | |
| All lengths, 24 | 909.2 / 1,034.4 | 865.4 / 963.5 | 833.3 / 936.0 | |
| Branches, 24 | 928.7 / 1,100.6 | | 861.8 / 1,053.3 | 847.1 / 1,143.8 |

In the last comparison the compiler’s `__text` section grew from 2,135,876 to 2,200,400 bytes with inline comparisons. Branching directly reduced that to 2,190,168 bytes. The final build had the lowest mean and the slowest single check in that run.

### Checking the ends of text

`startsWith?` and `endsWith?` compare only the requested bytes after checking the length. A valid nonempty UTF-8 suffix starts at a leading byte. A byte comparison with a continuation byte must fail. The [tests](../tests/compiler/strings.blast) include zero bytes, combining marks, empty strings and a mismatch in every position of a 257-byte string.

The [benchmark](../bench/text.blast) runs 4,096 checks per batch with the six-byte pattern `Blast!`. Two strings alternate, one with the pattern at the start and one with it at the end. All other bytes are `a`. The loop checks that exactly 2,048 match at the requested end. The input byte count includes every visit to both strings.

We used an Apple M4 Max on macOS 27.2.1 Arm64, Blast native objects, the system linker, managed accounting on and a 42 ns monotonic clock. Other builds and guest tests were active. The process order was A B B A B A A B followed by the reverse order. Each process kept 51 timed batches after four warmups, giving 408 observations per build per workload. Each cell gives mean / slowest batch in microseconds, including interruptions.

| Operation and string length | Substring search | Direct comparison |
|---|---:|---:|
| Prefix, 16 bytes | 55.668 / 125.791 | 12.748 / 23.000 |
| Suffix, 16 bytes | 38.703 / 877.583 | 14.008 / 24.125 |
| Prefix, 4,096 bytes | 4,755.176 / 39,312.167 | 12.481 / 15.625 |
| Suffix, 4,096 bytes | 34.162 / 38.250 | 13.965 / 24.000 |

The old prefix check searched the whole input when the pattern occurred only at the end. The old suffix check already began at the expected offset. These inputs deliberately expose that difference.

We also ran `./blast check --frozen compiler` on the same compiler tree. Both builds used the same host and linker with caching and managed accounting off. We rotated the two builds through 12 rounds of the eight-process order above, after four warmups per build. For 48 checks per build, the mean / slowest time was 0.980 / 1.316 s for substring search and 0.976 / 1.254 s for direct comparison. The difference in mean compiler time was small relative to the variation between individual runs.

### Comparing text and bytes

The compiler can compare two present `text` or `bytes` values directly. Equal addresses finish immediately. Otherwise the [comparison](../library/tables.blast) checks the byte lengths before reading. For inputs longer than 32 bytes it checks both ends before comparing the middle. The [tests](../tests/compiler/flat-equality.blast) change every byte of a 257-byte buffer in turn and distinguish missing values, zero bytes and empty text.

The equality workloads in `./blast bench text` each compare 65,536 strings against one target. A separately constructed equal value alternates with a value of the same length differing in one byte. The input byte count includes each visit to these two values. The loop must report 32,768 matches.

We used an Apple M4 Max on macOS 27.2.1 Arm64, Blast native objects, the system linker, managed accounting on and a 42 ns monotonic clock. Other builds and guest tests were active. An initial comparison used four processes per build in A B B A B A A B order. The 64-byte workload with a different last byte averaged 382.75 µs for structural comparison and 396.46 µs for direct comparison. The slowest of 204 timed batches per build took 1,008.13 and 2,982.00 µs.

For the repeat we added mismatches near the start and middle and included longer inputs. We used each ordering of three builds once. Each process kept 51 observations after four warmups. Each cell gives mean / slowest batch in microseconds over 306 observations. The middle column of results uses whole-buffer comparison above 32 bytes. The final version checks both ends first and skips repeated reads of one-byte and four-byte inputs.

| Width and mismatch | Structural | Direct | Ends first |
|---|---:|---:|---:|
| 1 byte | 406.45 / 2,768.63 | 170.70 / 3,362.67 | 152.29 / 951.50 |
| 4 bytes, last | 336.46 / 621.08 | 160.61 / 549.71 | 163.39 / 1,440.96 |
| 13 bytes, last | 344.83 / 598.25 | 253.93 / 1,382.21 | 194.17 / 205.96 |
| 32 bytes, last | 288.61 / 776.71 | 185.07 / 643.71 | 185.30 / 476.63 |
| 64 bytes, last | 386.96 / 4,410.33 | 320.32 / 2,658.42 | 225.34 / 990.00 |
| 64 bytes, first | 317.56 / 693.67 | 252.50 / 609.63 | 233.39 / 511.67 |
| 64 bytes, middle | 330.94 / 386.17 | 278.84 / 503.50 | 283.73 / 596.71 |
| 1,024 bytes, last | 1,522.47 / 4,227.88 | 1,477.56 / 4,766.79 | 777.90 / 2,034.13 |
| 1,024 bytes, first | 872.26 / 2,146.08 | 838.63 / 2,482.29 | 764.33 / 948.83 |
| 1,024 bytes, middle | 1,216.77 / 3,111.25 | 1,093.05 / 2,563.46 | 1,121.94 / 2,635.92 |

The largest improvement for long strings was at the last byte. Mismatches in the middle favored whole-buffer comparison. The final build had lower means than structural comparison on all ten inputs, with higher maxima on four-byte inputs and middle mismatches at 64 bytes.

The [full compiler check](#checking-the-compiler-itself) used the same frozen compiler sources with caching and managed accounting off. Over 12 checks per build, the structural and direct implementations averaged 1.124 and 1.014 s with maxima of 1.187 and 1.100 s. Over a separate 16 checks per build, the structural and final implementations averaged 1.069 and 0.956 s with maxima of 1.478 and 1.233 s.

### Reading positions in UTF-8

The [text implementation](../library/text.blast) advances by at most the number of remaining scalars in bytes. It moves back to a valid boundary, counts that block and repeats. The last few scalars use a direct walk. A lookup near the end still scans the preceding bytes.

The builds used the same benchmark from `e4a076a`. Each one-MiB input contains 65,536 copies of a 16-byte pattern. Positions are zero-based. The mixed window crosses two copies of `é語🚀0123456` and yields `456é語🚀`. The checker accepted every run. Each cell shows mean / maximum in microseconds.

| Operation | Scalar walk `a2a15fb` | Block count `e4a076a` |
|---|---:|---:|
| ASCII position 1,048,569 | 1,832.41 / 2,436.96 | 36.55 / 168.42 |
| Mixed position 655,352 | 1,310.06 / 1,841.67 | 35.34 / 176.96 |
| Four-byte position 262,142 | 649.11 / 1,070.63 | 36.28 / 167.92 |
| Mixed slice `655347..<655353` | 1,335.14 / 2,036.00 | 36.45 / 185.29 |

We ran 12 pairs on an Apple M4 Max with macOS 27.2.1, Darwin 27.2.0 Arm64. Each build ran first six times. Each process measured 51 samples after four warmups for 612 timings per operation and build. The clock resolution was 42 ns. Blast used native code with managed accounting off. Apple Clang 21.0.0 compiled the runtime with `-std=c11 -O2 -fno-strict-aliasing`. Mean / largest peak resident memory for the entire benchmark process was 4,530,176 / 4,734,976 bytes before and 4,078,251 / 4,734,976 bytes after.

### Earlier measurements

Two alternating comparisons used an Apple M4 Max running Darwin 27.2.0 arm64. Both used Blast native code with Apple Clang 21.0.0 and `-std=c11 -O2 -fno-strict-aliasing` for the runtime. The clock reported 42 ns resolution. Each comparison ran the earlier build, the changed build twice, then the earlier build again. There were 102 measured observations per build per workload. A Linux guest was running concurrently. These measurements include interruptions.

| Workload | Earlier mean | Earlier maximum | Changed mean | Changed maximum |
|---|---:|---:|---:|---:|
| ASCII scalar count | 1,851.33 µs | 1,874.88 µs | 35.06 µs | 36.04 µs |
| Mixed scalar count | 1,213.45 µs | 1,228.92 µs | 34.99 µs | 35.46 µs |
| Four-byte scalar count | 606.10 µs | 615.29 µs | 34.85 µs | 37.58 µs |
| Missing literal in 65,536 bytes | 3,932.69 µs | 4,062.38 µs | 33.88 µs | 46.25 µs |
| Capture after 65,536 bytes | 3,911.62 µs | 4,265.67 µs | 38.69 µs | 44.00 µs |

The first comparison replaced a per-scalar loop with [word-sized counting](../library/characters.blast) on validated UTF-8 and added required-literal searches. The mixed block was `é語🚀0123456`. The missing literal was `not here`. The capture extracted `ED42` from `ITEM:ED42` after 4,096 copies of the block.

The second comparison added a shortcut for small ASCII sets. On the same mixed input, `[A-Z]+` found no match. The mean went from 4,021.10 µs to 82.27 µs and the maximum went from 4,155.88 µs to 87.46 µs. On 8,192 copies of `a`, `^(a|aa)+b$` did more work. The mean went from 3,710.57 µs to 3,720.20 µs and the slowest observation increased from 3,878.29 µs to 9,036.17 µs. The ASCII shortcut does not apply to this pattern. The timing data alone cannot explain the outlier.
