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

// Generic renderer: parses a `.dealui` file and renders it through the
// interpreter. The default (gallery) runs against an interactive state so the
// buttons visibly mutate it; any other file renders against an empty state with
// a console-logging dispatch. A phone/tablet/foldable form-factor switch (SVG
// icons, like the chat app) sits in a bar separated from the rendered surface,
// with the Save/Load pair beside it: Save writes the current source into the
// app's storage directory, Load lists what is there and renders the one picked
// (the chat app's chat-storage pattern).
//
//   ARKTSX_ARGUMENTS="/path/to/view.dealui [rootViewName]" npm run run:demo
//   DEAL_UI_SOURCE=/path/to/view.dealui npm run run:demo

import { memo } from 'arkui.incremental.runtime.annotations'
import { MutableState, RepeatByArray, remember, rememberMutableState } from 'arkui.incremental.runtime'
import {
    Alignment,
    AmbientContext,
    AmbientTheme,
    AmbientWindow,
    ApplicationContext,
    ApplicationOptions,
    Color,
    Column,
    Container,
    HorizontalGlue,
    ImageByPathSVG,
    Layer,
    OnKeyDown,
    OnPointerDown,
    OnPointerScroll,
    OrderType,
    Orientation,
    PaletteModel,
    ProgressBar,
    RoundedCorners,
    Row,
    RunApplication,
    ScrollBar,
    ScrollBarDisplayMode,
    Scrollable,
    ScrollableColumn,
    SizePolicy,
    SvgIcons,
    Text,
    TextCommitReason,
    TextStyle,
    TextField,
    TextFieldState,
    getGraspProxyEnv,
    indents,
    rememberPersistentState,
    rememberScrollAdapter,
    rememberTextFieldState,
    roundedCorners,
    shadowBlur,
    stroke,
} from "arktsx.ui"
import { FontStyle, Key, KeyboardEvent, MouseEventButton, Platform, Point, PointerEvent } from "arktsx.graphics"
import { Process, readFileSync } from "arktsx.io"
import { Libc } from "arktsx.libc"
import {
    DealUiSurface,
    DealUiRuntime,
    provideDealUiRuntime,
    buildBuiltinRegistry,
    Value,
    ActionDispatcher,
    CheckSeverity,
    ViewProgram,
    applyViewAction,
    checkViewProgram,
    initialStateFrom,
    parseDealUi,
} from "../lib/index"
import { AestheticProfileId, JudgementReport, repairPrompt } from "arktsx.aesthetics"
import { getDefaultFastModel } from "arktsx.llm"
import { ViewLogic } from "../lib/index"
import { AestheticsPanel, measureAesthetics } from "./aesthetics"
import { generateDealui, suggestAppIdea, SourceCheck } from "./dealui-generate"
import { improveDealui, reviewGeneratedProgram, findingsToCritique, ReviewFinding } from "./program-review"
import { DealUiStorage, ScreenSummary } from "./dealui-storage"

const DEFAULT_SOURCE = "examples/museum/gallery.dealui"

// Shared with the aesthetics panel: one palette for every overlay in the player.
const COLOR_TEXT: Color = Color.create(0x2C3E50)
const COLOR_HINT: Color = Color.create(0x7F8C8D)
const COLOR_GOOD: Color = Color.create(0x27AE60)
const COLOR_BAD: Color = Color.create(0xC0392B)
const COLOR_TRACK: Color = Color.create(0xE5E8E8)
const COLOR_TAB_TRACK: Color = Color.create(0x1B2631)
const COLOR_PANEL_BG: Color = Color.create(0xF4F6F7)
// The Improve action takes the theme's own primary, so it reads as the smart
// action beside Generate's green.
const COLOR_IMPROVE: Color = Color.create(0x007DFF)

/** How much of the streaming reply the preview shows: the tail, not the whole
 *  document, so re-laying it out on every chunk stays cheap. */
const PREVIEW_CHARS: int = 4000
/** Fewest characters of growth worth another re-layout of the preview. */
const PREVIEW_STEP: int = 256
/** How much growth between progress lines in the log. */
const PREVIEW_LOG_STEP: int = 2000

/** Marks a render that succeeded, so the status line can be coloured. */
const RENDER_OK_PREFIX: string = "Rendered "

/**
 * Width of the source box's scrollbar. The OHOS theme draws it 4px wide, which is
 * right for a phone and unhittable with a mouse; 12 is the desktop convention.
 */
const SCROLLBAR_WIDTH: int = 12

function sourcePath(argv: string[]): string {
    if (argv.length > 0 && argv[0].length > 0) {
        return argv[0]
    }
    const fromEnv = Process.current().getEnv("DEAL_UI_SOURCE")
    if (fromEnv.length > 0) {
        return fromEnv
    }
    return DEFAULT_SOURCE
}

function lastViewName(program: ViewProgram): string {
    if (program.views.length === 0) {
        return ""
    }
    // Root views are conventionally the last declaration in the file.
    return program.views[program.views.length - 1].name
}

function rootName(argv: string[], program: ViewProgram): string {
    if (argv.length > 1 && argv[1].length > 0) {
        return argv[1]
    }
    return lastViewName(program)
}

function hasExplicitSource(argv: string[]): boolean {
    return (argv.length > 0 && argv[0].length > 0) ||
        Process.current().getEnv("DEAL_UI_SOURCE").length > 0
}

function isHeadless(): boolean {
    return Process.current().getEnv("HEADLESS") === "1"
}

// Vision-judge wiring defaults: the ~/deepseek-nn.sh export surface
// (ANTHROPIC_*) first, then the aesthetics-native AESTHETICS_VISION_* vars.
function visionModelEnv(): string {
    const explicit = Process.current().getEnv("AESTHETICS_VISION_MODEL")
    if (explicit.length > 0) {
        return explicit
    }
    // The proxy's vision-capable judge. GLM-5.3 drops image content on the
    // /v1/messages route (it saw a URL, not pixels); deepseek-flash reads the
    // image. ANTHROPIC_MODEL is Claude Code's text model, not a vision judge.
    return "UIF/deepseek-flash"
}

function visionKeyEnv(): string {
    const anthropic = Process.current().getEnv("ANTHROPIC_AUTH_TOKEN")
    if (anthropic.length > 0) {
        return anthropic
    }
    return Process.current().getEnv("AESTHETICS_VISION_API_KEY")
}

// Text model that writes views. Not ANTHROPIC_MODEL: that is Claude Code's own
// model, and the view writer wants a cheap fast one.
function textModelEnv(): string {
    const explicit = Process.current().getEnv("DEAL_UI_TEXT_MODEL")
    if (explicit.length > 0) {
        return explicit
    }
    return "UIF/deepseek-flash"
}

function visionEndpointEnv(): string {
    const anthropic = Process.current().getEnv("ANTHROPIC_BASE_URL")
    if (anthropic.length > 0) {
        return anthropic
    }
    return Process.current().getEnv("AESTHETICS_VISION_ENDPOINT")
}

