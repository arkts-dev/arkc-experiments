#!/usr/bin/env bash
set -euo pipefail

ARKSDK_VERSION="${ARKSDK_VERSION:-latest}"
ARKSDK_BASE="https://nexus.cn.bz-openlab.ru:10443/repository/arkui3-sdk/arkui3-sdk"
ARKSDK_HOME="${ARKSDK_HOME:-$HOME/.arkui3}"
UNINSTALL=false

# ---- Parse arguments ----
while test $# -gt 0; do
    case $1 in
        --tag | --version)
            ARKSDK_VERSION="$2"
            shift
            ;;
        --platform)
            PLATFORM="$2"
            shift
            ;;
        --arch)
            ARCH="$2"
            shift
            ;;
        --uninstall)
            UNINSTALL=true
            ;;
        *)
            echo "  Unknown option: $1"
            echo "  Usage: install.sh [--tag <version>] [--platform <macos|linux>] [--arch <arm64|x64>] [--uninstall]"
            exit 1
            ;;
    esac
    shift
done

# With the default layout each version lives in ~/.arkui3-<version> and
# ~/.arkui3 is a symlink to the active one — upgrades and rollbacks are a
# single link toggle. An explicit ARKSDK_HOME keeps the legacy flat install.
if [ "$ARKSDK_HOME" = "$HOME/.arkui3" ]; then
    LEGACY_FLAT=false
else
    LEGACY_FLAT=true
fi

ARKUI3_LINK="$HOME/.local/bin/arkui3"

echo ""
echo "  ArkUI3 SDK Installer"
echo ""

# ---- Uninstall ----
if [ "$UNINSTALL" = true ]; then
    if [ "$LEGACY_FLAT" = false ]; then
        echo "  Removing ~/.arkui3 (link) and ~/.arkui3-* version directories ..."
        rm -f "$HOME/.arkui3"
        for d in "$HOME"/.arkui3-*.staging "$HOME"/.arkui3-[0-9]*; do
            [ -e "$d" ] && rm -rf "$d" || true
        done
    else
        echo "  Removing $ARKSDK_HOME ..."
        rm -rf "$ARKSDK_HOME"
    fi
    echo "  Removing $ARKUI3_LINK ..."
    rm -f "$ARKUI3_LINK"
    echo ""
    echo "  ✔ ArkUI3 SDK uninstalled"
    exit 0
fi

# ---- Determine platform and architecture ----
if [ -z "${PLATFORM:-}" ]; then
    case "$(uname -s)" in
        Linux*)  PLATFORM="linux" ;;
        Darwin*) PLATFORM="macos" ;;
        *)       echo "  Error: unsupported platform \"$(uname -s)\""; exit 1 ;;
    esac
fi
if [ -z "${ARCH:-}" ]; then
    case "$(uname -m)" in
        x86_64)          ARCH="x64" ;;
        arm64|aarch64)   ARCH="arm64" ;;
        *)               echo "  Error: unsupported architecture \"$(uname -m)\""; exit 1 ;;
    esac
fi

# ---- Resolve version ----
if [ -z "${ARKSDK_VERSION:-}" ] || [ "$ARKSDK_VERSION" = "latest" ]; then
    LATEST_VERSION_URL="$ARKSDK_BASE/latest.version"
    echo "  Resolving latest version ..."
    ARKSDK_VERSION=$(curl -sS --fail --max-time 10 "$LATEST_VERSION_URL" | tr -d '[:space:]')
    if [ -z "$ARKSDK_VERSION" ]; then
        echo "  Error: could not resolve latest version from $LATEST_VERSION_URL"
        exit 1
    fi
    echo "  Latest version: $ARKSDK_VERSION"
fi
# The version string (from the server or the caller) flows into $HOME paths
# used by rm -rf / mv below — accept strict x.y.z only.
if ! printf '%s' "$ARKSDK_VERSION" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$'; then
    echo "  Error: invalid version string \"${ARKSDK_VERSION}\" (expected x.y.z)."
    exit 1
