#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
command -v clang-format >/dev/null || { echo "Install clang-format on the host first" >&2; exit 2; }
python3 -m venv "$ROOT/.venv"
"$ROOT/.venv/bin/python" -m pip install packaging meson==1.13.1 python-dotenv==0.20.0 pytz==2025.2 \
  Jinja2==3.1.2 MarkupSafe==2.1.1 PyYaml==6.0.1 tqdm==4.64.0 PyPDF2==3.0.1 \
  pydantic==2.12.5 ruamel.yaml==0.18.14 numpy==2.2.6 \
  "jinja2-cli[yaml]==1.0.1"

# genhtml is required by the runtime coverage-listener integration test.
# Install a pinned copy locally so CI does not depend on a system lcov package.
LCOV_CACHE="$ROOT/build/host-tools"
LCOV_ARCHIVE="$LCOV_CACHE/lcov-v1.16.tar.gz"
mkdir -p "$LCOV_CACHE"
if [[ ! -f "$LCOV_ARCHIVE" ]]; then
  curl --fail --location --retry 2 --output "$LCOV_ARCHIVE.download" \
    https://github.com/linux-test-project/lcov/archive/refs/tags/v1.16.tar.gz
  mv -- "$LCOV_ARCHIVE.download" "$LCOV_ARCHIVE"
fi
printf '%s  %s\n' 02eece2802697c079ff51ce056b0a6691020f21082c46ccfe6604bbfd06d7937 \
  "$LCOV_ARCHIVE" | sha256sum --check --status
tar -xzf "$LCOV_ARCHIVE" -C "$LCOV_CACHE"
make -C "$LCOV_CACHE/lcov-1.16" install PREFIX="$ROOT/.venv" VERSION=1.16 RELEASE=1 FULL=1.16
