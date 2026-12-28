# Working on Blast

Follow a small program through the compiler, change one behavior and check both a valid use and a realistic mistake. The checkout has a single native entry point, `./blast`. Read the [security policy](SECURITY.md) before running unfamiliar changes or reporting a vulnerability.

## Source map

| Directory | Start here |
|---|---|
| [compiler](compiler) | [main.blast](compiler/src/main.blast) loads a package, checks declarations and emits LLVM IR. The [compiler guide](docs/ARCHITECTURE.md) follows a real expression. |
| [library](library) | [core.blast](library/core.blast) formats values and diagnostics. [LLVM modules](library/llvm) supply the low-level runtime and host bindings. |
| [bootstrap](bootstrap) | [native.sh](bootstrap/native.sh) verifies the seed and rebuilds the compiler. [driver.sh](bootstrap/driver.sh) runs the toolchain. |
| [tests](tests) | [Native checks](tests/check-native.sh), [compiler fixtures](tests/compiler), [runtime fixtures](tests/runtime) and [independent expectations](tests/oracles) |
| [bench](bench) | [File access](bench/files.blast) and [telemetry](bench/telemetry.blast) workloads, with a [measurement guide](docs/PERFORMANCE.md) |
| [examples](examples) | Runnable programs, inline tests and a [local workspace](examples/workspace) |
| [docs](docs) | [Syntax](docs/SYNTAX.md), [workspaces](docs/WORKSPACES.md), [testing](docs/TESTING.md) and [native builds](docs/NATIVE.md) |
| [tools](tools) | The [guide checker](tools/guides.blast) follows links from the root Markdown files and checks headings and code blocks. |

## Propose a change

Use `master` as the base branch. Keep the change focused and explain the behavior you verified, including a case that would have failed before the change. Remove credentials, personal paths and generated outputs from the diff. Check the [email stored in your commits](https://docs.github.com/en/account-and-profile/reference/email-addresses-reference) before publishing.

Blast uses the [MIT License](LICENSE). Contribute original work you can share under those terms. When reusing third-party material, [record its source and license](docs/REUSE.md#a-review-that-scales) and preserve the required notices.

## Commit messages

After the initial commit, use Conventional Commits. Start the subject with a type, an optional scope and a short description of the change.

- `feat(compiler): support nested imports`
- `fix(runtime): preserve empty lines when reading text`
- `test: cover zero-length lists`
- `docs: explain how to build the compiler`

For a breaking change, add `!` before the colon and explain the migration in the commit body.

## Change the compiler

A checkout can contain an older `out/blastc`. Rebuild the edited compiler at a fresh path and select it explicitly.

```sh
work="$(mktemp -d)"
./blast check --frozen compiler
./blast build compiler -o "$work/blastc"
BLASTC="$work/blastc" ./blast check examples/motion.blast
BLASTC="$work/blastc" ./blast self-test
```

A feature needs a working program and a failure case that distinguishes the intended behavior from a plausible bug. Check observable output, exit status, source location and effects where applicable. For a regression, demonstrate the failing behavior with the prior compiler. For a performance change, keep the workload and checks constant and record outliers.

## Verify a change

| Command | Scope |
|---|---|
| `./blast self-test` | Native programs, rejected inputs, independent test data, mutations, packages, cache, concurrency and file operations |
| `/bin/sh tests/check-sanitizers.sh` | Thread and address instrumentation on a compatible host |
| `/bin/sh tests/check-cross.sh` | Inspect two freestanding ELF targets and compare repeat builds |
| `./blast crypto check --json` | Local OpenSSL provider checks with fresh disposable keys |
| `/bin/sh tests/check-distribution.sh` | Build from a fresh native source distribution, reject a damaged seed and run the native suite |
| `/bin/sh tests/check-source.sh` | Compile examples, validate the guides and reject damaged documentation fixtures |
| `/bin/sh tests/check-laps.sh --all` | Check 3.6 billion inputs against an independent scoring rule and challenge six deliberate faults |

When the compiler or runtime changes, follow the [bootstrap guide](docs/BOOTSTRAP.md) to regenerate and compare a candidate seed. A seed change belongs with the source that produced it. Keep generated executables and benchmark scratch files in `out/` or a private temporary directory.

Report the commands run, the host, any unavailable hardware and remaining failures. Link new guides from an existing page so `./blast tools/guides.blast` can reach them.