fi
case "${PLATFORM}-${ARCH}" in
    linux-x64)   SDK_FILE="arkui3-sdk-linux-x64.zip" ;;
    macos-arm64) SDK_FILE="arkui3-sdk-macos-arm64.zip" ;;
    linux-arm64) SDK_FILE="arkui3-sdk-linux-arm64.zip" ;;
    *) echo "  Error: unsupported combination ${PLATFORM}/${ARCH}."
       echo "  Supported: linux/x64, macos/arm64, linux/arm64"
       exit 1
       ;;
esac
ARKSDK_URL="${ARKSDK_URL:-$ARKSDK_BASE/$ARKSDK_VERSION/$SDK_FILE}"

# ---- Node.js ----
if ! command -v node &>/dev/null; then
    echo "  Error: Node.js >= 18 not found. Install from https://nodejs.org/"
    exit 1
fi
echo "  ✔ Node.js $(node --version)"

# ---- Download & extract into a staging directory ----
# The existing installation is never touched until the staged SDK verifies.
if [ "$LEGACY_FLAT" = false ]; then
    STAGING="$HOME/.arkui3-${ARKSDK_VERSION}.staging"
    TARGET_DIR="$HOME/.arkui3-${ARKSDK_VERSION}"
else
    STAGING="${ARKSDK_HOME}.staging"
    TARGET_DIR="$ARKSDK_HOME"
fi
rm -rf "$STAGING"

echo "  Version:   ${ARKSDK_VERSION}"
echo "  Platform:  ${PLATFORM} / ${ARCH}"
echo "  Downloading SDK ..."
# mktemp: a predictable /tmp path is a symlink-race target on shared machines
DOWNLOAD_FILE=$(mktemp "${TMPDIR:-/tmp}/arksdk-download.XXXXXX")
if ! curl -fSL --retry 3 --retry-delay 2 -# "$ARKSDK_URL" -o "$DOWNLOAD_FILE"; then
    echo "  Error: download failed. Existing installation left untouched."
    rm -f "$DOWNLOAD_FILE"
    exit 1
fi

# Verify the checksum published next to the zip (sdk.mjs uploads it); older
# SDKs without one fall through with a warning.
if curl -sS --fail --max-time 10 -o "${DOWNLOAD_FILE}.sha256" "${ARKSDK_URL}.sha256"; then
    echo "  Verifying checksum ..."
    if command -v sha256sum >/dev/null 2>&1; then
        ACTUAL=$(sha256sum "$DOWNLOAD_FILE" | awk '{print $1}')
    else
        ACTUAL=$(shasum -a 256 "$DOWNLOAD_FILE" | awk '{print $1}')
    fi
    EXPECTED=$(awk '{print $1}' "${DOWNLOAD_FILE}.sha256" | tr '[:upper:]' '[:lower:]')
    if [ "$ACTUAL" != "$EXPECTED" ]; then
        echo "  Error: checksum mismatch. Existing installation left untouched."
        rm -f "$DOWNLOAD_FILE" "${DOWNLOAD_FILE}.sha256"
        exit 1
    fi
else
    echo "  Warning: no checksum published for this SDK; skipping verification."
fi

echo "  Checking archive ..."
if ! unzip -tqq "$DOWNLOAD_FILE" >/dev/null; then
    echo "  Error: downloaded archive is corrupt (transfer truncated?). Existing installation left untouched."
    rm -f "$DOWNLOAD_FILE" "${DOWNLOAD_FILE}.sha256"
    exit 1
fi

echo "  Extracting to staging ..."
mkdir -p "$STAGING"
unzip -q -o "$DOWNLOAD_FILE" -d "$STAGING"
rm -f "$DOWNLOAD_FILE" "${DOWNLOAD_FILE}.sha256"

