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

// Standalone demo for gaze / eye-movement controlled UI.
//
// Run (from this package):
//   npm run compile:demo && npm run run:demo
//
// What it shows:
//  * A mobile-style feed laid out with ZStack (a shader-wrapped scroll feed).
//  * Every card the gaze disc intersects is highlighted with a bright accent
//    border, and the header shows a compact "gazing at '...'" status line instead
//    of a floating pill.
//  * A head nod (chin down) scrolls the feed down, a nod-up scrolls it up; a shake
//    right advances the bottom-nav tab, a shake left goes back (tabs are also
//    clickable).
//  * A SkSL shader (the "liquid" caustic/ripple family used elsewhere in the
//    demo) lightens the content around the gaze point and follows it around.
//
// If no camera is available the shader falls back to the pointer (iMouse), so
// the demo still works with a mouse moving across the feed.

import { memo } from 'arkui.incremental.runtime.annotations'
import {
    AnimatedState, MutableState, RunEffect, remember, rememberDisposable, rememberMutableState, RepeatByArray, mutableState,
} from 'arkui.incremental.runtime'
import {
    Alignment, AmbientWindow, AppEntryLauncher, ApplicationContext, ApplicationEntry, applicationEntry, ApplicationOptions,
    Color, Column, ComponentEvent, ComponentNode, Container, getGraspProxyEnv, indents, OnClick, OnDispose,
    Orientation, PointerEvent, RoundedCorners, Row, RunApplication, ScrollAdapter, Scrollable,
    ShaderEffectBuilder, ShaderSurface, SizePolicy, Text, UserView, ZStack, rememberScrollAdapter,
    ShaderEffect, shadow, stroke, withOrientation, IconByPathSVG, SvgIcons, scaleAt,
} from 'arktsx.ui'
import { FontStyle, Platform, OS } from 'arktsx.graphics'
import { Process } from 'arktsx.io'
import { Libc } from 'arktsx.libc'
import { Point2D } from 'arktsx.cv'
// Android bundling: libArkui3Activity.so DT_NEEDs libAudioNativeModule.so, and
// the ANI registrar fatals when a loaded native module's peer class is absent
// from the bundled abc. The gaze demo itself never plays audio, so import the
// peer module purely to keep it in the abc's import closure.
import { AudioPlayer } from 'arktsx.audio'
import {
    GazeController, GazeEvent, GazeMode, GazeOptions, OnBlink, OnGaze, OnNod, OnNodUp,
    OnGlobalShakeLeft, OnGlobalShakeRight, OnWink, StartGaze, StopGaze, WinkGazeEvent, WinkSide,
} from 'arktsx.gaze'

// ---------------------------------------------------------------------------
// Gaze-glow shader: lightens the content under the gaze point with a warm
// spotlight plus liquid caustics and a ripple ring, following the gaze disc.
// ---------------------------------------------------------------------------

const SHADER_GAZE_GLOW: string = `\
uniform shader iBackground;
uniform float iTime;
uniform float2 iResolution;
uniform float2 iMouse;
uniform float iGazeX;
uniform float iGazeY;
uniform float iGazeR;
uniform float iGazeActive;

float hash(float2 p) {
    return fract(sin(dot(p, float2(127.1, 311.7))) * 43758.5453);
}

float noise(float2 p) {
    float2 i = floor(p);
    float2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float a = hash(i);
    float b = hash(i + float2(1.0, 0.0));
    float c = hash(i + float2(0.0, 1.0));
    float d = hash(i + float2(1.0, 1.0));
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float fbm(float2 p) {
    float v = 0.0;
    float a = 0.5;
    float2x2 rot = float2x2(float2(0.8, 0.6), float2(-0.6, 0.8));
    // Three octaves are enough for the soft caustics under the spotlight;
    // each octave is ~20 transcendentals per fragment, paid on top of the
    // device-resolution fx layer.
    for (int i = 0; i < 3; i++) {
        v += a * noise(p);
        p = rot * p * 2.0;
        a *= 0.5;
    }
    return v;
}

half4 main(float2 fragCoord) {
    half4 bg = iBackground.eval(fragCoord);
    float2 uv = fragCoord / iResolution;

    // Gaze takes over from the pointer once the tracker reports a point.
    float2 focus = mix(iMouse, float2(iGazeX, iGazeY), iGazeActive);
    float radius = max(mix(0.12, iGazeR * 0.8, iGazeActive), 0.05);

    float aspect = iResolution.x / iResolution.y;
    float2 d = (uv - focus) * float2(aspect, 1.0);
    float dist = length(d);

    float spot = exp(-dist * dist / (radius * radius));

    // Every glow term is proportional to spot; below this threshold the
    // contribution is under 1/255 (invisible), so skip the fbm/ripple/ring
    // block — the coherent branch keeps most of the screen at pass-through
    // cost, and the <1/255 cutoff step means no banding circle.
    float3 col = float3(0.0);
    if (spot > 0.004) {
        float caustic = fbm(uv * 3.0 + float2(0.0, iTime * 0.3) + dist * 2.0);
        float ripple = sin(dist * 55.0 - iTime * 4.0) * exp(-dist * 5.0);
        float ring = smoothstep(0.0, 0.02, abs(dist - radius));

        // Warm spotlight + liquid caustics + cool ripple/ring.
        col = float3(1.0, 0.93, 0.75) * (spot * 0.5 + caustic * spot * 0.25);
        col += float3(0.35, 0.55, 0.95) * (ripple * spot * 0.20 + ring * spot * 0.6);
    }

    // Brighten the content under the gaze point, then add the light on top.
    float3 result = bg.rgb * (1.0 + spot * 0.85) + col;
    return half4(result, 1.0);
}`

