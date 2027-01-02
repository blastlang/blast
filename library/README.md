# Blast standard library

Use methods on common values and import the operations you need from `std:` modules. A script needs no manifest.

```blast
let parts = " hello,world ".trim().split(",")

mut parts.push("Blast")
print(parts.join(" · "))
```

This prints `hello · world · Blast`. See [language syntax](../docs/SYNTAX.md) for records, lists, ordered tables, ranges, queries and optional values.

Lists, tables and ranges have [stable sorting](../docs/SYNTAX.md#stable-sorting) without an import. Use `prices.sort` for ascending order or `orders.sortBy(descending: true) { |order| order.total }` to rank orders by total.

## Standard imports

| Import | Operations | Behavior |
|---|---|---|
| `std:async` | `Outcome<T>`, `Completion`, `attempt`, `Cancellation`, `cancellation`, `deadline` | Inspect [results](#async-results) and [stop groups and batches](../docs/SYNTAX.md#cancel-a-group-or-a-series-of-batches). |
| `std:collections` | `Stack`, `Queue`, `Set`, `BitSet`, `Partition`, `stack`, `queue`, `set`, `bitSet` | Keep values in [removal order](#stacks-and-queues), keep [distinct keys](#sets) or track [integer IDs](#bit-sets). Use [partition](../docs/SYNTAX.md#split-items-in-one-pass) to keep both sides of a selection. |
| `std:compression` | `compress`, `decompress`, `Compression` | Write or expand [gzip, zlib or raw DEFLATE](../docs/FILES.md#compressed-data) with an output limit. |
| `std:files` | `readData`, `readDocument`, `readText`, `readBytes`, [format-specific readers](../docs/FILES.md), `writeData`, `writeJSON`, `writeJSONLines`, [`toCSV`, `toTSV`](../docs/FILES.md#format-a-table-in-memory), [YAML](../docs/FILES.md#yaml-output), [TOML](../docs/FILES.md#toml-output) and [XML](../docs/FILES.md#xml-output) writers | Extract local data or [write a new file](../docs/FILES.md#write-a-new-file) in JSON, JSON Lines, YAML, TOML, XML, CSV, TSV or plain text. |
| `std:json` | `parseJSON` | Parse text into validated `JSON` or a [declared result type](../docs/FILES.md#read-a-typed-value). [Apply changes](../docs/FILES.md#apply-a-partial-update) with `changes.applyTo(current)`. `JSON(value)`, `toJSON` and `printJSON` are built in. |
| `std:store` | `Store<T>`, `store` | Read and update a [typed local snapshot](../docs/APPS.md#store-a-value). |
| `std:database` | `Database<T>`, `Snapshot<T>`, `readSnapshot`, `database`, `openDatabase`, `migrate` | [Read a snapshot, commit a transaction or change a schema](../docs/DATABASE.md) within one local file. |
| `std:streams` | `Reader`, `reader`, `Frames`, `Line`, `Lines`, `lineSource`, `JSONLines<T>`, `jsonLines`, `Rows`, `rowSource`, `csvRows`, `tsvRows`, `Records<T>`, `records`, `writeChunks`, `writeRecords` | [Stream bytes or lines](../docs/FILES.md#read-a-stream), [read fixed-size records](../docs/FILES.md#read-fixed-size-records), [query CSV or TSV rows](../docs/FILES.md#stream-csv-and-tsv) or [write a complete file in batches](../docs/FILES.md#write-a-stream). |
| `std:sequence` | `Step<T>`, `Source<T>`, `Entry<K, V>`, `Sequence<T, S>` | [Keep missing values](../docs/SYNTAX.md#optional-items) in a cursor or batch. [Use `.lazy`](../docs/SYNTAX.md#lazy-sequences) to load this module automatically and read items on demand. |
| `std:http` | `Server`, [`Router`, `router`](../docs/APPS.md#route-by-method-and-path), `Request`, `Response`, `Reply`, `ReplyStream`, `fetch`, `postJSON`, `putJSON`, `patchJSON`, `parseReply`, `stream`, `streamReply`, `streamBytes`, `streamText`, `jsonLines`, [`streamCSV`, `streamTSV`](../docs/APPS.md#export-a-table), `serve`, `plain`, `html`, `json`, `redirect`, `escapeHTML` | [Serve a local tool](../docs/APPS.md#handle-a-request) on IPv4 loopback. [Call a service](../docs/APPS.md#call-a-local-service) with `fetch` or `postJSON` and [read the reply](../docs/APPS.md#read-an-http-reply) or [stream it](../docs/APPS.md#stream-a-reply). |
| `std:https` | `Client`, `client`, `fetch`, `postJSON`, `putJSON`, `patchJSON`, `stream` | [Call a service over TLS](../docs/APPS.md#call-a-service-over-tls) with certificate verification and an optional client identity. |
| `std:tls` | `mutualTLS` | [Load a server identity and client issuers](../docs/APPS.md#require-client-certificates) for `Server.serveTLS`. |
| `std:url` | `encodeComponent`, `decodeComponent`, `encodeForm`, `decodeForm` | Encode and decode UTF-8 [components and form fields](url.blast). Only form decoding converts a literal plus to a space. |
| `std:text` | [Text operations](#text) | Index text by scalar or work with byte offsets explicitly. |
| `std:unicode` | `lower`, `upper`, `caseFold`, `normalize`, `NormalForm`, `graphemes`, `graphemeCount` | [Group, convert or compare Unicode text](#text). |
| `std:regex` | `regex`, `escapeRegex`, `Regex`, `Match` | [Find and capture text](#regular-expressions) with a reusable pattern. |
| `std:math` | [Numeric operations](#numbers) | Checked integers, finite floats and explicit rounding. |
| `std:signal` | `fft`, `ifft`, `spectrum`, `fourier`, `Fourier`, `Spectrum`, `Peak` | Analyze [sampled signals](#sampled-signals) with frequency units. |
| `std:complex` | `Complex`, `complex`, `polar` | Work with [complex numbers](#complex-numbers) in Cartesian or polar coordinates. |
| `std:bigint` | `BigInt`, `Division`, `bigInt`, `parseBigInt`, `unsigned` | Count [beyond 64 bits](#large-integers) with exact whole numbers. |
| `std:combinatorics` | `choose`, `permutations`, `factorial` | Count [selections and arrangements](#selections-and-arrangements) without enumerating them. |
| `std:statistics` | `mean`, `median`, `quantile`, `distribution`, `stridedMean`, `sampleDeviation`, `Observation`, `fitLine`, `LinearFit` | [Query a sample](../docs/STATISTICS.md#query-a-sample) or [estimate a line and its standard errors](../docs/STATISTICS.md). |
| `std:linalg` | `solve`, `leastSquares`, `qr`, `QR` | [Solve equations and fit data](../docs/TENSORS.md#solve-equations-and-fit-data) with a reusable factorization. |
| `std:tensor` | `Tensor<T>`, `tensor`, `add`, `subtract`, `multiply`, `sum`, `mean`, `minimum`, `maximum`, `argmin`, `argmax`, `softmax`, `logSoftmax`, `crossEntropy`, `crossEntropyGradient`, `dot`, `matmul`, `Activation`, `Dense`, `dense`, `Network`, `network`, `InferencePlan` | [Reduce tensors, multiply matrices and run batched predictions](../docs/TENSORS.md) with an explicit budget for inference. |
| `std:bits` | [Word operations](#word-operations) | Combine, shift, rotate, reverse or count bits in a 64-bit word. |
| `std:bytes` | `fromText`, `toText`, `validUtf8`, `findByte`, [`firstDifference`](../docs/FILES.md#find-the-first-byte-that-changed), `slice`, `pack`, `joinBytes`, [binary reads](../docs/FILES.md#binary-data) and [packed fields](../docs/FILES.md#read-packed-fields) | Bytes range from 0 to 255. `findByte` returns −1 on a miss. `firstDifference` returns `nil` for equal buffers. |
| `std:io` | `readText`, `readBytes`, `readStdin`, `readStdinBytes`, `readChunk`, `writeText`, `writeBytes`, `write`, `warn`, `fail` | File writes require a new path. `write` omits the newline. `warn` writes to stderr. `fail` raises a catchable error. |
| `std:path` | `Path`, `path` | [Join paths, list children and read typed files](../docs/FILES.md#work-with-paths). |
| `std:fs` | `pathKind`, `canonicalPath`, `createDir`, `listDir`, `replaceTextFile`, `rewriteTextFile`, `readTextIfPresent`, `commitText`, `readRange`, `fileContains`, `loadFiles`, `loadTextFiles`, `hasFile`, `hasTextFile` | `rewriteTextFile` requires an existing regular file and preserves permission bits. A range takes a byte offset and count. Snapshot keys use the exact path spelling. |
| `std:cli` | `Command<T>`, `parseArgs`, `usage` | Read [typed command-line options](#command-line-options) and positional inputs. |
| `std:process` | `run`, `runBytes`, `ProcessResult`, `envOr`, `exit` | [Run a program](#running-a-program), read an environment value with a fallback or end the process. Tests cannot pass by calling `exit`. |
| `std:random` | `Random`, `random`, `randomStreams` | [Replay a simulation](#reproducible-sampling) or sample a list without changing it. |
| `std:thread` | `threadId` | Identify the current native thread. See [async calls](../docs/SYNTAX.md#async-calls-and-errors). |
| `std:calendar` | `date`, `parseDate`, `parseDateTime`, `timeZone`, `timeZoneData`, `fixedOffset` | [Calculate dates and convert local times](../docs/CALENDAR.md), including skipped and repeated hours. |
| `std:time` | `unixSeconds`, `monotonicNanos`, `clockResolutionNanos`, `sleep`, `TickClock`, `tickClock` | Read the wall clock in whole seconds, measure elapsed nanoseconds or [advance a simulation](#simulation-clocks). `sleep(10.ms)` blocks the current thread. Give it a nonnegative `Duration`. |
| `std:terminal` | `interactive?`, `size`, `Size`, `Key`, `Keyboard`, `keyboard`, `KeyDecoder`, `keyDecoder` | [Read keys](#terminal-input) without waiting for a line. |
| `std:perf` | `heapAllocs`, `bufferCopies`, `liveObjects`, `managedBytes`, `peakManagedBytes`, `blackBox` | Measure [managed storage](../docs/PERFORMANCE.md#managed-storage) and keep an integer visible to an optimized benchmark. |
| `std:crypto` | `sha256`, `cryptoVersion`, `verifyMlDsa65`, `verifySlhDsaSha2_128s`, `mlKem768SelfTest` | SHA-256 is available in the standard runtime. The remaining operations use an [OpenSSL provider](../docs/CRYPTOGRAPHY.md). |

Use `readTextIfPresent(path)` to distinguish absence (`nil`) from an empty file (`""`). `commitText(path, before, after)` returns `true` on success, `false` when another writer has changed the snapshot and throws on an I/O error. A `nil` expectation creates a new file only. Both operations require regular files and reject a symbolic link as the final path component. [Store](store.blast) pairs these operations with typed JSON.

Use `readChunk(limit)` for a stream on standard input. It returns up to `min(limit, 65536)` bytes after one successful read. An empty result means end of input. A nonpositive limit raises `BLAST_CHUNK`. A read can split a UTF-8 character. The [editor protocol](../compiler/src/driver/protocol.blast) joins bytes before decoding text.

## Command-line options

Declare the options once. The [command parser](cli.blast) reads the arguments and generates a usage line from that record.

```blast
import "std:cli" { parseArgs, usage }

type Options
  label: text = "sample"
  percentile: int[] = []
  json: bool = false
end

if args.first === "--help"
  print(usage<Options>("summary"))
else
  const { options, inputs } = parseArgs<Options>(args)

  printJSON({options, inputs})
end
```

Try the [complete program](../examples/summary.blast) with five observations.

```sh
./blast examples/summary.blast --label latency --percentile 50 --percentile 75 --json 50 10 30 20 40
```

It prints `{"label":"latency","count":5,"results":[{"percentile":50,"value":30},{"percentile":75,"value":40}]}`. Run it with `--help` to see the options.

- A field named `maxRows` accepts `--max-rows 10` or `--max-rows=10`. The compiler rejects two fields with the same flag. Field names can use single underscores between words.
- Use `text`, `int`, [`BigInt`](#large-integers), `decimal`, `float`, `bool` or an enum with plain cases. An enum takes an exact case name. Repeat a list option to keep values in order. A second occurrence of a scalar is an error.
- A field without a default is required unless its type is optional. Use `bool = false` for a switch and `text[] = []` for a list that can be empty.
- Numeric options use the [text conversion rules](../docs/SYNTAX.md#text-and-numbers). For example, a `BigInt` field can take `--count=18446744073709551616` exactly. Both `decimal` and `float` accept a leading plus and extra leading zeroes. Surrounding whitespace is invalid.
- A switch accepts `--json`, `--json=true` and `--json=false`. Explicit values follow [`bool.parse`](../docs/SYNTAX.md#reading-a-switch). An empty, uppercase or numeric value raises a command error.
- `inputs` keeps positional strings in order. Use `--` before inputs starting with a dash, as in `./blast examples/summary.blast --percentile 0 -- -7 0 12`. Use `--label=--draft` for an option value starting with two dashes.

Catch a [command error](../tests/compiler/cli.blast) by code. The parser reports `cli.unknown` for an unknown option, `cli.duplicate` for a repeated scalar, `cli.required` for an omitted option, `cli.missing` for a missing value and `cli.value` for a failed conversion. The program chooses what to print and when to exit.

## Running a program

Use [run](process.blast) to send text to a program and collect its two output streams.

```blast
import "std:process" { run }

const report = run("/bin/cat", input: "Ready\n", timeoutMs: 2000)

if report.success?
  print(report.stdout.trim())
else
  print(report.stderr)
end
```

Pass each argument as a separate item in a list, as in `run("/bin/echo", ["one word", "$HOME"])`. Blast uses the path as given, skips the `PATH` search and starts the program directly. Spaces, dollar signs and wildcards stay literal. Use an absolute path to choose the executable independently of the current directory. The child starts in that directory with an empty environment by default. Pass `env: ["LANG": "C"]` to set specific variables.

`ProcessResult<T>` has `stdout`, `stderr`, `exitCode`, `signal` and `usage`. Check `result.success?` for a normal exit with code zero. A nonzero exit still returns both streams. A signal leaves `exitCode` at `nil`. Use `runBytes` for binary input or output. The text form raises `BLAST_UNICODE` if either stream contains invalid UTF-8.

To measure a job, read `usage` on the result from `run` or `runBytes`. Both collect the child’s resource use as it exits, even if it returns an error code. The [kernel runner](../bench/run-kernel.blast) records the readings alongside each job.

`ProcessUsage` reports `userMicros` and `systemMicros` of CPU time. A short job can register zero. `peakBytes` is the peak resident set size in bytes. On supported macOS hosts, `instructions`, `cycles` and `energyNanojoules` come from the operating system’s process counters. The energy estimate covers the child process. Measuring a whole device requires separate instrumentation. Missing or zero hardware counters and an unavailable peak size appear as `nil`.

The call waits while exchanging data in both directions. The default `maxBytes` is 8 MiB across both output streams together. Zero permits only silent programs. The default `timeoutMs` is 30,000 and the accepted range is 1 through 2,147,483,647. The clock includes startup, transfer and waiting for exit. An operating system call during launch or cleanup can delay return.

Invalid settings raise `process.invalid`. Startup and transfer errors raise `process.start` and `process.io`. Linux requires access to `/proc/self/fd` at startup so inherited files can be closed. On `process.timeout` or `process.outputLimit` Blast stops the child's process group and waits for the direct child. Run trusted programs only. They run with your permissions and can start other processes outside that group.

## Terminal input

Keep one [keyboard](terminal.blast) between updates so a key split across reads can finish on the next call. `poll()` checks for available input immediately. Supply a nonnegative duration to wait for a key. An empty list means no complete key arrived.

```blast
import "std:terminal" { Key, interactive?, keyboard, size }

if interactive?()
  const width = size()?.columns ?? 80

  print(`Window width ${width}. Press the left arrow within two seconds.`)

  let keys = keyboard()

  const pressed = mut keys.poll(wait: 2.s)

  if pressed.contains?(Key.left)
    print("Left")
  end
end
```

`size()` reads the output terminal's columns and rows, or returns `nil` if they are unavailable. `interactive?()` checks that the foreground program has a terminal on both input and output and is outside a parallel task. A keyboard read that cannot use the terminal raises `BLAST_TERMINAL`. For a pipe, use `readChunk` from `std:io`.

Each character event holds one Unicode scalar. The other cases are `up`, `down`, `left`, `right`, `enter`, `tab`, `backspace`, `escape` and `unknown`. Arrow keys use the usual CSI and SS3 sequences. A lone Escape waits up to 35 ms for a continuation. Incomplete or unsupported sequences yield `unknown`. The [terminal driver](console.blast) restores the input settings between reads and leaves signal keys such as Ctrl-C active.

To [test a sequence](../tests/compiler/terminal.blast) without a terminal, feed bytes directly to a decoder. Call `finish()` at the end of the stream to flush a final Escape or incomplete key.

```blast
import "std:bytes" { pack }
import "std:terminal" { Key, keyDecoder }

let decoder = keyDecoder()

const first = mut decoder.feed(pack([27, 91]))
const second = mut decoder.feed(pack([68]))

print(first.empty?)
print(second === [Key.left])
```

## Simulation clocks

Use [`tickClock`](time.blast) when rendering, audio or other input arrives at a different rate from your simulation. Pass the actual elapsed duration to `advance` and run that many updates. The clock keeps any unfinished work.

```blast
import "std:time" { tickClock }

let clock = tickClock(100.hz, limit: 3)

const steps = mut clock.advance(75.ms)

print(steps)
print(clock.remaining())
print(clock.behind?)

mut clock.retime(50.hz)

const extra = mut clock.advance(0.ms)

print(extra)
print(clock.untilNext())
```

At 100 Hz each tick takes 10 ms. The first call runs up against the three-tick limit and leaves 45 ms, so the first three lines are `3`, `0.045 s` and `true`. Changing to 50 Hz keeps those 45 ms. The next call takes two 20 ms ticks and leaves 5 ms. The last two lines are `2` and `0.015 s`.

- `period()` returns the exact duration of one tick. A fractional frequency such as `60_000.hz / 1001` works without rounding to nanoseconds.
- `remaining()` returns the accumulated duration. While `behind?` is true, `untilNext()` returns zero. Use `advance(0.s)` to take another batch without adding time.
- `retime(rate)` changes how long each future tick takes. An invalid rate, negative elapsed duration or arithmetic failure leaves the previous clock state intact. Both the rate and the step limit must be positive.

See the [integer reference](../tests/compiler/ticks.blast) for changing rates and the [simulation replay](../bench/frames.blast) for timestamped input.

## Async results

Use [`attempt { expression }`](../docs/SYNTAX.md#handling-a-result-as-a-value) to capture a value or error on the current thread. It produces the same `Outcome<T>` as a settled task. The block must return a value.

`await parallel.settled(...)` loads [these enums](async.blast) automatically. Import `Outcome` or `Completion` from `"std:async"` when you want to name the type, for example in a function signature.

| Method | Behavior |
|---|---|
| `job.success?`, `job.failure?` | Check which case the job returned. |
| `job.error()` | Read the original `Error?`, including its task position, or `nil` on success. |
| `job.value()` | Return the successful value of an `Outcome<T>` or rethrow its error. |
| `job.map(transform)` | Transform a successful value. A failure keeps its error. |
| `job.andThen(next)` | Run `next` on success. It returns another `Outcome`, so the chain keeps one layer of results. |
| `job.recover(fallback)` | Return the value on success. On failure, call `fallback` with the error to produce a value of the same type. |
| `job.valueOr(fallback)` | Use the fallback on failure. A successful `nil` stays `nil`. The fallback is an ordinary argument evaluated before the call. |
| `job.check()` | On a `Completion` from a void operation, rethrow any failure. |

An `Outcome<T>` has `success(value: T)` and `failure(error: Error)` cases. A `Completion` has `success` and `failure(error: Error)`. See [how to collect every result](../docs/SYNTAX.md#collect-every-result) and [how to handle a batch](../examples/batches.blast).

## Stacks and queues

```blast
import "std:collections" { Stack, queue, stack }

let inbox = queue(["A", "B"])
let history: Stack<text> = stack()

while const job = mut inbox.dequeue()
  mut history.push(job)
end

printJSON(history.values())
```

This prints `["B","A"]`. Create an empty collection with `stack<text>()`, `queue<int>()` or a result annotation as above.

| Operation | Stack | Queue |
|---|---|---|
| Add | `mut jobs.push(job)` | `mut jobs.enqueue(job)` |
| Remove | `const last = mut jobs.pop()` | `const first = mut jobs.dequeue()` |
| Inspect | `jobs.peek()` returns the newest item | `jobs.peek()` returns the oldest item |

Both provide `.empty?`, `.contains?(item)`, `.length()`, `.values()` and `mut jobs.clear()`. The list returned by `.values()` is a snapshot in removal order. An empty collection returns `nil` from `peek`, `pop` or `dequeue`. When the element type itself is optional, a stored `nil` will also end a conditional loop. Check `.empty?` to distinguish those cases.

The [undo and redo example](../examples/history.blast) uses two stacks. A record around each saved value lets `undo()` distinguish a saved `nil` from an empty stack. Copying a history keeps its own redo path. Run `./blast test --mutate examples/history.blast` to check the behavior.

See [the implementation](collections.blast), the [tests](../tests/compiler/stacks.blast) and an [order fulfillment example](../examples/fulfillment.blast).

## Sets

A `Set<K>` stores each [integer or text key](../docs/SYNTAX.md#table-keys) once. It keeps the order in which keys were added.

```blast
import "std:collections" { set }

let pending = set(["fix", "ship", "fix"])

const added = mut pending.add("check")
const closed = set(["ship", "old"])
const remaining = pending.difference(closed)

printJSON({added, left: remaining.values()})
```

This prints `{"added":true,"left":["fix","check"]}`. Use `set<int>()` or `set<text>()` to start empty. Use `.values()` for a list snapshot that you can iterate, sort or encode. Changes to the set leave earlier snapshots intact.

| Operation | Result |
|---|---|
| `items.contains?(x)`, `items.empty?`, `items.length()` | Look up a key, check for an empty set or count distinct keys. |
| `mut items.add(x)`, `mut items.remove(x)` | Return `true` if membership changed. Adding an existing key leaves it in place. Removing it and adding it again moves it to the end. |
| `mut items.clear()` | Remove all keys. |
| `a.union(b)` | All of `a` followed by new keys from `b` in their original order. |
| `a.intersection(b)`, `a.difference(b)` | Keys of `a` present in, or absent from, `b`. Both preserve the order of `a`. |
| `a.subset?(b)`, `a.disjoint?(b)` | Check whether all or none of the keys in `a` occur in `b`. |
| `a.sameMembers?(b)` | Compare membership in any order. As with tables, `a === b` also compares insertion order. |

Combining two sets leaves both inputs intact. The [set tests](../tests/compiler/sets.blast) cover duplicate keys, snapshots and repeated updates. The [implementation](collections.blast) uses a private table. Lookups use its hash index. Removing the last key normally clears one bucket. Removing an earlier key shifts later entries and rebuilds the index.

## Bit sets

Use `bitSet(capacity)` for a known range of nonnegative integers, such as tile numbers in a level. A set with capacity 128 can hold IDs 0 through 127. It uses one 64-bit word for every 64 possible IDs, rounded up. For sparse keys spread over a large range, consider [`Set<int>`](#sets).

```blast
import "std:collections" { bitSet }

const blocked = bitSet(128, [64, 4])

let visible = bitSet(128, [0, 4, 63, 64, 126])

mut visible.add(127)

const open = visible.difference(blocked)

printJSON({tiles: open.values(), next: open.next(from: 5)})
```

This prints `{"tiles":[0,63,126,127],"next":63}`. `values()` allocates a sorted list. To walk a large set without building the list, call `next()` and then `next(id + 1)`. The starting position is inclusive. An invalid start or a search with no result returns `nil`.

| Operation | Result |
|---|---|
| `ids.length()`, `ids.capacity()`, `ids.empty?` | Count present IDs, read the exclusive upper bound or check for an empty set. |
| `ids.contains?(id)` | True if present. Out-of-range IDs are absent. |
| `mut ids.add(id)`, `mut ids.remove(id)` | True if membership changed. Adding an out-of-range ID throws. Removing an absent ID returns false. |
| `mut ids.clear()` | Empty the set and keep its capacity. |
| `a.union(b)`, `a.symmetricDifference(b)` | IDs in either set, or in exactly one. Both use the larger capacity. |
| `a.intersection(b)` | Shared IDs, using the smaller capacity. |
| `a.difference(b)`, `a.complement()` | IDs unique to `a`, or every missing ID below its capacity. Both keep the capacity of `a`. |
| `a.subset?(b)`, `a.disjoint?(b)`, `a.sameMembers?(b)` | Compare members across capacities. Equality with `===` also compares capacity. |

Combining sets leaves the inputs intact. Assignments share storage until a write needs a private copy. The [implementation](collections.blast) accepts capacities from 0 to 1,073,741,824, limiting the bit buffer to 128 MiB. A materialized list needs eight bytes per member plus its header. The [tests](../tests/compiler/bitsets.blast) cover partial words, snapshots, invalid IDs and reusing a set without allocating.

## Text

The [text tests](../tests/compiler/strings.blast) use Unicode input, blank lines, empty fields and invalid indexes.

| Expression | Result |
|---|---|
| `s.length`, `s.byteLength` | Count Unicode scalars or UTF-8 bytes. A user-perceived character can contain several scalars. |
| `s[i]`, `s.get(i)`, `s.first`, `s.last` | Index strictly or get an optional one-scalar string. |
| `s.empty?`, `s.blank?` | Check for zero length or only Unicode whitespace. |
| `s.trim()`, `s.replaceAll(old, new)` | Return new text. An empty search pattern is invalid. |
| `s.repeat(count)` | Repeat the entire string. Zero gives empty text and negative counts fail. |
| `s.lower()`, `s.upper()` | Apply Unicode 18 default casing. The result can have a different number of scalars. |
| `s.caseFold()` | Apply full default case folding to build keys for comparisons. |
| `s.normalize()` | Use canonical composition (NFC). Pass `NormalForm.nfd`, `NormalForm.nfkc` or `NormalForm.nfkd` for the other [normalization forms](https://www.unicode.org/reports/tr15/). |
| `s.lowerASCII()`, `s.upperASCII()` | Change only the letters A–Z or a–z. Other scalars are preserved. |
| `s.contains?(part)`, `s.startsWith?(part)`, `s.endsWith?(part)` | Check exact text. |
| `s.stripPrefix(prefix)`, `s.stripSuffix(suffix)` | Remove one exact prefix or suffix. Return `nil` on a miss and the original text for an empty pattern. |
| `s.indexOf(needle)`, `s.lastIndexOf(needle)` | Find the first or last match in Unicode scalar positions. A miss returns `nil`. An empty needle matches at either end. |
| `s.codePoints()` | Return Unicode scalar values as an integer list. `"A🚀".codePoints()` yields `[65, 128640]`. |
| `s.graphemes()`, `s.graphemeCount()` | Split at extended grapheme boundaries or count the groups in one pass without storing the pieces. |
| `s.chars()`, `s.lines()` | Split into scalars or lines. LF, CRLF and CR are accepted. A final line break adds no phantom line. |
| `s.split()`, `s.split(separator)` | Split on runs of whitespace or a nonempty literal separator. The latter preserves empty fields. |
| `s.splitOnce(separator)`, `s.splitLast(separator)` | Return the two fields around the first or last occurrence, or `nil` if absent. A separator must be nonempty. |
| `parts.join()`, `parts.join(separator)` | Join a list of text values with an optional separator. |

`std:text` also exports `byteLength`, `byteAt`, `sliceBytes`, `findText`, `codePoint`, `codePoints`, `scalarAtByte`, `countScalars`, `startsWith`, `endsWith`, `contains`, `blank`, `trim`, `split`, `join`, `replaceAll`, `textLength`, `charAt`, `lastChar`, `chars`, `words` and `lines`. Byte slices exclude the end and must begin and end at UTF-8 boundaries. `findText` returns a byte position or −1. `scalarAtByte(s, i)` reads the integer code point at a UTF-8 byte boundary. `countScalars(s, first, stop)` counts scalars between two byte boundaries without creating a substring. `codePoint(n)` converts it back into text.

The [Unicode functions](unicode.blast) follow the [default case algorithms](https://www.unicode.org/versions/Unicode18.0.0/core-spec/chapter-3/#G33992). They use no locale-specific rules. Folding preserves distinctions such as a precomposed `é` and an `e` followed by a combining acute accent. See [examples and edge cases](../tests/compiler/unicode.blast) and the [Unicode data notice](../docs/REUSE.md#unicode-data).

The `repeat`, `lowerASCII`, `upperASCII`, `splitOnce`, `splitLast`, `stripPrefix` and `stripSuffix` methods are also available as functions in `std:text`. The [text examples](../docs/SYNTAX.md#text-and-numbers) show how to bind fields and handle a missing prefix.

## Regular expressions

```blast
import "std:regex" { regex }

const price = regex("(?<item>[a-z]+)=(?<amount>[0-9.]+)")
const receipt = "🍐 pear=1.25 apple=3"
const first = price.match(receipt)

print(first?.capture("amount") ?? "missing")
printJSON(price.findAll(receipt).map { |m| m.value })
```

This prints `1.25` and `["pear=1.25","apple=3"]`. Compile a pattern once and reuse it across inputs. `matches?(input)` tests for a match anywhere. `match(input)` returns the first `Match?`. `fullMatch(input)` requires the entire input. Each match includes its `value`, zero-based `start` and exclusive `stop` in Unicode scalars, `captures` in opening order, and a `named` table. A missing group is `nil`. An empty capture is `""`.

`findAll` returns non-overlapping matches. `replaceAll(input, replacement)` inserts the replacement literally. Empty matches advance one scalar and can occur once at the end. `escapeRegex(text)` quotes an input for use as literal pattern text. For literal searches, `text.contains?` and `text.replaceAll` avoid compiling a pattern.

- Alternatives use `|` in source order. Group with `(...)`, `(?:...)` or `(?<name>...)`.
- Use `.` for one scalar except LF, `[a-z]` for a range, and `[^a-z]` to invert a set. `^` and `$` refer to the absolute beginning and end of input.
- `\d`, `\w` and `\s` use ASCII digits, word characters and whitespace. Uppercase forms invert the class. `\b` and `\B` test word boundaries and their inverse. In a Blast string, write `"\\d+"` for a run of digits.
- `?`, `*`, `+`, `{n}`, `{n,}` and `{n,m}` prefer longer matches. Add `?` for a lazy repeat. Backreferences and lookaround are unsupported.

The [compiler](regex/compile.blast) rejects malformed patterns, more than 8,192 pattern bytes, 4,096 instructions, 32 captures or nesting levels, and repeat counts above 256. The [matcher](regex.blast) can skip to a required literal prefix or a small ASCII character set. It visits each instruction at most once per position in a single search. It follows the priority rules described in [Regular Expression Matching](https://swtch.com/~rsc/regexp/regexp2.html). Collecting all matches can revisit input. An operation has 8,388,608 work units shared across searches. Each visited instruction costs one unit and a character set costs one more per stored interval endpoint. Collection and replacement allow up to 65,536 matches. Returned text and captures have a combined limit of 128 MiB. Exceeding a limit raises a catchable error. See the [pattern tests](../tests/compiler/regex.blast).

## Numbers

```blast
import "std:math" { hypot, parseFloat, quotient }

const distance = hypot(3f, 4f)
const samples = quotient(17, 4)
const weight = parseFloat("0.125") ?? 0f

printJSON({distance, samples, weight})
```

- All numbers and quantities answer `zero?`, `negative?` and `positive?`. The [integer predicates](../docs/SYNTAX.md#numeric-predicates) also include `even?`, `odd?` and `powerOfTwo?`. They need no import.
- `near?(actual, expected, within: 0.01f)` accepts two floats at most `0.01f` apart. The [comparison](tolerance.blast) handles opposite signs even when subtraction would overflow. A tolerance must be nonnegative. See [float assertions](../docs/TESTING.md#compare-floats).
- Integers are signed 64-bit values. Use `quotient` with two integers, two exact decimals or two quantities of the same type. It gives the whole count rounded toward zero. The remainder operator `%` keeps the dividend's type and sign. A zero divisor is an error.
- Duration units include `ns`, `us`, `ms`, `s`, `min` and `h`. At 48 kHz, `quotient(1.ms, 1 / 48.khz)` is 48. Exact quantities can hold a fractional period, including one that has no finite decimal expansion. See the [quantity tests](../tests/compiler/quantities.blast).
- `abs`, `min`, `max` and `clamp` preserve the input type. Use one numeric type per call, including compatible units such as `clamp(850.ms, 0.ms, 1.s)`. Both bounds are inclusive. Reversed bounds and an unrepresentable absolute value are errors. Lists, ordered tables and ranges also support [minimum and maximum queries](../tests/compiler/ordering.blast).
- Exact decimals use a reduced signed numerator and positive denominator that fit in 64 bits. The denominator must divide 10¹⁸. The literal `0.1` is exact. For a rounded quotient use `decimal.divide(a, b, places: 2, rounding: "halfEven")`. Other modes are `halfAwayFromZero`, `towardZero`, `floor` and `ceil`.
- `decimal(text)` reads an exact amount or raises `BLAST_INPUT`. `decimal.parse(text)` returns `nil` on invalid input or a value outside those limits. Both use the [same reader](decimal_input.blast) as JSON decimal conversion. Pass `decimal.parse` to `map` to keep a missing value in its original position.
- A `float` is a finite binary64 value. A literal like `1.25f` opts into approximate arithmetic. No infinities or NaNs enter the type. A negative zero becomes zero. Arithmetic may round a tiny result to zero. Literal and text conversion reject nonzero inputs too small to represent.
- `float(text)` raises `BLAST_FLOAT` for invalid input. `float.parse(text)` returns `nil` and needs no import. The `parseFloat` function from `std:math` uses the same reader. Use decimal digits with an optional sign, fraction and exponent. Text conversion rejects spaces, hex and numeric separators.
- `ldexp(value, exponent)` multiplies a float by an integer power of two. It rounds once, including [subnormal results](../tests/compiler/floats.blast), and reports `BLAST_OVERFLOW` outside the finite range. `ilogb(value)` returns the exponent of the leading binary digit of the absolute value. For example, `ilogb(-6f)` is `2` and `ldexp(-6f, -2)` is `-1.5f`. Zero has no leading digit, so `ilogb(0f)` raises `BLAST_DOMAIN`.
- `sqrt`, `pow`, `hypot`, `sin`, `cos`, `tan`, `atan2`, `exp`, `log`, `log2` and `log10` take floats. Angles use radians. `floor`, `ceil`, `trunc` and `round` return integral floats. `round` resolves ties away from zero. Use `int` to convert a whole float in range.

Check the [float boundary cases](../tests/compiler/floats.blast) and the [fitted line](../examples/fit.blast).

### Complex numbers

Use a pair of floats for a point in the complex plane. The second coordinate defaults to zero.

```blast
import "std:complex" { complex, polar }

const a = complex(3f, 4f)
const b = complex(1f, -2f)

print(a.magnitude())
print(a / b === complex(-1f, 2f))
print(2f * b === complex(2f, -4f))
print(polar(5f, 0f).real)
```

This prints `5`, `true`, `true` and `5`. Use `value.real` and `value.imaginary` to read the coordinates. The same two fields appear in JSON. `value.zero?` requires both coordinates to be zero. `value.conjugate()` flips the sign of the imaginary part.

- Use `+`, `-`, `*` and `/` with another `Complex` or a `float` on either side. Each result is a new `Complex`. For equality, compare two complex values. Write `z === complex(2f)` to compare with a point on the real axis.
- `polar(radius, angle)` takes radians. A negative radius raises `complex.radius`. `value.phase()` gives the angle in radians and raises `BLAST_DOMAIN` at the origin.
- Multiplication and division scale the products separately to keep small components and avoid intermediate overflow. Float rounding still applies. A zero divisor raises `complex.zero`. An unrepresentable large result raises `BLAST_OVERFLOW`.

See the [arithmetic and rounding tests](../tests/compiler/complex.blast).

### Sampled signals

For evenly spaced readings, pass a sample rate with frequency units. The following example finds the strongest change in a signal with a constant offset of 8.

```blast
import "std:signal" { spectrum }

const result = spectrum([8f, 11f, 8f, 5f], rate: 800.hz)
const peak = result.peak() ?? throw "No variation"

print(peak.frequency)
print(peak.amplitude)
printJSON(result.amplitudes())
```

This prints `200 Hz`, `3` and `[8,3,0]`. With `n` samples, `result.frequency(k)` is `k` times the sample rate divided by `n`. A positive rate can be fractional. Use a bin from zero through `n / 2` rounded down.

- `amplitudes()` returns the one-sided amplitude spectrum. The first bin gives the magnitude of the mean. Interior bins combine the contributions from both signs of the frequency. The last bin for an even length represents half the sample rate and counts once.
- `peak()` skips the mean, chooses the lowest bin on an exact tie and returns `nil` when no other bin has a positive amplitude. A component between bins can spread into neighboring bins. No window, resampling or padding is applied.
- `fft(values)` transforms a list of [complex numbers](#complex-numbers) with a negative angle and no scaling. `ifft(bins)` uses a positive angle and divides by the number of samples. Both functions return a new list in natural order, starting at bin zero. Float rounding and overflow rules apply.

For repeated measurements, `fourier(size)` builds one reusable table of roots. The plan provides `fft`, `ifft` and `spectrum` with the same arguments as the functions. Concurrent calls have separate work arrays. The radix-2 algorithm uses O(n log n) operations and O(n) storage.

A real spectrum packs neighboring samples into the two coordinates of one half-length transform. It needs two work arrays with one float per sample between them. Run `./blast bench signal --json | ./blast tests/oracles/signal.blast` to check timings and storage for a 4,096-sample frame with and without a reusable plan.

Use a power of two from 1 to 16,777,216 samples (`signal.size`). The input must match the plan (`signal.length`). A nonpositive rate raises `signal.rate` and a bin outside the result raises `signal.bin`.

The [vibration example](../examples/vibration.blast) reads CSV or TSV in frames and emits one JSON line per complete frame. It reports a short final frame as an error. See the [signal tests](../tests/compiler/signal.blast) for mixed frequencies and shared plans.

```sh
printf 'value\n8\n11\n8\n5\n' > readings.csv
./blast examples/vibration.blast --rate 800 --size 4 readings.csv
```

### Large integers

How many ways can you arrange 21 different items? The answer is larger than a signed 64-bit integer. Start the count with `bigInt(1)` to keep every digit.

```blast
import "std:bigint" { bigInt, parseBigInt }

let ways = bigInt(1)

for n of 2..21
  ways *= n
end

print(ways)
print(ways.toInt() === nil)
print(ways === parseBigInt("51090942171709440000"))
```

This prints `51090942171709440000` followed by `true` twice. `int` arithmetic keeps its checked 64-bit limits. Convert operands before an operation that may exceed them.

- `parseBigInt(input)` reads the same optional minus and ASCII digits as `int.parse`. It returns `nil` for invalid input. Leading zeros and a minus on zero disappear. Use `toText()` for a canonical decimal string. [JSON](../docs/FILES.md#exact-json-counts) preserves a `BigInt` as a whole number. `toInt()` returns `nil` outside the signed range.
- `n.toFloat()` returns `nil` unless a finite binary64 value represents the entire integer exactly. `float(n)` raises `BLAST_INEXACT` in that case. For example, `9223372036854775808` converts exactly. Its successor would round to the same value and is rejected.
- Use `+`, `-`, `*`, `%` and comparisons with another `BigInt` or an `int`. Either side can be the big integer. Mixed arithmetic yields a `BigInt`, so `ways *= n` keeps every digit. Both operands run in source order. A calculation on two ordinary integers still has to fit before it can be combined with a big integer.
- `a.add(b)`, `a.subtract(b)`, `a.multiply(b)` and `a.remainder(b)` take two big integers and return a new value. `a.compare(b)` returns `-1`, `0` or `1`. Equality compares values even if the original spellings differ. `print`, `text` and interpolation display the full decimal value.
- Use `negated()` and `abs()` to change the sign. The predicates `zero?`, `negative?`, `positive?`, `even?` and `odd?` have the same meaning as for `int`.

Use `unsigned(word)` to read a 64-bit pattern as a nonnegative `BigInt`. The inverse, `n.toWord()`, gives you the same bits in an `int`. It returns `nil` for a negative number or a value above `18446744073709551615`.

```blast
import "std:bigint" { unsigned }
import "std:bytes" { pack }

const raw = pack([255, 255, 255, 255, 255, 255, 255, 255])
const counter = unsigned(raw.i64BE(0))

print(counter.toText())
printJSON(counter.toWord())
printJSON((counter + 1).toWord())
```

This prints `18446744073709551615`, `-1` and `null`. The counter can increase as a `BigInt`, but the next value needs 65 bits.

Use `sum`, `min`, `max` and `sort` on collections of large integers. The sum of an empty list is `bigInt(0)`. Its minimum and maximum are `nil`.

```blast
import "std:bigint" { bigInt }

const inventory = [bigInt(9223372036854775807), bigInt(1)]

print(inventory.sum)
printJSON(inventory.sort)
```

This prints `9223372036854775808` and `[1,9223372036854775807]`. Use a `BigInt` score in `sortBy`, `minBy` and `maxBy` to keep ties in input order. A `BigInt` satisfies [`Ordered`](../docs/SYNTAX.md#ordered-values) and [`Number`](../docs/SYNTAX.md#generic-arithmetic). Use `BigInt` for every argument of the `std:math` functions `min`, `max`, `clamp` and `abs` when working with large integers.

`divide` computes both parts of a whole-number division. The quotient rounds toward zero. A nonzero remainder has the sign of the dividend. A zero divisor raises `bigint.zero`.

```blast
import "std:bigint" { bigInt, parseBigInt }

const items = parseBigInt("100000000000000000003") ?? throw "Missing count"
const { quotient, remainder } = items.divide(bigInt(10))

printJSON({boxes: quotient.toText(), loose: remainder.toInt()})
```

This prints `{"boxes":"10000000000000000000","loose":3}`. A string keeps all the digits for readers with a smaller integer range.

Storage grows with the digit count. Multiplication takes work proportional to the product of the two group counts, with nine digits per group. Limit the length of incoming data before starting a large calculation. See the [arithmetic tests](../tests/compiler/bigint.blast).

### Selections and arrangements

How many ways can you split 100 distinct samples into 80 for training, 10 for validation and 10 for evaluation? Choose the training group first, then choose the validation group from the remaining samples. The last ten form the evaluation group.

```blast
import "std:combinatorics" { choose }

const ways = choose(100, 80) * choose(20, 10)

print(ways)
```

This prints `99026143582326261786805320`. Try the [command-line example](../examples/splits.blast) on a smaller dataset.

```sh
./blast examples/splits.blast --samples 6 --train 2 --validate 2
```

It prints `{"train":2,"validate":2,"heldOut":2,"ways":90}`.

- `choose(n, k)` counts unordered selections of `k` distinct items out of `n`. It takes the smaller of `k` and `n - k` steps.
- `permutations(n, k)` counts ordered selections without replacement. `factorial(n)` counts arrangements of all `n` items.

All three take `int` sizes and return a [`BigInt`](#large-integers). There is one empty selection. Selecting more items than exist gives zero. A negative size raises `combinatorics.negative`. For user input, bound the sizes before starting a large calculation as the example does.

## Reproducible sampling

Give each experiment a seed. Copy the generator to replay from the current position. Each `mut` call advances only its receiver.

```blast
import "std:random" { random }

let rng = random(seed: 42)
let replay = rng

print(mut rng.int(1..6))
print(mut replay.int(1..<7))
```

Both lines print `3`. The [generator](random.blast) uses [xoshiro256++ 1.0 with SplitMix64 seeding](../docs/REUSE.md#reproducible-random-streams). Its output is predictable. Never use it for passwords, secret keys or tokens.

| Operation | Result |
|---|---|
| `mut rng.next()` | One signed 64-bit integer. |
| `mut rng.float()` | A float in `[0, 1)` using the high 53 bits of one word. |
| `mut rng.int(range)` | A draw from a closed or half-open integer range. Out-of-range bit patterns are discarded. An empty range raises `random.range`. A singleton consumes no word. |
| `mut rng.pick(items)` | An item chosen by position, or `nil` for an empty list. |
| `mut rng.shuffled(items)` | A shuffled copy of the list. |
| `mut rng.sample(items, count: n)` | The first `n` positions of the same shuffle, using storage proportional to `n`. Equal items at different positions can both appear. Negative or excessive counts raise `random.count`. |
| `mut rng.jump()` | Advance by 2¹²⁸ words. |

For parallel work, create `randomStreams(seed: 42, count: jobs.length)` once. The first stream starts at the seed. Adjacent streams start 2¹²⁸ steps apart. Assign them by job index so scheduling cannot change the results. A negative count raises `random.count`.

The [stock example](../examples/restock.blast) simulates 1,000 weeks by drawing seven days independently from past sales. Run `./blast examples/restock.blast` for the sample or pass a JSON file containing a list of daily counts and a stock level. The sample runs short in 204 weeks with 48 units. Its nearest-rank 95th percentile is 53 units. Resampling assumes the recorded days reflect future demand and ignores seasonality.

## Word operations

Every `int` has 64 bits. Bit operations use all of them, including the sign bit. The result is still a signed integer. To extract a field from a buffer, use [`bitsBE` or `bitsLE`](../docs/FILES.md#read-packed-fields) with a bit offset and width.

```blast
import "std:bits" { bitAnd, countOnes, trailingZeros, rotateLeft }

const active = 0b10110000
const visible = bitAnd(active, 0b00111111)

print(countOnes(visible))
print(trailingZeros(visible))
print(rotateLeft(1, bits: 64))
```

This prints `2`, `4` and `1`. The first active visible bit is at position four, counting from zero at the right.

| Operation | Behavior |
|---|---|
| `bitAnd`, `bitOr`, `bitXor`, `bitNot` | Combine two words or flip every bit in one word. |
| `wrappingAdd`, `wrappingSubtract`, `wrappingMultiply` | Keep the low 64 bits of the result. For example, `wrappingAdd(9223372036854775807, 1)` returns `-9223372036854775808`. |
| `shiftLeft`, `shiftRight` | Shift by 0 through 63 bits, filling with zeros. Other counts raise `BLAST_RANGE`. |
| `rotateLeft`, `rotateRight` | Wrap bits around the word. Every 64 steps is a full turn. A negative count reverses the direction. |
| `countOnes` | Count set bits. `countOnes(-1)` is 64. |
| `leadingZeros`, `trailingZeros` | Count zeros before the highest or after the lowest set bit. Both return 64 for zero. |
| `reverseBits`, `swapBytes` | Reverse all 64 individual bits or reverse the order of eight bytes. |
| `floatBits`, `floatFromBits` | Read a binary64 representation or convert a finite representation to `float`. Both signs of zero become zero. |

Use wrapping arithmetic for counters and algorithms that require a specific word size. Only the named operation wraps. In `wrappingAdd(n * 2, offset)` the multiplication can still raise [`BLAST_OVERFLOW`](../tests/compiler/folding.blast).

The [word tests](../tests/compiler/words.blast) use powers of two to check each destination bit. The [portable implementations](words.blast) run in Blast.

## Implementation

The [compiler catalog](../compiler/src/project/builtins.blast) maps public names to parameter types, results and runtime symbols. [Core](core.blast) loads the [text](text.blast), [binary](binary.blast) and [range](range.blast) operations. The driver selects [JSON](json.blast), [structured text](structured.blast) or [documents](files.blast) when the program needs them.

Blast handles [startup](start.blast), [value storage](heap.blast), [ownership](owners.blast) and [numeric operations](math.blast). [File reads](input.blast) and [snapshots](snapshots.blast) use [descriptor operations](descriptors.blast). [Paths](paths.blast), [metadata](metadata.blast) and [file updates](publication.blast) use the same operating system calls in scripts and compiled programs. The [compression library](compression.blast) pairs a [DEFLATE encoder](formats/deflate.blast) with the [decoder](formats/inflate.blast) used by [documents](files.blast). The [worker pool](workers.blast) runs [groups](groups.blast) on operating system threads. The [compiler](../compiler/src/lower/hosted.blast) emits `main` for hosted programs. The [driver](../bootstrap/driver.sh) links the program with the compiled [runtime](core.blast).

```sh
/bin/sh tests/check-core.sh
/bin/sh tests/check-language.sh
/bin/sh tests/check-files.sh
/bin/sh tests/check-documents.sh
```

For local modules and dependencies, see [projects and workspaces](../docs/WORKSPACES.md).
