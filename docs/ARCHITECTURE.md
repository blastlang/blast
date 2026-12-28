# How the native compiler works

[Compiler map](../compiler/README.md) · [Build the compiler](BOOTSTRAP.md) · [Try a program](NATIVE.md) · [Check a change](../CONTRIBUTING.md)

## The compiler today

Start with [motion.blast](../examples/motion.blast). The expression `108.kmh / 120.hz` goes through each of these stages when you build it.

| Stage | Work performed | Implementation |
|---|---|---|
| Load | Resolve manifests, imports and file boundaries, then compute a source digest | [Projects](../compiler/src/project/workspace.blast), [modules](../compiler/src/project/modules.blast) and [compiler driver](../compiler/src/driver/compile.blast) |
| Scan | Recognize numbers, unit names, operators and source positions | [Lexer](../compiler/src/syntax/lexer.blast) |
| Declare | Collect exported names, record layouts, signatures and module bindings | [Symbols](../compiler/src/check/symbols.blast) |
| Parse and check | Group operands by precedence and derive `Length` from `Speed / Frequency` | [Expressions](../compiler/src/lower/expressions.blast), [statements](../compiler/src/lower/statements.blast) and [numeric rules](../compiler/src/check/numbers.blast) |
| Generate | Emit LLVM IR, checked arithmetic and source information for failures | [Emitter](../compiler/src/lower/hosted.blast), [arithmetic](../compiler/src/ir/arithmetic.blast) and [IR helpers](../compiler/src/ir/builder.blast) |
| Compile and link | Run LLVM through `clang -x ir`. Use a development build for `run` and an optimized file for `build` | [Driver](../bootstrap/driver.sh) |
| Execute | Calculate the distance, print `0.25 m` and preserve Blast frames on failure | [Runtime](../library/core.blast) and [exact arithmetic](../library/llvm/exact.ll) |

The [native compiler](BOOTSTRAP.md) checks the same source language for `check`, `test`, `run` and `build`. Parsing, type checks and lowering share a pass over each function body. The driver combines [LLVM IR](https://llvm.org/docs/LangRef.html) with runtime modules and uses the [Clang driver](https://clang.llvm.org/docs/Toolchain.html) to select the platform backend and linker. A [bounded function](BOUNDED.md) uses a smaller profile and a caller-supplied destination. The [bootstrap checks](BOOTSTRAP.md) compare three successive generations. Independent input and output fixtures test what those compilers actually do.

Try changing just the operator. Both expressions parse. The second command should stop at the plus sign during type checking.

```sh
echo 'print(108.kmh / 120.hz);' | ./blast -
echo 'print(108.kmh + 120.hz);' | ./blast check --json -
```

The [diagnostic test](../tests/ui/units/speed-plus-frequency.blast) pairs this invalid expression with its [expected error](../tests/ui/units/speed-plus-frequency.stderr). See [how to add a case](../tests/README.md#add-a-diagnostic-case).

## Source boundaries

| Directory | Responsibility | Dependency rule |
|---|---|---|
| [compiler](../compiler) | Parse, check and lower the language, including workspace resolution | Rebuild the compiler from the previous native generation |
| [library](../library/README.md) | Implement standard functions, runtime values and the platform ABI | Keep type signatures in [builtins.blast](../compiler/src/check/builtins.blast) consistent with definitions |
| [bootstrap](../bootstrap) and [blast](../blast) | Select commands, supervise tests, invoke LLVM and verify the seed | Leave language rules in Blast |
| [tests](../tests) and [bench](../bench) | Check behavior and track performance | Keep expected outputs independent of the implementation under test |
| [examples](../examples) | Small runnable programs and workspaces | Use implemented features |
| [tools](../tools) | Developer programs written in Blast | Exercise the same library that application authors use |
| [docs](.) | Usage and implementation guides | Run the examples and check links with `./blast tools/guides.blast` |
| `out/` | Generated executables and run cache | Regenerate it from the source tree |

## Values and exclusive changes

The [record checker](../compiler/src/check/symbols.blast) registers declarations before validating their layouts. The [value runtime](../library/llvm/values.ll) uses deterministic ownership counts and copy-on-write storage for nested values. Copies may share storage until the program edits one of them. Check the original, the edited copy and an undo whenever this code changes.

The [call checker](../compiler/src/lower/expressions.blast) treats a writable argument as a local followed by a path of known fields. Two writes overlap when they share a root and one path is a prefix of the other. A normal argument that could observe a change through another parameter gets a snapshot before the call. The checker currently limits mutable calls to statements and protects the owner of a list during in-place iteration. The compiler lowers `parallel for` to a [native worker function](../compiler/src/lower/statements.blast). Workers can edit their own element. Captured values are read-only. The [thread runtime](../library/llvm/threads.ll) joins workers before the next statement.

The [task emitter](../compiler/src/ir/tasks.blast) lowers `await parallel(...)` to the same scheduler. All argument expressions finish before dispatch. The parent owns temporary arguments through the join. A worker stores its result in a distinct slot, and the caller takes ownership in source order. Small groups share at most 64 words of scratch space per function activation. Larger groups use a temporary managed buffer. A homogeneous result list receives values directly. Nested dispatch stays on the current worker. Each child carries the original call site for diagnostics. A worker cannot declare the whole process successful with `exit(0)`.

A direct `await` is an ordinary call after type checking. There are no detached tasks or suspended stack frames.
