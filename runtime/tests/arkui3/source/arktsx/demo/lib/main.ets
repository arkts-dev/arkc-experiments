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

import { memo } from 'arkui.incremental.runtime.annotations'
import {
    Image,
    Alignment,
    ApplicationContext,
    ApplicationControl,
    AppEntryLauncher,
    ApplicationEntry,
    applicationEntry,
    ApplicationOptions,
    Button, ButtonCornersType, ButtonViewType, ButtonSizeType,
    Color,
    Column,
    ComboBox,
    Container,
    Divider,
    DividerAxis,
    OnClick,
    OnPointerDown,
    Orientation,
    rememberComboBoxState,
    Row,
    RunApplication,
    stroke,
    SizePolicy,
    Text,
    UserView,
    Window,
    WindowStyle,
    DropdownStyle,
    OnGrasp,
    parseGraspProxyString,
    CurrentTabSelectOnClick,
    CurrentTabSelected,
    TabController,
    TabDescriptor,
    ScrollableBasicFlowTabs,
    AmbientWindow,
    indents,
    withLocale,
    withLocalizedStrings,
    Locale,
    tr,
    ZStack,
    withOhosLightTheme,
    HapticScene,
    AmbientTheme
} from "arktsx.ui"
import { Cursor, Point, PointerEvent, FontStyle, Platform } from "arktsx.graphics"
import { RuntimeProfiler, RunEffect, rememberMutableState, remember, MutableState, Easing } from "arkui.incremental.runtime"
import { TabMain } from "./tabs/main"
import { TabTextArea } from "./tabs/textarea"
import { TabFilters } from "./tabs/filters"
import { TabCanvas } from "./tabs/canvas"
import { TabA2UI } from "./tabs/assistive"
import { TabFlowLayout } from "./tabs/flowLayout"
import { CalendarTab } from "./tabs/calendar"
import { TabMap } from "./tabs/map"
import { TabA2UIMap } from "./tabs/a2ui-map"
import { TabResources } from "./tabs/resources"
import { TabA2UIPlayground } from "./tabs/a2ui-playground"
import { TabVideo } from "./tabs/video"
import { TabAvatarGallery } from "./tabs/avatar-gallery"
import { TabAvatarInteractive } from "./tabs/avatar-interactive"
import { TabShaderGallery } from "./tabs/shader"
import { TabLazyScroll } from "./tabs/lazyScroll"
import { TabLayout } from "./tabs/layout"
import { TabDragHelper } from './tabs/dragHelper'
import { TabGraph } from "./tabs/graph"
import { TabTheme } from "./tabs/theming"
import { TabIcons } from "./tabs/icons"
import { Libc } from "arktsx.libc"
import { Process } from "arktsx.io"
import { TabWidgets } from "./tabs/widgets"
import { TabDevice } from "./tabs/device"
import { TabOverlay } from "./tabs/overlay"
import { TabWebView } from "./tabs/webview"
import { GraphicsFeatures } from './graphic-features'
import { loadDemoStrings } from './demoStrings'
import { $r } from './res/resources'
import { ResourceSandbox } from './resource-sandbox'
import { registerGav1Backend } from "arktsx.video-codec-gav1"

/**
 * Draggable title bar with integrated language selector.
 */
