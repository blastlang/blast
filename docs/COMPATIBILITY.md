# Compatibility and migration

Blast is in development. Pin the compiler checkout by commit, keep the project lockfile and record the target platform. A project lock describes dependencies. It does not select a compiler. Keep the previous toolchain available until the new one has built and tested the project.

## What changes require a migration

A change breaks source compatibility if a previously valid program stops compiling, changes its observable result under the documented rules or loses an exported standard library name. Changes to manifest or lockfile interpretation, stored data formats, command exit codes and machine-readable output also need explicit review.

- A breaking change gets a `!` in the [commit subject](../CONTRIBUTING.md#commit-messages), an explanation of the old and new behavior, a working migration and a regression test. Keep reading the previous form during the transition when its meaning is unambiguous.
- Prefer a formatter rewrite for mechanical edits. For ambiguous edits, diagnose the source location and explain the choices. Never infer which private declaration the author meant to publish.
- Treat a correction to previously undocumented or erroneous behavior as a migration risk. Include a counterexample, the corrected result and a note for affected callers.
- Add fields to a machine-readable schema without changing the meaning of existing fields. Consumers should ignore unknown fields. Incompatible changes need a new schema number. Check the old schema before modifying stored data and keep a recoverable copy.
- Rebuild executables and native objects with the selected compiler. Internal layouts, compiler caches, diagnostic prose and generated symbols may change. Compare behavior through documented interfaces.

## Upgrade a copy

Use a clean checkout or a separate copy of your project. Record representative output with the previous compiler. From the new compiler checkout, run these commands with `project` set to the copy.

```sh
./blast fmt --check "$project"
./blast fmt "$project"
./blast fmt --check "$project"
./blast verify --frozen --mutate "$project"
```

The first check lists files that need formatting and exits with status 1 if any need edits. Review the diff before accepting it. For a standalone script, use `./blast check "$script"` and run it with representative arguments. Reserve `--frozen` for a project with a manifest. A lock mismatch deserves its own review. Use `./blast lock "$project"` only after verifying the dependency changes.

For example, `import { Lap, qualifies as isFast } from "workspace:racing";` becomes `import "workspace:racing" { Lap, qualifies as isFast }`. The local name stays `isFast`. A parameter declared `name: string` becomes `name: text`. Choose `import "./rules" penalty` only for a declared default. Use `import "./rules" { penalty }` for a named export.

The [migration fixtures](../tests/oracles/migration) come from the earlier greeting script and racing workspace. Run `/bin/sh tests/check-workspace.sh` to migrate both, compare their source and lockfile, exercise an empty argument and check the result at 75 seconds and one millisecond over. Application decisions such as changing a text reader to a binary reader or introducing error recovery need separate tests.

If a check fails, keep the failing input and compiler revision. Return to the previous checkout and the matching data copy. Replacing the compiler alone cannot undo a schema change.
