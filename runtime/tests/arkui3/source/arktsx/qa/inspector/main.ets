/*
 * Copyright (c) 2022-2026 Huawei Device Co., Ltd.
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

// QA Inspector — a standalone DevTools-style remote UI inspector.
//
// Left: node tree rebuilt from the target's versioned semantics dump —
//        collapsible (▸/▾ caret per node with children).
// Right: screenshot pane — the target's live frame (grasp `screenshot` tool,
//        JPEG base64 decoded into a painter) with a highlight box plus an
//        arrow for the selected node's bounds (the box alone gets lost over
//        a busy frame); clicking the surface injects a click at the
//        mapped target coordinates through the grasp viewer channel.
// Bottom right: selected node details (testId, type, text, bounds, flags).
//
// Channel: the grasp server's viewer WebSocket `ws://host:port/view/<device>/ws`
// (see channel.ets). The inspector deliberately does NOT pass graspUrl to
// RunApplication — it must inspect a target app, not register itself as a
// device. The toolbar takes the server URL at runtime ("host:port" or
// "name@host:port") and lists registered devices as chips — the same
// `list_devices` call the grasp CLI's `list` command makes. Launch-time
// GRASP_PROXY still works (it prefills and auto-connects; QA_INSPECT_TARGET
// overrides its device name).

import { memo } from 'arkui.incremental.runtime.annotations'
import { MutableState, periodicAnimation, remember, rememberAnimatedState, rememberDisposable, rememberMutableState, RepeatByArray } from 'arkui.incremental.runtime'
import {
    ApplicationContext,
    Button,
    Color,
    Column,
    Component,
    Container,
    ComponentBoundsChangedEvent,
    ComponentEvent,
    IconByPathSVG,
    ImageCore,
    ImageFit,
    ImagePainter,
    OnPointerDown,
    OnPointerDrag,
    Orientation,
    PointerEvent,
    Row,
    RunApplication,
    Scrollable,
    ScrollableFlowStyle,
    ScrollBar,
    ScrollBarDisplayMode,
    SizePolicy,
    SvgIcons,
    Text,
    TextAlignment,
    TextCommitReason,
    TextField,
    UseComponentInfo,
    UseStyle,
    UseTestId,
    getGraspProxyEnv,
    GraphStyle,
    GraphWidget,
    SeriesData,
    indents,
    rememberScrollAdapter,
    rememberTextFieldState,
    stroke,
    translateAt,
    withOrientation,
} from "arktsx.ui"
import { Cursor } from "arktsx.graphics"
import { Process } from "arktsx.io"
import { Libc } from "arktsx.libc"
import { InspectorChannel } from "./channel"
import { FIXTURE_DUMP, InspectorConnection, InspectorModel, InspectorNode, inspectorNodeKey } from "./model"

// ---------------------------------------------------------------------------
// palette
// ---------------------------------------------------------------------------

/** Prefill for the toolbar's URL field when GRASP_PROXY is absent.
    (GRASP_PROXY itself wins over this when set.) */
const DEFAULT_GRASP_URL: string = "localhost:4001"

const COLOR_ROOT: Color = Color.rgb(24, 26, 32)
const COLOR_PANEL: Color = Color.rgb(30, 33, 41)
const COLOR_PANEL_EDGE: Color = Color.rgb(51, 56, 68)
const COLOR_TEXT: Color = Color.rgb(222, 226, 234)
const COLOR_TEXT_DIM: Color = Color.rgb(142, 148, 160)
const COLOR_ROW_SELECTED: Color = Color.rgb(43, 76, 124)
const COLOR_TEXT_SELECTED: Color = Color.rgb(255, 255, 255)
const COLOR_SURFACE: Color = Color.rgb(17, 19, 25)
const COLOR_HIGHLIGHT_FILL: Color = Color.rgba(80, 160, 255, 56)
const COLOR_HIGHLIGHT_EDGE: Color = Color.rgba(80, 160, 255, 235)
const COLOR_OK: Color = Color.rgb(96, 200, 125)
const COLOR_WARN: Color = Color.rgb(228, 178, 77)
const COLOR_ERR: Color = Color.rgb(228, 104, 94)
const COLOR_IDLE: Color = Color.rgb(120, 126, 138)

const TREE_INDENT_STEP: int = 14

// ---------------------------------------------------------------------------
// entry point
// ---------------------------------------------------------------------------

export function main(): void {
    Libc.initCrashHandlers()
    RunApplication(InspectorApp, {
        appTitle: "QA Inspector",
        frameWidth: 1280,
        frameHeight: 880,
        // QA_INSPECTOR_HEADLESS=1 runs offscreen (no window needed — lets the
        // inspector be driven by qa/CI on a headless box, and inspected by
        // another inspector; screenshots still come from the renderer).
        headless: envFlag("QA_INSPECTOR_HEADLESS"),
        // Bound only the headless (CI-driven) run; the interactive inspector
        // must not self-exit once the sync loop has burned through the budget.
        maxIterations: envFlag("QA_INSPECTOR_HEADLESS") ? 100000 : undefined,
        // The inspector deliberately does not register as a device — except
        // when debugging itself with qa: set QA_INSPECTOR_GRASP=<device>@host:port
        // and it registers under that name while still inspecting the
        // GRASP_PROXY target (qa query / qa_run / screenshot then see it).
        graspUrl: inspectorSelfGraspUrl(),
    })
    // The close button tears down cleanly (window removed → requestExit →
    // dispose → appLoop returns) but non-daemon worker threads (Dispatcher
    // EAWorker, the viewer-WS reader) keep the process alive as a zombie
    // afterwards — reproduced 2026-08-30: "event loop done" logged, process
    // still running. The inspector is a tool with nothing to flush, so exit
    // hard once the UI is done (ProcessManager().exit is the qa CLI's proven
    // exit path; Libc has no exit binding).
    new StdProcess.ProcessManager().exit(0)
}

function envFlag(name: string): boolean {
    return Process.current().getEnv(name) === "1"
}