// ---------------------------------------------------------------------------
// Model data + palette
// ---------------------------------------------------------------------------

class FeedItem {
    readonly title: string
    readonly subtitle: string
    readonly meta: string
    readonly accent: int
    readonly icon: string

    constructor(title: string, subtitle: string, meta: string, accent: int, icon: string) {
        this.title = title
        this.subtitle = subtitle
        this.meta = meta
        this.accent = accent
        this.icon = icon
    }
}

const FEED_ITEMS: FeedItem[] = [
    new FeedItem("Good morning", "Partly cloudy, 18 C - 3 meetings today", "8:41", 0, SvgIcons.Sun),
    new FeedItem("Design review", "Q3 component library - slides are ready", "9:30", 1, SvgIcons.Star),
    new FeedItem("Technology", "ArkUI ships shader-based gaze glow effects", "10:02", 2, SvgIcons.LightningBolt),
    new FeedItem("Fitness", "You have walked 4,120 steps today", "11:15", 3, SvgIcons.RunningPerson),
    new FeedItem("Messages", "Alice: shipping the gaze demo today?", "12:07", 4, SvgIcons.Phone),
    new FeedItem("Calendar", "Lunch with the framework team", "12:30", 5, SvgIcons.Calendar),
    new FeedItem("Reminder", "Stand up and stretch your eyes", "13:00", 0, SvgIcons.Alarm),
    new FeedItem("Music", "Now playing: lo-fi focus mix", "13:22", 1, SvgIcons.MusicNotes),
    new FeedItem("Email", "3 unread - Q3 roadmap update from PM", "14:05", 2, SvgIcons.Paste),
    new FeedItem("News", "Local model runs on-device with zero cloud", "14:40", 3, SvgIcons.Info),
    new FeedItem("Health", "Screen time is up 12% this week", "15:10", 4, SvgIcons.Heart),
    new FeedItem("Weather", "Rain expected at 18:00 - take an umbrella", "15:45", 5, SvgIcons.Thermometer),
    new FeedItem("Team chat", "Bob: can you review the shader PR?", "16:20", 0, SvgIcons.Person),
    new FeedItem("Docs", "GazeController API reference updated", "16:55", 1, SvgIcons.Copy),
    new FeedItem("Focus", "One task left before you wrap up", "17:30", 2, SvgIcons.Check),
    new FeedItem("Dinner", "Recipe suggestion: ginger salmon bowl", "18:00", 3, SvgIcons.ShoppingCart),
    new FeedItem("Commute", "Metro line 2 running on time", "18:35", 4, SvgIcons.Car),
    new FeedItem("Reading", "Chapter 4 of 'Hands-free UX'", "19:05", 5, SvgIcons.MoonSleep),
    new FeedItem("Night mode", "Warm light enabled after sunset", "19:50", 0, SvgIcons.Moon),
    new FeedItem("Summary", "You focused for 4h 12m today - nice work", "20:30", 1, SvgIcons.Clock),
]

// Search results are a different kind of content from the feed: people,
// topics, documents and models one would look up, not a news stream.
const SEARCH_ITEMS: FeedItem[] = [
    new FeedItem("Alice Chen", "Person · product designer, 4 mutual contacts", "online", 0, SvgIcons.Person),
    new FeedItem("On-device inference", "Topic · 128 posts this week", "hot", 1, SvgIcons.LightningBolt),
    new FeedItem("Shader pipeline design", "Document · updated yesterday", "doc", 2, SvgIcons.Copy),
    new FeedItem("Gaze UX patterns", "Topic · 42 posts, 6 guides", "topic", 3, SvgIcons.Info),
    new FeedItem("Bob Ivanov", "Person · framework engineer", "online", 4, SvgIcons.Person),
    new FeedItem("Q3 component library", "Collection · 24 assets, 8 authors", "team", 5, SvgIcons.Star),
    new FeedItem("Meeting notes 08-27", "Document · 2 pages, shared with you", "doc", 0, SvgIcons.Paste),
    new FeedItem("Iris landmark model", "Model · ncnn, 1.3 MB, GPU-enabled", "asset", 1, SvgIcons.Save),
    new FeedItem("Gaze demo test plan", "Checklist · 3 of 12 done", "qa", 2, SvgIcons.Check),
    new FeedItem("Camera permission policy", "Wiki · runtime grants and retries", "guide", 3, SvgIcons.Lock),
    new FeedItem("Vulkan on OHOS notes", "Document · GPU inference setup", "doc", 4, SvgIcons.Settings),
    new FeedItem("Carla Mendes", "Person · QA lead, offline", "away", 5, SvgIcons.Person),
]

const ACCENTS: Color[] = [
    Color.Cyan,
    Color.Orange,
    Color.Green,
    Color.Purple,
    Color.Yellow,
    Color.BlueViolet,
]

