#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# build-launcher.sh — Build arkui3-sfx native launcher for all targets
#
# Builds the Rust self-extracting launcher for the host platform and
# optionally for cross-compilation targets.
#
#   export ARKUI3_SFX_KEY="<64-hex-chars>"   # optional encryption key
#   ./build-launcher.sh                       # build for host only
#   ./build-launcher.sh --all                 # build for all known targets
#   ./build-launcher.sh --target aarch64-unknown-linux-gnu
#
# Resulting binaries:
#   target/release/arkui3-sfx                  (x86_64 host)
#   target/aarch64-unknown-linux-gnu/release/arkui3-sfx  (arm64)
# ---------------------------------------------------------------------------
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$SCRIPT_DIR"

BUILD_ALL=false
TARGETS=()

while [ $# -gt 0 ]; do
  case "$1" in
    --all) BUILD_ALL=true; shift ;;
    --target) TARGETS+=("$2"); shift 2 ;;
    --help|-h)
      echo "Usage: $0 [--all] [--target <triple>]"
      echo "  --all             Build for x86_64 + aarch64 Linux"
      echo "  --target <triple>  Build for specific Rust target triple"
      exit 0
      ;;
    *) echo "Unknown option: $1"; exit 1 ;;
  esac
done

if [ -n "${ARKUI3_SFX_KEY:-}" ]; then
    echo "[launcher] Using custom encryption key from ARKUI3_SFX_KEY"
fi

echo "[launcher] Building arkui3-sfx for host (x86_64)..."
cargo build --release
echo "[launcher] Done: target/release/arkui3-sfx ($(du -h target/release/arkui3-sfx | cut -f1))"

if [ "$BUILD_ALL" = true ]; then
    TARGETS+=("aarch64-unknown-linux-gnu")
fi

for target in "${TARGETS[@]}"; do
    echo "[launcher] Cross-compiling for $target..."

    # The Cargo.toml [profile.release] sets lto="thin" which embeds LLVM
    # bitcode in .rlib files.  GNU ld (aarch64-linux-gnu-gcc) cannot link
    # LTO .rlib archives, so disable LTO for cross-compilation.
    # Also set the linker explicitly as a belt-and-suspenders alongside
    # .cargo/config.toml.
    if [[ "$target" == "aarch64-unknown-linux-gnu" ]]; then
      export CARGO_TARGET_AARCH64_UNKNOWN_LINUX_GNU_LINKER="${CARGO_TARGET_AARCH64_UNKNOWN_LINUX_GNU_LINKER:-aarch64-linux-gnu-gcc}"
    fi
    CARGO_PROFILE_RELEASE_LTO=off \
        cargo build --release --target "$target"

    echo "[launcher] Done: target/$target/release/arkui3-sfx ($(du -h "target/$target/release/arkui3-sfx" | cut -f1))"
done
