# A2UI Gallery — Reference Test Case Corpus

This directory contains **45 JSON case files** forming a comprehensive test gallery
for the A2UI renderer (`@arktsx/a2ui`). Every file is a valid A2UI stream conforming
to the `v0.9` wire protocol.

## Coverage

The gallery exercises **every** A2UI aspect currently implemented:

### Standard Catalog Components (00–22)
| Prefix | Focus | Files |
|--------|-------|-------|
| 00–03 | **Text, Button, Image, Icon** — variants, actions, data binding | 4 |
| 04–07 | **Layout** — Row/Column justify/align, Weight distribution, List with template, Divider | 4 |
| 08–12 | **Interactive** — TextField, CheckBox, ChoicePicker, Slider, DateTimeInput | 5 |
| 13–17 | **Specialized** — Calendar, Stocks chart, Weather, ImageMap, Map | 5 |
| 18–22 | **Compound** — Tabs, Card, Modal, AudioPlayer, Video | 5 |

### Data Model & Actions (23–26)
| | | |
|--|--|--|
| **Data binding** | String/number/boolean/array values via `{"path":"..."}` | 1 |
| **Expressions** | `{{ }}` syntax (arithmetic, ternary, data path access) | 1 |
| **Server actions** | Event dispatch with context data | 1 |
| **Local functions** | `formatString`, `not`, `and`, `or`, `increment`, `required`, `length`, `openUrl` | 1 |

### Extended Catalog — HarmonyOS Extension Protocol (27–34)
| Prefix | Focus | Files |
|--------|-------|-------|
| 27–28 | **Extended Text & Button** — content/label, styles (fontSize, backgroundColor, borderRadius) | 2 |
| 29 | **Extended TextInput, Toggle, Progress** | 1 |
| 30 | **Extended Radio, Checkbox, Select** | 1 |
| 31 | **Extended If** — condition, childrenIf, childrenElse | 1 |
| 32 | **Extended Image, Stack, Grid** | 1 |
| 33 | **Extended Tabs, TabContent, NavContainer, Web** | 1 |
| 34 | **Extended Row, Column, List** with styles | 1 |

### Lifecycle & Theming (35–39)
| | | |
|--|--|--|
| **Surface lifecycle** | create → update → delete, multi-surface | 1 |
| **Theme overlay** | `theme` in createSurface, `updateSurfaceTheme` command | 1 |
| **ThemeContainer** | Scoped light/dark/custom theme wrapping | 1 |
| **Accessibility** | `accessibility.label`/`description` on interactive components | 1 |
| **Color mode** | Light/dark mode surfaces | 1 |

### Comprehensive Showcase Apps (40–44)
| | | |
|--|--|--|
| **Food Delivery** | Tabs + Cards + Images + Icons + Buttons + ChoicePicker + Row/Column layout | 1 |
| **Dashboard** | Stocks chart + Weather + Map + Sliders + Checkboxes + DateTimeInput | 1 |
| **Extended Showcase** | All extended components in one app with styles and actions | 1 |
| **Chat App** | Real-time messaging pattern with data model and List template | 1 |
| **Data Manager** | Advanced nested data model, arrays, delete operations | 1 |

## Usage

Point the a2ui-browser at this directory:

```bash
A2UI_CASES_DIR="$PWD/arktsx/a2ui-browser/cases" npm run sweep -C arktsx/a2ui-browser
```

Or for the GUI browser:

```bash
A2UI_CASES_DIR="$PWD/arktsx/a2ui-browser/cases" npm run run -C arktsx/a2ui-browser
```

## File Format

Each file uses the template format:

```
===CASE_DESCRIPTION_START===
Human-readable description of what this case tests
===CASE_DESCRIPTION_END===
===CASE_JSON_START===
[{"version":"v0.9","createSurface":...}, {...}, ...]
===CASE_JSON_END===
```

The JSON payload is a plain array of A2UI command objects. The `caseLoader.ets`
parses both this template format and raw JSON arrays.
