#!/usr/bin/env bash
#
# Copyright (c) 2026 Huawei Device Co., Ltd.
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
# http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.
#
# set -euo pipefail  # disabled — handled per-test

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

if [ "$PWD" != "$SCRIPT_DIR" ]; then
    # .ohconf.json is by default searched in the current working directory
    echo "error: this test must be run from its containing directory: $SCRIPT_DIR" >&2
    exit 1
fi

OH_TOOL="$SCRIPT_DIR/../dist/oh-tool"
OHCONF="$SCRIPT_DIR/../.ohconf.json"
PKG="$SCRIPT_DIR/../package.json"

RED='\033[0;31m'
GREEN='\033[0;32m'
CYAN='\033[0;36m'
YELLOW='\033[0;33m'
NC='\033[0m'

PASS=0
FAIL=0
VERBOSE=false

# parse options
while [ $# -gt 0 ]; do
    case "$1" in
        -v|--verbose) VERBOSE=true ;;
        *) echo "unknown option: $1" >&2; exit 1 ;;
    esac
    shift
done

log()    { echo -e "\n${CYAN}$*${NC}"; }
log_cmd() { echo -e "\n${CYAN}\$ oh-tool $*${NC}"; }
pass() { echo -e "  ${GREEN}PASS${NC} $*"; PASS=$((PASS + 1)); }
fail() { echo -e "  ${RED}FAIL${NC} $*"; FAIL=$((FAIL + 1)); }
warn() { echo -e "  ${YELLOW}WARN${NC} $*"; }

# print subcommand output when verbose
maybe_log() {
    if $VERBOSE; then
        local out="$1"
        if [ -n "$out" ]; then
            echo "$out"
        fi
    fi
}

# Run a command, capture stdout+stderr into $OUT.
# When verbose, also stream to stderr in real time via tee.
capture() {
    if $VERBOSE; then
        OUT="$("$@" 2>&1 | tee /dev/stderr)"
    else
        OUT="$("$@" 2>&1)"
    fi
}

# Strip Message.info/error/warning prefix symbols (e.g. "› /path" → "/path")
strip_prefix() {
    sed -E 's/^[✔ℹ›﹗✘] //'
}

assert_out() {
    local desc="$1" expected="$2" actual="$3"
    actual="$(echo "$actual" | strip_prefix)"
    if [ "$actual" = "$expected" ]; then
        pass "$desc"
    else
        fail "$desc (expected '$expected', got '$actual')"
    fi
}

assert_contains() {
    local desc="$1" pattern="$2" actual="$3"
    if echo "$actual" | grep -qF "$pattern"; then
        pass "$desc"
    else
        fail "$desc (expected to contain '$pattern')"
    fi
}

assert_path_exists() {
    local desc="$1" path="$2"
    path="$(echo "$path" | strip_prefix)"
    if [ -n "$path" ] && [ -e "$path" ]; then
        pass "$desc → $path"
    else
        fail "$desc (path missing: '$path')"
    fi
}

read_json_str() {
    local file="$1" key="$2"
    node -e "process.stdout.write(require('$file').$key || '')" 2>/dev/null || true
}

# expected values
PKG_VER="$(read_json_str "$PKG" version)"
SDK_VER="$(read_json_str "$OHCONF" sdk_version)"
TOOLS_VER="$(read_json_str "$OHCONF" tools_version)"

APP_DIR="${TMPDIR:-/tmp}/oh-tool-test-app"
HAP="$APP_DIR/entry/build/default/outputs/default/entry-default-signed.hap"

# extract paths from "is found at <path>" lines (reads stdin)
found_at() { grep -o 'is found at .*' | sed 's/.*is found at //'; }

# ---------- version ----------
log_cmd '--version'
if capture "$OH_TOOL" --version; then
    VER=$(echo "$OUT" | strip_prefix)
    assert_out "prints version → $VER" "$PKG_VER" "$VER"
else
    fail "--version option failed (exit=$?): $OUT"
fi

