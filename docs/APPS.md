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
| `serve [port]` | Serve the browser view and the `/board.json` export on loopback. |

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

Two writers may read the same version. `update` retries a conflicting edit against the newer snapshot, with up to 64 attempts. Keep the transformation free of external effects. Send a receipt or print a confirmation after the call returns. For a browser form tied to a particular revision, use `compareAndSet(expected, replacement)`. It returns `false` on a conflict so the caller can ask the user to reload.

A store rewrites a complete JSON file. Cooperating writers on the same machine publish a finished replacement in the same directory. Use a directory you control and regular files on a local filesystem. Independent editors do not participate in the write protocol. Use [local transactions and migrations](DATABASE.md) to keep a schema and related records together. Cross-machine writes, large queries and transactions across multiple files require a database designed for those workloads.

## Handle a request

This program serves JSON at the address it prints. Visiting `/?name=Nova` yields `{"message":"Hello, Nova!"}`.

```blast
import "std:http" { Request, Response, json, serve }

type Greeting
  message: text
end

func greet(request: Request): Response
  const name = request.query.getOr("name", "World")

  return json(Greeting(message: `Hello, ${name}!`))
end

serve(0, greet)
```

A handler can be a named function or a [closure](SYNTAX.md#functions-as-values). The board passes its store to a closure and reads the current value on each request.

| Operation | Contract |
|---|---|
| `serve(port, handler)` | Accept one request at a time on `127.0.0.1`. Print the bound URL before accepting. |
| `Server(port: 0, maxRequests: 3, timeoutMs: 1500).serve(handler)` | Bound the number of requests and each read or write deadline. Defaults are unlimited requests and 5,000 milliseconds. |
| `request.method`, `request.path`, `request.query`, `request.body` | Read the method, raw path, decoded query table and UTF-8 body. The path excludes the query. |
| `request.header("Content-Type")` | Look up an optional header ignoring ASCII case. |
| `request.form()` | Read a URL-encoded form. Duplicate field names and invalid escapes are errors. |
| `plain(text)`, `html(markup)`, `json(value)` | Produce a response with the corresponding media type. Use `escapeHTML` for untrusted text and quoted attribute values inside HTML. |
| `redirect("/path")` | Return a 303 redirect to a path on this server. |
| `response.withStatus(404)` | Return a copy with another HTTP status. |

The [local server](../library/http.blast) accepts a subset of [HTTP/1.1](https://www.rfc-editor.org/rfc/rfc9112.html) for local tools. It accepts GET, HEAD and POST, closes each connection after one request, limits headers to 16 KiB and the body to 64 KiB, and rejects transfer encodings and repeated headers. A POST requires a content length and an [Origin](https://developer.mozilla.org/en-US/docs/Web/HTTP/Reference/Headers/Origin) matching the printed address. The handler should keep GET and HEAD read-only. `std:url` supplies [URL components and form fields](../library/url.blast) with strict UTF-8 decoding.

Other local processes can connect. There is no user authentication or TLS. Keep this service on loopback, away from public proxies and sensitive data. For a failing handler the client receives a generic 500 response. The process reports the error code on standard error.

## Verify the behavior

```sh
/bin/sh tests/check-store.sh
/bin/sh tests/check-http.sh
/bin/sh tests/check-board.sh
```

The [store checks](../tests/check-store.sh) exercise simultaneous creation, conflicting replacements, malformed input and failed updates. The [server checks](../tests/check-http.sh) and [board checks](../tests/check-board.sh) use curl for live requests when it is installed. They report skipped requests if the client is unavailable.