function inspectorSelfGraspUrl(): string | undefined {
    const self = Process.current().getEnv("QA_INSPECTOR_GRASP")
    return self.length > 0 ? self : undefined
}

// ---------------------------------------------------------------------------
// app shell
// ---------------------------------------------------------------------------

@memo
function InspectorApp(context: ApplicationContext): void {
    // Fixture dump first so the shell is fully populated in offline mode.
    const model = remember((): InspectorModel => {
        const m = new InspectorModel(context.getDispatcher())
        m.applyDump(FIXTURE_DUMP)
        return m
    })
    const channel = rememberDisposable(
        (): InspectorChannel => createInspectorChannel(model, context),
        (c: InspectorChannel | undefined): void => {
            if (c !== undefined) {
                c.close()
            }
        }
    )

    Column({
        widthSpec: "100%",
        heightSpec: "100%",
        backgroundColor: COLOR_ROOT,
        onAppear: (e: ComponentEvent): void => {
            startInspector(channel)
        },
    }) {
        Toolbar(model, channel, getGraspProxyEnv() ?? DEFAULT_GRASP_URL)
        Row({
            widthSpec: "100%",
            heightPolicy: SizePolicy.Stretched,
        }) {
            TreePane(model)
            TreeDivider(model.treeWidth, 200)
            Column({
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Stretched,
            }) {
                ScreenshotPane(model, channel)
                InspectorTabs(model, channel)
            }
        }
    }
}

function createInspectorChannel(model: InspectorModel, context: ApplicationContext): InspectorChannel {
    const channel = InspectorChannel.offline(model, context.getDispatcher(), context.getHttpClient())
    const proxyEnv = getGraspProxyEnv()
    if (proxyEnv === undefined) {
        console.log("[QA-INSPECTOR] GRASP_PROXY not set — offline fixture mode")
        return channel
    }
    if (!channel.applyServerUrl(proxyEnv)) {
        console.log(`[QA-INSPECTOR] cannot parse GRASP_PROXY "${proxyEnv}" — offline fixture mode`)
        return channel
    }
    // The device name in GRASP_PROXY is the app being inspected, not us.
    channel.preferDevice(Process.current().getEnv("QA_INSPECT_TARGET"))
    // Our OWN registration name (QA_INSPECTOR_GRASP device part; the runtime
    // default is "inspector") — pickDevice() skips it when auto-picking, so a
    // plain Connect lands on the inspected app instead of our own chrome tree.
    const self = inspectorSelfGraspUrl()
    if (self !== undefined) {
        const at = self.indexOf("@")
        channel.setOwnName(at > 0 ? self.substring(0, at) : self)
    }
    return channel
}

function startInspector(channel: InspectorChannel): void {
    // startup() is a no-op on the unconfigured offline channel, so the status
    // line keeps its hint until the user presses Connect.
    channel.startup().catch((e: Error): void => {
        console.log(`[QA-INSPECTOR] initial connect failed: ${e.message}`)
    })
}

// ---------------------------------------------------------------------------
// toolbar
// ---------------------------------------------------------------------------

@memo
function Toolbar(model: InspectorModel, channel: InspectorChannel, initialUrl: string): void {
    const urlState = rememberTextFieldState(initialUrl)
    Column({
        widthSpec: "100%",
        heightPolicy: SizePolicy.Wrapped,
        backgroundColor: COLOR_PANEL,
    }) {
        Row({
            widthSpec: "100%",
            // Wrapped, not the flow default: without an explicit policy this row
            // takes a stretched half of the window and centers its content
            // mid-band (the "empty header" bug).
            heightPolicy: SizePolicy.Wrapped,
            padding: indents(10, 10, 10, 0),
            contentGap: 12,
        }) {
            Text("QA Inspector", { fontSize: 16, textColor: COLOR_TEXT })
            ConnectionBadge(model.connection.value)
            Text(toolbarStatus(model.statusText.value, model.targetDevice.value), {
                fontSize: 12,
                textColor: COLOR_TEXT_DIM,
            }, () => {
                UseTestId("inspector-status")
            })
            Button({
                text: "Refresh",
                onClick: (): void => {
                    channel.requestScreen()
                    channel.requestScreenshot()
                    channel.requestPerf()
                },
            }, () => {
                UseTestId("inspector-refresh")
            })
            Button({
                text: "Reconnect",
                onClick: (): void => {
                    channel.reconnect().then((): void => {
                        channel.requestScreen()
                        channel.requestScreenshot()
                        channel.requestPerf()
                    }).catch((e: Error): void => {
                        // The status line keeps showing the old connection —
                        // log the cause so the failure is diagnosable.
                        console.log(`[QA-INSPECTOR] reconnect failed: ${e.message}`)
                    })
                },
            }, () => {
                UseTestId("inspector-reconnect")
            })
        }
        Row({
            widthSpec: "100%",
            heightPolicy: SizePolicy.Wrapped,
            padding: indents(10, 2, 10, 10),
            contentGap: 8,
        }) {
            TextField(urlState, {
                placeholderText: "target@host:port",
                width: 300,
                fontSize: 12,
                // The TextField theme defaults to a black foreground —
                // invisible on this dark panel.
                textColor: COLOR_TEXT,
                backgroundColor: COLOR_SURFACE,
                // Enter connects. The commit callback also fires on focus
                // loss — connecting then would hijack a half-edited URL.
                onValueCommitted: (text: string, reason: TextCommitReason): void => {
                    console.log(`[QA-INSPECTOR] url commit: "${text}" reason=${
                        reason === TextCommitReason.OnEnter ? "enter" : "other"}`)
                    if (reason === TextCommitReason.OnEnter) {
                        channel.connectToServer(text)
                    }
                },
            })
            Button({
                text: "Connect",
                onClick: (): void => {
                    channel.connectToServer(urlState.text)
                },
            }, () => {
                UseTestId("inspector-connect")
            })
            DeviceChips(model, channel)
        }
    }
}