// --- Form-factor switch (mirrors the chat app: SVG icons in circular buttons) ---

const PHONE_ICON = 'M100 21C113.255 21 124 31.7452 124 45V129L123.992 129.619C123.664 142.588 113.048 153 100 153H74L73.3809 152.992C60.6179 152.669 50.331 142.382 50.0078 129.619L50 129V45C50 31.9522 60.4122 21.3362 73.3809 21.0078L74 21H100ZM74 37C69.5817 37 66 40.5817 66 45V129C66 133.418 69.5817 137 74 137H100C104.418 137 108 133.418 108 129V45C108 40.5817 104.418 37 100 37H74ZM92 43C96.4183 43 100 46.5817 100 51C100 55.4183 96.4183 59 92 59H82C77.5817 59 74 55.4183 74 51C74 46.5817 77.5817 43 82 43H92Z'

const TABLET_ICON = 'M150.619 21.0078C163.588 21.3362 174 31.9522 174 45V129L173.992 129.619C173.664 142.588 163.048 153 150 153H24C10.9522 153 0.336212 142.588 0.0078125 129.619L0 129V45C3.80542e-07 31.9522 10.4122 21.3362 23.3809 21.0078L24 21H150L150.619 21.0078ZM24 37C19.5817 37 16 40.5817 16 45V129C16 133.418 19.5817 137 24 137H150C154.418 137 158 133.418 158 129V45C158 40.5817 154.418 37 150 37H24ZM87 43C91.4183 43 95 46.5817 95 51C95 55.4183 91.4183 59 87 59C82.5817 59 79 55.4183 79 51C79 46.5817 82.5817 43 87 43Z'

const FOLDABLE_ICON = 'M133 21C146.255 21 157 31.7452 157 45V129L156.992 129.619C156.669 142.382 146.382 152.669 133.619 152.992L133 153H41L40.3809 152.992C27.6179 152.669 17.331 142.382 17.0078 129.619L17 129V45C17 31.7452 27.7452 21 41 21H133ZM41 37C36.5817 37 33 40.5817 33 45V129C33 133.418 36.5817 137 41 137H79C79 132.582 82.5817 129 87 129C91.4183 129 95 132.582 95 137H133C137.418 137 141 133.418 141 129V45C141 40.5817 137.418 37 133 37H95C95 41.4183 91.4183 45 87 45C82.5817 45 79 41.4183 79 37H41ZM127 43C131.418 43 135 46.5817 135 51C135 55.4183 131.418 59 127 59C122.582 59 119 55.4183 119 51C119 46.5817 122.582 43 127 43Z'

class FrameSize {
    readonly width: int
    readonly height: int

    constructor(width: int, height: int) {
        this.width = width
        this.height = height
    }
}

class FormFactor {
    static readonly PHONE: string = 'phone'
    static readonly FOLDABLE: string = 'foldable'
    static readonly TABLET: string = 'tablet'

    static size(formFactor: string): FrameSize {
        if (formFactor === FormFactor.TABLET) {
            return new FrameSize(1500, 1000)
        }
        if (formFactor === FormFactor.FOLDABLE) {
            return new FrameSize(870, 950)
        }
        return new FrameSize(440, 950)
    }
}

@memo
function FormFactorButton(formFactor: string, activeFormFactor: string, onSelect: (event: PointerEvent) => void): void {
    Container({
        backgroundColor: activeFormFactor === formFactor
            ? AmbientTheme().colors.base.primary.withAlpha(40)
            : Color.Transparent,
        width: 32,
        height: 32,
        alignment: Alignment.Center,
        corners: RoundedCorners.Circle,
        onClick: onSelect,
    }) {
        if (formFactor === FormFactor.PHONE) {
            ImageByPathSVG(PHONE_ICON, {
                foreground: Color.rgb(130, 130, 140),
                width: 12,
                height: 12,
            })
        } else if (formFactor === FormFactor.TABLET) {
            ImageByPathSVG(TABLET_ICON, {
                foreground: Color.rgb(130, 130, 140),
                width: 16,
                height: 16,
            })
        } else {
            ImageByPathSVG(FOLDABLE_ICON, {
                foreground: Color.rgb(130, 130, 140),
                width: 12,
                height: 12,
            })
        }
    }
}

@memo
function PowerButton(): void {
    const application = AmbientContext()
    Container({
        backgroundColor: AmbientTheme().colors.background.surface,
        width: 32,
        height: 32,
        alignment: Alignment.Center,
        corners: RoundedCorners.Circle,
        stroke: stroke(1, AmbientTheme().colors.foreground.level4),
        onClick: (): void => {
            application.requestExit()
        },
    }) {
        ImageByPathSVG(SvgIcons.Power, {
            foreground: AmbientTheme().colors.base.error,
            width: 16,
            height: 16,
        })
    }
}

@memo
function ThemeButton(dark: MutableState<boolean>): void {
    Container({
        backgroundColor: Color.Transparent,
        width: 32,
        height: 32,
        alignment: Alignment.Center,
        corners: RoundedCorners.Circle,
        onClick: (): void => {
            dark.value = !dark.value
        },
    }) {
        ImageByPathSVG(dark.value ? SvgIcons.Sun : SvgIcons.Moon, {
            foreground: Color.rgb(130, 130, 140),
            width: 16,
            height: 16,
        })
    }
}

@memo
function MeasureButton(onMeasure: (event: PointerEvent) => void): void {
    Container({
        backgroundColor: Color.Transparent,
        width: 32,
        height: 32,
        alignment: Alignment.Center,
        corners: RoundedCorners.Circle,
        onClick: onMeasure,
    }) {
        ImageByPathSVG(SvgIcons.Star, {
            foreground: Color.rgb(130, 130, 140),
            width: 15,
            height: 15,
        })
    }
}

/** A 32pt circular icon button for the top bar, beside the form-factor switch. */
@memo
function BarIcon(icon: string, onClick: (event: PointerEvent) => void): void {
    Container({
        backgroundColor: Color.Transparent,
        width: 32,
        height: 32,
        alignment: Alignment.Center,
        corners: RoundedCorners.Circle,
        onClick: onClick,
    }) {
        ImageByPathSVG(icon, { foreground: Color.rgb(130, 130, 140), width: 16, height: 16 })
    }
}

