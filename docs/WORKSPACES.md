# Local projects and workspaces

[Start here](../README.md) · [Example workspace](../examples/workspace/dependencies.toml) · [Resolver](../compiler/src/project/workspace.blast) · [Tests](../tests/check-workspace.sh)

## Start locally

```sh
work="$(mktemp -d)"
./blast new "$work/hello"
./blast run "$work/hello" Nova
./blast verify --frozen "$work/hello"
./blast build "$work/hello" -o "$work/greet"
"$work/greet" Ada
```

`new` creates a private two-file package and its lockfile in a new directory. An existing directory is left untouched. Keep passing a file directly for a standalone script. A directory selects the closest package or the default member of a workspace. Use `--package NAME` before a workspace path to select another member.

## Follow a dependency

```sh
./blast graph examples/workspace
./blast run --frozen examples/workspace 73000 2
./blast verify --frozen --mutate examples/workspace
./blast check --package racing examples/workspace
```

The [app](../examples/workspace/apps/race-cli/src/main.blast) imports `Lap` and aliases `qualifies` as `isFast` from the [racing package](../examples/workspace/packages/racing/src/lib.blast). The package imports a [local helper](../examples/workspace/packages/racing/src/rules.blast). Each shared file is loaded once. The script prints `75 s` and `Qualified`. Running the test suite exercises both the exact cutoff and the first millisecond over it.

- The workspace lists local member paths or single-level patterns like `apps/*`. A member sets `package.name`, optionally `package.entry` (defaults to `src/main.blast`), and declares each workspace dependency in `[blast]` as `{ workspace = true }`.
- The starter pairs `export default func greet` with `import "./greet" greet`. The importer chooses the local name. Unexported declarations stay private, even in a file with just one function. For a named export, use `import "./rules" { penalty }`. See the [import forms](SYNTAX.md#modules-and-comments).
- The extension is optional. Relative imports stay inside the package directory. For a standalone script the boundary is the entry file's folder. Use `workspace:NAME` to cross packages.
- Imported modules may declare functions, records, enums and tests. Ordinary top-level statements belong to the selected entry script. Unreachable files are outside this command's scope. Package and module cycles show the path that closed the cycle. In `graph --json`, `default` records the default declaration's name when present. Each binding records the original `name` and local `as`.
- `./blast lock PATH` records the resolved local members, entry paths, manifest digests and edges in `dependencies.lock`. `--frozen` rejects missing or stale resolutions and leaves the lock untouched. Editing a local source file changes the program identity without changing the lock. Foreign registries, downloads and package publishing remain outside this resolver.
- `verify` checks the selected graph, runs its reachable tests and builds an optimized executable in a temporary directory. At least one test is required. Use `build` with `-o` to keep a binary. Use `--json` for structured results.

## Standard imports

An import such as `import "std:text" { trim }` works without a project manifest or a workspace dependency. See the [standard library reference](../library/README.md#standard-imports) for available modules and their behavior.
