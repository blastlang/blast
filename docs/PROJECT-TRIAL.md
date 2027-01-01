# Build and change a project

This exercise checks whether the public guides are enough to build and maintain a small Blast project. Try it independently, without someone walking you through the code. Use a scratch directory and a clean checkout you trust. Keep a note of the first step where you need help. An unfinished attempt is useful evidence.

## Build the timing app

Check the [native requirements](NATIVE.md#requirements). Run the following from the repository root. Keep the same shell for the rest of the exercise.

```sh
git rev-parse HEAD
work="$(mktemp -d)"
cp -R examples/workspace "$work/timing"
./blast verify --frozen --mutate "$work/timing"
./blast build --frozen "$work/timing" -o "$work/race"
"$work/race" 73000 2
"$work/race" 73001 2
```

The first argument is a lap time in milliseconds. The second is the number of cones hit. With the original rule the first run prints `75 s` and `Qualified`. The second prints `75.001 s` and `Try again`. Find the code that adds the penalty and the code that decides whether a lap qualifies. The [workspace guide](WORKSPACES.md) shows how the app gets its dependencies.

## Maintain the rule

A race organizer now charges **two seconds per cone**. The qualifying cutoff stays inclusive at 75 seconds. Change the rule in your copy. Run the tests before changing their expectations and note which existing check catches the change. Update the tests for the new rule and include a case where zero cones leave the raw time alone. Keep the public function names and the lockfile intact.

Use the [syntax guide](SYNTAX.md), [test guide](TESTING.md) and CLI diagnostics as needed. When the tests pass, rebuild at a fresh path.

```sh
./blast fmt --check "$work/timing"
./blast verify --frozen --mutate "$work/timing"
./blast build --frozen "$work/timing" -o "$work/updated"
"$work/updated" 71000 2
"$work/updated" 71001 2
"$work/updated" 75000 0
cmp examples/workspace/dependencies.lock "$work/timing/dependencies.lock"
```

The first lap qualifies at exactly `75 s`. The second misses at `75.001 s`. The third qualifies at exactly `75 s`. Both constant answers for `qualifies` should be caught by an assertion. The lock comparison should print nothing.

## Report the experience

Return the following to the person who invited you. Omit names, machine identifiers, home directories, private paths, credentials and full terminal logs.

- The commit, operating system and processor architecture.
- Whether you built the original program independently and what each run printed.
- Which test failed after the rule change and what you changed to make the project correct.
- The new zero-cone check, the final test and mutation results and the three updated outputs.
- Your first confusing step, which guide you used, any assistance you received and whether you would change the wording.

Count a completed independent trial only when one person has performed both the initial build and the maintenance change. Keep assisted attempts and failed steps separate. An automated rehearsal can check the instructions, but it cannot establish that a new user understood them.

## Verify a Linux host

This is a separate check for someone with a physical Arm64 or x86-64 Linux machine. Use a fresh checkout of the same commit on each host. Install the [build prerequisites](NATIVE.md#requirements) and `curl` for the loopback tests. Do not use a container or guest as physical-machine evidence.

```sh
git rev-parse HEAD
/bin/sh tests/check-bootstrap.sh --report > ../host.json
```

The command builds three compiler stages in a private temporary directory, compares native objects and the seed, then runs the native suite with the rebuilt compiler. A failed comparison or skipped live test prevents a passing report. The command prints a short JSON result on success. A revision of `unrecorded` means the source could not be tied to a clean commit.

Keep the original JSON file outside the checkout, including its final newline. Include the Linux distribution and a separate statement confirming whether the OS booted directly on the physical machine.

On a second machine, check out the same commit with no local changes. For an Arm64 Linux report, run

```sh
/bin/sh tests/check-bootstrap.sh --verify-report linux-aarch64 < ../host.json
```

Use `linux-x86_64` for an x86-64 Linux report. The command rebuilds the local compiler, emits the compiler object for the requested target and checks its digest against the report. The [report checker](../tests/oracles/host.blast) also checks the revision, recorded seed, stage count and native suite result. It rejects `unrecorded` revisions. A match establishes consistency with the checkout. It cannot prove who ran the suite or how the OS was hosted. The `hardware` field stays `unconfirmed`.