@memo
function FormFactorBar(
    active: MutableState<string>,
    dark: MutableState<boolean>,
    editing: MutableState<boolean>,
    onMeasure: (event: PointerEvent) => void,
    onSave: (event: PointerEvent) => void,
    onLoad: (event: PointerEvent) => void
): void {
    const window = AmbientWindow()
    Container({
        widthPolicy: SizePolicy.Stretched,
        height: 48,
        alignment: Alignment.CenterTop,
        backgroundColor: dark.value ? Color.rgb(26, 28, 30) : Color.White,
        shadow: shadowBlur(new Point(0, 2), 8, Color.rgb(0, 0, 0).withAlpha(20)),
    }) {
        // Transparent layer behind the buttons: drags the undecorated window
        // on empty bar areas, while the buttons on top keep their own clicks.
        Container({
            backgroundColor: Color.Transparent,
            sizePolicy: SizePolicy.Stretched,
        }) {
            OnPointerDown((event: PointerEvent): void => {
                if (event.button === MouseEventButton.ButtonLeft) {
                    window.startInteractiveMove()
                }
            })
        }
        Row({
            contentGap: 4,
            padding: indents(30, 8, 30, 8),
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Wrapped,
        }) {
            FormFactorButton(FormFactor.PHONE, active.value, (): void => {
                active.value = FormFactor.PHONE
                const size = FormFactor.size(FormFactor.PHONE)
                window.resizeFrame(size.width, size.height)
            })
            FormFactorButton(FormFactor.FOLDABLE, active.value, (): void => {
                active.value = FormFactor.FOLDABLE
                const size = FormFactor.size(FormFactor.FOLDABLE)
                window.resizeFrame(size.width, size.height)
            })
            FormFactorButton(FormFactor.TABLET, active.value, (): void => {
                active.value = FormFactor.TABLET
                const size = FormFactor.size(FormFactor.TABLET)
                window.resizeFrame(size.width, size.height)
            })
            Container({
                backgroundColor: editing.value
                    ? AmbientTheme().colors.base.primary.withAlpha(40)
                    : Color.Transparent,
                width: 32,
                height: 32,
                alignment: Alignment.Center,
                corners: RoundedCorners.Circle,
                onClick: (): void => {
                    editing.value = !editing.value
                },
            }) {
                ImageByPathSVG(SvgIcons.Mirror, {
                    foreground: Color.rgb(130, 130, 140),
                    width: 14,
                    height: 14,
                })
            }
            HorizontalGlue()
            BarIcon(SvgIcons.Save, onSave)
            BarIcon(SvgIcons.Load, onLoad)
            MeasureButton(onMeasure)
            ThemeButton(dark)
            if (!Platform.isMobile()) {
                PowerButton()
            }
        }
    }
}

// --- Live code editor (edit the .dealui source and re-render in place) ---

