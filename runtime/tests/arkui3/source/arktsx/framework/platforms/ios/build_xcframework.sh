#!/bin/bash
# Builds the engine: Arkui3Framework.xcframework with the Panda runtime
# resources bundled into its slices. Native packages declare their iOS libraries
# in hook/build.yml and are staged by the app build
# instead; no per-package xcframework is built here anymore.
# Usage: ./build_xcframework.sh [Debug|Release]
set -euo pipefail

CONFIG="${1:-Debug}"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
BUILD_DIR="$SCRIPT_DIR/build"
OUTPUT="$BUILD_DIR/Arkui3Framework.xcframework"
ARKTSX_DIR="$SCRIPT_DIR/../../.."

echo "============================================"
echo " Building Arkui3Framework.xcframework"
echo " Config: $CONFIG"
echo "============================================"

# Build Arkui3Framework for both platforms
echo ""
echo "--- Building Arkui3Framework for iphonesimulator ---"
bash "$SCRIPT_DIR/build.sh" iphonesimulator "$CONFIG"

echo ""
echo "--- Building Arkui3Framework for iphoneos ---"
bash "$SCRIPT_DIR/build.sh" iphoneos "$CONFIG"

SIM_LIB="$BUILD_DIR/$CONFIG-iphonesimulator/libArkui3Framework.a"
DEV_LIB="$BUILD_DIR/$CONFIG-iphoneos/libArkui3Framework.a"
SIM_HDR="$BUILD_DIR/$CONFIG-iphonesimulator/include"
DEV_HDR="$BUILD_DIR/$CONFIG-iphoneos/include"

rm -rf "$OUTPUT"

xcodebuild -create-xcframework \
    -library "$SIM_LIB" -headers "$SIM_HDR" \
    -library "$DEV_LIB" -headers "$DEV_HDR" \
    -output "$OUTPUT"

# Bundle PandaVM dylibs and etsstdlib.abc into each platform slice
PNDA_SDK="$ARKTSX_DIR/../node_modules/@panda/sdk-darwin"

echo ""
echo "--- Bundling runtime resources ---"

SIM_SLICE="$OUTPUT/ios-arm64-simulator"
mkdir -p "$SIM_SLICE/Libraries" "$SIM_SLICE/Resources"
cp "$PNDA_SDK/ios_sim_arm64/lib/"*.dylib "$SIM_SLICE/Libraries/" 2>/dev/null || true
cp "$PNDA_SDK/ets/etsstdlib.abc" "$SIM_SLICE/Resources/"
echo "  Simulator: $(ls "$SIM_SLICE/Libraries/" 2>/dev/null | wc -l | xargs) dylibs + etsstdlib.abc"

DEV_SLICE="$OUTPUT/ios-arm64"
mkdir -p "$DEV_SLICE/Libraries" "$DEV_SLICE/Resources"
cp "$PNDA_SDK/ios_arm64/lib/"*.dylib "$DEV_SLICE/Libraries/" 2>/dev/null || true
cp "$PNDA_SDK/ets/etsstdlib.abc" "$DEV_SLICE/Resources/"
echo "  Device: $(ls "$DEV_SLICE/Libraries/" 2>/dev/null | wc -l | xargs) dylibs + etsstdlib.abc"

echo ""
echo "============================================"
echo " Arkui3Framework.xcframework built"
echo " Output: $OUTPUT"
echo "============================================"
