---
name: arkui3
description: How to develop ArkTS apps with the ArkUI3 SDK — the arkui3 CLI tools and the @memo coding patterns you must follow. Read this before writing or editing an ArkUI3 app.
---

# Developing ArkTS apps with ArkUI3

ArkUI3 is a UI framework for **ArkTS 1.2**. An app is ArkTS (`.ets`) that imports from
`arktsx.ui`, compiled to `.abc` by the **`arkui3` CLI**. The SDK installs to `~/.arkui3`
(`arktsx/`, `node_modules/`, `third-party/`, and this `skills/` folder).

This guide has two parts you must know cold: the **`arkui3` tools** and the **coding
patterns** (the `@memo` rules are mandatory — wrong patterns silently break rendering).

---

## Part 1 — `arkui3` tools (the CLI)

```bash
arkui3 create <name>                 # scaffold a new project in ./<name>
arkui3 run    -p linux               # build + launch on desktop (native window)
arkui3 run    -p android             # build .apk → install → launch
arkui3 run    -p ohos                # build .hap → install → launch
```

Always run from the **project root** (the dir with `arkts.yml`). After editing
`lib/main.ets`, just re-run `arkui3 run -p linux` — it recompiles and relaunches.

### Complete Command Reference

| Command | Description |
|---------|-------------|
| `arkui3 create <name>` | Scaffold a new project with `lib/main.ets`, `arkts.yml`, and platform templates |
| `arkui3 build -p <platform>` | Compile ArkTS → `.abc` and build native libs for the target platform |
| `arkui3 run -p <platform>` | Build + launch the app (linux/android/ohos/macos/ios) |
| `arkui3 test` | Build and run the project's test suites (`arkts test`, headless) |
| `arkui3 clean` | Delete build artifacts (`build/`, `lib/generated/`, `platforms/*/build/`) |
| `arkui3 deps` | Show dependency tree from `arkts.yml` (workspace, SDK, npm, file deps) |
| `arkui3 log -p <platform>` | Stream device logs from OHOS/Android |
| `arkui3 download` | Download platform SDKs and command-line tools |
| `arkui3 pack` | Package app as self-contained redistributable (`--aot`, `--sfx`, `--tarball`) |
| `arkui3 tool` | Misc build utilities (`bundle-resource`, `assemble`, `generate-plugins`) |
| `arkui3 help [command]` | Show help for any command |

### Key Command Options

**`arkui3 test`:**
| Flag | Description |
|------|-------------|
| `-p, --project <path>` | Project root (default: cwd) |
| `--no-build` | Skip the build step; run the existing test artifact |
| `--tag <name>` | Additional hook asset tag (repeatable; merged with `headless`) |
| `--verbose` | Build verbosely and print the ark invocation |

Always passes `--tag headless` (headless native assets); tests run in debug mode.

**`arkui3 clean`:**
| Flag | Description |
|------|-------------|
| `--deps` | Also remove `node_modules/` |
| `--dry-run` | Show what would be deleted without removing |

**`arkui3 deps`:**
| Flag | Description |
|------|-------------|
| `--json` | Output as JSON instead of a tree |

**`arkui3 build`:**
| Flag | Description |
|------|-------------|
| `-p, --platform` | Target platform (linux/ohos/android/macos/ios) |
| `-t, --target` | Build artifact target (`hap`/`app` on OHOS, `apk`/`aab` on Android) |
| `--headless` | Build for headless mode |

**`arkui3 run`:**
| Flag | Description |
|------|-------------|
| `-p, --platform` | Target platform |
| `--headless` | Run in headless mode |
| `-l, --launch` | Launch app on device (requires app to be installed) |
| `-i, --install` | Install app on device, do not launch |
| `-u, --uninstall` | Uninstall app from device |

`arkui3 create` produces:
```
my-app/
  lib/main.ets              # ← your app code (edit this)
  arkts.yml                 # project name/version
  platforms/{android,ohos}/ # mobile build scaffolding
```
---

## Part 2 — Coding patterns (MANDATORY)

