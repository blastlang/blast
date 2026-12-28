# Blast standard library

Import a built-in module by its `std:` name. This script prints `hello · world · Blast` and works without a package manifest.

```blast
import { split, join, trim } from "std:text";

let parts = split(trim(" hello,world "), ",");
mut parts.push("Blast");
print(join(parts, " · "));
```

## Standard imports

| Import | Functions | Boundaries |
|---|---|---|
| `std:text` | `byteLength`, `byteAt`, `sliceBytes`, `findText`, `startsWith`, `endsWith`, `codePoint`, `split`, `join`, `trim`, `replaceAll` | Slice ends are exclusive. Invalid UTF-8 boundaries fail. `trim` handles ASCII whitespace. Separators must be nonempty |
| `std:io` | `readText`, `readBytes`, `readStdin`, `readStdinBytes`, `writeText`, `writeBytes`, `write`, `warn`, `fail` | Text input requires valid UTF-8. Byte input preserves arbitrary data. Writes require a new file. `write` omits the trailing newline. `warn` writes to stderr. `fail` reports a runtime error |
| `std:fs` | `pathKind`, `canonicalPath`, `createDir`, `listDir`, `replaceTextFile`, `readRange`, `fileContains`, `loadFiles`, `loadTextFiles`, `hasFile`, `hasTextFile` | Ranges take byte offset and count. The snapshots own immutable file contents. Keys use the exact path spelling |
| `std:bytes` | `fromText`, `toText`, `validUtf8`, `findByte` | Byte indexes return integers from 0 to 255. Decoding validates UTF-8. Search returns −1 on a miss |
| `std:crypto` | `sha256`, `cryptoVersion`, `verifyMlDsa65`, `verifySlhDsaSha2_128s`, `mlKem768SelfTest` | All except SHA-256 use an optional [OpenSSL provider](../docs/CRYPTOGRAPHY.md) |
| `std:process` | `envOr`, `exit` | Environment values have a fallback. A test that calls `exit` fails. |
| `std:thread` | `threadId` | An identifier for the current native thread |
| `std:time` | `monotonicNanos` | Elapsed time from a monotonic clock in nanoseconds. Resolution depends on the OS |
| `std:perf` | `heapAllocs`, `bufferCopies`, `liveObjects`, `blackBox` | Counts Blast runtime operations. `blackBox` keeps a changing integer visible in an optimized benchmark |
| `std:math` | `abs`, `min`, `max`, `clamp` | Checked signed integers. A reversed clamp interval fails |

Use `mut items.push(value);`, `mut items.setAt(index, value);` and `mut items.dropLast();` to edit a list. The checker rejects updates to read-only values. Runtime bounds checks stay enabled in optimized builds.

## Implementation

The [compiler catalog](../compiler/src/check/builtins.blast) maps each imported name to its argument types, result and runtime symbol. [core.blast](core.blast) implements helpers in Blast. [LLVM modules](llvm) handle low-level operations such as [value storage](llvm/values.ll), [file access](llvm/files.ll) and [thread scheduling](llvm/threads.ll). The [platform directory](llvm/platform) contains the host-specific declarations selected by the [driver](../bootstrap/driver.sh).

To change a standard function, check its catalog entry and matching implementation together. The [library program](../tests/compiler/library.blast) exercises public imports. The [runtime tests](../tests/runtime) check behavior at the native boundary.

```sh
/bin/sh tests/check-language.sh
/bin/sh tests/check-files.sh
```

For local modules and dependencies, see [projects and workspaces](../docs/WORKSPACES.md).
