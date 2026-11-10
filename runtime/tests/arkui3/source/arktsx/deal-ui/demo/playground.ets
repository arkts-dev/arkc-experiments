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

// A playground that starts as one text field and builds itself from there.
//
//   "what do you want from it?"  ->  the model writes a `.dealui` screen
//                                ->  it is checked, checkpointed and becomes the app
//
// Three things make it more than a generator. **Every version is kept**: a build
// is written to the store before it is shown, and an attempt that cannot render
// is recorded as rejected rather than installed. **Rollback is a pointer**: the
// bar moves between versions, forward as easily as back, and nothing is deleted.
// **The app reports on itself**: which actions of the screen it is showing run as
// compiled bytecode and which fell back to the interpreter, with the reason.
//
//   npm run run:playground
//   SETTINGS: the gear, top right — provider model, key, endpoint

import { memo } from 'arkui.incremental.runtime.annotations'
import { MutableState, RepeatByArray, remember, rememberMutableState } from 'arkui.incremental.runtime'
import { FontStyle, PointerEvent, MouseEventButton } from 'arktsx.graphics'
import {
    AmbientContext, ApplicationContext, ApplicationOptions, Color, Container, ImageByPathSVG, Layer, OrderType,
    PaletteModel,
    Row, Column, ScrollableColumn, SizePolicy, Alignment, RoundedCorners, Text, TextCommitReason, TextField,
    TextFieldState, TextStyle,
    SvgIcons, indents, roundedCorners, stroke, AmbientTheme, rememberPersistentState, rememberTextFieldState,
    getStorageDirectory, getGraspProxyEnv, RunApplication, debugLayoutViolations, LayoutViolation,
    ClassicThemeDark, withTheme, AmbientWindow, OnPointerDown, WindowMode,
    ApplicationControl,
} from 'arktsx.ui'
import { Observe } from 'arktsx.qa'
import { Process, Dispatcher } from 'arktsx.io'
import { Libc } from 'arktsx.libc'
import { getDefaultFastModel } from 'arktsx.llm'
import { AppCapabilities, briefFailure, CapabilityRecord, ExtensionHost, ValueType } from 'arktsx.capability'
import {
    DealCompilation, DealCompiler, DealCompilerOptions, ViewLogic, ViewProgram, Value, ActionDispatcher, LogicStatement,
    DealUiRuntime, DealUiSurface, provideDealUiRuntime, buildBuiltinRegistry, parseDealUi, initialStateFrom,
    applyViewAction,
} from '../lib/index'
import { generateDealui, SourceCheck } from './dealui-generate'
import { Checkpoint, PlaygroundVersions, sourceProblem } from '../lib/index'

// Contrast-checked against the background they sit on (WCAG ratios, sRGB
// relative luminance). The values are here, not inline, so the pairs can be
// re-derived when one of them changes:
//
//   TEXT  #F2F5F8 on BG #0E1116        17.4:1
//   HINT  #A9B4C0 on BG #0E1116         8.5:1
//   WHITE on ACCENT #2563EB             5.1:1   (the Build button's label)
//   FAULT #FF9E9E on BG #0E1116        10.1:1
const COLOR_BG = Color.rgb(14, 17, 22)
const COLOR_PANEL = Color.rgb(23, 28, 36)
const COLOR_CARD = Color.rgb(29, 35, 45)
const COLOR_TRACK = Color.rgb(42, 51, 65)
const COLOR_TEXT = Color.rgb(242, 245, 248)
const COLOR_HINT = Color.rgb(169, 180, 192)
const COLOR_ACCENT = Color.rgb(37, 99, 235)
const COLOR_FAULT = Color.rgb(255, 158, 158)
const COLOR_ON_ACCENT = Color.rgb(255, 255, 255)

/**
 * The context the app opens with: what it can be asked for, in its own words.
 * A blank field asks the user to invent both the idea and the vocabulary; these
 * give them the vocabulary, and the field starts on the first one so pressing
 * Build is a whole interaction.
 */
/** A feature the app can add without a model — until the prompt is the whole way in. */
export class SampleCapability {
    readonly name: string
    readonly source: string

    constructor(name: string, source: string) {
        this.name = name
        this.source = source
    }
}

/**
 * The small language's own examples, offered on the Self screen. They are here
 * rather than in the library because they are the *demo's* menu: what the app
 * can add while there is no model behind the seam yet. Once M1 puts one there,
 * this list is what an ask is compared against, not the way in.
 *
 * A module constant, not a factory: it is read from a render, and rebuilding it
 * per evaluation would allocate a fresh array of fresh items each time — which
 * the row memoization below would then see as a fully changed list.
 */
const SAMPLE_CAPABILITIES: SampleCapability[] = [
    new SampleCapability("appclamp", `module appclamp

fn clamp(x: i32, lo: i32, hi: i32) -> i32 {
  if x < lo { return lo }
  if x > hi { return hi }
  return x
}
`),
    new SampleCapability("apptriple", `module apptriple

fn triple(x: i32) -> i32 {
  return x * 3
}
`),
]

/** A feature as one line: its name and the functions it brought. */
function describeCapability(record: CapabilityRecord): string {
    let text = record.name + " ("
    for (let i = 0; i < record.functions.length; i++) {
        if (i > 0) {
            text += ", "
        }
        text += record.functions[i]
    }
    return text + ")"
}

/**
 * A feature's row key: an identity the store hands out per name, not a position
 * and not a hash of one — two features cannot share a row.
 */
function capabilityKey(record: CapabilityRecord): int {
    return record.key
}

/**
 * A sample's row key: its position. The list above is a module constant that
 * nothing reorders, so a position is as stable as the item itself — which is
 * why the parameter it is not read from is spelled `_`.
 */
function sampleKey(_sample: SampleCapability, index: int): int {
    return index
}

const EXAMPLE_IDEAS: string[] = [
    "a coffee tracker",
    "a unit converter",
    "a habit tracker",
]

