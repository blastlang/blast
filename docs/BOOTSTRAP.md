# A compiler written in Blast

[Compiler entry](../compiler/src/main.blast) · [Driver](../bootstrap/driver.sh) · [Rebuild checks](../bootstrap/native.sh) · [Standalone guide](NATIVE.md)

## Run it

The first `./blast` run checks the seed and builds a native compiler under `out/`. The name includes the host and the seed digest. Switching revisions selects the corresponding compiler, even if a previous build left an `out/blastc` behind. Only a completed compiler becomes visible to other commands.

Set `BLASTC` to use a specific executable. The earlier `./blast self` spelling remains an alias.

```sh
./blast examples/hello.blast
./blast examples/parallel.blast
./blast check --json examples/player.blast
./blast verify --frozen --mutate examples/workspace
./blast self-test
```

The launcher, build driver and test supervisor are POSIX shell. Blast handles source loading, packages, checking and diagnostics. Its [native backend](../compiler/src/codegen/native.blast) allocates registers, encodes instructions and writes object files. Blast compiles both the [runtime](../library/core.blast) and the program. The [hosted entry point](../compiler/src/lower/hosted.blast) receives the argument count and array from the system. The driver calls `cc` to link the two objects.

## A source tree without JavaScript

```sh
folder="$(mktemp -d)"
./blast dist "$folder/blast"
cd "$folder/blast"
./blast bootstrap --check-seed -o out/blastc
export BLASTC="$PWD/out/blastc"
./blast self-test
./blast bench files --json
```

The [distribution builder](../bootstrap/dist.sh) copies an explicit set of compiler, runtime, example, test and benchmark files. It includes the [signature verification command](../tools/crypto.blast), license and security policy. Generated binaries, the layer checker and the guide checker stay in the development checkout. On the tested Mac, `/bin/sh tests/check-distribution.sh` verifies this workflow with a fresh home directory and only `/usr/bin:/bin` on the path. It deliberately damages the copy of the seed digest, expects a rejection before any executable appears, restores the digest and tests the clean build.

## What bootstrapping checks

1. Check the [seed digest](../bootstrap/seed/sha256) over the four assembly sources. Assemble the source for the current host and link it with the system libraries. The seed already contains the compiler and its runtime. Both the source and the seed must come from a trusted copy. The adjacent digest detects accidental changes. Authenticate the source separately.
2. Use the seed compiler once to build the current [compiler package](../compiler/dependencies.toml). This allows changes to the compiler itself. The first seed must already understand the syntax and runtime calls that are used to implement the next version.
3. Generate three more compilers from the same sources. Compare their generated seed source, compiler objects, core library objects and linked executables byte for byte. The bootstrapper and the ordinary compiler build use the same object and executable names because linkers can record them in the binary. Each generation must run an [application](../tests/compiler/application.blast) with known output and reject an invalid return type before emitting code.
4. With `--check-seed`, require the compiler to reproduce all four assembly sources byte for byte. A stale source is a failure even if it targets a different machine. The [native tests](../tests/check-native.sh) check independent expected outputs, rejected programs, faulty implementations, provider behavior and mutation results.

The [host check](../tests/check-bootstrap.sh) also builds the frozen `compiler` package with the new compiler and compares that executable with the bootstrap result. This comparison uses the same host, linker, libraries and build settings, including `BLAST_MEMORY_AUDIT=0`.

### Inspect the seed

The [bootstrapper](../bootstrap/native.sh) uses four files, in this order. Each holds the core library followed by the compiler. The machine that creates the seed needs only its own assembler. Blast emits the other three assembly sources directly.

| Host | Compressed assembly |
|---|---|
| macOS Arm64 | [darwin-arm64.s.gz](../bootstrap/seed/darwin-arm64.s.gz) |
| macOS x86-64 | [darwin-x86_64.s.gz](../bootstrap/seed/darwin-x86_64.s.gz) |
| Linux Arm64 | [linux-aarch64.s.gz](../bootstrap/seed/linux-aarch64.s.gz) |
| Linux x86-64 | [linux-x86_64.s.gz](../bootstrap/seed/linux-x86_64.s.gz) |

To inspect the Linux Arm64 source locally, run `gzip -dc bootstrap/seed/linux-aarch64.s.gz | less`. The manifest has one line per target, with the target name, one space, the lowercase SHA-256 of the decompressed bytes and a newline. The stored digest covers those four lines. Compression settings can vary across hosts.

To check a new compiler before selecting it, use a fresh output path. Ordinary `bootstrap` with no output flag leaves your installed compiler unchanged.

```sh
work="$(mktemp -d)"
./blast bootstrap --check-seed --json -o "$work/blastc"
BLASTC="$work/blastc" ./blast self-test
```

When the compiler changes, `--from` accepts a trusted intermediate compiler that emits the current runtime interfaces and the `main` entry point. `--write-seed` writes the four compressed assembly files and their shared digest into a fresh directory. Review the new sources and outputs before replacing the previous seed. A new runtime primitive may require two builds. Register the signature first, then use the intermediate compiler to compile code that imports it.

## What the checkout requires

The compiler, standard library entry points, examples, benchmarks and [guide checker](../tools/guides.blast) use Blast. A POSIX shell starts the compiler, runs external tools and supervises tests. The native build uses the system assembler and linker through `cc`. The optional C emitter produces self-contained source for instrumentation and comparisons. These checks use a C11 compiler with 128-bit integers and overflow builtins.

Use `/bin/sh tests/check-source.sh` for the development checkout. The [distribution test](../tests/check-distribution.sh) builds in a fresh directory and checks for missing or unexpected files. It checks that the builder rejects a linked source directory, that the launcher rejects symbolic links in the default compiler path and that a damaged seed cannot install a compiler.

This development build remains unversioned. The bootstrap has run on macOS Arm64, on physical Linux Arm64 and in Alpine Linux guests for AArch64 and x86-64. Check the system requirements in the [native guide](NATIVE.md) before trying another host.

## Diagnostics and performance

The [lexer](../compiler/src/syntax/lexer.blast) tracks byte positions. `tokens` reports one-based UTF-8 byte columns. The [diagnostic renderer](../compiler/src/syntax/diagnostics.blast) converts compiler ranges to zero-based UTF-16 offsets and one-based line and column numbers. A proposed edit from `check --json` appears as a verified fix only after a second check of the program with the edit applied in a temporary overlay. The source file stays untouched. Native runtime frames report one-based UTF-8 byte columns.

A named script may reuse a linked executable in a private `out/runs` directory. Blast still loads and checks the source graph. The cache checks the program object, core object, runtime sources, host toolchain identity, build settings and binary digest. A changed import, diagnostic configuration that changes generated code or damaged artifact causes a fresh build. Up to 256 path slots are shared by the checkout. Use `./blast run --no-cache file.blast` or `BLAST_NO_CACHE=1` to avoid retaining binaries. Standard input, native tests, programs using the optional OpenSSL provider and release builds bypass the cache. Set `BLAST_MEMORY_AUDIT=1` to count runtime allocations, check reserved capacity before writes and fail on live managed objects at normal process exit.
