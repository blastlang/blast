# Editing Blast

Run `./blast check --frozen compiler` once from the checkout. Give your editor the absolute path to the `blast` launcher followed by the argument `lsp`. Associate `*.blast` with the language ID `blast`. A project can use `dependencies.toml` or `.git` as a root marker. You can also edit a standalone script.

The editor starts the [language server](../compiler/src/driver/editor.blast) and speaks to it over standard input and output. Checking a file reads its imports and uses unsaved buffers in the same session. It never runs the program, writes your edits or listens on a network port.

## Try it

1. Open [orders.blast](../examples/orders.blast). Hover over a name, jump to its definition or open the document outline.
2. Type `.` after a value and ask for completion. Records offer accessible fields and methods. Try `?.` to explore an optional value. On an integer or decimal, choose a [unit](SYNTAX.md#text-and-numbers) such as `ms`. Hover over the unit to see the resulting type.
3. At the top of a script, type `import "std:files" readJ` and ask for completion. Choose `readJSON`. The result is `import "std:files" { readJSON }`. Inside braces, the list contains only named exports.
4. Open [the board entry point](../examples/board/src/main.blast). Jump from `startServer` to the [default function](../examples/board/src/web.blast). After a path, completion suggests the default under its original name. You can [choose any available local name](SYNTAX.md#modules-and-comments).
5. Change a field name and look at the diagnostic. A suggested replacement appears as a quick fix only when the compiler can check the corrected buffer. Undo the edit to clear the error.
6. Run the editor's format command to see the same layout as `./blast fmt`. The editor decides when to save it.

Hover over a standard import or a call to see the parameter names. For example, `clamp` takes `value`, `min` and `max`. Hovering over `max` in `clamp(105, min: 0, max: 100)` shows the concrete type `int`. Import completion uses the same [standard signatures](../compiler/src/project/builtins.blast).

When you write `Point(east.y, west.x)`, signature help highlights `y` first and `x` second. Type `east.` inside the call to see its members. An explicit label like `x: east.y` selects `x`.

### Complete a local name

```blast
func order(line: text)
  if const [name, raw] = line.splitOnce("="), count = int.parse(raw) when count > 0
    printJSON({name, count})
  end
end

order("tea=3")
```

This prints `{"name":"tea","count":3}`. In the `when` condition, shorten `count` to `cou` and request completion. The suggestion shows `count: int`. Selecting it repairs the whole word, even with the cursor in the middle. Try the same edit in `printJSON`.

Start a name with at least one character. Blast uses the parameters, captures and locals available at that position. A checked optional can show its more specific type. After `end`, the names from the condition disappear. [The editor tests](../tests/oracles/editor.blast) apply these edits and check the changed source.

### Correct a field name

In a record literal, constructor, enum case or `with` update, a misspelled field can offer a correction. The compiler considers unused fields visible to the caller. If two names fit, it leaves the choice to you. A repeated field has its own diagnostic.

```blast
type Bonus
  points: int
end

const pointz = 7
const points = 99

print(Bonus(points: pointz).points)
```

Change `Bonus(points: pointz)` to `Bonus(pointz)`. The quick fix restores `points: pointz` so the result stays `7`. Replacing the whole shorthand with `points` would read the other local and print `99`. A fix is offered only when the corrected program type checks.

Try `Bonus(3 + 4)`. The only available field is `points`, so the editor can insert `points: ` without replacing the expression. The same rule works in a [record update](SYNTAX.md#update-a-record) or an enum case. When several unused fields are visible, the diagnostic lists the choices and leaves the value alone.

A [field path](SYNTAX.md#records-and-methods) supplies its last name. When a model changes, you may still need the old name on the wire.

```blast
type TaskEdit
  title: text
  priority: int
end

const task = {summary: "Ship", priority: 3}

printJSON(TaskEdit(title: task.summary, task.priority))
```

This prints `{"title":"Ship","priority":3}`. Remove `title: ` to try the fix. The compiler highlights `summary`. The later argument already supplies `priority`, so the editor can put `title: ` before `task.summary` and preserve the expression. If you remove the second argument too, two fields are available and the editor leaves the choice to you.

### Correct a comparison

Blast uses `===` for equality and `!==` for inequality. In the following example, change `===` to `==`. The editor highlights just the operator and offers to restore `===`.

```blast
printJSON([1, 2].select { |n| n === 1 })
```

The result is `[1]`. If you also change `1` on the right to `"1"`, replacing the operator would compare an integer with text. The editor keeps the diagnostic and withholds the quick fix.

### Return the result of a block

A [block with statements](SYNTAX.md#blocks-with-statements) uses `return` to supply a value. This one produces `[2,4]`.

```blast
const scores = [1, 2].map do |n|
  return n * 2
end

printJSON(scores)
```

Remove `return`. The editor points to `n` and offers to put the keyword back. It checks the whole edited program first. If you also misspell `scores` in the last line, the diagnostic stays and the edit is withheld. The same check can catch a missing return in a function. The editor skips loops and `finally` clauses, where adding a return could change which work runs.

A brace block returns its one expression. If you write `{ |n| return n * 2 }`, the editor can remove the extra `return`. If you add a [local binding inside braces](../tests/ui/blocks/brace-statements.blast), Blast highlights the first statement. For this example the repair changes the delimiters and returns the last expression.

```blast
const fees = [1, 2].map do |n|
  const twice = n * 2

  return twice + 1
end

printJSON(fees)
```

This prints `[3,5]`. The edit leaves comments and string contents intact. The editor offers it only when the edited source passes the checker.

### Locate a type error

Try changing the return type here from `Measure<int>` to `Measure<bool>`.

```blast
type Measure<T: Number>
  value: T
end

func row(tag: text = "🚀"): Measure<int>
  return Measure(value: 1)
end

print(row().value)
```

The editor highlights `bool` because it fails the `Number` constraint. Replace it with `int` to clear the error. You can also see this in a [callback result](../tests/ui/type-sites/callback-result.blast) or the [second argument of a generic call](../tests/ui/type-sites/explicit-second.blast).

### Tell a property from a method

```blast
import "std:collections" { stack }

const jobs = ["compile", "test"]
const pending = stack(jobs)

print(jobs.length)
print(pending.length())
```

Both lines print `2`. Add parentheses to the list property or remove them from the stack method. Try each change separately. The editor can correct the call in either direction. It keeps comments inside parentheses and leaves the decision to you if the method needs an argument, `mut` or `await`.

### Follow an error through an import

Open the [time-trial app](../examples/workspace/apps/time-trial/src/main.blast), then open the [player rules](../examples/workspace/packages/players/src/lib.blast). In the player buffer, add a `pending` case to `Award`. Add `pending => nil` to the match in `player()`. Leave the changes unsaved.

The player rules now check. In the time-trial app the editor marks `"./season"`. The message identifies [the season file](../examples/workspace/apps/time-trial/src/season.blast) and the position of the match that needs a new case. Editors supporting related diagnostic locations can jump there. Undo both changes or close the player buffer without saving to clear the error.

Once Blast has read the imports, it marks a direct import when possible. Otherwise it marks the first import that leads to the failing source. Even an unfinished string in another file can stop the compiler before it knows every import. In that case the editor marks the path it was following when it found the error. A failure with no known source path can still appear at the start of the document. Only a local error can offer a quick fix in that document.

## See errors in separate functions

Open the [player API](../examples/workspace/apps/player-api/src/main.blast) with the same unsaved `pending` edit. Both the server and its command-line client need a new `match` case. The editor marks each match in one update. A new buffer version replaces the previous diagnostics, including when the list becomes empty.

After reading the declarations, Blast reports the first type or name error in each independent function, method, test or top-level script body. It stops after eight errors in the first failing file. Fix those errors to see the next ones. A syntax or declaration error can prevent checking the bodies. The editor offers a quick fix only if the complete edited program checks.

## Find references

Select a function, type, field, parameter or local name and ask the editor for references. The language server compares [resolved declarations](../compiler/src/driver/occurrences.blast). Import aliases lead to the same declaration, and two functions can use the same local name independently. The editor highlights occurrences in the current file.

Try `qualifies` in the [racing package](../examples/workspace/packages/racing/src/lib.blast). With just that file open, Find References includes calls through `isFast` in the [command-line app](../examples/workspace/apps/race-cli/src/main.blast) and the original name in the [trial package](../examples/workspace/packages/trial/src/lib.blast). Edit the alias without saving and search again. The results follow the edited buffer.

Find References checks open files and follows [local package entry points and imports](../compiler/src/driver/search.blast) in the current workspace. It lists each location once. Closed files outside those graphs, standard library internals and vendored sources are outside this search. Open a standalone caller to include it. A package that fails to check can leave gaps in the results. Other checked packages still contribute their references.

## Rename a local

Select a local name in a checked file and run Rename. The editor can preview the range before you choose a name. Blast checks the proposed buffer again and compares the locations that refer to the new binding. A change that captures another name or leaves a use behind is rejected.

For example, rename `amount` to `price` inside this function.

```blast
func report(cost: int)
  const amount = cost + 1

  printJSON({amount, total: amount + 9})
end

report(5)
```

The declaration becomes `const price = cost + 1`. The output line becomes `printJSON({amount: price, total: price + 9})`, keeping the key `amount`. Record construction and destructuring use the same rule. In `const {amount} = sale`, renaming the local yields `const {amount: price} = sale`.

Local variables, loop bindings and block parameters can be renamed within one document. The editor applies the [checked edit](../compiler/src/driver/rename.blast) and decides when to save it.

## Rename an exported function

In the [racing package](../examples/workspace/packages/racing/src/lib.blast), place the cursor on `qualifies` and rename it to `meetsCutoff`. Preview the changes in three files. The declaration and its test change together. The [trial package](../examples/workspace/packages/trial/src/lib.blast) updates its import and call. In the [CLI](../examples/workspace/apps/race-cli/src/main.blast), only the import changes to `meetsCutoff as isFast`. Its callers keep using `isFast`.

Start at the declaration, at a call in the trial package or on `qualifies` in the CLI import. Selecting `isFast` leaves the public function alone. You can start from a caller even with the declaration file closed.

The server checks the local packages and their imports with your open buffers, applies the proposed edits in memory, then checks which calls and function values resolve to the renamed declaration. A conflicting name can compile and still redirect a call. If a binding changes, a package fails to check or the declaration file has changed on disk since the caller was checked, the server withholds the edit. Save the caller to refresh its dependencies.

This works for named, top-level function exports in a package, including predicates ending in `?`. The command leaves import aliases, default exports, methods, fields and parameter labels alone. Closed files outside the package graph and consumers in other projects need a separate migration. See the [workspace tests](../tests/oracles/editor.blast).

## Rename an exported type

In the same [racing package](../examples/workspace/packages/racing/src/lib.blast), rename `Lap` to `TimedLap`. The declaration, the parameter of `qualifies` and the constructor in its test all change. The [CLI](../examples/workspace/apps/race-cli/src/main.blast) and [time trial](../examples/workspace/packages/trial/src/lib.blast) update their imports and constructors. Preview eight edits in three files.

The editor follows named exports of records, enums, interfaces and type aliases. It preserves optional suffixes, so `Lap?` becomes `TimedLap?`. With an explicit import alias such as `Lap as Entry`, only the imported name changes. In `Lap as Entry`, select `Lap` to rename the export. The editor also recognizes `Lap` in an unaliased constructor call.

Find References distinguishes a type parameter from its constraint. For `T: Rated`, selecting `T` shows uses of that parameter in its declaration. Renaming the exported interface `Rated` updates the constraint and leaves `T` alone.

## Rename an exported constant

Rename `gateMeters` in the [trial package](../examples/workspace/packages/trial/src/lib.blast) to `gateSpacing`. You can start at the import or any unaliased use in [the driving code](../examples/workspace/apps/time-trial/src/drive.blast). The editor updates references in formulas and default arguments as well as ordinary expressions.

With `printJSON({gateMeters})`, the same edit gives `printJSON({gateMeters: gateSpacing})`. This preserves the key that a reader expects. Shorthand record fields keep their original names too. A local or function parameter with the old spelling keeps its own uses.

## Inside a call

Try this in a new file.

```blast
import "std:math" { clamp }

const score = clamp(105, max: 100, min: 0)

print(score)
```

Delete `max: 100` and leave the commas. Type `ma` and ask for completion. Choose `max` to insert `max: `, then type `100`. The editor skips `value` because you already gave it `105`. It skips `min` because the label appears later in the call. Editing an existing label replaces the name and keeps the colon.

The server offers [signature help](https://github.com/microsoft/language-server-protocol/blob/gh-pages/_specifications/lsp/3.17/language/signatureHelp.md) at `(`, `,` and `:`. The highlight follows the innermost call and the parameter you are editing, even if you reorder arguments. Try `.split()` on a string to see both forms, or `.map()` on a list to see which arguments a callback can take.

Functions, methods and record constructors use the declarations in your open files. A writable parameter such as `mut dest: text` completes to `dest: mut `. A function value like `(int) => int` carries types only, so it offers no labels. If the compiler cannot resolve the call, the editor leaves the suggestions empty.

## Neovim

Add this to your Lua configuration on a version supporting [`vim.lsp.config`](https://neovim.io/doc/user/lsp/). Replace `/absolute/path/to/blast` with the launcher.

```lua
vim.filetype.add({ extension = { blast = "blast" } })

vim.lsp.config("blast", {
  cmd = { "/absolute/path/to/blast", "lsp" },
  filetypes = { "blast" },
  root_markers = { "dependencies.toml", ".git" },
})

vim.lsp.enable("blast")
```

## Helix

Add this entry to [`languages.toml`](https://docs.helix-editor.com/languages.html) and replace the command path. Use `:lsp-restart` after updating the compiler.

```toml
[language-server.blast]
command = "/absolute/path/to/blast"
args = ["lsp"]

[[language]]
name = "blast"
scope = "source.blast"
file-types = ["blast"]
roots = ["dependencies.toml", ".git"]
language-servers = ["blast"]
comment-token = "//"
indent = { tab-width = 2, unit = "  " }
```

## Pick up external edits

Open the [race CLI](../examples/workspace/apps/race-cli/src/main.blast) and leave the [racing package](../examples/workspace/packages/racing/src/lib.blast) closed. Add a blank line above `Lap` in the package from a second editor. Go to Definition on the CLI constructor should land on the new line.

Blast asks clients with [dynamic file watching](https://microsoft.github.io/language-server-protocol/specifications/lsp/3.17/specification/#workspace_didChangeWatchedFiles) to report changes to `*.blast`, `dependencies.toml` and `dependencies.lock`. A batch of changes refreshes each affected open file once. A deleted import gets a diagnostic. Restoring the file clears the diagnostic when the import checks again.

Unsaved buffers take precedence over files on disk. If your editor cannot report external changes, save the caller or reopen it to refresh its imports.

## Behavior and limits

- Opening, editing, saving or closing a file also refreshes affected open importers. Close an unsaved dependency to return to its version on disk.
- Leave a call unfinished inside a top-level function and try jumping to a name above it. For an unfinished statement, signature or missing `end`, the server tries to check the rest of the current buffers in memory. Hover, definitions and the outline can keep working for the parts that still check. The original diagnostic stays visible. These temporary edits never appear as quick fixes or enter a build.
- If the remaining code fails to check, navigation clears until the next edit. The server never falls back to positions from an older buffer. Completion can still work at a trailing dot if the compiler can resolve the receiver.
- The client can send full text or incremental edits. Positions count UTF-16 code units. A character like 🚀 occupies two units. The server ignores out-of-date edits.
- The [transport](../compiler/src/driver/protocol.blast) uses [JSON-RPC](https://www.jsonrpc.org/specification) with [Language Server Protocol framing](https://microsoft.github.io/language-server-protocol/specifications/lsp/3.17/specification/). `Content-Length` counts UTF-8 bytes. The input limits are 8 KiB for the header and 16 MiB for the body.
- File notifications come from the editor. The server does not poll the filesystem or provide a debugger.

Run `/bin/sh tests/check-editor.sh` to exercise a complete session without installing an editor.
