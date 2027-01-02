# Blast

[Get started](#try-blast) · [Examples](examples) · [Guides](docs/README.md) · [Language](docs/SYNTAX.md) · [Standard library](library/README.md) · [Performance](docs/PERFORMANCE.md) · [Contributing](CONTRIBUTING.md)

Blast is a general-purpose programming language in development. Start with one line, add types where they help, and build a native executable from the same file. The [compiler](compiler/src/main.blast) is written in Blast. Its [native backend](compiler/src/codegen) emits Arm64 and x86-64 machine code.

```blast
print("Hello, World!")
```

## Try Blast

On Apple silicon with the macOS command line tools installed, run these commands from the repository root.

```sh
./blast examples/hello.blast
./blast examples/motion.blast
./blast test examples/motion.blast
```

The first command builds the local compiler from a [checked seed](docs/BOOTSTRAP.md). Later runs reuse it. Blast compiles the program and runtime to native objects. The offline build uses a POSIX shell, the system assembler and linker through `cc`, gzip and system utilities. The [compression library](docs/FILES.md#compressed-data) reads and writes gzip, zlib and raw DEFLATE in Blast.

Try `./blast help std` to browse the installed standard library offline. `./blast help std:streams.records` shows the import and function signature.

Use `./blast help list` to explore collection operations. `./blast help map` shows a complete example. Add the type with `./blast help 'text[].map'` to see the callback inputs.

Connect [your editor](docs/EDITOR.md) to `./blast lsp` for completion, diagnostics, quick fixes, navigation and formatting.

The [motion example](examples/motion.blast) computes the distance traveled in one frame. The compiler checks the units. The program prints `One frame covers 0.25 m` and `0.3`.

```blast
func distancePerFrame(speed: Speed, rate: Frequency): Length
  return speed / rate
end

const distance = distancePerFrame(108.kmh, 120.hz)

print(`One frame covers ${distance}`)
print(0.1 + 0.2)
```

To build an optimized executable, choose a new output path.

```sh
work="$(mktemp -d)"
./blast build examples/dispatch.blast -o "$work/dispatch"
"$work/dispatch" 3 2
./blast test --mutate examples/dispatch.blast
```

The [dispatch tests](examples/dispatch.blast) must catch both an implementation that accepts every order and one that rejects every order. A crash counts as a different failure.

## Run a local app

[Blast Board](docs/APPS.md) is a task tracker with a terminal interface and a browser view. Both use the same [task model](examples/board/src/board.blast) and JSON file. Run it in a temporary directory to try it with disposable data.

```sh
work="$(mktemp -d)"
./blast verify --frozen --mutate examples/board
./blast build --frozen examples/board -o "$work/board"
export BLAST_BOARD_FILE="$work/tasks.json"
"$work/board" add "Try my first Blast app" high
"$work/board" serve 0
```

Open the loopback URL printed by the program. Change a task, stop the server with Ctrl+C and run `"$work/board" list` in the same shell. The server runs locally and needs no browser scripts, package manager or external service.

## What works together

Coming from TypeScript? [Write your first Blast program](docs/TYPESCRIPT.md) using familiar declarations, short collection blocks and typed async results.

| Try it | What to look for |
|---|---|
| [Orders](examples/orders.blast) | Filter orders, sum exact prices and handle a missing match before printing JSON. |
| [Invoices](examples/invoices.blast) | Group paid invoices by customer and total each group while keeping customer names. |
| [Payments](examples/payment.blast) | Parse a payment state and [handle every case](docs/SYNTAX.md#enums-and-match), including an unfamiliar input. |
| [Price lookup](examples/lookup.blast) | Use [cases with data](docs/SYNTAX.md#cases-with-data) to distinguish a missing product, an unknown price and a free item. |
| [Order fulfillment](examples/fulfillment.blast) | Drain a [queue](library/README.md#stacks-and-queues) in arrival order and review the latest shipment on a stack. |
| [Undo and redo](examples/history.blast) | Run `./blast test --mutate examples/history.blast` to check that editing a copy preserves the original history. |
| [Fit a line](examples/fit.blast) | Run `./blast examples/fit.blast` to fit four readings, predict the next value and handle a missing model. |
| [Calibrate from a file](examples/calibration.blast) | Read pairs of measurements and check [a fitted line and its uncertainty](docs/STATISTICS.md). |
| [Read a digital display](examples/digits.blast) | Run [batched inference](docs/TENSORS.md) with a tensor budget and keep tied predictions. |
| [Read a file](docs/FILES.md) | Run `./blast examples/read.blast compiler/dependencies.toml`. Try JSON, YAML, XML, delimited data, documents or spreadsheets. |
| [Load on first use](docs/SYNTAX.md#lazy-values) | Run `./blast examples/lazy.blast` with no arguments, then try a price file and several items. |
| [Values and methods](examples/player.blast) | Edit a copy with `mut`. The original score stays at 100. |
| [One rule shared by a CLI and an HTTP server](docs/WORKSPACES.md#share-a-scoring-rule) | Preview an award with `./blast run --frozen --package player-cli examples/workspace Nova 100 400`. |
| [Time Trial](docs/TIME_TRIAL.md) | [Drive through 24 gates](docs/TIME_TRIAL.md#drive-a-lap) with the arrow keys, replay a recording and share a leaderboard between the CLI and browser. |
| [Scoring](examples/qualifying.blast) | Run `./blast examples/qualifying.blast 74000 1`, then add a millisecond. [Test the rule](docs/LAB.md) against known mistakes. |
| [Iteration](examples/laps.blast) | Use `50.times do` and interpolate a lap number. |
| [Batches](examples/batches.blast) | Process three orders at a time, limit work to two concurrent calls and [keep each result](docs/SYNTAX.md#collect-every-result). |
| [Async calls](examples/async.blast) | Read two files with `await parallel(...)`. Try `./blast examples/async.blast examples/hello.blast examples/motion.blast`. |
| [Parallel work](examples/parallel.blast) | Update independent roster entries and join before reading the results. |
| [Diagnostics](examples/total.blast) | Run `./blast run --json examples/total.blast 10 oops` to see a deliberate error with caller locations. |
| [Workspaces](docs/WORKSPACES.md) | Run `./blast verify --frozen --mutate examples/workspace` across local packages. |
| [Portable calculations](docs/BOUNDED.md) | Export a checked integer function as a standalone object. |
| [Signature verification](docs/CRYPTOGRAPHY.md) | Run `./blast crypto check` with a compatible OpenSSL installation. |
| [Checked integer workloads](docs/PERFORMANCE.md#checked-integer-workloads) | Run `./blast bench kernels` for timings and independent result checks. |

Use `./blast --help` for commands, `./blast self-test` for the native test suite, and `./blast bench telemetry --max-ns 500` to measure a sensor calculation and fail if any individual reading exceeds 500 ns. The [measurement guide](docs/PERFORMANCE.md) includes a reproducible million-call run, raw observations, timer controls and the limits of the result.

## Project status

This is an unversioned development build. The compiler has bootstrapped on macOS with Apple silicon, on physical Arm64 Linux and in [Linux guests](docs/NATIVE.md#requirements) for AArch64 and x86-64. The [host check](docs/PROJECT-TRIAL.md#verify-a-linux-host) runs the native suite and produces a report you can verify on a second machine. The [cross-target checks](tests/check-cross.sh) inspect generated ELF objects for AArch64 and x86-64 without executing them on those targets.

## Working on Blast

Start with the [compiler map](compiler/README.md) to follow a program from source to native code. The [library reference](library/README.md) connects standard imports to their implementations. The [test guide](tests/README.md) shows where to put an example, a rejected program or an independent expected result.

See the [source guide](CONTRIBUTING.md) for build and verification commands. Run `./blast dist "$work/blast"` with a fresh destination to create a standalone source distribution with the compiler, runtime, examples, tests and benchmarks.

## License

Blast is available under the [MIT License](LICENSE). Copyright © 2026 amit-feldman and the Blast contributors.

You can build and sell closed-source software with Blast. Keep the copyright and permission notices with copies or substantial portions of Blast you distribute. See [commercial releases](docs/REUSE.md#commercial-releases) for guidance on runtime code and dependencies.