const NAV_ITEMS: string[] = ["Feed", "Search"]
const NAV_ICONS: string[] = [SvgIcons.Menu, SvgIcons.Search]

// How far the feed scrolls on a single head gesture (nod-down advances, nod-up goes back).
const NOD_SCROLL_STEP: float = 140.0f

function accentColor(index: int): Color {
    return ACCENTS[index % ACCENTS.length]
}

function modeLabel(mode: GazeMode): string {
    if (mode === GazeMode.GEOMETRIC) return "geometric"
    if (mode === GazeMode.NEURAL) return "neural"
    return "iris"
}

// ---------------------------------------------------------------------------
// Tab descriptors — each tab is a (header, content) pair. The content closures
// capture the shared gaze controller, scroll adapter, etc.
// ---------------------------------------------------------------------------

@memo
function FeedTabContent(
    controller: GazeController,
    highlightedIndex: MutableState<int>,
    adapter: ScrollAdapter,
    selectedCard: MutableState<int>,
    glow: AnimatedState<ShaderEffect>,
): void {
    const feedList = remember((): ListState => new ListState())
    GazeSelectionResolver(controller, feedList)
    ZStack({
        sizePolicy: SizePolicy.Stretched,
    }) {
        ShaderSurface(glow.value, {
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
            color: Color.Black,
        }) {
            Scrollable(adapter, withOrientation(Orientation.Vertical, {
                contentGap: 12,
                padding: indents(14, 6, 14, 14),
            })) {
                RepeatByArray(FEED_ITEMS,
                    (item: FeedItem, index: int) => index,
                    (item: FeedItem, index: int) => {
                        FeedCard(index, item, controller, highlightedIndex, adapter, selectedCard, feedList)
                    })
            }
        }
    }
}

// ---------------------------------------------------------------------------
// App
// ---------------------------------------------------------------------------

// Per-tab registry of focusable cards. A single tab-level effect resolves
// which ONE card the gaze disc actually means — several cards can intersect
// the disc, but highlighting all of them reads as broken selection, so the
// winner is the intersecting card whose center is nearest the gaze point
// (ties: smaller area wins, matching "easier target" intuition).
//
// Selection is carried by a PER-CARD state, not by comparing node identity in
// the card body: contextNode() in a card's body (outside its Container) is
// inherited from the enclosing scope and is the SAME node for every card in
// the list, so an identity comparison there can never single out one card.
// The card's own node is knowable only inside its Container scope, where
// RegisterListNode captures it. The resolver (and wink/click on that card)
// flip exactly one entry's isSelected state, which re-renders exactly the two
// cards whose look changed — a single shared state would fan every gaze frame
// out to every card.
class CardEntry {
    // Filled in by RegisterListNode inside the card's own Container scope;
    // undefined before registration and after disposal.
    node: ComponentNode | undefined = undefined
    readonly isSelected: MutableState<boolean>

    constructor() {
        this.isSelected = mutableState<boolean>(false)
    }
}

class ListState {
    // Registered cards (plain array, no reactivity). Entries are removed on
    // disposal — RepeatByArray renders lazily, so scrolled-away cards must not
    // keep answering hit tests with stale layout.
    readonly entries: CardEntry[] = []
    // The currently selected entry, or undefined when the gaze is over no card.
    selectedEntry: CardEntry | undefined = undefined

    // Selects `entry` (undefined deselects). Idempotent: writes happen only on
    // an actual change, so calling this every gaze frame is cheap. Safe from
    // both the resolver effect and wink/click dispatch handlers.
    select(entry: CardEntry | undefined): void {
        if (this.selectedEntry === entry) return
        const previous = this.selectedEntry
        this.selectedEntry = entry
        if (previous !== undefined) previous.isSelected.value = false
        if (entry !== undefined) entry.isSelected.value = true
    }
}

// Resolves the focused card once per gaze estimate. Runs in its own scope so
// the per-frame gazePoint read re-runs only this effect; card scopes read the
// resulting per-card isSelected states directly.
@memo
function GazeSelectionResolver(controller: GazeController, list: ListState): void {
    RunEffect(controller.gazePoint.value, (point: Point2D | undefined) => {
        const radius = controller.gazeRadius.value
        const root = controller.rootNode()
        let bestEntry: CardEntry | undefined = undefined
        let bestDist: float = 0.0f
        let bestArea: float = 0.0f
        if (point !== undefined && root.boxWidth > 0.0f && root.boxHeight > 0.0f) {
            const px = point.x * root.boxWidth
            const py = point.y * root.boxHeight
            const pr = radius * root.boxWidth
            for (let i: int = 0; i < list.entries.length; i++) {
                const entry = list.entries[i]
                const node = entry.node
                // Belt-and-braces alongside unregister-on-dispose: a disposed
                // card's node keeps its last (stale) layout until GC.
                if (node === undefined || node.discarded) continue
                if (!controller.nodeOverlaps(node, px, py, pr)) continue
                const centerX = node.globalX + node.boxWidth / 2.0f
                const centerY = node.globalY + node.boxHeight / 2.0f
                const dx = px - centerX
                const dy = py - centerY
                const dist = dx * dx + dy * dy
                const area = node.boxWidth * node.boxHeight
                if (bestEntry === undefined || dist < bestDist || (dist == bestDist && area < bestArea)) {
                    bestEntry = entry
                    bestDist = dist
                    bestArea = area
                }
            }
        }
        // select() writes only the changed entries — the gaze point moves
        // within one card most frames, and then nothing re-renders at all.
        list.select(bestEntry)
    })
}

