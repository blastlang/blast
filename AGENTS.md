# Working with Blast

Use the [source map and verification commands](CONTRIBUTING.md). The native compiler lives in `compiler/src`. Use `./blast` for scripts, builds, tests and workspaces. Write language features and development tools in Blast. Use the [guide checker](tools/guides.blast) for documentation changes.

- Follow the [commit message conventions](CONTRIBUTING.md#commit-messages) when committing a change.
- Read the closest working example before changing syntax. Keep the parser, diagnostics, tests and guide consistent.
- When changing compiler sources, build a fresh compiler and select it with `BLASTC` for the tests. The launcher can reuse an older `out/blastc`.
- After every build, test or benchmark, stop any helpers you started and remove your temporary files on every host, including after failures and interruptions. Verify cleanup. Keep requested outputs, the active compiler, useful evidence and other people's files intact.
- Check both sides of a boundary. For a bug, demonstrate the counterexample. For a Boolean rule, try `./blast test --mutate`. Review the failure reason before claiming the test caught a bad implementation.
- Keep expected results independent of the code under test. Preserve unexpected observations and distinguish compiler failures, runtime errors, assertion failures and missing devices.
- For performance work, report the input, host, build flags, clock resolution, sample count and slowest observation alongside averages. A timer reading of zero can be below resolution.
- Describe what ran, what failed and what remains untested. Keep runnable examples in sync with the checked source.
