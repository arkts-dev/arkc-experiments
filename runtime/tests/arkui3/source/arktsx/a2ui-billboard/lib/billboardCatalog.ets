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
import { CustomComponentDescriptor, CustomChildrenMode, ComponentCommonOptions, SurfaceManager, CustomComponentRegistry } from "arktsx.a2ui"
import { PRESO_COMPONENT_NAMES, registerPresoComponents } from "./presoCatalog"
import {
    BillboardSlideCanvasOptions,
    BillboardSlideCanvas,
} from "./components/canvas"
import {
    BillboardKickerOptions,
    BillboardKicker,
    BillboardDisplayTextOptions,
    BillboardDisplayText,
    BillboardTextOptions,
    BillboardText,
} from "./components/text"
import {
    BillboardKpiStatOptions,
    BillboardKpiStat,
    BillboardStatRowOptions,
    BillboardStatRow,
} from "./components/stats"
import {
    BillboardPanelOptions,
    BillboardPanel,
    BillboardPanelRowOptions,
    BillboardPanelRow,
    BillboardCalloutOptions,
    BillboardCallout,
} from "./components/panels"
import {
    BillboardBackgroundOptions,
    BillboardBackground,
} from "./components/background"
import {
    BillboardChartOptions,
    BillboardChart,
} from "./components/chart"
import {
    BillboardStepsFlowOptions,
    BillboardStepsFlow,
    BillboardQuoteOptions,
    BillboardQuote,
    BillboardSplitLayoutOptions,
    BillboardSplitLayout,
} from "./components/flows"
import {
    BillboardMarqueeOptions,
    BillboardMarquee,
    BillboardClockOptions,
    BillboardClock,
    BillboardRotatorOptions,
    BillboardRotator,
} from "./components/signage"
import {
    BillboardColumnOptions,
    BillboardColumn,
    BillboardRowOptions,
    BillboardRow,
} from "./components/containers"
import {
    BillboardTimelineOptions,
    BillboardTimeline,
    BillboardScreenshotWallOptions,
    BillboardScreenshotWall,
    BillboardFigureColumnsOptions,
    BillboardFigureColumns,
    BillboardTakeawayOptions,
    BillboardTakeaway,
    BillboardNumberedPointsOptions,
    BillboardNumberedPoints,
} from "./components/report"
import {
    BillboardSceneOptions,
    BillboardScene,
} from "./components/scene"

// The billboard catalog: the A2UI extended protocol plus 21 signage components
// wrapping preso's presentation vocabulary and a Scene component wrapping the
// arktsx.scene 3D DSL. Registered into a SurfaceManager's BOTH registries so
// billboard components resolve regardless of which catalogId the server's
// createSurface names.

/** Catalog id advertised to smarty (see smarty's a2ui-catalogs/billboard). */
export const BILLBOARD_CATALOG_ID: string = "ohos.a2ui.billboard.catalog"

/** Billboard component type names, in catalog-doc order. */
export const BILLBOARD_COMPONENT_NAMES: string[] = [
    // Canvases & typography
    "SlideCanvas",
    "Kicker",
    "DisplayText",
    // Stats
    "KpiStat",
    "StatRow",
    // Surfaces
    "Panel",
    "PanelRow",
    "Callout",
    // Backdrops & data viz
    "Background",
    "Chart",
    // Content blocks
    "StepsFlow",
    "Quote",
    "SplitLayout",
    // Status-report blocks
    "Timeline",
    "ScreenshotWall",
    "FigureColumns",
    "Takeaway",
    "NumberedPoints",
    // Signage primitives
    "Marquee",
    "Clock",
    "Rotator",
    // 3D scene (sceneCatalog vocabulary — the arktsx.scene DSL)
    "Scene",
    // The rest of the preso vocabulary (presoCatalog.ets)
    ...PRESO_COMPONENT_NAMES,
]