@memo
function EditorPanel(
    editorState: TextFieldState,
    program: MutableState<ViewProgram>,
    rootViewName: MutableState<string>,
    error: MutableState<string>,
    editing: MutableState<boolean>,
    state: MutableState<Value>,
    logicState: MutableState<ViewLogic>,
    findings: MutableState<ReviewFinding[]>,
    idea: MutableState<string>,
    textModel: MutableState<string>,
    textApiKey: MutableState<string>,
    textEndpoint: MutableState<string>,
    render: (source: string) => boolean,
    measure: (withRemote: boolean,
        onReport: (report: JudgementReport | undefined, message: string) => void) => void,
    aestheticReport: MutableState<JudgementReport | undefined>
): void {
    const translucent = rememberMutableState<boolean>(false)
    const generating = rememberMutableState<boolean>(false)
    // The streamed source is shown from here, never written into the editor on
    // every chunk: the field is focused while generating, and repeated writes
    // race its own edit handling and interleave the text. One write at the end.
    const streamed = rememberMutableState<string>("")
    const context = AmbientContext()
    const ideaField = rememberTextFieldState(idea.value)
    const sourceScroll = rememberScrollAdapter()
    const suggesting = rememberMutableState<boolean>(false)
    const improving = rememberMutableState<boolean>(false)
    // The two readings the rewrite waits for, and how many are still out.
    const sourceCritique = rememberMutableState<string>("")
    const renderCritique = rememberMutableState<string>("")
    const partsPending = rememberMutableState<int>(0)

    // The parser is the oracle the repair loop consults: it returns "" when the
    // generated file is acceptable, and the parser's own message otherwise.
    const checkSource: SourceCheck = remember(() => (source: string): string => {
        try {
            const next = parseDealUi(source)
            if (next.views.length === 0) {
                return "No view declarations were found in the file."
            }
            return ""
        } catch (e) {
            return e.message
        }
    })

    // Repairs the faults found in the view, streaming like a generation and going
    // through the same parse door — a fix that does not parse is handed back
    // rather than rendered.
    //
    // Two readings of the same view run in parallel and the rewrite waits for
    // both, because they fail in different ways and neither sees the other's
    // faults. The review reads the source; the measurement reads the screen it
    // actually renders — the tree geometry, the pixels, and a vision model
    // looking at the picture. A layout that never settles is clean in the source
    // and obvious on the screen, so a source-only Improve reports "already ok"
    // about a screen that is visibly broken.
    const improve = (_event: PointerEvent): void => {
        if (generating.value || improving.value) {
            return
        }
        improving.value = true
        streamed.value = ""
        error.value = ""
        sourceCritique.value = ""
        renderCritique.value = ""
        // The editor is a modal Layer: left open, the measurement photographs the
        // overlay instead of the screen.
        editing.value = false
        partsPending.value = 2
        console.log("[deal-ui] improve: reviewing the source and measuring the render")

        const whenBothIn = (): void => {
            partsPending.value = partsPending.value - 1
            if (partsPending.value > 0) {
                return
            }
            const critique = sourceCritique.value + renderCritique.value
            if (critique.length === 0) {
                improving.value = false
                editing.value = true
                error.value = "Nothing to improve: neither the source review nor the measurement found a fault."
                return
            }
            console.log("[deal-ui] improve: critique\n" + critique)
            editing.value = true
            improveDealui(
                context,
                textModel.value.length > 0 ? textModel.value : getDefaultFastModel(),
                textApiKey.value.length > 0 ? textApiKey.value : visionKeyEnv(),
                textEndpoint.value.length > 0 ? textEndpoint.value : visionEndpointEnv(),
                ideaField.text,
                editorState.text,
                critique,
                (soFar: string): void => {
                    streamed.value = soFar.length > PREVIEW_CHARS
                        ? soFar.substring(0, PREVIEW_CHARS)
                        : soFar
                },
                checkSource,
                (source: string): void => {
                    improving.value = false
                    console.log("[deal-ui] improve: done, " + source.length.toString() + " chars\n" + source)
                    if (render(source)) {
                        editing.value = false
                    }
                },
                (message: string): void => {
                    improving.value = false
                    console.error("[deal-ui] improve failed: " + message)
                    error.value = message
                })
        }

        reviewGeneratedProgram(
            context,
            textModel.value.length > 0 ? textModel.value : getDefaultFastModel(),
            textApiKey.value.length > 0 ? textApiKey.value : visionKeyEnv(),
            textEndpoint.value.length > 0 ? textEndpoint.value : visionEndpointEnv(),
            ideaField.text,
            editorState.text,
            (found: ReviewFinding[]): void => {
                sourceCritique.value = findingsToCritique(found)
                console.log("[deal-ui] improve: source review gave " + found.length.toString() + " finding(s)")
                whenBothIn()
            },
            (message: string): void => {
                // A reading that fails is not a reading that found nothing: the
                // other one still gets to speak.
                console.error("[deal-ui] improve: source review failed: " + message)
                whenBothIn()
            })

        measure(true, (report: JudgementReport | undefined, message: string): void => {
            if (report !== undefined) {
                renderCritique.value = repairPrompt(report)
                console.log("[deal-ui] improve: the measurement gave composite=" +
                    report.composite.toString() + " violations=" + report.violations.length.toString() +
                    " judgeFindings=" + report.judgeFindings.length.toString())
            } else {
                console.error("[deal-ui] improve: measurement failed: " + message)
            }
            whenBothIn()
        })
    }

    // Tab (or the lightning button) in the prompt: complete what is typed, or
    // offer a whole idea when the field is empty.
    const fillIdea = (): void => {
        if (suggesting.value) {
            return
        }
        suggesting.value = true
        error.value = ""
        suggestAppIdea(
            context,
            textModel.value.length > 0 ? textModel.value : getDefaultFastModel(),
            textApiKey.value.length > 0 ? textApiKey.value : visionKeyEnv(),
            textEndpoint.value.length > 0 ? textEndpoint.value : visionEndpointEnv(),
            ideaField.text,
            (ideaText: string): void => {
                ideaField.text = ideaText
                // A programmatic write leaves the caret at the start, so the field
                // does not scroll and the end of the idea is cut off. Parking the
                // caret at the end scrolls it into view.
                ideaField.moveToPosition(ideaText.length)
                idea.value = ideaText
                suggesting.value = false
            },
            (message: string): void => {
                error.value = message
                suggesting.value = false
            })
    }

    const generate = (): void => {
        if (generating.value) {
            return
        }
        generating.value = true
        streamed.value = ""
        error.value = ""
        console.log("[deal-ui] generate: model=" + textModel.value + " idea=" + ideaField.text)
        generateDealui(
            context,
            textModel.value.length > 0 ? textModel.value : getDefaultFastModel(),
            textApiKey.value.length > 0 ? textApiKey.value : visionKeyEnv(),
            textEndpoint.value.length > 0 ? textEndpoint.value : visionEndpointEnv(),
            ideaField.text,
            streamPreview(streamed, "generate"),
            checkSource,
            (source: string): void => {
                generating.value = false
                console.log("[deal-ui] generate: done, " + source.length.toString() + " chars\n" + source)
                // Close the editor once the screen actually rendered: the point of
                // generating is to see it, and the overlay hides it. On a parse
                // failure stay open, so the error is visible and fixable.
                if (render(source)) {
                    editing.value = false
                }
            },
            (message: string): void => {
                generating.value = false
                console.error("[deal-ui] generate failed: " + message)
                error.value = message
            })
    }

    Layer({ modal: true, orderType: OrderType.OnTop }) {
        Container({
            sizePolicy: SizePolicy.Stretched,
            backgroundColor: Color.Transparent,
            padding: indents(14),
        }) {
            Column({
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Stretched,
                backgroundColor: translucent.value ? Color.White.withAlpha(220) : COLOR_PANEL_BG,
                corners: roundedCorners(16),
                padding: indents(16),
                contentGap: 10,
            }) {
                // --- header ---
                // Title and the icons only: a second text block here competes for
                // width and pushes the trailing icons off the edge, which is how
                // the close button became unreachable.
                Row({ heightPolicy: SizePolicy.Wrapped, contentGap: 10, contentAlignment: Alignment.StartCenter }) {
                    Text("DEAL UI source", { fontSize: 20, fontStyle: FontStyle.BOLD, color: COLOR_TEXT })
                    HorizontalGlue()
                    EditorIcon(SvgIcons.Copy, "Copy source", (): void => {
                        context.copyToClipboard(editorState.text).catch((e: Error): void => {
                            console.error("[deal-ui] copy failed: " + e.message)
                        })
                    })
                    EditorIcon(SvgIcons.Paste, "Paste source", (): void => {
                        context.getClipboardText().then((text: string): void => {
                            editorState.text = text
                        }).catch((e: Error): void => {
                            console.error("[deal-ui] paste failed: " + e.message)
                        })
                    })
                    EditorIcon(SvgIcons.Eye, "Toggle translucency", (): void => {
                        translucent.value = !translucent.value
                    })
                    EditorIcon(SvgIcons.CloseButton, "Close editor", (): void => {
                        editing.value = false
                    })
                }
                // Tab belongs to the prompt, not to focus traversal: the field
                // itself never sees it, so it is caught here and completes the idea.
                OnKeyDown((event: KeyboardEvent): void => {
                    if (event.key === Key.Tab) {
                        // Consume it: an unconsumed Tab moves focus on, and the
                        // widgets it lands on activate — which ran a generate and
                        // a measure off a single keypress.
                        event.consume()
                        fillIdea()
                    }
                })

                // --- source box: read-only while streaming, editable otherwise ---
                Container({
                    widthPolicy: SizePolicy.Stretched,
                    heightPolicy: SizePolicy.Stretched,
                    color: Color.White,
                    corners: roundedCorners(8),
                    stroke: stroke(1, COLOR_TRACK),
                    padding: indents(10, 8),
                }) {
                    if (generating.value || improving.value) {
                        Column({
                            widthPolicy: SizePolicy.Stretched,
                            heightPolicy: SizePolicy.Stretched,
                            contentGap: 8,
                            contentAlignment: Alignment.StartTop,
                        }) {
                            ProgressBar(0, { indeterminate: true, height: 4, progressColor: COLOR_GOOD, trackColor: COLOR_TRACK })
                            Text((improving.value ? "Improving the view… " : "Writing the view… ") + streamed.value.length.toString() + " chars",
                                { fontSize: 13, color: COLOR_TEXT })
                            // The whole document so far, not a tail: you are watching
                            // the file being written. It lives in the scroll container
                            // so the growing text is bounded rather than re-measuring
                            // the whole panel.
                            Scrollable(sourceScroll, {
                                orientation: Orientation.Vertical,
                                heightPolicy: SizePolicy.Stretched,
                                widthPolicy: SizePolicy.Stretched,
                                contentAlignment: Alignment.StartTop,
                            }) {
                                Text(streamed.value, { fontSize: 12, color: COLOR_TEXT, oneline: false, widthPolicy: SizePolicy.Stretched })
                            }
                        }
                    } else {
                        // The field reports its content height, so it has to live in a
                        // scroll container: given a fixed box it never settles and the
                        // frame loop spins (passes=N drawn=false) until it crashes.
                        Scrollable(sourceScroll, {
                            orientation: Orientation.Vertical,
                            heightPolicy: SizePolicy.Stretched,
                            widthPolicy: SizePolicy.Stretched,
                            contentAlignment: Alignment.StartTop,
                        }) {
                            TextField(editorState, {
                                multiline: true,
                                copyable: true,
                                pasteable: true,
                                fontSize: 13,
                                placeholderText: "Paste DEAL UI view code, or describe an app below",
                                widthSpec: "100%",
                            })
                        }
                        // A multiline field claims the drag gesture for text
                        // selection, so the container underneath never sees it and
                        // the source cannot be scrolled by hand. The bar drives the
                        // same adapter directly, which is the one gesture the field
                        // does not take.
                        // This bar is the only gesture that scrolls the source box:
                        // a multiline field claims the drag for text selection, so
                        // the field cannot pass one on. That makes the bar *the*
                        // affordance, and the theme's 4px is not a target anyone can
                        // hit with a mouse.
                        ScrollBar(sourceScroll, Orientation.Vertical, {
                            displayMode: ScrollBarDisplayMode.On,
                            width: SCROLLBAR_WIDTH,
                        })
                        // The wheel drives the same adapter the bar above drives, so the
                        // two cannot disagree about where the source box is, and one
                        // notch is exactly `scrollBy`'s delta. The wheel is the one
                        // gesture the multiline field does not claim for selection, so
                        // unlike a drag it reaches this container at all.
                        OnPointerScroll((event: PointerEvent): void => {
                            sourceScroll.scrollBy(event.deltaY.toFloat())
                        })
                    }
                }

                // --- the idea: a row so the "surprise me" button sits with it ---
                Row({ heightPolicy: SizePolicy.Wrapped, contentGap: 8, contentAlignment: Alignment.StartCenter }) {
                    TextField(ideaField, {
                    placeholderText: "Describe an app — e.g. a coffee order tracker",
                    fontSize: 13,
                    widthPolicy: SizePolicy.Stretched,
                    height: 40,
                    color: Color.White,
                    corners: roundedCorners(8),
                    stroke: stroke(1, COLOR_TRACK),
                    padding: indents(10, 0),
                    placeholderTextStyle: { foreground: COLOR_HINT } as TextStyle,
                        // Enter generates; nothing else does. The field used to
                        // take no commit at all, for two reasons that the reason
                        // answers: writing a suggested idea into the field is a
                        // programmatic assignment and commits nothing, so it
                        // cannot raise itself again — and leaving the field is a
                        // commit too, which is exactly the work-nobody-asked-for
                        // that the old comment was right to refuse. Tab stays on
                        // the panel; Enter is the one gesture this field owns.
                        onValueCommitted: (_value: string, reason: TextCommitReason): void => {
                            if (reason === TextCommitReason.OnEnter) {
                                generate()
                            }
                        },
                    })
                    EditorIcon(SvgIcons.LightningBolt, "Suggest an idea", fillIdea)
                }

                // --- actions side by side: write a new view, or render the current one ---
                Row({ heightPolicy: SizePolicy.Wrapped, contentGap: 10, contentAlignment: Alignment.StartCenter }) {
                    Row({
                        widthPolicy: SizePolicy.Stretched,
                        flowWeight: 1,
                        height: 40,
                        contentAlignment: Alignment.Center,
                        backgroundColor: generating.value ? COLOR_TRACK : COLOR_GOOD,
                        corners: roundedCorners(8),
                        onClick: () => generate(),
                    }) {
                        Text(generating.value ? "Writing…" : "Generate",
                            { fontSize: 14, fontStyle: FontStyle.BOLD, color: generating.value ? COLOR_HINT : Color.White })
                    }
                    Row({
                        widthPolicy: SizePolicy.Stretched,
                        flowWeight: 1,
                        height: 40,
                        contentAlignment: Alignment.Center,
                        backgroundColor: (improving.value || generating.value) ? COLOR_TRACK : COLOR_IMPROVE,
                        corners: roundedCorners(8),
                        onClick: improve,
                    }) {
                        Text(improving.value
                                ? "Improving…"
                                : improveLabel(improveFaultCount(findings.value, aestheticReport.value)),
                            { fontSize: 14, fontStyle: FontStyle.BOLD, color: improving.value ? COLOR_HINT : Color.White })
                    }
                    Row({
                        widthPolicy: SizePolicy.Stretched,
                        flowWeight: 1,
                        height: 40,
                        contentAlignment: Alignment.Center,
                        backgroundColor: COLOR_TAB_TRACK,
                        corners: roundedCorners(8),
                        onClick: (): void => { render(editorState.text) },
                    }) {
                        Text("Render", { fontSize: 14, fontStyle: FontStyle.BOLD, color: Color.White })
                    }
                }

                // Success and failure read differently: a green line naming what
                // rendered, a red one naming why it did not.
                Text(error.value, {
                    fontSize: 12,
                    color: error.value.startsWith(RENDER_OK_PREFIX) ? COLOR_GOOD : COLOR_BAD,
                    oneline: false,
                })
            }
        }
    }
}

