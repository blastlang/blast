# Blast compiler

[Follow an expression](../docs/ARCHITECTURE.md) · [Rebuild from the seed](../docs/BOOTSTRAP.md) · [Choose a test](../tests/README.md)

Start at [main.blast](src/main.blast). It interprets the command and selects a project. [compile.blast](src/driver/compile.blast) loads the sources, collects declarations and selects the output. Parsing, type checking and lowering share a walk over each function body. The [verifier](src/ir/verify.blast) checks the intermediate representation before and after [simplification](src/ir/simplify.blast).

## Where to make a change

Each row can import its own modules, the rows above it and the standard library. The order describes dependencies. A compilation starts at the entry point and calls into those layers as needed.

| Directory | Responsibility | Focused check from the repository root |
|---|---|---|
| [syntax](src/syntax) | [Tokens](src/syntax/lexer.blast), [cursor operations](src/syntax/cursor.blast) and [diagnostic locations](src/syntax/diagnostics.blast) | `./blast tokens tests/compiler/comments.blast` |
| [project](src/project) | [Manifests](src/project/manifest.blast), [workspaces](src/project/workspace.blast), [source input](src/project/input.blast), [imports](src/project/modules.blast) and [standard signatures](src/project/builtins.blast) | `/bin/sh tests/check-workspace.sh` |
| [check](src/check) | [Declarations](src/check/declarations.blast), [type aliases and defaults](src/check/defaults.blast), [generic types](src/check/instances.blast), [presence analysis](src/check/presence.blast), [units](src/check/numbers.blast) and [hints](src/check/hints.blast) | `/bin/sh tests/check-ui.sh` and `/bin/sh tests/check-language.sh` |
| [ir](src/ir) | [Instruction builder](src/ir/builder.blast), [arithmetic](src/ir/arithmetic.blast) and [task dispatch](src/ir/tasks.blast) | `./blast emit examples/motion.blast` |
| [codegen](src/codegen) | [Register allocation](src/codegen/allocation.blast), [Arm64](src/codegen/arm.blast) and [x86-64](src/codegen/x64.blast) instructions, [ELF](src/codegen/elf.blast) and [Mach-O](src/codegen/macho.blast) objects, [debug information](src/codegen/dwarf.blast), [portable seed](src/codegen/portable.blast) | `/bin/sh tests/check-cross.sh` and `/bin/sh tests/check-debug.sh` |
| [lower](src/lower) | Translate [expressions](src/lower/expressions.blast), [statements](src/lower/statements.blast), [control flow](src/lower/control.blast), [assertions](src/lower/testing.blast) and [logs](src/lower/logging.blast). Assemble [hosted](src/lower/hosted.blast) and [bounded](src/lower/bounded.blast) programs | `./blast test examples/motion.blast` and `/bin/sh tests/check-bounded.sh` |
| [driver](src/driver) | [Compilation](src/driver/compile.blast), [dependency graph](src/driver/graph.blast), [language server](src/driver/editor.blast) and test metadata | `./blast graph --frozen compiler`, [editor tests](../tests/check-editor.sh) |

## Check the boundaries

Build a new compiler and use it for the checks. The [layer checker](../tools/layers.blast) reads the actual module paths resolved by the compiler. For example, the expression parser can consume lexer tokens, while the lexer cannot import the expression parser.

```sh
work="$(mktemp -d)"
./blast build compiler -o "$work/blastc"
BLASTC="$work/blastc" ./blast graph --frozen compiler > "$work/modules"
BLASTC="$work/blastc" ./blast tools/layers.blast < "$work/modules"
BLASTC="$work/blastc" /bin/sh tests/check-source.sh
```

The [shell driver](../bootstrap/driver.sh) links the program and [runtime](../library/README.md) objects emitted by Blast. When moving compiler modules, check the [distribution file list](../bootstrap/dist.sh) and [regenerate the seed](../docs/BOOTSTRAP.md#what-bootstrapping-checks) because module paths participate in the compiler's source identity.