const EMPTY_SCREEN = `state {
  ready = true
}

view Empty(): View {
  Text(value: "Say what you want and press Build")
}
`

const STAGE_ASK = 0
const STAGE_APP = 1
const STAGE_SETTINGS = 2
const STAGE_SELF = 3

const API_KEY_STATUS_PREFIX = "api key — "

/** What is stored, said without printing it: the length, and the last two. */
function describeStoredKey(key: string): string {
    if (key.length === 0) {
        return "not set. The app cannot build anything without one."
    }
    const tail = key.length >= 2 ? key.substring(key.length - 2, key.length) : key
    return `saved (${key.length} characters, ends “…${tail}”).`
}

/**
 * The request as the model should receive it.
 *
 * This is what makes the loop an *evolution* rather than a series of unrelated
 * generations: the app hands over its own source and its own action list, so the
 * next version extends what is already there instead of starting again. What the
 * user typed stays the checkpoint's record; this is the prompt.
 */
function evolutionRequest(request: string, currentSource: string, actionNames: string[]): string {
    if (currentSource.length === 0) {
        return request + "\n\n" + styleGuidance()
    }
    let text = "This app already exists and works. Its source is:\n\n" + currentSource + "\n\n"
    if (actionNames.length > 0) {
        text += "It already has these actions: " + actionNames.join(", ") + ".\n"
    }
    text += "\nChange it so that: " + request + "\n\n"
    text += styleGuidance()
    text += "Reply with the complete updated file. Keep every view, state field and action that "
    text += "already works, and add what the change needs."
    return text
}

/**
 * How the app wants its own screens to look. A generated screen drifts to nested
 * cards because that is the shape most examples have; flat sections read better
 * on a phone and leave room for the content.
 */
function styleGuidance(): string {
    return "Style: no cards and no nested boxes. Build the screen from full-width sections "
        + "separated by headings and thin dividers, with the primary action as a single obvious button."
}

/** The names of the actions the app currently implements. */
function actionNamesOf(logic: ViewLogic): string[] {
    const names: string[] = []
    logic.actions.forEach((statements: LogicStatement[], name: string): void => {
        names.push(name)
    })
    return names
}

function envOr(name: string, fallback: string): string {
    const value = Process.current().getEnv(name)
    return value.length > 0 ? value : fallback
}

function isHeadless(): boolean {
    return Process.current().getEnv("HEADLESS").length > 0
}

/** The screen's last view is the root, the demo's convention. */
function rootOf(program: ViewProgram): string {
    return program.views.length === 0 ? "" : program.views[program.views.length - 1].name
}

/**
 * What the app says about the screen it is showing: how many actions the compiled
 * tier took, and why it declined the rest. This line is the introspection the
 * whole tier decision rests on — a claim about what is running as bytecode that
 * is not reported is a claim nobody can check.
 */
function describeLogic(logic: ViewLogic, compilation: DealCompilation | undefined): string {
    let actions = 0
    for (const name of logic.actions.keys()) {
        actions = actions + 1
    }
    if (actions === 0) {
        return "no logic"
    }
    if (compilation === undefined) {
        return `${actions} action(s), all interpreted`
    }
    const compiled = compilation.compiledActions().length
    // One line, always: this is what the header shows, and a header that grows to
    // five lines takes the buttons with it.
    return `${actions} action(s): ${compiled} compiled, ${actions - compiled} interpreted`
}

/**
 * The same reading, in full: a line per action the compiled tier declined, with
 * its reason. For the Self screen, which has room to wrap.
 */
function describeLogicDetails(logic: ViewLogic, compilation: DealCompilation | undefined): string {
    const summary = describeLogic(logic, compilation)
    if (compilation === undefined || compilation.skipped.length === 0) {
        return summary
    }
    let text = summary
    for (const skipped of compilation.skipped) {
        text += `\n  ${skipped.action}: ${skipped.reason}`
    }
    return text
}

/**
 * The payload field types a screen's actions are assumed to read. The language is
 * dynamically typed, so a payload field's type is a fact about the call site —
 * a real app would take it from the action literals in the view. Anything not
 * listed here is not guessed: the action stays with the interpreter.
 */
function payloadTypesFor(compiler: DealCompilerOptions): void {
    compiler.payloadTypes.set("id", ValueType.I64)
    compiler.payloadTypes.set("value", ValueType.I64)
    compiler.payloadTypes.set("amount", ValueType.I64)
    compiler.payloadTypes.set("count", ValueType.I64)
    compiler.payloadTypes.set("price", ValueType.I64)
    compiler.payloadTypes.set("index", ValueType.I64)
    compiler.payloadTypes.set("done", ValueType.BOOL)
    compiler.payloadTypes.set("text", ValueType.STRING)
    compiler.payloadTypes.set("title", ValueType.STRING)
    compiler.payloadTypes.set("name", ValueType.STRING)
}

// --- small parts ----------------------------------------------------------

/**
 * The surface every group of controls sits on. Named a panel because the
 * framework owns `Card`; the shape matches it — an optional style and an
 * optional content lambda — which is what the trailing-lambda call form needs.
 */
export interface PanelStyle {
}

@memo
function Panel(style?: PanelStyle, @memo content?: () => void): void {
    Container({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        backgroundColor: COLOR_CARD,
        corners: roundedCorners(14),
        stroke: stroke(1, COLOR_TRACK),
        padding: indents(14),
    }) {
        Column({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Wrapped, contentGap: 8 }) {
            content?.()
        }
    }
}

/** A labelled button, for the one action that must not have to be discovered. */
@memo
function LabelButton(text: string, onClick: () => void): void {
    Container({
        widthPolicy: SizePolicy.Wrapped,
        height: 30,
        padding: indents(12, 0),
        alignment: Alignment.Center,
        corners: RoundedCorners.Circle,
        backgroundColor: COLOR_ACCENT,
        onClick: onClick,
    }) {
        Text(text, { fontSize: 12, fontStyle: FontStyle.BOLD, color: COLOR_ON_ACCENT, oneline: true })
    }
}

