# @arktsx/a2ui-browser

Runs the reference A2UI scene-file corpus through **our** `arktsx.a2ui` renderer and
provides a GUI browser to view individual files.

## What it does

- **Headless sweep** (`npm run sweep`): feeds every `.json` file under
  `A2UI_CASES_DIR` through the real `arktsx.a2ui` pipeline (one file per process, so a
  crashing file can't poison the rest), classifies each as `OK` / `CRASH` /
  `PARSE_ERROR` / `EMPTY`, prints a summary, and writes
  `build/a2ui-sweep-report.json`.
- **GUI browser** (`npm run run`): a real window that lists every file with a status
  badge (read from the sweep report) and renders the selected file live with our a2ui
  renderer.

## Corpus

Default corpus: `../../../hq-a2ui/A2UIRender/entry/src/main/resources/rawfile`
(524 files). Two file shapes are supported by `lib/caseLoader.ets`:

1. plain JSON array of A2UI commands (e.g. `app_demo.json`);
2. templated case file with `===CASE_DESCRIPTION_START/END===` and
   `===CASE_JSON_START/END===` markers.

The loader also strips a leading UTF-8 BOM and flattens the JSON array into the
concatenated-object wire form the streaming reader expects.

## Commands

```bash
# headless sweep over the default corpus (override dir / parallelism via env)
npm run sweep
A2UI_CASES_DIR=/path/to/cases A2UI_PARALLEL=8 npm run sweep

# quick in-process sweep (fast, but a single crash poisons subsequent files —
# only useful on clean/small subsets)
npm run sweep:inprocess

# GUI browser (real window)
npm run run
```

All run commands need the native libs on the library path; the npm scripts set
`LD_LIBRARY_PATH=../.packages` for you. Build first with `npm run compile` (or
`npm run compile:all` to also build dependencies).

## How it works

The sweep and the GUI share one core:

```
caseLoader (file → A2UI command messages)
   → BlockingChunkReader (push source)
   → JsonAccumulatingReader (arktsx.io)
   → SurfacesFromReader (arktsx.a2ui)  [self-provisions a SurfaceManager]
```

- Headless sweep mounts this under `RunApplication({headless:true})` and classifies
  via captured semantics (`Application crashed` ⇒ `CRASH`).
- GUI mounts it in a real window as the preview pane; the file list pushes a selected
  file's messages into the shared reader.

`control.exitApp()` stops the render loop but does not terminate the Panda process
(the run hangs without it), so each run does a single terminating
`StdProcess.ProcessManager().exit(code)` after the loop ends — the standard
stress-harness pattern.