# ---------- download ----------
log_cmd 'download'
if capture "$OH_TOOL" download; then
    if echo "$OUT" | grep -qE "is found at|successfully"; then
        SDK_PATH=$(echo "$OUT" | found_at | head -1)
        TOOLS_PATH=$(echo "$OUT" | found_at | tail -1)
        pass "discovers SDK → $SDK_PATH"
        pass "discovers tools → $TOOLS_PATH"
    else
        fail "download: neither SDK nor tools discovered"
        echo "DEBUG raw output: $OUT" >&2
    fi
else
    fail "download failed (exit=$?): $OUT"
    echo "DEBUG raw output: $OUT" >&2
fi

log_cmd 'download -a sdk'
if capture "$OH_TOOL" download -a sdk; then
    if echo "$OUT" | grep -qF "is found at"; then
        SDK_PATH=$(echo "$OUT" | found_at)
        pass "discovers SDK → $SDK_PATH"
    else
        fail "download -a sdk: SDK not discovered"
        echo "DEBUG raw output: $OUT" >&2
    fi
else
    fail "download -a sdk failed (exit=$?): $OUT"
    echo "DEBUG raw output: $OUT" >&2
fi

log_cmd 'download -a tools'
if capture "$OH_TOOL" download -a tools; then
    if echo "$OUT" | grep -qF "is found at"; then
        TOOLS_PATH=$(echo "$OUT" | found_at)
        pass "discovers tools → $TOOLS_PATH"
    else
        fail "download -a tools: tools not discovered"
    fi
else
    fail "download -a tools failed (exit=$?): $OUT"
fi

# ---------- download --list ----------
log_cmd 'download -a sdk -l'
if capture "$OH_TOOL" download -a sdk -l; then
    assert_contains "list: prints sdk available header" "ohos-sdk versions available (" "$OUT"
    assert_contains "list: sdk available includes configured version" "$SDK_VER" "$OUT"
    assert_contains "list: prints sdk installed header" "ohos-sdk versions installed (~/OpenHarmony/sdk):" "$OUT"
    assert_contains "list: sdk installed includes configured version" "$SDK_VER" "$OUT"
else
    fail "download -a sdk -l failed (exit=$?): $OUT"
fi

log_cmd 'download -a tools -l'
if capture "$OH_TOOL" download -a tools -l; then
    assert_contains "list: prints tools available header" "command-line-tools versions available (" "$OUT"
    assert_contains "list: tools available includes configured version" "$TOOLS_VER" "$OUT"
    assert_contains "list: prints tools installed header" "command-line-tools versions installed (~/OpenHarmony/tools):" "$OUT"
    assert_contains "list: tools installed includes configured version" "$TOOLS_VER" "$OUT"
else
    fail "download -a tools -l failed (exit=$?): $OUT"
fi

log_cmd 'download -l'
if capture "$OH_TOOL" download -l; then
    assert_contains "list (both): prints sdk available header" "ohos-sdk versions available (" "$OUT"
    assert_contains "list (both): prints sdk installed header" "ohos-sdk versions installed (~/OpenHarmony/sdk):" "$OUT"
    assert_contains "list (both): prints tools available header" "command-line-tools versions available (" "$OUT"
    assert_contains "list (both): prints tools installed header" "command-line-tools versions installed (~/OpenHarmony/tools):" "$OUT"
else
    fail "download -l failed (exit=$?): $OUT"
fi

# ---------- info -v ----------
log_cmd 'info -v sdk'
if capture "$OH_TOOL" info -v sdk; then
    VER=$(echo "$OUT" | strip_prefix)
    assert_out "prints SDK version → $VER" "$SDK_VER" "$VER"
else
    fail "info -v sdk failed (exit=$?): $OUT"
fi

log_cmd 'info -v tools'
if capture "$OH_TOOL" info -v tools; then
    VER=$(echo "$OUT" | strip_prefix)
    assert_out "prints tools version → $VER" "$TOOLS_VER" "$VER"
else
    fail "info -v tools failed (exit=$?): $OUT"
fi

log_cmd 'info -v api'
if capture "$OH_TOOL" info -v api; then
    API_VER="$(echo "$OUT" | strip_prefix)"
    if [ -n "$API_VER" ] && echo "$API_VER" | grep -qE '^[0-9]+$'; then
        pass "info -v api → $API_VER"
    else
        fail "info -v api: expected numeric, got '$API_VER'"
    fi
