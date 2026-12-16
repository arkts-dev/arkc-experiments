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

import { memo } from 'arkui.incremental.runtime.annotations'
import { FontStyle } from 'arktsx.graphics'
import {
    Alignment,
    ApplicationContext,
    ApplicationControl,
    ApplicationEntry,
    applicationEntry,
    ApplicationOptions,
    Button,
    Color,
    Column,
    ComponentEvent,
    Divider,
    DividerAxis,
    focusBy,
    OnClick,
    Orientation,
    rememberFocusState,
    RunApplication,
    stroke,
    Text,
    UseStyle,
    TabController,
    TabDescriptor,
    CurrentTabSelectOnClick,
    CurrentTabSelected,
    withTheme,
    AmbientTheme,
    ScrollableBasicFlowTabs,
    UserView
} from "arktsx.ui"
import { rememberMutableState, remember, Easing } from "arkui.incremental.runtime"
import {
    A2UIThemeDark,
    A2UIThemeLight,
    SurfaceServerActionCallback,
    SurfaceRoot,
    ServerAction,
    SurfaceManager,
    currentSurfaceManager
} from "arktsx.a2ui"

import { Libc } from "arktsx.libc"
import { Process } from "arktsx.io"
import { TabAssistive } from "./tabs/assistive"
import { TabIcons } from "./tabs/icons"
import { TabModal } from "./tabs/modalTab"
import { TabTheme } from "./tabs/theming"
import { TabAirTickets } from "./tabs/airTickets"
import { TabMeal } from "./tabs/mealTab"
import { TabLayout } from "./tabs/layoutTab"
import { TabPizza } from "./tabs/pizzaTab"
import { TabWeather } from "./tabs/weather"
import { TabStocks } from "./tabs/stocks"
import { TabMap } from "./tabs/map"
import { TabImageMap } from "./tabs/imageMap"

function isHeadless(): boolean {
    return Process.current().getEnv("HEADLESS") == "1" ? true : false
}

export enum Tabs {
    Assistive = 0,
    Icons = 1,
    Modal = 2,
    AirTickets = 3,
    Meal = 4,
    Pizza = 5,
    Weather = 6,
    Stocks = 7,
    Map = 8,
    Layout = 9,
    ImageMap = 10,
    Theme = 11
}

@memo
export function TabHeader(
    name: string,
    @memo content?: () => void
): void {
    Divider({ axis: DividerAxis.Vertical, backgroundColor: Color.SteelBlue, height: 60 })
    Button({
        textStyle: { fontSize: 13 },
        width: 140,
        backgroundColor: CurrentTabSelected()
            ? AmbientTheme().colors.base.primary
            : AmbientTheme().colors.state.hover,
        stroke: stroke(CurrentTabSelected() ? 1.5f : 0),
        onClick: CurrentTabSelectOnClick(),
    }, () => {
        Text(name, {
            color: Color.White,
            fontStyle: CurrentTabSelected()
                ? FontStyle.BOLD
                : FontStyle.NORMAL
        })
        OnClick(CurrentTabSelectOnClick())
        content?.()
    })
}

@memo
function MyApplication(context: ApplicationContext) {
    const isDark = rememberMutableState<boolean>(false)
    withTheme(isDark.value ? A2UIThemeDark : A2UIThemeLight) {
        const focusable = rememberFocusState()
        const onServerAction: SurfaceServerActionCallback = (surface: string, event: ServerAction, manager: SurfaceManager) => {}
        SurfaceRoot(onServerAction) {
            Column({
                contentAlignment: Alignment.StartCenter,
                contentGap: 10,
                backgroundColor: AmbientTheme().colors.background.surface
            }) {
                const controller = remember(() => new TabController(Array.of<TabDescriptor>(
                    {
                        header: @memo()() => {
                            TabHeader("Assistive") {
                                focusBy(focusable)
                                UseStyle({
                                    onAppear: (event: ComponentEvent) => {
                                        console.log("[DEMO A2UI] Assistive button appeared")
                                        // focus component after graphics/style initialization
                                        focusable.focus()
                                    }
                                })
                            }
                        },
                        content: TabAssistive
                    },
                    {
                        header: @memo()() => { TabHeader("Icons") },
                        content: TabIcons
                    },
                    {
                        header: @memo()() => { TabHeader("Modal") },
                        content: TabModal
                    },
                    {
                        header: @memo()() => { TabHeader("Air Tickets") },
                        content: TabAirTickets
                    },
                    {
                        header: @memo()() => { TabHeader("Meal") },
                        content: TabMeal
                    },
                    {
                        header: @memo()() => { TabHeader("Pizza") },
                        content: TabPizza
                    },
                    {
                        header: @memo()() => { TabHeader("Weather") },
                        content: TabWeather
                    },
                    {
                        header: @memo()() => { TabHeader("Stocks") },
                        content: TabStocks
                    },
                    {
                        header: @memo()() => { TabHeader("Map") },
                        content: TabMap
                    },
                    {
                        header: @memo()() => { TabHeader("Layout") },
                        content: TabLayout
                    },
                    {
                        header: @memo()() => { TabHeader("ImageMap") },
                        content: TabImageMap
                    },
                    {
                        header: @memo()() => { TabHeader("Theme") },
                        content: TabTheme
                    },
                    {
                        header: @memo()() => {
                            Divider({ axis: DividerAxis.Vertical, backgroundColor: Color.SteelBlue, height: 60 })
                            Button({
                                width: 120,
                                stroke: stroke(1.5f),
                                onClick: () => {
                                    isDark.value = !isDark.value
                                },
                            }, () => {
                                Text(isDark.value ? "DARK" : "LIGHT", {
                                    fontStyle: isDark.value
                                        ? FontStyle.BOLD
                                        : FontStyle.NORMAL
                                })
                            })
                        }
                    }
                ), {
                    fadeTo: 0,
                    slide: Orientation.Horizontal,
                    easing: Easing.EaseInOut,
                    duration: 1000,
                }))

                ScrollableBasicFlowTabs(controller)
            }
        }
    }
}

export function main(): void {
    Libc.initCrashHandlers()
    RunApplication(MyApplication, {
        appTitle: "A2UI Demo",
        frameWidth: 1300,
        frameHeight: 700,
        enableDebug: true,
        headless: isHeadless(),
        onInitApp: (app: ApplicationContext) => {
            const control = app.getApplicationControl()
            // Previously done via RunApplication(...).then(control => ...) — the Promise
            // was resolved with the control at app init, which is exactly onInitApp.
            control.sendMessage("click", [200, 100])
        },
        onDeinitApp: () => {
            console.log('[DEMO] on deinit app')
        }
    })
}

export class A2uiUserView extends UserView {
    private width: long
    private height: long

    constructor(width: long, height: long) {
        super()
        this.width = width
        this.height = height
    }

    getApp(): ApplicationEntry {
        return applicationEntry(MyApplication)
    }

    getOptions(): ApplicationOptions {
        return {
            appTitle: "A2UI Demo",
            frameWidth: this.width.toInt(),
            frameHeight: this.height.toInt(),
            headless: isHeadless(),
            enableDebug: true,
            onDeinitApp: () => {
                console.log('[DEMO] on deinit app')
            }
        }
    }
}