/** One chip per device the server lists; the current target is marked. */
@memo
function DeviceChips(model: InspectorModel, channel: InspectorChannel): void {
    const devices = model.devices.value
    if (devices.length === 0) {
        return
    }
    RepeatByArray(
        devices,
        // Device lists are small; the index is a stable key within one listing.
        (device: string, index: int): int => index,
        (device: string, _index: int): void => {
            DeviceChip(device, model, channel)
        }
    )
}

@memo
function DeviceChip(name: string, model: InspectorModel, channel: InspectorChannel): void {
    // TreeRow pattern: Component carries the click, and the label gets the
    // selected flag as a FORMAL param — a Button options literal fed from a
    // state read inside this repeat-closure child froze its text (the marker
    // never followed targetDevice), the same capture-tracking gap that
    // froze TreeRowLabel before the helper split.
    Component({
        widthPolicy: SizePolicy.Wrapped,
        heightPolicy: SizePolicy.Wrapped,
        backgroundColor: model.targetDevice.value === name ? COLOR_ROW_SELECTED : COLOR_PANEL,
        stroke: stroke(1, COLOR_PANEL_EDGE),
        onClick: (_event: PointerEvent): void => {
            channel.selectDevice(name)
        },
    }) {
        DeviceChipLabel(name, model.targetDevice.value === name)
    }
}

@memo
function DeviceChipLabel(name: string, selected: boolean): void {
    Text(selected ? `▸ ${name}` : name, {
        fontSize: 12,
        textColor: selected ? COLOR_TEXT_SELECTED : COLOR_TEXT,
        padding: indents(10, 6, 10, 6),
    })
}

function toolbarStatus(status: string, device: string): string {
    return device.length > 0 ? `${status} — device "${device}"` : status
}

@memo
function ConnectionBadge(connection: InspectorConnection): void {
    Text(connectionLabel(connection), {
        fontSize: 11,
        textColor: connectionColor(connection),
        padding: indents(6, 2, 6, 2),
    })
}

function connectionLabel(connection: InspectorConnection): string {
    if (connection === InspectorConnection.Live) {
        return "LIVE"
    }
    if (connection === InspectorConnection.Connecting) {
        return "CONNECTING"
    }
    if (connection === InspectorConnection.Failed) {
        return "FAILED"
    }
    return "OFFLINE"
}

function connectionColor(connection: InspectorConnection): Color {
    if (connection === InspectorConnection.Live) {
        return COLOR_OK
    }
    if (connection === InspectorConnection.Connecting) {
        return COLOR_WARN
    }
    if (connection === InspectorConnection.Failed) {
        return COLOR_ERR
    }
    return COLOR_IDLE
}

// ---------------------------------------------------------------------------
// node tree (left pane)
// ---------------------------------------------------------------------------

@memo
function TreePane(model: InspectorModel): void {
    // Width comes from the model so the drag divider resizes the pane live;
    // reading it here subscribes this scope and re-runs it on every drag tick
    // (remembered adapters survive the re-run, so scroll position is kept).
    Column({
        width: model.treeWidth.value,
        heightPolicy: SizePolicy.Stretched,
        backgroundColor: COLOR_PANEL,
        stroke: stroke(1, COLOR_PANEL_EDGE),
    }) {
        PaneHeader("NODE TREE", `${model.nodeCount.value} nodes · schema v${model.schemaVersion.value}`, "inspector-tree-header")
        // The adapter is created here rather than inside ScrollableColumn
        // (which hides its own) so the ScrollBar sibling binds to the same
        // scroll state — the lazyScroll demo's pattern. Scrollable + ScrollBar
        // must share an overlay Container: as direct children of a Column FLOW
        // both stretch over the main axis, and the ScrollBar was silently
        // awarded HALF the pane (the "empty space below the tree" bug — the
        // dump showed Scrollable 320x367 in a 766px pane).
        const adapter = rememberScrollAdapter()
        const scrollStyle: ScrollableFlowStyle = {
            widthSpec: "100%",
            heightSpec: "100%",
        }
        Container({
            widthSpec: "100%",
            heightPolicy: SizePolicy.Stretched,
        }) {
            const hAdapter = rememberScrollAdapter()
            Scrollable(adapter, withOrientation(Orientation.Vertical, scrollStyle), () => {
                // Horizontal scroll for deep rows: rows are content-width
                // (Wrapped) inside this nested Scrollable, whose main axis is
                // unbounded, so depth indentation plus long labels extend
                // past the pane and scroll (wheel/swipe) instead of being
                // truncated away. Orientation has no Both member, hence the
                // nesting rather than one bidirectional scroll.
                Scrollable(hAdapter, withOrientation(Orientation.Horizontal, {
                    widthSpec: "100%",
                    heightPolicy: SizePolicy.Wrapped,
                }), () => {
                    // The root read MUST live in this innermost closure: a
                    // node captured from an outer scope does not invalidate
                    // on dump swaps (the memo capture-tracking gap TreeRow's
                    // comment describes) — with the read one closure out, the
                    // tree froze on the first dump and never refreshed.
                    const root = model.root.value
                    if (root !== undefined) {
                        // @SuppressWarnings("redundant-non-null-assertion")
                        TreeNodeView(root!, model)
                    } else {
                        Text("no dump loaded", { fontSize: 12, textColor: COLOR_TEXT_DIM })
                    }
                })
            })
            // ScrollBar positions itself via UseScrollBarLayout; displayMode On
            // keeps it permanently visible (Auto hides after 2s — pointless on
            // desktop). The default thumb is black at 31% alpha — designed for
            // light surfaces and literally invisible on this dark panel, so the
            // thumb gets an explicit light gray.
            ScrollBar(adapter, Orientation.Vertical, {
                displayMode: ScrollBarDisplayMode.On,
                thumbStyle: {
                    backgroundColor: Color.gray(200).withAlpha(90),
                },
            })
        }
    }
}

const TREE_DIVIDER_WIDTH: int = 5

/** Drag handle between the tree pane and the right panes — a2ui-browser's
    DraggableDivider pattern: OnPointerDown captures the pointer x, each
    OnPointerDrag applies the delta to `treeWidth` (clamped at `minWidth` so
    the tree cannot be dragged shut). Pointer coords are window-absolute
    (see PointerEvent docs), but only the delta matters here. */
