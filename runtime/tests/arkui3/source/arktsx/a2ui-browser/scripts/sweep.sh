#!/usr/bin/env bash
#
# Runs every .json file under A2UI_CASES_DIR through the arktsx.a2ui renderer,
# one file per process (so a crashing file can't poison the rest), and aggregates
# the results into build/a2ui-sweep-report.json.
#
# Usage:
#   npm run sweep                                 # default corpus (hq-a2ui rawfile)
#   A2UI_CASES_DIR=/path/to/cases npm run sweep   # custom corpus
#   A2UI_PARALLEL=8 npm run sweep                 # parallelism (default 4)
set -u

PKG_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"   # arktsx/a2ui-browser
ARKTS="$PKG_DIR/../../node_modules/.bin/arkts"
if [ -z "${A2UI_CASES_DIR:-}" ]; then
  A2UI_CASES_DIR="$(cd "$PKG_DIR/../../../hq-a2ui/A2UIRender/entry/src/main/resources/rawfile" 2>/dev/null && pwd)"
fi
if [ ! -d "$A2UI_CASES_DIR" ]; then
  echo "[A2UI-SWEEP] cases dir not found: $A2UI_CASES_DIR" >&2
  exit 2
fi
PAR="${A2UI_PARALLEL:-4}"
export LD_LIBRARY_PATH="$PKG_DIR/../.packages${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
export HEADLESS=1
export PKG_DIR ARKTS A2UI_CASES_DIR

mkdir -p "$PKG_DIR/build"
mkdir -p "$PKG_DIR/build/logs"
NDJSON="$PKG_DIR/build/a2ui-sweep-report.ndjson"
: > "$NDJSON"
AESTH_NDJSON="$PKG_DIR/build/a2ui-aesthetics.ndjson"
: > "$AESTH_NDJSON"
export NDJSON AESTH_NDJSON

mapfile -t FILES < <(find "$A2UI_CASES_DIR" -type f \( -name '*.json' -o -name '*.jsonl' -o -name '*.dat' \) | sort)
echo "[A2UI-SWEEP] files=${#FILES[@]} dir=$A2UI_CASES_DIR parallel=$PAR" >&2

printf '%s\n' "${FILES[@]}" | xargs -P "$PAR" -I {} bash -c '
    f="$1"
    out=$(cd "$PKG_DIR" && A2UI_CASES_FILE="$f" A2UI_CASES_BASE="$A2UI_CASES_DIR" \
          A2UI_DUMP_REPORTS="$A2UI_DUMP_REPORTS" \
          "$ARKTS" run lib/sweep-one.ets --no-build 2>/dev/null)
    js="$(printf "%s\n" "$out" | grep "^\[A2UI-JSON\]" | sed "s/^\[A2UI-JSON\] //")"
    if [ -n "$js" ]; then printf "%s\n" "$js" >> "$NDJSON"; fi
    ae="$(printf "%s\n" "$out" | grep "^\[A2UI-AESTHETICS\]" | sed "s/^\[A2UI-AESTHETICS\] //")"
    if [ -n "$ae" ]; then printf "%s\n" "$ae" >> "$AESTH_NDJSON"; fi
    printf "%s\n" "$out" | grep "^\[A2UI-STATUS\]"
    if [ -n "$A2UI_DUMP_REPORTS" ]; then
        rel="${f#"$A2UI_CASES_DIR"/}"
        flat="$(printf "%s" "$rel" | tr "/" "_" | sed "s/\.\(json\|jsonl\|dat\)$//")"
        printf "%s\n" "$out" > "$PKG_DIR/build/logs/$flat.log"
    fi
' _ {}

got=$(wc -l < "$NDJSON")
echo "[A2UI-SWEEP] collected $got/${#FILES[@]} results" >&2
node "$PKG_DIR/scripts/sweep-aggregate.js" "$NDJSON" "$PKG_DIR/build/a2ui-sweep-report.json" \
    "$AESTH_NDJSON" "$PKG_DIR/build/a2ui-aesthetics-baseline.json"
