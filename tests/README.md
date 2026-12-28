# Testing the toolchain

Run commands from the repository root. After changing the compiler, [build a fresh executable and select it with BLASTC](../CONTRIBUTING.md#change-the-compiler).

| What you want to check | Where the case belongs | Example |
|---|---|---|
| A working language feature | [compiler](compiler) | [Record methods and copies](compiler/records.blast) |
| A compiler error and its source location | [ui](ui) | [Incompatible units](ui/units/speed-plus-frequency.blast) and [expected diagnostic](ui/units/speed-plus-frequency.stderr) |
| Behavior after the program starts | [runtime](runtime) | [UTF-8 validation](runtime/utf8.blast) |
| A result calculated independently | [oracles](oracles/README.md) | [Rounding cases](oracles/rounding.txt) |

## Add a diagnostic case

Put a minimal invalid program and a matching `.stderr` file together under `ui/<topic>/`. Write the expected filename, line, column, error code and message. Keep the successful counterpart in a runnable example or a compiler test.

For example, dividing speed by frequency produces a distance. Adding the two should fail at the plus sign.

```sh
./blast test examples/motion.blast
./blast check tests/ui/units/speed-plus-frequency.blast
```

The second command should exit with status 1 and report `BLAST_UNIT` at line 1, column 15. The [diagnostic checks](check-ui.sh) run both `check` and `test` on each case and compare stderr exactly. A successful compile, a crash, output on stdout or a different diagnostic fails the check.

Use these pairs for single-file compiler errors. Keep checks that need a running process, a temporary workspace, a JSON report or a deliberate mutation in the relevant test script.

## Run the checks

```sh
/bin/sh tests/check-ui.sh
/bin/sh tests/check-language.sh
/bin/sh tests/check-source.sh
./blast self-test
```

The [source checks](check-source.sh) validate imports between [compiler layers](../compiler/README.md), examples and documentation. The [native suite](check-native.sh) runs the diagnostic, language, runtime and mutation checks. The [distribution test](check-distribution.sh) rebuilds the compiler in a clean directory and runs the native suite there. See [verification commands](../CONTRIBUTING.md#verify-a-change) for sanitizers and cross-target builds.