@memo
function TreeDivider(treeWidth: MutableState<int>, minWidth: int): void {
    const dragStart = rememberMutableState<int>(0)
    const dragStarted = rememberMutableState<boolean>(false)
    Column({
        width: TREE_DIVIDER_WIDTH,
        heightPolicy: SizePolicy.Stretched,
        backgroundColor: COLOR_PANEL_EDGE,
    }) {
        UseStyle({ cursor: Cursor.ResizeX })
        OnPointerDown((e: PointerEvent): void => {
            dragStart.value = e.x
            dragStarted.value = true
        })
        OnPointerDrag((e: PointerEvent): void => {
            if (!dragStarted.value) {
                return
            }
            const next: int = treeWidth.value + (e.x - dragStart.value)
            if (next >= minWidth) {
                treeWidth.value = next
                dragStart.value = e.x
            }
        })
    }
}

@memo
function PaneHeader(title: string, subtitle: string, testId: string = ""): void {
    Row({
        widthSpec: "100%",
        // Wrapped like the toolbar: a bare Row in a Column flow otherwise
        // stretches to a share of the pane and centers its text mid-gap.
        heightPolicy: SizePolicy.Wrapped,
        padding: indents(10, 8, 10, 8),
        contentGap: 8,
    }) {
        Text(title, { fontSize: 11, textColor: COLOR_TEXT })
        Text(subtitle, { fontSize: 11, textColor: COLOR_TEXT_DIM }, testId.length > 0 ? () => {
            UseTestId(testId)
        } : undefined)
    }
}

@memo
function TreeNodeView(node: InspectorNode, model: InspectorModel): void {
    // The wrapper must stay: each recursion level puts its own RepeatByArray
    // behind a component boundary (a repeat emitting straight into another
    // repeat's scope crashes the runtime). Its height must be explicit
    // Wrapped, though — the flow default mis-measures at depth (h < the 24px
    // row) and deep rows visually collide.
    Column({
        // Content width (not "100%"): inside the horizontal Scrollable the
        // tree must take the width of its WIDEST row so deep indentation and
        // long labels overflow the pane and scroll instead of being clipped.
        widthPolicy: SizePolicy.Wrapped,
        // Wrapped, not the flow default: bare nested Columns mis-measure at
        // depth (h < the 24px row) and deep rows visually collide.
        heightPolicy: SizePolicy.Wrapped,
    }) {
        TreeRow(node, model.selected.value === node, model)
        // Collapsed subtrees skip the repeat entirely; the isCollapsed read
        // here subscribes this scope, so a toggle re-runs it and the Repeat
        // (de)attaches. Keys are fingerprints, so collapsed state survives
        // dump refreshes of the same tree.
        if (node.children.length === 0 || !model.isCollapsed(inspectorNodeKey(node))) {
            RepeatByArray(
                node.children,
                // CallsiteID is int-based; within one dump the children array is
                // immutable, so the index is a stable identity key (gaze does the same).
                (child: InspectorNode, index: int): int => index,
                (child: InspectorNode, _index: int): void => {
                    TreeNodeView(child, model)
                }
            )
        }
    }
}

@memo
function TreeRow(node: InspectorNode, selected: boolean, model: InspectorModel): void {
    // A plain Component carries the click (style-level onClick — Text has no
    // click handling). The label must come from a @memo helper taking the
    // node as a FORMAL param: a Text reading a captured node inside a
    // wrapper's content closure freezes its string on dump swaps (memo
    // capture-tracking gap), while formal params invalidate correctly.
    Component({
        // Wrapped: the row is as wide as its content so it can exceed the
        // pane and scroll horizontally (selection highlight follows suit).
        widthPolicy: SizePolicy.Wrapped,
        heightPolicy: SizePolicy.Wrapped,
        backgroundColor: selected ? COLOR_ROW_SELECTED : COLOR_PANEL,
        onClick: (_event: PointerEvent): void => {
            model.select(node)
        },
    }) {
        UseTestId(`node-${inspectorNodeKey(node)}`)
        TreeCaret(node.children.length > 0, model.isCollapsed(inspectorNodeKey(node)), node, model)
        TreeRowLabel(node, selected)
    }
}

/** Collapse toggle for nodes with children — an absolutely-positioned click
    target sitting in the row's indent gutter (left of the label, which is
    padded past it). The collapsed flag rides as a FORMAL param (the reliable
    invalidation channel inside repeat children — see TreeRowLabel); TreeRow
    computes it from the model and re-invokes on every toggle. */
@memo
function TreeCaret(hasChildren: boolean, collapsed: boolean, node: InspectorNode, model: InspectorModel): void {
    if (!hasChildren) {
        return
    }
    Component({
        x: (6 + node.depth * TREE_INDENT_STEP).toDouble(),
        y: 2,
        width: 16,
        height: 18,
        onClick: (_event: PointerEvent): void => {
            model.toggleCollapsed(inspectorNodeKey(node))
        },
    }) {
        Text(collapsed ? "▸" : "▾", {
            fontSize: 11,
            textColor: COLOR_TEXT_DIM,
        })
    }
}

@memo
function TreeRowLabel(node: InspectorNode, selected: boolean): void {
    const summary = node.summary
    Text(treeRowLabel(summary.type, summary.text), {
        fontSize: 13,
        textColor: treeRowColor(selected, summary.clickable),
        // 22 = the caret gutter (caret x offset 6 + width 16); leaves keep
        // it too so sibling labels align whether or not they can collapse.
        padding: indents(22 + node.depth * TREE_INDENT_STEP, 3, 8, 3),
    })
}

function treeRowLabel(type: string, text: string): string {
    if (text.length === 0) {
        return type
    }
    return `${type} — ${truncate(text, 64)}`
}

function treeRowColor(selected: boolean, clickable: boolean): Color {
    if (selected) {
        return COLOR_TEXT_SELECTED
    }
    return clickable ? COLOR_TEXT : COLOR_TEXT_DIM
}