/** A short label in a pill: a version number, or the fact that it is showing. */
@memo
function Chip(text: string, background: Color, foreground: Color): void {
    Container({
        widthPolicy: SizePolicy.Wrapped,
        height: 22,
        padding: indents(9, 0),
        alignment: Alignment.Center,
        corners: RoundedCorners.Circle,
        backgroundColor: background,
    }) {
        Text(text, { fontSize: 11, fontStyle: FontStyle.BOLD, color: foreground, oneline: true })
    }
}

@memo
function IconButton(icon: string, label: string, onClick: () => void): void {
    Container({
        width: 34,
        height: 34,
        alignment: Alignment.Center,
        corners: RoundedCorners.Circle,
        // Both halves are the app's: a theme's surface against this palette is
        // how a white glyph ends up on a white circle.
        backgroundColor: COLOR_CARD,
        stroke: stroke(1, COLOR_TRACK),
        onClick: onClick,
    }) {
        ImageByPathSVG(icon, { foreground: COLOR_TEXT, width: 15, height: 15 })
    }
}

@memo
function AccentButton(text: string, onClick: () => void): void {
    Container({
        height: 40,
        padding: indents(18, 0),
        alignment: Alignment.Center,
        corners: roundedCorners(10),
        backgroundColor: COLOR_ACCENT,
        onClick: onClick,
    }) {
        Text(text, { fontSize: 14, fontStyle: FontStyle.BOLD, color: COLOR_ON_ACCENT, oneline: true })
    }
}

@memo
function SelfRow(label: string, value: string): void {
    Column({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Wrapped, contentGap: 2 }) {
        Text(label, { fontSize: 11, color: COLOR_HINT, oneline: true })
        Text(value, { fontSize: 13, color: COLOR_TEXT, oneline: false, widthPolicy: SizePolicy.Stretched })
    }
}

// --- the app --------------------------------------------------------------

