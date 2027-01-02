# Build a local application

[Project](../examples/board) · [Task model](../examples/board/src/board.blast) · [Command line](../examples/board/src/main.blast) · [Routes](../examples/board/src/web.blast) · [Page](../examples/board/src/page.blast)

Blast Board is a single native program. The command line and browser use the same data and the same rules for changing it. There is no JavaScript bundle, database daemon or remote service to configure.

## Try the board

Run these commands at the repository root. The temporary folder keeps this exercise separate from any existing board.

```sh
work="$(mktemp -d)"
./blast verify --frozen --mutate examples/board
./blast build --frozen examples/board -o "$work/board"
export BLAST_BOARD_FILE="$work/board.json"
"$work/board" add "Sketch the task model" high
"$work/board" add "Test a failed edit"
"$work/board" move 1 active
"$work/board" serve 0
```

Open the printed address on the same machine. Complete the first task. Use the pencil to rename the second or change its priority. Stop the server with Ctrl+C and inspect your changes.

```sh
"$work/board" list
"$work/board" list '#1'
"$work/board" json > "$work/saved.json"
BLAST_BOARD_FILE="$work/copy.json" "$work/board" import "$work/saved.json"
```

Without `BLAST_BOARD_FILE` the program uses `~/.blast-board.json`. To run directly from source use `./blast run --frozen examples/board serve 0`. The default port is 7331. Port 0 asks the OS for an available port. A new board starts empty and reading it creates no file.

| Command | Behavior |
|---|---|
| `list [search]` or `archived [search]` | Search titles or a task number such as `#2`. Title matching ignores ASCII case. |
| `add "Title" [priority]` | Add a planned task with high, normal or low priority. |
| `move ID planned`, `move ID active`, `move ID done` | Change a task's stage. |
| `edit ID "Title" [priority]` | Keep the current priority if omitted. |
| `archive ID`, `restore ID` | Hide a task or bring it back with the same number and stage. |
| `json`, `import FILE` | Export the whole board or initialize an empty board from a checked snapshot. |
| `demo` | Populate an empty board with sample tasks. |
| `serve [port]` | Serve the browser view, the `/board.json` export and task edits on loopback. |

### Edit a task over HTTP

