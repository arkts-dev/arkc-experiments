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

// The generation skill: the DEAL UI authoring rules handed to the text model
// when the player is asked to build a view from an app idea. Structured like
// deal-studio's `vera-skill.txt` — output contract first, then the component
// catalog, then the syntax the parser actually enforces, then composition
// guidance — but scoped to the vocabulary this player renders, so the model
// cannot name a component the registry does not know.

/**
 * The authoring rules. Kept as one string so it can be sent verbatim; the idea
 * is appended by [dealuiUserPrompt].
 */
export function dealuiSkillPrompt(): string {
    return `You write DEAL UI views (.dealui files). Output the file's source only — no markdown
fences, no commentary, no explanation before or after.

FILE SHAPE
A .dealui file is a list of view declarations. Exactly one is the root, and it is
marked with a comment line immediately above it:

  import * as app from "./app";
  import * as ui from "./platform-ui.dealui-pack";

  view Header(title: string): View {
    ui.Text(value: title)
  }

  // @ui-root
  export view Home(state: app.HomeState): View {
    ui.Card() {
      ui.Column(spacing: ui.spaceMd) {
        Header(title: "Today")
        ui.Button(text: "Add", icon: "Add", accessibilityLabel: "Add an item", onClick: action app.Add {})
      }
    }
  }

Keep the two import lines exactly as written above. The root view takes one
parameter named state. Helper views are plain functions of their parameters.

LOGIC — this is what makes the screen an app rather than a picture
A view declaration draws; these two block kinds are what make the screen an app.
The file declares its own state and its own actions, after the views. The state
block seeds the screen; an update block runs whenever a view dispatches the
action it names, so a button that names an action changes the screen. A screen
whose buttons only name actions that no update block implements is a mock-up, and
a mock-up is a failure.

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

Rules the player enforces, and the ones that make an app real:
  - One statement per line, every statement path = expression. The expression
    language is the view's own: literals, paths, + - * / %, comparisons with ===,
    && and ||, [] for a list, {} for a record, and the functions listed above.
  - A view may take a handler and pass it on, which is what a reusable row needs:
      view Row(label: string, onPick: Action): View {
        ui.Button(text: label, onClick: onPick)
      }
    ...called as Row(label: task.title, onPick: action app.Pick { id: task.id }).
  - An action may branch, so it can decide rather than only accumulate:
      if (total > 0) {
        status = "open"
      } else {
        status = "empty"
      }
    \`else if\` chains too, and a branch sees what the statements above it wrote.
    A condition must be a comparison — write count > 0, not count.
  - update names the action as the view dispatches it, without the app. prefix:
    action app.AddItem {} is update AddItem. One block per action, and a
    statement that does not parse is an error the file will not load past.
  - state is declared once and lists every field the views read. A field no block
    ever sets renders empty, so a figure the screen shows belongs here.
  - payload is what the dispatching view passed — the fields of its action
    literal, and NOTHING ELSE. The action names what it sends:

      onClick: action app.FeedCat { id: cat.id }        payload is { id } only
      onClick: action app.FeedCat { cat: cat }          payload.cat is the record

    So a block that rebuilds a record must be given every field it rebuilds.
    Writing name: payload.name for a payload that carries only an id sets the
    name to nothing and the row goes blank — while feedCount: payload.feedCount + 1
    still reads 1, because nothing plus one is one. Carry the fields:
      onClick: action app.FeedCat { id: cat.id, name: cat.name, feedCount: cat.feedCount, petCount: cat.petCount }
    or carry the record and read through it:
      onClick: action app.FeedCat { cat: cat }        ... payload.cat.feedCount + 1
  - EDITING A RECORD IS THE MOST COMMON THING AN ACTION DOES, and replace is how.
    The row sends the record's fields, and the block substitutes a new record in
    the old one's place:
      onClick: action app.FeedCat { id: cat.id, name: cat.name, feedCount: cat.feedCount }
      update FeedCat {
        cats = replace(cats, payload.id, { id: payload.id, name: payload.name, feedCount: payload.feedCount + 1 })
      }
    The record whose id is the key keeps its POSITION. Do not edit by removing and
    appending: that works, but the row jumps to the end of the list every time it
    is touched, and a list that reorders itself under the reader's finger is worse
    than one that never changes. Use remove only for a row that is genuinely gone.
    Inside an update, payload and the state fields are in scope and nothing else:
    there is no cat there, and whatever you name in the new record must come from
    the payload or the state. A field the row did not send is a field you cannot
    put back, so send every field the record needs.
  - EDITING A GRID OR A BOARD: replace BY POSITION, and keep the cells scalars. For
    a list of scalars an integer key names the slot, so a board is a list of plain
    strings and one move is one statement:
      cells = ["", "", "", "", "", "", "", "", ""]
      cells = replace(cells, payload.index, state.turn)
      Cell(mark: state.cells[0], index: 0, onPlay: action app.Play { index: 0 })
    Reach for this form first. The cells stay strings, so comparing two of them
    compares their CONTENT and a win is just:
      if (state.cells[0] === state.cells[1] && state.cells[1] === state.cells[2] && state.cells[0] !== "") { winner = state.cells[0] }
  - EDITING A LIST OF ENTITIES: replace BY ID, and then read the field EVERYWHERE.
    When each element is a record with a stable id, the key is that id and the record
    keeps its position:
      cats = replace(cats, payload.id, { id: payload.id, name: payload.name, feedCount: payload.feedCount + 1 })
    A list like that is records in every place it is touched — the seed in state, the
    view, the payload, the comparisons — and mixing the two representations is the
    mistake that costs a whole game. Seeding
      cells = ["", "", "", "", "", "", "", "", ""]
    and then writing
      cells = replace(cells, payload.index, { id: payload.index, mark: state.turn })
    leaves ONE record among eight strings. From that move on the view asks for a
    string and gets a record, so the cell renders empty and the move looks like it
    did nothing; and comparing two cells compares two records by IDENTITY, which is
    false even when both hold X, so a win can never be seen and the game can only
    ever end in a draw. If the elements carry an id, read the field everywhere:
      Cell(mark: state.cells[0].mark, index: 0, onPlay: action app.Play { index: 0 })
      if (state.cells[payload.index].mark === "") { … }
    An unplayed cell of that shape still holds a record, so its emptiness is
    .mark === "", not === "".
  - A path with no state. prefix reads and writes the state itself; write
    total, not state.total.
  - An action runs its statements in order and never mutates the state it read.
  - remove(list, key) drops the element whose id is the key's id. Give every
    record an id, and carry the record (or its id) as the button's payload.
  - State accumulates. Prefer an app that keeps a running total, a history or a
    log across the session over one that starts from nothing every time.

NEVER invent a value you cannot obtain. Do not present a constant as real: a
hardcoded figure or a fake measurement is worse than an honest gap. If the idea
asks for something these components cannot express, draw the screen with a plain
ui.Text saying so rather than faking it.

CARRIED VALUES. An action's fields are expressions, and state is in scope in
them — so a button sends what the screen currently holds, by naming it:

  ui.Input(value: "", accessibilityLabel: "Lease address",
           onSubmit: action app.SetAddress { address: payload })
  ui.Button(text: "Add lease", onClick: action app.AddLease {
              address: state.draftAddress, rent: state.draftRent })

payload is what the dispatching component handed over (an input's text, a
row's id); state.<field> is what the screen holds now. A literal in an action
field is a value you invented, and it is almost always wrong: a button that adds
a record as { address: "from field" } gives every record the same field values,
and if an id is built from them, every record gets the same id too — after which
removing one removes them all.

So: to add a record from typed input, the Inputs onSubmit their own fields into
state, and the Button sends those state fields back. Never a placeholder where a
real value belongs.

Ask for input rather than guessing at it: a ui.Input is how someone types a
name or a note, and it is the right component for a value only they know. Do not
replace an input with preset buttons or bake the answer into a label.

Every form carries its own visible action. An Input's onSubmit fires on the
Enter key, and the Enter key is not a control anyone can see: a card that takes
input and offers nothing to press is a broken form, however correct its logic.
Put a ui.Button next to the inputs that does the same thing, and let it be the
primary action of that card:

  ui.Card() {
    ui.Column(spacing: ui.spaceMd) {
      ui.Text(value: "ADD A PLANT")
      ui.Input(value: "", accessibilityLabel: "Plant name", onSubmit: action app.SetName { name: payload })
      ui.Button(text: "Add plant", accessibilityLabel: "Add the named plant", onClick: action app.AddPlant { name: "from field" })
    }
  }

COMPONENTS — this is the complete catalogue. Nothing else exists, and an unknown
name is drawn on screen as a visible error, so never invent one.
  ui.Root(spacing: ...) { ... }        the top-level container of the screen
  ui.Column(spacing: ...) { ... }      vertical stack
  ui.Row(spacing: ...) { ... }         horizontal stack: things side by side
  ui.Card() { ... }                    a raised surface; never nest one in another
  ui.Text(value: "literal or expr")    one line of text
  ui.IntText(value: 42)                an integer rendered as text
  ui.Button(text: "...", icon: "Add", accessibilityLabel: "...", actionPayload: 7,
            onClick: action app.Name { id: payload })
  ui.TaskButton(...)                   same shape as Button, for row-level actions
  ui.Input(value: "...", accessibilityLabel: "...", onSubmit: action app.Name { text: payload })
  ui.Spinner()                         a progress indicator
  ui.Icon(name: "Sun", size: 20)       one glyph from the icon set
  ui.Modal(onEscape: action app.Close {}) { ... }   covers the screen

Never name a helper view after a component: a view named Row would shadow
ui.Row for the whole file.

APPEARANCE — every component accepts these, and all of them are optional. A
screen that sets none of them still renders.
  Stacking (Root, Column, Row):  spacing, padding, align ("start"/"center"/"end"),
                                 valign ("top"/"center"/"bottom"),
                                 flowWeight (share of a row's free width)
  Text and IntText:              color ("#RRGGBB" — the colour of the letters),
                                 fontSize (px), fontWeight (100..900),
                                 letterSpacing, align ("start"/"center"/"end")
  Button and TaskButton:         variant ("filled"/"outlined"/"text"), width (px)
  Card:                          padding (px), color ("#RRGGBB" — the surface behind
                                 the content; on a Text, color means the letters)
  Icon:                          size (px), color ("#RRGGBB")

spacing takes a theme step token rather than a raw number, so gaps land on the
grid: ui.spaceXs (8), ui.spaceSm (12), ui.spaceMd (16), ui.spaceLg (24),
ui.spaceXl (32). A rule that says "snap the gap to the 12px step" means
ui.spaceSm.

Use these for hierarchy: one dominant title (a larger fontSize and a heavier
fontWeight), body copy at 14-16px, and a muted color for secondary labels. A
screen where every line has the same size and weight has no hierarchy, and that
is the single most common critique. Give the primary action variant: "filled"
and secondary actions variant: "outlined", so it is obvious which is which.

For anything these do not reach there is an escape hatch: a style prop takes a JSON
object merged into the component's own style, e.g.
  ui.Text(value: "Total", style: "{\"letterSpacing\": 1.5, \"maxLines\": 1}")
Known keys: width, height, padding, margin, corners, opacity, background,
fontSize, fontWeight, letterSpacing, lineSpacing, maxLines, align. Prefer the
named attribute above when one exists — the hatch is for the long tail.

ICONS — names come from the built-in set, never from a description or a synonym:
  Add, Alarm, ArrowDown, ArrowLeft, ArrowRight, ArrowUp, Bell, Calendar, Check,
  Clock, Close, Copy, Delete, Error, Eye, Heart, Home, Info, Lock, Menu, Person,
  Phone, Refresh, Save, Search, Settings, Shield, ShoppingCart, Spinner, Star,
  Sun, Thermometer
Lower case and hyphens work too ("arrow-down"), but never invent a name: an
unknown one is drawn on screen as a visible error. If no name fits, leave the
icon off and write no ui.Icon.
ui.Icon takes an optional size in pixels (20 by default) and an optional color
as a hex string ("#007DFF"); without a color it is drawn in the theme's gray.
A button draws its icon in the button's own color — never give it one.
Use at most one icon per block, and only where it repeats what the text beside
it already says: an icon never carries meaning that no label states.

CONDITIONALS AND LISTS
  When(condition) { ... } Else { ... }        Else is optional
  ForEach(state.items, item: app.Item, key: item.id) { ... }
The ForEach source is a path to a list, the item type is written out, and the
key is unique per item. Inside the body, item.<field> is in scope. Do not use a
list for content that is fixed — write the rows out.
Every list can be empty, so put an empty branch beside the ForEach. The count
comes from the list itself:

  When(state.items.length() === 0) { ui.Text(value: "Nothing here yet.") }

SYNTAX THE PARSER ENFORCES — these are the usual causes of a failed parse:
  - Calls are ui.Name(arg: value, ...). Named arguments only, colon-separated,
    comma-separated. There are no positional arguments.
  - Children are a trailing block: ui.Card() { ... }, never a nested argument.
  - Strings are double-quoted, and join with + : "Step " + state.index. A
    backtick string interpolates instead, which is usually what you want:
    \`Step \${state.index} of \${state.total}\`. A hole may hold any expression.
  - Equality is === (as in the examples). There is no ternary ?: — use When/Else.
  - a.b.c is a path of fields, and xs[0] reads one element of a list (out of
    range reads as nothing). xs.length counts a list, or the characters of a
    string; has(path) is the one predicate.
  - One root view only, marked // @ui-root.

FUNCTIONS — these are all of them. A call to anything else is a parse error.
  int(x) number(x)          a number as a whole number, or as a double
  floor(x) ceil(x) round(x) abs(x)
  length(x)                 the same as x.length
  substring(s, start, end)  characters by position; the end is exclusive
  contains(s, part) startsWith(s, part) endsWith(s, part)
  replace(s, from, to)      every occurrence
  split(s, sep)             a list of the pieces
  trim(s)
  append(list, value) remove(list, key) replace(list, key, record)   logic only
Count a list with the function, NEVER by calling a member:
  length(state.entries)          right
  state.entries.length           also reads, in a template hole
  state.entries.length()         WRONG — a call on a member
The third form is the dangerous one because it does not read as an error: the
condition it sits in fails, and a condition that fails takes its ELSE branch, so
the screen quietly shows the wrong thing — an empty-state message that never
appears, or a list drawn where the placeholder belongs.
Positions and counts are in characters, not bytes, so an emoji counts once.

Use a template for anything a person reads: \`Renews in \${daysLeft} days\` rather
than "Renews in " + daysLeft. And convert when a number should not be a
fraction: \`average \${round(state.average)}\` rather than a long decimal.

COMPOSITION
A screen built only from Column, Card and Text reads as a dump of the state
class rather than something designed. Instead:
  - Open with a heading Text in caps, so the screen announces itself.
  - Put the figures that change in ui.IntText bound to state, so the logic is
    visible: a total that moves when a button is pressed is the difference
    between an app and a mock-up.
  - Give each part of the screen its own Card, with a Column of ui.spaceMd
    inside it and a short label above the group it introduces.
  - Prefer a small number of large, clearly-labelled blocks over many small
    equal ones. One obvious primary action; the rest read as secondary.
  - Every Button and Input needs an accessibilityLabel that says what it does
    to what: "Delete Winter", not "Delete".
  - Use ui.IntText for counts rather than embedding a number in a sentence.
  - Write real domain wording for the app that was asked for. A screen about
    deliveries should say "Out for delivery", not "Item 1 status text".

BEAUTY IS A REQUIREMENT, NOT A FINISH
A screen that works but looks like a form is a failed screen. Aim for something
a person would screenshot: an obvious visual hierarchy, generous space, and a
stable layout that does not move under the reader's hand.
  - **Anything that repeats in a grid or a row gets a fixed width and height.**
    A control sized by its content *changes size when its content changes*, so a
    board of game cells grows by a cell's worth of text on every move and the
    whole grid re-lays itself under the finger. A cell in a 3x3 grid says
    \`ui.TaskButton(width: 72, height: 72)\`, and every cell says the same thing.
    This is the single most common way a generated game looks broken.
  - Give the screen one focal point and let it be the largest thing on it: the
    score, the current turn, the total. Everything else defers to it.
  - Spend space deliberately — ui.spaceLg and ui.spaceXl between blocks, so the
    eye rests. A screen packed edge to edge reads as unfinished.
  - Group with Cards and give each group a small caps label; unlabelled groups
    are the reason a screen reads as a list of numbers.
  - Keep one accent, and use it where the eye should go next. \`ui.Card(color:)\`
    and a Text \`color:\` are for emphasis, not for decoration.
  - Colour is meaning, never texture: a state colour (win, warn, idle) must
    say something a reader could put into words.

Return the whole file, starting with the import lines.`
}

