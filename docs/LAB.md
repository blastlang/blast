# A lap decided by one millisecond

[Run Blast](../README.md#try-blast) · [Rule](../examples/scoring.blast) · [Command line](../examples/qualifying.blast) · [Independent checks](../tests/oracles/laps.blast)

A driver has 75 seconds. Every cone adds a second. Exactly 75 seconds qualifies.

```sh
./blast examples/qualifying.blast 74000 1
./blast examples/qualifying.blast 74001 1
```

The command accepts integer milliseconds from 0 through 3,599,999 and cone counts from 0 through 999. The first lap prints `Qualified · 75000 ms`. The second prints `Missed the cutoff · 75001 ms`. Each writes a structured event to standard error. Use `./blast run --log-level debug examples/qualifying.blast 71240 3` to see the original input as well.

## Catch a shortcut

```sh
./blast test --mutate examples/scoring.blast
/bin/sh tests/check-laps.sh
```

The compiler tries both constant Boolean returns. An assertion must fail for each replacement. The [test driver](../tests/check-laps.sh) also makes six temporary copies of the scoring rule in turn. For each change, it requires the specific inputs, expected answer and actual answer. A compiler error or crash cannot count as finding the wrong score.

| Fault | Raw milliseconds | Cones | Expected |
|---|---:|---:|---|
| Always qualify | 75,001 | 0 | Miss |
| Always reject | 75,000 | 0 | Qualify |
| Ignore cones | 75,000 | 1 | Miss |
| Exclude the cutoff | 75,000 | 0 | Qualify |
| Recognize only the demonstration lap | 75,000 | 0 | Qualify |
| Reject one interior time | 23,456 | 0 | Qualify |

## Check the entire input range

```sh
/bin/sh tests/check-laps.sh --all
```

The implementation adds penalties to elapsed time. The independent checker starts with a budget of 75,000 ms and subtracts 1,000 ms after each cone count. It compares the qualification result, elapsed time with penalties, and penalty amount. The normal check performs 6,152 comparisons of lap inputs, including some repeated boundary values. The full run checks all 3,600,000,000 pairs of integer times from 0 through 3,599,999 ms and cone counts from 0 through 999.

These results apply to this scoring rule and input range. They give no guarantee about other programs, out-of-range inputs or future edits.