function truncate(text: string, max: int): string {
    if (text.length <= max) {
        return text
    }
    return text.substring(0, max) + "…"
}

// ---------------------------------------------------------------------------
// screenshot pane (right top) — target frame + highlight overlay
// ---------------------------------------------------------------------------

@memo
function ScreenshotPane(model: InspectorModel, channel: InspectorChannel): void {
    Component({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
        backgroundColor: COLOR_SURFACE,
        onResize: (e: ComponentBoundsChangedEvent): void => {
            // Through the model, not a direct write: this callback runs during
            // the layout pass (see InspectorModel.setPaneSize).
            model.setPaneSize(e.width.toInt(), e.height.toInt())
        },
    }) {
        const paneW = model.paneWidth.value
        const paneH = model.paneHeight.value
        const targetW = model.targetScreenWidth.value
        const targetH = model.targetScreenHeight.value
        const frame = model.screenshotFrame.value
        if (paneW > 0 && paneH > 0 && targetW > 0 && targetH > 0) {
            // Respect the target's DEVICE resolution: the surface is sized off
            // the decoded frame's own pixels (falling back to the dump's
            // logical size only before the first screenshot arrives), never off
            // logical bounds alone.
            const imgW = frame !== undefined ? frame.width : targetW
            const imgH = frame !== undefined ? frame.height : targetH
            // Device pixels per logical pixel, per axis. 1.0 when the target
            // renders unscaled; >1 on scale-factor targets, where the frame is
            // physical but dump bounds — and injected clicks — are logical.
            // Per-axis so even an oddly-captured frame maps both coordinates.
            const ratioX = imgW.toDouble() / targetW.toDouble()
            const ratioY = imgH.toDouble() / targetH.toDouble()
            const margin: double = 24.0
            const availW = paneW.toDouble() - margin * 2.0
            const availH = paneH.toDouble() - margin * 2.0
            // Fit, but never upscale past 1:1 — blowing the frame up would
            // invent pixels and misrepresent the target's actual resolution.
            const scale = Math.min(1.0, Math.min(availW / imgW.toDouble(), availH / imgH.toDouble()))
            const w = imgW.toDouble() * scale
            const h = imgH.toDouble() * scale
            const x = (paneW.toDouble() - w) / 2.0
            const y = (paneH.toDouble() - h) / 2.0
            // The frame rides as a formal param: state-derived options fed to
            // a child from a closure are the freeze-prone channel, formal-param
            // invalidation is the reliable one (see DeviceChip/DeviceChipLabel).
            ScreenSurface(x, y, w, h, scale * ratioX, scale * ratioY, targetW, targetH, imgW, imgH,
                channel, frame !== undefined ? frame.painter : undefined)
            const node = model.selected.value
            if (node !== undefined) {
                const b = node.summary.bounds
                const ex = x + b.x.toDouble() * scale * ratioX
                const ey = y + b.y.toDouble() * scale * ratioY
                const ew = b.width.toDouble() * scale * ratioX
                const eh = b.height.toDouble() * scale * ratioY
                HighlightBox(ex, ey, ew, eh)
                // Arrow geometry is computed HERE, not inside SelectionArrow:
                // a sel2 capture proved this scope re-runs on selection (the
                // box moved) while a self-computing sibling arrow kept stale
                // params and never moved. The arrow leaf takes precomputed
                // position params only — same shape as HighlightBox.
                // Side policy: first of above → below → right → left that
                // keeps the marker fully inside the pane; the chevron always
                // points INTO the rect from the side it occupies (above→down,
                // below→up, right→left, left→right), so its tip aims at the
                // component's center line.
                const arrowSize: double = ARROW_SIZE.toDouble()
                const arrowGap: double = 8.0
                const fitsAbove = ey - arrowGap - arrowSize >= 0.0
                const fitsBelow = ey + eh + arrowGap + arrowSize <= paneH.toDouble()
                const fitsRight = ex + ew + arrowGap + arrowSize <= paneW.toDouble()
                const fitsLeft = ex - arrowGap - arrowSize >= 0.0
                const cx = ex + ew / 2.0
                const cy = ey + eh / 2.0
                let arrowX = cx - arrowSize / 2.0
                let arrowY = ey - arrowSize - arrowGap
                let arrowIcon: string = SvgIcons.ArrowDown
                // (dx, dy): the unit vector the chevron POINTS — toward the
                // component. The bob animation leans along it.
                let arrowDx: double = 0.0
                let arrowDy: double = 1.0
                if (!fitsAbove && fitsBelow) {
                    arrowY = ey + eh + arrowGap
                    arrowIcon = SvgIcons.ArrowUp
                    arrowDy = -1.0
                } else if (!fitsAbove && !fitsBelow && fitsRight) {
                    arrowX = ex + ew + arrowGap
                    arrowY = cy - arrowSize / 2.0
                    arrowIcon = SvgIcons.ArrowLeft
                    arrowDx = -1.0
                    arrowDy = 0.0
                } else if (!fitsAbove && !fitsBelow && !fitsRight && fitsLeft) {
                    arrowX = ex - arrowGap - arrowSize
                    arrowY = cy - arrowSize / 2.0
                    arrowIcon = SvgIcons.ArrowRight
                    arrowDx = 1.0
                    arrowDy = 0.0
                }
                // No side fits (selection fills the pane): keep the default
                // above placement — it overlaps the box's top band, which
                // still reads as "points here".
                SelectionArrow(arrowX, arrowY, arrowIcon, arrowDx, arrowDy)
            }
        } else {
            Text("waiting for pane size and dump…", {
                fontSize: 12,
                textColor: COLOR_TEXT_DIM,
                x: 12,
                y: 12,
            })
        }
    }
}

/** The target screen — the live frame (when a screenshot has been pulled)
    under the coordinate-mapped click-through. The surface rect mirrors the
    frame's device-pixel aspect exactly, so ImageFit.Fill maps it without
    distortion; clicks divide out the per-axis device→logical ratio and land
    on the target where they look, even on scale-factor targets. */
