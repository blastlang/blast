# Local projects and workspaces

[Start here](../README.md) · [Example workspace](../examples/workspace/dependencies.toml) · [Resolver](../compiler/src/projects.blast) · [Tests](../tests/check-workspace.sh)

## Start locally

```sh
work="$(mktemp -d)"
./blast new "$work/hello"
./blast run "$work/hello" Nova
./blast verify --frozen "$work/hello"
./blast build "$work/hello" -o "$work/greet"
"$work/greet" Ada
```

`new` creates a private two-file package and its lockfile in a new directory. An existing directory is left untouched. Keep passing a file directly for a standalone script. A directory selects the closest package or the default member of a workspace. Use `--package NAME` before a workspace path to select another member.

## Follow a dependency

```sh
./blast graph examples/workspace
./blast run --frozen examples/workspace 73000 2
./blast verify --frozen --mutate examples/workspace
./blast check --package racing examples/workspace
```

The [app](../examples/workspace/apps/race-cli/src/main.blast) imports `Lap` and aliases `qualifies` as `isFast` from the [racing package](../examples/workspace/packages/racing/src/lib.blast). The package imports a [local helper](../examples/workspace/packages/racing/src/rules.blast). Each shared file is loaded once. The script prints `75 s` and `Qualified`. Running the test suite exercises both the exact cutoff and the first millisecond over it.

- The workspace lists local member paths or single-level patterns like `apps/*`. A member sets `package.name`, optionally `package.entry` (defaults to `src/main.blast`), and declares each workspace dependency in `[blast]` as `{ workspace = true }`.
- Import a name with `import { penalty } from "./rules";`. The extension is optional. The imported file must export that name. Relative imports stay inside the package directory. For a standalone script the boundary is the entry file's folder. Use `workspace:NAME` to cross packages.
- Imported modules may declare functions, records and tests. Ordinary top-level statements belong to the selected entry script. Unreachable files are outside this command's scope. Package and module cycles show the path that closed the cycle.
- `./blast lock PATH` records the resolved local members, entry paths, manifest digests and edges in `dependencies.lock`. `--frozen` rejects missing or stale resolutions and leaves the lock untouched. Editing a local source file changes the program identity without changing the lock. Foreign registries, downloads and package publishing remain outside this resolver.
- `verify` checks the selected graph, runs its reachable tests and builds an optimized executable in a temporary directory. At least one test is required. Use `build` with `-o` to keep a binary. Use `--json` for structured results.

## Standard imports

The [compiler catalog](../compiler/src/symbols.blast) declares the types of [native operations](../library/llvm). The [library checks](../tests/compiler/library.blast) exercise text, lists, numeric helpers and I/O using the native compiler. The following script reads and transforms a string without a package manifest.

```blast
import { split, join, trim } from "std:text";

let parts = split(trim(" hello,world "), ",");
mut parts.push("Blast");
print(join(parts, " · "));
```

| Import | Functions | Boundaries |
|---|---|---|
| `std:text` | `byteLength`, `byteAt`, `sliceBytes`, `findText`, `startsWith`, `endsWith`, `codePoint`, `split`, `join`, `trim`, `replaceAll` | Slice ends are exclusive. Invalid UTF-8 boundaries fail. `trim` handles ASCII whitespace. Separators must be nonempty |
| `std:io` | `readText`, `readBytes`, `readStdin`, `readStdinBytes`, `writeText`, `writeBytes`, `write`, `warn`, `fail` | Text input requires valid UTF-8. Byte input preserves arbitrary data. Writes require a new file. `write` omits the trailing newline. `warn` writes to stderr. `fail` reports a runtime error |
| `std:fs` | `pathKind`, `canonicalPath`, `createDir`, `listDir`, `replaceTextFile`, `readRange`, `fileContains`, `loadFiles`, `loadTextFiles`, `hasFile`, `hasTextFile` | Ranges take byte offset and count. The snapshots own immutable file contents. Keys use the exact path spelling |
| `std:bytes` | `fromText`, `toText`, `validUtf8`, `findByte` | Byte indexes return integers from 0 to 255. Decoding validates UTF-8. Search returns −1 on a miss |
| `std:crypto` | `sha256`, `cryptoVersion`, `verifyMlDsa65`, `verifySlhDsaSha2_128s`, `mlKem768SelfTest` | All except SHA-256 use an optional [OpenSSL provider](CRYPTOGRAPHY.md) |
| `std:process` | `envOr`, `exit` | Environment values have a fallback. A test that calls `exit` fails. |
| `std:thread` | `threadId` | An identifier for the current native thread |
| `std:time` | `monotonicNanos` | Elapsed time from a monotonic clock in nanoseconds. Resolution depends on the OS |
| `std:perf` | `heapAllocs`, `bufferCopies`, `liveObjects`, `blackBox` | Counts Blast runtime operations. `blackBox` keeps a changing integer visible in an optimized benchmark |
| `std:math` | `abs`, `min`, `max`, `clamp` | Checked signed integers. A reversed clamp interval fails |

Use `mut items.push(value);`, `mut items.setAt(index, value);` and `mut items.dropLast();` to edit a list. The checker rejects updates to read-only values. Runtime bounds checks stay enabled in optimized builds.
