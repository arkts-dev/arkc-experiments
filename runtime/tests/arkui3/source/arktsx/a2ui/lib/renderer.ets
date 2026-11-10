/*
 * Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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
import { Repeat, RepeatByArray, toCallsiteID } from 'arkui.incremental.runtime'
import { ComponentDefinition, ChildrenTemplate, ComponentCommonOptions, CustomChildrenMode, CustomComponentDescriptor, CustomComponentRegistry, ComponentJsonParser, CustomChildWrapper, DataBinding } from "./types"
import { Button, ButtonOptions } from "./button"
import { Text, TextOptions } from "./text"
import { A2UIImage, ImageOptions } from "./image"
import { Icon, IconOptions } from "./icon"
import { Video, VideoOptions } from "./video"
import { Row, RowOptions } from "./row"
import { Column, ColumnOptions } from "./column"
import { List, ListOptions } from "./list"
import { AdaptiveGrid, AdaptiveGridCell, AdaptiveGridOptions } from "./adaptiveGrid"
import { CardGrid, CardGridOptions, CardText, CardTextOptions } from "./cardkit/cardGrid"
import { CardSvg, CardSvgOptions } from "./cardkit/cardSvg"
import { CardImage, CardImageOptions } from "./cardkit/cardImage"
import { CardChoice, CardChoiceOptions } from "./cardkit/cardChoice"
import { CardInputField, CardInputFieldOptions } from "./cardkit/cardInputField"
import { CardButton, CardButtonOptions } from "./cardkit/cardButton"
import { CardSlider, CardSliderOptions } from "./cardkit/cardSlider"
import { Card, CardOptions } from "./card"
import { FixedCard, FixedCardOptions } from "./cardkit/fixedCard"
import { Background, BackgroundOptions } from "./background"
import { Tabs, TabsOptions } from "./tabs"
import { Modal, ModalOptions } from "./modal"
import { Divider, DividerOptions } from "./divider"
import { TextField, TextFieldOptions } from "./textfield"
import { CheckBox, CheckBoxOptions } from "./checkbox"
import { ChoicePicker, ChoicePickerOptions } from "./choicepicker"
import { Slider, SliderOptions } from "./slider"
import { DateTimeInput, DateTimeInputOptions } from "./datetimeinput"
import { Calendar, CalendarOptions } from "./calendar"
import { A2UIMap, A2UIMapOptions } from "./map"
import { Stocks, StocksOptions } from "./stocks"
import { A2UIWeather, WeatherOptions } from "./weather"
import { ImageMap, ImageMapOptions } from "./image-map"
import { ThemeContainer, ThemeOptions } from "./a2uiThemeMaker"
import { AudioPlayer, AudioPlayerOptions } from "./audioplayer"
import { A2UISVGImage, SVGImageOptions } from "./svgImage"
import { Swiper, SwiperOptions } from "./swiper"
import { QrWidget, QrWidgetOptions } from "./qrwidget"
import { Geometry, GeometryOptions } from "./geometry"
import { Component, Color, SizePolicy } from "arktsx.ui"
import { currentSurfaceState, provideBaseDynamicValuePath, currentDynamicValueResolver } from "./state"

// Extended component imports
import { ExtendedText, ExtendedTextOptions } from "./extended/text"
import { ExtendedButton, ExtendedButtonOptions } from "./extended/button"
import { ExtendedImage, ExtendedImageOptions } from "./extended/image"
import { ExtendedRow, ExtendedRowOptions } from "./extended/row"
import { ExtendedColumn, ExtendedColumnOptions } from "./extended/column"
import { ExtendedList, ExtendedListOptions } from "./extended/list"
import {
    ExtendedTextInput, ExtendedTextInputOptions,
    ExtendedIf, ExtendedIfOptions,
    ExtendedToggle, ExtendedToggleOptions,
    ExtendedProgress, ExtendedProgressOptions,
    ExtendedStack, ExtendedStackOptions,
    ExtendedGrid, ExtendedGridOptions,
    ExtendedDivider, ExtendedDividerOptions,
    ExtendedRadio, ExtendedRadioOptions,
    ExtendedCheckbox, ExtendedCheckboxOptions,
    ExtendedCheckboxGroup, ExtendedCheckboxGroupOptions,
    ExtendedSelect, ExtendedSelectOptions,
    ExtendedTabs, ExtendedTabsOptions,
    ExtendedTabContent, ExtendedTabContentOptions,
    ExtendedNavContainer, ExtendedNavContainerOptions,
    ExtendedWeb, ExtendedWebOptions,
} from "./extended/other"
import { ExtendedTicker, ExtendedTickerOptions } from "./extended/ticker"

/**
 * Register all built-in A2UI components into the given registry.
 * Call this once when creating a SurfaceManager.
 */
