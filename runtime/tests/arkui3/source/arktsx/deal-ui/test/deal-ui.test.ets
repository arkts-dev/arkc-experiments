/*
 * Copyright (c) 2026 Huawei Device Co., Ltd.
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 * http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

import { Assert, suite, test } from "@koalaui/harness"
import { readFileSync } from "arktsx.io"
import { Color, SvgIcons, colorToHsl, colorToTone } from "arktsx.ui"
import { parseDealUi, evaluateProgram, RenderNode, Value, PropKind, buildBuiltinRegistry,
    resolveIconPath, unknownIconText, initialStateFrom, applyViewAction,
    parseFindings, themeFromAccent, DealUiThemeColors, DealUiDarkColors,
    snapToThemeHue, topicAccentOf, wrapRootWithTheme, goodSeedOf, parseSeedColor } from "../lib/index"

const EXAMPLES_ROOT = "examples"

const EXAMPLES: string[] = [
    "tasks/tasks.dealui",
    "checkout/checkout.dealui",
    "museum/gallery.dealui",
    "search-mail/search-mail.dealui",
    "kanban/kanban.dealui",
    "dashboard/dashboard.dealui",
    "m3/settings.dealui",
    "m3/music.dealui",
    "m3/cart.dealui",
    "m3/stats.dealui",
    "m3/inbox.dealui",
]

export function main(): void {
    suite("DealUi interpreter against real examples") {
        test("parses every example") {
            for (let i = 0; i < EXAMPLES.length; i++) {
                const source = readFileSync(EXAMPLES_ROOT + "/" + EXAMPLES[i])
                const program = parseDealUi(source)
                Assert.isTrue(program.views.length > 0)
            }
        }

        test("evaluates the gallery example into a render tree") {
            const source = readFileSync(EXAMPLES_ROOT + "/museum/gallery.dealui")
            const program = parseDealUi(source)

            const item = Value.ofObject()
            item.set("id", Value.ofInt(1))
            item.set("title", Value.ofString("Winter"))
            const items = Value.ofArray()
            items.push(item)

            const state = Value.ofObject()
            state.set("title", Value.ofString("Gallery"))
            state.set("count", Value.ofInt(2))
            state.set("expanded", Value.ofBool(true))
            state.set("items", items)

            const nodes = evaluateProgram(program, "Gallery", state, (name: string, fields: Value): void => {})
            const components: string[] = []
            collectComponents(nodes, components)
            Assert.isTrue(components.indexOf("Card") >= 0)
            Assert.isTrue(components.indexOf("Column") >= 0)
            Assert.isTrue(components.indexOf("Text") >= 0)
            Assert.isTrue(components.indexOf("IntText") >= 0)
            Assert.isTrue(components.indexOf("Button") >= 0)
            Assert.isTrue(components.indexOf("Input") >= 0)
        }

        test("every example uses only registered components") {
            const registry = buildBuiltinRegistry()
            for (let i = 0; i < EXAMPLES.length; i++) {
                const source = readFileSync(EXAMPLES_ROOT + "/" + EXAMPLES[i])
                const program = parseDealUi(source)
                const rootView = program.views[program.views.length - 1].name
                const nodes = evaluateProgram(program, rootView, Value.ofObject(), (name: string, fields: Value): void => {})
                const components: string[] = []
                collectComponents(nodes, components)
                for (let j = 0; j < components.length; j++) {
                    Assert.isTrue(registry.get(components[j]) !== undefined)
                }
            }
        }

        test("spacing tokens evaluate to token references, not values") {
            const source = readFileSync(EXAMPLES_ROOT + "/museum/gallery.dealui")
            const program = parseDealUi(source)
            const nodes = evaluateProgram(program, "Gallery", Value.ofObject(), noopDispatch)
            Assert.equal(findSpacingToken(nodes), "spaceMd")
        }

        test("logic blocks seed state and run on dispatch") {
            const logic = parseDealUi(LOGIC_VIEW).logic
            const state = initialStateFrom(logic)
            Assert.equal(state.get("total")?.longValue, 0)
            Assert.equal(state.get("orders")?.elements.length, 0)

            // AddItem appends the payload and adds its price.
            const added = applyViewAction(logic, state, "AddItem", orderPayload(1, "Latte", 450))
            Assert.equal(added.get("orders")?.elements.length, 1)
            Assert.equal(added.get("total")?.longValue, 450)
            // The state it read is untouched: an action returns a new state.
            Assert.equal(state.get("total")?.longValue, 0)

            const twice = applyViewAction(logic, added, "AddItem", orderPayload(2, "Espresso", 300))
            Assert.equal(twice.get("total")?.longValue, 750)

            // RemoveItem drops the element whose id is the payload's.
            const first = twice.get("orders")!.elements[0]
            const removed = applyViewAction(logic, twice, "RemoveItem", first)
            Assert.equal(removed.get("orders")?.elements.length, 1)
            // Removing does not touch the running total: only the statement in
            // the block can, and there is none.
            Assert.equal(removed.get("total")?.longValue, 750)

            // An action the file does not implement leaves the state alone.
            Assert.equal(applyViewAction(logic, twice, "NotImplemented", undefined).get("total")?.longValue, 750)
        }

        test("a view with logic renders its initial state and re-renders after an action") {
            const program = parseDealUi(LOGIC_VIEW)
            const logic = program.logic
            const state = initialStateFrom(logic)
            const before = evaluateProgram(program, "Orders", state, noopDispatch)
            Assert.equal(hasText(before, "EMPTY"), true)

            const after = applyViewAction(logic, state, "AddItem", orderPayload(1, "Latte", 450))
            const rendered = evaluateProgram(program, "Orders", after, noopDispatch)
            Assert.equal(hasText(rendered, "EMPTY"), false)
            Assert.equal(hasText(rendered, "Latte"), true)
        }

        test("the parser reads state and update blocks as the file's logic") {
            const program = parseDealUi(LOGIC_VIEW)
            Assert.equal(program.logic.initial.length, 2)
            Assert.equal(program.logic.initial[0].path, "total")
            Assert.equal(program.logic.initial[1].path, "orders")
            Assert.equal(program.logic.actions.size, 2)
            Assert.equal(program.logic.statementsFor("AddItem")?.length, 2)
            Assert.isTrue(program.logic.statementsFor("Missing") === undefined)
        }

        // A statement the parser cannot read is a fault in the file, not a line to
        // skip: the file does not load, and the message says which block.
        test("a statement that does not parse fails the file") {
            let message = ""
            try {
                parseDealUi("state {\n  total =\n}\n")
            } catch (e) {
                message = e.message
            }
            Assert.isTrue(message.indexOf("state") >= 0)

            let missing = ""
            try {
                parseDealUi("update Add {\n  total 1\n}\n")
            } catch (e) {
                missing = e.message
            }
            Assert.isTrue(missing.indexOf("update Add") >= 0)
        }

        test("state is declared once and an action carries one block") {
            let twiceState = false
            try {
                parseDealUi("state {\n  total = 1\n}\nstate {\n  spent = 2\n}\n")
            } catch (e) {
                twiceState = true
            }
            Assert.isTrue(twiceState)

            let twiceAction = false
            try {
                parseDealUi("update Add {\n  total = 1\n}\nupdate Add {\n  total = 2\n}\n")
            } catch (e) {
                twiceAction = true
            }
            Assert.isTrue(twiceAction)
        }

        test("a trailing comment ends a statement, an object literal does not") {
            const program = parseDealUi(`
state {
  total = 0 // where the running total starts
  entry = { id: 1, price: 250 }
}

update app.AddItem {
  total = total + payload.price
}
`)
            Assert.equal(program.logic.initial.length, 2)
            // The block is keyed by the action's simple name, which is what a
            // dispatch carries.
            Assert.isTrue(program.logic.actions.has("AddItem"))
            Assert.equal(program.logic.actions.size, 1)
        }

        // The reviewer's reply is model output: fenced, prefaced, and with free
        // text in the messages. The array is located and then parsed as JSON.
        test("findings are read out of the reply, however the model wraps it") {
            const clean = parseFindings("[{\"severity\": \"error\", \"message\": \"Delete has no undo\"}]")
            Assert.equal(clean.length, 1)
            Assert.equal(clean[0].severity, "error")
            Assert.equal(clean[0].message, "Delete has no undo")

            const wrapped = parseFindings("Sure, here it is:\n```json\n[{\"severity\": \"warning\", \"message\": \"x\"}]\n```\nDone.")
            Assert.equal(wrapped.length, 1)
            Assert.equal(wrapped[0].severity, "warning")

            // A message is free text: a comma, a brace and a quoted word inside it
            // are not the end of the entry.
            const awkward = parseFindings(
                "[{\"severity\": \"error\", \"message\": \"Says \\\"Total\\\", then {id: 1}, and stops\"}]")
            Assert.equal(awkward.length, 1)
            Assert.equal(awkward[0].message, "Says \"Total\", then {id: 1}, and stops")

            // An entry without both fields is dropped rather than reported as a
            // fault with nothing in it; a reply with no array is no findings.
            Assert.equal(parseFindings("[{\"severity\": \"error\"}]").length, 0)
            Assert.equal(parseFindings("I could not review this.").length, 0)
            Assert.equal(parseFindings("[]").length, 0)
        }

        // A view that reaches itself used to recurse until the stack was gone,
        // which aborts the render pass and cannot be caught. The evaluator stops
        // at a depth limit and renders what happened in the view's place.
        test("a view that reaches itself renders a placeholder, not a crash") {
            const program = parseDealUi(RECURSIVE_VIEW)
            const nodes = evaluateProgram(program, "Root", Value.ofObject(), noopDispatch)
            Assert.isTrue(hasText(nodes, "more"))
            Assert.isTrue(hasText(nodes, "(view recursion: Loop)"))
        }

        // `ui.Root` is the component even in a file with a view called Root.
        // Resolving a call by its simple name alone made the component call the
        // view, so the screen was the view's body over and over instead of the
        // component the file asked for.
        test("a ui.-qualified call is the component, not a view of that name") {
            const program = parseDealUi(SHADOW_VIEW)
            const nodes = evaluateProgram(program, "Root", Value.ofObject(), noopDispatch)
            Assert.isTrue(hasText(nodes, "SHADOWED"))
            Assert.equal(hasText(nodes, "(view recursion: Root)"), false)
        }

        test("list.length() counts elements and drives When") {
            const program = parseDealUi(SIZE_VIEW)
            const emptyState = Value.ofObject()
            emptyState.set("items", Value.ofArray())
            const emptyTree = evaluateProgram(program, "List", emptyState, noopDispatch)
            Assert.equal(hasText(emptyTree, "EMPTY"), true)
            Assert.equal(hasText(emptyTree, "SOME"), false)

            const first = Value.ofObject()
            first.set("id", Value.ofInt(1))
            first.set("title", Value.ofString("first"))
            const second = Value.ofObject()
            second.set("id", Value.ofInt(2))
            second.set("title", Value.ofString("second"))
            const items = Value.ofArray()
            items.push(first)
            items.push(second)
            const filledState = Value.ofObject()
            filledState.set("items", items)
            const filledTree = evaluateProgram(program, "List", filledState, noopDispatch)
            Assert.equal(hasText(filledTree, "SOME"), true)
            Assert.equal(hasText(filledTree, "first"), true)
            Assert.equal(hasText(filledTree, "second"), true)
        }

        test("Icon is a registered component") {
            Assert.isTrue(buildBuiltinRegistry().get("Icon") !== undefined)
        }

        test("Theme is a registered component") {
            Assert.isTrue(buildBuiltinRegistry().get("Theme") !== undefined)
        }

        // `ui.Theme(accent: …)` is a plain component call, so the parser already
        // produced a Theme node; the improvement flow just writes it, and the
        // renderer above resolves it. This pins the parse and the accent prop.
        test("a ui.Theme wrapper parses as a Theme node carrying an accent") {
            const program = parseDealUi(THEME_VIEW)
            const nodes = evaluateProgram(program, "Home", Value.ofObject(), noopDispatch)
            const components: string[] = []
            collectComponents(nodes, components)
            Assert.isTrue(components.indexOf("Theme") >= 0)
            Assert.equal(stringPropOf(nodes, "Theme", "accent"), "#FF0000")
        }

        test("themeFromAccent overrides the accent slots and keeps the brightness") {
            const accent = Color.parse("#FF0000")
            const theme = themeFromAccent(accent, false)
            // The light primary is the accent re-resolved at tone 40, not the raw
            // accent — M3's rule, so white-on-primary clears AA.
            Assert.isTrue(theme.colors.base.primary.value !== accent.value)
            Assert.equal(theme.colors.state.hover.value, theme.colors.base.primary.withAlpha(0xE6).value)
            Assert.equal(theme.colors.state.press.value, theme.colors.base.primary.withAlpha(0xCC).value)
            Assert.equal(theme.isDark, false)
            Assert.equal(themeFromAccent(accent, true).isDark, true)
        }

        test("the primary is tone 40 in light, tone 80 in dark — never the raw accent") {
            const accent = Color.parse("#007DFF")
            const dark = themeFromAccent(accent, true)
            const light = themeFromAccent(accent, false)
            // Light resolves the accent at tone 40 (darker, so white ink clears AA);
            // dark raises it to tone 80 (lighter).
            Assert.isTrue(light.colors.base.primary.value !== accent.value)
            Assert.isTrue(light.colors.base.primary.blue < accent.blue)
            Assert.isTrue(dark.colors.base.primary.red > accent.red)
            Assert.isTrue(dark.colors.base.primary.green > accent.green)
            // The ink is white on the light primary (tone 100 — the resolver lands
            // a hair off pure white), near-black in dark.
            Assert.isTrue(light.colors.foreground.button.red >= 0xFE)
            Assert.isTrue(light.colors.foreground.button.green >= 0xFE)
            Assert.isTrue(light.colors.foreground.button.blue >= 0xFE)
            Assert.isTrue(dark.colors.foreground.button.red < 0x40)
            Assert.isTrue(dark.colors.foreground.button.blue < 0x80)
        }

        test("a chromatic literal snaps its hue to the nearest theme family, keeping its tone") {
            // The remap runs only in improvement mode, where the theme is M3-derived
            // (the plain default palette has no tertiary family to snap toward).
            const colors = themeFromAccent(Color.parse("#007DFF"), false).colors
            // A raw emerald a generator wrote becomes the theme's success green,
            // not a foreign hex that sits beside the seed.
            const green = snapToThemeHue(Color.parse("#10B981"), colors)
            Assert.isTrue(Math.abs(colorToHsl(green).hue - colorToHsl(colors.special.success).hue) < 10.0)
            // A warm orange becomes the theme's warning amber.
            const orange = snapToThemeHue(Color.parse("#FF5A1F"), colors)
            Assert.isTrue(Math.abs(colorToHsl(orange).hue - colorToHsl(colors.special.warning).hue) < 10.0)
            // A blue CTA on the blue seed reads as the primary, not a foreign blue.
            const blue = snapToThemeHue(Color.parse("#1A73E8"), colors)
            Assert.isTrue(Math.abs(colorToHsl(blue).hue - colorToHsl(colors.base.primary).hue) < 10.0)
            // The literal's lightness survives: a pale blue stays pale after the snap.
            Assert.isTrue(colorToTone(snapToThemeHue(Color.parse("#D4F1FF"), colors)) > 80.0)
        }

        test("a program's topic names its seed accent") {
            Assert.equal(topicAccentOf("a music player now playing screen"), "#7C4DFF")
            Assert.equal(topicAccentOf("shopping cart with checkout"), "#FF6D00")
            Assert.equal(topicAccentOf("activity stats and steps"), "#00A152")
            Assert.equal(topicAccentOf("settings and profile"), "#007DFF")
            // The match is case-insensitive.
            Assert.equal(topicAccentOf("MUSIC"), "#7C4DFF")
            // A topic no domain names falls back to the brand blue.
            Assert.equal(topicAccentOf("a curious gizmo"), "#007DFF")
        }

        test("a model-named accent is accepted only when chromatic enough to seed") {
            // A clean #RRGGBB passes through, normalised and case-folded.
            Assert.equal(goodSeedOf("#FF6D00"), "#FF6D00")
            Assert.equal(goodSeedOf("ff6d00"), "#FF6D00")
            // Prose around it is tolerated: the first six hex digits are the colour.
            Assert.equal(goodSeedOf("The accent is #7C4DFF."), "#7C4DFF")
            // A run that parses but is near-neutral is rejected — it would seed a
            // washed-out palette.
            Assert.equal(goodSeedOf("#808080"), "")
            Assert.equal(goodSeedOf("#FFFFFF"), "")
            Assert.equal(goodSeedOf("#000000"), "")
            // No six-digit hex, or one too short, is rejected.
            Assert.equal(goodSeedOf("blue"), "")
            Assert.equal(goodSeedOf("#FF6D0"), "")
            Assert.equal(parseSeedColor("not a colour"), "")
        }

        test("wrapRootWithTheme splices the accent around the root and re-seeds an existing one") {
            const source = `
// @ui-root
export view Home(state: app.HomeState): View {
  ui.Column() {
    ui.Text(value: "Hello")
  }
}
`
            const wrapped = wrapRootWithTheme(source, "#7C4DFF")
            const nodes = evaluateProgram(parseDealUi(wrapped), "Home", Value.ofObject(), noopDispatch)
            Assert.equal(stringPropOf(nodes, "Theme", "accent"), "#7C4DFF")

            // A file that already carries a ui.Theme is re-seeded, not wrapped twice.
            const reseeded = wrapRootWithTheme(wrapped, "#FF6D00")
            const again = evaluateProgram(parseDealUi(reseeded), "Home", Value.ofObject(), noopDispatch)
            Assert.equal(stringPropOf(again, "Theme", "accent"), "#FF6D00")
        }

        test("a Card kind prop parses through to the renderer") {
            const program = parseDealUi(CARD_KIND_VIEW)
            const nodes = evaluateProgram(program, "Home", Value.ofObject(), noopDispatch)
            Assert.equal(stringPropOf(nodes, "Card", "kind"), "inverse")
        }

        test("the tonal families are derived from the accent, not the defaults") {
            // The tonal families exist only on the improvement-mode theme; the plain
            // default palette leaves them at the framework defaults.
            const light = themeFromAccent(Color.parse("#007DFF"), false)
            const dark = themeFromAccent(Color.parse("#007DFF"), true)
            // inverse.surface flips with brightness: dark on the light theme, light on dark.
            Assert.isTrue(light.colors.inverse.surface.red < dark.colors.inverse.surface.red)
            Assert.isTrue(dark.colors.inverse.surface.red >= 0x80)
            // A container is the accent's own hue, pale: for blue, green leads red
            // (the lavender default is red-led, which is how a missing derivation shows).
            const container = light.colors.container.primary
            Assert.isTrue(container.green > container.red)
        }

        test("the default theme is the hand-written blue, not an M3 derivation") {
            // Default mode renders the literal #007DFF palette — the primary is
            // exactly the seed (not re-resolved to a Material tone), and the
            // surfaces are the hand-written ones. This is how the plain mode stays
            // fixed while improvement re-derives from the topic accent.
            Assert.equal(DealUiThemeColors.base.primary.value, Color.parse("#007DFF").value)
            Assert.equal(DealUiThemeColors.background.surface.value, Color.parse("#FFFFFF").value)
            Assert.equal(DealUiDarkColors.background.surface.value, Color.parse("#1A1C1E").value)
        }

        test("an icon spec is a name first, a path second") {
            Assert.equal(resolveIconPath("Sun"), SvgIcons.Sun.valueOf())
            Assert.equal(resolveIconPath("sun"), SvgIcons.Sun.valueOf())
            Assert.equal(resolveIconPath("arrow-down"), SvgIcons.ArrowDown.valueOf())
            Assert.equal(resolveIconPath("  Settings  "), SvgIcons.Settings.valueOf())
            Assert.equal(resolveIconPath("M0 0h24v24"), "M0 0h24v24")
            Assert.equal(resolveIconPath("m0 0h24"), "m0 0h24")
            Assert.isTrue(resolveIconPath("Sunshine") === undefined)
            Assert.isTrue(resolveIconPath("") === undefined)
            Assert.equal(unknownIconText("Sparkle"), "(unknown icon: Sparkle)")
        }

        // The placeholder text itself is drawn by the renderer, which these tests do
        // not instantiate; what this layer owns is that an unresolvable spec still
        // reaches the renderer as an Icon node, with its spec intact.
        test("an unresolvable icon spec is kept as an Icon node for the renderer") {
            const program = parseDealUi(ICON_VIEW)
            const nodes = evaluateProgram(program, "Icons", Value.ofObject(), noopDispatch)
            const components: string[] = []
            collectComponents(nodes, components)
            let icons = 0
            for (let i = 0; i < components.length; i++) {
                if (components[i] === "Icon") {
                    icons++
                }
            }
            Assert.equal(icons, 2)
            Assert.equal(stringPropOf(nodes, "Icon", "name"), "Star")
            Assert.isTrue(resolveIconPath("Sparkle") === undefined)
        }

        test("a button keeps its icon spec alongside its label") {
            const program = parseDealUi(ICON_VIEW)
            const nodes = evaluateProgram(program, "Icons", Value.ofObject(), noopDispatch)
            Assert.equal(stringPropOf(nodes, "Button", "icon"), "Add")
            Assert.equal(stringPropOf(nodes, "Button", "text"), "Add item")
        }
    }
}

/** The wrapper the improvement flow emits: one accent, wrapped around the body. */
const THEME_VIEW = `
// @ui-root
export view Home(state: app.HomeState): View {
  ui.Theme(accent: "#FF0000") {
    ui.Text(value: "Hello")
  }
}
`

