# Blast native toolchain

Run this one-line program from the [Hello World example](../examples/hello.blast).

```blast
print("Hello, World!")
```

```sh
./blast examples/hello.blast
./blast examples/async.blast examples/hello.blast examples/motion.blast
./blast test --mutate examples/dispatch.blast
./blast verify --mutate --frozen examples/workspace
./blast run examples/workspace 73000 2
./blast bench files --json
./blast bench ordering --json | ./blast tests/oracles/ordering.blast
./blast bench tables --json | ./blast tests/oracles/tables.blast
./blast bench storage --json | ./blast tests/oracles/storage.blast
./blast bench calls --json | ./blast tests/oracles/calls.blast
./blast bench signal --json | ./blast tests/oracles/signal.blast
BLAST_THREADS=4 ./blast bench replay --json | ./blast tests/oracles/replay.blast
./blast bench telemetry --json --seed 2147483646
work="$(mktemp -d)"
./blast bench telemetry --sweep "$work/measurements" --max-ns 500
```

The first run builds and checks the compiler for this host and seed. Later commands reuse the matching executable under `out/`. A new seed triggers a fresh build. Use trusted sources and a trusted seed. This development tool can execute native programs with your account’s permissions. Review the [security policy](../SECURITY.md) before running unfamiliar changes.

The sweep measures 1,048,576 individual sensor classifications across eight seeds. It keeps every reading and exits with a failure if any call exceeds the selected limit. Each observation includes clock overhead and any interruptions. Read `summary.json` in the new directory, then use `./blast bench telemetry --seed N --row R` to replay a slow input.

## Repeated runs

`./blast run` checks the application and emits its native object on every run. For an unchanged program, Blast can skip compiling the runtime and linking the executable again. It checks the compiler binary, application object, link settings, runtime sources, selected providers and required runtime functions before running a verified copy of the cached program. Program arguments can change between runs.

The launcher uses up to 256 slots under `out/runs`. Set `BLAST_RUN_CACHE` to an absolute path on the same filesystem as the build's temporary directory to choose a different private cache. Keep the directory owned by your account with mode `0700`. Use `./blast run --no-cache examples/hello.blast` or set `BLAST_NO_CACHE=1` to bypass it. Standard input, TLS and programs that link a separate crypto provider bypass the cache automatically.

## Requirements

Use a 64-bit macOS or Linux host with a POSIX shell, `cc` with the system assembler and linker, gzip and system utilities. On macOS install the command line tools and SDK. Linux builds link pthreads, libm and libcrypto. When `cc` cannot find `libcrypto.so`, Blast looks for `libcrypto.so.3` or `libcrypto.so.4` on the same search path. Native compiler builds work with these runtime libraries alone.

The full test suite also compiles generated C11 for comparison and instrumentation. On Linux install the matching OpenSSL development headers for those checks, including `openssl/sha.h` for SHA-256. Individual programs built with `--emit c` only include the headers for the providers they use. For example, the [greeting](../examples/hello.blast) builds with a C11 compiler alone. The [document readers](../library/files.blast) use the [DEFLATE decoder](../library/formats/inflate.blast) written in Blast. Once those prerequisites are available, the build works offline.

The compiler has bootstrapped on Apple silicon running macOS and on physical Arm64 hardware running Ubuntu 24.04. The Alpine Linux checks use virtualized AArch64 and emulated x86-64. Physical Linux x86-64 and Intel macOS still need verification.

The [mutual TLS server](../library/http.blast) needs OpenSSL 3 or later with libssl and libcrypto. Compiling generated C for TLS also needs the matching development headers. On macOS the launcher checks Homebrew's OpenSSL prefixes. On Linux it uses the system linker by default. Set `BLAST_OPENSSL_PREFIX` to an absolute installation path to choose a specific provider. The [standalone check](../tests/check-tls.sh) also uses that installation's OpenSSL command. Plain local HTTP works without libssl.

For a complete local application, try the [project board](../examples/board/src/main.blast). Run `./blast run --frozen examples/board serve 0` and open the printed loopback address. The default data file is `~/.blast-board.json`. Set `BLAST_BOARD_FILE` to choose another file. The live loopback tests use curl if available and explicitly report a skip otherwise.

## Rebuild and check

```sh
./blast bootstrap --check-seed
./blast self-test
./blast check --json examples/player.blast
./blast graph examples/workspace
```

Run `./blast bootstrap --check-seed -o out/blastc` in a clean checkout. Blast creates `out/` after the checks pass. Other output directories must already exist. Use a fresh path. Use `export BLASTC="$PWD/out/blastc"` to select that build. The default launcher leaves this file alone and rejects symbolic links at `out`, `out/blastc` and the cached executable.

The [bootstrapper](../bootstrap/native.sh) checks the four decompressed assembly sources against their [recorded digest](../bootstrap/seed/sha256). This detects accidental changes. Trust in the compiler and seed comes from how you obtained them. The system assembler builds the source for your host. The assembled seed includes the compiler, the [runtime](../library/core.blast) and its entry point. The system linker resolves calls to the host libraries. Blast then rebuilds its [compiler](../compiler/src/main.blast). Three generations must produce identical host assembly, compiler objects and core objects. Each generation runs an example and rejects a program with a type error. `--check-seed` also compares the assembly for every target against the archived sources.

## Write a program

For completion, diagnostics, quick fixes, navigation and formatting, configure your editor to start `./blast lsp` over standard input and output. Give it the absolute path to the launcher and associate `*.blast` with the language ID `blast`.

