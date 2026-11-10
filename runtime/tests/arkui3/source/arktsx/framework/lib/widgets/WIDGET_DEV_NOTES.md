# Widget Framework — Development Notes

> Living document. Topics that need further design, known issues, open questions,
> and design principles to keep in mind as the widget system evolves.

---

## 1. Theme System — wire widget builders to `ThemeDescription`

**Current state:** `ThemeDescription` already carries all the numeric parameters
we need — `spacing` (xs=2, sm=4, md=8, lg=10, xl=12, xxl=18), `padding`,
`shapes` (corner radii), `colors`, `typography`, `strokes`, `shadows`. These
are already consumed in some places — e.g. `widgetButtonStyle` in
[widgetTheme.ets](../framework/lib/widgets/widgetTheme.ets) uses
`description.shapes.large` for button corners, and `a2uiTheme.ets` resolves
spacing/strokes/shapes from the description.

However, other widget builders still reach for hardcoded constants from
[widgetConstants.ets](../framework/lib/widgets/widgetConstants.ets) instead:

| Builder | Hardcoded constant | Should use |
|---------|-------------------|------------|
| `widgetShellStyle` | `WIDGET_PADDING` | `description.padding` |
| `widgetShellStyle` | `WIDGET_CORNERS` | `description.shapes` |
| `widgetShellStyle` | `GAP_WIDGET` | `description.spacing.lg` or `.xl` |
| `widgetShellStyle` | `WIDGET_CELL_SIZE`, `WIDGET_CELL_GAP` | dedicated grid-size keys in `description` (TBD) |
| `Row1`/`Row2`/`Row3` | `DEFAULT_ROW_GAP` | `description.spacing.md` or `.sm` |
| `IconLabel` | default gap 6 | `description.spacing.sm` or `.md` |

**Goal:** Every widget builder — `WidgetShell`, `Row1`/`Row2`/`Row3`,
`FooterRow`, `IconLabel`, `IconTile`, etc. — resolves its numeric parameters
from the active `ThemeDescription` rather than from `widgetConstants`.
`widgetConstants` should eventually become the **default values** that
populate a fresh `ThemeDescription`, not values read directly at build time.

**What this unlocks:**
- A single `ThemeDescription` change (e.g. larger spacing for accessibility,
  different corner radius for a brand) propagates to all builders automatically.
- Theming a widget becomes a matter of constructing the right `ThemeDescription`,
  not editing individual builder calls. 

---

## 2. Quick Custom Themes — color palette → WidgetTheme

**Goal:** Give an LLM (or a human) a single entry point to define a custom color
scheme for a widget. Pass a palette of, say, 4–6 colors into a factory function
that returns a fully-formed `WidgetTheme`.

**Desired API sketch:**
```typescript
const theme = widgetThemeFromPalette({
    primary: Color.create(0x3677E6),
    secondary: Color.create(0xF7CE00),
    // ... possibly: surface, onPrimary, onSurface, variant
})
```

**What the factory should decide automatically:**
- **Background:** a `RadialGradient` built from `primary` + a darker/lighter
  variant of `primary`, OR a solid `backgroundColor` — the heuristic for
  gradient-vs-solid is TBD.
- **Button color:** a shade close to `primary` (e.g. `primaryVariant`) so
  buttons feel visually related to the widget background.
- **Text colors:** `onPrimary` (for text on the gradient/solid background),
  `onSurface` (for text on cards/containers inside the widget).
- **Icon colors:** either `secondary` or `onPrimary`, depending on context.

**Open questions:**
- What is the exact palette format? Options being explored:
  - Material 3 tonal palettes (Primary, Secondary, Tertiary, Neutral, NeutralVariant)
  - A simpler 4-color scheme (background, foreground, accent, muted)
  - The color system the "Chinese team" widgets use — need to reverse-engineer
    the naming conventions from their reference designs.
- Should the factory also generate a dark-mode variant automatically?

**Success criterion:** A developer types 4 color hex values and gets a
visually-coherent widget with proper gradient background, readable text,
matching button colors, and correctly-tinted icons — matching the visual
quality of the reference widgets from the Chinese team.