@memo
function Playground(appName: string): void {
    const context = AmbientContext()
    const versions = remember(() => new PlaygroundVersions(appName))
    // What this app has taught itself, under the same storage root as its screens
    // and its version history, one directory down. It is loaded here — at boot,
    // from files, with no model and no compiler in the loop — so what the app
    // reports about itself afterwards is what survived the last launch. The log
    // lives in the factory because that is the one place a boot line belongs: it
    // runs exactly once, however often the tree re-renders.
    const capabilities = remember<AppCapabilities>((): AppCapabilities => {
        const store = new AppCapabilities(getStorageDirectory(appName) + "/capabilities", ExtensionHost.sealed())
        console.log("[capabilities] " + store.summary())
        return store
    })
    // The last thing the store did, in the app's own words — and the state whose
    // change brings the list back, since the store itself is not reactive.
    const capabilityLog = rememberMutableState<string>("")
    // What the app saw of itself when the Self screen was opened.
    const selfReading = rememberMutableState<string>("")

    // Both handlers are remembered rather than rebuilt per render: a function
    // passed down as a memo parameter never compares equal to a fresh one, so
    // rebuilding these would re-run the panel on every Playground evaluation.
    const installCapability = remember((): (sample: SampleCapability) => void => {
        return (sample: SampleCapability): void => {
            try {
                const record = capabilities.install(sample.source)
                capabilityLog.value = "installed " + describeCapability(record)
            } catch (error) {
                capabilityLog.value = "refused: " + briefFailure(error)
            }
            // Installing adds a row to the very screen that reports what is on
            // it, so the reading taken when Self was opened no longer describes
            // this screen. Re-sample, now that the rule is understood: a reading
            // has a moment, and this is one.
            selfReading.value = readSelf(context)
        }
    })

    const tryCapability = remember((): (name: string) => void => {
        return (name: string): void => {
            capabilityLog.value = capabilities.tryInvoke(name)
        }
    })
    const remembered = versions.latest()
    const bootSource = remembered === undefined ? "" : remembered.source
    const boot = remember(() => computeRender(bootSource.length === 0 ? EMPTY_SCREEN : bootSource))
    const bootVersion = remembered === undefined ? 0 : remembered.version

    const stage = rememberMutableState<int>(bootVersion === 0 ? STAGE_ASK : STAGE_APP)
    // Where Settings and Self were opened from: closing has to go back there,
    // and an overlay with no way out is a trap.
    const returnStage = rememberMutableState<int>(STAGE_ASK)

    const model = rememberPersistentState<string>("playgroundModel", envOr("TEXT_MODEL", ""))
    const apiKey = rememberPersistentState<string>("playgroundApiKey", envOr("LITELLM_API_KEY",
        envOr("DEEPSEEK_API_KEY", envOr("API_KEY", ""))))
    const endpoint = rememberPersistentState<string>("playgroundEndpoint", envOr("TEXT_ENDPOINT",
        "https://api.deepseek.com/v1/chat/completions"))

    // Seeded rather than empty: the first thing the app shows is what it can be asked for.
    const idea = rememberTextFieldState(EXAMPLE_IDEAS[0])
    const busy = rememberMutableState<boolean>(false)
    // What the build is doing, as it does it: the attempts, what was rejected and
    // why, what was installed. The repair loop is the point of this app, and a
    // loop nobody can see is indistinguishable from a hang.
    const buildLog = rememberMutableState<string>("")
    const attempts = rememberMutableState<int>(0)
    // A build in flight has a token; stopping bumps it, so the answer to a build
    // nobody is waiting for any more lands nowhere.
    const buildToken = rememberMutableState<int>(0)
    const streamed = rememberMutableState<string>("")
    const status = rememberMutableState<string>(remembered === undefined ? "" : remembered.status)
    const fault = rememberMutableState<string>(boot.problem)

    // The screen the app is showing, and the tier its logic runs on.
    // What the app last became, computed once and used as the initial value of
    // every state below. Deriving them is the point: assigning them here would be
    // "modifying a state while updating a call tree", which this framework
    // refuses — and refuses by crashing the app.

    const program = rememberMutableState<ViewProgram>(boot.program)
    const rootView = rememberMutableState<string>(boot.rootView)
    const state = rememberMutableState<Value>(boot.state)
    const logic = rememberMutableState<ViewLogic>(boot.logic)
    const compilation = rememberMutableState<DealCompilation | undefined>(boot.compilation)
    const currentVersion = rememberMutableState<int>(bootVersion)
    const dark = rememberMutableState<boolean>(false)
    const showSource = rememberMutableState<boolean>(false)
    const sourceText = rememberMutableState<string>(bootVersion === 0 ? "" : bootSource)

    const paletteModel = rememberMutableState<PaletteModel>(PaletteModel.M3Expressive)
    const runtime = remember(() => new DealUiRuntime(state, dispatchOf(state, logic, compilation), buildBuiltinRegistry(), paletteModel))




    /** Compiled where the compiler took the action, interpreted where it did not. */
    const apply = (source: string): string => {
        const rendered = computeRender(source)
        if (rendered.problem.length > 0) {
            return rendered.problem
        }
        logic.value = rendered.logic
        state.value = rendered.state
        program.value = rendered.program
        rootView.value = rendered.rootView
        compilation.value = rendered.compilation
        sourceText.value = source
        dark.value = false
        return ""
    }



    const show = (checkpoint: Checkpoint): void => {
        const problem = apply(checkpoint.source)
        if (problem.length > 0) {
            fault.value = "Version " + checkpoint.version.toString() + " does not render: " + problem
            return
        }
        currentVersion.value = checkpoint.version
        status.value = checkpoint.status
        fault.value = ""
        stage.value = STAGE_APP
    }

    const note = (line: string): void => {
        buildLog.value = buildLog.value.length === 0 ? line : buildLog.value + "\n" + line
    }

    // The parser is the oracle the repair loop consults: "" accepts, and the
    // parser's own message otherwise. It also reports each attempt, which is what
    // makes the loop visible.
    const checkSource: SourceCheck = remember(() => (source: string): string => {
        attempts.value = attempts.value + 1
        const problem = sourceProblem(source)
        note(problem.length === 0
            ? `attempt ${attempts.value}: accepted`
            : `attempt ${attempts.value}: rejected — ${problem}`)
        return problem
    })


    const build = (): void => {
        const request = idea.text.trim()
        if (request.length === 0) {
            fault.value = "Say what you want the app to be."
            return
        }
        if (busy.value) {
            return
        }
        if (apiKey.value.length === 0) {
            fault.value = "No API key — open Settings (the gear, top right)."
            return
        }
        busy.value = true
        fault.value = ""
        status.value = ""
        streamed.value = ""
        attempts.value = 0
        buildLog.value = ""
        buildToken.value = buildToken.value + 1
        const token = buildToken.value
        const growing = sourceText.value.length > 0
        const composed = evolutionRequest(request, sourceText.value, actionNamesOf(logic.value))
        note(`asked ${model.value.length > 0 ? model.value : getDefaultFastModel()} to ${growing ? "evolve" : "build"}: ${request}`)
        generateDealui(
            context,
            model.value.length > 0 ? model.value : getDefaultFastModel(),
            apiKey.value,
            endpoint.value,
            composed,
            (soFar: string): void => {
                if (token !== buildToken.value) return
                streamed.value = soFar
            },
            checkSource,
            (source: string): void => {
                if (token !== buildToken.value) return
                // Checkpoint first, then run it: a version the app cannot show is
                // recorded as rejected, and what is on screen does not change.
                const problem = sourceProblem(source)
                if (problem.length > 0) {
                    const rejected = versions.save(request, source, "rejected: " + problem)
                    busy.value = false
                    fault.value = `Attempt ${rejected.version} rejected: ${problem}`
                    return
                }
                const rendered = apply(source)
                if (rendered.length > 0) {
                    versions.save(request, source, "rejected: " + rendered)
                    busy.value = false
                    fault.value = "The new screen did not render, so this one is unchanged: " + rendered
                    return
                }
                const checkpoint = versions.save(request, source, describeLogic(logic.value, compilation.value))
                const compiled = compilation.value
                note(`installed v${checkpoint.version}: ${program.value.views.length} view(s), root ${rootView.value}`)
                note(compiled === undefined || compiled.compiledActions().length === 0
                    ? "logic: all interpreted"
                    : `logic: ${compiled.compiledActions().length} action(s) compiled, ${compiled.skipped.length} interpreted`)
                currentVersion.value = checkpoint.version
                status.value = checkpoint.status
                busy.value = false
                streamed.value = ""
                stage.value = STAGE_APP
            },
            (message: string): void => {
                if (token !== buildToken.value) return
                busy.value = false
                note("stopped: " + message)
                fault.value = message
                if (streamed.value.length > 0) {
                    versions.save(request, streamed.value, "rejected: " + message)
                }
            })
    }

    const openSettings = (): void => {
        returnStage.value = stage.value === STAGE_APP ? STAGE_APP : STAGE_ASK
        stage.value = STAGE_SETTINGS
    }

    const openSelf = (): void => {
        // Sampled here, not while the Self screen renders. Reading the live root
        // node *during* a frame recaches the root's own scope from inside its
        // computation, which the runtime refuses ("child node is not expected
        // here") — so the app takes its reading at the moment it is asked, and
        // the screen reports what the app was when it was opened.
        selfReading.value = readSelf(context)
        returnStage.value = stage.value === STAGE_APP ? STAGE_APP : STAGE_ASK
        stage.value = STAGE_SELF
    }

    const close = (): void => {
        stage.value = returnStage.value
    }

    /** Give up on a build that is not coming back. */
    const stop = (): void => {
        if (!busy.value) return
        buildToken.value = buildToken.value + 1
        busy.value = false
        note("stopped by hand — the screen is unchanged")
    }

    const rollback = (): void => {
        const previous = versions.previous(currentVersion.value)
        if (previous === undefined) {
            fault.value = "This is the first version — nothing to roll back to."
            return
        }
        show(previous)
    }

    const rollForward = (): void => {
        const next = versions.next(currentVersion.value)
        if (next === undefined) {
            fault.value = "This is the newest version."
            return
        }
        show(next)
    }

    // Dark, provided at the root: the theme fills what the app does not paint —
    // a text field above all — so the palette and the theme have to agree.
    withTheme(ClassicThemeDark) {
        Row({
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
            backgroundColor: COLOR_BG,
            contentGap: 0,
        }) {
            Column({
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Stretched,
                backgroundColor: COLOR_BG,
            }) {
                TopBar(context, stage, versions, currentVersion, busy, rollback, rollForward,
                    openSettings, openSelf, close)
                if (stage.value === STAGE_ASK) {
                    AskScreen(idea, busy, streamed, fault, buildLog, versions.count(), build, stop)
                } else if (stage.value === STAGE_SETTINGS) {
                    SettingsScreen(model, apiKey, endpoint, close)
                } else if (stage.value === STAGE_SELF) {
                    SelfScreen(appName, versions, currentVersion, status, program, rootView, logic, compilation,
                        capabilities, capabilityLog, selfReading, installCapability, tryCapability,
                        model, endpoint, apiKey, showSource, sourceText, close, show)
                } else {
                    Column({
                        widthPolicy: SizePolicy.Stretched,
                        heightPolicy: SizePolicy.Stretched,
                        backgroundColor: COLOR_BG,
                    }) {
                        provideDealUiRuntime(runtime) {
                            DealUiSurface(program.value, rootView.value, dark.value)
                        }
                    }
                }
            }
        }
    }

}