/** A Card naming a surface kind, which the renderer maps to its tonal role. */
const CARD_KIND_VIEW = `
// @ui-root
export view Home(state: app.HomeState): View {
  ui.Card(kind: "inverse") {
    ui.Text(value: "Hello")
  }
}
`

/** One known icon, one unknown, and a button carrying an icon next to its label. */
const ICON_VIEW = `
// @ui-root
export view Icons(state: app.IconState): View {
  ui.Column(spacing: ui.spaceMd) {
    ui.Icon(name: "Star", size: 20)
    ui.Icon(name: "Sparkle")
    ui.Button(text: "Add item", icon: "Add", onClick: action app.Add {})
  }
}
`

/** A view whose condition rests on the one call the language has: path.length(). */
const SIZE_VIEW = `
view Row(title: string): View {
  ui.Text(value: title)
}

// @ui-root
export view List(state: app.ListState): View {
  ui.Column(spacing: ui.spaceMd) {
    When(state.items.length() === 0) {
      ui.Text(value: "EMPTY")
    } Else {
      ui.Text(value: "SOME")
    }
    ForEach(state.items, item: app.Item, key: item.id) {
      Row(title: item.title)
    }
  }
}
`


/**
 * A view file carrying its own logic in the language's own `state` and `update`
 * blocks: the state the screen starts from, and one block per action a button
 * dispatches.
 */
