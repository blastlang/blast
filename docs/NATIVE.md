# Blast native toolchain

Run this one-line program from the [Hello World example](../examples/hello.blast).

```blast
print("Hello, World!");
```

```sh
./blast examples/hello.blast
./blast examples/async.blast examples/hello.blast examples/motion.blast
./blast test --mutate examples/dispatch.blast
./blast verify --mutate --frozen examples/workspace
./blast run examples/workspace 73000 2
./blast bench files --json
./blast bench telemetry --json --seed 2147483646
work="$(mktemp -d)"
./blast bench telemetry --sweep "$work/measurements" --max-ns 500
```

The first run builds `out/blastc` when it is missing. Expect the initial build to take longer. Use trusted sources and a trusted seed. This development tool can execute native programs with your account’s permissions. Review the [security policy](../SECURITY.md) before running unfamiliar changes.

The sweep measures 1,048,576 individual sensor classifications across eight seeds. It keeps every reading and exits with a failure if any call exceeds the selected limit. Each observation includes clock overhead and any interruptions. Read `summary.json` in the new directory, then use `./blast bench telemetry --seed N --row R` to replay a slow input.

## Requirements

The tested host is Apple silicon with Clang 21, the macOS SDK, gzip, a POSIX shell and system utilities. The Linux path also expects libcrypto. Other hosts remain unverified. No JavaScript runtime, package downloads or network access are needed.

## Rebuild and check

```sh
./blast bootstrap --check-seed
./blast self-test
./blast check --json examples/player.blast
./blast graph examples/workspace
```

Run `./blast bootstrap --check-seed -o out/blastc` in a clean checkout. Blast creates `out/` after the checks pass. Other output directories must already exist. Use a fresh path. The default compiler path rejects symbolic links at `out` and `out/blastc`. Set `BLASTC` to select a trusted alternative.

The [bootstrapper](../bootstrap/native.sh) checks the decompressed [seed](../bootstrap/seed/compiler.ll.gz) against its recorded SHA-256. This detects accidental changes. Trust in the initial source and seed still comes from how you obtained them. The bootstrapper compiles the seed with LLVM, recompiles the [Blast compiler](../compiler/src/main.blast) and requires three generations to produce matching LLVM IR and object files. It runs a separate program and checks a rejected program at every generation. `--check-seed` also compares the final compiler IR with the starting seed.

## Write a program

Use `./blast new myapp` for a private local package. Use `./blast hello.blast` to run a single file, or `./blast build hello.blast -o hello` for a standalone optimized executable. Use a fresh output path. For the local command list, run `./blast --help`.

Use `//` or `/* … */` only when useful. A block comment closes at the first `*/`. The [comments fixture](../tests/compiler/comments.blast) shows delimiters inside strings and interpolations. [Values and methods](../examples/player.blast), [loops](../examples/laps.blast), [async file comparison](../examples/async.blast), [exact decimals and metric units](../examples/motion.blast), [arguments and logging](../examples/total.blast) and [local packages](../examples/workspace/dependencies.toml) all run with this compiler.

## License

The compiler and runtime use the [MIT License](../LICENSE). Keep its copyright and permission notices when distributing copies or substantial portions of Blast, including runtime code in a binary. Other dependencies have their own terms.

## Scope

This is an unversioned development build. The distribution includes the compiler, native runtime, seed, tests, examples and benchmarks. Use `./blast check --profile bounded bench/sensor.blast` to check a freestanding calculation or `./blast crypto check` to test the optional OpenSSL provider. The launcher and test scripts use shell. Low-level runtime operations use LLVM IR and host libraries.
