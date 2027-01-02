# Working with data and documents

[Runnable reader](../examples/read.blast) · [Standard library](../library/README.md) · [Format tests](../tests/compiler/documents.blast)

Start with a file from this checkout.

```blast
import "std:files" { readData }

const manifest = readData("compiler/dependencies.toml")
const name = manifest.package.name.text()
const entry = manifest.package.entry.text()

printJSON({name, entry})
```

The output is `{"name":"blastc","entry":"src/main.blast"}`. Try a different input with `./blast examples/read.blast path`. This command prints the extracted data, so choose a file whose contents you want on stdout.

`readData(path)` selects a reader by the case-insensitive file extension. Without a result annotation it returns a `JSON` value. Use a specific reader when you know the type or the path has no extension. Text formats use UTF-8. The structured readers remove a leading byte order mark. Use `readText` for the original UTF-8 text or `readBytes` for the exact bytes.

| Extensions | Function in `std:files` | Result |
|---|---|---|
| `.json` | `readJSON` | A validated JSON value. Duplicate keys are rejected. |
| `.jsonl`, `.ndjson` | `readJSONLines` | A `JSON[]` with one value per line. A blank line is an error. `readData` and untyped `readRecords` wrap the list as a JSON array. |
| `.yaml`, `.yml` | `readYAML` | One document with mappings, sequences and typed scalars. |
| `.toml` | `readTOML` | Tables, nested keys, arrays and arrays of tables. Dates and times are text. |
| `.xml` | `readXML` | An element with `name`, `attributes` and ordered `children`. Children can be strings or elements. |
| `.csv`, `.tsv` | `readCSV`, `readTSV` | Rows of text cells, including the first row. `readRecords` uses the first row as field names. |
| `.txt`, `.md`, `.log` | `readDocument` | UTF-8 text. |
| `.pdf` | `readPDF` | Extracted page text in page order. |
| `.doc`, `.docx` | `readDOC`, `readDOCX` | Text from the main document. |
| `.xls`, `.xlsx` | `readXLS`, `readXLSX` | An object keyed by worksheet name. Each sheet contains rows of cells. |

`readDocument` also accepts PDF, DOC and DOCX files and returns `text` directly. With `readData` the same text is a JSON string. Extract it with `.text()`. An unknown extension raises a catchable error.

## Work with paths

A [Path](../library/path.blast) keeps a file name and its directory together. Run this from the checkout to find the compiler entry point.

```blast
import "std:path" { path }

const folder = path("compiler")

for file of folder.files("toml")
  const manifest = file.readData()
  const source = file.parent().join(manifest.package.entry.text())

  printJSON({name: manifest.package.name.text(), entry: source.text(), exists: source.file?})
end
```

