---
name: ohos-app-runner
description: Build, sign, install, run, debug raw OpenHarmony ArkUI application.
---

# About

The skill helps to develop raw `OpenHarmony` `ArkUI` application using the `oh-tool` and `hdc` utilities.

Available actions:
- Download SDK and tools
- Build, sign, run, stop via `oh-tool`
- Inspect app data on device
- Inspect UI (dump hierarchy, click, type, swipe, screenshot)
- Stream and filter logs via hilog

# oh-tool

The `oh-tool` CLI manages the OpenHarmony SDK, command-line tools, and application lifecycle.
See `./README.md` for full command reference.

## Local SDK & tools

The OpenHarmony SDK and `hdc` are installed locally in the repo, organized by API version:

| Tool | Path |
|------|------|
| SDK  | `arktsx/tools/ohos/sdk/<apiVersion>/` (e.g. `20/` or `26.0.0/`) |
| hdc  | `arktsx/tools/ohos/sdk/<apiVersion>/toolchains/hdc` |

Use the local `hdc` for device commands (list targets, shell, file recv, screenshot, etc).
`oh-tool` auto-discovers the SDK via its own configuration.

# Signing

`oh-tool` uses default (or user) certificate to sign the application and requires that the project's `build-profile.json5` has empty `signingConfigs`:
```
"signingConfigs": []
```
Keep the product-level `"signingConfig": "default"` reference. With an empty `signingConfigs` hvigor skips its own `SignHap` task and produces `entry-default-unsigned.hap`; `oh-tool build` then signs it with the SDK stock certificate (`<sdk>/toolchains/lib/OpenHarmony.p12`).

A non-empty `signingConfigs` whose `.p7b` profile was issued for a different `bundleName` fails at `SignHap` with:
`00303074 Configuration Error: The bundleName in app.json5/hvigorfile.ts does not match the bundleName in the generated SigningConfigs`.

# OHOS SDK config

## SDK version

