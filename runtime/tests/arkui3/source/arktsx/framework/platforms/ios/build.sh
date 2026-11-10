#!/bin/bash
# Builds Arkui3Framework for iOS using xcodegen + xcodebuild.
# Produces libArkui3Framework.a and RuntimeResources/ (dylibs + etsstdlib.abc).
# Usage: ./build.sh [iphonesimulator|iphoneos] [Debug|Release]
set -euo pipefail

SDK="${1:-iphonesimulator}"
CONFIG="${2:-Debug}"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

echo "============================================"
echo " Building Arkui3Framework"
echo " SDK:    $SDK"
echo " Config: $CONFIG"
echo "============================================"

FW_BUILD_DIR="$SCRIPT_DIR/build/$CONFIG-$SDK"

xcodegen --spec "$SCRIPT_DIR/project.yml" --project "$SCRIPT_DIR" -q
echo "  Xcode project generated"

xcodebuild \
    -project "$SCRIPT_DIR/Arkui3Framework.xcodeproj" \
    -scheme Arkui3Framework \
    -sdk "$SDK" \
    -configuration "$CONFIG" \
    -derivedDataPath "$SCRIPT_DIR/build/DerivedData" \
    CONFIGURATION_BUILD_DIR="$FW_BUILD_DIR" \
    build

echo ""
echo "============================================"
echo " Arkui3Framework built successfully"
echo " Library: $FW_BUILD_DIR/libArkui3Framework.a"
echo " Resources: $FW_BUILD_DIR/../RuntimeResources"
echo "============================================"
