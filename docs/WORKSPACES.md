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

A package nested inside a workspace must appear in `workspace.members`, either by directory or through a pattern such as `packages/*`. Two packages need different names even when their folders differ. If Blast reports `BLAST_BOUNDARY` for an unlisted package, check its folder against the member patterns. Changing the default package only changes what runs at the workspace root.

### Add a package

With `members = ["packages/*"]`, run `./blast new packages/reports` from the workspace root. The parent directory must exist. Blast checks the name and membership before creating the package. Members share the root lockfile.

You can also list `members = ["app", "core"]` first and create those packages in either order. The last one completes the workspace. Until then, `new --json` reports `lockPending: true` and explains the missing step.

If the previous resolution still matches, Blast adds the new member to the lock. When the lock is stale or vendor contents need review, Blast creates the package and leaves the lock alone. Review the changes and run `./blast lock .` before a frozen build.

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
- Imported modules may declare [constants](SYNTAX.md#module-constants), functions, records, enums and tests. Ordinary top-level statements belong to the selected entry script. Unreachable files are outside this command's scope. Package and module cycles show the path that closed the cycle. In `graph --json`, `default` records the default declaration's name when present. Each binding records the original `name` and local `as`.
- `./blast lock PATH` records the resolved local members, entry paths, manifest digests and edges in `dependencies.lock`. `--frozen` rejects missing or stale resolutions and leaves the lock untouched. Editing a local source file changes the program identity without changing the lock. The resolver works offline.
- `verify` checks the selected graph, runs its reachable tests and builds an optimized executable in a temporary directory. At least one test is required. Use `build` with `-o` to keep a binary. Use `--json` for structured results.

## Check a change across the workspace

The example runs `race-cli` by default. A change to `Award` can break the player applications and the time trial while leaving that command green. Check the callers together after editing a shared type.

```sh
./blast check --workspace --frozen examples/workspace
./blast check --workspace --frozen --json examples/workspace
./blast help workspace
```

The first command prints `Checked 7 packages.` on the unchanged example. Adding a case to `Award` without updating its consumers produces [four match errors across three packages](../tests/check-editor.sh). The [player API](../examples/workspace/apps/player-api/src/main.blast) handles awards twice, once when serving the request and once when displaying the result. Both sites appear in the report. In the time trial the missing branch is in [season.blast](../examples/workspace/apps/time-trial/src/season.blast).

Use a project directory or its `dependencies.toml`. The checker resolves the project once, then checks the entry and imports of every local package in name order. It works without a default member. Pinned dependencies remain subject to their lock and are checked through their callers. No program or test runs. For one package, use `--package NAME`. For a bounded entry, use `--profile bounded`.

With `--json`, success writes a single report to standard output. Failure writes it to standard error and returns status 1. The [report](../tests/oracles/workspace.blast) has a `packages` list. Each item includes `name`, `ok`, `stage`, `file` and `diagnostics`. A successful item also carries its `source` digest. Each entry can report [up to eight independent errors](EDITOR.md#see-errors-in-separate-functions) in the first failing file. A shared source error appears for every entry that reaches it. A project or lock error stops the check before the list is built. For a verified edit to one package, run `./blast check --json --package player-api examples/workspace`.

## Share a scoring rule

The [players package](../examples/workspace/packages/players/src/lib.blast) turns the [single-file player example](../examples/player.blast) into a preview that two applications can use. It has no imports. The caller supplies the current score. A preview leaves the original player unchanged and saves nothing.

```sh
./blast verify --frozen --mutate --package players examples/workspace
./blast run --frozen --package player-cli examples/workspace Nova 100 400
```

The [CLI](../examples/workspace/apps/player-cli/src/main.blast) prints `{"name":"Nova","score":500}` and exits with status 0. A rejected award writes one JSON error to standard error and leaves standard output empty. For example, replace `400` with `-1` to get `{"error":"negativePoints"}` and status 1. A missing argument or invalid integer gives status 2.

The package returns an `Award`. Use `award.player()` for an optional preview, `award.granted?` for a decision, or [match both cases](SYNTAX.md#choosing-an-action) to keep the exact reason for rejection.

### Try the same rule over HTTP

```sh
./blast run --frozen --package player-api examples/workspace
```

The [server](../examples/workspace/apps/player-api/src/main.blast) prints a loopback URL with a free port. In another terminal, run these commands and paste that URL at the prompt. The [typed client](APPS.md#send-a-typed-request) uses the same `Bonus`, path and reply types as the server. A score is required, including when the player starts at zero.

```sh
printf 'Loopback URL > '
read -r url
./blast run --frozen --package player-api examples/workspace "$url"
```

This prints `500`. To see the underlying requests with an independent client, keep the server running and use the same terminal.

```sh
origin=${url%/}
curl -q -fsS --noproxy '*' "$origin/award" |
  curl -q -sS --noproxy '*' "$origin/award" \
    -H "Origin: $origin" -H 'Content-Type: application/json' --data-binary @-
```

The first `curl` request gets a sample bonus. The second posts it and returns the same player as the CLI. Stop the server with Ctrl+C. For a POST, the origin must match the server. A different origin or a missing one gives 403. The handler requires JSON (415), checks field names and types (400) and reports a rejected award with its reason (422). The [integration tests](../tests/check-players.sh) exercise both applications after moving the workspace.

## Combine the packages

[Blast Time Trial](TIME_TRIAL.md) uses both packages. The [trial library](../examples/workspace/packages/trial/src/lib.blast) replays steering inputs and sends the resulting lap to `racing`. The [season](../examples/workspace/apps/time-trial/src/season.blast) uses `players` to award points for the fastest qualifying run per driver and course. The [time-trial manifest](../examples/workspace/apps/time-trial/dependencies.toml) lists only its two direct dependencies.

## Pin an external package

Keep a reviewed source snapshot in `vendor/NAME` under the project or workspace root. Include its manifest, source files, license and notices. Leave out repository metadata, links, local caches, secrets and build outputs. Follow the [reuse guide](REUSE.md) when redistributing a package. Blast neither downloads dependencies nor runs package installation scripts.

Suppose `vendor/pricing/dependencies.toml` declares a package named `pricing` at version `2.0.1`. Declare that exact version in the application's manifest.

```toml
[blast]
pricing = { vendor = "2.0.1" }
```

Use `import "package:pricing" { total as invoice }` to select its named export. A vendored dependency declares its own dependencies the same way. Put all of them in the root's `vendor` folder. There is one version per package name. Workspace members still use `workspace:NAME`. A vendored package cannot depend on an unpublished workspace member.

```sh
./blast lock "$project"
./blast verify --frozen "$project"
./blast build --frozen --emit obj "$project" -o "$work/application.o"
```

Review and commit the snapshots with `dependencies.lock`. A project with external packages uses lock format 2. Its `contents` digest covers relative paths, directory entries and the SHA-256 of every regular file, including unimported files. The compiler uses the source bytes it just checked. Moving the checkout, changing file times or changing a local application source leaves the package pins alone. The project formatter skips the `vendor` directory beside a manifest.

If a dependency changes, even a cached run without `--frozen` fails until you explicitly refresh the lock. Review the package diff and provenance before running `./blast lock` again. A digest matches a snapshot to a trusted lockfile. It does not establish who published the snapshot. Never accept an unexpected lockfile change merely to clear a failure.

The [offline check](../tests/check-vendor.sh) creates an application and two external packages. Run `/bin/sh tests/check-vendor.sh` to compare native objects from separate locations with fresh home and cache directories. It also changes a notice, a transitive source, a version and the import graph to check the rejection paths.

## Standard imports

An import such as `import "std:text" { trim }` works without a project manifest or a workspace dependency. See the [standard library reference](../library/README.md#standard-imports) for available modules and their behavior.
