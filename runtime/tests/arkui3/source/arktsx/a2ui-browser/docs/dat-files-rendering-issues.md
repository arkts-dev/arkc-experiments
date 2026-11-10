# A2UI Browser — Dat File Rendering Analysis

Date: 2026-08-04

> **Note (2026-08-21) — screenshots may be from an older `.dat` revision.** The reference screenshots used to judge rendering are suspected to come from a different version of the `.dat` files. Two known mismatches: (1) `world_cup.dat` `matchA1Team1` — the screenshot shows `"🇲🇽  墨西哥"` wrapping, but the current `.dat` gives `matchA1Teams` `width: "42%"`, which is wide enough that the text does **not** wrap; (2) `delivery_tracking.dat` `headerRow` — the screenshot shows `waybillText` packed against `sfBadge` (i.e. `justifyContent: start`), but the current `.dat` uses `justifyContent: spaceBetween`, which centers the middle child. Treat the `.dat` as authoritative; screenshots are approximate.

Comprehensive analysis of rendering problems observed when rendering A2UI `.dat` sample files
(`contact.dat`, `delivery_tracking.dat`, `smart_home.dat`, `world_cup.dat`, `boarding.dat`) through `a2ui-browser`.
Each issue is attributed to one of three root-cause categories:

- **Framework** — bug or missing feature in `@arktsx/ui` (core component/layout/drawer layer)
- **a2ui-browser** — bug or ambiguity in the A2UI protocol layer (style parsing, extended components, catalog resolution)
- **.dat file** — incorrect values, missing properties, or flawed architecture in the sample data

---

## Branch Context (`tes/a2ui-browser-dat-support`)

The analysis below is written against the `tes/a2ui-browser-dat-support` branch. This branch introduces several changes beyond `master` that affect how `.dat` files are loaded and rendered. Key additions relevant to this document:

**Infrastructure (how `.dat` files reach the renderer):**
- `fileWalker.ets` discovers `.dat` files alongside `.json`/`.jsonl`; `caseLoader.ets` parses them as NDJSON (newline-delimited JSON, one object per line)
- `sweep.sh` batch runner also covers `.dat` files
- `A2UI_CASES_DIR` environment variable controls which directory is scanned

**Protocol extensions (new properties in the A2UI schema, parsed by extended components):**
- `space` — gap between children in ExtendedColumn/ExtendedRow; takes priority over `itemMargin`, then falls back to defaults (8 for Column, 0 for Row). Used by `boarding.dat`.
- `maxLines` and `textOverflow` — parsed from `styles` JSON in ExtendedText and applied via `UseTextOptions`. When `textOverflow: "ellipsis"` is set, overflowing single-line text shows "…" instead of clipping. Only 3 of ~25 Text components in `boarding.dat` use this property (see D-11).
- `textAlign` — was commented-out with a TODO ("Text align is broken, fix it"); re-enabled on this branch. May have regressions (see 4.2).

**Layout fixes in WeightedFlowLayout (`arktsx/a2ui/lib/layout.ets`):**
- Cross-axis clamping: children with `matchParent`/stretched on the cross-axis no longer leak into the grandparent's larger constraint space
- Percent-based sizing: percent children now compute against the container's resolved size, not the parent's constraint `maxSize`
- SpaceBetween gap: now correctly divides `container − padding − childrenSize` (previously added extra margin on top of the base gap)

