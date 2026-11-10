---
name: preso-deck
description: Build a slide-deck presentation with the @arktsx/preso module — author slides as structured data or @memo code, render in the dense (Chinese-corporate) style — many blocks per slide, 【…】 red-keyword emphasis, hairline grids/tables/matrices — and run or export to PDF / narrated MP4. Use when the user asks to build a presentation, deck, slides, or pitch for a talk/report/review, especially a "dense" or Huawei-styled one.
when_to_use: When the user asks to build a deck/presentation/slides (a talk, report, review, or pitch) with preso; "make a dense deck", "build slides for …", "present this as a deck", or "export a presentation to PDF/video".
---

# Preso deck (dense style)

Build a presentation with `@arktsx/preso` (`arktsx/preso/`). A deck is code (or data)
that compiles to one `.abc`; present it in a window, or export to a vector PDF or a
narrated MP4. The **dense style** is the default asked for here: a Chinese-corporate
"newspaper" layout — several text blocks/grids/tables packed onto each slide, keywords
emphasized by **color, not size**, a small uniform type scale, hairline rules instead of
heavy chrome. It is the opposite of the spacious one-idea-per-slide style.

Authoritative reference (monorepo): `docs/second-brain/30_Support_Libraries/Preso_Package.md`
and the canonical dense deck `arktsx/preso/demo/main.ets` (a dense self-portrait — read it
before writing a bespoke code-path slide). In an SDK project the package ships bundled as
`packages/arktsx.preso/`; import from `"arktsx.preso"` instead of `"../lib/index"`.

## Dense style — the rules

Density is bound to **content**, not a runtime toggle: you pair *dense scaffolds* with a
*dense theme* and put more blocks per slide. Follow these:

1. **Pair dense scaffolds with a `DENSE_*` theme.** `DENSE_HUAWEI_THEME` (white flat pages,
   brand red `#C4161D`, sharp corners radius 0, hairline rules — the Huawei Annual Report
   look) or `DENSE_MIDNIGHT_THEME` (dark). In data authoring: `theme: "dense-huawei"` /
   `"dense-midnight"`.
2. **Many blocks per slide.** Stack several `DenseSection`s / `TextGrid` / `TableSlide` /
   `MatrixSlide` on one slide instead of one idea per slide. Fewer, denser slides.
3. **Keyword emphasis by color, not size.** Wrap a keyword in full-width brackets `【…】`;
   `parseEmphasis`/`EmphasizedText` render the span in the accent color + bold. E.g.
   `"营收 【1,432 亿】 元"` → "营收" plain, "1,432 亿" red+bold, " 元" plain.
4. **Small uniform type scale.** The dense profile is `44/30/22/16/12` (display/title/
   subtitle/body/caption) at gutter `40`/gap `10` — body copy sits at caption size.
5. **Partition space with grids and matrices.** `TextGrid` (九宫格), `MatrixSlide` (四象限
   SWOT), `TableSlide` (a data table that fills the slide). Hairline borders, not rounded
   cards, delineate cells.

## Authoring — two paths

### Path A — data-driven (preferred for agent-authored decks)

`deckFromData`/`runDataDeck` map a plain `DeckConfig` onto the scaffolds. Emit structured
data, not hand-written `@memo` functions — this sidesteps the named-`@memo`-function
contract that a data slide can't close over its own row. Unknown kinds/theme names throw a
named error at build time, so a typo fails loudly.

Kinds (`SlideData.kind`) and their fields (all optional besides `kind`):