/**
 * Every fault the button knows about: the source review's, plus — once a screen
 * has been measured — the ones the measurement found in the tree, the pixels and
 * the vision judge's reading of the picture. Counting only the source review is
 * what makes the button read "Improve" on a screen that is visibly broken.
 */
function improveFaultCount(findings: ReviewFinding[], report: JudgementReport | undefined): int {
    let total = findings.length
    if (report !== undefined) {
        total += report.violations.length + report.judgeFindings.length
    }
    return total
}

function improveLabel(count: int): string {
    return count > 0 ? "Improve (" + count.toString() + ")" : "Improve"
}

/** A 32pt circular icon button for the editor header. */
@memo
function EditorIcon(icon: string, label: string, onClick: () => void): void {
    Container({
        backgroundColor: Color.Transparent,
        width: 32,
        height: 32,
        alignment: Alignment.Center,
        corners: RoundedCorners.Circle,
        onClick: () => onClick(),
    }) {
        ImageByPathSVG(icon, { foreground: COLOR_TEXT, width: 17, height: 17 })
    }
}

/**
 * One saved screen's row: when it was saved and what is in it, with the delete
 * button on the row — the chat app's history row, for a `.dealui` file.
 */
@memo
function ScreenRow(screen: ScreenSummary, onOpen: (filename: string) => void, onDelete: (filename: string) => void): void {
    Row({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        contentGap: 12,
        contentAlignment: Alignment.StartCenter,
        padding: indents(10),
        corners: roundedCorners(8),
        backgroundColor: Color.White,
        onClick: (event: PointerEvent): void => {
            onOpen(screen.filename)
            // A click bubbles to the ancestors it was hit through, so a handler
            // must consume it or a nested control answers the same click too.
            // Without this the delete button below both removed the file and
            // loaded it — the row reported "Load failed: cannot stat" for a
            // screen it had itself just deleted. The chat app's history rows
            // consume for the same reason (chat/lib/main.ets).
            event.consume()
        },
    }) {
        Column({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Wrapped, contentGap: 2 }) {
            Text(formatDate(screen.timestamp) + "  ·  " + screen.viewCount.toString() + " view(s), " +
                screen.charCount.toString() + " chars",
                { fontSize: 12, color: COLOR_HINT, oneline: true })
            Text(screen.rootView.length > 0 ? screen.rootView : "(no views)",
                { fontSize: 14, fontStyle: FontStyle.BOLD, color: COLOR_TEXT, oneline: true })
        }
        Container({
            backgroundColor: Color.Transparent,
            width: 32,
            height: 32,
            alignment: Alignment.Center,
            corners: RoundedCorners.Circle,
            onClick: (event: PointerEvent): void => {
                onDelete(screen.filename)
                event.consume()
            },
        }) {
            ImageByPathSVG(SvgIcons.Delete, { foreground: COLOR_TEXT, width: 16, height: 16 })
        }
    }
}

