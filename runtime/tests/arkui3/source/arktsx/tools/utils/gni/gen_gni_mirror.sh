#!/bin/bash
set -euo pipefail

if [[ "$1" =~ (^|/)\.\.?($|/) ]]; then
    # If it's a relative path, convert to absolute path
    readonly KOALA_HOME="$(realpath "$1")"
else
    readonly KOALA_HOME="$1"
fi

cd "$KOALA_HOME"/arkoala-arkts
"$KOALA_HOME"/tools/utils/gni/gen_gni.py --json $KOALA_HOME/tools/utils/gni/arkui-gn.json --output arkui_components.gni
"$KOALA_HOME"/tools/utils/gni/gen_gni.py --json $KOALA_HOME/tools/utils/gni/modules-gn.json --output modules_components.gni
cd "$KOALA_HOME"/incremental
"$KOALA_HOME"/tools/utils/gni/gen_gni.py --json $KOALA_HOME/tools/utils/gni/incremental-gn.json --output incremental_components.gni