@memo
export function DraggableTitleBar(
    localeState: MutableState<Locale>
): void {
    Row({
        backgroundColor: Color.rgb(70, 130, 180),
        contentAlignment: Alignment.RightTop,
        contentGapStretched: true,
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        padding: indents(8, 4, 8, 4)
    }) {
        Image($r.drawables.demo, { width: 16, height: 16 })
        Text(tr("appTitle") + " (" + tr("dragHint") + ")", {
            fontSize: 14,
            fontStyle: FontStyle.BOLD,
            color: Color.White,
        })

        // Start interactive window move
        const window = AmbientWindow()
        OnPointerDown((event: PointerEvent) => {
            console.log(`[DraggableTitleBar] Pointer down at (${event.x}, ${event.y}) - starting window drag`)
            // @SuppressWarnings("implicit-truthiness")
            if (window) {
                window.startInteractiveMove()
            }
        })

        const langCombo = rememberComboBoxState(false)
        const ds: DropdownStyle = {
            heightPolicy: SizePolicy.Wrapped,
            contentAlignment: Alignment.StartCenter,
        }
        ComboBox(langCombo, 4, {
            width: 110,
            height: 22,
            dropdownStyle: ds,
        }, (item: int, selected: boolean) => {
            Container({
                color: Color.Transparent,
                padding: indents(6, 2),
                sizePolicy: SizePolicy.Wrapped,
            }) {
                if (item === 0) Text("English", { fontSize: 10, height: 16, color: AmbientTheme().colors.foreground.level1 })
                else if (item === 1) Text("Chinese", { fontSize: 10, height: 16, color: AmbientTheme().colors.foreground.level1 })
                else if (item === 2) Text("Russian", { fontSize: 10, height: 16, color: AmbientTheme().colors.foreground.level1 })
                else Text("Arabic", { fontSize: 10, height: 16, color: AmbientTheme().colors.foreground.level1 })

                if (!selected) {
                    OnClick(() => {
                        langCombo.selectedItem = item
                        langCombo.expanded = false
                        if (item === 0) { localeState.value = Locale.EN_US }
                        else if (item === 1) { localeState.value = Locale.ZH_CN }
                        else if (item === 2) { localeState.value = Locale.RU_RU }
                        else if (item === 3) { localeState.value = new Locale("ar") }
                    })
                }
            }
        })
    }
}

@memo
export function TabHeader(
    nameKey: string
): void {
    Divider({ axis: DividerAxis.Vertical, backgroundColor: Color.SteelBlue, height: 40 })
    Button({
        width: 100,
        height: 32,
        buttonCorners: ButtonCornersType.Rounded,
        buttonView: ButtonViewType.Filled,
        buttonSize: ButtonSizeType.Small,
        padding: indents(0, 0),
        stroke: stroke(CurrentTabSelected() ? 1.5f : 0),
        onClick: CurrentTabSelectOnClick(),
        cursor: Cursor.Pointer,
        hapticFeedback: HapticScene.SELECTION_CHANGED,
    }, () => {
        Text(tr(nameKey), {
            fontStyle: CurrentTabSelected()
                ? FontStyle.BOLD
                : FontStyle.NORMAL,
            fontSize: 11
        })
    })
}

const onlyOneUI = false
const graphicsSandbox = false
const resSandbox = false
const runtimeProfiler = false
const uiInspector = false

class TabDef {
    constructor(key: string, content: @memo () => void) {
        this.key = key
        this.content = content
    }
    key: string
    content: @memo () => void
}

// Single source of truth for all tabs — key + content function.
// Used both to build TabDescriptors and for grasp remote tab selection.
const ALL_TABS = [
    new TabDef("shaders", TabShaderGallery),
    new TabDef("avatars", TabAvatarGallery),
    new TabDef("interactive", TabAvatarInteractive),
    new TabDef("theming", TabTheme),
    new TabDef("widgets", TabWidgets),
    new TabDef("map", TabMap),
    new TabDef("graph", TabGraph),
    // new TabDef("calendar", CalendarTab),
    new TabDef("main", TabMain),
    new TabDef("icons", TabIcons),
    new TabDef("textarea", TabTextArea),
    new TabDef("overlay", TabOverlay),
    new TabDef("filters", TabFilters),
    new TabDef("lazyScroll", TabLazyScroll),
    new TabDef("layout", TabLayout),
    new TabDef("dragHelper", TabDragHelper),
    new TabDef("device", TabDevice),
    new TabDef("webview", TabWebView),
    new TabDef("video", TabVideo),
    new TabDef("flowLayout", TabFlowLayout),
    new TabDef("resources", TabResources),
    new TabDef("a2uiMap", TabA2UIMap),
    new TabDef("calculator", TabA2UI),
    new TabDef("a2uiPlayground", TabA2UIPlayground),
]