/**
 * The Load overlay: what Save has written, newest first. Modelled on the chat
 * app's history panel — a row per save, a delete button on the row, and an empty
 * state that says so rather than drawing nothing.
 */
@memo
function ScreensPanel(storage: DealUiStorage, show: MutableState<boolean>, error: MutableState<string>, onOpen: (filename: string) => void): void {
    const refreshKey = rememberMutableState<int>(0)
    // The directory is re-read on every pass, keyed on the counter: a deleted
    // row has to leave the list, and a list read once at open would still show it.
    const _ = refreshKey.value
    const screens = storage.listScreens()
    const onDelete = (filename: string): void => {
        if (!storage.deleteScreen(filename)) {
            error.value = "Could not delete " + filename + " — the file is still there."
            return
        }
        refreshKey.value = refreshKey.value + 1
    }

    Layer({ modal: true, orderType: OrderType.OnTop }) {
        Container({
            sizePolicy: SizePolicy.Stretched,
            backgroundColor: Color.Transparent,
            corners: roundedCorners(36),
            clippable: true,
            padding: indents(14),
        }) {
            Column({
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Stretched,
                backgroundColor: COLOR_PANEL_BG,
                corners: roundedCorners(16),
                padding: indents(16),
                contentGap: 10,
            }) {
                Row({ heightPolicy: SizePolicy.Wrapped, contentGap: 10, contentAlignment: Alignment.StartCenter }) {
                    Text("Saved screens", { fontSize: 20, fontStyle: FontStyle.BOLD, color: COLOR_TEXT })
                    // The directory is named on screen: these are ordinary files,
                    // and the point of the panel is to make them findable.
                    Text(storage.directory(), {
                        fontSize: 11,
                        color: COLOR_HINT,
                        oneline: true,
                        widthPolicy: SizePolicy.Stretched,
                    })
                    EditorIcon(SvgIcons.CloseButton, "Close saved screens", (): void => { show.value = false })
                }
                if (screens.length === 0) {
                    Text("Nothing saved yet — Save writes the current source into the directory above.",
                        { fontSize: 13, color: COLOR_HINT, oneline: false })
                }
                ScrollableColumn({
                    widthPolicy: SizePolicy.Stretched,
                    heightPolicy: SizePolicy.Stretched,
                    contentGap: 6,
                }) {
                    RepeatByArray<ScreenSummary>(
                        screens,
                        (screen: ScreenSummary, index: int): int => index,
                        (screen: ScreenSummary, index: int): void => {
                            ScreenRow(screen, onOpen, onDelete)
                        })
                }
            }
        }
    }
}

/** A save's date, as the chat app's history rows write it. */
function formatDate(timestamp: double): string {
    const s = new Date(timestamp.toLong()).toString()
    const gmtIdx = s.indexOf(" GMT")
    return gmtIdx >= 0 ? s.substring(0, gmtIdx) : s
}

// --- Gallery state (interactive default) ---

function galleryState(): Value {
    const first = Value.ofObject()
    first.set("id", Value.ofInt(1))
    first.set("title", Value.ofString("Winter"))
    const second = Value.ofObject()
    second.set("id", Value.ofInt(2))
    second.set("title", Value.ofString("Still Life"))
    const items = Value.ofArray()
    items.push(first)
    items.push(second)

    const state = Value.ofObject()
    state.set("title", Value.ofString("Gallery"))
    state.set("count", Value.ofInt(2))
    state.set("expanded", Value.ofBool(false))
    state.set("items", items)
    return state
}

function cloneState(source: Value): Value {
    const copy = Value.ofObject()
    source.fields.forEach((value: Value, key: string): void => {
        copy.set(key, value)
    })
    return copy
}

function galleryDispatch(state: MutableState<Value>): ActionDispatcher {
    return (name: string, fields: Value): void => {
        const next = cloneState(state.value)
        if (name === "SetTitle") {
            const value = fields.get("value")
            next.set("title", value ?? Value.ofString(""))
        } else if (name === "ToggleDetails") {
            const expanded = next.get("expanded")
            next.set("expanded", Value.ofBool(expanded === undefined ? true : !expanded.asBool()))
        } else if (name === "IncrementRequested") {
            const count = next.get("count")
            const currentCount: long = count === undefined ? 0 : count.longValue
            next.set("count", Value.ofInt(currentCount + 1))
        }
        state.value = next
    }
}

/**
 * A progress sink for the streaming preview. Two things make it worth a helper.
 * Every assignment re-lays-out the whole text block, so updates are throttled to
 * one per [PREVIEW_STEP] characters of growth — the model emits a chunk per token,
 * and re-shaping a growing document at that rate is what makes the frame loop
 * crawl. And the tail is what a reader wants, the newest text; showing the head
 * pinned the preview to the start of the document. [label] turns on a progress
 * line every [PREVIEW_LOG_STEP] characters; "" turns it off.
 */
function streamPreview(sink: MutableState<string>, label: string): (soFar: string) => void {
    let shown = -1
    let logged = 0
    return (soFar: string): void => {
        if (shown >= 0 && soFar.length - shown < PREVIEW_STEP) {
            return
        }
        shown = soFar.length
        sink.value = soFar.length > PREVIEW_CHARS
            ? soFar.substring(soFar.length - PREVIEW_CHARS)
            : soFar
        if (label.length > 0 && soFar.length - logged >= PREVIEW_LOG_STEP) {
            logged = soFar.length
            console.log("[deal-ui] " + label + ": " + soFar.length.toString() + " chars")
        }
    }
}