Use `./blast new myapp` for a private local package. Use `./blast hello.blast` to run a single file, or `./blast build hello.blast -o hello` for a standalone optimized executable. Use a fresh output path. For the local command list, run `./blast help`. To look up a question mark in code, run `./blast help '?'` or `./blast help missing value`. Quote punctuation so the shell passes it through unchanged. Try `./blast help '??'` for a runnable fallback example. Use `./blast run help` if your package directory is named `help`.

Use `//` or `/* … */` only when useful. A block comment closes at the first `*/`. The [comments fixture](../tests/compiler/comments.blast) shows delimiters inside strings and interpolations. [Values and methods](../examples/player.blast), [loops](../examples/laps.blast), [async file comparison](../examples/async.blast), [exact decimals and metric units](../examples/motion.blast), [arguments and logging](../examples/total.blast) and [local packages](../examples/workspace/dependencies.toml) all run with this compiler.

## Debug a native program

Build a hosted executable from a file or project. Set a breakpoint inside the loop in [total.blast](../examples/total.blast), run with a bad amount and step into the conversion.

```sh
work="$(mktemp -d)"
./blast build --debug examples/total.blast -o "$work/total"
lldb --no-lldbinit -b -o 'breakpoint set -f total.blast -l 9' \
  -o 'run x' -o step -o bt -o continue "$work/total"
```

Look for `parseAmount` at line 2, `total` at line 9 and the script at line 15. Continuing reports `BLAST_INPUT` and the program exits with status 1. To stop on a runtime error before Blast handles it, set a breakpoint on `bl_error`.

Blast's [native writer](../compiler/src/codegen/dwarf.blast) emits [DWARF 4](https://dwarfstd.org/doc/DWARF4.pdf) function names, line tables and locations for arguments and locals. Linux keeps them in the executable. On macOS, keep the sibling `.dSYM` bundle with the executable. Both names must be fresh. Debug symbols contain absolute source paths. Keep debug artifacts private and rebuild after editing the source.

Use `frame variable` in LLDB or `info args` in GDB to inspect `int`, `float` and `bool` arguments. The value of a `mut` argument follows updates in the function. Try the [dispatch example](../examples/dispatch.blast).

```sh
work="$(mktemp -d)"
./blast build --debug examples/dispatch.blast -o "$work/dispatch"
lldb --no-lldbinit -b -o 'breakpoint set -f dispatch.blast -l 2' \
  -o 'run 3 5' -o 'frame variable' -o continue "$work/dispatch"
```

Look for `available = 3` and `requested = 5`. LLDB can label the 64-bit integer and floating point values as `long` and `double`. Display starts at the first executable statement after the arguments have been stored.

The same LLDB command shows local `int`, `float` and `bool` bindings with their own stack storage. Use `info locals` in GDB. A local becomes visible after its first assignment. Its scope ends when control leaves the block. The [scope example](../tests/runtime/debug-scopes.blast) uses the same name in separate branches and steps through error recovery. When you stop at `bl_error`, use `up` to see the caller. The [failed lookup](../tests/runtime/debug-failure.blast) shows why the stop matters. With input `9` only `anchor` is initialized. With `2` you can also inspect `chosen` and `saved`.

You can also inspect `text`, `bytes`, `int[]` and `float[]` arguments and local owners. For example, build the [buffer example](../tests/runtime/debug-buffers.blast) and stop after the first append.

```sh
work="$(mktemp -d)"
./blast build --debug tests/runtime/debug-buffers.blast -o "$work/buffers"
lldb --no-lldbinit -b -o 'breakpoint set -f debug-buffers.blast -l 15' \
  -o run -o 'frame variable name.byteLength ids.length saved.length ids.data[2]' \
  -o 'frame variable --format unsigned raw.data[2]' -o continue "$work/buffers"
```

The name uses ten UTF-8 bytes. The updated list has three elements and the saved copy still has two. The last ID is `3`. The final byte in `raw` is `255`. In GDB, use `p ids.data[2]` and `p/u raw.data[2]`.

The debugger presents `data` as a pointer into the current buffer. Stay within `byteLength` for text and `length` for the other buffers. Text previews can end at a zero byte. Read individual bytes to see what follows it. The `data` field is available only in the debugger.

The compiler still optimizes the program. Statements without machine code can share a stop or disappear. Generated helpers may use internal names. Captures, borrowed elements, other managed values, standard runtime internals and freestanding debug builds remain outside this support.

The [debug checks](../tests/check-debug.sh) compare ordinary and debug behavior. Use `/bin/sh tests/check-debug.sh --gdb` to check argument and local values on Linux. Run `/bin/sh tests/check-debug.sh --lldb` on a host where LLDB can launch programs to step through an imported function. A separate test runtime turns its own final error exit into an abort to verify the native crash stack. This test disables core dumps.

## License

The compiler and runtime use the [MIT License](../LICENSE). Keep its copyright and permission notices when distributing copies or substantial portions of Blast, including runtime code in a binary. Other dependencies have their own terms.

## Scope

This is an unversioned development build. The distribution includes the compiler, native runtime, seed, tests, examples and benchmarks. Use `./blast check --profile bounded bench/sensor.blast` to check a freestanding calculation or `./blast crypto check` to test the optional OpenSSL provider. The launcher and test scripts use shell. Blast emits machine code directly. Its [runtime](../library/core.blast) is written in Blast and calls host libraries through the system ABI.