else
    fail "info -v api failed (exit=$?): $OUT"
fi

# ---------- info -p ----------
for comp in sdk hdc native toolchains ets; do
    log_cmd "info -p $comp"
    if capture "$OH_TOOL" info -p "$comp"; then
        maybe_log "$OUT"
        assert_path_exists "info -p $comp" "$OUT"
    else
        fail "info -p $comp failed (exit=$?): $OUT"
    fi
done

# ---------- env var overrides ----------
log 'env var overrides (OHCONF_<key>)'

log_cmd 'OHCONF_sdk_version=99.99.99.99 info -v sdk'
if capture env OHCONF_sdk_version=99.99.99.99 "$OH_TOOL" info -v sdk; then
    assert_out "OHCONF_sdk_version overrides sdk_version" "99.99.99.99" "$OUT"
else
    fail "OHCONF_sdk_version override failed (exit=$?): $OUT"
fi

# ---------- create + build ----------
log_cmd 'create -p ./app'

rm -rf "$APP_DIR"

APP_NAME="TestApp"

# Derive the expected combined version:
#   API ver from SDK (oh-uni-package.json) + SDK minor + SDK patch
#   e.g. API=20, SDK=6.0.0.49  →  "20.0.49"
API_VER="$("$OH_TOOL" info -v api 2>/dev/null | strip_prefix)"
SDK_MINOR="$(echo "$SDK_VER" | cut -d. -f2)"
SDK_PATCH="$(echo "$SDK_VER" | cut -d. -f4)"
# fallback to revision if patch is empty (3-part version)
[ -z "$SDK_PATCH" ] && SDK_PATCH="$(echo "$SDK_VER" | cut -d. -f3)"
EXPECTED_COMBINED_VER="${API_VER}.${SDK_MINOR}.${SDK_PATCH}"

# build-profile.json5 format depends on API level:
#   >= 24 → string "26.0.49",   < 24 → number 20
if [ "$API_VER" -ge 24 ] 2>/dev/null; then
    EXPECTED_SDK_VALUE="\"$EXPECTED_COMBINED_VER\""
else
    EXPECTED_SDK_VALUE="$API_VER"
fi

if capture "$OH_TOOL" create -p "$APP_DIR" -a "$APP_NAME"; then
    assert_contains "create: logs app name" "$APP_NAME" "$OUT"
    assert_contains "create: logs API version" "API $EXPECTED_COMBINED_VER" "$OUT"

    # Verify the app name landed in the generated files
    APP_JSON5="$APP_DIR/AppScope/app.json5"
    if grep -q "\"bundleName\": \"com.example.$APP_NAME\"" "$APP_JSON5" 2>/dev/null; then
        pass "create: bundleName = com.example.$APP_NAME"
    else
        fail "create: bundleName != com.example.$APP_NAME in app.json5"
    fi

    # Verify build-profile.json5 has the correct SDK version
    BUILD_PROFILE="$APP_DIR/build-profile.json5"
    if grep -q "\"compileSdkVersion\": $EXPECTED_SDK_VALUE" "$BUILD_PROFILE" 2>/dev/null; then
        pass "create: compileSdkVersion = $EXPECTED_SDK_VALUE (derived from $SDK_VER)"
    else
        fail "create: compileSdkVersion != $EXPECTED_SDK_VALUE"
    fi
else
    fail "create failed (exit=$?): $OUT"
fi

log_cmd 'build -p ./app'

if capture "$OH_TOOL" build -p "$APP_DIR"; then
    assert_contains "build: succeeds" "BUILD SUCCESSFUL" "$OUT"
    assert_path_exists "build: hap output" "$HAP"
else
    fail "build failed (exit=$?): $OUT"
fi

# ---------- summary ----------
echo ""
echo -e "${CYAN}--- results: ${GREEN}${PASS} passed${NC}, ${RED}${FAIL} failed${NC} ---"
[ "$FAIL" -eq 0 ] || exit 1