@memo
function DealUiDemo(
    initialSource: string,
    initialFault: string,
    initialAppName: string,
    program: MutableState<ViewProgram>,
    rootViewName: MutableState<string>,
    state: MutableState<Value>,
    logicState: MutableState<ViewLogic>,
    dispatch: ActionDispatcher
): void {
    const app = AmbientContext()
    // The palette model the improvement mode seeds from: Expressive by default,
    // because its secondary/tertiary rotate away from the seed hue instead of
    // tinting it. The Aesthetics settings switch it per session.
    const paletteModel = rememberMutableState<PaletteModel>(PaletteModel.M3Expressive)
    const runtime = remember(() => new DealUiRuntime(state, dispatch, buildBuiltinRegistry(), paletteModel))
    const activeFormFactor = rememberMutableState<string>(FormFactor.PHONE)
    const dark = rememberMutableState<boolean>(false)
    // A fault from startup opens the editor, exactly as a failed Render does: a
    // file that does not parse is what the editor is for.
    const editing = rememberMutableState<boolean>(initialFault.length > 0)
    const error = rememberMutableState<string>(initialFault.length > 0 ? "Parse error: " + initialFault : "")
    const editorState = rememberTextFieldState(initialSource)

    const showAesthetics = rememberMutableState<boolean>(false)
    const aestheticReport = rememberMutableState<JudgementReport | undefined>(undefined)
    const aestheticError = rememberMutableState<string>("")
    const measuringAesthetics = rememberMutableState<boolean>(false)
    const judgingRemote = rememberMutableState<boolean>(false)
    const runL2 = rememberMutableState<boolean>(false)
    const measureEpoch = rememberMutableState<int>(0)
    const aestheticModel = rememberPersistentState<string>("dealUiVisionModelV2", visionModelEnv())
    // Persisted empty, resolved from the environment at use: storing an
    // operator's token on disk because it happened to be in the environment is
    // not something to do on their behalf.
    const aestheticApiKey = rememberPersistentState<string>("dealUiVisionApiKey", "")
    const aestheticEndpoint = rememberPersistentState<string>("dealUiVisionEndpoint", visionEndpointEnv())
    const aestheticProfile = rememberMutableState<AestheticProfileId>(AestheticProfileId.CN)
    // The view writer's idea box and model wiring (its own endpoint, so it can
    // point at a different provider than the judge).
    const reviewFindings = rememberMutableState<ReviewFinding[]>([])
    const generateIdea = rememberMutableState<string>("")
    const textModel = rememberPersistentState<string>("dealUiTextModelV2", textModelEnv())
    const textApiKey = rememberPersistentState<string>("dealUiTextApiKey", "")
    const textEndpoint = rememberPersistentState<string>("dealUiTextEndpoint", visionEndpointEnv())
    // Tab selection lives here, not in the panel: the panel unmounts while the
    // remote judge captures the frame, and an in-panel state would reset to L0
    // so the finished verdict would never be on screen.
    const aestheticTab = rememberMutableState<int>(0)

    const showScreens = rememberMutableState<boolean>(false)
    // Saved screens live under the app's storage directory, named by the app's
    // own identity — the chat app's arrangement exactly (chat/lib/chat-storage.ets
    // takes `appContext.appName` the same way). The name is passed in rather than
    // read from the ambient context so the directory a save lands in is decided
    // where the app is configured, next to the bundle name that fixes it on
    // Android.
    const storage = remember(() => new DealUiStorage(initialAppName))

    // Renders a source file: parses it, takes its logic with it, checks what it
    // resolved, and reports all of it in the status line. Returns whether it
    // rendered, so a caller can keep the editor open on failure — closing it
    // would hide the parse error that explains why. It lives here rather than in
    // the editor because Load renders a saved file from the bar, with the editor
    // closed.
    const render: (source: string) => boolean = remember(() => (source: string): boolean => {
        editorState.text = source
        try {
            const next = parseDealUi(source)
            if (next.views.length === 0) {
                error.value = "No views found"
                return false
            }
            // The view's own logic travels with it: without this a rendered file
            // whose buttons name actions would still be inert. The parser read it
            // out of the file's own state/update blocks.
            const logic = next.logic
            logicState.value = logic
            if (logic.initial.length > 0) {
                state.value = initialStateFrom(logic)
            }
            const root = lastViewName(next)
            program.value = next
            rootViewName.value = root
            // Report what actually happened, not silence: "did not render" with no
            // message is the worst of both. The root view is named because a file
            // may parse and still root at a view that is not the one wanted.
            // Semantic checks sit beside the parse, not inside it: the file can be
            // perfectly valid and still have a button wired to nothing.
            const checks = checkViewProgram(next)
            let faults = 0
            for (let i = 0; i < checks.length; i++) {
                const finding = checks[i]
                if (finding.severity === CheckSeverity.ERROR) {
                    faults++
                }
                const line = (finding.severity === CheckSeverity.ERROR ? "error: " : "warning: ") + finding.message
                console.log("[deal-ui] check: " + line)
            }
            const summary = RENDER_OK_PREFIX + next.views.length.toString() + " view(s), root \"" + root +
                "\", " + logic.actions.size.toString() + " action(s)" +
                (faults > 0 ? " — " + faults.toString() + " semantic error(s)" : "")
            error.value = summary
            // The judged review runs alongside, on the same rendered file: the
            // mechanical checks have already had their say about structure.
            reviewGeneratedProgram(
                app,
                textModel.value.length > 0 ? textModel.value : getDefaultFastModel(),
                textApiKey.value.length > 0 ? textApiKey.value : visionKeyEnv(),
                textEndpoint.value.length > 0 ? textEndpoint.value : visionEndpointEnv(),
                generateIdea.value,
                source,
                (found: ReviewFinding[]): void => {
                    reviewFindings.value = found
                    if (found.length === 0) {
                        console.log("[deal-ui] review: no findings")
                        return
                    }
                    let errors = 0
                    for (let i = 0; i < found.length; i++) {
                        if (found[i].severity === "error") {
                            errors++
                        }
                        console.log("[deal-ui] review: " + found[i].severity + ": " + found[i].message)
                    }
                    error.value = summary + " — review: " + errors.toString() + " error(s), " +
                        (found.length - errors).toString() + " warning(s)"
                },
                (message: string): void => {
                    console.error("[deal-ui] review failed: " + message)
                })
            return true
        } catch (e) {
            error.value = "Render failed — parse error: " + e.message
            console.error("[deal-ui] render: failed — " + e.message)
            return false
        }
    })

    // Save/Load act on the source the editor holds, whether or not it is open:
    // every render writes its file into the editor's text, so there is always a
    // current source to save.
    const saveScreen = (_event: PointerEvent): void => {
        const filename = storage.saveScreen(editorState.text)
        if (filename.length === 0) {
            error.value = "Save failed: nothing to save, or " + storage.directory() + " is not writable."
            editing.value = true
            return
        }
        console.log("[deal-ui] saved " + storage.directory() + "/" + filename)
        // The editor's status line is the only visible one in the app, so a save
        // made with the editor closed is left to the log and the Load list.
        if (editing.value) {
            error.value = "Saved " + filename
        }
    }

    const showSavedScreens = (_event: PointerEvent): void => {
        showScreens.value = true
    }

    // A loaded screen goes through the same door a generated one takes, so it
    // comes back with its logic. A file that no longer parses opens the editor:
    // the message explaining why has nowhere else to be seen.
    const openScreen = (filename: string): void => {
        showScreens.value = false
        let source = ""
        try {
            source = storage.loadScreen(filename)
        } catch (e) {
            error.value = "Load failed: " + e.message
            editing.value = true
            return
        }
        if (!render(source)) {
            editing.value = true
        }
    }

    // `onReport` runs after the flags are cleared, so a caller may start another
    // measure from it — the Improve flow reuses the report it just took.
    const runMeasure = remember(() => (withRemote: boolean,
        onReport?: (report: JudgementReport | undefined, message: string) => void): void => {
        if (measuringAesthetics.value || judgingRemote.value) {
            return // a measure is already in flight; avoid re-entrant loops
        }
        // Empty persisted fields fall back to the environment so the judge
        // still wires up when ~/deepseek-nn.sh is sourced but storage is stale.
        const model = aestheticModel.value.length > 0 ? aestheticModel.value : visionModelEnv()
        const apiKey = aestheticApiKey.value.length > 0 ? aestheticApiKey.value : visionKeyEnv()
        const endpoint = aestheticEndpoint.value.length > 0 ? aestheticEndpoint.value : visionEndpointEnv()
        const epoch = measureEpoch.value + 1
        measureEpoch.value = epoch
        aestheticError.value = ""
        if (withRemote) {
            judgingRemote.value = true
            showAesthetics.value = false // hide the dialogue so the judge captures only the deal-ui surface
        } else {
            measuringAesthetics.value = true
        }
        measureAesthetics(
            app,
            aestheticProfile.value,
            model,
            apiKey,
            endpoint,
            runL2.value,
            withRemote,
            (): void => { showAesthetics.value = true },
            (next: JudgementReport | undefined, message: string): void => {
                if (epoch !== measureEpoch.value) {
                    return // superseded by a cancel or a newer measure
                }
                measuringAesthetics.value = false
                judgingRemote.value = false
                aestheticReport.value = next
                aestheticError.value = message
                if (next !== undefined) {
                    console.log("[deal-ui] aesthetics composite=" + next.composite.toString() +
                        " profile=" + next.profile +
                        " findings=" + next.judgeFindings.length.toString() +
                        " l3=" + (next.layers.get("l3") ?? "-") +
                        " summary=" + next.judgeSummary)
                } else if (message.length > 0) {
                    console.log("[deal-ui] aesthetics error: " + message)
                }
                if (onReport !== undefined) {
                    onReport(next, message)
                }
            })
    })

    const onMeasure = remember(() => (_event: PointerEvent): void => { runMeasure(false) })

    const onJudgeRemote = remember(() => (): void => {
        if (judgingRemote.value) {
            return
        }
        const report = aestheticReport.value
        if (report !== undefined && report.layers.get("l3") === "ran") {
            return
        }
        runMeasure(true)
    })

    const onCancelAesthetics = remember(() => (_event: PointerEvent): void => {
        measureEpoch.value = measureEpoch.value + 1
        measuringAesthetics.value = false
        judgingRemote.value = false
    })

    Container({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
        color: Color.Black,
        corners: RoundedCorners.dp(36),
        stroke: stroke(6, Color.Black),
        alignment: Alignment.CenterTop,
        clippable: true,
    }) {
        Column({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Stretched }) {
            FormFactorBar(activeFormFactor, dark, editing, onMeasure, saveScreen, showSavedScreens)
            if (editing.value) {
                EditorPanel(editorState, program, rootViewName, error, editing,
                    state, logicState, reviewFindings, generateIdea, textModel, textApiKey, textEndpoint,
                    render, runMeasure, aestheticReport)
            }
            if (showScreens.value) {
                ScreensPanel(storage, showScreens, error, openScreen)
            }
            provideDealUiRuntime(runtime) {
                DealUiSurface(program.value, rootViewName.value, dark.value)
            }
            if (showAesthetics.value) {
                AestheticsPanel(
                    aestheticReport,
                    aestheticError,
                    measuringAesthetics,
                    judgingRemote,
                    runL2,
                    aestheticModel,
                    aestheticApiKey,
                    aestheticEndpoint,
                    aestheticProfile,
                    textModel,
                    textEndpoint,
                    paletteModel,
                    showAesthetics,
                    aestheticTab,
                    onMeasure,
                    onJudgeRemote,
                    onCancelAesthetics)
            }
        }
    }
}