// Registers the enclosing card node on the card's own entry in the tab's
// focus registry. Call inside the card's Container scope — only there does
// contextNode() return the card's node (in the card body it is the shared
// parent node of every card). The `entry` argument both carries the node back
// to the card and makes each registration a distinct memo scope: @memo caches
// by arguments, so a registry-only signature would register just the FIRST
// card and serve every other card from cache (observed: focusIndex stuck
// at -1). rememberDisposable unregisters when the card's scope is disposed —
// RepeatByArray discards off-screen cards, and a stale registration would
// keep answering hit tests with its last layout.
@memo
function RegisterListNode(list: ListState, entry: CardEntry): void {
    const node = ComponentNode.byContext('RegisterListNode')
    rememberDisposable(
        (): CardEntry => {
            entry.node = node
            // Push, not indexed assignment: ArkTS arrays throw RangeError on
            // writes past the end. Registration order may differ from card
            // indices (lazy scroll rendering) — the resolver matches by entry,
            // not position.
            list.entries.push(entry)
            return entry
        },
        (_e: CardEntry | undefined): void => {
            entry.node = undefined
            for (let i: int = 0; i < list.entries.length; i++) {
                if (list.entries[i] === entry) {
                    list.entries.splice(i, 1)
                    break
                }
            }
            if (list.selectedEntry === entry) list.selectedEntry = undefined
        }
    )
}

// Feeds the current gaze point into the glow shader as custom uniforms. Kept
// in its own scope for the same reason as GazeHighlight: the per-frame
// gazePoint read re-runs only this effect, not the app content around it.
@memo
function GazeGlowUniforms(controller: GazeController, glow: AnimatedState<ShaderEffect>): void {
    RunEffect(controller.gazePoint.value, (point: Point2D | undefined) => {
        const effect = glow.value
        if (point !== undefined) {
            effect.setUniformFloat("iGazeX", point.x.toDouble())
            effect.setUniformFloat("iGazeY", point.y.toDouble())
            effect.setUniformFloat("iGazeR", controller.gazeRadius.value.toDouble())
            effect.setUniformFloat("iGazeActive", 1.0)
        } else {
            effect.setUniformFloat("iGazeActive", 0.0)
        }
    })
}

@memo
function GazeDemoApp(context: ApplicationContext): void {
    const window = AmbientWindow()
    // On Android and OHOS the ncnn models ship as bundled assets (APK assets /
    // rawfile assets.zip) and are extracted to the app's files dir at startup;
    // the runtime glue points ARKUI3_ASSETS_DIR there. On desktop they are
    // read straight from the checkout.
    const assetsDir = Process.current().getEnv("ARKUI3_ASSETS_DIR")
    const modelDir = assetsDir.length > 0 ? assetsDir + "/models" : "../cv/models"
    const controller = remember(() => StartGaze(
        new GazeOptions("", GazeMode.IRIS, 640, 480, modelDir), window))
    const glow = remember(() => ShaderEffectBuilder.from(SHADER_GAZE_GLOW)
        .background("iBackground")
        .time("iTime")
        .resolution("iResolution")
        .mouse("iMouse")
        .customFloat("iGazeX")
        .customFloat("iGazeY")
        .customFloat("iGazeR")
        .customFloat("iGazeActive")
        .build())
    const adapter = rememberScrollAdapter()
    const highlightedIndex = rememberMutableState<int>(-1)
    const cameraActive = rememberMutableState<boolean>(false)
    const selectedCard = rememberMutableState<int>(-1)

    // activeTab holds the current bottom-nav tab index. Read inline at each usage
    // site so every scope that needs it subscribes to the state.
    const activeTab = rememberMutableState<int>(0)

    // Start the camera once; remember whether a device was found so the HUD can
    // report the pointer-fallback mode.
    RunEffect(controller, (c: GazeController) => {
        cameraActive.value = c.start()
    })
    // Mirror the controller's reactive camera state: start() may succeed only
    // after the permission-race retries, so the one-shot boolean above would
    // stick on "camera unavailable" for the whole session. Pass the direct
    // read — RunEffect tracks the reactive expression, not a state object.
    RunEffect(controller.cameraStarted.value, (started: boolean) => {
        cameraActive.value = started
    })

    // Release the camera when the window loses focus — backgrounding tears
    // the OHOS capture down anyway — and reopen on regain. Focus loss also
    // cancels the controller's retry loop, so it never re-arms (or re-opens
    // the camera) while the app is invisible.
    RunEffect(controller, (c: GazeController) => {
        window.setFocusHandlers(
            () => { c.start() },
            () => { c.pause() },
        )
    })

    // Feed the current gaze point into the glow shader as custom uniforms.
    GazeGlowUniforms(controller, glow)

    Column({
        color: Color.Black,
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
    }) {
        OnDispose((_event: ComponentEvent) => {
            StopGaze(controller)
        })
        Header(controller, cameraActive, highlightedIndex)

        // Global shake handlers for tab navigation live here (outside the
        // content/event-detail branches) so they stay mounted regardless of which
        // view is active — shaking switches tabs even while viewing a card detail.
        OnGlobalShakeRight(controller, (_event: GazeEvent) => {
            console.log("[demo] OnGlobalShakeRight -> next tab")
            selectedCard.value = -1
            activeTab.value = (activeTab.value + 1) % NAV_ITEMS.length
        })
        OnGlobalShakeLeft(controller, (_event: GazeEvent) => {
            console.log("[demo] OnGlobalShakeLeft -> prev tab")
            selectedCard.value = -1
            activeTab.value = (activeTab.value - 1 + NAV_ITEMS.length) % NAV_ITEMS.length
        })

        // A wink (either eye) enters a card's dedicated detail view; a blink goes back.
        // Read activeTab.value inline at each branch condition so every site
        // subscribes to the state — hoisting into a const is an antipattern.
        if (selectedCard.value >= 0) {
            EventDetail(selectedCard.value, FEED_ITEMS[selectedCard.value], controller, selectedCard)
        } else if (activeTab.value === 0) {
            FeedTabContent(controller, highlightedIndex, adapter, selectedCard, glow)
        } else {
            SearchTab(controller, highlightedIndex, glow)
        }

        BottomNav(activeTab)
    }
}

