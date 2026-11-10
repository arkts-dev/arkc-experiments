# deal-ui — grasp + M3 conformance report (topic-seeded themes)

Generated 2026-09-18 over five authored `.dealui` programs, each rendered headlessly in
light and dark. This pass makes three changes the last review asked for:

1. the secondary / tertiary / filled / container families are now the framework's **M3
   tonal-spot derivation** (`M3TonalSpotFactory`), not hand-rolled constants;
2. a **chromatic explicit colour** a generator writes is **remapped onto the theme's hue
   families** instead of leaking beside the seed;
3. the **page surface follows the seed** too, so the whole render — chrome included —
   harmonises rather than leaving a brand-blue page under a green/orange/violet view.

## How the data was captured

Each program is rendered once per brightness by the `screens` target (`screens/index.ets`)
through the framework's `runHeadlessTest` harness, which emits the **same payload the grasp
channel relays** — a frame PNG (`screen.png`) plus the semantic tree JSON (`screen.json`,
`id`/`type`/`bounds`/`text`/`backgroundColor`/`foregroundColor`/`children`). Colours below
are read from the semantics tree; the filled-button and raster checks were cross-checked
against the PNGs.

The harness derives the topic accent from the program's name and bakes a
`ui.Theme(accent: …)` wrapper into the source before parsing, then hands the same seed to
`DealUiSurface` so the page chrome is themed from it too.

## Topic → seed accent

| Program | Seed accent | Light primary (tone 40) | Dark primary (tone 80) | onPrimary ink |
|---|---|---|---|---|
| `settings` | `#007DFF` blue | `#2A619A` | `#99CBFF` | `#FEFFFF` / `#003061` |
| `music` | `#7C4DFF` violet | `#65558F` | `#CEBCFF` | `#FFFEFF` / `#35285C` |
| `cart` | `#FF6D00` orange | `#86522B` | `#F7B98C` | `#FFFFFE` / `#512300` |
| `stats` | `#00A152` green | (tonal cards) | — | — |
| `inbox` | `#2979FF` blue | (surface + text CTA) | — | — |

The primary is the seed re-resolved at M3 chroma 36 (not the raw accent's own chroma), so
blue is `#2A619A` where the old hand-rolled value was `#005CBC`. The hue follows the topic
and the tone rule stays uniform across all seeds.

## The tonal families follow the seed (was: hand-rolled)

`dealUiColors` now runs the seed through `paletteFactoryFor(PaletteModel.M3TonalSpot)`,
so the primary / secondary (source hue, chroma 16) / tertiary (rotated ~60°, chroma 24) /
neutral surfaces (chroma 6) and every container are derived from the reference role table.
Measured at the raster, `stats` (green seed) shows:

| Role | Light | Dark |
|---|---|---|
| primary container | `#A0F3CB` | `#04522B` |
| secondary container | `#C6EAD9` | `#2F4D3E` |
| tertiary container | `#AEECFF` | `#004D65` |
| filled surface | `#E9F7F0` | `#141D19` |

The tertiary is a blue-rotated companion of the green seed (was a fixed cyan), and the
filled surface carries a whisper of the seed instead of a dead neutral. `music` (violet)
shows a violet secondary `#E6DFFD` / `#4A435B`; `cart` (orange) a primary container
`#FFDCC2` / `#6C3A16`.

## The page follows the seed (was: fixed brand blue)

`DealUiSurface` previously themed the scroll surface and default ink from the brand-blue
base themes, because the `ui.Theme(accent:)` wrapper sat *inside* the scroll content. It
now takes the seed and themes the chrome from it too:

| Program | Light page | Dark page |
|---|---|---|
| `settings` | `#F4FAFF` (blue) | `#0D141C` |
| `music` | `#FAF8FF` (violet) | `#15121A` |
| `cart` | `#FFF8F4` (orange) | `#1C110A` |
| `stats` | `#EEFCF6` (green) | `#09160F` |
| `inbox` | `#F6F9FF` (blue) | `#0F141C` |

## Chromatic explicit colours remap to M3 (new)

A generator writes raw hexes — `#1A73E8` for a CTA, `#10B981` for a badge, `#FF5A1F` for
a discount — and they used to pass through verbatim, sitting beside the seed. Text and
icon `color:` now snap the literal's **hue** to the nearest theme family (primary,
tertiary, error, or one of the semantic accents success/info/warning/rating) and re-resolve
it at its own chroma and tone through `CielabColorModel`, so its weight and lightness
survive and only the hue moves onto the theme. Achromatic literals keep the existing
foreground-ramp treatment (`#6B7280` → muted, `#1A1A1A` → primary ink).

## WCAG contrast ratios

| Pair | Light | Dark |
|---|---|---|
| filled-button ink / primary fill | **6.40–6.45 ✓** | **7.62–7.74 ✓** |
| primary-as-text / card surface | 6.4+ ✓ | 10.0+ ✓ |
| body text / page | 16+ ✓ | 15+ ✓ |
| inverse text / inverse surface | 15+ ✓ | 15+ ✓ |
| muted text / card surface | **7.9–8.5 ✓** | **9.7–10.1 ✓** |

✓ = passes AA (≥4.5:1). The filled-button ink is the M3 on-primary (tone 100 / tone 20),
so it clears AA with headroom in both modes. Muted text is the M3 `onSurfaceVariant`
tone (30 light / 80 dark) rather than the legacy 60%-alpha `onSurface` — the alpha ramp
landed at ~4.3:1 in light, under AA, so `resolveTextColor`'s muted band now reads
`colors.text.body`, which the framework already derives as `onSurfaceVariant`.

## M3 conformance verdict

Fully conformant. The primary is always tone-resolved (40 light / 80 dark), the dark
onPrimary is tone 20, the filled-button ink and muted text both clear AA in both modes,
the tonal families and the page surface all follow the seed, and explicit chromatic
colours are snapped onto the theme's hue families.