export function main(): void {
    const argv = Process.current().getArgv()
    const explicit = hasExplicitSource(argv)
    const source = readFileSync(sourcePath(argv))
    // A source that does not parse must not take the app down with it. The file is
    // what the editor should open on, and the message explaining the fault is only
    // of use inside a running app; an exception out of main() shows neither. The
    // fault travels to the demo, which reports it the way a failed Render does.
    let initialProgram: ViewProgram = new ViewProgram()
    let initialFault = ""
    try {
        initialProgram = parseDealUi(source)
    } catch (invalid) {
        initialFault = invalid.message
        console.error("[deal-ui] startup: the source does not parse — " + initialFault)
    }
    const initialView = rootName(argv, initialProgram)
    // A file with logic runs against the state it declares; the built-in gallery
    // example keeps its hand-written state and dispatcher.
    const hasLogic = initialProgram.logic.initial.length > 0
    const initial = explicit
        ? (hasLogic ? initialStateFrom(initialProgram.logic) : Value.ofObject())
        : galleryState()

    const phone = FormFactor.size(FormFactor.PHONE)
    const headless = isHeadless()
    const options: ApplicationOptions = {
        appTitle: "Deal UI Renderer",
        // Android's scoped storage puts an app's files under
        // Android/data/<bundleName>, so the title alone is not an identity there —
        // the same reason the chat app sets `com.arkui3.chat`. Elsewhere
        // (desktop, OpenHarmony, iOS) getStorageDirectory keys off the title or
        // ignores the name entirely, so this changes nothing for them.
        bundleName: "com.arkui3.dealui",
        frameWidth: phone.width,
        frameHeight: phone.height,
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
        const state = rememberMutableState<Value>(initial)
        const logicState = rememberMutableState<ViewLogic>(initialProgram.logic)
        // The dispatcher must consult the *current* logic, not the file the app
        // started with: a generated view replaces the program at runtime, and a
        // decision taken at startup would leave its actions inert.
        const gallery = galleryDispatch(state)
        const dispatch: ActionDispatcher = (name: string, fields: Value): void => {
            if (logicState.value.actions.size > 0) {
                state.value = applyViewAction(logicState.value, state.value, name, fields)
                return
            }
            if (explicit) {
                console.log("[deal-ui] action (no logic) " + name)
                return
            }
            gallery(name, fields)
        }
        const program = rememberMutableState<ViewProgram>(initialProgram)
        const rootView = rememberMutableState<string>(initialView)
        DealUiDemo(source, initialFault, context.appName, program, rootView, state, logicState, dispatch)
    }, options)
}
