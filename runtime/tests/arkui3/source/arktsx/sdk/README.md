# ArkUI3 CLI — `arkui3`

CLI tool for creating, building, and running ArkTS applications across multiple platforms.

## Install

Install the latest SDK:

```bash
curl -fsSL https://gitee.com/rri_opensource/arkui3/raw/master/arktsx/sdk/install.sh | bash
```

Install a specific version:

```bash
curl -fsSL https://gitee.com/rri_opensource/arkui3/raw/master/arktsx/sdk/install.sh | bash -s -- --tag 1.0.0
```

Or via environment variable:

```bash
ARKSDK_VERSION=1.0.0 curl -fsSL https://gitee.com/rri_opensource/arkui3/raw/master/arktsx/sdk/install.sh | bash
```

The installer auto-detects your platform and architecture and downloads the matching SDK:
`linux/x64` → `arkui3-sdk-linux-x64.zip`, `macos/arm64` → `arkui3-sdk-macos-arm64.zip`, `linux/arm64` → `arkui3-sdk-linux-arm64.zip`.

To override auto-detection, pass `--platform` and `--arch`:

```bash
# Force a specific platform/arch
curl -fsSL https://gitee.com/rri_opensource/arkui3/raw/master/arktsx/sdk/install.sh | bash -s -- --platform linux --arch arm64
```

The SDK is installed to `~/.arkui3` and a symlink is created at `~/.local/bin/arkui3`.
If an older version exists, it is removed automatically before installing.
Add `~/.local/bin` to your `PATH` if not already there:

```bash
export PATH="$HOME/.local/bin:$PATH"
```

## Commands

### `arkui3 create <name>`

Scaffold a new project from a template:

```bash
arkui3 create my-app
cd my-app
```

### `arkui3 run`

Build and launch on a target device:

```bash
arkui3 run -p linux
arkui3 run -p android              # build .apk → install → launch
arkui3 run -p ohos                 # build .hap → install → launch
```

## Platforms

| Flag         | Target    |
|--------------|-----------|
| `-p linux`   | Linux     |
| `-p android` | Android   |
| `-p ohos`    | OpenHarmony |

## Uninstall

```bash
install.sh --uninstall
# or manually:
rm -rf ~/.arkui3 ~/.local/bin/arkui3
```

## Requirements

- Node.js >= 18
- Commands run from a project root that contains `arkts.yml`