---

## 3. SVG Icon Audit

Several SVG icons in the current set look subpar at widget sizes. Need to:
- Review every icon at 12, 14, 18, and 24 dp rendering sizes.
- Identify which ones need redrawing (strokes too thin, details too dense,
  alignment off at small sizes).
- Possibly add a "simplified" variant for sizes ≤ 14 dp.

**Icons of concern (from quick visual check):**
- `LETTER_L_SVG` / `LETTER_R_SVG` — hard to read at 10 dp
- `RUNNING_PERSON_SVG` — too detailed for 14 dp
- `BROOM_SVG` — shape unclear at small sizes

---

## 4. Text Rendering Issues

This is the most critical runtime problem right now. Three sub-issues:

### 4a. Text clipping
Text that exceeds the available width gets clipped rather than elided.
Widgets have fixed outer dimensions; content text must fit within the
padding-constrained inner area.

**Possible causes:**
- `SizePolicy` mismatch — a `Text` node nested inside a `Row`/`Column` whose
  width policy is `Wrapped` rather than `Stretched`, causing the text to
  collapse to zero width or clip.
- Missing `maxLines` / `textOverflow` handling.

### 4b. Uncontrolled line wrapping
When text wraps to a second line, it breaks the visual balance of the widget.
The widget layout is designed for single-line labels; multi-line text pushes
elements out of alignment.

