# ArkUI3 SDK — `arkui3` CLI

CLI tool for building and running ArkTS applications across multiple platforms.

## Install

```bash
cd arktsx/sdk
npm run compile               # compile TypeScript
npm link                      # makes `arkui3` available globally
```

Without `npm link` — use `node dist/arkui3.js` directly:

```bash
cd arktsx/sdk
node dist/arkui3.js -h
```

## Usage

All commands run from the project root (where `arkts.yml` lives):

```bash
cd arktsx/chat
arkui3 build
arkui3 run
```

### `arkui3 build`
(partially supported)

Compile ArkTS → `.abc` bytecode:

### `arkui3 run`

Build a platform-specific artifact, install on device, and launch:

```bash
arkui3 run                         # host platform: linux, or macos on a Mac
arkui3 run -p macos                # build the bundle → launch (arm64)
arkui3 run -p android              # build .apk → adb install → launch
arkui3 run -p ohos                 # build .hap
arkui3 run -p ios                  # build .ipa
```

On linux, `--arch x64|arm64` (also on `arkui3 build`) selects the bundle
architecture. The host build is the default; another architecture picks up
the app's cross toolchain `platforms/linux/linux_<arch>.cmake` (edit the
compilers/sysroot there) and a separate `build/<arch>/<mode>` tree.
On macos only the host (arm64) build exists: the Panda SDK ships the
`macos_arm64_host_tools` slice only, so other `--arch` values are rejected.

Both desktop platforms build through the same Flutter-style schema: plugins
resolved into `platforms/<os>/arkui/`, cmake configuring/building/installing a
self-contained `platforms/<os>/build/<arch>/<mode>/bundle/`, and the bundle's
executable launched directly (no `arkts run` at runtime).