| kind | fields |
|------|--------|
| `cover` | `title`, `subtitle`, `kicker`, `background` |
| `section` | `num` (big number), `title`, `subtitle`, `background` |
| `bullets` / `agenda` | `title`, `items[]`, `kicker` |
| `quote` | `quote`, `attribution` |
| `stats` | `stats[]` (`{value,label}`), `title`, `kicker` |
| `steps` | `steps[]` (`{label,detail}`), `title`, `kicker` |
| `code` | `code`, `language`, `title`, `kicker` |
| `diagram` | `source` (mermaid), `title`, `subtitle`, `kicker` |
| `image` | `src`, `width`, `height`, `caption`, `title` |
| `matrix` | `quadrants[]` (`{label,title,body,icon?}`), `title`, `subtitle`, `kicker` |
| `table` | `headers[]`, `rows[][]`, `title`, `subtitle`, `kicker` |
| `grid` | `cells[]` (`{title,items[],icon?}`), `columns` (default 3, clamped 1–12), `title` |
| `orgchart` | `org` (an `OrgNode` tree: `{name, role?, detail?, abbr?, metric?, kind?, children?}`; `kind` is `lead`/`unit`/`support`), `orgCardWidth` (unset fits the tree to the slide body), `orgPlain` (`true` = plain slide header instead of the dense banner), `title`, `subtitle`, `kicker`, `num` |
| `custom` | `nodes[]` (`LayoutNode` tree: `text`/`space`/`image`/`code`/`diagram`/`column`/`row`/`card`/`callout`) |

`DeckConfig`: `{ title, slides[], footer? ({brand,label?,showNumber?}), theme?, transition?, transitionDurationMs? }`.

- **Themes** (`themeByName`): `midnight`, `light`, `aurora`, `huawei`, `huawei-dark`,
  **`dense-midnight`**, **`dense-huawei`**.
- **Transitions** (`transitionByName`): `fade` (default), `slide`, `slideUp`, `zoom`, `none`.
- **Reveal steps** are derived from item count for `bullets`/`agenda`/`stats`/`steps`; set
  `fragments` to override.
- **Notes** (`notes`) double as the MP4 voiceover.
- **`icon`** is an SVG path string — omit it (renders nothing) or pass an `SvgIcons.*`
  constant (imported from `arktsx.ui`) when authoring in code.

**Emphasis caveat:** 【…】 accent parsing is wired into `grid` cell `items` only
(`TextGrid` → `EmphasizedText`). `matrix` quadrant `body`, `table` cells, and `custom`
text render 【】 literally — for emphasis there, drop to the code path (Path B).
**Grid cell items are single-line.** `TextGrid` renders items via `EmphasizedCellText`:
each 【…】 run takes its intrinsic width and the line never wraps mid-word — an
over-long item overflows its cell instead. Keep items shorter than the cell width
(one of N columns of the body); break long copy into more items or use an article
column (`EmphasizedText`), which wraps as a paragraph.

**Code blocks are mono via a bundled face.** `Code` uses `monoFontFamily()` —
DejaVuSansMono shipped in `arktsx/preso/resources/fonts/` and registered by
`registerPresoFonts()` at the deck entry points (`runPresentationCli`/`RunPresentation`)
BEFORE the app loop starts. Registration must precede the first render: a face registered
lazily mid-render attaches to the text node but never reaches the already-built
paragraph, and code silently renders proportional. Never register fonts by absolute
filesystem path; use asset-root-relative paths — a deck-local `fonts/<mono>.ttf` wins.

**Diagrams** (`Diagram(source)` / `diagram` node): back edges (cycles) auto-route on
a lane below (or beside) the rows, so loops read as loops; box fills derive from the
slide theme (`diagramTheme` — a wash blended from background toward surfaceBorder, so
boxes read as panels even on flat palettes); arrowheads stop exactly at each box
border. Keep mermaid labels short — node boxes size to their text at theme font.

### Path B — code (`@memo` functions) for full dense control

```typescript
@memo
function MySlide(): void {
    DenseSlide("Title", (): void => {
        DenseSection("Business context", (): void => {
            EmphasizedText("营收 【1,432 亿】 元", theme.captionSize, theme.textSecondary)
            DenseFlow(["generate", "compile", "run"])
        })
        DenseSection("Technical goals", (): void => { /* … */ })
    }, "subtitle", "02")
}
```

