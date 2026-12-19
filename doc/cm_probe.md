# CM scene probe

The CM editor can exercise an actual game scene from a JSON file. A tool or developer can inspect the live tree, replay input and check properties without modifying the project. No service, remote port, AI provider or external dependencies are involved. Use a trusted project. Input runs the game's own logic and can change saves.

## Isolated saves

Pass `--cm-user-dir <absolute local directory>` to the GDScript-enabled editor executable to redirect `user://` for one process, including autoloads, settings, log files, headless scripts and ordinary project runs. The directory can contain spaces. This option is independent of `--path` and `--cm-out`. It never clears, copies or imports files. Use a new directory per player or test and reuse it only when testing reloads. Without this option, Godot keeps its normal user directory. Export templates do not implement it. This is not a sandbox for project scripts that access arbitrary files.

## Run

Build an editor with GDScript enabled. Use the console wrapper on Windows. Import a fresh checkout once with `--headless --path <project> --import`.

```sh
<editor> --path <project> --headless --fixed-fps 60 --cm-probe res://tests/check.json --cm-out <output>
```

Omit `--headless` for GPU captures. Choose a separate directory for each run. Relative paths are resolved from the project directory. The default report directory is `user://cm-reports`. Check the exit status and the newly written `report.json`. A missing or stale report means the run did not finish. An outer timeout is recommended in case the game blocks the main thread.

```json
{
  "schema": 1,
  "timeout_ticks": 240,
  "steps": [
    {"op":"wait","frames":15},
    {"op":"tree","depth":3,"limit":80},
    {"op":"expect","path":"Start","property":"@exists","equals":true},
    {"op":"focus","path":"Start"},
    {"op":"key","name":"Enter","down":true},
    {"op":"key","name":"Enter","down":false},
    {"op":"wait","frames":30},
    {"op":"sample"}
  ]
}
```

## Input format

Use one operation per step. Execution starts after scene readiness, before gameplay physics, and advances one step per physics tick. A wait of N ticks puts the next step at tick + N. A capture waits for a rendered frame. Fix the engine frame rate and control any random seeds in the project when reproducibility matters.

| Operation | Fields | Meaning |
|---|---|---|
| `wait` | `frames` | Wait a positive integral number of physics ticks. |
| `wait_until` | `path`, `property`, `equals`, `timeout_ticks`, optional `tolerance` | Poll once per physics tick. An unreadable property keeps waiting. A match on the last permitted tick succeeds. One report entry contains the last value, whether it was readable and the number of ticks waited. |
| `key` | `name`, `down` | Dispatch a key event using a Godot key name and boolean press state. |
| `action` | `name`, `down` | Set a named InputMap action for polling. Use a key event for input callbacks. |
| `mouse` | `x`, `y` | Dispatch relative mouse motion in pixels. |
| `click` | `x`, `y`, `down`, optional `button` | Dispatch a window-space mouse event. Buttons 1 through 3 are supported. |
| `focus` | `path` | Focus a visible, focusable Control. |
| `tree` | optional `path`, `depth`, `limit` | Breadth-first sample of up to 512 nodes, including scripts, UI rectangles, labels and 3D positions. |
| `inspect` | `path`, `property` | Read one scalar, vector or color. Vector and color values are numeric arrays. |
| `expect` | `path`, `property`, `equals`, optional `tolerance` | Compare a readable property with the provided value, then stop on a mismatch. |
| `sample` | — | Collect render, memory and frame timing counters. |
| `profile_frames` | `frames`, optional `warmup` | Time 1..36000 rendered frame intervals after 0..3600 warmup draws (default 12). |
| `capture` | `label` | Write a PNG to the output directory and check sampled luminance for blank frames. |

Paths default to the current scene, `.`. Absolute node paths also work. Supported virtual properties are `@exists`, `@visible`, `@type` and `@focus`. Name important runtime nodes explicitly so reports stay stable. Capture labels must be unique identifiers of at most 80 characters. No arbitrary expressions, method calls or property writes are accepted.

## Render pacing

For a real-time run, omit `--headless`, `--fixed-fps` and `--write-movie`. A display is required. Use `--disable-vsync` to measure uncapped throughput and check any project frame cap. For example, start a scene, wait for it to load, then add this step.

```json
{"op":"profile_frames","label":"beach","warmup":90,"frames":600}
```

The step blocks further probe input while gameplay continues. Budget enough scenario ticks to render the requested frames at the slowest expected rate. Held inputs stay down across the step. One extra draw sets the clock origin. The `profile` object records wall time between `RenderingServer.frame_post_draw` signals, including game work and pacing. This measures application cadence. It does not measure GPU duration or monitor scanout. FPS is interval count divided by total elapsed seconds. Percentiles use nearest rank. The report also counts intervals over 1/60 and 1/30 second, captures peak engine counters, and identifies the viewport, adapter, renderer, VSync mode and FPS cap. Engine memory counters do not represent total process memory.

## Result and limits

- A successful check returns 0. A failed assertion, runtime error or timeout returns 1. Invalid cases and output failures return 2. The console line starting with `CM_PROBE` carries a compact JSON summary.
- The report contains the engine build, actual step ticks, expected and observed values, diagnostic locations, and optional screenshot filenames and performance samples. Check console output as well for startup and shutdown errors outside the observation interval.
- Cases are limited to 1 MiB, 4096 operations and 360,000 physics ticks. Up to 128 runtime messages are recorded. Tree depth is limited to 32.
- The runner is embedded only in editor builds and runs only with `--cm-probe`. Project manager, custom main-loop scripts and shipped game binaries are excluded.
- Run the regression suite with `python misc/scripts/test_cm_probe.py <editor> --render`. Omit `--render` on a headless machine.