@memo
function Header(
    controller: GazeController,
    cameraActive: MutableState<boolean>,
    highlightedIndex: MutableState<int>,
): void {
    Column({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        color: Color.Black.withAlpha(45),
        padding: indents(18, 16, 18, 12),
        contentGap: 6,
    }) {
        Row({
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Wrapped,
            contentGapStretched: true,
            contentAlignment: Alignment.Center,
        }) {
            Text("Gaze UI", { fontSize: 21, color: Color.White, fontStyle: FontStyle.BOLD })
            Container({
                widthPolicy: SizePolicy.Wrapped,
                heightPolicy: SizePolicy.Wrapped,
                color: Color.Cyan.withAlpha(45),
                corners: RoundedCorners.dp(11),
                padding: indents(11, 5, 11, 5),
            }) {
                Text(modeLabel(controller.mode.value), {
                    fontSize: 11,
                    color: Color.White,
                    fontStyle: FontStyle.BOLD,
                })
            }
        }
        Text(gazeStatus(controller, cameraActive, highlightedIndex), {
            fontSize: 11,
            color: Color.White.withAlpha(170),
            oneline: true,
        })
    }
}

// The card's styled surface. Selection is read HERE, in a dedicated child
// memo receiving the MutableState itself (coding standard: reading .value in
// the parent's outer scope and baking it into constructor args freezes the
// value; the state object must be passed down and read inside the child).
// The read subscribes only this scope, so a selection flip re-runs exactly
// the affected surfaces. Style is one inline literal, ternaries and all —
// no consts extracted to locals (they defeat the literal-instance cache).
@memo
function FeedCardSurface(
    accent: Color,
    isSelected: MutableState<boolean>,
    @memo
    content: () => void,
): void {
    Container({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        color: isSelected.value ? accent.withAlpha(140) : Color.White.withAlpha(9),
        stroke: isSelected.value ? stroke(4.0, accent) : stroke(0.5, Color.White.withAlpha(28)),
        corners: RoundedCorners.dp(16),
        padding: isSelected.value ? indents(20, 20, 20, 20) : indents(14, 14, 14, 14),
        shadow: isSelected.value ? shadow(20, Color.Black.withAlpha(230), false) : shadow(4, Color.Black.withAlpha(120), false),
        // Draw-time scale from the card's center: the selected card visibly
        // grows without reflowing the list (layout bounds — what gaze overlap
        // and wink targeting use — are unchanged by a canvas transform).
        // Both axes: scaleAt's y defaults to 1, so a single argument would
        // stretch the card horizontally instead of growing it.
        transforms: isSelected.value ? scaleAt(1.12f, 1.12f) : undefined,
    }) {
        content()
    }
}