@memo
function MyApplication(context: ApplicationContext) {
    if (graphicsSandbox) {
        GraphicsFeatures()
        return
    }

    if (onlyOneUI) {
        TabA2UI()
        return
    }

    // Reactive locale state for in-app language switching
    const localeState = rememberMutableState<Locale>(Locale.EN_US)

    // Wrap the entire app in locale + strings context
    withLocale(localeState.value) {
        withLocalizedStrings(loadDemoStrings(localeState.value)) {

    const additionalWindowVisibility = rememberMutableState(false)
    Column({
        contentAlignment: Alignment.StartCenter,
        contentGap: 2,
    }) {
        DraggableTitleBar(localeState)
        if (resSandbox) {
            // TODO: make $r and LocalizedString work implicitly (for user) together
            RunEffect(localeState.value, (locale: Locale) => {
                const region: string = locale.region ?? ""
                const language: string = locale.language
                const divider: string = locale.region == "" ? "" : "_"
                $r.strings.setLocale(language.toLocaleLowerCase() + divider + region.toLocaleUpperCase())
            })
            ResourceSandbox()
            return
        }

        Column({
            contentGap: 2,
            color: Color.Transparent,
            sizePolicy: SizePolicy.Wrapped
        }) {
            const controller = remember(() => {
                const tabs = Array.of<TabDescriptor>()
                for (let i = 0; i < ALL_TABS.length; i++) {
                    const entry = ALL_TABS[i]
                    const key = entry.key
                    const content = entry.content
                    tabs.push({
                        header: @memo()() => { TabHeader(key) },
                        content: content,
                    })
                }
                if (!Platform.isMobile()) {
                    const canvasTab: TabDescriptor = {
                        header: @memo()() => {
                            Divider({ axis: DividerAxis.Vertical, backgroundColor: Color.SteelBlue, height: 40 })
                            Button({
                                width: 100,
                                height: 32,
                                buttonCorners: ButtonCornersType.Rounded,
                                buttonView: ButtonViewType.Filled,
                                buttonSize: ButtonSizeType.Small,
                                stroke: stroke((additionalWindowVisibility.value) ? 1.5f : 0),
                                onClick: (event: PointerEvent) => {
                                    additionalWindowVisibility.value = true
                                },
                            }, () => {
                                Text(tr("canvasWindow"), {
                                    fontStyle: additionalWindowVisibility.value
                                        ? FontStyle.BOLD
                                        : FontStyle.NORMAL,
                                    fontSize: 11
                                })
                            })
                        }
                    }
                    tabs.push(canvasTab)
                }
                const initialTab = Process.current().getEnv("ARKUI3_DEMO_TAB")
                let initialIndex = 0
                for (let i = 0; i < ALL_TABS.length; i++) {
                    if (ALL_TABS[i].key === initialTab) {
                        initialIndex = i
                        break
                    }
                }
                console.log(`[DEMO] Initial tab: ${ALL_TABS[initialIndex].key}`)
                return new TabController(tabs, {
                    initialIndex: initialIndex,
                    easing: Easing.EaseInOut,
                    duration: 1000,
                    zoomTo: 0,
                    slide: Orientation.Horizontal,
                    swipeEnabled: false,
                })
            })

            // Register grasp message listener for remote tab selection.
            // OnGrasp handles registration + cleanup via rememberDisposable.
            OnGrasp((data: jsonx.JsonElement): jsonx.JsonElement | undefined => {
                const tabElem = data.tryGetElement("tab")
                if (tabElem !== undefined && tabElem.jsonType === jsonx.JsonType.JsonString) {
                    const tabName = tabElem.asString()
                    let index = -1
                    for (let i = 0; i < ALL_TABS.length; i++) {
                        if (ALL_TABS[i].key === tabName) {
                            index = i
                            break
                        }
                    }
                    if (index >= 0) {
                        console.log(`[DEMO] grasp selected tab: ${tabName} (index ${index})`)
                        controller.select(index)
                        const response = new jsonx.JsonElement()
                        response.setElement("tab", jsonx.JsonElement.createString(tabName))
                        response.setElement("index", jsonx.JsonElement.createInteger(index))
                        return response
                    } else {
                        console.log(`[DEMO] grasp unknown tab: ${tabName}`)
                        const response = new jsonx.JsonElement()
                        response.setElement("error", jsonx.JsonElement.createString(`Unknown tab: ${tabName}`))
                        return response
                    }
                }
                return undefined
            })

            ScrollableBasicFlowTabs(controller)
            if (isHeadless()) {
                // onInitApp runs before the first window exists.
                RunEffect(controller, () => {
                    const control = context.getApplicationControl()
                    control.getFrameDataThen(() => { control.requestExit() })
                })
            }
        }
    }

    if (additionalWindowVisibility.value && !Platform.isMobile()) {
        Window({
            title: tr("additionalWindow"),
            onCloseRequest: () => {
                console.log("[DEMO] onCloseRequest")
                additionalWindowVisibility.value = false
            }
        } as WindowStyle) {
            Column({
                contentGap: 2,
            }) {
                DraggableTitleBar(localeState)
                TabCanvas()
            }
        }
    }

    }} // close withLocale + withLocalizedStrings
}