# Handle nested arksdk/ directory inside the zip
if [ -d "$STAGING/arksdk" ] && [ ! -f "$STAGING/arktsx/sdk/cli/dist/arkui3.js" ]; then
    mv "$STAGING/arksdk"/* "$STAGING/"
    mv "$STAGING/arksdk"/.[!.]* "$STAGING/" 2>/dev/null || true
    rmdir "$STAGING/arksdk"
fi

# Handle nested sdk/ directory inside the zip (legacy archives)
if [ -d "$STAGING/sdk" ] && [ ! -f "$STAGING/arktsx/sdk/cli/dist/arkui3.js" ]; then
    mv "$STAGING/sdk"/* "$STAGING/"
    mv "$STAGING/sdk"/.[!.]* "$STAGING/" 2>/dev/null || true
    rmdir "$STAGING/sdk"
fi

# ---- Verify the staged SDK before touching anything ----
STAGED_JS="$STAGING/arktsx/sdk/cli/dist/arkui3.js"
if [ ! -f "$STAGED_JS" ]; then
    echo "  Error: staged SDK is incomplete (missing arktsx/sdk/cli/dist/arkui3.js)."
    echo "  Existing installation left untouched."
    rm -rf "$STAGING"
    exit 1
fi
echo "  Verifying staged CLI ..."
if ! timeout 60 node "$STAGED_JS" --help >/dev/null 2>&1; then
    echo "  Error: staged SDK CLI failed to start (node $STAGED_JS --help)."
    echo "  Existing installation left untouched."
    rm -rf "$STAGING"
    exit 1
fi
echo "  ✔ Staged SDK verified"

# ---- Swap in: promote staging, then toggle the active link ----
rm -rf "$TARGET_DIR"
mv "$STAGING" "$TARGET_DIR"

if [ "$LEGACY_FLAT" = false ]; then
    # Migrate a legacy real ~/.arkui3 directory to a versioned one, then toggle
    if [ -d "$HOME/.arkui3" ] && [ ! -L "$HOME/.arkui3" ]; then
        OLD_VERSION=$(node -e "console.log(require('$HOME/.arkui3/arktsx/sdk/cli/package.json').version)" 2>/dev/null || echo "legacy")
        mv "$HOME/.arkui3" "$HOME/.arkui3-${OLD_VERSION}"
        echo "  Previous flat installation moved to ~/.arkui3-${OLD_VERSION}"
    fi
    ln -sfn "$TARGET_DIR" "$HOME/.arkui3"
    echo "  ✔ ~/.arkui3 -> ~/.arkui3-${ARKSDK_VERSION}"
fi

# ---- Symlink arkui3 to ~/.local/bin ----
# Points through ~/.arkui3 (or ARKSDK_HOME), so version toggles need no relink.
mkdir -p "$HOME/.local/bin"
ln -sf "$ARKSDK_HOME/arktsx/sdk/cli/dist/arkui3.js" "$ARKUI3_LINK"
chmod +x "$ARKSDK_HOME/arktsx/sdk/cli/dist/arkui3.js"

# ---- Output ----
echo ""
echo "  ╔═══════════════════════════════════════╗"
echo "  ║   ArkUI3 SDK installed                 ║"
echo "  ╚═══════════════════════════════════════╝"
echo ""
echo "  SDK:     $TARGET_DIR"
if [ "$LEGACY_FLAT" = false ]; then
    echo "  Active:  ~/.arkui3 -> ~/.arkui3-${ARKSDK_VERSION}"
    echo "  Rollback: ln -sfn \$HOME/.arkui3-<old-version> \$HOME/.arkui3"
fi
echo "  arkui3:  $ARKUI3_LINK"
echo ""
echo "  Add to your PATH (one-time):"
echo "    export PATH=\"\$HOME/.local/bin:\$PATH\""
echo ""
echo "  Quick start:"
echo "    arkui3 create my-app"
echo "    cd my-app"
echo "    arkui3 run -p linux"
echo "    arkui3 run -p android"
echo "    arkui3 run -p ohos"
echo ""