@memo
function FeedCard(
    index: int,
    item: FeedItem,
    controller: GazeController,
    highlightedIndex: MutableState<int>,
    adapter: ScrollAdapter,
    selectedCard: MutableState<int>,
    list: ListState,
): void {
    const accent = accentColor(item.accent)
    // One selection channel: the gaze resolver sets the most-overlapped card,
    // wink/click set the same entry. The per-card entry carries the node
    // (knowable only inside the card's Container scope, see RegisterListNode)
    // and this card's own selection state.
    const entry = remember((): CardEntry => new CardEntry())
    FeedCardSurface(accent, entry.isSelected, () => {
        RegisterListNode(list, entry)
        OnGaze(controller, (event: GazeEvent) => {
            highlightedIndex.value = index
        })
        OnNod(controller, (_event: GazeEvent) => {
            console.log("[demo] OnNod -> scroll down")
            adapter.scrollBy(NOD_SCROLL_STEP, 300)
        })
        OnNodUp(controller, (_event: GazeEvent) => {
            console.log("[demo] OnNodUp -> scroll up")
            adapter.scrollBy(-NOD_SCROLL_STEP, 300)
        })
        // Wink and click select this card and open its detail; blink goes
        // back (handled in EventDetail). The handlers capture the entry
        // composed for THIS card — contextNode() is not callable here: these
        // run at dispatch time, outside composition, with no usable context.
        OnWink(controller, (event: WinkGazeEvent) => {
            if (event.side !== WinkSide.BLINK) {
                list.select(entry)
                selectedCard.value = index
            }
        })
        OnClick((_event: PointerEvent) => {
            list.select(entry)
            selectedCard.value = index
        })

        Row({
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Wrapped,
            contentGap: 12,
            contentAlignment: Alignment.Center,
        }) {
            Container({
                width: 46,
                height: 46,
                color: accent,
                corners: RoundedCorners.dp(13),
            }) {
                IconByPathSVG(22, item.icon, {
                    foreground: Color.White,
                })
            }
            Column({
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Wrapped,
                contentGap: 4,
            }) {
                Row({
                    widthPolicy: SizePolicy.Stretched,
                    heightPolicy: SizePolicy.Wrapped,
                    contentGapStretched: true,
                    contentAlignment: Alignment.Center,
                }) {
                    Text(item.title, { fontSize: 16, color: Color.White, fontStyle: FontStyle.BOLD })
                    Text(item.meta, { fontSize: 11, color: accent, fontStyle: FontStyle.BOLD })
                }
                Text(item.subtitle, {
                    fontSize: 13,
                    color: Color.White.withAlpha(185),
                    oneline: false,
                })
            }
        }
    })
}

// A dedicated full-screen view for one event, opened by a right wink over that
// card and dismissed by a blink (both eyes). Replaces the feed while open.
@memo
function EventDetail(
    index: int,
    item: FeedItem,
    controller: GazeController,
    selectedCard: MutableState<int>,
): void {
    const accent = accentColor(item.accent)
    Container({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
        color: Color.Black,
    }) {
        // A blink anywhere over this view goes back to the feed.
        OnBlink(controller, (_event: WinkGazeEvent) => {
            console.log("[demo] OnBlink -> back to feed")
            selectedCard.value = -1
        })
        // Tapping the detail also returns to the list — same as blink.
        OnClick((_event: PointerEvent) => {
            console.log("[demo] OnClick -> back to feed")
            selectedCard.value = -1
        })
        Column({
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
            contentGap: 18,
            padding: indents(20, 20, 20, 20),
        }) {
            Container({
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Wrapped,
                color: accent,
                corners: RoundedCorners.dp(20),
                padding: indents(18, 18, 18, 18),
            }) {
                Column({
                    widthPolicy: SizePolicy.Stretched,
                    heightPolicy: SizePolicy.Wrapped,
                    contentGap: 8,
                }) {
                    Text(item.title, { fontSize: 24, color: Color.White, fontStyle: FontStyle.BOLD })
                    Text(item.meta, { fontSize: 14, color: Color.White.withAlpha(210), fontStyle: FontStyle.BOLD })
                }
            }
            Text(item.subtitle, { fontSize: 16, color: Color.White, oneline: false })
            Container({
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Wrapped,
                color: Color.White.withAlpha(9),
                corners: RoundedCorners.dp(16),
                padding: indents(16, 14, 16, 14),
            }) {
                Column({
                    widthPolicy: SizePolicy.Stretched,
                    heightPolicy: SizePolicy.Wrapped,
                    contentGap: 6,
                }) {
                    Text("Event #" + (index + 1), { fontSize: 13, color: accent, fontStyle: FontStyle.BOLD })
                    Text("Dedicated view for this event. Blink (both eyes) to go back to the feed.", {
                        fontSize: 13,
                        color: Color.White.withAlpha(170),
                        oneline: false,
                    })
                }
            }
        }
    }
}

// ---------------------------------------------------------------------------
// Home / Search / Profile tabs. Simple static views; the Feed tab is the
// gaze-rich surface (glow shader, per-card nod/shake/wink, blink detail).
// ---------------------------------------------------------------------------

@memo
function MiniStat(value: string, label: string, accent: int): void {
    Container({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        color: accentColor(accent).withAlpha(30),
        corners: RoundedCorners.dp(14),
        padding: indents(12, 10, 12, 10),
    }) {
        Column({
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Wrapped,
            contentGap: 3,
            contentAlignment: Alignment.Center,
        }) {
            Text(value, { fontSize: 18, color: Color.White, fontStyle: FontStyle.BOLD })
            Text(label, { fontSize: 11, color: Color.White.withAlpha(160) })
        }
    }
}