These are the rules that make ArkUI3's incremental runtime work. Violating them compiles
fine but produces wrong/missing UI.

### Pattern 1 — `@memo` on every component
Every UI component function **and** every content/child lambda must be annotated `@memo`.
The runtime tracks components by callsite; the annotation is what makes that work.

```ts
import { memo } from 'arkui.incremental.runtime.annotations'

@memo
function Card(title: string, @memo content?: () => void): void {   // @memo on the lambda too
    Column({ contentGap: 8 }) {
        Text(title)
        content?.()
    }
}
```

### Pattern 2 — State via `rememberMutableState`, never `@state`
Reactive state comes from `rememberMutableState<T>(initial)` (from
`arkui.incremental.runtime`). Read `.value`, write `.value =`. Do **not** use a `@state`
decorator.

```ts
import { rememberMutableState } from 'arkui.incremental.runtime'

const count = rememberMutableState<number>(0)
count.value = count.value + 1   // assignment triggers re-render of readers
```

### Pattern 3 — NEVER `for`/`while` to build children; use `RepeatByArray`
A loop emits many children from one callsite, which breaks the runtime's child
diffing/reconciliation → missing updates, duplicated/stale children, or crashes. Dynamic
lists must use **`RepeatByArray`**:

```ts
import { RepeatByArray } from 'arkui.incremental.runtime'

RepeatByArray(
    items.value,                            // data source
    (item: Item, i: int) => item.id,        // stable, unique key (NOT array length / shifting index)
    (item: Item, i: int) => { Text(item.label) }   // render one child
)
```
Grids = nested `RepeatByArray` (outer rows, inner cols). Keys must be **stable and unique**.

### Pattern 4 — Imports (hard rules)
**Never** import `@koalaui/skoala` or `@koalaui/runtime`. Substitute:
- `@koalaui/skoala` → `arktsx.graphics`
- `@koalaui/runtime` → `arkui.incremental.runtime`
- memo annotations → `arkui.incremental.runtime.annotations`

### Pattern 5 — Layout with `Row` / `Column` / `ZStack`
```ts
Column({ contentGap: 10, contentAlignment: Alignment.Center }) { ... }   // vertical stack
Row({ contentGap: 10, contentAlignment: Alignment.Center }) { ... }      // horizontal stack
ZStack({ alignment: Alignment.TopRight }) { ... }                        // overlay (z-axis)
```
`contentGap` = spacing between children; `contentAlignment` = cross-axis alignment.
`ZStack` overlays children on the z-axis (SwiftUI `ZStack` / Compose `Box` / Flutter `Stack`):
children occupy the same space in declaration order — first child is the back layer, last child is
the front. `alignment` positions every child (default `Alignment.Center`). Default sizing is
`Wrapped` (sizes to the largest child); pass `sizePolicy: SizePolicy.Stretched` to fill the parent.
Use for badges, corner indicators, scrims, and any background+foreground layering.

### Pattern 6 — Entry points
A runnable app exports a desktop entry and (for mobile) a launcher:
```ts
// Desktop
function main() {
    RunApplication(MyApp, { appTitle: "My App" })   // ApplicationOptions: appTitle, ...
}
// Mobile (Android/OHOS)
export class MainLauncher extends AppEntryLauncher {
    static start(width: long, height: long): void { AppEntryLauncher.start(new MainView(width, height)) }
}
```

---

## Components available (import from `arktsx.ui`)
`Button`, `Text`, `TextField`, `Canvas`, `Image`, `Slider`, `Checkbox`, `Toggle`,
`Dropdown`, `Combobox`, `Tabs`, `Card`, `Divider`, `Spacer`, `Stepper`, `Scrollbar`,
`Calendar`, `Clock`, `QRCode`, plus layout (`Row`, `Column`, `ZStack`, `Container`, `Alignment`)
and app (`RunApplication`, `AppEntryLauncher`, `UserView`, `ApplicationEntry`). Component APIs are
self-documenting in `~/.arkui3/packages/arktsx.ui/lib/{components,layout}/*.ets`.

---