/** The dispatcher: the compiled tier where it took the action, else the interpreter. */
function dispatchOf(
    state: MutableState<Value>,
    logic: MutableState<ViewLogic>,
    compilation: MutableState<DealCompilation | undefined>
): ActionDispatcher {
    return (name: string, fields: Value): void => {
        const compiled = compilation.value
        if (compiled !== undefined && compiled.handles(name)) {
            state.value = compiled.applyAction(name, state.value, fields)
            return
        }
        state.value = applyViewAction(logic.value, state.value, name, fields)
    }
}


// --- screens --------------------------------------------------------------

@memo
function TopBar(
    context: ApplicationContext,
    stage: MutableState<int>,
    versions: PlaygroundVersions,
    currentVersion: MutableState<int>,
    busy: MutableState<boolean>,
    rollback: () => void,
    rollForward: () => void,
    openSettings: () => void,
    openSelf: () => void,
    close: () => void
): void {
    const window = AmbientWindow()
    Row({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        contentGap: 8,
        contentAlignment: Alignment.StartCenter,
        padding: indents(12),
        backgroundColor: COLOR_PANEL,
    }) {
        Container({ width: 10, height: 10, corners: RoundedCorners.Circle, backgroundColor: COLOR_ACCENT }) {
        }
        if (stage.value !== STAGE_APP) {
            Text("the app", { fontSize: 16, fontStyle: FontStyle.BOLD, color: COLOR_TEXT, oneline: true })
        }
        if (stage.value === STAGE_APP) {
            Chip(`v${currentVersion.value}/${versions.count()}`, COLOR_CARD, COLOR_TEXT)
            IconButton(SvgIcons.ArrowLeft, "Roll back one version", rollback)
            IconButton(SvgIcons.ArrowRight, "Roll forward one version", rollForward)
        }
        if (busy.value) {
            Chip("building…", COLOR_ACCENT, COLOR_ON_ACCENT)
        }
        if (stage.value === STAGE_SETTINGS || stage.value === STAGE_SELF) {
            // An opened screen closes the way it opened: back where it came from.
            IconButton(SvgIcons.CloseButton, "Close", close)
        } else {
            // Named, not an icon: after a screen is generated this is the only way
            // back to the prompt, and a plus sign is not a way anyone finds.
            LabelButton(versions.count() === 0 ? "describe it" : "evolve", (): void => { stage.value = STAGE_ASK })
            IconButton(SvgIcons.Info, "What this app is", openSelf)
            IconButton(SvgIcons.Settings, "Model settings", openSettings)
        }
        IconButton(SvgIcons.Power, "Exit", (): void => { context.requestExit() })
    }
}