@memo
function HomeTab(): void {
    const adapter = rememberScrollAdapter()
    Scrollable(adapter, withOrientation(Orientation.Vertical, {
        contentGap: 12,
        padding: indents(14, 6, 14, 14),
    })) {
        Column({
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Wrapped,
            contentGap: 12,
        }) {
            Text("Welcome back", { fontSize: 26, color: Color.White, fontStyle: FontStyle.BOLD })
            Text("Your day at a glance, controlled with your eyes.", {
                fontSize: 14,
                color: Color.White.withAlpha(170),
                oneline: false,
            })
            Container({
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Wrapped,
                color: accentColor(0).withAlpha(42),
                corners: RoundedCorners.dp(16),
                padding: indents(16, 14, 16, 14),
            }) {
                Column({
                    widthPolicy: SizePolicy.Stretched,
                    heightPolicy: SizePolicy.Wrapped,
                    contentGap: 6,
                }) {
                    Text("FOCUS TODAY", { fontSize: 11, color: Color.White.withAlpha(150), fontStyle: FontStyle.BOLD })
                    Text("4h 12m", { fontSize: 24, color: Color.White, fontStyle: FontStyle.BOLD })
                    Text("Nice work - up from yesterday.", { fontSize: 12, color: Color.White.withAlpha(170) })
                }
            }
            Row({
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Wrapped,
                contentGap: 10,
                contentGapStretched: true,
            }) {
                MiniStat("12", "events", 1)
                MiniStat("3", "meetings", 2)
                MiniStat("18 C", "outside", 3)
            }
        }
    }
}

@memo
function SearchTab(controller: GazeController, highlightedIndex: MutableState<int>, glow: AnimatedState<ShaderEffect>): void {
    const adapter = rememberScrollAdapter()
    const searchList = remember((): ListState => new ListState())
    GazeSelectionResolver(controller, searchList)
    ZStack({
        sizePolicy: SizePolicy.Stretched,
    }) {
        // Deep indigo, distinct from the feed's near-black: tabs stay
        // recognizable in peripheral vision while gaze-driving the switch.
        ShaderSurface(glow.value, {
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
            color: Color.rgb(26, 20, 58),
        }) {
            Scrollable(adapter, withOrientation(Orientation.Vertical, {
                contentGap: 12,
                padding: indents(14, 6, 14, 14),
            })) {
                Column({
                    widthPolicy: SizePolicy.Stretched,
                    heightPolicy: SizePolicy.Wrapped,
                    contentGap: 12,
                }) {
                    Container({
                        widthPolicy: SizePolicy.Stretched,
                        heightPolicy: SizePolicy.Wrapped,
                        color: Color.White.withAlpha(24),
                        corners: RoundedCorners.dp(14),
                        padding: indents(14, 12, 14, 12),
                        stroke: stroke(1.0, Color.White.withAlpha(40)),
                    }) {
                        Text("Search events, people, topics...", { fontSize: 15, color: Color.White.withAlpha(150) })
                    }
                    Text("Results", { fontSize: 13, color: Color.White.withAlpha(150), fontStyle: FontStyle.BOLD })
                    RepeatByArray(SEARCH_ITEMS,
                        (item: FeedItem, index: int) => index,
                        (item: FeedItem, index: int) => {
                            SearchResultRow(index, item, controller, highlightedIndex, searchList)
                        })
                }
            }
        }
    }
}

// The search row's styled surface — same child-memo shape as FeedCardSurface:
// the MutableState is passed in and read here, in one inline style literal.
@memo
function SearchResultSurface(
    accent: Color,
    isSelected: MutableState<boolean>,
    @memo
    content: () => void,
): void {
    Container({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        color: isSelected.value ? accent.withAlpha(120) : Color.Transparent,
        stroke: isSelected.value ? stroke(3.5, accent) : stroke(0.0, Color.Transparent),
        corners: RoundedCorners.dp(12),
        padding: isSelected.value ? indents(16, 14, 16, 14) : indents(12, 10, 12, 10),
        // Same draw-time center scale as the feed card — see FeedCardSurface.
        transforms: isSelected.value ? scaleAt(1.12f, 1.12f) : undefined,
    }) {
        content()
    }
}

@memo
function SearchResultRow(index: int, item: FeedItem, controller: GazeController, highlightedIndex: MutableState<int>, list: ListState): void {
    const accent = accentColor(item.accent)
    // Per-card selection state, as in FeedCard: carried by the entry, read
    // inside SearchResultSurface, flippable by the resolver.
    const entry = remember((): CardEntry => new CardEntry())
    SearchResultSurface(accent, entry.isSelected, () => {
        RegisterListNode(list, entry)
        OnGaze(controller, (_event: GazeEvent) => {
            highlightedIndex.value = index
        })
        Row({
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Wrapped,
            contentGap: 10,
            contentAlignment: Alignment.Center,
        }) {
            // Same scale-on-focus as the feed cards, via a visual transform
            // so the result list layout does not reflow.
            Container({
                width: 34,
                height: 34,
                color: accent,
                corners: RoundedCorners.dp(9),
                alignment: Alignment.Center,
            }) {
                IconByPathSVG(16, item.icon, {
                    foreground: Color.White,
                })
            }
            Column({
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Wrapped,
                contentGap: 2,
            }) {
                Text(item.title, { fontSize: 15, color: Color.White, fontStyle: FontStyle.BOLD })
                Text(item.subtitle, { fontSize: 12, color: Color.White.withAlpha(160), oneline: true })
            }
        }
    })
}