With the server from [Try the board](#try-the-board) running, save this client as `edit.blast`. Run `./blast edit.blast URL` in a second terminal, replacing `URL` with the full address the server printed, including its final slash.

```blast
import "std:http" { fetch, patchJSON }

const url = args[0] + "tasks/1"
const snapshot = fetch(url).requireOK().json()
const revision = snapshot.revision.int()
const result = patchJSON(`${url}?revision=${revision}`, {priority: "low"})

if result.status === 409
  print("The board changed. Reload the task before editing.")
else
  printJSON(result.requireOK().json())
end
```

GET `/tasks/1` returns the task and the board revision. The client sends that revision with a PATCH and changes just the priority. Run the CLI's `list '#1'` command to see the same edit. The [server](../examples/board/src/web.blast) uses four workers and the same [task rules](../examples/board/src/board.blast) as the CLI.

Only `title` and `priority` are editable through this endpoint. The revision covers the entire board. If another task changes, reload the latest state before deciding whether to resubmit your edit. A no-op preserves both the revision and the file's original bytes.

| Status | Meaning |
|---|---|
| 200 | The response contains the current task and revision after the edit. |
| 400 | Supply a nonnegative revision and a [valid partial update](#accept-a-partial-update). |
| 404 | The task number is missing or invalid. |
| 409 | Another writer changed the board. |
| 415 | Send JSON with `Content-Type: application/json`. |
| 422 | Fix the title or restore an archived task before editing it. |

The [live checks](../tests/check-board.sh) exercise a legacy file with missing defaults, simultaneous writes and edits from the CLI.

## Store a value

Run the next example in a directory where you want to keep `counter.json`. The first run prints `1`. Each later run increments the stored count.

```blast
import "std:store" { store }

type Counter
  count: int = 0
end

const counter = store("counter.json", Counter())
const updated = counter.update { |value| value.with(count: value.count + 1) }

print(updated.count)
```

The [store](../library/store.blast) infers `Store<Counter>` from the initial value. `read()` uses that value only when the file is absent. An unreadable file or a value that fails [typed decoding](FILES.md#read-a-typed-value) raises an error. A thrown update leaves the last committed snapshot in place.

Two writers may read the same version. `update` retries a conflicting edit against the newer snapshot, with up to 64 attempts. The first retry requests a pause of 50 to 99 microseconds. From the eleventh conflict on, each pause ranges from 50 to just under 100 milliseconds. This gives other writers time to finish. If all attempts conflict, the call raises an error.

Keep the transformation free of external effects. Send a receipt or print a confirmation after the call returns. For a browser form tied to a particular revision, use `compareAndSet(expected, replacement)`. It returns `false` on a conflict so the caller can ask the user to reload.

A store rewrites a complete JSON file. Cooperating writers on the same machine publish a finished replacement in the same directory. Use a directory you control and regular files on a local filesystem. Independent editors do not participate in the write protocol. Use [local transactions and migrations](DATABASE.md) to keep a schema and related records together. Cross-machine writes, large queries and transactions across multiple files require a database designed for those workloads.

### Keep a field name on disk

Suppose the program now calls a note's title its `summary`, but an older client still reads `title`. Give the store a pair of functions with `withCodec`. The first converts JSON to a note. The second writes the document that both clients understand.

Put `{"title":"Ship"}` in `note.json` in a temporary directory and run this program there.

```blast
import "std:store" { store }

type Note
  summary: text
end

type SavedNote
  title: text
end

func loadNote(data: JSON): Note
  return Note(summary: data.decode<SavedNote>().title)
end

func saveNote(note: Note): JSON
  return JSON({title: note.summary})
end

const notes = store("note.json", Note(summary: "")).withCodec(loadNote, saveNote)
const saved = notes.update { |note| note.with(summary: note.summary + "!") }

print(saved.summary)
```

The program prints `Ship!` and saves `{"title":"Ship!"}` followed by a newline. Calling `read()` alone leaves the original file untouched. A missing file uses the initial note. Invalid JSON fails before the reader runs.

The store calls the reader on each proposed document before publishing. If the decoded value differs from the proposed note, it raises `store.codec`. Errors thrown by either function also stop the write. This check uses Blast value equality. It cannot recover extra fields your reader discarded. Use a complete saved type, validate versions and keep a recoverable copy before changing a file format.

Both functions can run more than once, so keep them free of side effects. `compareAndSet` checks the decoded value and then compares the original file bytes when it publishes. Even a concurrent formatting change can cause a conflict. `update` retries with the latest document. For a stored revision and a coordinated schema change, see [database migrations](DATABASE.md#change-the-schema).

## Handle a request

This program serves JSON at the address it prints. Visiting `/?name=Nova` yields `{"message":"Hello, Nova!"}`.

```blast
import "std:http" { Request, Response, json, serve }

func greet(request: Request): Response
  const name = request.query.getOr("name", "World")

  return json({message: `Hello, ${name}!`})
end

serve(0, greet)
```

Use `json({path: request.path, ok: true})` for a small response or `json(order)` for a typed record. Blast quotes keys and escapes values. [JSON literals](FILES.md#pass-an-inline-document) can include nested objects, mixed arrays and `null`.

A handler can be a named function or a [closure](SYNTAX.md#functions-as-values). The board passes its store to a closure and reads the current value on each request.

For a JSON endpoint, name the input type once and work with its fields in the block. The [player API](../examples/workspace/apps/player-api/src/main.blast) uses the same pattern with the scoring rules from its CLI.

```blast
import "std:http" { Request, Response, json }

type Bonus
  name: text
  score: int
  points: int
end

func preview(request: Request): Response
  return request.withJSON<Bonus>(invalid: "invalidBonus") do |bonus|
    return json({name: bonus.name, score: bonus.score + bonus.points})
  end
end
```

The block runs only after [typed decoding](FILES.md#read-a-typed-value) succeeds. A different or missing media type gives 415 with `{"error":"expectedJSON"}`. Invalid JSON or a type mismatch gives 400 with `{"error":"invalidBonus"}` here. Omit `invalid:` for `"invalidJSON"`. An error thrown by the block propagates to the caller. The server turns an uncaught error into a generic 500.

| Operation | Contract |
|---|---|
| `serve(port, handler)` | Accept one request at a time on `127.0.0.1`. Print the bound URL before accepting. |
| `Server(port: 0, maxRequests: 3, timeoutMs: 1500).serve(handler)` | Bound the number of requests and each read or write deadline. Defaults are unlimited requests and 5,000 milliseconds. |
| `Server(port: 0, concurrency: 4).serve(handler)` | Handle up to four connections at once. Each free worker can immediately accept another connection. |
| `request.method`, `request.path`, `request.query`, `request.body` | Read the method, raw path, decoded query table and UTF-8 body. The path excludes the query. |
| `request.header("Content-Type")` | Look up an optional header ignoring ASCII case. |
| `request.form()` | Read a URL-encoded form. Duplicate field names and invalid escapes are errors. |
| `request.json?` | Check for `application/json` ignoring ASCII case and media type parameters. This does not parse the body. |
| `request.json()` | Decode the body or throw. The [default type](SYNTAX.md#default-type-arguments) is `JSON`. Use `const bonus: Bonus = request.json()` or `request.json<Bonus>()` for a typed value. |
| `request.withJSON<Bonus> do \|bonus\| … end` | Return the block's response or a 400 or 415 response. Omit `<Bonus>` to use `JSON` or an input type written in the block. |
| `plain(text)`, `html(markup)`, `json(value)` | Produce a response with the corresponding media type. Use `escapeHTML` for untrusted text and quoted attribute values inside HTML. |
| `binary(data)` | Send a fixed sequence of bytes as `application/octet-stream`. |
| `streamText { ... }`, `streamBytes { ... }` | Send successive text or binary fragments. Return `nil` at the end. |
| `jsonLines { ... }` | Encode each returned value as a JSON record with a line ending. |
| `streamCSV(rows.next)`, `streamTSV(rows.next)` | Write complete rows, with a single header for records. |
| `redirect("/path")` | Return a 303 redirect to a path on this server. |
| `response.withStatus(404)` | Return a copy with another HTTP status. |

The [local server](../library/http.blast) accepts a subset of [HTTP/1.1](https://www.rfc-editor.org/rfc/rfc9112.html) for local tools. The basic handler accepts GET, HEAD and POST. The server closes each connection after one request, limits headers to 16 KiB and the body to 64 KiB, and rejects transfer encodings and repeated headers. A POST requires a content length and an [Origin](https://developer.mozilla.org/en-US/docs/Web/HTTP/Reference/Headers/Origin) matching the printed address. The handler should keep GET and HEAD read-only. `std:url` supplies [URL components and form fields](../library/url.blast) with strict UTF-8 decoding.

Other local processes can connect. The plain `serve` entry points and the board example have no authentication or encryption. Keep these tools on loopback, away from public proxies and sensitive data. For a failing handler the client receives a generic 500 response. The process reports the error code on standard error.

### Route by method and path

Use `router()` when different handlers own different paths. A parameter such as `:id` captures one nonempty segment. The handler gets the original request and a separate table of parameters.

```blast
import "std:http" { Server, json, router }

type Reading
  value: int
end

let app = router()

mut app.get("/meters/:id") do |request, params|
  return json({id: params["id"], unit: request.query.getOr("unit", "W")})
end

mut app.post("/meters/:id") do |request, params|
  return request.withJSON<Reading> do |reading|
    return json({id: params["id"], reading.value}).withStatus(201)
  end
end

app.serve(Server(port: 0, concurrency: 4))
```

Visit `/meters/7?unit=kW&id=8` at the printed address. The result is `{"id":"7","unit":"kW"}`. The query's `id` cannot replace the path parameter. A JSON POST to `/meters/7` with `{"value":42}` returns `{"id":"7","value":42}` and status 201. This example echoes the reading without saving it.

| Registration | Behavior |
|---|---|
| `mut app.get(path, handle)` | Serve GET and HEAD. The handler sees the original method. HEAD omits the response body. |
| `mut app.post(path, handle)`, `mut app.put(path, handle)`, `mut app.patch(path, handle)` | Accept a UTF-8 body with a content length. |
| `mut app.delete(path, handle)` | Accept DELETE without a body. |
| `app.handle(request)` | Test routing directly. The server checks the host and origin on the wire. |
| `app.serve(server, until: stop)`, `app.serveTLS(server, identity, until: stop)` | Use the same limits, cancellation and [mutual TLS](#require-client-certificates) as other handlers. |

The first differing literal segment wins among complete matches. A GET for `/tasks/new` takes priority over `/tasks/:id` even if registered later. A DELETE for `/tasks/new` cannot fall through to a DELETE for `/tasks/:id`. An unknown path gives 404. An unavailable method gives 405 with the path's [Allow header](https://www.rfc-editor.org/rfc/rfc9110.html#section-15.5.6). [OPTIONS](https://www.rfc-editor.org/rfc/rfc9110.html#section-9.3.7) returns that list with status 204.

Use a leading slash and omit the query and fragment when registering a path. A trailing slash is significant. Name each parameter once, using ASCII letters, digits or underscores, starting with a letter or underscore. Registering the same method and path twice raises `http.route`, even with different parameter names. The [matcher](../library/http_routes.blast) decodes each UTF-8 segment once. A plus stays a plus. It rejects malformed escapes, decoded slashes and backslashes, ASCII controls and the segments `.` and `..`.

The server requires a matching origin for POST, PUT, PATCH and DELETE. Blast clients set it when calling the printed loopback address. Direct `Server.serve` and `Server.serveTLS` handlers keep their original GET, HEAD and POST contract. See the [working routes](../tests/runtime/task-routes.blast) and [handler tests](../tests/compiler/http.blast).

### Accept a partial update

Use `request.withUpdate(current)` to [apply a JSON object](FILES.md#apply-a-partial-update) to a copy of a record. Give the handler only the fields the caller may edit. Keep the task ID, ownership and revision outside that record.

```blast
import "std:http" { Request, Response, json }

type Edit
  title: text
  done: bool
  note: text?
end

func preview(request: Request, current: Edit): Response
  return request.withUpdate(current) do |next|
    return json(next)
  end
end

const original = Edit(title: "Plan", done: true, note: "today")

const request = Request(
  method: "PATCH", path: "/tasks/7", query: [],
  headers: ["content-type": "application/json"],
  body: toJSON({done: false, note: null})
)

print(preview(request, original).body)
```

This prints `{"title":"Plan","done":false,"note":null}`. The missing title keeps its original value. A different media type gives 415. An unknown field, an invalid value or malformed JSON gives 400 with `{"error":"invalidUpdate"}`. Pass `invalid: "invalidTask"` to change the error name. A failure inside the handler propagates to the caller.

The example only previews the edit. For a [PATCH](https://www.rfc-editor.org/rfc/rfc5789.html#section-2) that saves changes, check the client's revision and commit the entire edit together. See [compare and set](#store-a-value) for a store shared by several writers.

### Stream a response

This server reads a file one record at a time. Put a [JSON Lines file](FILES.md#read-a-stream) called `readings.jsonl` in the working directory with a row such as `{"site":"north","delta":7}`. Start the server and open `/readings` at its printed address.

```blast
import "std:http" { Server, jsonLines, plain }
import "std:streams" { reader }

type Sample
  site: text
  delta: int
end

Server(port: 0, maxRequests: 1).serve do |request|
  if request.path !== "/readings"
    return plain("Missing").withStatus(404)
  end

  const rows = reader("readings.jsonl").jsonLines<Sample>()

  return jsonLines(rows.next, batchSize: 64)
end
```

The [client](#read-records-as-they-arrive) can decode these records as they arrive. The server writes each batch before requesting more records. The default sends one record at a time. For larger feeds, batching reduces framing overhead against the client's metadata limit. The server ends a batch at the requested count or after a complete row brings the batch to 16 KiB. A larger row stays intact. A nonpositive count raises `http.batch`.

The producer returns `nil` to end the response. An optional row would make a missing value indistinguishable from the end of the stream. Change `jsonLines<int?>` to `jsonLines<int>` for numbers or to `jsonLines<JSON>` to include `JSON(null)` as a row. For `streamCSV` and `streamTSV`, change `<Sale?>` to `<Sale>` and keep optional fields inside the record.

For a file that should arrive byte for byte, open a reader and return `streamBytes { input.chunk(8192) }`. Use `streamText` for text fragments. It adds no separators. Both skip empty fragments and stop at `nil`. The response's `body` field holds only fixed text. Binary and streamed responses leave it empty.

The server uses [HTTP/1.1 chunks](https://www.rfc-editor.org/rfc/rfc9112.html#section-7.1) over plain HTTP and TLS. It never calls the producer for HEAD or status 204, [205](https://www.rfc-editor.org/rfc/rfc9110.html#section-15.3.6) or 304. A failure before the first nonempty chunk yields a generic 500. Later failures end the connection without the final chunk. Finish reading to detect an incomplete transfer. All writes share one timeout. A producer must bound any blocking work it does itself.

### Export a table

This server converts a JSON Lines file into a CSV download. Each block of up to 64 rows goes to the client before the next block is read.

```blast
import "std:http" { Server, streamCSV }
import "std:streams" { reader }

type Sale
  item: text
  units: int
end

Server(port: 0, maxRequests: 1).serve do |request|
  const sales = reader("sales.jsonl").jsonLines<Sale>()

  return streamCSV(sales.next, batchSize: 64)
end
```

Run the server beside `sales.jsonl` containing a row such as `{"item":"Tea, mint","units":4}`. Open the printed address to read the CSV. Use `streamTSV` to separate fields with tabs. Both use the [same quoting and field rules as file output](FILES.md#write-a-new-file).

The first record supplies the header. A list of cells supplies one row without a header. Each following row must match the first row's columns or width. An empty source produces an empty body. Batches default to one row and stop after the first complete row that reaches or crosses 16 KiB. A producer returning `nil` ends the stream.

### Handle overlapping requests

If one slow request would hold up a second caller, set `concurrency` on the server. Both `serve` and `serveTLS` default to one connection at a time. Values from 1 through 64 bound the number of active connections, including handshakes and writes. The [worker limit](SYNTAX.md#collect-every-result) can reduce that number. A server started inside another parallel group runs on its current worker.

`maxRequests` counts across the whole server. For example, with `maxRequests: 4, concurrency: 2`, one worker can finish three requests while the other is still on the first. The server waits for that first request to finish before returning. An empty connection or a failed TLS handshake leaves the slot available for another connection.

Handlers may finish in any order. Keep per-request state in the handler and coordinate writes to shared resources such as files. The network timeouts leave handler computation unbounded.

### Stop a server gracefully

Pass a [deadline or cancellation handle](SYNTAX.md#cancel-a-group-or-a-series-of-batches) to `serve` or `serveTLS`. This server accepts connections for up to 30 seconds, even if no client ever connects.

```blast
import "std:async" { deadline }
import "std:http" { Server, plain }

const server = Server(port: 0, concurrency: 4)

server.serve(until: deadline(30.s)) do |request|
  return plain("ready")
end
```

For an explicit stop, create `const stop = cancellation()` from `std:async`, pass `until: stop` and call `stop.cancel()` from another task or a handler. One handle can stop several servers. If it has already stopped, the server returns without opening a port.

The first of `maxRequests` and `until` to take effect stops new work. The server finishes accepted connections, including the response from a handler that called `cancel()`, then returns normally. A handler can run past the deadline. Use `stop.check()` inside long computations if they should stop early.

## Call a local service

Run `./blast examples/welcome.blast` in one terminal. It serves one greeting. In a second terminal, pass its printed URL, including the final slash, to the [same program](../examples/welcome.blast).

```sh
./blast examples/welcome.blast http://127.0.0.1:54321/ "Tea & ☕"
```

Substitute the printed port for `54321`. The client calls `fetch(url)`, decodes a `Greeting` and prints `Hello, Tea & ☕!`. Use `encodeComponent` from `std:url` for individual query values.

### Send a typed request

Run the [player API](../examples/workspace/apps/player-api/src/main.blast) in one terminal. With no arguments it starts the server.

```sh
./blast run --frozen --package player-api examples/workspace
```

In a second terminal, pass the printed URL to the same command. Replace `54321` with the printed port.

```sh
./blast run --frozen --package player-api examples/workspace http://127.0.0.1:54321/
```

The client prints `500`. Nova started with 100 points and gained 400. Append `0` to the command to see `100`, or `-1` to get `{"error":"negativePoints"}` on standard error and exit status 1.

The client branch calls `submit(args[0], {name: "Nova", score: 100, points})` and matches both cases of the [award result](../examples/workspace/packages/players/src/lib.blast). The [shared request](../examples/workspace/apps/player-api/src/bonus.blast) gives `submit` a `Bonus` parameter. Change `points` in the braces to `pointz: points` and run `./blast check --frozen --package player-api examples/workspace`. The compiler [suggests the field](EDITOR.md#correct-a-field-name) before any connection. Change it back. Both ends use the same path. The server still checks every incoming body. The client decodes a `Player` on success and a `Rejection` for status 422. A missing score fails the read. Other unsuccessful statuses raise `http.status`.

Use `postJSON(url, value)` to submit data, `putJSON(url, value)` to replace a resource and `patchJSON(url, changes)` to send changes to a service that accepts partial JSON objects. Each call sets `Content-Type: application/json`, encodes the value and checks [what you can send](../tests/ui/json/post-private.blast). Use `fetch(url, method: "HEAD")` for headers or pass `method: "POST"`, `headers:` and `body:` for a text request. The client sets the host, connection, origin and body length where needed. It returns redirects to you.

The client accepts plain HTTP on `127.0.0.1`. Other local processes can listen there. Keep sensitive data out of plain HTTP. Each call uses one connection. `timeoutMs` defaults to 5000 and accepts 1 through 60000. The same deadline covers connection, sending and receiving. Use [parallel tasks](SYNTAX.md#collect-every-result) for concurrent calls.

Invalid options raise `http.request` or `http.limit` before connecting. A failed connection raises `BLAST_CONNECTION` and reaching `timeoutMs` raises `BLAST_TIMEOUT`. The [client checks](../tests/runtime/fetch.blast) cover failed requests, independent responses and typed bodies.

### Share a deadline across requests

Pass local HTTP URLs as arguments. This program prints status codes in input order. All requests share two seconds, including time spent waiting for one of the four workers.

```blast
import "std:async" { deadline }
import "std:http" { fetch }

const stop = deadline(2.s)

const statuses = await parallel(args, limit: 4, cancel: stop) do |url|
  return fetch(url, cancel: stop).status
end

printJSON(statuses)
```

Pass `cancel: stop` to both `parallel` and `fetch`. The group can skip queued work and each running call can wake up while waiting for a connection, handshake, write or reply. The same option works on `postJSON`, `putJSON`, `patchJSON`, the `std:https` functions and a shared HTTPS client. An operating system name lookup can still block until it returns.

Calling `stop.cancel()` raises `BLAST_CANCELLED` in a pending call. Expiry raises `BLAST_DEADLINE`. A stopped handle prevents a new connection. Once a request has been sent, the server can still finish it. Check the outcome before retrying a write.

## Read an HTTP reply

A `Reply` keeps the status, headers and body bytes together. Use `parseReply` for one complete HTTP/1.0 or HTTP/1.1 message.

```blast
import "std:bytes" { fromText }
import "std:http" { parseReply }

type Item
  name: text
end

const data = "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\n\r\n"
const reply = parseReply(fromText(data + `{"name":"tea"}`))
const item: Item = reply.requireOK().json()

print(item.name)
```

This prints `tea`. A status from 200 through 299 makes `reply.ok?` true. Other statuses let you inspect an error body. Call `requireOK()` to raise `http.status` instead. `reply.header("X-Tag")` returns the first value or `nil`. The `headers` table stores every value under a lowercase name.

Use `reply.body` for binary data, `reply.text()` for UTF-8 and `reply.json<T>()` for a [typed JSON value](FILES.md#read-a-typed-value). The JSON reader expects `application/json` or an `application/` subtype ending in `+json`. It raises `http.media` for other content types. The parser leaves content encodings such as gzip in the body.

Blast reads [fixed lengths, chunks and bodies ending at the connection close](https://www.rfc-editor.org/rfc/rfc9112.html#section-6.3). For a response to HEAD, pass `head: true`. The parser skips up to eight informational replies, validates chunk trailers separately and accepts ASCII header fields. It rejects protocol switches, conflicting lengths, repeated length fields and unsupported transfer encodings with `http.protocol`. An incomplete length or chunk raises `http.incomplete`.

`maxBytes` defaults to 8 MiB and accepts 0 through 64 MiB. The limit counts body bytes after removing chunk framing. Metadata has a separate 64 KiB budget with up to 128 fields per section and 8 KiB per line. Exceeding a limit raises `http.limit`. See the [reply checks](../tests/compiler/http.blast) and [split message tests](../library/http_wire.blast).

### Stream a reply

Use `stream` when a caller can work on the body as it arrives. It takes the same arguments as `fetch`. This example counts bytes without holding the whole body in memory.

```blast
import "std:http" { stream }

const reply = stream(args[0]).requireOK()

let size = 0

for part of reply
  size += part.length
end

print(size)
```

`stream` returns a `ReplyStream` once the final headers arrive. Inspect `status`, `ok?`, `header(name)` and `headers` before reading. On a failed status, `requireOK()` closes the stream and raises `http.status`. For TLS, use `stream` from `std:https` or `api.stream(url)` on a shared client.

Each `next()` returns up to 8,192 body bytes from the network or `nil` at the end. A fragment may split a UTF-8 character or a line. The parser removes HTTP chunk framing and checks `maxBytes` across the whole body. A short read, invalid trailer or later limit violation can still fail after a successful read. Finish the loop before treating the transfer as complete.

Copies share a position. After `break`, a second loop resumes at the next unread byte. Call `reply.close()` when done early. Reading to the end or encountering an error closes all copies. Concurrent reads take turns. Use `cancel:` to interrupt a pending network read. `closed?` reports the current state without waiting for a read.

To read a reply from another byte source, use `streamReply { input.chunk(8192) ?? fromText("") }` with a [file reader](FILES.md#read-a-stream) and `fromText` from `std:bytes`. The block returns empty bytes at end of input. An optional `onComplete:` function runs once after the parser accepts the whole message. An early close skips it. A custom source handles its own blocking operations.

To save the body to a new file, pass the reply's `next` method to [`writeChunks`](FILES.md#write-a-stream). The program prints the byte count. An interrupted response leaves no partial download at the requested path.

```blast
import "std:http" { stream }
import "std:streams" { writeChunks }

const reply = stream(args[0]).requireOK()

try
  print(writeChunks(args[1], reply.next))
finally
  reply.close()
end
```

### Read records as they arrive

For a JSON Lines feed, pick a record type and a batch size. This prints a list of readings for every 16 records, then one final list if any records remain.

```blast
import "std:http" { stream }

type Sample
  site: text
  delta: int
end

const reply = stream(args[0]).requireOK()

reply.jsonLines<Sample>(maxBytes: 8192).eachBatch(16) do |batch|
  printJSON(batch.map { |sample| sample.delta })
end
```

Use `reply.lines()` for plain text. Both readers handle UTF-8 characters and line endings split across chunks. They share the reply's position. After a line, `reply.next()` resumes at the first unread byte, including any bytes already received. A CR ends a line immediately. A following LF is part of that ending.

`stream(url, maxBytes: n)` limits the entire body. The limit on `lines` or `jsonLines` applies to each line and defaults to 1 MiB, excluding its LF, CRLF or CR. An overlong line or invalid UTF-8 closes the stream. A JSON decoding error consumes just that row. Catch the error to continue from the next row. Use `reply.jsonLines()` for values that can include JSON `null`. See [file streams](FILES.md#read-a-stream) for the shared reader operations.

### Read a CSV or TSV reply

Use the same [record type and column rules](FILES.md#stream-csv-and-tsv) as a file. This example totals stock changes without collecting the rows.

```blast
import "std:http" { stream }

type Change
  label: text
  count: int
end

const reply = stream(args[0]).requireOK()
const changes = reply.records<Change>()
const total = changes.sum { |change| change.count }

print(total)
```

`records<Change>()` reads the header and uses the response's `Content-Type`. It accepts `text/csv` and `text/tab-separated-values` with optional parameters. A missing or unrecognized type raises `http.media` before consuming a row. If you know the format, use `reply.csvRows().records<Change>()` or `reply.tsvRows().records<Change>()` directly. For data without a header, iterate `reply.csvRows()` or `reply.tsvRows()` to get a list of cells for each row.

Quoted fields can span lines and HTTP chunks. The default 1 MiB limit applies to a complete logical row, including the header. Set it with `reply.records<Change>(rowLimit: n)` or `reply.csvRows(maxBytes: n)`. The body limit on `stream` still applies. The same methods work with [HTTPS](#call-a-service-over-tls).

## Require client certificates

For two local programs that need to authenticate each other, use `serveTLS` with a server certificate chain, a matching private key and a separate set of trusted client issuers. Pass paths to PEM files kept outside the project. The key loader accepts an unencrypted key and never prompts for a password. Restrict file access to the server account.

```blast
import "std:http" { Server, json }
import "std:tls" { mutualTLS }

type Route
  path: text
end

const identity = mutualTLS(args[0], args[1], args[2])
const server = Server(port: 0, maxRequests: 10, timeoutMs: 2000)

server.serveTLS(identity) { |request| json(Route(path: request.path)) }
```

The server prints a URL such as `https://127.0.0.1:54321/`. The client must verify the server's issuer and IP address. Put `127.0.0.1` in the server certificate's IP subject alternative names. Configure the client with its own certificate and private key. Send the exact HTTPS origin for POST requests.

The [TLS provider](../library/identities.blast) requires OpenSSL 3 or later and a minimum of TLS 1.3. It uses [peer verification](https://docs.openssl.org/3.0/man3/SSL_CTX_set_verify/) and an [explicit trust store](https://docs.openssl.org/3.0/man3/SSL_CTX_load_verify_locations/) for client certificates. A missing key, mismatched pair or unreadable trust store raises `BLAST_TLS` before the server listens. A failed [handshake](../library/sessions.blast) never reaches the handler. Missing provider support stops the build.

Choose a dedicated client issuer. Every accepted client has the same access. This interface has no per-user permissions, revocation service or certificate reload. Restart with a fresh context to change identities or trust. Both entry points bind only to IPv4 loopback and support the same [concurrency settings](#handle-overlapping-requests). Keep public service traffic off these listeners.

The handshake and request share one read deadline. The write has its own deadline. Handler computation has no deadline. A failed handshake or an empty connection does not count toward `maxRequests`. Completed HTTP requests, including HTTP errors and timeouts after authentication, count toward it. The request limit does not rate-limit connections.

## Call a service over TLS

The [HTTPS client](../library/https.blast) checks the server's certificate chain and [subject alternative names](https://docs.openssl.org/3.0/man3/X509_VERIFY_PARAM_set_flags/) before sending a request. Use it with the server above. Pass its printed URL, the file of trusted server issuers, the client certificate chain and the matching private key path in that order.

```blast
import "std:https" { client }

type Route
  path: text
end

const api = client(ca: args[1], certificate: args[2], privateKey: args[3])
const route: Route = api.fetch(args[0] + "items").requireOK().json()

print(route.path)
```

This prints `/items`. A `Client` shares the loaded trust settings and identity between calls. Each request gets a new connection. When a service accepts requests without a client certificate, use `client(ca: path)` or import `fetch`, `postJSON`, `putJSON` and `patchJSON` directly from `std:https`. Omitting `ca` selects [OpenSSL's default trust paths](https://docs.openssl.org/3.0/man3/SSL_CTX_load_verify_locations/). An explicit file replaces those defaults.

Use an ASCII DNS name, a dotted IPv4 address or a bracketed IPv6 address such as `https://[::1]:8443/`. Port 443 is the default. The certificate must match the original name or IP address even when the system returns several addresses. Use the printed address for Blast servers. A POST to `127.0.0.1` includes the local origin. The client requires TLS 1.3 or later and uses the [reply limits and redirect rules](#call-a-local-service) of `std:http`.

Choose service URLs in your application. A user-supplied destination can point to local or private services. Check where you send request data and client identities.

The [resolver](../library/peers.blast) uses the operating system and raises `BLAST_RESOLVE` if it finds no usable addresses. Resolution counts toward `timeoutMs`. A blocking system lookup can outlast the deadline. The client checks the time again before connecting. It tries up to 32 addresses in order, sharing the remaining time between them. Once connected it attempts one handshake and sends at most one request.

An invalid identity or trust file raises `BLAST_TLS`. A failed server identity check raises `BLAST_TLS_PEER`. A server can reject a client certificate after the client starts sending, which can surface as `BLAST_CONNECTION`. A failed request may already have reached the server. Check whether it is safe to retry.

## Verify the behavior

```sh
/bin/sh tests/check-store.sh
/bin/sh tests/check-http.sh
/bin/sh tests/check-tls.sh
/bin/sh tests/check-board.sh
```

The [store checks](../tests/check-store.sh) exercise simultaneous creation, conflicting replacements, malformed input and failed updates. The [server checks](../tests/check-http.sh) and [board checks](../tests/check-board.sh) use curl for live requests when it is installed. They report skipped requests if the client is unavailable.

The [mutual TLS check](../tests/check-tls.sh) generates short-lived identities in a private temporary directory and runs a [verifying client](https://docs.openssl.org/3.0/man1/openssl-s_client/) against the server. It exercises both sides of the header and body limits, an incomplete request, an untrusted client, an absent certificate, the protocol minimum and recovery after an error. Use `--portable` to repeat it through generated C or `--sanitize` to add address and undefined-behavior checks.