When OpenSource `OpenHarmony SDK` (available on [nexus](https://nexus.cn.bz-openlab.ru)) is used to build the application, the project's `build-profile.json5` should contain the following settings.

For API < 24 (e.g. SDK 6.0.0.49, API 20) — numeric value:

```
"products": [
    {
        "name": "default",
        "signingConfig": "default",
        "compatibleSdkVersion": 20,
        "targetSdkVersion": 20,
        "compileSdkVersion": 20,
        "runtimeOS": "OpenHarmony",
        "arkTSVersion": "1.1",
        "buildOption": {
            "strictMode": {
            "caseSensitiveCheck": true,
            "useNormalizedOHMUrl": true
            }
        }
    }
]
```

For API >= 24 (e.g. SDK 26.0.0.x, API 26) — string value:

```
        "compatibleSdkVersion": "26.0.0",
        "targetSdkVersion": "26.0.0",
        "compileSdkVersion": "26.0.0",
```

A numeric value with API >= 26 (e.g. `"compileSdkVersion": 26`) makes hvigor fail at configuration time with:
`Error Code: 00308018 — api version parameter is illegal! Expected format: <major>[.<minor>][.<patch>]` (API >= 26 requires the dot `major.minor.feature` format).

The SDK version should match the installed SDK's API level (see locally installed versions under `~/OpenHarmony/sdk/`). If the required SDK version is not installed, download it with `oh-tool`:

```bash
# List all available artifact versions
oh-tool download -a sdk -l
oh-tool download -a tools -l

# Download a specific version
oh-tool download -a sdk -v 26.0.0.24
```

The ArkTS version should either be `1.1` (to target the `dynamic` ArkUI runtime) or `1.2` (to target the `static` ArkUI runtime); the nexus SDK `26.0.0.28` supports both. Older `26.0.0.x` SDK builds (e.g. `26.0.0.24`) lack the ArkTS 1.2 interop tooling and fail at `GenerateInteropContext` with `Cannot find module .../ets-loader/lib/fast_build/ark_compiler/interop/run_declgen_standalone.js` — with such SDKs use `1.1` or update the SDK. `oh-tool create` handles this format automatically when scaffolding a project.

## OS version

Get the device's OS image version and release info:

```bash
hdc shell param get const.product.os.dist.version
hdc shell param get const.product.os.dist.releasetype
hdc shell param get const.product.os.dist.apiversion
hdc shell param get const.product.incremental.version
```

# Package registry config files

`npm` uses this registry config:
```bash
 cat ~/.npmrc
```

`ohpm` uses this registry config:
```bash
 cat ~/.ohpm/.ohpmrc
```
It's often required to specify registry per domain, e.g.:

`@ohos:registry=https://repo.harmonyos.com/npm/`

# App data on device

Two `files/` directories on the device:

- App-level `/data/app/el2/100/base/<bundle>/files/` — returned by
  `ApplicationContext.filesDir`, shared across all HAP modules in the app.
- HAP-level `/data/app/el2/100/base/<bundle>/haps/entry/files/` — returned
  by `UIAbilityContext.filesDir`, scoped to the entry module.

```bash
bundleName=$(jq -r '.app.bundleName' AppScope/app.json5)
echo "app files:"
hdc shell "ls -laR /data/app/el2/100/base/$bundleName/files/"
echo "hap files:"
hdc shell "ls -laR /data/app/el2/100/base/$bundleName/haps/entry/files/"
```

# Inspect UI

Use `hdc shell uitest` to dump the UI hierarchy and perform actions on the device.

## Dump screen hierarchy

```bash
hdc shell uitest dumpLayout
# Returns: DumpLayout saved to:/data/local/tmp/layout_XXX.json
hdc file recv /data/local/tmp/layout_XXX.json .
```

The JSON includes `type`, `text`, `bounds`, `clickable`, `children` for each element.

## UI actions

| Action | Command |
|--------|---------|
| Click | `hdc shell uitest uiInput click <x> <y>` |
| Double click | `hdc shell uitest uiInput doubleClick <x> <y>` |
| Long click | `hdc shell uitest uiInput longClick <x> <y>` |
| Type text | `hdc shell uitest uiInput inputText <x> <y> <text>` |
| Swipe | `hdc shell uitest uiInput swipe <x1> <y1> <x2> <y2> [duration_ms]` |
| Drag | `hdc shell uitest uiInput drag <x1> <y1> <x2> <y2> [duration_ms]` |
| Home | `hdc shell uitest uiInput keyEvent Home` |
| Back | `hdc shell uitest uiInput keyEvent Back` |

Coordinates: origin `(0,0)` at top-left, X increases right, Y increases downward. Find coordinates from the dumped layout JSON bounds.

## Capture screenshot

```bash
hdc shell snapshot_display -f /data/local/tmp/screen.jpeg
hdc file recv /data/local/tmp/screen.jpeg .
```

# Logging

`oh-tool log` streams or clears device logs:

```bash
# Stream logs filtered by bundle name
oh-tool log -p <project>

# Clear hilog buffer
oh-tool log -r

# Filter by hilog tag
oh-tool log -t MyTag
```

Low-level hilog commands:

```bash
# Disable private info
hdc shell hilog -p off

# Clear the buffer
hdc shell hilog -r

# Filter by level (ERROR only) — log via console.error (or native LOGE) to avoid buffer overflow dropping messages
hdc shell hilog -b E

# Save to file (-x: non-blocking, exits after printing buffered logs)
hdc shell hilog -x > log.txt
```

# Samples

Use these ArkUI application samples for reference:
https://gitee.com/openharmony/applications_app_samples/tree/master/code


# Docs:

## UI Development (ArkTS-based Declarative Development Paradigm)
https://developer.huawei.com/consumer/en/doc/harmonyos-guides/arkts-ui-development-overview
https://developer.huawei.com/consumer/en/doc/harmonyos-guides/arkts-ui-development

## Using NDK APIs to Build UIs
https://developer.huawei.com/consumer/en/doc/harmonyos-guides/ndk-build-ui-overview
https://developer.huawei.com/consumer/en/doc/harmonyos-guides/arkts-use-ndk