@memo
function ProfileTab(): void {
    const adapter = rememberScrollAdapter()
    Scrollable(adapter, withOrientation(Orientation.Vertical, {
        contentGap: 12,
        padding: indents(14, 6, 14, 14),
    })) {
        Column({
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Wrapped,
            contentGap: 12,
        }) {
            Row({
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Wrapped,
                contentGap: 12,
                contentAlignment: Alignment.Center,
            }) {
                Container({
                    width: 64,
                    height: 64,
                    color: accentColor(0),
                    corners: RoundedCorners.dp(32),
                })
                Column({
                    widthPolicy: SizePolicy.Stretched,
                    heightPolicy: SizePolicy.Wrapped,
                    contentGap: 4,
                }) {
                    Text("Alex Rivera", { fontSize: 20, color: Color.White, fontStyle: FontStyle.BOLD })
                    Text("alex@koala.dev", { fontSize: 13, color: Color.White.withAlpha(170) })
                }
            }
            SettingsRow("Gaze mode", "iris")
            SettingsRow("Calibration", "wink to start")
            SettingsRow("Notifications", "on")
        }
    }
}

@memo
function SettingsRow(label: string, value: string): void {
    Row({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        color: Color.White.withAlpha(9),
        corners: RoundedCorners.dp(14),
        padding: indents(14, 12, 14, 12),
        contentGapStretched: true,
        contentAlignment: Alignment.Center,
    }) {
        Text(label, { fontSize: 14, color: Color.White })
        Text(value, { fontSize: 13, color: Color.White.withAlpha(150) })
    }
}

@memo
function BottomNav(activeTab: MutableState<int>): void {
    Row({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        color: Color.Black.withAlpha(40),
        contentGapStretched: true,
        contentAlignment: Alignment.Center,
        padding: indents(10, 12, 10, 12),
    }) {
        RepeatByArray(NAV_ITEMS,
            (label: string, index: int) => index,
            (label: string, index: int) => {
                NavItem(index, label, NAV_ICONS[index], activeTab)
            })
    }
}

@memo
function NavItem(index: int, label: string, icon: string, activeTab: MutableState<int>): void {
    Column({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        contentGap: 5,
        contentAlignment: Alignment.Center,
        padding: indents(14, 4, 14, 4),
        corners: RoundedCorners.dp(10),
        color: index === activeTab.value ? Color.Cyan.withAlpha(28) : Color.Transparent,
    }) {
        OnClick((_event: PointerEvent) => {
            console.log("[demo] OnClick tab " + index)
            activeTab.value = index
        })
        IconByPathSVG(18, icon, {
            foreground: index === activeTab.value ? Color.White : Color.White.withAlpha(150),
        })
        Text(label, {
            fontSize: 12,
            color: index === activeTab.value ? Color.White : Color.White.withAlpha(150),
            fontStyle: index === activeTab.value ? FontStyle.BOLD : FontStyle.NORMAL,
        })
        Container({
            width: 5,
            height: 5,
            color: index === activeTab.value ? Color.Cyan : Color.Transparent,
            corners: RoundedCorners.dp(2),
        })
    }
}

// ---------------------------------------------------------------------------
// HUD helpers
// ---------------------------------------------------------------------------

function gazeStatus(
    controller: GazeController,
    cameraActive: MutableState<boolean>,
    highlightedIndex: MutableState<int>,
): string {
    if (!cameraActive.value) {
        return "camera unavailable - move the pointer to drive the glow"
    }
    const point = controller.gazePoint.value
    const mode = modeLabel(controller.mode.value)
    const confidencePercent = Math.round(controller.confidence.value.toDouble() * 100.0).toInt()
    if (point === undefined) {
        return "tracking " + mode + " - keep your face in frame"
    }
    let status = "gazing"
    if (highlightedIndex.value >= 0) {
        status += " at '" + FEED_ITEMS[highlightedIndex.value].title + "'"
    }
    status += " - " + mode + " - conf " + confidencePercent.toString() + "% - nod=scroll, shake=tab, wink=open, blink=back"
        return status
}

// ---------------------------------------------------------------------------
// Entry point
// ---------------------------------------------------------------------------

function demoOptions(width: int, height: int): ApplicationOptions {
    return {
        appTitle: "Gaze UI Demo",
        frameWidth: width,
        frameHeight: height,
        enableDebug: true,
        graspUrl: getGraspProxyEnv(),
        onDeinitApp: () => {
            Libc.exit(0)
        },
    }
}

// Desktop (Linux/macOS) entry: `npm run run:demo` via the arkts runner.
export function main(): void {
    Libc.initCrashHandlers()
    RunApplication(GazeDemoApp, demoOptions(420, 820))
}

// Native launcher entry (Android/OHOS): the platform runtime resolves
// `arktsx.gaze.main.GazeLauncher` from the bundled abc and calls
// the static start(width, height) / enter() / stop() methods inherited from
// AppEntryLauncher.
export class GazeLauncher extends AppEntryLauncher {
    static start(width: long, height: long, userData: string): void {
        Libc.initCrashHandlers()
        AppEntryLauncher.start(new GazeUserView(width, height), userData)
    }
}

export class GazeUserView extends UserView {
    private readonly width: long
    private readonly height: long

    constructor(width: long, height: long) {
        super()
        this.width = width
        this.height = height
    }

    getApp(): ApplicationEntry {
        return applicationEntry(GazeDemoApp)
    }

    getOptions(): ApplicationOptions {
        return demoOptions(this.width.toInt(), this.height.toInt())
    }
}