const LOGIC_VIEW = `
view OrderRow(order: string): View {
  ui.Text(value: order)
}

// @ui-root
export view Orders(state: app.OrderState): View {
  ui.Column(spacing: ui.spaceMd) {
    ui.IntText(value: state.total)
    When(state.orders.length() === 0) {
      ui.Text(value: "EMPTY")
    }
    ForEach(state.orders, item: app.Order, key: item.id) {
      OrderRow(order: item.name)
    }
    ui.Button(text: "Add", accessibilityLabel: "Add a drink", actionPayload: 1,
        onClick: action app.AddItem { id: 1, name: "Latte", price: 450 })
  }
}

state {
  total = 0
  orders = []
}

update AddItem {
  total = total + payload.price
  orders = append(orders, payload)
}

update RemoveItem {
  orders = remove(orders, payload)
}
`


/** A view that calls itself: wrong, but a shape a model reaches for. */
const RECURSIVE_VIEW = `
view Loop(count: int): View {
  ui.Text(value: "more")
  Loop(count: count)
}

// @ui-root
export view Root(state: app.LoopState): View {
  ui.Column() {
    Loop(count: 1)
  }
}
`

/** A view named after a component, which the pack prefix must keep distinct. */
const SHADOW_VIEW = `
// @ui-root
export view Root(state: app.RootState): View {
  ui.Root(spacing: ui.spaceSm) {
    ui.Text(value: "SHADOWED")
  }
}
`