function isHeadless(): boolean {
    return Process.current().getEnv("HEADLESS") == "1" ? true : false
}

// Redact auth key from proxy string for safe logging.
function logSafeGraspProxy(proxy: string): string {
    const config = parseGraspProxyString(proxy)
    if (config !== undefined) {
        return `${config.name}@${config.host}:${config.port}`
    }
    return proxy
}

// Module scope so every entry point registers it (main-with-view.ets never
// calls main()). Registration only stores a factory — the generated peer loads
// the .so lazily, at first class use — so an unused backend costs nothing.
registerGav1Backend()

export function main(): void {
    Libc.initCrashHandlers()
    const headless = isHeadless()
    console.log(`[DEMO] Startup: headless=${headless}`)
    const options: ApplicationOptions = {
        appTitle: "ArkUI3 Demo",
        frameWidth: 1024,
        frameHeight: 768,
        enableDebug: true,
        headless: headless,
        graspUrl: (app: ApplicationContext): string | undefined => {
            const storage = app.getPersistentStorage()
            const stored = storage.get<string>("graspProxy", "")
            // @SuppressWarnings("constant-condition")
            if (stored !== undefined && stored.length > 0) {
                console.log(`[DEMO] Using stored grasp proxy: ${logSafeGraspProxy(stored)}`)
                return stored
            }
            const envProxy = Process.current().getEnv("GRASP_PROXY")
            if (envProxy.length > 0) {
                console.log(`[DEMO] Using env GRASP_PROXY: ${logSafeGraspProxy(envProxy)}`)
                return envProxy
            }
            console.log(`[DEMO] No grasp proxy configured`)
            return undefined
        },
        onDeinitApp: () => {
            console.log('[DEMO] on deinit app')
            Libc.exit(0)
        }
    }
    if (runtimeProfiler) RuntimeProfiler.enable()
    RunApplication(MyApplication, options)
}

export class DemoLauncher extends AppEntryLauncher {
    static start(width: long, height: long, userData: string): void {
        AppEntryLauncher.start(new DemoUserView(width, height), userData)
    }
}

// To load app with this entry point:
//   * load class DemoUserView
//   * instantiate it
//   * handle = AppEntry.start(view)
//   * call AppEntry.enter(handle) while it returns true
//   * call AppEntry.stop(handle) to dispose resources
export class DemoUserView extends UserView {
    private width: long
    private height: long

    constructor(width: long, height: long) {
        super()
        this.width = width
        this.height = height
        if (runtimeProfiler) RuntimeProfiler.enable()
    }

    getApp(): ApplicationEntry {
        return applicationEntry(MyApplication)
    }

    getOptions(): ApplicationOptions {
        return {
            appTitle: "ArkUI3 Demo",
            frameWidth: this.width.toInt(),
            frameHeight: this.height.toInt(),
            headless: isHeadless(),
            enableDebug: true,
            graspUrl: (app: ApplicationContext): string | undefined => {
                const storage = app.getPersistentStorage()
                const stored = storage.get<string>("graspProxy", "")
                if (stored.length > 0) {
                    console.log(`[DEMO] Using stored grasp proxy: ${logSafeGraspProxy(stored)}`)
                    return stored
                }
                const envProxy = Process.current().getEnv("GRASP_PROXY")
                if (envProxy.length > 0) {
                    console.log(`[DEMO] Using env GRASP_PROXY: ${logSafeGraspProxy(envProxy)}`)
                    return envProxy
                }
                console.log(`[DEMO] No grasp proxy configured`)
                return undefined
            },
            onDeinitApp: () => {
                console.log('[DEMO] on deinit app')
            }
        }
    }
}
