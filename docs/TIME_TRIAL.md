# Run a time trial

[Workspace](WORKSPACES.md) · [Race rules](../examples/workspace/packages/trial/src/lib.blast) · [Time Trial app](../examples/workspace/apps/time-trial/src/main.blast) · [End-to-end checks](../tests/check-trial.sh)

Blast Time Trial turns a list of steering inputs into a scored run. The command line and a local HTTP server share a database. The browser shows where the driver missed a gate and replays the recorded movements. No scripts or external services run in the page.

## Set the first time

Run these commands from the repository root. Keep this shell open for the rest of the examples.

```sh
work="$(mktemp -d)"
./blast verify --frozen --mutate --package time-trial examples/workspace
./blast build --frozen --package time-trial examples/workspace -o "$work/trial"
export BLAST_TRIAL_FILE="$work/season.json"

"$work/trial" demo lap-1 Nova > "$work/run.json"
"$work/trial" check < "$work/run.json"
"$work/trial" submit < "$work/run.json"
"$work/trial" best
```

The demo clears all 24 gates on Ridge. `check` computes a result without adding a lap. `submit` saves the run and prints this score.

```json
{"id":"lap-1","driver":"Nova","course":"ridge","rawMs":49400,"cones":0,"adjustedMs":49400,"qualified":true}
```

Now try staying in the middle lane.

```sh
printf '%s\n' '{"id":"lap-2","driver":"Ari","course":"ridge","turns":[]}' | "$work/trial" submit
"$work/trial" lap lap-2
"$work/trial" serve 0
```

Open the printed loopback URL. Select Ari's time. Each orange cross marks a missed gate. The moving ring follows Ari's recording. The result is 69 seconds on track plus 18 seconds in penalties. Return to the live view for a fresh leaderboard every 12 seconds. Stop the server with Ctrl+C.

## Drive a lap

After building the program above, run it in a foreground terminal that supports ANSI cursor movement.

```sh
"$work/trial" play live-1 Robin
"$work/trial" lap live-1
```

The car starts in lane 3. Move left or right with the **arrow keys** or **A** and **D**. Line up the car with the nearest `[ ]` as the gates move down the screen. The number beside a gate gives its order. On a small screen, `Lane 3 > 2 in 1.05s` means you have just over a second to move one lane left. Press **Q** or **Escape** to discard the lap.

Several quick presses choose a target lane. The [driver](../examples/workspace/apps/time-trial/src/drive.blast) schedules each turn at least 150 ms after the previous one. The [display](../examples/workspace/apps/time-trial/src/play.blast) waits for a [key](../library/README.md#terminal-input), the next turn or the next meter of travel. It measures elapsed time with a monotonic clock. The ghost shows the distance to the fastest saved run on the current course.

Finishing saves the actual steering inputs and prints the score. Use a fresh run ID for each lap. If another writer changes the course or claims your ID while you drive, the command prints your recording as JSON and reports the conflict. Keep that line to submit on the matching course later.

`course`, `demo`, `check`, `lap`, `best` and `standings` [read a snapshot](DATABASE.md#read-without-creating-a-file) without creating a database. Quitting a drive before the finish also leaves the file alone.

## Record a turn

The driver starts in lane 3. Each turn moves one lane. Inputs can start at zero milliseconds and must be at least 150 ms apart. A turn on the gate's timestamp counts. A turn one millisecond later is too late. The following run clears the first three gates.

```sh
"$work/trial" check <<'JSON'
{
  "id": "lap-3",
  "driver": "Kai",
  "course": "ridge",
  "turns": [{"ms": 5400, "move": "left"}, {"ms": 7400, "move": "left"}]
}
JSON
```

Each gate is 60 m from the last. The driver starts at 20 m/s, reaches 25 m/s after one clean gate and 30 m/s after two. A miss resets the speed to 20 m/s. The shared [racing package](../examples/workspace/packages/racing/src/lib.blast) adds a second for each missed gate. An adjusted time of 75 seconds qualifies.

The [simulation clock](../library/README.md#simulation-clocks) in `replay` budgets eight ticks per call. It carries the rest forward. All crossings use the input timestamps, even if several gates fall in one display frame. Cancellation is checked between frames. The [browser view](../examples/workspace/apps/time-trial/src/view.blast) uses the recorded input times and calculated gate times to draw an SVG replay.

## Change the course

Print the current course with `"$work/trial" course`. A new course needs an unused id and exactly 24 target lanes in the range 1 through 5. The running server reads the new course on its next request. Each lap keeps its original course.

```sh
"$work/trial" update <<'JSON'
{"id":"park","gates":[3,4,5,4,2,1,3,5,4,3,1,2,4,5,3,1,2,3,5,4,2,1,4,3]}
JSON
"$work/trial" best
"$work/trial" best ridge
"$work/trial" standings
```

Only a driver's fastest lap on each course counts. Ties keep submission order. A qualifying run earns 25 points minus one per missed gate. Practice runs earn zero. The [season](../examples/workspace/apps/time-trial/src/season.blast) awards points through the same [player package](../examples/workspace/packages/players/src/lib.blast) used by the workspace's player CLI and API.

## Submit over HTTP

| Request | Result |
|---|---|
| `GET /course` | The current course and target lanes |
| `GET /runs` or `GET /runs?course=ridge` | Best laps on one course |
| `GET /runs/lap-1` | Saved controls, splits and result |
| `GET /standings` | Season points |
| `POST /runs` | A score calculated from a typed recording |

Send `application/json` and the server's exact origin, including the port, as the `Origin` header. A new run returns 201. An identical retry returns 200 without another write. Reusing an id with different inputs, submitting a new run on an old course or reaching the season limit gives 409. Malformed inputs give 400, an unsupported media type gives 415 and invalid steering gives 422. The [handler](../examples/workspace/apps/time-trial/src/web.blast) uses a two-second cooperative deadline for scoring and publication.

Use this example with local, disposable data. Driver names are labels. Anyone with access to the server can submit a recording under a name. The [database](DATABASE.md) stores up to 32 courses and 128 runs in a single file. Use a new `BLAST_TRIAL_FILE` to start another season.