/** The full billboard catalog into one registry — see [BillboardSurfaceManager]. */
export function registerBillboardRegistry(registry: CustomComponentRegistry): void {
    // The preso-vocabulary components (slide scaffolds, dense report blocks,
    // tables, diagrams, media, animated numbers) — registered first so the
    // core catalog's Column/Row swap below still wins where they overlap.
    registerPresoComponents(registry)
    // Column/Row are registered LAST so they REPLACE the extended-protocol
    // entries: the extended ones look up ThemeStyle("Flow", …) style makers
    // the signage themes don't carry; these framework-based ones are
    // theme-agnostic. Billboard surfaces are self-contained, so the swap
    // costs nothing.
    registry.register(new CustomComponentDescriptor("Column", CustomChildrenMode.AllowTemplate,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {
            BillboardColumn(props as BillboardColumnOptions, content)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => BillboardColumnOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("Row", CustomChildrenMode.AllowTemplate,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {
            BillboardRow(props as BillboardRowOptions, content)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => BillboardRowOptions.fromJSON(json)
    ))
    // Text is replaced LAST for the same reason as Column/Row above: the DSL's
    // TextContent emits the base-protocol shape (`text` + `variant`), which the
    // extended registry's own Text (`content`) cannot parse — every TextContent
    // on a billboard surface silently vanished, and a registry disagreement on
    // the feed surface crashed the renderer on the options cast.
    registry.register(new CustomComponentDescriptor("Text", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {
            BillboardText(props as BillboardTextOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => BillboardTextOptions.fromJSON(json)
    ))
    registerBillboardSignageRegistry(registry)
}

/** The 21 signage components, without the Column/Row override — see [registerBillboardSignage].
 *  `includeBackground` gates the billboard `Background` backdrop. Chat hosts pass `false` so their
 *  own theme-aware `Background` (arktsx/a2ui/lib/background.ets) is used instead of the billboard
 *  one, which would force the dark signage palette onto its whole subtree. */
function registerBillboardSignageRegistry(registry: CustomComponentRegistry, includeBackground: boolean = true): void {
    registry.register(new CustomComponentDescriptor("SlideCanvas", CustomChildrenMode.AllowTemplate,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {
            BillboardSlideCanvas(props as BillboardSlideCanvasOptions, content)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => BillboardSlideCanvasOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("Kicker", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions): void => {
            BillboardKicker(props as BillboardKickerOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => BillboardKickerOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("DisplayText", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions): void => {
            BillboardDisplayText(props as BillboardDisplayTextOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => BillboardDisplayTextOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("KpiStat", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions): void => {
            BillboardKpiStat(props as BillboardKpiStatOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => BillboardKpiStatOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("StatRow", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions): void => {
            BillboardStatRow(props as BillboardStatRowOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => BillboardStatRowOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("Panel", CustomChildrenMode.AllowTemplate,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {
            BillboardPanel(props as BillboardPanelOptions, content)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => BillboardPanelOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("PanelRow", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions): void => {
            BillboardPanelRow(props as BillboardPanelRowOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => BillboardPanelRowOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("Callout", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions): void => {
            BillboardCallout(props as BillboardCalloutOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => BillboardCalloutOptions.fromJSON(json)
    ))
    if (includeBackground) {
        registry.register(new CustomComponentDescriptor("Background", CustomChildrenMode.AllowTemplate,
            @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {
                BillboardBackground(props as BillboardBackgroundOptions, content)
            },
            (json: jsonx.JsonElement): ComponentCommonOptions | undefined => BillboardBackgroundOptions.fromJSON(json)
        ))
    }
    registry.register(new CustomComponentDescriptor("Chart", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions): void => {
            BillboardChart(props as BillboardChartOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => BillboardChartOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("StepsFlow", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions): void => {
            BillboardStepsFlow(props as BillboardStepsFlowOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => BillboardStepsFlowOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("Quote", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions): void => {
            BillboardQuote(props as BillboardQuoteOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => BillboardQuoteOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("SplitLayout", CustomChildrenMode.AllowTemplate,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {
            BillboardSplitLayout(props as BillboardSplitLayoutOptions, content)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => BillboardSplitLayoutOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("Marquee", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions): void => {
            BillboardMarquee(props as BillboardMarqueeOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => BillboardMarqueeOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("Clock", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions): void => {
            BillboardClock(props as BillboardClockOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => BillboardClockOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("Rotator", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions): void => {
            BillboardRotator(props as BillboardRotatorOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => BillboardRotatorOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("Timeline", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions): void => {
            BillboardTimeline(props as BillboardTimelineOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => BillboardTimelineOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("ScreenshotWall", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions): void => {
            BillboardScreenshotWall(props as BillboardScreenshotWallOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => BillboardScreenshotWallOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("FigureColumns", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions): void => {
            BillboardFigureColumns(props as BillboardFigureColumnsOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => BillboardFigureColumnsOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("Takeaway", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions): void => {
            BillboardTakeaway(props as BillboardTakeawayOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => BillboardTakeawayOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("NumberedPoints", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions): void => {
            BillboardNumberedPoints(props as BillboardNumberedPointsOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => BillboardNumberedPointsOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("Scene", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions): void => {
            BillboardScene(props as BillboardSceneOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => BillboardSceneOptions.fromJSON(json)
    ))
}

/**
 * Registers the billboard catalog on a SurfaceManager — both the standard and
 * extended registries, so billboard components render under any catalogId the
 * server picks for its createSurface. Call before the first surface arrives.
 */
export function registerBillboardComponents(manager: SurfaceManager): void {
    registerBillboardRegistry(manager.customComponents)
    registerBillboardRegistry(manager.extendedComponents)
}

/**
 * Registers only the billboard signage components into the host's standard
 * registry — for clients (like chat) that already provide standard
 * Column/Row/Text/Image and only need the signage vocabulary. Does NOT override
 * Column/Row/Background, so the host's standard layout and theme-aware
 * Background (arktsx/a2ui/lib/background.ets) are preserved — a billboard
 * Background would force the dark signage palette onto the card subtree.
 */
export function registerBillboardSignage(manager: SurfaceManager): void {
    registerBillboardSignageRegistry(manager.customComponents, false)
}
