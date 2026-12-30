# Bounded functions

[Compiler](../compiler/src/lower/bounded.blast) · [Sensor example](../bench/sensor.blast) · [ABI tests](../tests/check-bounded.sh) · [Performance](PERFORMANCE.md)

Compile a small integer calculation into an object that an existing application or firmware project can call. The compiler rejects unbounded control flow and runtime dependencies. It inspects the optimized object for undefined symbols before it publishes an artifact. This bounds the work in the accepted source. It gives no wall-clock deadline on a particular processor or operating system.

```blast
export func inRange(value: int, minimum: int, maximum: int): bool
  return minimum <= value && value <= maximum
end
```

## Build a sensor check

```sh
work="$(mktemp -d)"
./blast check --profile bounded bench/sensor.blast
./blast build --profile bounded --json bench/sensor.blast -o "$work/sensor.o"
./blast build --profile bounded --emit asm bench/sensor.blast -o "$work/sensor.s"
./blast build --profile bounded --target aarch64-none-elf bench/sensor.blast -o "$work/arm.o"
./blast build --profile bounded --target x86_64-none-elf bench/sensor.blast -o "$work/x64.o"
```

By default the compiler targets the host and emits an object. `--emit ir` and `--emit asm` expose the intermediate representation and target assembly. The JSON build report contains the source and artifact SHA-256, selected target, exported symbols and parameter order. The caller supplies the entry point and links the object. Use ordinary `./blast build` for an executable.

## Accepted programs

One self-contained file can define multiple exported functions. Each accepts at most 16 read-only `int` or `bool` arguments and returns an explicit `int` or `bool`. Use up to 64 local bindings, 12 nested conditional blocks and 512 body tokens per function. The profile supports assignments, checked addition, subtraction, multiplication, signed remainder, comparisons, short-circuit logic and conditional expressions.

Use [`match`](SYNTAX.md#matching-ordinary-values) for integers and Booleans. Integer ranges in patterns compile to comparisons. Each nested `match` counts as one branch level. Guards run only for matching patterns. A standalone arm can update a local or return immediately. See [`band` and `step`](../tests/compiler/bounded.blast) for a guarded remainder, a nested Boolean decision and checked updates.

The [integer predicates](SYNTAX.md#numeric-predicates) compile to scalar instructions. For example, `return size.powerOfTwo?` checks whether a buffer size is a positive power of two. It returns false for zero and every negative input, including the smallest signed integer.

Private module constants may hold an `int` or `bool`. Their values go directly into the calculation. Only functions appear in the exported ABI.

Generic functions, imports, calls, recursion, loops, heap values, decimal arithmetic, global scripts and test blocks belong in hosted files. The compiler rejects type parameters even when the function body leaves them unused. The [telemetry harness](../bench/telemetry.blast) imports the same calculation for higher-level testing. The [native caller](../tests/check-bounded.sh) also executes the actual exported object against [separate vectors](../tests/oracles/bounded.txt).

## Calling convention

An exported function `f` becomes `blast_f` with the target's default C ABI. Pass one signed 64-bit integer per declared parameter in order, followed by a pointer to eight writable bytes. Use 0 or 1 for Boolean values. The function returns a 32-bit status. Success writes one 64-bit value in the target's byte order. Output writes allow byte alignment.

| Status | Meaning | Output |
|---:|---|---|
| 0 | Completed | Result |
| 1 | Null destination | No write |
| 2 | Signed integer overflow | Unchanged |
| 3 | Remainder by zero | Unchanged |
| 4 | Boolean input outside 0 or 1 | Unchanged |

A non-null pointer still needs valid storage for the entire call. The caller owns that memory. Status 0 describes the calculation itself. For `blast_classify` the output word separately reports a good sample (0), sequence mismatch (1), invalid elapsed time (2), out-of-range temperature (3) or excessive rate of change (4).

## Evidence and limits

`/bin/sh tests/check-bounded.sh` checks the host ABI, including an unaligned output address, 16 input arguments, short-circuit behavior, invalid input, boundary arithmetic and untouched error destinations. It runs the same vectors through direct machine code, assembled output and portable C. On Linux it also links the matching freestanding ELF objects into the caller. `/bin/sh tests/check-cross.sh` checks the ARM64 and x86-64 ELF headers and compares object bytes from separate builds. Virtualized and emulated Linux runs exercise the calling convention. A deployment on bare hardware still needs its own integration tests.

The object depends on the target ABI and the [Blast code generator](../compiler/src/codegen). Applications with hard deadlines need separate analysis of their complete call path, memory layout, interrupts and scheduling on the actual hardware. Safety-critical work also needs independent assurance and traceability. See [NASA software assurance and safety](https://standards.nasa.gov/standard/NASA/NASA-STD-87398) and the [software engineering requirements](https://nodis3.gsfc.nasa.gov/displayDir.cfm?c=7150&s=2D&t=NPR). Blast has no flight or safety certification.