@memo
function AskScreen(
    idea: TextFieldState,
    busy: MutableState<boolean>,
    streamed: MutableState<string>,
    fault: MutableState<string>,
    buildLog: MutableState<string>,
    versionCount: int,
    build: () => void,
    stop: () => void
): void {
    ScrollableColumn({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Stretched }) {
        Column({ widthPolicy: SizePolicy.Stretched, contentGap: 14, padding: indents(20) }) {
            Column({ widthPolicy: SizePolicy.Stretched, contentGap: 6 }) {
                Text(versionCount === 0 ? "What should this app be?" : "How should it change?",
                    { fontSize: 26, fontStyle: FontStyle.BOLD, color: COLOR_TEXT, widthPolicy: SizePolicy.Stretched })
                Text(versionCount === 0
                    ? "Describe it. The app writes itself, checks itself, keeps every version, and becomes that."
                    : "It is handed its own source and its own actions, so it evolves rather than starting again.",
                    { fontSize: 13, color: COLOR_HINT, oneline: false, widthPolicy: SizePolicy.Stretched })
            }
            Panel({}) {
                // The prompt gets the whole line: it is what the app is for, and a
                // sentence-long idea does not fit beside a button.
                // Single line, but a tall one: `multiline` in this framework allows
                // newlines rather than wrapping them, and it makes Enter a line
                // break — which would cost the one gesture this field is for.
                TextField(idea, {
                    fontSize: 14,
                    width: 320,
                    height: 56,
                    corners: roundedCorners(12),
                    stroke: stroke(1, COLOR_TRACK),
                    copyable: true,
                    pasteable: true,
                    // No horizontal padding: the field's inner box is measured as
                    // its content minus the padding, so any padding makes the
                    // framework's own geometry check call the text cropped. The
                    // field still insets its text (the theme's own padding).
                    padding: indents(0, 0),
                    placeholderTextStyle: { foreground: COLOR_HINT } as TextStyle,
                    // Enter builds the app. Losing focus does *not*: a click
                    // away from the field is not a request to spend a model
                    // call, and a field that commits on both would start one
                    // every time the pointer left it.
                    onValueCommitted: (_value: string, reason: TextCommitReason): void => {
                        if (reason === TextCommitReason.OnEnter) {
                            build()
                        }
                    },
                })
                Row({
                    widthPolicy: SizePolicy.Stretched,
                    heightPolicy: SizePolicy.Wrapped,
                    contentGap: 10,
                    contentAlignment: Alignment.StartCenter,
                }) {
                    AccentButton(busy.value ? "Building…" : "Build it", build)
                    if (busy.value) {
                        AccentButton("Stop", stop)
                    }
                    Text("Enter builds it · paste works here",
                        { fontSize: 11, color: COLOR_HINT, oneline: true, widthPolicy: SizePolicy.Stretched })
                }
            }
            if (buildLog.value.length > 0) {
                Panel({}) {
                    Text(busy.value ? "building" : "last build", { fontSize: 11, color: COLOR_HINT, oneline: true })
                    Text(buildLog.value, { fontSize: 11, color: COLOR_TEXT, oneline: false, widthPolicy: SizePolicy.Stretched })
                    if (streamed.value.length > 0) {
                        Text("being written…", { fontSize: 11, color: COLOR_HINT, oneline: true })
                        Text(streamed.value, { fontSize: 11, color: COLOR_HINT, oneline: false, widthPolicy: SizePolicy.Stretched })
                    }
                }
            }
            if (fault.value.length > 0) {
                Panel({}) {
                    Text(fault.value, { fontSize: 12, color: COLOR_FAULT, oneline: false, widthPolicy: SizePolicy.Stretched })
                }
            }
        }
    }
}

@memo
function FieldRow(label: string, hint: string, initial: string, commit: (value: string) => void): void {
    Column({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Wrapped, contentGap: 4 }) {
        Text(label, { fontSize: 12, fontStyle: FontStyle.BOLD, color: COLOR_TEXT, oneline: true })
        TextField(rememberTextFieldState(initial), {
            fontSize: 13,
            widthPolicy: SizePolicy.Stretched,
            height: 42,
            corners: roundedCorners(10),
            stroke: stroke(1, COLOR_TRACK),
            copyable: true,
            pasteable: true,
            padding: indents(0, 0),
            placeholderTextStyle: { foreground: COLOR_HINT } as TextStyle,
            // Committed on a deliberate act — Enter, or a paste — and never on
            // every keystroke. Committing on change looks harmless and is not: a
            // field that starts empty commits that empty value the moment it is
            // created, which is how opening Settings erased the stored key.
            onPaste: (pasted: string): void => { commit(pasted) },
            onValueCommitted: commit,
        })
        if (hint.length > 0) {
            Text(hint, { fontSize: 11, color: COLOR_HINT, oneline: false, widthPolicy: SizePolicy.Stretched })
        }
    }
}

@memo
function SettingsScreen(
    model: MutableState<string>,
    apiKey: MutableState<string>,
    endpoint: MutableState<string>,
    close: () => void
): void {
    ScrollableColumn({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Stretched }) {
        Column({ widthPolicy: SizePolicy.Stretched, contentGap: 14, padding: indents(20) }) {
            Text("Model", { fontSize: 26, fontStyle: FontStyle.BOLD, color: COLOR_TEXT, widthPolicy: SizePolicy.Stretched })
            Text("Where the screen-writer comes from. Saved on this device; a key is never shown once set.",
                { fontSize: 13, color: COLOR_HINT, oneline: false, widthPolicy: SizePolicy.Stretched })
            Panel({}) {
                FieldRow("model", model.value.length > 0 ? "" : `default: ${getDefaultFastModel()}`,
                    model.value, (value: string): void => { model.value = value })
                FieldRow("endpoint", "", endpoint.value, (value: string): void => { endpoint.value = value })
            }
            Panel({}) {
                // The field is for a *new* key and so starts empty; the stored one
                // is described, not reprinted — a secret on screen is a secret in
                // every screenshot of the screen. What matters is that "saved" is
                // said, and last time it was not: the field looked empty, so the
                // key looked lost, though it had been written to disk.
                Text(API_KEY_STATUS_PREFIX + describeStoredKey(apiKey.value),
                    { fontSize: 12, fontStyle: FontStyle.BOLD, color: COLOR_TEXT, oneline: false, widthPolicy: SizePolicy.Stretched })
                FieldRow("new key", "Type or paste to replace it; saved as you type.", "",
                    (value: string): void => { apiKey.value = value })
                Text("Every field takes a paste (Ctrl+V) and commits on Enter. Settings are kept on this device.",
                    { fontSize: 11, color: COLOR_HINT, oneline: false, widthPolicy: SizePolicy.Stretched })
            }
            Row({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Wrapped, contentGap: 10 }) {
                AccentButton("Done", close)
            }
        }
    }
}