Dense scaffolds (source: `lib/dense.ets` in `@arktsx/preso`):

| Scaffold | Signature | Use for |
|----------|-----------|---------|
| `DenseSlide` | `(title, content, subtitle?, section?, number?)` | the banner body every dense slide opens with |
| `DenseTitleBar` | `(title, subtitle?, section?, number?)` | the masthead alone (accent bar + hairline rule) |
| `DenseSection` | `(label, content)` | a labeled block — accent tag over a hairline rule |
| `DenseFlow` | `(steps[])` | a pipeline of rounded boxes joined by `→` |
| `Grid` | `(cells[], columns)` | N-column grid of `@memo` cells (`{title, content, icon?}`) |
| `TextGrid` | `(cells[], columns)` | data-driven nine-grid of string cells, 【…】 emphasis |
| `MatrixSlide` | `(title, quadrants[], subtitle?, section?)` | 2×2 SWOT (`{label,title,body,icon?}`) |
| `TableSlide` | `(title, headers[], rows[][], subtitle?, section?)` | accent-header data table that fills the slide |
| `EmphasizedText` | `(text, size, baseColor)` | one line with 【…】 → red+bold |
| `DenseBody` | `(content)` | band column filling the slide, footer-clearance reserve — the default body under a `DenseSlide` |
| `DenseArticle` | `(label, lines[])` | headline + 【…】 body lines (the deck "article") |
| `DenseColumns` | `(left, right)` | two top-aligned cells sharing a top line |
| `DenseFigure` | `(caption, art)` | caption + hairline + stretched art region (Diagram/Chart) |
| `DenseNote` | `(headline, lines[])` | prose card with `Code`'s chrome — code-block companion |
| `CodeColumns` | `(l, lLang, r, rLang)` | two code blocks side by side, top-pinned |
| `CodeWithNotes` | `(code, lang, title, notes[])` | code + annotating `DenseNote` band |
| `RichText` | `(runs[], size, baseColor)` | pre-parsed runs (one per line, no wrap) |
| `parseEmphasis` | `(text) → TextRun[]` | split 【…】 spans (pure, unit-tested) |

Import dense scaffolds + themes from `"../lib/index"` (in-package) or `"arktsx.preso"`
(external): `DENSE_HUAWEI_THEME`, `DENSE_MIDNIGHT_THEME`, `deckOf`, `slideOf`, `SLIDE_WIDE`,
`runPresentationCli`, `RunPresentation`. The `@memo`-side-effect rule still applies: state
writes in slide code must be deferred via `scheduleCallback` (see [[Coding_Standards]]).

## Worked example (data-driven, dense)

Save as `arktsx/preso/demo/q3-review.ets` (monorepo) or `lib/deck.ets` (SDK project). Import
`DeckConfig`/`runDataDeck` from `"../lib/index"` (monorepo) or `"arktsx.preso"` (SDK project):

```typescript
import { DeckConfig, runDataDeck } from "../lib/index"

const q3Review: DeckConfig = {
    title: "2026 Q3 Business Review",
    theme: "dense-huawei",
    transition: "fade",
    footer: { brand: "HUAWEI", label: "2026 Q3" },
    slides: [
        { kind: "cover", title: "2026 Q3 业务回顾", subtitle: "Business Review", kicker: "H1 · Board" },
        { kind: "matrix", title: "战略定位", subtitle: "四象限", kicker: "01", quadrants: [
            { label: "优势 S", title: "收入稳健", body: "营收 1,432 亿，同比 +9.1%" },
            { label: "劣势 W", title: "毛利率承压", body: "器件成本上涨，侵蚀利润" },
            { label: "机会 O", title: "新市场", body: "海外与云业务打开第二曲线" },
            { label: "威胁 T", title: "竞争加剧", body: "价格战与地缘不确定性" },
        ]},
        { kind: "table", title: "核心指标", kicker: "02", headers: ["指标", "数值", "说明"], rows: [
            ["营收", "1,432 亿", "同比 +9.1%"],
            ["研发投入", "286 亿", "占比 20.0%"],
            ["专利", "12.8 万", "全球授权"],
        ]},
        { kind: "grid", title: "三大举措", kicker: "03", columns: 3, cells: [
            { title: "算力", items: ["【昇腾】训练集群", "自研 NPU 落地"] },
            { title: "联接", items: ["【5.5G】商用", "全光网络"] },
            { title: "生态", items: ["【鸿蒙】开发者增长", "开发者超 500 万"] },
        ]},
    ],
}

export function main(): void {
    runDataDeck(q3Review)
}
```