## Minimal runnable app (`lib/main.ets`)
```ts
import { memo } from 'arkui.incremental.runtime.annotations'
import { Column, RunApplication, Alignment, Text, Button } from 'arktsx.ui'
import { rememberMutableState } from 'arkui.incremental.runtime'

@memo
function Counter() {
    const count = rememberMutableState<number>(0)
    Column({ contentGap: 10, contentAlignment: Alignment.Center }) {
        Text(`Clicked ${count.value} times`)
        Button({ text: "+1", onClick: () => { count.value = count.value + 1 } })
    }
}

function main() {
    RunApplication(Counter, { appTitle: "Counter" })
}
```
Run: `arkui3 run -p linux`.

---

## Where to look
- `~/.arkui3/packages/arktsx.ui/lib/components/*.ets` — every component, by example.
- `~/.arkui3/packages/arktsx.ui/docs/LAYOUT_DEVELOPER_GUIDE.md` — layout/styling internals.
- `~/.arkui3/arktsx/sdk/README.md` + `sdk/cli/README.md` — full CLI reference.
- `~/.arkui3/packages/arktsx.ui.demo/` — larger sample apps.

## Troubleshooting
- `arkui3 compile: command not found` → it's `arkui3 build` / `arkui3 run`.
- OHOS build fails on Skia/prebuilt → `unset PANDA_SDK_PATH` and `unset LD_LIBRARY_PATH` first.

### Known compiler pitfalls

#### 🚫 `Alignment.End` / `Alignment.Start` are not enum values
The `Alignment` enum has composite values like `EndCenter`, `EndTop`, `EndBottom` but **not** a bare `Alignment.End`. Use `HorizontalAlignment.End` / `VerticalAlignment.Bottom` directly in `contentHorizontalAlignment`/`contentVerticalAlignment` properties instead.

```ts
// ❌ Wrong
Column({ contentAlignment: Alignment.End })

// ✅ Correct
Column({
    contentHorizontalAlignment: HorizontalAlignment.End,
    contentVerticalAlignment: VerticalAlignment.Bottom,
})
```

Import `HorizontalAlignment` and `VerticalAlignment` from `arktsx.ui`.

#### 🚫 `function` declarations inside `@memo` block hoisting issues
Regular `function` declarations inside a `@memo` component can cause "accessed before initialization" errors when they reference each other (ArkTS hoisting differs from JS). Use `const` arrow functions ordered topologically instead:

```ts
// ❌ Wrong — doEval called before its declaration
function doOp() { if (...) doEval() }
function doEval() { ... }

// ✅ Correct — const arrow functions in dependency order
const doEval = (): void => { ... }
const doOp = (): void => { if (...) doEval() }
```

#### 🚫 `padding` requires `indents()` factory
The `padding` style property expects an `Indents` object created via the `indents()` function, not a plain JS object:

```ts
// ❌ Wrong
Column({ padding: { left: 12, right: 12, top: 8, bottom: 8 } })

// ✅ Correct
import { indents } from 'arktsx.ui'
Column({ padding: indents(12, 8, 12, 8) })  // indents(start, top, end, bottom)
```

#### 🚫 `Color` must come from `arktsx.ui`, not `arktsx.graphics`
Import `Color` from the `arktsx.ui` package (it's re-exported there). Importing directly from `arktsx.graphics` may produce "Cannot find type 'Color'" errors:

```ts
// ❌ Wrong
import { Color } from 'arktsx.graphics'

// ✅ Correct
import { Color } from 'arktsx.ui'
```

#### 🚫 Button `textStyle.color` not supported
The `color` property in `textStyle` (e.g. `textStyle: { fontSize: 22, color: WHITE }`) is rejected by the compiler. Button text color is determined by the theme and cannot currently be overridden inline. Use `textStyle` only for `fontSize` and other non-color text properties.

#### 🚫 Button `color` property controls background fill, not text
Setting `color` directly on a `Button` style controls the **background fill** (equivalent to `backgroundColor`), not the text color. For `ButtonViewType.Filled`, omit `color` to let the theme use its default (white-on-primary) — or set it when you want to tint the button fill itself.