**Desired behavior:**
- Default: single line, ellipsis overflow (`textOverflow: Ellipsis`).
- Opt-in: multi-line for description text areas (e.g. "Charge below 20% —
  enable Power Saving to extend battery life").

### 4c. Text invisible (zero height/width)
Some text nodes render at zero size — the text exists in the layout tree but
is not visible on screen. Likely caused by a parent `Row`/`Column` with
`SizePolicy.Wrapped` in the cross-axis combined with no explicit size on the
`Text` node.

**Examples from current widgets:**
- Widget 1: "High temp warning: 38 C" (yellow text after thermometer icon)
  — expected to be visible, but sometimes disappears.
- Widget 4: "Charge below 20% — enable Power Saving to extend battery life"
  — description text below the progress bar is invisible.
- Widget 10: text in the Anti-Addiction widget may vanish depending on
  available width.

**Investigation steps:**
1. Add a debug mode that outlines the bounding boxes of every `Text` node.
2. Audit every `Text` call in the v2 widgets — verify `SizePolicy` on the
   ancestor chain.
3. Ensure every `Text` has `widthPolicy: SizePolicy.Stretched` (or at least
   an explicit `width`) when inside a flex container.

---

## 5. Primitive & Pattern Surface — Too Many vs Too Few

### 5a. Candidates for new primitives
As more widgets are built, new recurring patterns will emerge. Keep an eye on:
- Vertical icon + two-line text (icon tile with title + subtitle).
- Progress bar with icon (e.g. battery icon + progress).
- Media transport controls (play/pause/skip row).
- Weather icon + temperature + city name (3-line stacked info block).

### 5b. Risk of over-abstraction
Some current primitives may be too complex or have awkward APIs that an LLM
will struggle to use correctly:

- **`LabeledRow`** — the `LabeledRowItem` interface packs icon, label,
  subtitle, and trailing into one object. An LLM may not discover the
  `subtitle`/`trailing` fields without explicit documentation.
- **`HeaderPlusGauge`** — takes a content lambda `() => void` which is
  ArkTS-specific; may be hard for code-generating LLMs to get right.
- **`WidgetShell` style interface** — currently takes ad-hoc style objects.
  A more "koala-like" (idiomatic) style API should be designed. The koala
  convention is: required positional params for identity/required data,
  an optional trailing `style?` object for overrides.

**Action:** Review every exported primitive API against the "would an LLM
generate this correctly on the first try?" test. Simplify where possible.

---

## 6. No Dark Mode Support

The widget system has no concept of light/dark appearance. All widgets
currently hardcode colors — white text on colored gradients, gray text on
light backgrounds, etc.

**What's needed:**
- A `WidgetTheme` must carry separate `light` and `dark` color sets
  (or a single `ColorScheme` that `ThemeDescription` already provides).
- Widget builders should resolve colors from the theme rather than
  from hardcoded `Color.create(...)` calls.
- The demo app should have a toggle to preview both modes.

---

## 7. iOS Widget Layout Principles

These are rules derived from Apple's iOS widget design guidelines. They're
a useful benchmark even if our widgets target a different platform.

### 7a. Layout scalability
Widget content is dynamic — username length, digit count in a balance,
city name length all vary. Layouts must gracefully handle:
- **Long text:** truncate with ellipsis (`...`), do not let elements overlap.
- **Short text:** do not leave awkward empty space; use `contentGapStretched`
  sparingly.

### 7b. Safe area & margins
- **Outer padding:** 16 pt from widget edge to content (12 pt acceptable for
  small widgets where space is tight).
- This is currently set in `widgetConstants` — needs to become a theme parameter.

### 7c. Proportional micro-spacing
- **Internal gaps** (between info blocks, icons, text): strictly smaller than
  outer padding. Common values: 4, 8, 12 pt.
- This is already partially enforced by `Row1`/`Row2`/`Row3` (default gap 6)
  and `IconLabel` (default gap 6). Should be theme-configurable.

### 7d. Corner radius
- Do NOT hardcode corner radii with fixed `RoundedCorners.dp(N)` values.
- Use a theme-level corner radius that adapts to the widget's container.
- iOS uses `ContainerRelativeShape()` for automatic adaptation.
- Our equivalent: a `cornerRadius` field in `WidgetTheme` that all builders
  reference instead of inlining `RoundedCorners.dp(12)` etc.

### 7e. No in-widget interactivity
- Widgets are for glanceable information, not complex interaction.
- A tap anywhere on the widget should deep-link to the corresponding app screen.
- Individual buttons inside a widget are acceptable IF they map to distinct
  deep-link targets (e.g. "Call Mom" vs "View Weather").
- Avoid: scrollable lists, text inputs, multi-step flows inside a widget.

### 7f. Minimum font size
- Smallest legible text: **10–11 pt** (Caption / Footnote equivalent).
- Anything below 10 pt becomes unreadable on high-DPI displays.
- Current demo uses `fontSize: 8` and `fontSize: 9` in several widgets
  (weekday chips, reminder items) — these should be bumped to at least 10 pt.

---

## 8. Per-Widget Quick Notes

| # | Widget | Issues / Ideas |
|---|--------|---------------|
| 1 | Care for Loved Ones | Yellow "High temp warning: 38 C" text sometimes invisible — text rendering bug (#4c). |
| 2 | Clean Worry-Free | Fully green background feels monotonous. Try split layout: top half green gradient, bottom half white/light card. |
| 3 | Rainy Day Ride | Looks acceptable. TimelineEvent replaced the meeting block nicely. |
| 4 | Low Power Mode | (a) Description text below progress bar is invisible (#4c). (b) Progress bar should be styled as a **battery icon** — a custom progress shape, not a plain horizontal bar. |
| 5 | Headphone Control | Background should be a **photo of headphones**, with translucent/blurred buttons overlaid. Current solid gray background is a placeholder. |
| 6 | Sleep Monitoring | OK. |
| 7 | Event Countdown | OK. |
| 8 | Focus Mode | OK. |
| 9 | Current Schedule | Widget looks dull — fully light-gray. Try: white header card + light-gray body split (same idea as widget 2). |
| 10 | Anti-Addiction | Text rendering issues (#4c). Text may vanish depending on width. |

---

## 9. Summary — Priority Order

1. **Fix text rendering** (#4) — invisible/clipped/wrapping text blocks several widgets.
2. **Theme system** (#1, #2) — unblocks proper color management and dark mode.
3. **Widget visual fixes** (#8) — battery progress bar (widget 4), headphone photo bg (widget 5), white+color split layouts (widgets 2, 9).
4. **Icon audit** (#3) — quality pass over all SVGs.
5. **Primitive API review** (#5) — LLM-ergonomics pass.
6. **Dark mode** (#6) — dependent on theme system.
7. **iOS design rules conformance** (#7) — ongoing, apply incrementally.