## Build, run, export

A deck's `main()` calls `runDataDeck(config)` (or `RunPresentation`/`runPresentationCli`),
which reads the CLI flags from `CLI_ARGS`. Flags (`runPresentationCli`): `--export-pdf <path>`,
`--export-pptx <path>`, `--export-video <path>`, `--narrate notes|title|none`,
`--voice <edge-tts name>`, `--mode stills|live`, `--scale <n>` (raster pixel multiplier;
0/unset = per-export default — video 1×, pptx 2× so full-bleed slide images stay sharp on
large screens; slides re-rasterize from vector pictures, never upscaled), `--font <url>` (CJK face).

**In the arkui3 monorepo** (deck files live in `arktsx/preso/demo/`, the `demo` target):

```bash
cd arktsx/preso
npm run compile:all      # first time: builds libc→…→framework→diagram→cli→preso (deps + lib)
npm run compile:demo     # compiles demo/*.ets including the new deck
# Stale-demo gotcha: the demo target bundles dependency code at ITS build time.
# After changing arktsx.diagram (or any dep), rerun `npm run compile:demo` —
# `npm run compile` builds the lib only, and `--no-build` runs will render old code.
# interactive run (grasp-drivable out of the box; GRASP_PROXY overrides the device):
LD_LIBRARY_PATH=../.packages arkts run demo/q3-review.ets --no-build
# vector PDF:
LD_LIBRARY_PATH=../.packages CLI_ARGS="--export-pdf build/q3-review.pdf" arkts run demo/q3-review.ets --no-build
# narrated MP4 (needs edge-tts + ffmpeg on PATH):
LD_LIBRARY_PATH=../.packages CLI_ARGS="--export-video build/q3-review.mp4 --narrate notes --scale 2" arkts run demo/q3-review.ets --no-build
```

Root convenience: `npm run compile:preso`, `npm run preso:demo`; `npm run demo`/`demo:pdf`/`demo:video` run the bundled `demo/main.ets`.

**In a scaffolded SDK project** (`arkui3 create` — preso ships in the SDK, resolved by the
`arkui3: sdk` dependency): import from `"arktsx.preso"`, author the deck in `lib/`, and call
`runDataDeck(...)` from the app's `main()` (e.g. in `lib/main.ets`), then `arkui3 run`.
Export with the same flags, e.g. `CLI_ARGS="--export-pdf build/deck.pdf" arkui3 run`.

## Fit & overflow — the #1 dense-deck failure

A dense slide packs many blocks into a 1280×720 canvas, so the top failure mode is
content that runs off the bottom. Two distinct overflow classes, two different detectors:

1. **Parent overflow** — a child taller than its parent. The layout engine already
   emits `[LAYOUT_ERROR] … does not fit into parent …` to the export log. Grep the
   compile/export output for `LAYOUT_ERROR` after any change and drive it to zero.
2. **Footer overlap** — content that *does* fit its parent but runs into the deck
   footer. The footer is a **sibling overlay** (`SlideNumberFooter`, zOrder 100), not a
   parent in the layout tree, so the engine's "child exceeds parent" check never fires.
   This is why a slide can be LAYOUT_ERROR-clean yet still have text strike the hairline.

Rules that keep slides clear of the footer:

