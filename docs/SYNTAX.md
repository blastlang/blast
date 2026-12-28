# Writing Blast

[Run the examples](../README.md#what-works-together) · [Workspaces](WORKSPACES.md) · [Tests](TESTING.md)

Start a program with `print("Hello, World!");`. A single file needs no entry function or package manifest. Use a semicolon after each simple statement and `end` to close a block.

## Functions and loops

```blast
func lapLabel(driver: string, lap: int): string
  return `${driver} · lap ${lap}`;
end

3.times do |i|
  print(lapLabel("Nova", i + 1));
end
```

The block receives `0`, `1` and `2`. Backtick strings interpolate expressions inside `${…}`. Use `const` for a binding you will keep and `let` when you need to update it. Use `of` to walk the values of a list and `in` to walk its indexes.

```blast
const laps = [73, 75, 77];
let total = 0;
for (const seconds of laps)
  total += seconds;
end
print(total);
for (const i in laps)
  print(`Lap ${i + 1} took ${laps[i]} s`);
end
```

The first loop prints a total of `225` after all three entries. The second loop labels each lap.

## Comments

Use `//` for the rest of a line. Use `/* … */` between tokens or across as many lines as you like.

```blast
/*
  Practice laps count toward distance.
  Only timed laps count toward the leaderboard.
*/
const total = 12;
print(total - /* practice */ 2); // 10
```

Like JavaScript, the first `*/` closes the comment. Block comments do not nest. In a string or the text of a backtick template, the delimiters are ordinary characters. Inside `${…}` you can comment an expression again. See the [runnable example](../tests/compiler/comments.blast).

## A player, a preview and an undo

Try a bonus on a copy, then restore the original score.

```blast
type Player
  name: string;
  score: int = 0;

  func label(): string
    return `${this.name} · ${this.score}`;
  end

  mut func award(points: int)
    this.score += points;
  end
end

const player = Player(name: "Nova", score: 100);
let preview = player;

mut preview.award(400);

console.log(player.label());  // Nova · 100
console.log(preview.label()); // Nova · 500

preview = player;
console.log(preview.label()); // Nova · 100
```

Use `./blast examples/player.blast` and `./blast test examples/player.blast`. A named `type` groups fields and methods. Fields without a default are required. `Player(name: "Nova")` starts at zero. A plain `func` can read `this`. A `mut func` can change it. Call a mutating method with `mut preview.award(400);`. A direct assignment like `preview.score = 500;` already makes the write visible.

In the current runner, assigning a record or list makes an independent value, including nested lists. That can cost a full copy. A normal argument sees the value it had at the call. `move(mut p, p.x);` saves the old coordinate before `move` can change it. Two writes to different fields can coexist, as in `swap(mut p.x, mut p.y);`. Passing both `mut p` and `mut p.x` to one call fails before the program runs.

The [current checker](../compiler/src/check/symbols.blast) accepts named records, required fields, scalar literal defaults, typed object literals and positional function arguments. A mutating call stands alone as a statement. During `for (mut item of inventory.items)` the body can change the item and cannot otherwise access `inventory`. Recursive record layouts, direct indexed writes and named arguments to ordinary functions remain open. Compare the [record tests](../tests/compiler/records.blast) with the rejected [overlapping writes](../tests/ui/borrow/parent-and-field.blast) and their [diagnostic](../tests/ui/borrow/parent-and-field.stderr).

## Async calls

In the [file comparison example](../examples/async.blast), two reads can make progress at the same time. Each result goes to the name that matches its position in the call.

```blast
import { readText } from "std:io";
import { byteLength } from "std:text";

async func fileSize(path: string): int
  return byteLength(readText(path));
end

const [before, after] = await parallel(fileSize(args[0]), fileSize(args[1]));
print(`${after - before} bytes`);
```

Use `await` in a script, a test or an `async func`. A direct `await fileSize(path)` runs on the calling thread. An async function takes ordinary values. To change a record, edit a copy and return it. `mut` parameters and async methods are unsupported.

- With `const [a, b] = await parallel(first(), second());`, each name gets its own type. Use `let` to make the bindings writable.
- With `const sizes = await parallel(fileSize(a), fileSize(b));`, both results have the same type and `sizes` is an `int[]`. Use separate bindings for list results.
- Use `await parallel(save(a), save(b));` when all calls return `void`. The next statement runs after all calls finish successfully.

Arguments are evaluated left to right before dispatch. The [thread scheduler](../library/llvm/threads.ll) limits concurrency. Never make one operation depend on a sibling starting. Nested groups run locally. A runtime failure ends the process and reports the failing item and its call site. `check --json` may offer a type-checked repair for a missing `await`.

## Parallel loops

The native compiler runs [this loop](../examples/parallel.blast) using CPU threads. Each worker can write its own elements. The compiler rejects growing the list, editing a captured value or touching the borrowed list through its owner. The next statement runs after the workers join. See [how workers share values](ARCHITECTURE.md#values-and-exclusive-changes).

```blast
let scores = [100, 250];
parallel for (mut score of scores)
  score += 10;
end
print(scores[0]);
print(scores[1]);
```

The program prints `110` and `260`. The [roster example](../examples/parallel.blast) uses the same loop on records and tests that the saved roster stays unchanged.

## Check an edit

```sh
./blast tokens examples/scoring.blast
./blast check examples/scoring.blast
printf 'let score = 100' | ./blast check --json -
```

The last command exits with status 1. It suggests inserting a semicolon at offset 15. The proposed edit has passed a second type check. The JSON range uses zero-based UTF-16 offsets with an exclusive end. Display lines and columns count from one. The checker leaves the original file untouched.