This prints `{"name":"blastc","entry":"compiler/src/main.blast","exists":true}`. Use `file.readData<Report>()` to check a [typed value](#read-a-typed-value) or `file.readJSON<Report>()` to use JSON regardless of the name. The other readers are `readText()`, `readBytes()` and `readDocument()`.

- `path("data/day.csv")` works before the file exists. `text()` returns its spelling. `name()` returns `"day.csv"`, `stem()` returns `"day"` and `extension()` returns `"csv"`. A missing extension is `nil`. Leading dots belong to the name.
- `withExtension("json")` returns a new path. `withExtension(nil)` drops the last extension. Both leave the file untouched.
- `parent()` and `join("logs/day.txt")` operate on names. `join` accepts a relative path and keeps `..` as written. `canonical()` asks the filesystem to resolve an existing path, including links. A joined path can lead outside its starting folder.
- Use `absolute?`, `exists?`, `file?`, `directory?` and `link?` for individual questions. A broken link is an entry and counts as existing. The filesystem checks examine the last component as supplied. A trailing slash asks the OS to resolve a directory.
- `entries()` lists immediate children by name, including hidden entries. `files()` keeps regular files and skips links. `files("csv")` matches the last extension exactly, including case. A directory may change between listing and reading. Handle read errors at the point of use.

See the [name tests](../tests/compiler/paths.blast) and [directory tests](../tests/compiler/documents.blast) for examples.

## Write a new file

Give `writeData` a path and a value. The extension chooses the format, just as it does for `readData`. Try this in an empty directory.

```blast
import "std:files" { readRecords, writeData }

type Item
  id: text
  label: text
end

const items = [Item(id: "0042", label: "Tea, green"), Item(id: "0075", label: "Rice")]

writeData("items.csv", items)
writeData("stock.json", {items, count: items.length})

const copy: Item[] = readRecords("items.csv")

print(copy[0].label)
```

This prints `Tea, green`. Blast quotes the comma and keeps both leading zeroes in `0042`.

| Extension | Input | Output |
|---|---|---|
| `.json` | A value satisfying `JSONData` | One compact JSON value followed by a newline |
| `.jsonl`, `.ndjson` | A list | One complete JSON value per line |
| `.yaml`, `.yml` | A value satisfying `JSONData` | One YAML document with quoted strings |
| `.toml` | A record, text-keyed table or JSON object | Top-level assignments with nested inline tables and arrays |
| `.xml` | One element with a name, optional attributes and optional children | An XML document with escaped text and ordered children |
| `.csv`, `.tsv` | A list of records | A header in the first record’s field order, then the same fields from each record |
| `.csv`, `.tsv` | A list of equal-width rows | Cells in order, with no automatic header |
| `.txt`, `.md`, `.log` | Text | Exact UTF-8 contents, including any final newline |

Use `writeJSON(path, value)` or `writeJSONLines(path, rows)` to choose the format directly, even for a path without an extension. An empty list gives an empty CSV, TSV or JSON Lines file. For binary output, use `writeBytes` from `std:io`.

For CSV and TSV, each row needs at least one cell. Record fields must have nonempty names and every row must supply the same fields. Cells can hold text, numbers and Booleans. A dynamic read preserves each cell as text. A spreadsheet may interpret text such as `=1+2` as a formula when opening these files.

The [writers](../library/writers.blast) build the output in memory and publish it to a new path in an existing directory. An invalid row or an existing destination raises a catchable error. If writers compete for one name, only one can create it. See the [round-trip and concurrency tests](../tests/compiler/writers.blast).

### Write a stream

Use `writeRecords` from `std:streams` when the rows arrive one at a time. This converter reads [typed CSV or TSV](#stream-csv-and-tsv) or [JSON Lines](#read-a-stream) and writes a new file. Save it as `convert.blast`.

```blast
import "std:streams" { records, writeRecords }

type Item
  sku: text
  count: int
end

const rows = records<Item>(args[0])
const written = writeRecords(args[1], rows.next)

print(written)
```

```sh
work="$(mktemp -d)"
printf 'count,sku\n3,007\n2,008\n' > "$work/items.csv"
./blast convert.blast "$work/items.csv" "$work/stock.jsonl"
cat "$work/stock.jsonl"
./blast convert.blast "$work/stock.jsonl" "$work/stock.tsv"
cat "$work/stock.tsv"
```

Each run prints `2`. The first JSON line is `{"sku":"007","count":3}`. The TSV starts with `sku` and `count` separated by a tab. Both `records` and `writeRecords` recognize `.csv`, `.tsv`, `.jsonl` and `.ndjson` in any letter case. CSV and TSV follow the same column rules as `writeData` across the entire stream.

For JSON Lines, `records<Item>(path)` reads the first line as data. Its row limit applies to each line. A decoding error consumes that line and reports its number, so you can catch the error and keep reading. Use `records<JSON>` if a row can be `null`. Use `jsonLines<Item>` to choose the format explicitly for a path without a recognized extension.

The callback returns one row or `nil` at the end. To write a JSON null, return `JSON(null)`. An empty input produces an empty file. A batch ends after 256 rows or when a complete row brings it to 64 KiB, whichever comes first. Use `batchSize: 32` to change the row count. A single large row still has to fit in memory.

For arbitrary bytes, `writeChunks(path) { input.chunk(65_536) }` writes each block as it arrives and returns the total byte count. Only `nil` ends the stream. See [saving a reply](APPS.md#stream-a-reply).

Both functions write a temporary file in the destination directory. The final name appears only after a successful read, write, sync and close. A failed callback leaves that name untouched and keeps its original error. An existing destination raises `stream.exists`, including when another writer finishes first. On failure, records already read from the source stay consumed. Close a source you no longer need.

### Format a table in memory

Use `toCSV` or `toTSV` from `std:files` to get a string. A nonempty list of records starts with one header in field order. A list of cell lists starts with the first row you supply.

```blast
import "std:files" { toCSV, toTSV }

type Sale
  item: text
  units: int
end

const sales = [Sale(item: "Tea, mint", units: 4)]
const csv = toCSV(sales)
const tsv = toTSV(sales)

printJSON({csv, tsv})
```

The comma in `Tea, mint` needs quotes in CSV and can stay unquoted in TSV. Both strings end with one LF per row. For a large response, [stream the table](APPS.md#export-a-table) a batch at a time.

### Dates and empty cells

Pass a list of typed records directly to `writeData` to keep the field types available. For CSV and TSV, a [Date](CALENDAR.md) field becomes `YYYY-MM-DD`. A `DateTime` field uses `YYYY-MM-DDTHH:MM:SS`. A whole `DateTime` row keeps its four columns named `date`, `hour`, `minute` and `second`.

Typed JSON reads accept either calendar objects or strings in those same two formats. For example, a field declared as `paidOn: Date?` accepts `"2024-02-29"`, `{"year":2024,"month":2,"day":29}` or `null`. A `DateTime` describes local wall time to the second. Fractions, UTC suffixes and offsets are errors. Use the [calendar guide](CALENDAR.md) to resolve a local reading in a time zone. JSON output keeps the object representation in every case.

Typed JSON reads check the Gregorian calendar. For example, `{"year":2025,"month":2,"day":29}` in `paidOn` fails at `$.paidOn`. A `DateTime` also checks the clock from `00:00:00` through `23:59:59`. [Partial updates](#apply-a-partial-update) to a date or time check the resulting value, so changing the year of a leap day can fail.

```blast
import "std:calendar" { Date, date }
import "std:files" { readRecords, writeData }

type Payment
  id: text
  amount: decimal
  paidOn: Date?
end

const payments: Payment[] = [
  {id: "007", amount: 12.50, paidOn: date(2024, 2, 29)},
  {id: "008", amount: 0.00}
]

writeData("payments.csv", payments)

const copy: Payment[] = readRecords("payments.csv")

print(copy[0].paidOn?.iso() ?? "pending")
print(copy[1].paidOn?.iso() ?? "pending")
```

This prints `2024-02-29` and then `pending`. The file ends with `008,0,` followed by a newline. The zero is a value. The last cell is empty.

An empty cell means `nil` for optional dates, local times, integers, big integers, decimals, floats and Booleans. Both `readRecords` and the [stream reader](#stream-csv-and-tsv) apply this rule. A missing column can select a field default. A blank cell in a text column always means `""`, so choose a representation for missing text before writing it. Dynamic JSON nulls and nested objects also need an explicit representation.

### YAML output

Use `toYAML` for text, `writeYAML` for a path without an extension and `writeData` to pick the format from the path.

```blast
import "std:files" { readYAML, toYAML, writeData }

writeData("menu.yml", {items: [{name: "Tea", code: "0012"}]})

const menu = readYAML("menu.yml")

print(toYAML(menu).trim())
```

```yaml
items:
  - name: "Tea"
    code: "0012"
```

Each string value is quoted, so `"0012"` and `"true"` stay text. The writer preserves field order, indents by two spaces and ends the document with a newline. It allows up to 96 levels of nesting and 1,024 Unicode characters per key including any quotes and escapes. Reading then writing a document preserves its data. Comments and original formatting are lost.

### TOML output

Use `writeData("app.toml", settings)` to create a configuration file or `writeTOML(path, settings)` to choose TOML explicitly. To inspect the contents first, use `toTOML`.

```blast
import "std:files" { toTOML }

const settings: JSON = {
  package: {name: "reader", enabled: true},
  files: ["one.txt", "two.txt"]
}

print(toTOML(settings).trim())
```

```toml
package = { name = "reader", enabled = true }
files = ["one.txt", "two.txt"]
```

The writer treats a dot in a key as part of the name and quotes it. Date and time strings stay text. Use signed 64-bit integers and finite floating-point numbers. The writer checks numeric ranges and keeps the original JSON digits. The [TOML format](https://toml.io/en/v1.0.0) has no `null`. A missing optional value raises an error with its path, such as `rows[1].price`. Choose a value or leave out the field before encoding.

### XML output

Use the same element shape that `readXML` returns. Pass the element to `toXML` for text or to `writeXML` or `writeData` for a new file.

```blast
import "std:files" { toXML }

const message: JSON = {
  name: "p",
  attributes: {id: "a & b"},
  children: ["Hello ", {name: "em", children: ["<Blast>"]}, "!"]
}

print(toXML(message).trim())
```

```xml
<p id="a &amp; b">Hello <em>&lt;Blast&gt;</em>!</p>
```

Use text for attribute values. Children are strings or elements. The writer preserves their order without adding indentation. Adjacent strings read back as one text node. Empty text does not create a node.

Declare prefixes in the attributes of the element or an ancestor. The writer checks [XML names and characters](https://www.w3.org/TR/xml/), rejects duplicate attributes in the same [namespace](https://www.w3.org/TR/xml-names/) and allows at most 96 nested elements. Comments, processing instructions and the original choice of entity references are outside this data model.

## Read a typed value

To read a file only when needed, use `const catalog = lazy { readJSON<Catalog>(path) }`. The first `catalog.value` reads the file. Copies share that result or the original error. See the [catalog walkthrough](SYNTAX.md#lazy-values).

Give the result a type to check the document while reading it. The same rule applies to `parseJSON` and the structured file readers.

```blast
import "std:json" { parseJSON }

type Task
  title: text
  done: bool = false
  note: text?
end

type Agenda
  tasks: Task[]
end

const raw = `{"tasks":[{"title":"Write tests"},{"title":"Ship","done":true}]}`
const agenda: Agenda = parseJSON(raw)

printJSON(agenda.tasks.select { |task| !task.done })
```

This prints `[{"title":"Write tests","done":false,"note":null}]`. The explicit spelling is `parseJSON<Agenda>(raw)`. An omitted field gets its declared default, or `nil` if optional. A supplied `null` needs an optional field or a dynamic `JSON` field. A missing required field, extra field or mismatched value fails the read. For example, a number in the second title gives `Expected text at $.tasks[1].title.` Catch this error with [try and catch](SYNTAX.md#async-calls-and-errors).

The supported types are `text`, `bool`, `int`, `BigInt`, `decimal`, `float`, `JSON`, optional values, lists, tables, records with public fields and enums. A plain case is a string. A case with data uses a single key with its field object as the value. Integer table keys must use canonical decimal spelling. In a generic reader or store, declare `T: JSONData` to require a type with both an encoder and a decoder.

Use `readJSON<Agenda>(path)`, `readJSONLines<Task[]>(path)` or `readRecords<Task[]>(path)` with fields that match the input. JSON Lines always returns a list. For CSV and TSV, a [record field](#stream-csv-and-tsv) selects the conversion for that column. Dynamic subtrees can stay `JSON` inside a typed record. See the [decoding tests](../tests/compiler/decoding.blast) and [file fixtures](../tests/compiler/documents.blast).

### Apply a partial update

Use `changes.applyTo(current)` to create an updated record. Each omitted field keeps its current value, even when the field has a different default. A supplied `null` clears an optional field. Zero, `false`, empty text and empty lists replace their previous values.

```blast
import "std:json" { parseJSON }

type Preferences
  theme: text = "light"
  nickname: text?
  alerts: bool = true
  volume: int = 5
end

const current = Preferences(theme: "dark", nickname: "Nova", volume: 9)
const changes = parseJSON(`{"nickname":null,"alerts":false,"volume":0}`)
const updated = changes.applyTo(current)

printJSON(updated)
```

This prints `{"theme":"dark","nickname":null,"alerts":false,"volume":0}`. The original still has the nickname `Nova`. Decoding the same JSON with `changes.decode<Preferences>()` starts a new record with the default light theme.

The current value must be a record with public fields that support JSON. For a form or API, give it a type containing just the fields the caller may change. Blast rejects unknown fields and invalid values before returning a new record. A supplied nested object replaces that field as a whole, so include its required fields. A field of type `JSON` keeps an explicit `null` as a JSON value.

Use [`T: JSONRecord`](SYNTAX.md#generic-record-updates) in a generic helper or [accept a partial update](APPS.md#accept-a-partial-update) in an HTTP handler. See the [update tests](../tests/compiler/decoding.blast) for partial inputs, collection edits, nested errors and [optional lookup](#decode-part-of-a-document).

### Exact JSON counts

Use [`BigInt`](../library/README.md#large-integers) when a whole number might exceed the signed 64-bit limit. A typed read accepts a JSON integer token with no decimal point or exponent.

```blast
import "std:bigint" { BigInt }
import "std:json" { parseJSON }

const total = parseJSON<BigInt>("9223372036854775808")

printJSON({total, next: total + 1})
```

This prints `{"total":9223372036854775808,"next":9223372036854775809}`. Blast keeps all the digits in JSON files and JSON Lines. If another program reads numbers as binary floating point, send text with `printJSON({total: text(total)})` and read the string with `parseBigInt`.

### Validation and memory

The [JSON reader](../library/formats/json.blast) checks the full document before returning a value. It preserves the spelling of numbers and reports positions in the original UTF-8 input. Escapes in object keys count as their decoded characters, so `"a"` and `"\u0061"` in one object are duplicates. The reader accepts up to 96 nested containers.

A compact document can share the original text. When validation removes spaces or normalizes escapes it copies the unchanged runs between edits. A later change to the source string keeps the validated value intact. See the [input checks](../tests/compiler/json-input.blast) and [escape checks](../tests/runtime/json-escapes.blast).

## Pass an inline document

A parameter declared with `T: JSONData` accepts an inline document. Use a local name such as `title` or a field path such as `product.title` to supply the key and value together. Both write the key `"title"`. Give a different key explicitly when [two paths end in the same name](../tests/ui/json/path-key.blast).

```blast
func body<T: JSONData>(value: T): text
  return toJSON(value)
end

const title = "Tea ☕"

print(body({title, tags: ["green", "hot"], stock: {count: 0, next: null}}))
```

This prints `{"title":"Tea ☕","tags":["green","hot"],"stock":{"count":0,"next":null}}`. A known record or element type still determines which fields and values are allowed. Without a concrete type, an inline object, `null` or a mixed list can become `JSON`. A list such as `[1, 2]` keeps its `int[]` type. A table still requires one value type.

An implicit document must satisfy the data constraint all the way down. Choose the public fields to include when a record also holds private state. See the [inference tests](../tests/compiler/json.blast) and a [request handler](APPS.md#handle-a-request).

## Decode part of a document

Use `.decode<T>()` when the surrounding JSON can vary and one part has a known shape.

```blast
type Item
  id: int
  name: text
  active: bool = true
end

const reply = JSON({result: {id: 2, name: "Café"}, page: 1})
const item: Item = reply.result.decode()

printJSON(item)
printJSON(reply.get("next")?.decode<Item>())
```

The first line is `{"id":2,"name":"Café","active":true}`. The second is `null` because the response has no `next` field. You can also write `reply.result.decode<Item>()` without a type annotation on the binding.

The decoder applies the [same checks and defaults](#read-a-typed-value) as `parseJSON<Item>`. Paths start at the selected value, so a missing name here reports `$.name`. Optional access skips an absent field. To accept JSON `null` as well, use `.decode<Item?>()`. See the [decoding tests](../tests/compiler/decoding.blast) for nested lists, enums and tables.

## Query a value

```blast
import "std:json" { parseJSON }

const event = parseJSON(`{"items":[{"cost":1.25},{"cost":3.5}],"ok":true}`)
const total = event.items.values().sum { |item| item.cost.decimal() }

printJSON({ok: event.ok.bool(), total})
```

`printJSON` writes `{"ok":true,"total":4.75}` with a newline. `toJSON(value)` gives the serialized text. `JSON(value)` keeps a structured value inside another object. Both can share the storage of an existing `JSON` value. Editing a local copy of the text leaves the document intact. Pass serialized input to `parseJSON`.

- Use `event.items` or `event["items"]` for fields. Brackets also handle keys such as `"length"` that have another meaning in dot syntax. Arrays start at index zero.
- Use `.get("field")` or `.get(index)` for a `JSON?`. Missing entries return `nil`. The wrong container type still raises an error. `.has?("field")` checks membership without reading a value.
- Use `.keys()`, `.values()` and `.length` for collections. `.values()` returns a list you can query. For large arrays, walk that list once to avoid scanning the JSON for every index.
- Read a typed scalar with `.text()`, `.bool()`, `.int()`, `.decimal()` or `.float()`. A wrong kind or an out-of-range value fails. `.numberText()` keeps the original JSON digits and exponent.
- Decimal reads reduce the fraction before checking the [numeric limits](../library/README.md#numbers). The value `4611686018427387903.5` fits because it equals `9223372036854775807 / 2`. A value that would need rounding, such as `1e-19`, raises an error.

Ask `.object?`, `.array?`, `.text?`, `.number?`, `.bool?` or `.null?` to check a value. All six answer `false` for a missing lookup. A successful check on a `const` binding lets you read it directly. Use `.kind()` when you need the name itself, such as `"string"` for a text value.

```blast
const message = JSON({name: "Ada", note: null})
const name = message.get("name")

if name.text?
  print(name.text())
end

print(message.get("note").null?)
print(message.get("note").present?)
print(message.get("missing").nil?)
```

This prints `Ada` and three lines of `true`. JSON `null` is a value. A missing field has no value. When you decode into a record, both become `nil` for an optional field unless it declares a default. Only omission selects the default.

Use `.fields()` on an object to get a separate ordered table of type `JSON[by text]`. An update leaves the original object unchanged.

```blast
const order = JSON({id: 17, lines: [{quantity: 0}]})
const quantity = order.get("lines")?.get(0)?.get("quantity")?.int() ?? 1

let fields = order.fields()

mut fields.setAt("quantity", JSON(quantity))
printJSON(fields)
```

This prints `{"id":17,"lines":[{"quantity":0}],"quantity":0}`. Zero counts as a value, so the fallback of one only applies to a missing entry.

## Read a stream

Import `reader` and `jsonLines` from `"std:streams"` when the entire input need not live in memory. The [sensor example](../examples/stream.blast) uses a [cursor query](SYNTAX.md#query-a-cursor) to stop at the first matching record. A loop can also bind just the fields it needs.

```blast
import "std:streams" { jsonLines }

type Reading
  sensor: text
  value: int
  note: text?
end

for { sensor, value } of jsonLines<Reading>(args[0])
  if sensor === "north"
    print(value)

    break
  end
end
```

```sh
work="$(mktemp -d)"
printf '%s\n' '{"sensor":"west","value":9}' '{"sensor":"north","value":0}' > "$work/readings.jsonl"
./blast examples/stream.blast "$work/readings.jsonl" north
```

The loop prints `0`. The example script returns the whole record as `{"sensor":"north","value":0,"note":null}`. A missing match prints `null`. A malformed field reports its one-based row and JSON path. A blank line is invalid. `next()` returns `nil` at end of input. A nullable field is fine. For a source that permits an entire row of `null`, use `jsonLines<JSON>(path)` to keep that value distinct from end of input.

Use `for line, i of reader(path)` for plain text. The first line has index zero. A blank line yields `""`. To continue reading later, keep the [cursor](SYNTAX.md#cursors) in a binding. After `break`, `input.next()` and a second loop both start at the next unread line. Each loop starts its own count at zero.

An open file and a [streaming HTTP reply](APPS.md#read-records-as-they-arrive) both support `input.lines()` and `input.jsonLines<Reading>()`. The result has type `Lines` or `JSONLines<Reading>` from `std:streams`. Switching readers preserves the position. For example, read a text header with `input.lines().next()`, then call `input.jsonLines<Reading>()` to decode the remaining records. Closing any reader closes the source.

For a custom source, `lineSource(read, closed, close)` takes three functions. The first receives a positive byte limit and returns `Line(number, value)` with a one-based number and the complete text, or `nil` at end of input. It must enforce the byte limit and keep the number with the value when callers share a source. The other functions report whether the source is closed and close it.

Set a byte limit once when a loop, query or batch will read many rows. Here the [classifier](../examples/classify.blast) uses the same limit for each input and holds up to 64 records in a batch.

```blast
import "std:streams" { jsonLines }

type Input
  features: float[]
end

jsonLines<Input>(args[0]).withLineLimit(8192).eachBatch(64) do |batch|
  printJSON(batch.map { |row| row.features })
end
```

`input.withLineLimit(n)` returns a reader with its own default line size and the same file position. A nonpositive limit raises `BLAST_CHUNK` before reading. A single explicit `lineWithin(n)` or `nextWithin(n)` overrides the default for that read. The byte count excludes the line ending. It includes any UTF-8 byte order mark. A line that exceeds the limit raises `BLAST_LINE_LIMIT` and closes the shared cursor. Binary chunks keep their own size.

| Read | Result |
|---|---|
| `reader(path).chunk(n)` | Up to `min(n, 65536)` bytes, or `nil` at the end. A chunk may end in the middle of a Unicode scalar. |
| `input.readExactly(n)` | [Exactly `n` bytes](#read-fixed-size-records), `nil` at a record boundary or an error on a short final record. |
| `input.frames(n)` | A cursor over complete `n`-byte records. |
| `input.line()` or `input.next()` | One UTF-8 line without its LF, CRLF or CR ending. A blank line gives empty text. |
| `input.lineWithin(n)` or `readings.nextWithin(n)` | A positive byte limit for one line, excluding its ending. The default is 1 MiB. |
| `input.closed?` and `input.close()` | Check or close a shared cursor. Closing twice is safe. Reading a closed cursor raises `BLAST_CLOSED`. |

Open once outside the loop. Copies share the descriptor, buffered bytes and position. The last reference releases the descriptor on a normal return, early return or caught failure. Use `close()` in `finally` when another reference might survive. File replacement leaves the open descriptor on the original input. When several tasks read the same cursor, each complete operation takes the next available piece. Task assignment depends on scheduling.

The reader keeps a 64 KiB buffer and builds one bounded line at a time. Invalid UTF-8 and an overlong line close the reader. A JSON decoding error consumes just that row. Use [`eachBatch`](SYNTAX.md#batches) to process a fixed number of lines or records together. Retaining rows, collecting chunks or choosing a large line limit can raise memory use. [Stream checks](../tests/check-streams.sh) exercise the chunk boundary, low descriptor limits, cancellation and early exit before a malformed tail.

### Read fixed-size records

Use `readExactly(n)` when a binary field has a known width. It waits for all `n` bytes, even across short reads, and returns as soon as the last byte arrives. It leaves any following data for the next read. Use `frames(n)` to repeat that operation with a [cursor](SYNTAX.md#cursors).

This sensor log has a two-byte version followed by pairs of unsigned 16-bit values. Each pair uses little-endian byte order.

```blast
import "std:streams" { reader }

const input = reader(args[0])

if const header = input.readExactly(2)
  print(header.u16LE(0))

  for pair of input.frames(4)
    printJSON({sensor: pair.u16LE(0), reading: pair.u16LE(2)})
  end
end
```

For the ten bytes `01 00 07 00 00 01 09 00 FF 00` (hex), this prints

```text
1
{"sensor":7,"reading":256}
{"sensor":9,"reading":255}
```

A clean end before the first byte returns `nil`. An incomplete record closes the shared reader and raises `stream.truncated` with the expected and received byte counts. A nonpositive width raises `BLAST_CHUNK` before consuming any bytes. Copies share the position. Each task gets a whole record even if it spans several buffer refills.

Memory grows as bytes arrive. Check a width read from an input header against your own size limit before requesting the record. When short pieces are acceptable, use `chunk(n)`.

## Stream CSV and TSV

Save this as `units.blast`. The first row names the fields, so column order can change.

```blast
import "std:streams" { records }

type Order
  code: text
  qty: int
end

const orders = records<Order>(args[0])
const units = orders.sum { |order| order.qty }

print(units)
```

```sh
work="$(mktemp -d)"
printf 'qty,code\n3,007\n2,008\n' > "$work/orders.csv"
./blast units.blast "$work/orders.csv"
```

This prints `5`. The `qty` column becomes an integer and `code` keeps the leading zeroes in `007`. Use `records<Order>(file)` for one row at a time, `readRecords<Order[]>(file)` or `path(file).readRecords<Order[]>()` for the whole list. All three recognize `.csv`, `.tsv`, `.jsonl` and `.ndjson`. For an example that combines formats, see [total the paid invoices](TYPESCRIPT.md#total-the-paid-invoices).

The extension selects how to read each value. A CSV cell containing `3` can fill `qty: int`. JSON Lines requires the number `3` for that field. Quoted `"3"` is text. A blank line fails with a one-based row number. A typed batch error reports the zero-based index in the list, such as `$[1].qty` for the second record.

- `int`, `decimal`, `float` and `bool` fields follow the same [parsing rules](SYNTAX.md#text-and-numbers) as their text conversions. A `BigInt` field reads an [exact whole number](../library/README.md#large-integers). A plain enum field matches a case name.
- A [`Date`](../library/calendar.blast) from `std:calendar` reads a Gregorian date such as `2024-02-29`. Use `paidOn: Date?` for a payment date that may be missing. An empty cell or absent column gives `nil`. A nonempty value must be a valid `YYYY-MM-DD` date. The [streaming reader](../tests/runtime/streams.blast) reports the row and field on failure and can continue with the next row. JSON keeps the record's `year`, `month` and `day` fields.
- An empty numeric or Boolean cell gives `nil` for an optional field and an error for a required field. An empty text cell stays `""`, even for `text?`. A missing column uses the declared default or an optional field’s `nil`. A present but invalid value raises an error.
- A `text` or `JSON` field keeps the original cell text after CSV quoting is removed. Use `records<JSON>` or an untyped `readRecords(file)` for dynamic headers. Decoding that JSON later follows ordinary JSON rules, so a quoted number stays a string.

For files without a header, `csvRows(path)` and `tsvRows(path)` yield every row as a `text[]`, including the first.

An open file reader or [HTTP reply](APPS.md#read-a-csv-or-tsv-reply) also accepts `input.csvRows()` and `input.tsvRows()`. Use `input.csvRows().records<Order>()` to read the next logical row as a header, even after reading a preamble. The file reader inherits its current line limit. Pass `maxBytes: n` to either method to override it.

For custom input, `rowSource(read, closed, close)` takes the same callbacks as [`lineSource`](#read-a-stream). The reader must return one complete CSV row per call. Preserve quoted line breaks and enforce the byte limit while assembling the row. Pass `tsv: true` to split on tabs.

Each `next()` reads one logical row. Doubled quotes yield one quote. Line endings inside quoted fields stay intact, including CRLF. Copies share the cursor. Use [`eachBatch`](SYNTAX.md#batches) to bound the number of rows processed together or `find` to stop early.

The default limit is 1 MiB of input per row, including quotes, separators, a leading byte order mark and embedded newlines. The final line ending is excluded. `records<Order>(path, rowLimit: n)` applies the limit to the header too. Use `withRowLimit(n)` for later rows or `nextWithin(n)` for a single read.

An invalid header closes the cursor and raises `stream.header`. A width or decoding error raises `stream.record` with the one-based logical row number, counting the header. After catching it you can keep reading. Malformed quoting (`stream.row`), invalid UTF-8 and an overlong row (`BLAST_LINE_LIMIT`) close the cursor. See the [stream tests](../tests/check-streams.sh).

## Rows and worksheets

```blast
import "std:files" { readRecords }

type Supply
  code: text
  qty: int
end

const rows: Supply[] = readRecords(args[0])
const units = rows.sum { |row| row.qty }

printJSON({rows: rows.length, units})
```

Use the orders file from the [streaming example](#stream-csv-and-tsv) with `qty` and `code` headers. Headers must be nonempty and unique, and every data row must have the same number of fields. The [delimited reader](../library/formats/delimited.blast) preserves empty cells, doubled quotes, delimiters and newlines inside quoted fields. Values like postal codes retain their leading zeroes.

For spreadsheets use `readData("book.xlsx")["Sales"][2][1]` to read cell B3. Missing rows between values become `[]`. Missing cells before the final cell become `null`. Numbers and Booleans retain their types. Rich text runs are joined. Formatting is ignored, including date formatting on numeric serials. The readers use stored formula results and do not evaluate formulas. An uncached numeric XLSX formula yields `null`. Include hidden sheets and rows when deciding whether to share the output.

## Binary data

```blast
import "std:bytes" { fromText, pack }

const packet = pack([0x05, 0x00]) + fromText("Blast")
const count = packet.u16LE(0)

print(packet.slice(2, 2 + count).text())
```

Use `readBytes(path)` for any binary format. Combine two byte sequences with `+` or append a chunk with `+=`. Both preserve every byte, including zeros. `packet[i]` returns a byte. `slice(start, stop)` excludes the end. `validUtf8?` checks whether `text()` can decode the bytes. `findByte(value, start)` searches from a byte offset.

### Find the first byte that changed

Use `actual.firstDifference(expected)` to get a zero-based byte offset or `nil` for identical buffers. If one buffer is a prefix of the other, the offset is the shorter length. No UTF-8 conversion is needed.

```blast
import "std:bytes" { fromText, pack }

const header = pack([0xff, 0x00, 0x04])
const packet = pack([0xff, 0x00, 0x04, 0x41])

printJSON(header.firstDifference(packet))
printJSON(fromText("🎁").firstDifference(fromText("🎃")))
printJSON(fromText("ok").firstDifference(pack([0x6f, 0x6b])))
```

This prints `3`, `3` and `null`. The two emoji first differ in their fourth UTF-8 byte. A byte offset can land inside a character. [Binary assertions](TESTING.md#compare-exact-bytes) use the same convention.

When preserving the original file matters, keep the bytes from `readBytes` and write them with `writeBytes`. A JSON reader can accept both `\t` and `\u0009` for a tab. Blast's [JSON writer](../tests/compiler/json.blast) emits `\u0009`. Parsing and encoding can also change whitespace, the order of record fields or how a number is written.

### Search a buffer

Look for a whole byte sequence without decoding the input.

```blast
import "std:bytes" { pack }

const frame = pack([0xff, 0x00, 0xff, 0x00, 0xff])
const marker = pack([0xff, 0x00, 0xff])

if frame.startsWith?(marker) && frame.endsWith?(marker)
  printJSON(frame.indexOf(marker))
  printJSON(frame.lastIndexOf(marker))
end
```

This prints `0` and `2`. Matches may overlap. `contains?` tests for a match anywhere. Both index methods return `nil` for a missing pattern. An empty pattern matches at every position, including the end.

For a search starting partway through the input, `frame.findBytes(marker, 1)` returns `2`. Like `findByte`, this accepts a start from zero through the length, returns an absolute byte offset and uses `-1` for a miss. Use `fromText` for a UTF-8 pattern. A byte search can match inside a character.

### Read numbers at byte offsets

| Width | Little-endian | Big-endian |
|---|---|---|
| 8-bit signed integer | `i8(offset)` | `i8(offset)` |
| 16-bit signed integer | `i16LE(offset)` | `i16BE(offset)` |
| 16-bit unsigned integer | `u16LE(offset)` | `u16BE(offset)` |
| 32-bit signed integer | `i32LE(offset)` | `i32BE(offset)` |
| 32-bit unsigned integer | `u32LE(offset)` | `u32BE(offset)` |
| 64-bit signed integer | `i64LE(offset)` | `i64BE(offset)` |
| Binary32 converted to `float` | `f32LE(offset)` | `f32BE(offset)` |
| Binary64 | `f64LE(offset)` | `f64BE(offset)` |

Choose the width and sign from the file format. For `pack([255, 254])`, `data.i8(0)` returns `-1`, `data.i16BE(0)` returns `-2` and `data.u16BE(0)` returns `65534`. The ordinary index `data[0]` gives `255`. Signed reads use two’s complement.

Reads check bounds, including unaligned offsets. Non-finite bit patterns fail. `std:fs` provides `readRange(path, offset, count)` when you need a small section of a large file.

### Read packed fields

A camera can store two 12-bit samples in three bytes. Count the offset in **bits** from zero. For big-endian fields, read the high bit of each byte first. For little-endian fields, start at the low bit.

```blast
import "std:bytes" { pack }

const pixels = pack([0xab, 0xcd, 0xef])
const first = pixels.bitsBE(0, width: 12)
const second = pixels.bitsBE(12, width: 12)

printJSON([first, second])
printJSON([pixels.bitsLE(0, 12), pixels.bitsLE(12, 12)])
```

The big-endian pair is `[2748,3567]` and the little-endian pair is `[3499,3836]`. Use `signedBitsBE` or `signedBitsLE` for two’s complement values. The first sample becomes `-1348` with `pixels.signedBitsBE(0, 12)`.

Each field can span 1 through 64 bits. A raw read preserves every bit in an `int`. At width 64, the high bit is the sign bit of the result. For the full nonnegative value, pass the word to [`unsigned`](../library/README.md#large-integers) from `std:bigint`, as in `unsigned(packet.bitsBE(0, 64))`.

An invalid width raises `BLAST_RANGE`. A negative offset or a field that runs past the last bit raises `BLAST_INDEX`.

## Compressed data

```blast
import "std:bytes" { fromText }
import "std:compression" { compress, decompress }

const data = compress(fromText("hello"))
const message = decompress(data, limit: 1024)

print(message.text())
```

This prints `hello`. Both functions default to [gzip](https://www.rfc-editor.org/rfc/rfc1952.html). The second argument accepts `.gzip`, [`.zlib`](https://www.rfc-editor.org/rfc/rfc1950.html) or raw [`.deflate`](https://www.rfc-editor.org/rfc/rfc1951.html). The result is always `bytes`. Call `.text()` only when you expect UTF-8.

For a file, use `decompress(readBytes(path))` or `writeBytes(path, compress(data, .zlib))` with `std:io`. Choose the matching format when reading it back. The [encoder](../library/formats/deflate.blast) emits a single gzip member without a timestamp or file name. It can store a block directly or encode it with fixed or custom Huffman codes. The same compiler produces identical output across supported targets.

The default decompression limit is 64 MiB. A limit of zero accepts empty output. Each gzip member starts a new history and contributes to the same limit. The decoder checks each gzip checksum and byte count and the zlib Adler checksum. Raw DEFLATE has no checksum. A preset dictionary, a truncated stream, trailing data or a format mismatch raises `BLAST_COMPRESSION`. An invalid or exceeded output limit raises `BLAST_COMPRESSION_LIMIT`. See the [reference streams and error tests](../tests/compiler/compression.blast).

## Extraction limits

These are in-memory readers for common inputs. The current APIs extract values and text. They do not edit documents, reproduce page layout or perform OCR.

- The [YAML reader](../library/formats/yaml.blast) uses a subset of the [YAML 1.2 core schema](https://yaml.org/spec/1.2.2/#1032-tag-resolution). It supports block and flow collections, comments, quoted strings, literal and folded text. It rejects multiple documents, explicit tags, anchors, aliases and merge keys. Use text keys. Keep quoted strings on one physical line.
- The [TOML reader](../library/formats/toml.blast) accepts finite numeric values. The [XML reader](../library/formats/xml.blast) handles built-in and numeric references, comments and CDATA. It rejects document types and external entities. These readers do not perform schema validation.
- The [PDF reader](../library/formats/pdf.blast) follows classic cross-reference tables and page content streams. It handles plain, Flate, ASCII85 and ASCIIHex streams, common single-byte fonts and fixed-width Unicode maps. Text positioning is approximate. An image-only document can yield empty text. Incremental updates, cross-reference streams, inline images, custom encodings without a Unicode map and text inside form objects are outside this reader's scope. Unmapped glyphs can cause an error or appear as `�`.
- [DOC](../library/formats/doc.blast) and [XLS](../library/formats/xls.blast) target Word 97–2003 and Excel BIFF8 compound files. [DOCX](../library/formats/docx.blast) and [XLSX](../library/formats/xlsx.blast) use conventional Office package paths. A [ZIP index](../library/formats/zip.blast) reads stored or DEFLATE parts in memory. The readers do not open external relationships, run macros or extract attachments. Encrypted inputs are unsupported.
- Binary documents must be regular files of at most 128 MiB. Office ZIP packages allow up to 16,384 parts, 64 MiB per expanded part and 256 MiB in total. Workbooks limit output to 1,024 sheets, 1,048,576 rows, 1,048,576 cells including gaps and 64 MiB of cell values. PDFs limit individual streams to 16 MiB and account for compressed and expanded streams within 64 MiB.
- The document readers share the [DEFLATE decoder](../library/formats/inflate.blast) with `std:compression`. Reading only text or structured data does not include the decoder. Inspect the [implementation](../library/files.blast) and run `/bin/sh tests/check-documents.sh` to exercise synthetic input files and malformed cases.
