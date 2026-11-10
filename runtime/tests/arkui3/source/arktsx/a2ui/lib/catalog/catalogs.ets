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

/**
 * Built-in catalog definitions for A2UI Standard and HarmonyOS Extension protocols.
 * These lists define which component type names each catalog recognizes.
 */

/**
 * A2UI Standard Protocol component names (29 components).
 * Matches the basic catalog at https://a2ui.org/specification/v0_9/catalogs/basic/catalog.json
 * plus framework-specific extensions (Calendar, Map, Stocks, Weather, ImageMap,
 * SVGImage, Geometry, QrWidget, ThemeContainer, AdaptiveGrid).
 */
export const STANDARD_COMPONENT_NAMES: string[] = [
    // Layout
    "Row",
    "Column",
    "List",
    // Display
    "Text",
    "Image",
    "Icon",
    "Divider",
    // Interactive
    "Button",
    "TextField",
    "CheckBox",
    "Slider",
    "DateTimeInput",
    "ChoicePicker",
    // Container
    "Card",
    "Background",
    "Modal",
    "Tabs",
    "Swiper",
    // Advanced
    "Video",
    "AudioPlayer",
    // Non-standard (framework-specific)
    "Calendar",
    "Map",
    "Stocks",
    "Weather",
    "ImageMap",
    "SVGImage",
    "Geometry",
    "QrWidget",
    "ThemeContainer",
    "AdaptiveGrid",
    "CardGrid",
    "CardText",
    "CardSvg",
    "CardImage",
    "CardChoice",
    "CardInputField",
    "CardButton",
    "CardSlider",
    "FixedCard",
]

/**
 * HarmonyOS Extension Protocol component names (21 extended components).
 * Matches GenUI's ohos.a2ui.extended.catalog.
 *
 * Extended components use different property names from standard:
 * - Text uses "content" instead of "text"
 * - Image uses "src" instead of "url"
 * - Button uses "label" (direct string) instead of "child" (component ID ref)
 *
 * All extended components support "styles" and event handler arrays.
 */
export const EXTENDED_COMPONENT_NAMES: string[] = [
    // Layout (with styles support)
    "Row",
    "Column",
    "List",
    "Stack",
    "Grid",
    // Display (with styles support)
    "Text",
    "Image",
    "Divider",
    "Progress",
    // Interactive (with styles + event support)
    "Button",
    "TextInput",
    "Select",
    "Toggle",
    "Radio",
    "Checkbox",
    "CheckboxGroup",
    // Container (with styles + event support)
    "Tabs",
    "TabContent",
    "NavContainer",
    "Web",
    // Conditional
    "If",
]