@memo
function ScreenSurface(
    x: double,
    y: double,
    w: double,
    h: double,
    scaleX: double,
    scaleY: double,
    targetWidth: int,
    targetHeight: int,
    frameWidth: int,
    frameHeight: int,
    channel: InspectorChannel,
    painter: ImagePainter | undefined
): void {
    Component({
        x: x,
        y: y,
        width: w,
        height: h,
        backgroundColor: Color.rgb(12, 14, 19),
        stroke: stroke(1, COLOR_PANEL_EDGE),
        onClick: (e: PointerEvent): void => {
            // PointerEvent.x/y are window-absolute, while x/y here are
            // pane-relative — subtracting them would be off by the pane's own
            // origin. componentGlobalX/Y carry THIS component's window
            // position (set in handlePointerEvent; the same idiom slider and
            // textField use), so e.x - e.componentGlobalX is surface-local.
            // scaleX/Y are inspector px per LOGICAL px: display scale × the
            // device-per-logical ratio of the frame.
            const targetX = clampToInt((e.x.toDouble() - e.componentGlobalX.toDouble()) / scaleX, targetWidth)
            const targetY = clampToInt((e.y.toDouble() - e.componentGlobalY.toDouble()) / scaleY, targetHeight)
            console.log(
                `[QA-INSPECTOR] surface click at window (${e.x}, ${e.y}), component (${e.componentGlobalX}, ` +
                `${e.componentGlobalY}) -> target (${targetX}, ${targetY})`
            )
            channel.click(targetX, targetY)
        },
    }) {
        if (painter !== undefined) {
            ImageCore(painter, { imageFit: ImageFit.Fill })
        }
        Text(
            frameWidth !== targetWidth || frameHeight !== targetHeight
                ? `target ${targetWidth}×${targetHeight} · frame ${frameWidth}×${frameHeight} — click to inject`
                : `target ${targetWidth}×${targetHeight} — click to inject`,
            {
                fontSize: 11,
                textColor: COLOR_TEXT_DIM,
                x: 8,
                y: 8,
            }, () => {
                UseTestId("inspector-surface")
            })
    }
}

@memo
function HighlightBox(x: double, y: double, w: double, h: double): void {
    Component({
        x: x,
        y: y,
        width: w,
        height: h,
        backgroundColor: COLOR_HIGHLIGHT_FILL,
        stroke: stroke(3, COLOR_HIGHLIGHT_EDGE),
    }) {
        UseComponentInfo({ name: "HighlightBox" })
    }
}

/** A chevron anchored outside the selected rect, pointing INTO it — over a
    busy frame the box alone is hard to spot. The caller picks the side
    (above → below → right → left, first that fits the pane) and passes the
    matching arrow icon, so the tip always aims at the component's center
    line. Position/icon params only: the geometry is computed by the caller
    (see ScreenshotPane). The chevron blinks (alpha on a triangle wave) so
    the eye catches it even on a busy frame; a constant dark halo keeps it
    readable over light captures. */
@memo
function SelectionArrow(x: double, y: double, icon: string, dx: double, dy: double): void {
    // Animation driver: the runtime animation timer via periodicAnimation —
    // Dispatcher timers run on the EAWorker thread and never reach the memo
    // system (Coding Standards). The state OBJECT lives in this scope;
    // .value is read inside the content closure so every tick re-evaluates
    // it. startNow=true is load-bearing: rememberAnimatedState defaults it
    // to false, which creates the animation PAUSED (onStart never fires,
    // value frozen at the initial tick).
    const phase = rememberAnimatedState<double>(() =>
        periodicAnimation<double>(ARROW_BLINK_TICK_MS, (count: long): double => arrowBlinkPhase(count)), true)
    // Static outer box at the caller-computed anchor; the bob is applied to
    // the leaves inside so the anchor itself never re-flows. (dx, dy) is the
    // direction the chevron points — toward the component — so the nudge
    // moves along the pointing axis. One phase drives both: the chevron
    // brightens as it leans toward the rect and dims as it pulls back.
    //
    // Per-frame values (x, y, opacity) reach the leaves as FORMAL PARAMS of
    // a @memo helper and ride Component STYLE fields — the channels proven
    // to invalidate across a content-closure boundary (DeviceChip's
    // backgroundColor; HighlightBox's position). An earlier cut computed the
    // alpha inline and fed IconByPathSVG a fresh {foreground: withAlpha(a)}
    // ImageStyle each tick: the closure re-executed (verified by probe) but
    // the drawn pixels never changed — the same freeze class as the
    // DeviceChip/TreeRowLabel anti-pattern.
    Component({
        x: x - HALO_OUTSET.toDouble(),
        y: y - HALO_OUTSET.toDouble(),
        width: (ARROW_SIZE + 2 * HALO_OUTSET).toDouble(),
        height: (ARROW_SIZE + 2 * HALO_OUTSET).toDouble(),
    }) {
        UseComponentInfo({ name: "SelectionArrow" })
        const t: double = phase.value
        const off: double = ARROW_BOB * t
        const blink: int = Double.toInt(
            ARROW_BLINK_ALPHA_MIN.toDouble() + ARROW_BLINK_ALPHA_RANGE.toDouble() * t)
        // Dark halo first (bottom of the z-order): the pane behind the arrow
        // is the CAPTURED FRAME, which can be light — a bare amber chevron
        // washes out there. The halo is constant-brightness (no blink) so
        // the marker never fully disappears against any background.
        // The bob reaches the leaves as (bobX, bobY) and rides a paint-time
        // TRANSLATE on the icon style — NOT the Component's x/y: per-frame
        // geometry writes never re-layout (measured: chevron bbox frozen
        // across six frames while the alpha changed in every one), while the
        // ImageStyle is the channel the blink itself proves live.
        ChevronLeaf(0.0, 0.0, ARROW_ICON_SIZE + 2 * HALO_OUTSET, icon, ARROW_HALO_ALPHA, ARROW_HALO_COLOR,
            dx * off, dy * off)
        ChevronLeaf(HALO_OUTSET.toDouble(), HALO_OUTSET.toDouble(),
            ARROW_ICON_SIZE, icon, blink, COLOR_WARN, dx * off, dy * off)
    }
}

