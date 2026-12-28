# Blast

[Get started](#try-blast) · [Examples](examples) · [Guides](docs/README.md) · [Language](docs/SYNTAX.md) · [Standard library](library/README.md) · [Performance](docs/PERFORMANCE.md) · [Contributing](CONTRIBUTING.md)

Blast is a general-purpose programming language in development. Start with one line, add types where they help, and build a native executable from the same file. The [compiler](compiler/src/main.blast) is written in Blast and generates machine code through LLVM.

```blast
print("Hello, World!");
```

## Try Blast

On Apple silicon with the macOS command line tools installed, run these commands from the repository root.

```sh
./blast examples/hello.blast
./blast examples/motion.blast
./blast test examples/motion.blast
```

The first command builds the local compiler from a [checked seed](docs/BOOTSTRAP.md). Later runs reuse it. The native workflow works offline with a POSIX shell, Clang, gzip and system utilities.

The [motion example](examples/motion.blast) computes the distance traveled in one frame. The compiler checks the units. The program prints `One frame covers 0.25 m` and `0.3`.

```blast
func distancePerFrame(speed: Speed, rate: Frequency): Length
  return speed / rate;
end

const distance = distancePerFrame(108.kmh, 120.hz);
print(`One frame covers ${distance}`);
print(0.1 + 0.2);
```

To build an optimized executable, choose a new output path.

```sh
work="$(mktemp -d)"
./blast build examples/dispatch.blast -o "$work/dispatch"
"$work/dispatch" 3 2
./blast test --mutate examples/dispatch.blast
```

The [dispatch tests](examples/dispatch.blast) must catch both an implementation that accepts every order and one that rejects every order. A crash counts as a different failure.

## What works together

| Try it | What to look for |
|---|---|
| [Values and methods](examples/player.blast) | Edit a copy with `mut`. The original score stays at 100. |
| [Scoring](examples/qualifying.blast) | Run `./blast examples/qualifying.blast 74000 1`, then add a millisecond. [Test the rule](docs/LAB.md) against known mistakes. |
| [Iteration](examples/laps.blast) | Use `50.times do` and interpolate a lap number. |
| [Async calls](examples/async.blast) | Read two files with `await parallel(...)`. Try `./blast examples/async.blast examples/hello.blast examples/motion.blast`. |
| [Parallel work](examples/parallel.blast) | Update independent roster entries and join before reading the results. |
| [Diagnostics](examples/total.blast) | Run `./blast run --json examples/total.blast 10 oops` to see a deliberate error with caller locations. |
| [Workspaces](docs/WORKSPACES.md) | Run `./blast verify --frozen --mutate examples/workspace` across local packages. |
| [Portable calculations](docs/BOUNDED.md) | Export a checked integer function as a standalone object. |
| [Signature verification](docs/CRYPTOGRAPHY.md) | Run `./blast crypto check` with a compatible OpenSSL installation. |

Use `./blast --help` for commands, `./blast self-test` for the native test suite, and `./blast bench telemetry --max-ns 500` to measure a sensor calculation and fail if any individual reading exceeds 500 ns. The [measurement guide](docs/PERFORMANCE.md) includes a reproducible million-call run, raw observations, timer controls and the limits of the result.

## Project status

This is an unversioned development build. The tested host is macOS on Apple silicon. The [cross-target checks](tests/check-cross.sh) inspect generated ELF objects for AArch64 and x86-64 without executing them on those targets.

## Working on Blast

Start with the [compiler map](compiler/README.md) to follow a program from source to native code. The [library reference](library/README.md) connects standard imports to their implementations. The [test guide](tests/README.md) shows where to put an example, a rejected program or an independent expected result.

See the [source guide](CONTRIBUTING.md) for build and verification commands. Run `./blast dist "$work/blast"` with a fresh destination to create a standalone source distribution with the compiler, runtime, examples, tests and benchmarks.

## License

Blast is available under the [MIT License](LICENSE). Copyright © 2026 amit-feldman and the Blast contributors.

You can build and sell closed-source software with Blast. Keep the copyright and permission notices with copies or substantial portions of Blast you distribute. See [commercial releases](docs/REUSE.md#commercial-releases) for guidance on runtime code and dependencies.