Both desktop bundles are **host-native** — linux compiles with the host linux
toolchain and ELF modules, macos with Apple clang and Mach-O modules — so
`-p linux` requires a linux host and `-p macos` a macOS host. With `-p` omitted
the host platform is selected (macos on darwin, linux elsewhere); a foreign
host is rejected up front with a hint (otherwise a linux build on macOS would
die in Apple's linker with `ld: unknown options: --no-as-needed`).

### `arkui3 create`

Scaffold a new project from a template:

```bash
arkui3 create my-app
arkui3 create my-app -p ./projects
```

## Tool subcommands

`arkui3 tool` is an aggregation point for small single-purpose utilities
that don't warrant a top-level subcommand. Running `arkui3 tool` with no
subcommand prints help and exits non-zero.

### `arkui3 tool bundle-resource`

Bundle ArkTS resources for an Android application. Invoked by the
`arkts.android.app` Gradle plugin via the SDK's `bin/android-bundle-resources`
proxy scripts. Spawns `arkts build --platform android` in the project
directory and emits `<out_dir>/assets/abc/app.abc`.

```bash
arkui3 tool bundle-resource --platform android <project_dir> <out_dir>
```

`arkts` must be on PATH. The Gradle plugin wires `<out_dir>/assets`,
`<out_dir>/res`, and `<out_dir>/jniLibs` into AGP source sets; this command
only populates the `assets/abc/app.abc` artifact.

For in-source Android builds, point the plugin at the SDK bin/ proxies via
`ARKUI3_SDK_ROOT=<repo>/arktsx/sdk` (or `arkts { sdkRoot.set(...) }`).

### `arkui3 tool generate-plugins`

Resolve the project's dependency closure into a desktop platform's plugin
files (the Flutter `generated_plugins.cmake` analog). `arkui3 build -p linux`
and `-p macos` run it before configuring cmake:

- `platforms/<os>/arkui/generated_plugins.cmake` — `ARKUI_PLUGIN_LIST` plus
  the `add_subdirectory`/link/bundle loop, and (macOS) the `.dylib` alias
  install block for linked modules (committed);
- `platforms/<os>/arkui/ephemeral/generated_config.cmake` — app entry module
  and the CLI command the cmake assemble action runs (generated);
- `platforms/<os>/arkui/ephemeral/.plugin_symlinks/<package>` — links to each
  resolved package root (generated).

The dependency walk uses the toolchain platform id — `darwin-macos` for
macos — while the directories keep the CLI name.

```bash
arkui3 tool generate-plugins <project_dir> --platform linux|macos
```

### `arkui3 tool assemble`

Stage everything the platform cmake build expects from the toolchain (the
`flutter assemble` analog). Invoked by the `arkui3_assemble` target in
`platforms/<os>/arkui/CMakeLists.txt`:

- `<out_dir>/assets/abc/*.abc` + `<out_dir>/assets/resources/...` — the bundle
  pipeline (compiles the app, copies declared assets, collects hooks);
- `<out_dir>/lib/*.so` — hook libraries + the plugin-bundled native modules
  (`libarkruntime` and its siblings are copied from the Panda host tools:
  `.so` on linux, `.dylib` on macos);
- `platforms/<os>/arkui/ephemeral/arkui_<os>/launcher.h` — framework headers
  included by the runner.

```bash
arkui3 tool assemble <project_dir> <out_dir> --platform linux|macos [--arch x64|arm64]
```

`--arch` selects the Panda runtime slice (`linux_host_tools` /
`linux_arm64_host_tools` / `macos_arm64_host_tools`) staged into `<out_dir>/lib`
and the `hook/build.yml` architecture the native assets are collected for. It
defaults to the host; the cmake `arkui3_assemble` target passes the app's
`ARKUI3_TARGET_ARCH`, which comes from the cross toolchain
(`platforms/linux/linux_<arch>.cmake`) or, for host builds, from the
CLI-written `arkui/ephemeral/generated_config.cmake`. `tool assemble` is the
single validation point: unsupported values are rejected, and `arch` other
than the host fails with a hint until per-arch native modules ship (macOS has
no x64 Panda slice yet).

## Supported platforms

| Platform | Command           | Requirements                                   |
|----------|-------------------|------------------------------------------------|
| linux    | `-p linux`        | —                                              |
| macos    | `-p macos`        | macOS (arm64; cmake + the `@panda/sdk-darwin` slice) |
| android  | `-p android`      | `ANDROID_SDK` env var                          |
| ohos     | `-p ohos`         | `OHOS_SDK_HOME`, `OHOS_TOOLS_HOME` env vars    |
| ios      | `-p ios`          | macOS + Xcode                                  |

## Environment variables

- `ANDROID_SDK`     — path to Android SDK (e.g. `~/Android/Sdk`), used for both `gradlew` and `adb`.
- `OHOS_SDK_HOME`   — path to OpenHarmony SDK (API, build toolchain, hdc)
- `OHOS_TOOLS_HOME` — path to OpenHarmony command-line tools (hvigor, ohpm)

## SDK structure

```
arktsx/sdk/
├── src/
│   ├── arkui3.ts                     # Entry point
│   ├── config.ts                     # arkts.yml reader
│   ├── runners/                      # Build/launch strategies
│   │   ├── runner.ts                 # Abstract base Runner
│   │   ├── desktop-runner.ts         # Shared cmake+bundle flow (linux, macos)
│   │   ├── index.ts                  # Factory (Map keyed by platform)
│   │   ├── android-runner.ts         # gradlew + adb
│   │   ├── linux-runner.ts
│   │   ├── macos-runner.ts
│   │   ├── ohos-runner.ts
│   │   └── ios-runner.ts
│   ├── app-infos/                    # Platform config readers
│   │   ├── app-info.ts               # AppInfo interface
│   │   ├── android-info.ts           # parse build.gradle + AndroidManifest
│   │   ├── ohos-info.ts              # parse module.json5
│   │   └── ios-info.ts               # parse Info.plist
│   ├── commands/
│   │   ├── run.ts
│   │   ├── build.ts
│   │   └── create.ts
│   └── utils/
│       └── spawn.ts                  # child_process.spawn wrapper
└── package.json
```

## Adding a new platform

1. Create `src/runners/my-platform-runner.ts`, extend `Runner`
2. Create `src/app-infos/my-platform-info.ts`, implement `AppInfo`
3. Register both in `runners/index.ts` and `app-infos/index.ts`