/** One chevron layer (halo or blinking amber). The animated values arrive as
    primitive formal params and are consumed INSIDE the leaf: alpha as the
    icon's foreground color, the bob as a paint-time translate transform —
    both on the ImageStyle, the channel proven to invalidate per frame. A
    state-derived value crossing a content-closure boundary must invalidate
    through a formal param, not a captured literal (DeviceChipLabel
    anti-pattern); a per-frame x/y on the Component must NOT be used either —
    geometry writes from the animation tick don't re-layout. */
@memo
function ChevronLeaf(x: double, y: double, size: int, icon: string, alpha: int, color: Color,
    bobX: double, bobY: double): void {
    Component({
        x: x,
        y: y,
        width: size.toDouble(),
        height: size.toDouble(),
    }) {
        IconByPathSVG(size, icon, {
            foreground: color.withAlpha(alpha),
            transforms: translateAt(bobX.toFloat(), bobY.toFloat()),
        })
    }
}

/** Animation timing: ticks every ~1 frame; the phase rides a triangle wave
    over ARROW_BLINK_PERIOD ticks, 0 → 1 → 0. One phase drives both channels:
    alpha = MIN + RANGE·t (bounded well above zero — an on/off blink would
    hide the marker half the time, and the first cut's 70/255 floor read as
    a faint gray smudge on the dark pane), and the chevron nudges
    ARROW_BOB·t pixels toward the component it points at. */
const ARROW_BLINK_TICK_MS: int = 16
const ARROW_BLINK_PERIOD: long = 48
const ARROW_BLINK_HALF: long = ARROW_BLINK_PERIOD / 2
const ARROW_BLINK_ALPHA_MIN: long = 110
const ARROW_BLINK_ALPHA_RANGE: long = 145
/** Chevron bounding box; the caller mirrors this size for placement. */
const ARROW_SIZE: int = 34
const ARROW_ICON_SIZE: int = 34
/** How far the dark halo chevron extends past the amber one, per side. */
const HALO_OUTSET: int = 2
/** Bob amplitude toward the component, at phase 1. Kept under the 8 px
    placement gap so the lean-in never touches the highlight box. */
const ARROW_BOB: double = 6.0
const ARROW_HALO_COLOR: Color = Color.rgb(20, 20, 24)
const ARROW_HALO_ALPHA: int = 190

function arrowBlinkPhase(count: long): double {
    const t: long = count % ARROW_BLINK_PERIOD
    const k: long = t < ARROW_BLINK_HALF ? t : ARROW_BLINK_PERIOD - t
    return k.toFloat() / ARROW_BLINK_HALF.toFloat()
}

function clampToInt(value: double, maxExclusive: int): int {
    if (value < 0.0) {
        return 0
    }
    if (value >= maxExclusive.toDouble()) {
        return maxExclusive - 1
    }
    return value.toInt()
}

// ---------------------------------------------------------------------------
// node details (right bottom)
// ---------------------------------------------------------------------------

// Tab bar + active pane, below the screenshot pane.
@memo
function InspectorTabs(model: InspectorModel, channel: InspectorChannel): void {
    Column({
        widthSpec: "100%",
        heightPolicy: SizePolicy.Wrapped,
        backgroundColor: COLOR_PANEL,
    }) {
        Row({
            widthSpec: "100%",
            heightPolicy: SizePolicy.Wrapped,
        }) {
            TabButton("NODE", 0, model)
            TabButton("PERF", 1, model)
            TabButton("AESTHETICS", 2, model)
        }
        if (model.activeTab.value === 0) {
            NodeDetailsPane(model)
        } else if (model.activeTab.value === 1) {
            PerfPane(model)
        } else {
            AestheticsPane(model, channel)
        }
    }
}

@memo
function TabButton(label: string, tab: int, model: InspectorModel): void {
    Component({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        backgroundColor: model.activeTab.value === tab ? COLOR_ROW_SELECTED : COLOR_PANEL,
        stroke: stroke(1, COLOR_PANEL_EDGE),
        onClick: (_event: PointerEvent): void => {
            model.activeTab.value = tab
        },
    }) {
        TabLabel(label, model.activeTab.value === tab)
    }
}

@memo
function TabLabel(label: string, active: boolean): void {
    Text(label, {
        fontSize: 12,
        textColor: active ? COLOR_TEXT_SELECTED : COLOR_TEXT_DIM,
        textAlign: TextAlignment.Center,
        padding: indents(10, 7, 10, 7),
    })
}

/** Aesthetics tab — run the assess_aesthetics cascade on the target and show
    the axis vector plus violation directives (the repair feedback bundle). */