export function registerBuiltinComponents(registry: CustomComponentRegistry): void {
    registry.register(new CustomComponentDescriptor("Button", CustomChildrenMode.OnlyFirst,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {
            Button(props as ButtonOptions, content ?? @memo () => {})
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => ButtonOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("Text", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {
            Text(props as TextOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => TextOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("Image", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {
            A2UIImage(props as ImageOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => ImageOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("Icon", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {
            Icon(props as IconOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => IconOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("Video", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {
            Video(props as VideoOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => VideoOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("Row", CustomChildrenMode.AllowTemplate,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {
            Row(props as RowOptions, content ?? @memo () => {})
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => RowOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("Column", CustomChildrenMode.AllowTemplate,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {
            Column(props as ColumnOptions, content ?? @memo () => {})
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => ColumnOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("List", CustomChildrenMode.AllowTemplate,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {
            List(props as ListOptions, content ?? @memo () => {})
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => ListOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("AdaptiveGrid", CustomChildrenMode.AllowTemplate,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {
            AdaptiveGrid(props as AdaptiveGridOptions, content ?? @memo () => {})
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => AdaptiveGridOptions.fromJSON(json),
        // Every child renders inside its own grid cell; spans come from the
        // child's common catalog properties (columnSpan/rowSpan, like weight).
        @memo (childProps: ComponentCommonOptions, @memo childRender: () => void): void => {
            AdaptiveGridCell(childProps, childRender)
        }
    ))
    registry.register(new CustomComponentDescriptor("CardGrid", CustomChildrenMode.AllowTemplate,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {
            CardGrid(props as CardGridOptions, content ?? @memo () => {})
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => CardGridOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("CardButton", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {
            CardButton(props as CardButtonOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => CardButtonOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("CardInputField", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {
            CardInputField(props as CardInputFieldOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => CardInputFieldOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("CardSlider", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {
            CardSlider(props as CardSliderOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => CardSliderOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("CardSvg", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {
            CardSvg(props as CardSvgOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => CardSvgOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("CardImage", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {
            CardImage(props as CardImageOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => CardImageOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("CardChoice", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {
            CardChoice(props as CardChoiceOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => CardChoiceOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("CardText", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {
            CardText(props as CardTextOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => CardTextOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("Card", CustomChildrenMode.OnlyFirst,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {
            Card(props as CardOptions, content ?? @memo () => {})
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => CardOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("FixedCard", CustomChildrenMode.OnlyFirst,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {
            FixedCard(props as FixedCardOptions, content ?? @memo () => {})
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => FixedCardOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("Background", CustomChildrenMode.AllowTemplate,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {
            Background(props as BackgroundOptions, content ?? @memo () => {})
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => BackgroundOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("Tabs", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {
            Tabs(props as TabsOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => TabsOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("Modal", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {
            Modal(props as ModalOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => ModalOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("Divider", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {
            Divider(props as DividerOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => DividerOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("TextField", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {
            TextField(props as TextFieldOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => TextFieldOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("CheckBox", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {
            CheckBox(props as CheckBoxOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => CheckBoxOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("ChoicePicker", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {
            ChoicePicker(props as ChoicePickerOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => ChoicePickerOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("Slider", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {
            Slider(props as SliderOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => SliderOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("DateTimeInput", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {
            DateTimeInput(props as DateTimeInputOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => DateTimeInputOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("Calendar", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {
            Calendar(props as CalendarOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => CalendarOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("Map", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {
            A2UIMap(props as A2UIMapOptions, content ?? @memo () => {})
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => A2UIMapOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("Stocks", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {
            Stocks(props as StocksOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => StocksOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("Weather", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {
            A2UIWeather(props as WeatherOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => WeatherOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("ImageMap", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {
            ImageMap(props as ImageMapOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => ImageMapOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("ThemeContainer", CustomChildrenMode.AllowTemplate,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {
            ThemeContainer(props as ThemeOptions, content ?? @memo () => {})
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => ThemeOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("AudioPlayer", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {
            AudioPlayer(props as AudioPlayerOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => AudioPlayerOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("SVGImage", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {
            A2UISVGImage(props as SVGImageOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => SVGImageOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("Swiper", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {
            Swiper(props as SwiperOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => SwiperOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("QrWidget", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {
            QrWidget(props as QrWidgetOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => QrWidgetOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("Geometry", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {
            Geometry(props as GeometryOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => GeometryOptions.fromJSON(json)
    ))
}

/**
 * Register all HarmonyOS Extension Protocol components into the given registry.
 * These use different property names from standard (content vs text, src vs url, label vs child)
 * and support styles + event handlers.
 */
export function registerExtendedComponents(registry: CustomComponentRegistry): void {
    registry.register(new CustomComponentDescriptor("Text", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {
            ExtendedText(props as ExtendedTextOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => ExtendedTextOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("Button", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions): void => {
            ExtendedButton(props as ExtendedButtonOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => ExtendedButtonOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("Image", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {
            ExtendedImage(props as ExtendedImageOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => ExtendedImageOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("Row", CustomChildrenMode.AllowTemplate,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {
            ExtendedRow(props as ExtendedRowOptions, content ?? @memo () => {})
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => ExtendedRowOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("Column", CustomChildrenMode.AllowTemplate,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {
            ExtendedColumn(props as ExtendedColumnOptions, content ?? @memo () => {})
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => ExtendedColumnOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("List", CustomChildrenMode.AllowTemplate,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {
            ExtendedList(props as ExtendedListOptions, content ?? @memo () => {})
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => ExtendedListOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("TextInput", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions): void => { ExtendedTextInput(props as ExtendedTextInputOptions) },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => ExtendedTextInputOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("If", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions): void => { ExtendedIf(props as ExtendedIfOptions) },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => ExtendedIfOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("Toggle", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions): void => { ExtendedToggle(props as ExtendedToggleOptions) },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => ExtendedToggleOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("Progress", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions): void => { ExtendedProgress(props as ExtendedProgressOptions) },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => ExtendedProgressOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("Stack", CustomChildrenMode.AllowTemplate,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {
            ExtendedStack(props as ExtendedStackOptions, content ?? @memo () => {})
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => ExtendedStackOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("Grid", CustomChildrenMode.AllowTemplate,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {
            ExtendedGrid(props as ExtendedGridOptions, content ?? @memo () => {})
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => ExtendedGridOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("Divider", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions): void => { ExtendedDivider(props as ExtendedDividerOptions) },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => ExtendedDividerOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("Radio", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions): void => { ExtendedRadio(props as ExtendedRadioOptions) },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => ExtendedRadioOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("Checkbox", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions): void => { ExtendedCheckbox(props as ExtendedCheckboxOptions) },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => ExtendedCheckboxOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("CheckboxGroup", CustomChildrenMode.AllowTemplate,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {
            ExtendedCheckboxGroup(props as ExtendedCheckboxGroupOptions, content ?? @memo () => {})
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => ExtendedCheckboxGroupOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("Select", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions): void => { ExtendedSelect(props as ExtendedSelectOptions) },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => ExtendedSelectOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("Tabs", CustomChildrenMode.AllowTemplate,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {
            ExtendedTabs(props as ExtendedTabsOptions, content ?? @memo () => {})
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => ExtendedTabsOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("TabContent", CustomChildrenMode.AllowTemplate,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {
            ExtendedTabContent(props as ExtendedTabContentOptions, content ?? @memo () => {})
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => ExtendedTabContentOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("NavContainer", CustomChildrenMode.AllowTemplate,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {
            ExtendedNavContainer(props as ExtendedNavContainerOptions, content ?? @memo () => {})
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => ExtendedNavContainerOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("Web", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions): void => { ExtendedWeb(props as ExtendedWebOptions) },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => ExtendedWebOptions.fromJSON(json)
    ))
    registry.register(new CustomComponentDescriptor("Ticker", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions): void => { ExtendedTicker(props as ExtendedTickerOptions) },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => ExtendedTickerOptions.fromJSON(json)
    ))
}

/**
 * Recursive render of the component with its children.
 * Uses the component registry for all types (built-in and custom).
 */
@memo
export function renderComponent(type: string, props: ComponentCommonOptions, children: string[] | ChildrenTemplate): void {
    const registry = currentSurfaceState().customComponents
    const descriptor = registry?.get(type)
    if (descriptor) {
        const mode = descriptor.childrenMode
        // Hoisted to straight-line code: closure capture would lose the
        // `if (descriptor)` narrowing (ArkTS codegen does not narrow captured locals).
        const wrapChild = descriptor.wrapChild
        // Props already resolved by registry.parseOptions (typed for built-ins, rawJson for custom)
        descriptor.renderFunction(props,
            mode !== CustomChildrenMode.None
                ? @memo () => { renderChildren(children, mode, wrapChild) }
                : undefined)
    } else {
        console.log(`[A2UIRenderer] unknown component "${type}", rendering yellow fallback`)
        Component({color: Color.Yellow, sizePolicy: SizePolicy.Stretched})
    }
}

/**
 * Render one child component, optionally wrapped by the parent's per-child
 * wrapper (e.g. AdaptiveGrid wraps every child in a GridItem cell).
 */
@memo
function renderChildComponent(component: ComponentDefinition, wrap: CustomChildWrapper | undefined): void {
    if (wrap !== undefined) {
        // `wrap` is a @memo param: the guard does not narrow it for codegen,
        // so the `!` is load-bearing.
        wrap!(component.props, @memo (): void => {
            renderComponent(component.type, component.props, component.children)
        })
    } else {
        renderComponent(component.type, component.props, component.children)
    }
}

@memo
function renderChildren(children: string[] | ChildrenTemplate, mode: CustomChildrenMode, wrapChild?: CustomChildWrapper): void {
    if (children instanceof ChildrenTemplate) {
        if (mode === CustomChildrenMode.AllowTemplate) {
            // `children` is a @memo param: instanceof does not narrow it for
            // codegen, so the casts are load-bearing.
            let template = children as ChildrenTemplate
            renderChildrenFromTemplate(template.templateId, template.path, wrapChild)
        }
    } else {
        const childList = children as string[]
        if (mode === CustomChildrenMode.OnlyFirst) {
            if (childList.length > 0) {
                renderChild(childList[0])
            }
        } else if (childList.length > 0) {
            renderChildrenFromArray(childList, wrapChild)
        }
    }
}

/**
 * Render children if they exist
 */
@memo
function renderChildrenFromArray(children: string[], wrapChild?: CustomChildWrapper): void {
    if (children.length > 0) {
        const surfaceState = currentSurfaceState()
        // Lazy-attach: children may be referenced by the parent before their
        // Create arrives (streaming). Render only the ones that exist; the
        // missing ids are dropped here, and getById's miss path subscribes this
        // memo to the components version — when the component is created, this
        // re-runs, the id re-enters the array, and RepeatByArray creates a new
        // slot for it (an added item, unlike a key rewrite on a cached slot,
        // which the repeat would skip).
        const present: string[] = []
        for (let i: int = 0; i < children.length; i++) {
            const child = children[i]
            if (surfaceState.getById(child) !== undefined) {
                present.push(child)
            }
        }
        if (present.length === 0) return
        RepeatByArray<string>(
            present,
            (child: string, index: int) => toCallsiteID(child),
            (child: string, index: int): void => {
                const component = surfaceState.getById(child)
                if (component != undefined) {
                    renderChildComponent(component, wrapChild)
                }
            }
        )
    }
}

/**
 * Render children from the given template component, setting base path for children
 */
@memo
function renderChildrenFromTemplate(templateId: string, path: string, wrapChild?: CustomChildWrapper): void {
    const surfaceState = currentSurfaceState()
    const template = surfaceState.getById(templateId)
    if (template) {
        // ArkTS drops the undefined-narrowing inside the nested closures below,
        // so bind a non-optional alias while the guard still applies.
        const resolvedTemplate: ComponentDefinition = template
        const resolver = currentDynamicValueResolver()
        const count = resolver.resolveDynamicNumber(new DataBinding(path + "/$$length")) ?? 0.0;
        Repeat(count.toInt(), (index: int) => {
            provideBaseDynamicValuePath(path + "/" + index) {
                renderChildComponent(resolvedTemplate, wrapChild)
            }
        })
    }
}

/**
 * Render children if they exist
 */
@memo
export function renderChild(child: string): void {
    const surfaceState = currentSurfaceState()
    const component = surfaceState.getById(child)
    if (component != undefined) {
        renderComponent(component.type, component.props, component.children)
    }
}
