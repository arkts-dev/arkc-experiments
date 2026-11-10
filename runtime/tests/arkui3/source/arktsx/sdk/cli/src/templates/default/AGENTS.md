# AGENTS.md

This file provides guidance on working with ArkUI3 projects.

## What is ArkUI3?

ArkUI3 is a declarative UI framework for building ArkTS applications. It compiles `.ets` source files to ArkTS bytecode (`.abc`) and runs them on the Panda runtime with native graphics, layout, and window backends.

Applications are composed of `@memo`-annotated components, reactive state via `rememberMutableState`, and launched through `RunApplication`.

For the full framework overview, run:

    arkui3 help

For ArkTS language features, compiler options, and project build configuration, run:

    arkts help

## Getting Started

Run application:

    arkui3 run
    arkui3 run --platform android
    arkui3 run --platform ohos

Build for a device platform (automatically invoked with run):

    arkui3 build --platform ohos
    arkui3 build --platform android

## Key Commands

| Command | Description |
|---------|-------------|
| `arkui3 create <name>` | Create a new project from a template |
| `arkui3 build` | Build the project (default platform: the host — linux or macos) |
| `arkui3 run` | Build and launch the application |
| `arkui3 test` | Build and run the project's tests (`arkts test`, headless) |
| `arkui3 log` | Show logs from the running application on a device |
| `arkui3 clean` | Delete build artifacts |
| `arkui3 deps` | Show the dependency tree |
| `arkui3 download <resource>` | Download platform dependencies |
| `arkui3 pack` | Package application as self-contained redistributable |

Pass `--help` to any command for its options (e.g. `arkui3 build --help`).

## Resources

Static resources live in `assets/` and are declared in `arkts.yml` (`assets:` key).
Every `arkui3 build`/`arkui3 run` regenerates `lib/res/resources.ets` from them —
import the global `$r` accessor and use it directly in components:

```typescript
import { $r } from './res/resources'

Image($r.drawables.demo, { width: 24, height: 24 })   // asset file, relative path
Text($r.strings.greeting)                              // localized string
Text(label, { color: $r.colors.text })                 // themed color (light/dark)
Text($r.strings.greeting, { fontFamily: FontFamily.fromUrl($r.fonts.harmonyOsSans) })
```

- `assets/strings/<locale>.json` — strings; `$r.strings.setLocale("ru_RU")` switches
  locale reactively. Every key must exist in **every** locale file.
- `assets/values/colors.json` — colors; top-level `light`/`dark` objects become a
  reactive theme (`$r.colors.setTheme("dark")`), other keys are standalone.
- `assets/fonts/`, `assets/drawables/` — binary assets; accessors return paths
  resolved against the `asset://` root at runtime.
- `assets/raw/` — arbitrary files; to read content, load the accessor's path with
  `AssetBundle.shared.loadString()` (parse JSON with `JSON.parseJsonElement`), and
  hold the result memo-safely via `rememberAsyncState` — see `lib/main.ets`.

## Coding Standards

Before writing code, read the Coding Standards guide. It documents the rules and conventions that keep ArkTS code correct and reactive, covering the pitfalls that cause the most common bugs:

- `@memo` anti-patterns that silently break reactivity (stale state snapshots, I/O in memo bodies, loops vs. `RepeatByArray`, etc.).
- When to use `remember()` vs. `memoize()` vs. `rememberMutableState()`.
- ArkTS-specific pitfalls: `.toInt()` instead of `as int32`, the `!` smart-cast limitation, and `DirectBuffer` for binary data.

Key rules include: never use `Dispatcher.setTimeout` for UI animation (use `rememberAnimatedState`), never use module-level mutable variables, never read `.value` in outer `@memo` scope, and never call `currentSurfaceManager()` outside a provided context.

## Debugging with Grasp

Grasp is the SDK tool for inspecting and driving a running application. With it you can:

- Capture screenshots of the live window
- Dump the mounted component tree (coordinates, types, text content)
- Inject clicks, swipes, key presses, and type into text fields

Minimal flow:

    grasp-server &
    GRASP_PROXY=myapp@localhost:4001 arkui3 run
    grasp list
    grasp screenshot myapp shot.png
    grasp click myapp 120 240

Ensure `graspUrl` is set in `RunApplication` options:

    RunApplication(YourApp, {
      appTitle: "Your App Title",
      graspUrl: getGraspProxyEnv(),
    })

## arktsi Language Server

When you need to find the definition of a class/function/type, use `arktsi` instead of raw grep:

    arkts apm install
    arktsi findByName <path/to/project> <symbolNames...>

Always run `arktsi` on the project where you ran `arkts apm install`, even when looking for symbols from transitive dependencies. Never invoke it directly on SDK packages.

## Known Bugs

**`oneline:true` + `textAlign` has no visual effect** — When `oneline:true` and `textOverflow` is not `Ellipsis`, the text line is measured at its intrinsic width, so there is no extra space for `TextAlignment.Center` or `TextAlignment.End` to align within. Workaround: set `textOverflow: TextOverflow.Ellipsis`.

**`Color.create(0xHEX)` produces unreliable colors** — Large hex literals may be interpreted as signed 32-bit integers. Workaround: always use `Color.rgb(r, g, b)` or `Color.rgb(r, g, b, a)`.

## Project Configuration

The project is configured via `arkts.yml` (or `arktsconfig.json` / `arktsconfig*.json` for compilation profiles). Dependencies are managed through `arkts apm` and declared in the project's package configuration.
