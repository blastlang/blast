# Blast guides

## Write a program

| Goal | Guide |
|---|---|
| Run a script or build an executable | [Native builds](NATIVE.md) |
| Step through a failing program in LLDB | [Debug a native program](NATIVE.md#debug-a-native-program) |
| Get completion, diagnostics and navigation while you type | [Editor setup](EDITOR.md) |
| Build a task tracker with a CLI, local store and browser view | [Local applications](APPS.md) |
| Score a run, watch a replay and change the course | [Time Trial](TIME_TRIAL.md) |
| Require a client certificate on loopback | [Local mutual TLS](APPS.md#require-client-certificates) |
| Commit related records and upgrade a schema | [Local transactions and migrations](DATABASE.md) |
| Translate familiar collection queries and async calls | [Writing Blast after TypeScript](TYPESCRIPT.md) |
| Use records, exact decimals, units and parallel loops | [Language syntax](SYNTAX.md) |
| Understand what the compiler can infer and when a value is present | [Type inference and narrowing](TYPES.md) |
| Update a project to a newer compiler | [Compatibility and migration](COMPATIBILITY.md) |
| Extract structured data, documents and spreadsheets | [Files](FILES.md) |
| Schedule a local event or resolve a repeated hour | [Dates, clocks and time zones](CALENDAR.md) |
| Calibrate a model and verify its estimates | [Fit a line to observations](STATISTICS.md) |
| Read digits and set an inference budget | [Typed tensors and dense networks](TENSORS.md) |
| Work with text, numbers and other built-in operations | [Standard library](../library/README.md) |
| Create a project or share a package | [Projects and workspaces](WORKSPACES.md) |
| Build a timing app and change a race rule | [Independent project trial](PROJECT-TRIAL.md) |
| Write tests and see which mistakes they catch | [Testing](TESTING.md) and [scoring lab](LAB.md) |
| Export a calculation for another host | [Bounded functions](BOUNDED.md) |
| Verify a signature with a local provider | [Cryptography](CRYPTOGRAPHY.md) |
| Reproduce a measurement | [Performance](PERFORMANCE.md) |
| Compare arithmetic, scanning, lookups and in-place updates | [Checked integer workloads](PERFORMANCE.md#checked-integer-workloads) |
| Replay a simulation under different frame rates | [Variable frame rates](PERFORMANCE.md#variable-frame-rates) |
| Include Blast in a product | [Reuse and notices](REUSE.md) |

## Work on the toolchain

Trace [one expression](ARCHITECTURE.md) from source to machine code, then find its implementation in the [compiler map](../compiler/README.md). The [bootstrap guide](BOOTSTRAP.md) explains how the compiler builds itself. Use the [test guide](../tests/README.md) to choose a regression check and the [contributor guide](../CONTRIBUTING.md) to verify the checkout.
