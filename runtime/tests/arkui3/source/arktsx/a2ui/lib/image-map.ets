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
    rememberMutableState,
    RunEffect,
    RepeatByArray,
} from "arkui.incremental.runtime"
import {
    a2uiIdProps,
    CatalogComponentCommonOptions,
    DynamicParser,
    DynamicString,
    DynamicValue,
    ServerAction,
    UseA2UIStyle
} from "./types"
import { currentDynamicValueResolver, currentSurfaceState } from "./state"
import {
    DataLoader,
    ImageCore as ArkImageCore,
    ImageFit,
    UseStyle,
    UseComponentInfo,
    Component,
    UseLayout,
    Container,
    Layouts,
    makeSkoalaImagePainter,
    Color,
    ThemeStyle,
    ImagePainter,
    OnClick,
    stroke,
    Text as ArkText,
    Alignment,
} from "arktsx.ui"
import {
    Image as GrImage,
    Data,
    PointerEvent,
} from "arktsx.graphics"
import { renderChild } from "./renderer"

function stringHash(s: string): int {
    let hash: int = 5381
    for (let i = 0; i < s.length; i++) {
        hash = (hash * 33) ^ s.charCodeAt(i).toInt()
    }
    return hash
}

/**
 * Clickable area within an image map.
 * Points are raw OCR 4-corner pixel coordinates. Normalized at render time.
 */
export interface ClickableArea {
    id: string              // Component ID rendered by ImageMap at this position
    points: number[][]      // [[x1,y1], [x2,y2], [x3,y3], [x4,y4]] in pixel coordinates
}


/** Normalized [0,1] bounding box for an area, computed from pixel points at render time. */
interface AreaBox {
    id: string
    x: number
    y: number
    width: number
    height: number
}

export class ImageMapOptions extends CatalogComponentCommonOptions {
    url: DynamicString
    areas: ClickableArea[] = []
    width?: number = undefined
    height?: number = undefined

    constructor() {
        super()
        this.url = ""
    }

    constructor(id: string, url: DynamicString, areas: ClickableArea[]) {
        super(id)
        this.url = url
        this.areas = areas
    }

    static fromJSON(jsonElement: jsonx.JsonElement): ImageMapOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) {
            return undefined
        }

        const commonOptions = CatalogComponentCommonOptions.fromJSON(jsonElement)
        if (commonOptions === undefined) {
            return undefined
        }

        const urlElem = jsonElement.tryGetElement("url")
        if (urlElem === undefined) {
            return undefined
        }

        const url = DynamicParser.parseDynamicString(urlElem)
        if (url === undefined) {
            return undefined
        }

        const options = new ImageMapOptions(commonOptions.id, url, [])
        options.accessibility = commonOptions.accessibility
        options.weight = commonOptions.weight
        options.columnSpan = commonOptions.columnSpan
        options.rowSpan = commonOptions.rowSpan

        // Parse areas from component data
        const areasElem = jsonElement.tryGetElement("areas")
        if (areasElem !== undefined && areasElem.jsonType === jsonx.JsonType.JsonArray) {
            const areasArray = areasElem.asArray()
            for (const areaElem of areasArray) {
                if (areaElem.jsonType === jsonx.JsonType.JsonObject) {
                    const idElem = areaElem.tryGetElement("id")
                    const pointsElem = areaElem.tryGetElement("points")

                    if (idElem !== undefined && pointsElem !== undefined &&
                        idElem.jsonType === jsonx.JsonType.JsonString &&
                        pointsElem.jsonType === jsonx.JsonType.JsonArray) {

                        const pointsArray = pointsElem.asArray()
                        const points: number[][] = []
                        for (const pointElem of pointsArray) {
                            if (pointElem.jsonType === jsonx.JsonType.JsonArray) {
                                const ptArray = pointElem.asArray()
                                if (ptArray.length >= 2) {
                                    points.push([ptArray[0].asDouble(), ptArray[1].asDouble()])
                                }
                            }
                        }
                        if (points.length > 0) {
                            options.areas.push({
                                id: idElem.asString(),
                                points
                            })
                        }
                    }
                }
            }
        }

        // Optional width/height
        const widthElem = jsonElement.tryGetElement("width")
        if (widthElem !== undefined && widthElem.jsonType === jsonx.JsonType.JsonNumber) {
            options.width = widthElem.asDouble()
        }

        const heightElem = jsonElement.tryGetElement("height")
        if (heightElem !== undefined && heightElem.jsonType === jsonx.JsonType.JsonNumber) {
            options.height = heightElem.asDouble()
        }

        return options
    }
}

/**
 * Create an ImagePainter from loaded Data, memoized so the incremental runtime
 * can properly manage the painter lifecycle (same pattern as image.ets).
 */
@memo
function imageMapPainterFromData(data: Data): ImagePainter {
    let image = GrImage.makeFromEncodedData(data)
    return makeSkoalaImagePainter(image)
}

/**
 * Normalize area pixel coordinates to [0,1] bounding boxes relative to the
 * image's natural dimensions. Avoids spread operator for ArkTS compatibility.
 */