- **The footer is 29px**: `1px` hairline + `22px` text line + `2×3px` vertical padding.
  Its top edge sits at `FOOTER_TOP = 720 − 29 = 691`. The dense content box bottom is
  `680` (720 − 2×40 gutter), so a slide that fills its box has ~11px of clearance —
  do **not** pad content down to the exact 680px line; leave the last ~20px of the box
  empty. In a code-path deck, give the stacked body a bottom-padding reserve so a full
  box still stops short: `padding: indents(0, 0, 0, theme.gap)` on the stretched
  `Column` (the `Body` scaffold in `demo/miniapps.ets` does exactly this). Trimming
  line counts does *not* raise the bottom of a filled box — the stretched child
  absorbs the freed space, so only a structural reserve moves the bottom edge up.
- **Code blocks grow ~47px + 33px/line**: a `Code` block pays `2×gap` padding + an
  optional language header (captionSize) + `gap/2`, then ~`33px` per line (28px text +
  5px gap; dense mode drops to codeSize 20 when `lines.length > 10`). Budget a code
  slide's line count against this before adding a `DenseSection` above it.
- **Body lines do not wrap.** `EmphasizedText`/`Line`/`Article` render each line as one
  non-wrapping `Row`, so a line too wide for its column overflows horizontally into its
  neighbor instead of reflowing. A 3-column band shrinks each column to ~390px — shorten
  the longest lines (e.g. `request(perm, purpose) → 【granted | denied | ask-again】`)
  before widening a band, or keep the band at 2 columns.

### Validate mechanically (don't eyeball it)

Export a geometry corpus, then run the validator — it returns exit 0/1 so it can gate
a build:

```bash
# 1. dump each slide to build/aes/slide-NN.{png,json} (headless, no navigator chrome)
LD_LIBRARY_PATH=../.packages CLI_ARGS="--export-aesthetics build/aes" \
    ../../node_modules/.bin/arkts run demo/mydeck.ets --no-build
# 2. flag any text node that starts above the footer and ends below it
python3 scripts/validate-slides.py build/aes   # or: npm run validate:slides
```

`validate-slides.py` walks the `slide-NN.json` semantics tree (same schema as the golden
corpus) and reports two severities: a node whose `y < 691 < y+height` **crosses** the
hairline, and one whose bottom ends within `CLEARANCE = 20`px of it (`bottom > 671`) is
**too close** — crowding the footer without touching it. Both fail the run (exit 1). Note
`--export-aesthetics` and `--export-pdf` are mutually exclusive — only one mode runs per
invocation; if the JSON looks stale (a slide shows the previous slide's title), re-run the
aesthetics export by itself — the capture can lag a frame under load.

## Verify

- **Present it** with `grasp` (`GRASP_PROXY=mytalk@localhost:4001 arkts run …` then
  `grasp screenshot`/`screen`) or eyeball the window; every dense slide should show a title
  bar + several blocks, keywords in accent red.
- **Regression-check the render** by exporting to PDF and opening it — the headless PDF
  render is the same path the golden tests use (`npm run test` in the package covers
  navigation, keys, data, dense `parseEmphasis`, and headless PNG goldens).
- **Presenter console** — press `~` (BackQuote) in the live deck to drop the command console
  (top half of the screen, scrollable log, blinking cursor). Commands: `play [seconds]` /
  `stop` (autoplay), `next` / `prev` / `goto N` (navigation), `blank`, `help`, `clear`.
  `Escape` closes it; `Up`/`Down` recall command history.

## See also

- `arktsx/preso/demo/main.ets` — the canonical dense deck (code path, all scaffolds in use; monorepo)
- `docs/second-brain/30_Support_Libraries/Preso_Package.md` — full API + design notes (monorepo)
- `arktsx/preso/lib/dense.ets`, `lib/data.ets`, `lib/theme.ets` — dense scaffolds, data schema, themes (monorepo; SDK: `packages/arktsx.preso/`)