/** A payload shaped like the view's action literal. Items are keyed by id. */
function orderPayload(id: long, name: string, price: long): Value {
    const payload = Value.ofObject()
    payload.set("id", Value.ofInt(id))
    payload.set("name", Value.ofString(name))
    payload.set("price", Value.ofInt(price))
    return payload
}

function noopDispatch(name: string, fields: Value): void {}

/** Whether any rendered Text node carries this string. */
function hasText(nodes: RenderNode[], value: string): boolean {
    for (let i = 0; i < nodes.length; i++) {
        const node = nodes[i]
        if (node.component === "Text") {
            for (let j = 0; j < node.props.length; j++) {
                if (node.props[j].name === "value" && node.props[j].stringValue === value) {
                    return true
                }
            }
        }
        if (hasText(node.children, value)) {
            return true
        }
    }
    return false
}

/** The string value of a prop on the first node carrying this component name. */
function stringPropOf(nodes: RenderNode[], component: string, name: string): string {
    for (let i = 0; i < nodes.length; i++) {
        const node = nodes[i]
        if (node.component === component) {
            for (let j = 0; j < node.props.length; j++) {
                if (node.props[j].name === name) {
                    return node.props[j].stringValue
                }
            }
        }
        const nested = stringPropOf(node.children, component, name)
        if (nested.length > 0) {
            return nested
        }
    }
    return ""
}

function collectComponents(nodes: RenderNode[], out: string[]): void {
    for (let i = 0; i < nodes.length; i++) {
        const node = nodes[i]
        if (node.component.length > 0) {
            out.push(node.component)
        }
        collectComponents(node.children, out)
    }
}

function findSpacingToken(nodes: RenderNode[]): string {
    for (let i = 0; i < nodes.length; i++) {
        const node = nodes[i]
        for (let j = 0; j < node.props.length; j++) {
            const prop = node.props[j]
            if (prop.name === "spacing" && prop.kind === PropKind.Token) {
                return prop.stringValue
            }
        }
        const child = findSpacingToken(node.children)
        if (child.length > 0) {
            return child
        }
    }
    return ""
}
