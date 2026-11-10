#!/usr/bin/env bash
#
# Runs every .json file under A2UI_CASES_DIR through the aesthetics repair loop
# (assess → apply expressible mechanical fixes → re-render → re-assess), one file
# per process, and aggregates before/after into build/a2ui-repair-baseline.json.
#
# Usage:
#   npm run sweep:repair                                 # default corpus (hq-a2ui rawfile)
#   A2UI_CASES_DIR=/path/to/cases npm run sweep:repair   # custom corpus
#   A2UI_PARALLEL=8 npm run sweep:repair                 # parallelism (default 4)
#   A2UI_REPAIR_MAX_ITERS=2 npm run sweep:repair         # iteration cap (default 3)
set -u

PKG_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"   # arktsx/a2ui-browser
ARKTS="$PKG_DIR/../../node_modules/.bin/arkts"
if [ -z "${A2UI_CASES_DIR:-}" ]; then
  A2UI_CASES_DIR="$(cd "$PKG_DIR/../../../hq-a2ui/A2UIRender/entry/src/main/resources/rawfile" 2>/dev/null && pwd)"
fi
if [ ! -d "$A2UI_CASES_DIR" ]; then
  echo "[A2UI-REPAIR] cases dir not found: $A2UI_CASES_DIR" >&2
  exit 2
fi
PAR="${A2UI_PARALLEL:-4}"
export LD_LIBRARY_PATH="$PKG_DIR/../.packages${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
export HEADLESS=1
export PKG_DIR ARKTS A2UI_CASES_DIR

mkdir -p "$PKG_DIR/build"
mkdir -p "$PKG_DIR/build/logs"
NDJSON="$PKG_DIR/build/a2ui-repair.ndjson"
: > "$NDJSON"
export NDJSON

mapfile -t FILES < <(find "$A2UI_CASES_DIR" -type f \( -name '*.json' -o -name '*.jsonl' -o -name '*.dat' \) | sort)
echo "[A2UI-REPAIR] files=${#FILES[@]} dir=$A2UI_CASES_DIR parallel=$PAR" >&2

printf '%s\n' "${FILES[@]}" | xargs -P "$PAR" -I {} bash -c '
    f="$1"
    out=$(cd "$PKG_DIR" && A2UI_CASES_FILE="$f" A2UI_CASES_BASE="$A2UI_CASES_DIR" \
          A2UI_DUMP_REPORTS="$A2UI_DUMP_REPORTS" A2UI_REPAIR_MAX_ITERS="$A2UI_REPAIR_MAX_ITERS" \
          "$ARKTS" run lib/sweep-repair-one.ets --no-build 2>/dev/null)
    rp="$(printf "%s\n" "$out" | grep "^\[A2UI-REPAIR\] " | grep -v "ITER" | sed "s/^\[A2UI-REPAIR\] //")"
    if [ -n "$rp" ]; then printf "%s\n" "$rp" >> "$NDJSON"; fi
    printf "%s\n" "$out" | grep "^\[A2UI-STATUS\]"
    if [ -n "$A2UI_DUMP_REPORTS" ]; then
        rel="${f#"$A2UI_CASES_DIR"/}"
        flat="$(printf "%s" "$rel" | tr "/" "_" | sed "s/\.\(json\|jsonl\|dat\)$//")"
        printf "%s\n" "$out" > "$PKG_DIR/build/logs/$flat.log"
    fi
' _ {}

got=$(wc -l < "$NDJSON")
echo "[A2UI-REPAIR] collected $got/${#FILES[@]} results" >&2
node "$PKG_DIR/scripts/repair-aggregate.js" "$NDJSON" "$PKG_DIR/build/a2ui-repair-baseline.json"