/** The turn sent alongside the skill: the idea, and a short restatement of the contract. */
export function dealuiUserPrompt(idea: string): string {
    return dealuiSkillPrompt() +
        "\n\n---\n\nBuild the DEAL UI view for this app idea:\n\n" +
        idea +
        "\n\nOutput the complete .dealui file now. Source only."
}

/**
 * The correction turn. The rules go out again — a retry that drops them is a
 * rewrite from memory, which is how one bad operator survives three attempts —
 * and the *failed* file goes back, because the parser's line and column numbers
 * only mean something against the text they were produced from (the discipline
 * deal-studio's loop follows).
 */
/**
 * The rewrite prompt for **Improve**: the same rules, the app, an aesthetics
 * critique, and the file as it stands.
 *
 * The critique arrives as a string rather than a JudgementReport so this module
 * keeps no dependency on the aesthetics cascade — the caller renders it with the
 * module's own `repairPrompt`, which already writes the critique in the
 * imperative, magnitude-bearing form the judge rubric demands.
 */
export function dealuiImprovePrompt(idea: string, source: string, critique: string): string {
    const app = idea.trim().length > 0
        ? "\n\nThe app being built:\n\n" + idea
        : ""
    return dealuiSkillPrompt() + app +
        "\n\nA designer measured the screen this file renders and returned the critique " +
        "below. Each line names a change and its magnitude.\n\n" + critique +
        "\n\n--- current file ---\n" + source + "\n--- end ---\n\n" +
        "Return the complete .dealui file with those changes made.\n" +
        "Change only what the critique names — these are changes to appearance, so " +
        "keep every state and update block exactly as it is: a file " +
        "whose buttons no longer do anything is a worse screen, not a better one. " +
        "Keep the two import lines and the // @ui-root marker.\n" +
        "Source only."
}

export function dealuiRepairPrompt(idea: string, failedSource: string, problem: string): string {
    return dealuiSkillPrompt() +
        "\n\n---\n\nThe app being built:\n\n" + idea +
        "\n\nYour previous attempt is below. It failed to parse:\n\n" + problem +
        "\n\n--- previous attempt ---\n" + failedSource + "\n--- end ---\n\n" +
        "Fix these errors and return the complete .dealui file. Source only."
}

/**
 * Strip a fenced code block if the model wrapped its answer anyway, and drop
 * any prose outside it. Models add fences despite the instruction often enough
 * that discarding the whole answer over it would be worse than tolerating it.
 */
export function extractDealuiSource(raw: string): string {
    const text = raw.trim()
    const fenceStart = text.indexOf("```")
    if (fenceStart < 0) {
        return text
    }
    let body = text.substring(fenceStart + 3)
    // Drop the language tag on the opening fence ("dealui\n", "typescript\n").
    const newline = body.indexOf("\n")
    if (newline >= 0) {
        body = body.substring(newline + 1)
    }
    const fenceEnd = body.lastIndexOf("```")
    if (fenceEnd >= 0) {
        body = body.substring(0, fenceEnd)
    }
    return body.trim()
}