/** What the app knows about itself: its versions, its tier, and its own screen. */
@memo
function SelfScreen(
    appName: string,
    versions: PlaygroundVersions,
    currentVersion: MutableState<int>,
    status: MutableState<string>,
    program: MutableState<ViewProgram>,
    rootView: MutableState<string>,
    logic: MutableState<ViewLogic>,
    compilation: MutableState<DealCompilation | undefined>,
    capabilities: AppCapabilities,
    capabilityLog: MutableState<string>,
    selfReading: MutableState<string>,
    installCapability: (sample: SampleCapability) => void,
    tryCapability: (name: string) => void,
    model: MutableState<string>,
    endpoint: MutableState<string>,
    apiKey: MutableState<string>,
    showSource: MutableState<boolean>,
    sourceText: MutableState<string>,
    close: () => void,
    pick: (checkpoint: Checkpoint) => void
): void {
    const compiled = compilation.value
    ScrollableColumn({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Stretched }) {
        Column({ widthPolicy: SizePolicy.Stretched, contentGap: 14, padding: indents(20) }) {
            Text("What this app is", { fontSize: 26, fontStyle: FontStyle.BOLD, color: COLOR_TEXT, widthPolicy: SizePolicy.Stretched })
            Panel({}) {
                SelfRow("app", appName)
                SelfRow("versions", `${versions.count()} kept, showing ${currentVersion.value === 0 ? "none" : `v${currentVersion.value}`}`)
                SelfRow("this screen", `${program.value.views.length} view(s), root ${rootView.value}`)
                SelfRow("logic", describeLogicDetails(logic.value, compilation.value))
                SelfRow("compiled tier", compiled === undefined
                    ? "not used for this screen"
                    : `${compiled.compiledActions().length} action(s) as bytecode, ${compiled.skipped.length} with the interpreter`)
            }
            Panel({}) {
                SelfCheck(selfReading)
            }
            CapabilityPanel(capabilities, capabilityLog, installCapability, tryCapability)
            Panel({}) {
                SelfRow("store", versions.directoryPath())
                SelfRow("model", model.value.length > 0 ? model.value : `default: ${getDefaultFastModel()}`)
                SelfRow("endpoint", endpoint.value)
                SelfRow("api key", apiKey.value.length === 0 ? "not set" : "set")
                Row({ heightPolicy: SizePolicy.Wrapped, contentGap: 10, contentAlignment: Alignment.StartCenter }) {
                    AccentButton(showSource.value ? "Hide source" : "Show source",
                        (): void => { showSource.value = !showSource.value })
                }
                if (showSource.value) {
                    Text(sourceText.value, { fontSize: 11, color: COLOR_HINT, oneline: false, widthPolicy: SizePolicy.Stretched })
                }
                Row({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Wrapped, contentGap: 10 }) {
                    AccentButton("Close", close)
                }
            }
            Text("Versions", { fontSize: 16, fontStyle: FontStyle.BOLD, color: COLOR_TEXT, widthPolicy: SizePolicy.Stretched })
            Column({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Wrapped, contentGap: 8 }) {
                RepeatByArray<Checkpoint>(
                    versions.all(),
                    (checkpoint: Checkpoint, index: int): int => checkpoint.version,
                    (checkpoint: Checkpoint, index: int): void => {
                        VersionRow(checkpoint, currentVersion, pick)
                    })
            }
        }
    }
}

export class FullScreenRequest {
    private readonly control: ApplicationControl
    private readonly dispatcher: Dispatcher
    private attempts: int = 0

    constructor(control: ApplicationControl, dispatcher: Dispatcher) {
        this.control = control
        this.dispatcher = dispatcher
    }

    ask(): void {
        this.attempts = this.attempts + 1
        try {
            this.control.requestWindowMode(WindowMode.Fullscreen, undefined, undefined)
            console.log("[app] full screen requested")
        } catch (error) {
            if (this.attempts < 10) {
                this.dispatcher.setTimeoutAsync(async (): Promise<void> => { this.ask() }, 200)
            } else {
                console.log("[app] no full screen here: " + error)
            }
        }
    }
}

/** Everything a version of the app implies: the tree, its state, and its tier. */
export class Rendered {
    readonly problem: string
    readonly program: ViewProgram
    readonly rootView: string
    readonly state: Value
    readonly logic: ViewLogic
    readonly compilation: DealCompilation | undefined

    constructor(problem: string, program: ViewProgram, rootView: string, state: Value,
        logic: ViewLogic, compilation: DealCompilation | undefined) {
        this.problem = problem
        this.program = program
        this.rootView = rootView
        this.state = state
        this.logic = logic
        this.compilation = compilation
    }
}

/**
 * Parse, compile and seed one source — pure, so the same call can produce the
 * initial value of a state at boot *and* the new value of one when the user
 * reverts. Nothing here writes anything.
 */
function computeRender(source: string): Rendered {
    const problem = sourceProblem(source)
    if (problem.length > 0) {
        return new Rendered(problem, parseDealUi(EMPTY_SCREEN), "Empty", Value.ofObject(), new ViewLogic(), undefined)
    }
    const program = parseDealUi(source)
    let compilation: DealCompilation | undefined = undefined
    try {
        const options = new DealCompilerOptions()
        payloadTypesFor(options)
        compilation = new DealCompiler(options).compile(source)
    } catch (error) {
        console.log("[app] logic stays interpreted: " + error)
    }
    const state = program.logic.initial.length > 0 ? initialStateFrom(program.logic) : Value.ofObject()
    return new Rendered("", program, rootOf(program), state, program.logic, compilation)
}

/**
 * The app checking its own render, with no external viewer.
 *
 * Two independent readings of the same tree, both in-process. The component
 * library validates the final geometry and publishes what it found
 * ([debugLayoutViolations]) — a cropped label, a child outside its parent, two
 * children overlapping. And `qa` reads a dump of the live tree through its own
 * selector engine (`Observe.screen`), which is what an external test would do,
 * done from inside: the app is its own subject.
 *
 * Nothing here talks to a grasp server: `Observe.screen` is the whole entry
 * point, and the census falls out of the node list it hands back.
 */
@memo
function SelfCheck(reading: MutableState<string>): void {
    Column({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Wrapped, contentGap: 4 }) {
        Text("self-check", { fontSize: 11, color: COLOR_HINT, oneline: true })
        Text(reading.value.length === 0 ? "not sampled yet" : reading.value,
            { fontSize: 11, color: reading.value.length === 0 ? COLOR_HINT : COLOR_TEXT, oneline: false, widthPolicy: SizePolicy.Stretched })
    }
}