@memo
function AestheticsPane(model: InspectorModel, channel: InspectorChannel): void {
    Column({
        widthSpec: "100%",
        height: 240,
        backgroundColor: COLOR_PANEL,
        stroke: stroke(1, COLOR_PANEL_EDGE),
        padding: indents(4),
        contentGap: 2,
    }) {
        PaneHeader("AESTHETICS", model.aestheticsSummary.value, "inspector-aesthetics-header")
        Row({
            widthSpec: "100%",
            heightPolicy: SizePolicy.Wrapped,
            contentGap: 4,
        }) {
            ProfileChip("us", model)
            ProfileChip("eu", model)
            ProfileChip("cn", model)
            ProfileChip("jp", model)
            Component({
                heightPolicy: SizePolicy.Wrapped,
                backgroundColor: COLOR_ROW_SELECTED,
                onClick: (_event: PointerEvent): void => {
                    channel.requestAesthetics()
                },
            }) {
                Text("ASSESS", {
                    fontSize: 11,
                    textColor: COLOR_TEXT_SELECTED,
                    padding: indents(10, 4, 10, 4),
                })
            }
        }
        if (model.aestheticsAxes.value.length === 0) {
            Text("press ASSESS to judge the current screen (L0 tree + L1 pixels; L2/L3 need env config on the target)", {
                fontSize: 11,
                textColor: COLOR_TEXT_DIM,
                padding: indents(10, 4, 10, 4),
            })
        } else {
            // index-keyed repeats: plain display strings replaced wholesale
            RepeatByArray(
                model.aestheticsAxes.value,
                (line: string, index: int): int => index,
                (line: string, _index: int): void => {
                    Text(line, {
                        fontSize: 11,
                        textColor: COLOR_TEXT,
                        oneline: true,
                        padding: indents(10, 1, 10, 1),
                    })
                }
            )
            if (model.aestheticsRegional.value.length > 0) {
                RepeatByArray(
                    model.aestheticsRegional.value,
                    (line: string, index: int): int => index,
                    (line: string, _index: int): void => {
                        Text(line, {
                            fontSize: 10,
                            textColor: COLOR_TEXT_DIM,
                            oneline: true,
                            padding: indents(10, 1, 10, 1),
                        })
                    }
                )
            }
            if (model.aestheticsViolations.value.length > 0) {
                Text("directives", {
                    fontSize: 11,
                    textColor: COLOR_TEXT_DIM,
                    padding: indents(10, 6, 10, 1),
                })
                RepeatByArray(
                    model.aestheticsViolations.value,
                    (line: string, index: int): int => index,
                    (line: string, _index: int): void => {
                        Text(line, {
                            fontSize: 10,
                            textColor: COLOR_TEXT,
                            padding: indents(10, 1, 10, 1),
                        })
                    }
                )
            }
        }
    }
}

@memo
function ProfileChip(profile: string, model: InspectorModel): void {
    Component({
        heightPolicy: SizePolicy.Wrapped,
        backgroundColor: model.aestheticsProfile.value === profile ? COLOR_ROW_SELECTED : COLOR_PANEL,
        stroke: stroke(1, COLOR_PANEL_EDGE),
        onClick: (_event: PointerEvent): void => {
            model.aestheticsProfile.value = profile
        },
    }) {
        Text(profile.toUpperCase(), {
            fontSize: 11,
            textColor: model.aestheticsProfile.value === profile ? COLOR_TEXT_SELECTED : COLOR_TEXT_DIM,
            padding: indents(10, 4, 10, 4),
        })
    }
}

@memo
function FpsGraph(history: double[]): void {
    if (history.length < 2) {
        Text("collecting FPS samples…", {
            fontSize: 11,
            textColor: COLOR_TEXT_DIM,
            padding: indents(10, 4, 10, 4),
        })
        return
    }
    const xs: number[] = []
    const ys: number[] = []
    for (let i: int = 0; i < history.length; i++) {
        xs.push(i.toDouble())
        ys.push(history[i])
    }
    const series: SeriesData[] = [{ name: "FPS", xValues: xs, yValues: ys, color: COLOR_OK }]
    GraphWidget(series, {
        showGrid: true,
        showDots: false,
        showLegend: false,
        lineStrokeWidth: 2,
        gridColor: COLOR_PANEL_EDGE,
        gridStrokeWidth: 1,
        borderStrokeWidth: 1,
        backgroundColor: COLOR_PANEL,
        yMin: 0,
        height: 120,
        widthPolicy: SizePolicy.Stretched,
    } as GraphStyle)
}

@memo
function PerfPane(model: InspectorModel): void {
    Column({
        widthSpec: "100%",
        height: 240,
        backgroundColor: COLOR_PANEL,
        stroke: stroke(1, COLOR_PANEL_EDGE),
        padding: indents(4),
        contentGap: 2,
    }) {
        PaneHeader("PERF", "", "inspector-perf-header")
        FpsGraph(model.fpsHistory.value)
        // index is a stable key within one listing: lines are plain strings
        // with no per-slot state, and applyPerf replaces the whole array, so
        // every slot recomputes on refresh
        RepeatByArray(
            model.perfLines.value,
            (line: string, index: int): int => index,
            (line: string, _index: int): void => {
                Text(line, {
                    fontSize: 11,
                    textColor: COLOR_TEXT,
                    oneline: true,
                    padding: indents(10, 1, 10, 1),
                })
            }
        )
    }
}

@memo
function NodeDetailsPane(model: InspectorModel): void {
    Column({
        widthSpec: "100%",
        height: 230,
        backgroundColor: COLOR_PANEL,
        stroke: stroke(1, COLOR_PANEL_EDGE),
        padding: indents(4),
    }) {
        const node = model.selected.value
        PaneHeader("SELECTED NODE", node !== undefined ? node.summary.type : "none", "inspector-details-header")
        if (node !== undefined) {
            const s = node.summary
            const b = s.bounds
            DetailRow("testId", s.testId.length > 0 ? s.testId : "—")
            DetailRow("type", s.type)
            DetailRow("text", s.text.length > 0 ? s.text : "—")
            DetailRow("bounds", `x=${b.x} y=${b.y} w=${b.width} h=${b.height}`)
            DetailRow(
                "flags",
                `visible=${s.visible} clickable=${s.clickable} focusable=${s.focusable} enabled=${s.enabled}`
            )
            DetailRow("path", pathLabel(s.path))
            DetailRow("click", model.lastClickStatus.value.length > 0 ? model.lastClickStatus.value : "—")
        } else {
            Text("select a node in the tree to inspect it", {
                fontSize: 12,
                textColor: COLOR_TEXT_DIM,
                padding: indents(6),
            })
        }
    }
}

@memo
function DetailRow(label: string, value: string): void {
    Row({
        widthSpec: "100%",
        padding: indents(10, 2, 6, 2),
        contentGap: 8,
    }) {
        Text(label, { fontSize: 12, textColor: COLOR_TEXT_DIM, width: 70 })
        Text(value, { fontSize: 12, textColor: COLOR_TEXT, widthSpec: "100%" }, () => {
            UseTestId(`detail-${label}`)
        })
    }
}

function pathLabel(path: int[]): string {
    if (path.length === 0) {
        return "root"
    }
    let out = ""
    for (let i: int = 0; i < path.length; i++) {
        out += i === 0 ? `${path[i]}` : `/${path[i]}`
    }
    return out
}
