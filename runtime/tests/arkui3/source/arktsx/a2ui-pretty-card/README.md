# @arktsx/a2ui-pretty-card

An OpenHarmony **HAR** that exports an ArkUI component, `A2UIPrettyCard({ endpoint })`. The
component embeds an ArkUI3 application (a guest Panda VM) that renders an A2UI surface, and
forwards `endpoint` to it as user data.

It ships as a **standalone `.har`** — consumed by an arbitrary OHOS app through a single
`file:` dependency, *not* as a package inside the arkui3 SDK — so it must be self-contained:
the guest's full native runtime is bundled into the HAR itself (see "Self-contained HAR dependency").

## Exported component

```ts
import { A2UIPrettyCard } from 'a2uiprettycard'

Column(undefined) {
    A2UIPrettyCard({ endpoint: 'ws://host:4000/smarty/ws' })
}
```

`A2UIPrettyCard` is backed by `ArktsXComponent`; the card itself is rendered by the A2UI renderer driven by the endpoint's A2UI stream.

```ts
ArktsXComponent({
    appEntryClass: 'arktsx.a2ui-pretty-card.main.MainLauncher',
    userData: { 'endpoint': this.endpoint },
})
```

The guest app entry class is `arktsx.a2ui-pretty-card.main.MainLauncher`, whose
`start(width: long, height: long, userData: string)` receives the endpoint parsed from JSON.

## Building the HAR

The HAR build is a three-step chain, driven from `package.json`:

| Script | What it does |
| --- | --- |
| `build:arktsxcomponent` | Builds the `arktsxcomponent` HAR (the framework glue) |
| `bundle:libs` | Vendors native libs and the dependency HAR (see below) |
| `build:har` | Full chain: `build:arktsxcomponent && bundle:libs && arkui3 build -p ohos -t har` |
| `build:har:ci` | CI variant: `bundle:libs && arkui3 build -p ohos -t har` (assumes `build:arktsxcomponent` already ran) |

### `bundle:libs` — self-contained native set

A HAR ships only its own `libs/` and `rawfile/`; it does not flatten the `.so` of its own
dependency HARs (that happens only when the final HAP is assembled). So
`platforms/ohos/scripts/bundle_libs.mjs` copies everything the guest Panda VM needs into this
module, in three stages:

1. Reuses arktsxcomponent's `bundle_libs.mjs` (via `--target`) to vendor the Panda VM runtime
   `.so` set and `etsstdlib.abc`.
2. Bundles the remaining native libs from a hardcoded list — the framework glue
   (`libarktsxcomponent`, `libc++_shared`, `libGraphicsNativeModule`) and each per-package
   native module (Libc, Cv, Video, Compress, WebView, Audio, Haptics, Camera, Curl, Sqlite) —
   for **32 `.so`** total in `libs/arm64-v8a/`.
3. Copies the built `arktsxcomponent.har` into `platforms/ohos/hars/`.

## Self-contained HAR dependency

The manifest `platforms/ohos/oh-package.json5` declares:

```json5
"dependencies": {
    "arktsxcomponent": "file:./hars/arktsxcomponent.har"
}
```

Because `assembleHar` packages the `hars/` directory into the output `.har`, the dependency
`.har` travels *inside* the `a2uiprettycard.har` (`package/hars/arktsxcomponent.har`). A consumer's
ohpm resolves the relative `file:` path against the extracted package tree, so a single
`file:` dependency on `a2uiprettycard.har` resolves transitively — no registry, no source
sharing.

## The nested demo app

`app/` is a nested HAP host application (a separate hvigor project) that consumes the built HAR
as a working demo. Its entry module declares only the HAR itself:

```json5
// app/entry/oh-package.json5
"dependencies": {
    "a2uiprettycard": "file:../../platforms/ohos/build/default/outputs/default/a2uiprettycard.har"
}
```

and embeds the card:

```ts
// app/entry/src/main/ets/pages/Index.ets
import { A2UIPrettyCard } from 'a2uiprettycard'

// ...
A2UIPrettyCard({ endpoint: 'ws://smarty-demo.example:4000/smarty/ws' })
```

The demo exists to prove the HAR is self-contained: the app installs and runs with that single
`file:` dependency, because the nested `hars/arktsxcomponent.har` travels inside
`a2uiprettycard.har`.

| Script | What it does |
| --- | --- |
| `build:app` | Builds the demo HAP |
| `run:app` | Installs and launches the demo on the connected device |
| `stop:app` | Stops the demo |
| `app:all` | `build:har && build:app && run:app` |