/**
 * What the app sees of itself, read in one pass and outside the render: the
 * framework's own geometry validation, and `qa`'s reading of the live tree
 * through its selector engine — which is what an external test does, done from
 * inside.
 *
 * Both are sampled when the Self screen is opened rather than while it renders.
 * The live root node is a computable state, and reading it during a frame
 * recaches the root's own scope from inside that computation — which the
 * runtime refuses, with an error that names a node rather than a cause.
 */
function readSelf(context: ApplicationContext): string {
    let text = ""
    const faults = debugLayoutViolations()
    if (faults.length === 0) {
        text = "no layout faults"
    } else {
        text = `${faults.length} layout fault(s)`
        for (let i = 0; i < faults.length; i++) {
            text += "\n" + faults[i].summary
        }
    }
    const handle = Observe.screen(context)
    if (handle === undefined) {
        return text + "\ncomponents: the window has no root yet"
    }
    const nodes = handle.all()
    let clickable = 0
    let labelled = 0
    for (let i = 0; i < nodes.length; i++) {
        if (nodes[i].clickable) clickable = clickable + 1
        if (nodes[i].text.length > 0) labelled = labelled + 1
    }
    return `${text}\ncomponents: ${handle.nodeCount()} nodes · ${clickable} clickable · ${labelled} labelled`
}

@memo
function CapabilityPanel(
    capabilities: AppCapabilities,
    log: MutableState<string>,
    install: (sample: SampleCapability) => void,
    tryIt: (name: string) => void
): void {
    Panel({}) {
        const records = capabilities.records()
        Text("capabilities", { fontSize: 11, color: COLOR_HINT, oneline: true })
        Text(records.length === 0
            ? "none yet — this app has been compiled, not taught"
            : `${records.length} kept under ${capabilities.directoryPath()}`,
            { fontSize: 11, color: COLOR_HINT, oneline: false, widthPolicy: SizePolicy.Stretched })
        RepeatByArray(records, capabilityKey, (record: CapabilityRecord): void => {
            CapabilityRow(record, tryIt)
        })
        // The features the app can add while there is no model behind the seam.
        Row({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Wrapped, contentGap: 8, contentAlignment: Alignment.StartCenter }) {
            Text("add", { fontSize: 11, color: COLOR_HINT, oneline: true })
            RepeatByArray(SAMPLE_CAPABILITIES, sampleKey, (sample: SampleCapability): void => {
                LabelButton(sample.name, (): void => { install(sample) })
            })
        }
        // Always present, even when empty: it is where a refusal lands, and a
        // refusal nobody can see is the failure mode this app exists to avoid.
        Text(log.value.length === 0 ? "no capability called yet" : log.value,
            { fontSize: 11, color: log.value.length === 0 ? COLOR_HINT : COLOR_TEXT, oneline: false, widthPolicy: SizePolicy.Stretched })
    }
}

@memo
function CapabilityRow(record: CapabilityRecord, tryIt: (name: string) => void): void {
    Row({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Wrapped, contentGap: 8, contentAlignment: Alignment.StartCenter }) {
        Column({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Wrapped, contentGap: 2 }) {
            Text(record.name, { fontSize: 13, color: COLOR_TEXT, oneline: true })
            Text(record.available() ? describeCapability(record) : record.problem,
                { fontSize: 11, color: record.available() ? COLOR_HINT : COLOR_FAULT, oneline: false, widthPolicy: SizePolicy.Stretched })
        }
        if (record.available()) {
            LabelButton("try", (): void => { tryIt(record.name) })
        }
    }
}

@memo
function VersionRow(checkpoint: Checkpoint, currentVersion: MutableState<int>, onPick: (checkpoint: Checkpoint) => void): void {
    const showing = checkpoint.version === currentVersion.value
    Container({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        backgroundColor: showing ? COLOR_ACCENT.withAlpha(40) : COLOR_CARD,
        corners: roundedCorners(12),
        stroke: stroke(1, showing ? COLOR_ACCENT : COLOR_TRACK),
        padding: indents(12),
        // The list is the history, and tapping a version is how it is reverted to:
        // a rejected one has nothing to run, so it is not a target.
        onClick: (): void => {
            if (checkpoint.usable()) {
                onPick(checkpoint)
            }
        },
    }) {
        Row({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Wrapped, contentGap: 10, contentAlignment: Alignment.StartCenter }) {
            Chip(`v${checkpoint.version}`, showing ? COLOR_ACCENT : COLOR_PANEL,
                showing ? COLOR_ON_ACCENT : COLOR_HINT)
            Column({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Wrapped, contentGap: 3 }) {
                Text(checkpoint.label(), { fontSize: 13, color: COLOR_TEXT, oneline: true })
                Text(checkpoint.status, {
                    fontSize: 11,
                    color: checkpoint.usable() ? COLOR_HINT : COLOR_FAULT,
                    oneline: false,
                    widthPolicy: SizePolicy.Stretched,
                })
            }
            if (showing) {
                Chip("showing", COLOR_ACCENT, COLOR_ON_ACCENT)
            } else if (checkpoint.usable()) {
                Chip("tap to revert", COLOR_PANEL, COLOR_HINT)
            }
        }
    }
}

export function main(): void {
    const headless = isHeadless()
    const options: ApplicationOptions = {
        appTitle: "Evolving App",
        bundleName: "com.arkui3.playground",
        // Phone-shaped, because the generated screens are: the deal-ui renderer
        // lays out against a form factor, not against whatever the window happens
        // to be. Full screen is asked for on top of this (see FullScreenRequest),
        // which on a phone is the same size and on the desktop is the display's.
        frameWidth: 420,
        frameHeight: 860,
        undecorated: true,
        transparent: true,
        resizable: false,
        headless: headless,
        enableDebug: true,
        maxIterations: headless ? 20 : undefined,
        graspUrl: (app: ApplicationContext): string | undefined => getGraspProxyEnv(),

        onDeinitApp: (app: ApplicationContext): void => {
            Libc.exit(0)
        },
    }
    RunApplication(@memo (context: ApplicationContext): void => {
        Playground(context.appName)
    }, options)
}
