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
/bin/sh tests/check-editor.sh
/bin/sh tests/check-core.sh
/bin/sh tests/check-lazy.sh
/bin/sh tests/check-workspace.sh
/bin/sh tests/check-trial.sh
/bin/sh tests/check-documents.sh
/bin/sh tests/check-store.sh
/bin/sh tests/check-http.sh
/bin/sh tests/check-tls.sh
/bin/sh tests/check-board.sh
/bin/sh tests/check-source.sh
./blast self-test
```

The [source checks](check-source.sh) validate imports between [compiler layers](../compiler/README.md), examples and documentation. The [native suite](check-native.sh) runs the diagnostic, language, runtime and mutation checks. The [distribution test](check-distribution.sh) rebuilds the compiler in a clean directory and runs the native suite there. See [verification commands](../CONTRIBUTING.md#verify-a-change) for sanitizers and cross-target builds.

The [local app tests](check-board.sh) use temporary data. The [HTTP checks](check-http.sh) bind to an OS-selected loopback port. One handler waits for a signal while a second worker serves three more requests, including a handler failure. The server must drain the waiting request and exit after four requests in total. Separate checks cover cancellation before binding, an idle deadline, shutdown during a request and eight listeners sharing a stop signal. If curl is missing, the scripts explicitly report skipped live requests. The command-line and in-process tests still run.

The [TLS checks](check-tls.sh) use OpenSSL 3 or later. The standalone command requires the provider. The full suite reports a skip if it cannot find the optional installation or command. Confirm that the live check actually ran before reporting mutual TLS coverage. See [local trust and request limits](../docs/APPS.md#require-client-certificates).

Both client suites [hold replies open](runtime/held-requests.blast) while two requests share a cancellation signal. A separate request expires on a deadline. A fresh request must finish before the server releases any held replies. The server counts the requests that reached a handler so an already stopped handle cannot silently send a request.

Each suite also streams a one MiB body containing zero bytes and multibyte characters. The client checks every byte against a fixed numeric pattern, checks the final count and limits peak managed storage to 256 KiB. Another worker has to observe an open cursor during a blocked read before the source can finish.

The [lazy tests](check-lazy.sh) use exclusive file creation to detect a second load, including when the first load throws. The [workspace checks](check-workspace.sh) exercise default and named bindings, module visibility and verified import corrections.
