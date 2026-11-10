# @arktsx/ui-measure

Aesthetics test harness — compiler-test style. **Input**: an aesthetic profile
JSON plus one of an a2ui case JSON, a grasp-style tree dump, or a screenshot
PNG. **Output**: an aesthetics verdict — the feature vector, the overall score,
and actionable improvement suggestions in text — checked against committed
baselines so aesthetic regressions fail like golden-image diffs.

| Compiler harness concept | here |
|---|---|
| source file | a2ui case JSON (default corpus: `../a2ui-browser/cases`, 51 files), grasp tree dump, or screenshot PNG |
| compiler flags | profile JSON (`profiles/{us,eu,cn,jp}.json`) |
| compiler | headless a2ui render (or tree/pixel input) + `arktsx.aesthetics` cascade |
| expected output | `baseline/<profile>-<theme>.json` |
| bless mode | `A2UI_MEASURE_UPDATE=1 npm run measure` |
| exit codes | 0 pass / 1 drift / 2 usage |

## Usage

```bash
cd arktsx/ui-measure
npm run compile && npm run copy:deps && npm run test   # unit tests (profile parse, verdict shape)

# one a2ui case: verdict JSON on stdout ([UI-MEASURE] machine line + human summary)
CLI_ARGS="ui-measure assess --profile profiles/jp.json \
  --case ../a2ui-browser/cases/01-buttons.json --out build/manual" \
  LD_LIBRARY_PATH=../.packages arkts run lib/main.ets --no-build

# one grasp tree dump (L0 geometry only): `grasp screen <device> --output ui.json`
CLI_ARGS="ui-measure assess --profile profiles/us.json --tree ui.json" \
  LD_LIBRARY_PATH=../.packages arkts run lib/main.ets --no-build

# one screenshot (L1/L2 pixels only)
CLI_ARGS="ui-measure assess --profile profiles/us.json --image shot.png" \
  LD_LIBRARY_PATH=../.packages arkts run lib/main.ets --no-build

# corpus: render every case, check vs baseline
npm run measure
A2UI_PROFILE=profiles/jp.json npm run measure     # judge under another profile
A2UI_THEME=dark npm run measure                    # render the corpus dark
A2UI_MEASURE_UPDATE=1 npm run measure              # (re)bless the baseline
npm run report                                     # ranked composites + standing guidelines
```

Determinism rules that make the numbers baseline-able: no TickerScheduler
(animated cases settle on their first static frame), L2 neural prior off by
default (ncnn weights are Nexus-fetched; a bless-vs-run difference would be
permanent false drift), parallel run + serial retry for dropped cases.
See `docs/second-brain/30_Support_Libraries/UI_Measure.md` for the design.

## What the composite measures (and what it does not)

The verdict's `overall.composite` is a profile-weighted mean over only the
axes the default layers can observe. L0 (tree geometry) and L1 (pixels)
measure the *mechanical* axes — alignment, spacing, contrast, balance,
symmetry, density, color — while the qualitative axes (typography, hierarchy,
affordance, fit, consistency, churn) require the L3 vision judge and are
`-1` (unassessed) by default. Every verdict names how many of the 13 axes were
assessed (`overall.assessedAxes` / `overall.totalAxes`), and the human summary
appends a note when the qualitative axes are absent. Symmetry and balance are
2-D composition qualities: sparse or single-column layouts leave them
unassessed rather than scoring them as "asymmetric" or "unbalanced", and gaps
larger than the largest theme step are treated as distribution, not off-grid
spacing.