**Style/rendering:**
- Auto-clip with `borderRadius`: when `borderRadius` is set without an explicit `clip` property, `clippable: true` is auto-applied ([styleApplier.ets:117-120](../../a2ui/lib/styles/styleApplier.ets#L117-L120)). Affects SF badge (A-1), security badge (D-12), and "查看更多比赛" button overflow (4.6).
- SVG guard: `imagePainterFromData` ([shared/imagePainter.ets](../../a2ui/lib/shared/imagePainter.ets)) detects `.svg` URLs by extension and skips them; also returns `undefined` for any format that `GrImage.makeFromEncodedData` cannot decode, rendering a grey placeholder instead of crashing.

**Known limitation:** OHOS `resources/rawfile/RawFileData/…` image paths (used in `contact.dat` for `icon_phone.svg` etc. and in `boarding.dat` for `umetrip_icon.jpg`) are not resolved on desktop. The rawfile convention only exists on OpenHarmony devices. On desktop these images render as grey placeholders. A TODO in [main.ets](../lib/main.ets) notes this needs path remapping.

---

## Problem Catalog

### Category: Framework Bugs

These are defects or missing capabilities in `@arktsx/ui` — the core component, layout, and rendering layer.

---

#### F-1. TextDrawer does not render `backgroundColor`

**Affected:** delivery_tracking.dat (timeline dots, `recycleTag` "回收包装" light-green background, `signedCheckIcon` "✓" blue circle), smart_home.dat (AC art details, switch knob, light circle ticks/arcs, status divider)

**Description:**

`TextDrawer.drawComponent` ([framework/text.ets:287](../../framework/lib/components/text.ets#L287)) overrides `ComponentDrawer.drawComponent` **without calling `super.drawComponent()`**. The base class is responsible for rendering the background fill:

```typescript
// Base ComponentDrawer.drawComponent (framework/render/drawer.ets:163-175)
if (node.style.color.alpha != 0) {
    DrawOperator.shape(canvas, this, node.style.color, node.style.gradient)
}
```

Since `TextDrawer` skips the base method entirely, **Text components never render their background color**. This affects all Text components with `backgroundColor` set in their styles — regardless of whether they have text content (`fontColor`) or are used as purely decorative colored shapes (empty `content`).

**Additional complication:** `ComponentStyle` merges `backgroundColor` and `color` into a single field:

```typescript
// framework/components/style.ets:415
this.color = style?.backgroundColor ?? style?.color ?? Color.Transparent
```

For Text components, `style.color` holds the **glyph (foreground) color** (set from `fontColor`). For Row/Column, `style.color` holds the **background** color. This dual meaning means a simple `DrawOperator.shape(canvas, this, style.color, ...)` call would paint the text color as background — making glyphs invisible against their own color.

**Fix attempt (reverted):**

1. Added a separate `backgroundColor` field to `ComponentStyle`, stored independently from `color`
2. Updated 3 style-merge paths to preserve `backgroundColor` separately
3. In `TextDrawer.drawComponent`, drew `style.backgroundColor` (the dedicated field) instead of `style.color`

Result: delivery_tracking timeline dots **did appear** after the fix. But smart_home AC art details **still did not render**. The fix was reverted because the AC art issue has an additional root cause (see **F-2** below). The separate `backgroundColor` approach is correct and should be re-applied.

**Status:** NOT FIXED. Requires re-application of the `backgroundColor`-separation fix + fix for F-2.

---

#### F-2. Text with Stretched/percent height clamps to intrinsic content height

**Affected:** smart_home.dat (AC art feet, display line, base bar — all decorative Text elements with percentage heights)

**Description:**

`TextLayout.applyConstraints` ([framework/text.ets:802-813](../../framework/lib/components/text.ets#L802-L813)) clamps non-Fixed-height Text to its intrinsic content size:

```typescript
protected applyConstraints(style: ComponentStyle, textSize: Size,
                           constraints: Constraints, clampToConstraints: boolean): Size {
    const intrinsicHeight = textSize.height + padding.amountByY
    const height = style.heightPolicy == SizePolicy.Fixed
        ? style.height
        : Math.max(0, Math.min(intrinsicHeight, clampToConstraints ? constraints.height.maxSize : Infinity))
    // ...
}
```

For empty Text (`content: ""`), the intrinsic height equals `defaultLineHeight` (~14px for the default font size). Even when the parent sets `constraints.height.maxSize = 100dp` (because the Text has `heightSpec: "100%"` → `heightPolicy: Stretched, heightPercent: 100`), the Text measures at `min(14, 100) = 14dp`.

This means:
- `acLeftFoot` / `acRightFoot` (Text, `height: "100%"`, `bg #4E72E9`) → clamped to ~14dp even if the parent Row is 50dp
- `acDisplayLine` (Text, `height: "4%"`, `bg #6885E9`) → clamped to ~14dp regardless of the percentage
- `lightArcBlue` (Text, `height: "16%"`, `bg #456AE8`) → clamped to ~14dp

The parent layout (`WeightedFlowLayout`) correctly sets the child's max constraint to `percent × availableSpace`. But `TextLayout.applyConstraints` ignores it — the Text always reports its intrinsic height. This makes **percentage heights on Text components effectively non-functional**.

**Status:** NOT FIXED. `TextLayout.applyConstraints` needs to respect the constraint's maxSize for Stretched-height Text when the text has a `backgroundColor` (i.e., when it's being used as a decorative shape).

---

#### F-3. Percentage-height constraint chain through deep nesting (suspected)

**Affected:** smart_home.dat (mainLightTopRow title clipped/narrowed)

**Description:**

`mainLightTopRow` is nested 4 levels deep with percentage heights at each level:
```
root (screen) → middleRow (23%) → mainLightCard (matchParent) → mainLightTopRow (18%)
```

On an 800dp screen: middleRow ≈ 184dp, minus padding (20dp) and gaps (20dp) → 144dp distributable. 18% = ~26dp. At fontSize 14, this should be enough for a Row with a text title.

The user reports the title row is almost completely clipped. This suggests the percentage-height constraint chain may lose precision or resolve incorrectly through deep nesting. The branch already includes fixes for cross-axis clamping and percent-based sizing in `WeightedFlowLayout`, but the issue persists.

**Status:** NOT FIXED. Requires focused debugging of the constraint chain for deeply nested percent components.

---

#### F-4. Emoji characters not rendering — no emoji font in FontCollection

**Affected:** All .dat files using Unicode emoji (world_cup.dat: 🇲🇽⚽ flags/balls; delivery_tracking.dat: ☺☹✓ symbols; boarding.dat; contact.dat)

**Description:**

Characters like 🇲🇽 (U+1F1F2 U+1F1FD, regional indicator flags), ⚽ (U+26BD), ☺ (U+263A), ✓ (U+2713) are Unicode emoji rendered as text glyphs through `ParagraphHolder` / Skia.

For color emoji (flags, ⚽), Skia requires an emoji font (e.g. Noto Color Emoji, Segoe UI Emoji, Apple Color Emoji) in its `FontCollection`. If `FontLoader` does not add an emoji font to the font collection, Skia renders tofu (empty boxes) or skips the glyphs entirely.

Simpler symbols (☺ U+263A, ✓ U+2713) are in the Miscellaneous Symbols block and may exist in some text fonts, but are not guaranteed.

**Status:** NOT FIXED. `FontLoader` / `FontCollection` needs an emoji font added to the font fallback chain.

**Note (2026-08-21):** `Noto Color Emoji` **is** installed on the Linux test machine (`/usr/share/fonts/truetype/noto/NotoColorEmoji.ttf`), but it is **missing from `LinuxOSFontFamilies`** ([platform.ets:179-187](../../graphics/lib/platform.ets#L179-L187)). The fix is to add `"Noto Color Emoji"` to that list (and `Segoe UI Emoji` / `Apple Color Emoji` for Windows/macOS), not necessarily to bundle a font. The `phoneIcon` "☎" (U+260E) case is subtle — U+260E is a "Miscellaneous Symbol", not a guaranteed color emoji; it renders red only if the emoji font provides a color glyph for it. Verify after adding the font.

---

#### F-5. Percentage width on a Text component is ignored

**Affected:** delivery_tracking.dat (`waybillText` `width: "70%"` — `"顺丰速运 SF0000000000001"` positions wrong relative to `sfBadge`), world_cup.dat (`matchA1Time` `width: "34%"`)

**Description (corrected 2026-08-21):**

The earlier hypothesis that `WeightedFlowLayout` fails to propagate a container's percentage width was **wrong** — that path works. Instrumented debug (`[Layout%]`) showed `matchA1Teams` (`width: "42%"`) resolves to `resolvedW=127.26` and passes `outerW=127.26` down to its children. A **container** percent width is applied correctly.

The real bug is on **Text** components: `styleParser` → `widthSpec: "70%"` sets `widthPolicy: Stretched` + `widthPercent: 70`, but `TextLayout.applyConstraints` ([text.ets:856-867](../../framework/lib/components/text.ets#L856-L867)) only checks `widthPolicy == SizePolicy.Fixed` and otherwise clamps to `min(intrinsicWidth, maxSize)`. It never reads `widthPercent`, so a Text with `width: "70%"` measures at its intrinsic width instead of 70% of the available width. `waybillText` therefore never ellipsizes/positions as a 70% box.

**Status:** FIXED (2026-08-21). `TextLayout.applyConstraints` now computes `maxSize * widthPercent / 100` for `Stretched` Text with a `widthPercent`.

---

### Category: a2ui-browser Bugs

These are defects in the A2UI protocol layer — style parsing, extended component resolution, or the mapping from JSON to framework components.

---

#### A-1. `borderColor`/`borderWidth` double-applied on Text

**Affected:** delivery_tracking.dat (SF badge — letters not centered in circle)

**Description:**

On Text components, `borderColor` and `borderWidth` are consumed by **two independent code paths:**

| Path | Code | Effect |
|---|---|---|
| `applyStylesFromJson` | [styleApplier.ets:77-86](../../a2ui/lib/styles/styleApplier.ets#L77-L86) | Applies `UseStyle({ stroke: stroke(width, color) })` — **component stroke** (border around the component box) |
| `applyTextStyles` | [extended/text.ets:109-120](../../a2ui/lib/extended/text.ets#L109-L120) | Reads `borderColor` → `textStroke`, `borderWidth` → `textStrokeWidth` — **text stroke** (border around glyphs, rendered as an inset RRect in `TextDrawer.drawComponent`) |

Plus, `borderRadius: 10` triggers auto-clip ([styleApplier.ets:117-120](../../a2ui/lib/styles/styleApplier.ets#L117-L120)), setting `clippable: true`.

In a 20×20 container with fontSize 9, the double-border and clipping interact to shift the visual center of the "SF" text.

The root cause is a design ambiguity: `borderColor`/`borderWidth` on a **Text** component should mean "border around the text box" (component stroke). But `applyTextStyles` reinterprets them as "text stroke" (outline around glyphs). The latter is almost never desired for the `.dat` use cases.

**Status:** NOT FIXED. `applyTextStyles` should NOT interpret `borderColor`/`borderWidth` as text stroke. Those are component-level properties. A separate property (e.g., `textStroke` / `textStrokeWidth`) should be used for glyph outlining, if needed.

---

#### A-2. ExtendedList uses `heightPolicy: Wrapped` — causes list to take full content height

**Affected:** delivery_tracking.dat (2.3 — can't scroll to bottom items)

**Description:**

`ExtendedList` ([extended/list.ets:61-62](../../a2ui/lib/extended/list.ets#L61-L62)) wraps `ScrollableColumn` with `heightPolicy: Wrapped`:

```typescript
ScrollableColumn({ contentGap: options.space ?? 0 } as ScrollableFlowStyle) {
    UseStyle({ heightPolicy: SizePolicy.Wrapped })
    // ...
}
```

A scrollable container with `Wrapped` height takes its **full content height** — no scrolling is needed because the container is tall enough to show everything. This has two consequences:

1. The List expands to its full content height (~350px for 6 timeline events)
2. Items placed **after** the List in a non-scrollable parent Column are pushed below the viewport

This is a contributing factor to issue 2.3 (`.dat` structure places items outside the List). But the browser's choice of `Wrapped` for a scrollable container is questionable — a scrollable container with `Wrapped` height never actually scrolls unless constrained externally.

Note: the standard (non-extended) List component uses `heightPolicy: Stretched` ([list.ets:188-189](../../a2ui/lib/list.ets#L188-L189)), which fills the remaining space and scrolls internally.

**Status:** NOT FIXED. The ExtendedList should likely use `Stretched` height (like the standard List) or provide a way for the `.dat` to specify the desired height policy.

---

#### A-3. Track color rendering discrepancy (suspected)

**Affected:** smart_home.dat (3.3 — device switch track appears gray instead of blue-purple `#6A86E9`)

**Description:**

The switch track (`deviceSwitchTrack`) is a Row with `backgroundColor: "#FF6A86E9"`. The user reports it renders as "сероватая полоска" (gray-ish bar), not blue-purple.

Possible causes:
- `parseHexColor` byte-order issue in [extended/common.ets:55-56](../../a2ui/lib/extended/common.ets#L55-L56): `new Color((a << 24) | (r << 16) | (g << 8) | b)` — need to verify the Color constructor's expected byte order
- GPU color profile or rendering pipeline difference
- The Row's background is being overridden by some theme default

**Status:** NOT FIXED. Requires investigation with a color test case.

---

### Category: .dat File Issues

These are problems in the sample `.dat` files themselves — incorrect values, missing properties, or flawed component architecture.

---

#### D-1. contact.dat — ringtoneCard text clipping

**Component:** `ringtoneCard` — Row, `height: 74`, `padding: {top:16, bottom:16}`

The Row content area is `74 − 32 = 42px`. The inner Column needs `~23 (fontSize 17) + 5 (itemMargin) + ~20 (fontSize 15) = ~48px`. Overflow: **~6px**. The bottom text "电话铃声" is clipped.

**Fix:** Increase card height to ~80, or reduce `itemMargin` to 2, or reduce padding.

---

#### D-2. contact.dat — phoneCard asymmetric padding + overflow

**Component:** `phoneCard` — Column, `height: 74`, `padding: {top:16, bottom:14}`

`padding.bottom: 14` is already 2px smaller than `padding.top: 16`. Content overflow (~5px) eats the remaining visual bottom padding. "手机 - 未知" appears pressed against the card border.

**Fix:** Set `padding.bottom: 16` (symmetric) and increase `height` to ~80.

**Note (2026-08-21, confirmed):** both D-1 and D-2 clip via the **auto-clip** — `borderRadius: 19` triggers `clippable: true` ([styleApplier.ets:117-120](../../a2ui/lib/styles/styleApplier.ets#L117-L120)), which cuts the overflowing subtitle at the card's bottom edge (a horizontal cut line through the glyphs, ~half the line height). The text itself measures/draws correctly (verified: full width, `lines=1`, no truncation). Since the `.dat` can't be modified, the renderer-side levers are: (a) stop auto-clipping on `borderRadius`, or (b) grow a fixed `height` to fit overflowing content.

---

#### D-3. delivery_tracking.dat — items outside scrollable List

**Component:** `shipButtonRow` and `destinationRow` are siblings of `timelineList` in the root Column, not children of the List.

The root Column is not scrollable. If total content height exceeds the viewport, the bottom items are permanently inaccessible.

**Fix options:**
- Move `shipButtonRow` and `destinationRow` **inside** the List (everything scrolls together)
- Or give the List a constrained/fixed height (e.g., `weight: 1`) so the root Column fits within the viewport

---

#### D-4. smart_home.dat — light circle oval (width ≠ height)

**Component:** `lightCircle` Column has `width: "76%"`, `height: "84%"` — different percentages.

With `borderRadius: 999`, a non-square component produces a **stadium/oval**, not a circle.

**Fix:** Use equal width and height percentages (e.g., both `"76%"` or both `"84%"`).

---

#### D-5. smart_home.dat — Progress slider extremely narrow

**Component:** `mainLightSliderTrack` (Progress) has `height: "14%"` inside `mainLightSliderWrap` which has `height: "22%"` of the card.

22% of ~144dp distributable space = ~32dp. 14% of 32dp = **~4.5dp** for the slider.

**Fix:** Use a larger relative height (e.g., `height: "40%"`) or an absolute value (e.g., `height: 20`).

---

#### D-6. smart_home.dat — missing explicit `itemMargin` on rows

**Components:** `mainLightBottomRow`, `statusCard`

Both rows lack `itemMargin`. While `justifyContent: "spaceBetween"` distributes remaining space, there is no guaranteed minimum gap between children.

**Fix:** Add explicit `itemMargin` values (e.g., `itemMargin: 8` or `itemMargin: 12`).

---

#### D-7. world_cup.dat — view switch buttons pushed left

`headerRow` has `justifyContent: "start"`. `brandRow` and `viewSwitchRow` both stack on the left. Buttons should be on the right.

**Fix:** Change to `justifyContent: "spaceBetween"`. See [§4.1](#41-view-switch-buttons-比赛排名-pushed-left).

---

#### D-8. world_cup.dat — table headers misaligned over columns

Widths sum to 94% (38% + 8×7%), not 100%. `rankHeaderTeam` is missing `textAlign: "center"`. Headers use data binding — if unresolved, render as empty strings.

**Fix:** Adjust widths to sum 100%; add `textAlign: "center"` to team header. See [§4.2](#42-table-headers-misaligned--not-positioned-over-data-columns).

---

#### D-9. world_cup.dat — buttons not centered (superseded)

~~`fullRankButton` inside `rankCard` and `moreMatchButton` inside `matchCard` — both parent Columns lack `alignItems: "center"`.~~

**Superseded (2026-08-21):** the design intent is **left-aligned with ~20px indent**, not centered. `fullRankButton` is actually correct — it is indented by its parent `rankCard`'s `padding.left: 20`. `moreMatchButton` looks broken because its object `margin: {left: 22}` is **dropped** by `ExtendedButton` (see §4.6). No `.dat` change needed; the fix is in the renderer.

---

#### D-10. boarding.dat — bottom buttons clipped, root not scrollable

Root Column height ~706dp exceeds viewport. `actionRow` buttons pushed below visible area. Same pattern as D-3.

**Fix:** Use List/ScrollableColumn as root, or constrain boardingCard height. See [§5.2](#52-green-bottom-buttons-clipped--disappear-on-short-screens).

---

#### D-11. boarding.dat — missing `textOverflow: "ellipsis"` on ~19 texts

Only 3 of ~25 Text components have `textOverflow: "ellipsis"`. The rest default to `Clip` — ugly cutoff when text overflows.

**Fix:** Add `textOverflow: "ellipsis"` to all Text components with `maxLines: 1`. See [§5.3](#53-text-clipping-inconsistency--ellipsis-on-3-texts-ugly-clip-on-19).

---

#### D-12. boarding.dat — security badge text clipped by pill shape

`securityBadge` has `borderRadius: 24` on `height: 48` (pill) with **no padding**. Auto-clip from borderRadius cuts text near curved edges.

**Fix:** Add `padding: {top: 4, bottom: 4, left: 8, right: 8}`. See [§5.4](#54-security-badge--text-pressed-against-edges-clipped-by-pill-shape).

---

**Additional .dat issues already covered above (cross-references):**

- **Table dividers not visible** (world_cup 4.3, 4.5) → Framework F-1
- **"查看更多比赛" button overflows card** (world_cup 4.6) → a2ui-browser (auto-clip/margin-wrapper)

---

## 1. contact.dat

### 1.1. ringtoneSubtitle "电话铃声" — text clipped at bottom

**Component tree:**

```
ringtoneCard: Row  height: 74  padding: {top:16, bottom:16}  alignItems: "center"
├── ringtoneTexts: Column  itemMargin: 5
│   ├── ringtoneTitle: Text "默认"         fontSize: 17
│   └── ringtoneSubtitle: Text "电话铃声"   fontSize: 15
└── ringtoneArrow: Text "›"               fontSize: 30
```

**Calculation:**

| | Value |
|---|---|
| Row content area | 74 − 16 − 16 = **42px** |
| Column content needed | ~23 (fontSize 17) + 5 (gap) + ~20 (fontSize 15) = **~48px** |
| Overflow | **~6px** |

The Row has `alignItems: "center"` which centers the Column vertically within the 42px area, but the Column's own content (48px) still overflows. The bottom text "电话铃声" gets clipped.

**Verdict: `.dat` (D-1)** — fixed height 74px on the card is too small for two lines of text with padding 16/16 and itemMargin 5. Increase height to ~80, or reduce `itemMargin` to 2, or reduce padding.

### 1.2. phoneCard — asymmetric top vs bottom padding, bottom text pressed against border

**Component tree:**

```
phoneCard: Column  height: 74  padding: {top:16, bottom:14}  itemMargin: 5
├── phoneNumber: Text "950800"       fontSize: 18
└── phoneType: Text "手机 - 未知"    fontSize: 15
```

**Calculation:**

| | Value |
|---|---|
| Column content area | 74 − 16 − 14 = **44px** |
| Content needed | ~24 (fontSize 18) + 5 (gap) + ~20 (fontSize 15) = **~49px** |
| Overflow | **~5px** |
| padding.top vs padding.bottom | 16 vs 14 (already 2px asymmetry) |

Two compounding factors: `padding.bottom: 14` is already 2px smaller than `padding.top: 16`, and content overflows by ~5px, eating the remaining visual bottom padding. "手机 - 未知" appears pressed against the card's bottom border.

**Verdict: `.dat` (D-2)** — set `padding.bottom: 16` (symmetric) and increase `height` to ~80.

---

## 2. delivery_tracking.dat

### 2.1. SF badge — letters not centered in the circle

**Component:**

```json
{"id":"sfBadge","component":"Text","content":"SF","styles":{
  "width":20,"height":20,
  "borderColor":"#FF222222","borderWidth":1,"borderRadius":10,
  "fontSize":9,"fontWeight":"700","fontColor":"#FF222222","textAlign":"center"
}}
```

**Rendering path analysis:** The properties `borderColor` and `borderWidth` on a Text component are consumed by **two independent code paths:**

| Path | Code | Effect |
|---|---|---|
| `applyStylesFromJson` | [styleApplier.ets:77-86](../../a2ui/lib/styles/styleApplier.ets#L77-L86) | Applies `UseStyle({ stroke: stroke(width, color) })` — **component stroke** (border around the component box) |
| `applyTextStyles` | [extended/text.ets:109-120](../../a2ui/lib/extended/text.ets#L109-L120) | Reads `borderColor` → `textStroke`, `borderWidth` → `textStrokeWidth` — **text stroke** (outline around glyphs, rendered as an inset RRect in `TextDrawer.drawComponent`) |

Additionally, `borderRadius: 10` triggers auto-clip ([styleApplier.ets:117-120](../../a2ui/lib/styles/styleApplier.ets#L117-L120)), setting `clippable: true`. In a 20×20 container with fontSize 9, the double-border and clipping interact to shift the visual center of the "SF" text.

**Verdict: a2ui-browser (A-1)** — `applyTextStyles` should NOT reinterpret `borderColor`/`borderWidth` as text stroke. Those are component-level properties.

### 2.2. Timeline dots not visible

All timeline dots are Text components with empty `content: ""` and `backgroundColor` — used as purely decorative colored circles:

```json
{"id":"eventDeliveredDot","component":"Text","content":"",
 "styles":{"width":7,"height":7,"backgroundColor":"#FFC8CCD3","borderRadius":4}}
```

**Verdict: Framework F-1** — `TextDrawer.drawComponent` does not call `super.drawComponent()`, so background color is never painted. Secondary issue: dot color `#C8CCD3` on white has contrast ratio ≈ 1.56:1 (should be darkened even after F-1 fix).

### 2.3. Cannot scroll to "我要寄件" button and destination address

**Architecture of the root Column:**

```
Column root (NOT scrollable, heightPolicy: Wrapped)
├── headerRow           height: 36
├── signStatusRow       height: 38
├── promiseCard         auto height (~170px)
├── timelineList    ←── List = ScrollableColumn, heightPolicy: Wrapped (see A-2)
│   └── 6 events        total content ~350px
├── shipButtonRow       (~50px)   ← OUTSIDE the List
└── destinationRow      (~40px)   ← OUTSIDE the List
```

Total root height: 36 + 38 + 170 + 350 + 50 + 40 + root padding ≈ **700px**. If the viewport is smaller, `shipButtonRow` and `destinationRow` are pushed below the visible area. The root Column is not scrollable, and these items live outside the scrollable List.

**Verdict: `.dat` structure (D-3) + a2ui-browser (A-2)** — items should be inside the List, or List should use `Stretched` height to fill remaining space and scroll internally.

### 2.4. "回收包装" (recycleTag) — light-green background not visible

```json
{"id":"recycleTag","component":"Text","content":"回收包装","styles":{
  "height":20,"backgroundColor":"#FFE7F7EE","borderRadius":4,
  "padding":{"top":0,"right":6,"bottom":0,"left":6},
  "fontSize":11,"fontWeight":"700","fontColor":"#FF38B071","textAlign":"center"
}}
```

The green `fontColor` (`#38B071`) renders, but the light-green `backgroundColor` (`#E7F7EE`) does not — same **F-1** root cause: `TextDrawer` skips the base `drawComponent`, so the background fill is never painted.

**Verdict: Framework F-1**

### 2.5. "✓" (signedCheckIcon) not visible

```json
{"id":"signedCheckIcon","component":"Text","content":"✓","styles":{
  "width":22,"height":22,"backgroundColor":"#FF1677FF","borderRadius":11,
  "fontSize":14,"fontWeight":"800","fontColor":"#FFFFFFFF","textAlign":"center"
}}
```

White "✓" on a blue `backgroundColor` (`#1677FF`). The blue circle is never painted (**F-1**), so the white glyph renders on the transparent/white card background → invisible.

**Verdict: Framework F-1**

---

## 3. smart_home.dat

### 3.1. Framework-level: Text backgroundColor never rendered

This is the root cause for issues 3.2–3.4 and 3.7 below. **See Framework F-1** for full analysis. `smart_home.dat` heavily uses Text components with `backgroundColor` as decorative shapes (lines, dots, arcs, switch knobs, dividers) — all invisible due to `TextDrawer` skipping the base `drawComponent`.

### 3.2. AC illustration: only main body visible, all details invisible

**Component tree:**

```
Column acArtWrap (height: 46% of deviceControlCard, alignItems: center)
├── Column acBody (width 56%, height 36%, bg #DCE4FB, borderRadius 16, borderColor #FFF4F7FF, borderWidth 2)
│   ├── Text acTopSpace (width matchParent, height 70%, empty)        ← spacer
│   └── Text acDisplayLine (width 14%, height 4%, bg #6885E9)         ← blue line → INVISIBLE
├── Text acBase (width 62%, height 6%, bg #D4DDFE, borderRadius 10)   ← blue base → INVISIBLE
└── Row acFeetRow (width 58%, height 8%)
    ├── Text acLeftFoot (width 5%, height 100%, bg #4E72E9)            ← blue foot → INVISIBLE
    ├── Text acFeetGap (width 82%, height 100%, empty)                 ← spacer
    └── Text acRightFoot (width 5%, height 100%, bg #4E72E9)           ← blue foot → INVISIBLE
```

**What rendered:** Only `acBody` (Column) — its background `#DCE4FB` rendered as a light gray-ish rounded rectangle. `acDisplayLine`, `acBase`, `acLeftFoot`, `acRightFoot` — all Text → backgrounds not rendered.

**Two bugs compound here:**
1. **F-1**: TextDrawer doesn't draw background → all decorative Text invisible
2. **F-2**: `TextLayout.applyConstraints` clamps Stretched/percent Text to intrinsic height (~14dp) → even when F-1 is fixed, the feet (height "100%", bg #4E72E9) only paint a ~14dp-tall strip, not the full parent height

**Verdict: Framework F-1 + F-2**

### 3.3. Device switch: only track visible, knob invisible

```
Row deviceSwitchTrack (width 70%, height 86%, bg #6A86E9, borderRadius 999)
├── Text deviceSwitchLeft (width 28%, empty)          ← spacer
├── Text deviceSwitchKnob (width 18%, height 78%, bg #FFFFFF)  ← white knob → INVISIBLE
└── Text deviceSwitchRight (width 28%, empty)         ← spacer
```

Track (Row) renders its background. Knob (Text, white bg) — invisible due to F-1. Additionally, user reports the track appears gray, not blue-purple `#6A86E9` (see A-3).

**Verdict: Framework F-1** (knob) + **a2ui-browser A-3** (track color, suspected)

### 3.4. Light circle dial: oval instead of circle + invisible elements

**Oval shape:** `lightCircle` Column has `width: "76%"`, `height: "84%"` — different percentages → `borderRadius: 999` produces an oval/stadium, not a circle.

**Decorative elements (all Text with backgroundColor, all invisible):**

```
Column lightCircle (bg #F8F9FB, border #E7EAF0 3px, borderRadius 999)
├── Row lightArcWrap (height 14%)
│   ├── Text lightArcBlue (width 50%, height 16%, bg #456AE8)         ← blue arc → INVISIBLE
│   └── ... spacers
├── Row lightCenterRow (height 40%)
│   ├── Text lightTickLeft (bg #E5E9F1)                               ← tick → INVISIBLE
│   ├── Column lightCenterCol
│   │   ├── Text lightTickTop (bg #E5E9F1)                            ← tick → INVISIBLE
│   │   ├── Image lightBulbIcon (lamp-ceiling, #C9D3F8)               ← renders OK
│   │   └── Text lightTickBottom (bg #E5E9F1)                         ← tick → INVISIBLE
│   └── Text lightTickRight (bg #E5E9F1)                              ← tick → INVISIBLE
└── Text lightBottomGap (height 10%, empty)                          ← spacer
```

Debug mode confirmed: Text bounds visible as rectangles, but no background painted. Only the lightBulbIcon Image renders.

**Verdict: `.dat` (D-4)** — oval due to 76%≠84%. **Framework F-1** — all decorative ticks and arc invisible.

### 3.5. mainLightTopRow: title clipped/narrowed

```
Column mainLightCard (height: matchParent inside middleRow 23% screen, padding 10, itemMargin 10)
├── Row mainLightTopRow (height 18%)         ← ~26dp on 800dp screen
│   ├── Text mainLightTitle "主灯" (fontSize 14)
│   └── Column mainLightChevronChip (height 76%)
├── Column mainLightSliderWrap (height 22%)
└── Row mainLightBottomRow (height 22%)
```

On an 800dp screen: middleRow ≈ 184dp, minus padding 20dp, minus gaps 20dp → 144dp distributable. 18% = ~26dp. At fontSize 14 with `alignItems: center`, the title should fit. The reported near-total clipping suggests the percentage-height constraint chain may not resolve correctly through deep nesting (4 levels: root → middleRow 23% → mainLightCard matchParent → mainLightTopRow 18%).

**Verdict: Framework F-3 (suspected)** — requires focused debugging of the constraint chain.

### 3.6. Progress slider: extremely narrow (~4.5dp)

```
mainLightSliderWrap (height 22% of ~144dp ≈ 32dp)
└── Progress mainLightSliderTrack (height 14%) → 32 × 0.14 ≈ 4.5dp
```

The Progress component gets only ~4.5dp height. "Видна лишь малая часть".

**Verdict: `.dat` (D-5)** — `height: "14%"` inside `height: "22%"` yields insufficient space. Use larger relative or absolute height.

### 3.7. statusDivider: invisible

```json
{"component":"Text","content":"","styles":{"width":"0.7%","height":"44%","backgroundColor":"#FFF0F2F6","borderRadius":8}}
```

Text with empty content + backgroundColor. Background not rendered.

**Verdict: Framework F-1**

### 3.8. Missing gaps in mainLightBottomRow and statusCard

Both rows lack explicit `itemMargin`. With `justifyContent: "spaceBetween"`, remaining space is distributed as gap, but there's no guaranteed minimum spacing.

**Verdict: `.dat` (D-6)** — add explicit `itemMargin`.

---

## 4. world_cup.dat

### 4.1. View switch buttons ("比赛"/"排名") pushed left

**Component:** `headerRow` — Row, `justifyContent: "start"`.

`brandRow` (logo + title) sits on the left, `viewSwitchRow` (buttons) follows directly after. With `justifyContent: "start"`, both groups stack on the left. The buttons should be on the right side.

**Verdict: `.dat`** — change to `justifyContent: "spaceBetween"` or add a spacer between brandRow and viewSwitchRow.

### 4.2. Table headers misaligned — not positioned over data columns

**Component:** `tableHeaderRowA` — Row with 9 children at `justifyContent: "spaceBetween"`.

Two compounding problems:

**A. Widths don't sum to 100%:** Team name column = 38%, 8 stat columns × 7% = 56%. Total = **94%**. With `justifyContent: "spaceBetween"`, the 6% remainder is distributed as 8 gaps of 0.75% each, shifting column positions unpredictably compared to the data rows below.

**B. Missing `textAlign: "center"` on team header:** `rankHeaderTeam` ("队伍") is the only header without `textAlign: "center"`. It defaults to `Start`, while all other headers are centered within their 7% slots. This creates a visual mismatch — the first column's label is left-aligned while its data cells are... also left-aligned. But the header and data row may measure differently due to different font sizes (header: 14, data: 16).

Additionally, headers use **data binding** `content: {path: "/rankings/headers/team"}`. If `updateDataModel` resolution fails or is delayed, headers render as empty strings, completely breaking alignment.

**Verdict: `.dat`** — widths 94%≠100%, missing `textAlign: "center"`. Data binding resolution — potential **a2ui-browser** issue.

### 4.3. Table row dividers not visible

```json
{"component":"Text","content":"","styles":{"width":"matchParent","height":1,"backgroundColor":"#FFDBDEE5"}}
```

Same pattern: Text with empty content + backgroundColor used as a horizontal line.

**Verdict: Framework F-1** — TextDrawer does not render backgroundColor.

### 4.4. "查看完整名次" button — actually correct (superseded)

`fullRankButton` has no `margin`; it is left-indented by its parent `rankCard`'s `padding.left: 20`. That is the correct/intended look.

~~Design intent is centered.~~ **Superseded (2026-08-21):** left-aligned with ~20px padding is correct; no centering needed. Contrast with §4.6, where `moreMatchButton` genuinely breaks because its own object `margin` is dropped.

**Verdict:** none — `fullRankButton` renders correctly.

### 4.5. Vertical and horizontal dividers in matchCard not visible

Vertical: `Text "", width:1, height:58, bg #D8DCE3`
Horizontal: `Text "", width:matchParent, height:1, bg #DDE1E8`

**Verdict: Framework F-1** — TextDrawer does not render backgroundColor.

### 4.6. "查看更多比赛" button: touches card left edge (object margin dropped)

`moreMatchButton` has `margin: {top: 18, left: 22}` inside `matchCard` Column. `fullRankButton` has **no** `margin` — it is indented by its parent `rankCard`'s `padding.left: 20`, which is why it looks correct.

**Root cause (2026-08-21 correction):** `ExtendedButton` ([extended/button.ets](../../a2ui/lib/extended/button.ets)) applies styles via `applyStylesFromJson` **directly** and does **not** route through `ExtendedRegistryComponent`. `applyStyles` ([styleApplier.ets](../../a2ui/lib/styles/styleApplier.ets)) only handles a **numeric** `margin` (`typeof margin === "number"`); an **object** `margin` `{top,left}` is parsed but silently dropped. So the button's `left: 22` never applies and it renders at `x = 0` (the card's left edge, since `matchCard` has `padding.left: 0`).

The earlier note that `ExtendedRegistryComponent` translates the margin to padding was **incorrect for the Button** — that path is used by Text/List/Row/Column, not by `ExtendedButton`.

**Verdict:** **a2ui-browser** — object `margin` is dropped for `ExtendedButton` (and any extended component that bypasses `ExtendedRegistryComponent`). Fix: make the button handle object margin (translate `margin` → `padding`/offset), or route it through `ExtendedRegistryComponent`.

---

## 5. boarding.dat

### 5.1. Emoji not rendering — affects all .dat files

See **Framework F-4** for full analysis. The root cause is that `FontLoader` / `FontCollection` does not include an emoji font, so Skia cannot render color emoji glyphs (flags, ⚽) and may skip simpler symbols (☺, ✓).

**Verdict: Framework F-4**

### 5.2. Green bottom buttons clipped / disappear on short screens

Root structure:
```
Column root (NOT scrollable, space: 8, padding: 0/12/12/12)
├── headerWrap     (height: 72)
├── noticeBar      (height: 36)
└── boardingCard   (auto height, ~570dp)
    └── qrSection (224×224) + routeCard (~100) + actionRow (40) + gaps + padding
```

Total root height: 72 + 36 + ~570 + 8×2 + 12 = **~706dp**. On a 600–700dp viewport (with window chrome), the actionRow buttons fall below the visible area. The root Column is not scrollable — same architectural pattern as delivery_tracking.dat issue 2.3.

**Verdict: `.dat` structure** — root should be a List/ScrollableColumn, or boardingCard should have constrained height with internal scrolling.

### 5.3. Text clipping inconsistency — ellipsis on 3 texts, ugly clip on ~19

Systematic audit of all Text components in boarding.dat:

**Have `textOverflow: "ellipsis"` → show ellipsis correctly:**
- `flightTitle`, `summaryText`, `noticeText` — **3 texts total**

**Have `maxLines: 1` but NO `textOverflow` → default Clip → ugly cutoff:**
- `noticeLead`, `easyCheckText`, `easyCheckAction`
- `badgeTop`, `badgeMain`, `badgeSub`
- `departureTitle`, `arrivalTitle`
- `gateLabel`, `gateValue`, `timeLabel`, `timeValue`, `seatLabel`, `seatValue`
- `passengerText`, `cabinText`, `qrNoticeText`, `appText`, `shareText`
- **~19 texts total**

**Green buttons wrap text:** `seatMapButton` and `proofButton` are Button components (not Text). Buttons appear to allow text wrapping by default.

**Verdict: `.dat`** — `textOverflow: "ellipsis"` is missing on the vast majority of single-line Text components.

### 5.4. Security badge — text pressed against edges, clipped by pill shape

```json
{"id":"securityBadge","component":"Column","styles":{
  "width":"22%","height":48,
  "borderColor":"#FF4A57F1","borderWidth":2,"borderRadius":24,
  "alignItems":"center","justifyContent":"center"
}}
```

- `borderRadius: 24` on `height: 48` → fully rounded sides (pill shape)
- **No padding set** → content abuts the component edges
- Auto-clip from `borderRadius` ([styleApplier.ets:117-120](../../a2ui/lib/styles/styleApplier.ets#L117-L120)) clips content to the pill shape
- Three text lines (fontSize 8 + 14 + 6, `itemMargin: 1`) centered vertically in 48dp
- "安检验证" (fontSize 14, bold) is wide enough to reach the curved side edges where auto-clip cuts it off

**Verdict: `.dat`** — needs `padding` (especially left/right) to keep text within the flat area of the pill, away from the rounded corners where auto-clip applies.

---

## Summary

| # | File | Issue | Category |
|---|---|---|---|
| 1.1 | contact.dat | "电话铃声" clipped — card height 74 too small | `.dat` values |
| 1.2 | contact.dat | Asymmetric padding + overflow in phoneCard | `.dat` values |
| 2.1 | delivery_tracking.dat | SF badge off-center — borderColor/borderWidth double-applied | a2ui-browser |
| 2.2 | delivery_tracking.dat | Timeline dots invisible — TextDrawer skips background | Framework F-1 |
| 2.3 | delivery_tracking.dat | Can't scroll to bottom items — layout architecture | `.dat` structure |
| 2.4 | delivery_tracking.dat | "回收包装" light-green bg invisible — TextDrawer skips background | Framework F-1 |
| 2.5 | delivery_tracking.dat | "✓" signedCheckIcon invisible — blue bg never painted | Framework F-1 |
| 3.1 | smart_home.dat | All Text bg colors never rendered | Framework F-1 |
| 3.2 | smart_home.dat | AC illustration details invisible | → Framework F-1 |
| 3.3 | smart_home.dat | Switch knob invisible | → Framework F-1 |
| 3.4 | smart_home.dat | Light circle oval (width≠height) + ticks invisible | `.dat` + → F-1 |
| 3.5 | smart_home.dat | mainLightTopRow title clipped | Framework F-3 (suspected) |
| 3.6 | smart_home.dat | Progress slider extremely narrow (~4.5dp) | `.dat` values |
| 3.7 | smart_home.dat | statusDivider invisible | → Framework F-1 |
| 3.8 | smart_home.dat | Missing gaps — no explicit itemMargin | `.dat` values |
| 4.1 | world_cup.dat | View switch buttons pushed left — justifyContent: start | `.dat` values |
| 4.2 | world_cup.dat | Table headers misaligned — widths 94%≠100%, missing textAlign | `.dat` values |
| 4.3 | world_cup.dat | Table row dividers not visible | → Framework F-1 |
| 4.4 | world_cup.dat | "查看完整名次" button — actually correct (left-indented by padding) | none |
| 4.5 | world_cup.dat | Match card dividers not visible | → Framework F-1 |
| 4.6 | world_cup.dat | "查看更多比赛" button touches card edge — object `margin` dropped | a2ui-browser |
| 2.6 | delivery_tracking.dat | waybillText `width: "70%"` ignored — TextLayout ignores percent width | Framework F-5 (FIXED) |
| 5.1 | boarding.dat (all) | Emoji not rendering — no emoji font in FontCollection | Framework F-4 |
| 5.2 | boarding.dat | Bottom buttons clipped/disappear — root not scrollable | `.dat` structure |
| 5.3 | boarding.dat | Text ugly clip on ~19 texts — missing `textOverflow: "ellipsis"` | `.dat` values |
| 5.4 | boarding.dat | Security badge text clipped by pill shape — no padding | `.dat` values |

---

## Fix Attempts and Outcomes

### Attempt 1: Draw `style.color` as background in TextDrawer

**Date:** 2026-08-03
**Files:** `framework/lib/components/text.ets`
**Approach:** Added `DrawOperator.shape(canvas, this, node.style.color, node.style.gradient)` to `TextDrawer.drawComponent`.

**Outcome:** **REVERTED.** For Text components, `style.color` = text (foreground) color, not background. Painting it as background fill made glyphs invisible — all text across the entire framework appeared as colored rectangles.

---

### Attempt 2: Separate `backgroundColor` field + draw it in TextDrawer

**Date:** 2026-08-03
**Files:** `framework/lib/components/text.ets`, `framework/lib/components/style.ets`
**Approach:**
1. Added `backgroundColor?: Color` field to `ComponentStyle`, stored independently from `color`
2. Updated 3 style-merge paths
3. `TextDrawer.drawComponent` draws `style.backgroundColor` (the dedicated field)

**Outcome:** **REVERTED.** Partial success: delivery_tracking timeline dots appeared. But smart_home AC art still broken. This is because the AC art has an **additional** problem (F-2): Text with Stretched/percent height clamps to intrinsic content height (~14dp). The `backgroundColor` was being drawn, but on a component that measured at only ~14dp — too small to see.

The `backgroundColor`-separation approach is **conceptually correct** and should be re-applied together with a fix for F-2.

---

### Attempt 3: `backgroundColor` field + propagate in `appendDefinedStyle` + draw in TextDrawer (confirmed)

**Date:** 2026-08-21
**Files:** `framework/lib/components/text.ets`, `framework/lib/components/style.ets`
**Approach (test mode, then reverted):**
1. `ComponentStyle`: added `backgroundColor: Color = Color.Transparent`.
2. `assignStyle`: `this.backgroundColor = style?.backgroundColor ?? Color.Transparent`.
3. **Key missing piece** that Attempt 2 did not capture: `appendDefinedStyle` was **dropping** `backgroundColor` — it merged it into `color` (`source.backgroundColor ?? source.color`) but never copied `source.backgroundColor → target.backgroundColor`. Added that propagation.
4. `TextDrawer.drawComponent`: draws `node.style.backgroundColor` via `DrawOperator.shape`.

**Outcome:** **CONFIRMED WORKING** for delivery_tracking. Timeline dots/lines, `recycleTag` background, `signedCheckIcon` background all rendered (verified with a temporary `[TextBG]` log + visual check).

**Known remaining bug (separate from F-1):** a Text with **both** `backgroundColor` and `fontColor` still loses `fontColor` — because `assignStyle`/`appendDefinedStyle` still do `color = backgroundColor ?? color`, so the glyph color falls back to the background color. This is the `fontColor`-loss root cause, fixed only by the full clean-separation plan (Phase A).

**Note:** this minimal fix only restores the background fill; the full root fix (foreground/backgroundColor separation + theme reclassification + F-2) is described in the "Clean color separation" section below.

---

## Fix Plan — Recommended Order

### Clean color separation (root fix for F-1 + the `fontColor` loss)

**Root cause:** `Style.color` is overloaded — background/fill for shape components (Row/Column/Button/Canvas), but foreground/glyph for Text (via `TextCoreNode.foreground` getter at [text.ets:984](../../framework/lib/components/text.ets#L984)). `assignStyle` also merges `backgroundColor ?? color` into `color`, so a Text with both `backgroundColor` and `fontColor` loses the font color.

**Target model:**
- `foreground` — text/glyph color (uniform)
- `backgroundColor` — fill/background color (uniform)
- `color` — removed (or a temporary alias during migration)

**Phase A — plumbing (small, isolated, ~6 files):**
1. `ComponentStyle`: add dedicated `backgroundColor: Color = Color.Transparent`.
2. `assignStyle` + 3 merge paths ([style.ets:482,623,677](../../framework/lib/components/style.ets#L482)): separate `color`/`backgroundColor`/`foreground`; drop `backgroundColor ?? color`.
3. `ComponentDrawer.drawComponent` ([drawer.ets:178](../../framework/lib/render/drawer.ets#L178)) + `CanvasDrawer` ([canvas.ets:38](../../framework/lib/components/canvas.ets#L38)): draw `backgroundColor` instead of `color`.
4. `TextCoreNode.foreground` getter: return `foreground`, not `color`.
5. `TextDrawer.drawComponent`: call `super.drawComponent()` → paints `backgroundColor`.
6. a2ui `fontColor` → `foreground` ([extended/text.ets:138](../../a2ui/lib/extended/text.ets#L138)).

**Phase B — theme reclassification (bulk, ~103 `color:`):**
Reclassify every `color:` in `a2uiTheme.ets` (37), `theme/arkui.ets` (9), `theme/ohos-theme.ets` (15), `theme/styles.ets` (42) into explicit `foreground` or `backgroundColor`.

**Phase C — F-2 (must ship together with F-1):**
`TextLayout.applyConstraints` must respect `heightPercent` for decorative Text (else smart_home AC art stays broken).

**Rollout:** Phase A first (verify on delivery_tracking), then Phase B file-by-file, then Phase C. The minimal F-1 smoke-test is "Attempt 2" — add a `backgroundColor` field and draw it in `TextDrawer`; this renders delivery_tracking dots/lines/`recycleTag`/`signedCheckIcon` backgrounds without breaking plain-text glyphs (only the `fontColor`+`backgroundColor` combined case stays wrong until the full merge fix).

---

### Stage 1 (P0): F-1 + F-2 — together

**Why together:** Attempt 2 proved F-1 alone is insufficient. Timeline dots rendered (Fixed height), but AC art did not (Stretched/percent height) — `TextLayout.applyConstraints` clamped height to intrinsic ~14dp.

**Steps:**
1. Re-apply `backgroundColor` separation in `ComponentStyle` — separate field, stored independently from `color`
2. Update 3 style-merge paths to preserve `backgroundColor`
3. In `TextDrawer.drawComponent`, draw `style.backgroundColor` (the dedicated field) via `DrawOperator.shape`
4. In `TextLayout.applyConstraints`, for Stretched/percent Text that has a `backgroundColor` set, respect `constraints.height.maxSize` instead of clamping to intrinsic height

**Fixes:** ~12 issues — timeline dots (2.2), AC art (3.2), switch knob (3.3), light circle ticks/arcs (3.4), statusDivider (3.7), table dividers (4.3), match card dividers (4.5).

**Risk:** Low. The `backgroundColor` separation was already tested. F-2 is the logical extension.

---

### Stage 2 (P1): A-1 — borderColor/borderWidth double-application

**Steps:** In `applyTextStyles` ([extended/text.ets:109-120](../../a2ui/lib/extended/text.ets#L109-L120)), remove the `borderColor` → `textStroke` and `borderWidth` → `textStrokeWidth` mappings. `borderColor`/`borderWidth` remain component-level only (via `applyStylesFromJson` → `UseStyle({ stroke })`).

**Fixes:** SF badge centering (2.1).

**Risk:** Low. No sample files rely on text-stroke behavior for `borderColor`/`borderWidth`.

---

### Stage 3 (P1): A-2 — ExtendedList heightPolicy

**Steps:** In [extended/list.ets:62](../../a2ui/lib/extended/list.ets#L62), change `heightPolicy: SizePolicy.Wrapped` → `heightPolicy: SizePolicy.Stretched` (matching the standard List component). Or add support for `height` in ExtendedList styles.

**Fixes:** Scroll accessibility for 2.3 (delivery_tracking) and 5.2 (boarding) — provided items are moved inside the List in the `.dat` files.

**Risk:** Medium. May affect screens where a Wrapped List is expected. Needs testing on all sample files.

---

### Stage 4 (P1): F-3 — percent chain investigation

**Steps:** Add debug logging to `WeightedFlowLayout.measureNonStretch` for the constraint chain `root → middleRow → mainLightCard → mainLightTopRow`. Inspect actual constraints at each nesting level.

**Fixes:** Diagnoses 3.5 (mainLightTopRow clipped).

**Risk:** Low (logging only at this stage).

---

### Stage 5 (P3): A-3 — track color investigation

**Steps:** Create a minimal test `.dat` with a single Row, `backgroundColor: "#FF6A86E9"`. Compare rendered color against expected. Verify `parseHexColor` byte order and `Color` constructor.

**Fixes:** Diagnoses 3.3 switch track color discrepancy.

---

### Stage 6 (P1): F-4 — emoji font

**Steps:** Add an emoji font (e.g. Noto Color Emoji) to `FontCollection` via `FontLoader`. May require bundling a `.ttf` with the application or using a system font path.

**Fixes:** Emoji rendering (🇲🇽⚽☺✓) across all `.dat` files.

**Risk:** Medium. Depends on font availability on the target platform.

---

**In parallel with stages 1–3:** `.dat` file corrections (D-1..D-12, P2) can be done independently — they are pure data changes, no recompilation needed.

---

## TODO — Remaining Work

### Must fix (blocks visual correctness)

| Priority | ID | What | Where |
|---|---|---|---|
| **P0** | F-1 | Re-apply `backgroundColor` separation in `ComponentStyle` | `framework/lib/components/style.ets` |
| **P0** | F-1 | Draw `style.backgroundColor` in `TextDrawer.drawComponent` | `framework/lib/components/text.ets` |
| **P0** | F-2 | Fix `TextLayout.applyConstraints` to respect constraint maxSize for Stretched/percent Text with backgroundColor | `framework/lib/components/text.ets` |
| **P1** | A-1 | Remove `borderColor`/`borderWidth` → textStroke mapping from `applyTextStyles` | `arktsx/a2ui/lib/extended/text.ets` |
| **P1** | A-2 | Change ExtendedList default to `heightPolicy: Stretched` (match standard List) | `arktsx/a2ui/lib/extended/list.ets` |
| **P1** | F-3 | Debug percentage-height constraint chain for deep nesting | `framework/lib/layout/`, `arktsx/a2ui/lib/layout.ets` |
| **P1** | F-4 | Add `"Noto Color Emoji"` to `LinuxOSFontFamilies` (font already installed on machine) | `graphics/lib/platform.ets` |
| ~~P1~~ | ~~F-5~~ | ~~Constrain children against container's resolved width~~ — FIXED: `TextLayout.applyConstraints` now respects `widthPercent` | `framework/lib/components/text.ets` |
| **P1** | A-4 | Handle object `margin` in `ExtendedButton` (currently dropped → button at x=0) | `arktsx/a2ui/lib/extended/button.ets` |

### Should fix (sample data corrections)

| Priority | ID | What | Where |
|---|---|---|---|
| **P2** | D-1 | ringtoneCard height 74→80 (or reduce itemMargin) | `contact.dat` |
| **P2** | D-2 | phoneCard symmetric padding 16/16 + height 74→80 | `contact.dat` |
| **P2** | D-3 | Move shipButtonRow/destinationRow inside timelineList (or constrain List height) | `delivery_tracking.dat` |
| **P2** | D-4 | Equal width/height percentages for lightCircle (76%≠84%) | `smart_home.dat` |
| **P2** | D-5 | Larger height for Progress slider | `smart_home.dat` |
| **P2** | D-6 | Add explicit `itemMargin` on rows | `smart_home.dat` |
| **P2** | D-7 | headerRow: justifyContent "spaceBetween" | `world_cup.dat` |
| **P2** | D-8 | Table header widths sum 100% + textAlign center | `world_cup.dat` |
| ~~P2~~ | ~~D-9~~ | ~~Add alignItems "center"~~ — superseded: buttons are left-aligned by design; fix is A-4 | — |
| **P2** | D-10 | Make root scrollable (List or ScrollableColumn) | `boarding.dat` |
| **P2** | D-11 | Add `textOverflow: "ellipsis"` to ~19 Text components | `boarding.dat` |
| **P2** | D-12 | Add padding to securityBadge | `boarding.dat` |

### Nice to have

| Priority | ID | What | Where |
|---|---|---|---|
| **P3** | A-3 | Investigate switch track color discrepancy (`#6A86E9` appearing gray) | `a2ui/lib/extended/common.ets` |
| **P3** | — | Timeline dot colors: improve contrast (currently 1.56:1 on white) | `delivery_tracking.dat` |