@memo
function computeAreaBoxes(areas: ClickableArea[], imgWidth: number, imgHeight: number): AreaBox[] {
    const result: AreaBox[] = []
    for (const area of areas) {
        const pts = area.points
        if (pts.length < 2) continue
        let minX = Infinity
        let maxX = -Infinity
        let minY = Infinity
        let maxY = -Infinity
        for (const pt of pts) {
            const nx = pt[0] / imgWidth
            const ny = pt[1] / imgHeight
            if (nx < minX) minX = nx
            if (nx > maxX) maxX = nx
            if (ny < minY) minY = ny
            if (ny > maxY) maxY = ny
        }
        result.push({
            id: area.id,
            x: minX,
            y: minY,
            width: maxX - minX,
            height: maxY - minY
        })
    }
    return result
}

@memo
export function ImageMap(options: ImageMapOptions): void {
    const resolver = currentDynamicValueResolver()
    const surfaceState = currentSurfaceState()
    // @SuppressWarnings("implicit-truthiness")
    const url: string = resolver ? resolver.resolveDynamicString(options.url) ?? "" : (options.url as string)

    UseComponentInfo({name: "A2UIImageMap", hint: url, properties: a2uiIdProps(options.id)})

    // Track container and image dimensions for hit testing
    const defaultWidth = options.width ?? 400
    const defaultHeight = options.height ?? 300

    // Visual feedback for click: stores the last-clicked area id so the area
    // can render a highlighted stroke. Reactivity: reading .value below inside
    // a content lambda subscribes that scope, and writing here marks it dirty.
    const clickedArea = rememberMutableState<string>("")

    // Load image data via DataLoader (uses HttpBinaryFetcher for HTTP URLs)
    const imageData = rememberMutableState<Data | undefined>(undefined)
    RunEffect(url, (urlValue: string): void => {
        DataLoader.load(urlValue).then((dataValue: Data): void => {
            imageData.value = dataValue
        }).catch((err: Error): void => {
            console.error(`[ImageMap] load error for ${url}: ${err}`)
        })
    })

    const data = imageData.value

    if (data !== undefined) {
        // Create painter via @memo function — same pattern as A2UIImage in image.ets.
        // The incremental runtime requires memoization for proper painter lifecycle
        // management and reactive re-rendering when image data arrives.
        const painter = imageMapPainterFromData(data)
        const imgWidth = painter.width
        const imgHeight = painter.height

        // Normalize area points from pixel coordinates to [0,1] bounding boxes.
        const areaBoxes = computeAreaBoxes(options.areas, imgWidth, imgHeight)

        const targetWidth = options.width ?? defaultWidth
        const targetHeight = options.height ?? defaultHeight

        // ImageFit.Contain: scale to fit, maintain aspect ratio, center
        const scaleX = targetWidth / imgWidth
        const scaleY = targetHeight / imgHeight
        const scale = Math.min(scaleX, scaleY)

        const renderWidth = imgWidth * scale
        const renderHeight = imgHeight * scale
        const offsetX = (targetWidth - renderWidth) / 2.0
        const offsetY = (targetHeight - renderHeight) / 2.0

        // Free-layout container: image at origin + positioned area overlays.
        Component({
            width: defaultWidth,
            height: defaultHeight,
            color: Color.Transparent
        }, () => {
            UseComponentInfo({ name: "ImageMapFreeContainer" })
            UseLayout(Layouts.Free)

            // Image at (0, 0) — bottom layer
            ArkImageCore(painter, {
                imageFit: ImageFit.Contain,
                width: options.width,
                height: options.height
            }) {
                UseStyle({ x: 0, y: 0 })
                UseA2UIStyle(options)
            }

            // Positioned area containers — visual highlight + content rendering.
            // Area visual style comes from theme "ImageMap" → "Area".
            // An explicit stroke ensures outlines are always visible even though
            // the theme only provides a faint semi-transparent fill.
            const areaThemeStyle = ThemeStyle("ImageMap", "Area")

            RepeatByArray<AreaBox>(
                areaBoxes,
                (box: AreaBox, _index: int) => stringHash(box.id),
                (box: AreaBox, _index: int): void => {
                    const aw = (box.width * renderWidth).toFloat()
                    const ah = (box.height * renderHeight).toFloat()
                    const ax = (offsetX + box.x * renderWidth).toFloat()
                    const ay = (offsetY + box.y * renderHeight).toFloat()
                    // Plain local so OnClick closure doesn't capture scope-tracked variables.
                    const areaId: string = box.id

                    Container({
                        width: aw,
                        height: ah,
                        stroke: stroke(clickedArea.value === areaId ? 4 : 2,
                            clickedArea.value === areaId ? Color.rgb(0xFF, 0x66, 0x00) : Color.rgb(0x36, 0x77, 0xE6)),
                    }) {
                        UseStyle({ x: ax, y: ay })
                        UseStyle(areaThemeStyle)
                        // On click, update the highlighted area for visual feedback.
                        OnClick((_event: PointerEvent): void => {
                            clickedArea.value = areaId
                        })
                        renderChild(areaId)
                    }
                }
            )
            // Show which area was last clicked as a floating label at bottom-left.
            Container({
                width: 200,
                height: 20,
                backgroundColor: Color.Black.withAlpha(180),
            }) {
                UseStyle({ x: 4, y: (defaultHeight - 24).toFloat() })
                ArkText(clickedArea.value.length > 0 ? "Clicked: " + clickedArea.value : "Click an area to select", {
                    fontSize: 11,
                }) {}
            }
        })
    } else {
        Container({
            width: defaultWidth,
            height: defaultHeight,
            color: Color.rgb(230, 230, 230),
        }) {}
    }
}
