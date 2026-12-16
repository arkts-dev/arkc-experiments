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
import { rememberMutableState, RunEffect } from 'arkui.incremental.runtime'
import {
    Component,
    UseStyle,
    OnBoundsChange,
    OnPointerDown,
    OnDoubleClick,
    OnClick,
    ArkUI3Map,
    MapState,
    MapStyle,
    rememberMapState,
    LatLng,
    MapPoint,
    MapRoute,
    ThemeStyle,
    SizePolicy,
    Color,
    ComponentBoundsChangedEvent,
    roundedCorners,
    Alignment,
    Container,
    indents
} from "arktsx.ui"
import { PointerEvent, KeyboardModifiers } from "arktsx.graphics"
import { CatalogComponentCommonOptions, DynamicParser, DynamicNumber, DynamicString, DynamicStringList, DynamicValueResolver, DynamicTypeChecker, Action, ActionParser } from "./types"
import { currentDynamicValueResolver } from "./state"

const RGBA_REG_EXP = new RegExp('^rgba\\(\\s*(\\d+)\\s*,\\s*(\\d+)\\s*,\\s*(\\d+)\\s*,\\s*(\\d*\\.?\\d+)\\s*\\)$', 'i')

/**
 * Parse color string, supporting both hex formats (#RGB, #RGBA, #RRGGBB, #RRGGBBAA)
 * and CSS rgba(r, g, b, a) format.
 * Returns undefined if parsing fails.
 */
function parseColorString(colorStr: string): Color | undefined {
    // Try Color.parse first (supports hex formats)
    try {
        return Color.parse(colorStr)
    } catch (e) {
        // Try to parse rgba(r, g, b, a) format
        const rgbaMatch = colorStr.match(RGBA_REG_EXP)
        // @SuppressWarnings("implicit-truthiness")
        if (rgbaMatch) {
            const r = parseInt(rgbaMatch[1]!)
            const g = parseInt(rgbaMatch[2]!)
            const b = parseInt(rgbaMatch[3]!)
            const a = parseFloat(rgbaMatch[4]!)
            if (r >= 0 && r <= 255 && g >= 0 && g <= 255 && b >= 0 && b <= 255 && a >= 0 && a <= 1) {
                const alphaInt = Math.round(a * 255)
                return Color.rgba(r.toInt(), g.toInt(), b.toInt(), alphaInt.toInt())
            }
        }
        // Try to parse rgb(r, g, b) format (alpha = 1.0)
        const rgbMatch = colorStr.match(new RegExp('^rgb\\(\\s*(\\d+)\\s*,\\s*(\\d+)\\s*,\\s*(\\d+)\\s*\\)$', 'i'))
        // @SuppressWarnings("implicit-truthiness")
        if (rgbMatch) {
            const r = parseInt(rgbMatch[1]!)
            const g = parseInt(rgbMatch[2]!)
            const b = parseInt(rgbMatch[3]!)
            if (r >= 0 && r <= 255 && g >= 0 && g <= 255 && b >= 0 && b <= 255) {
                return Color.rgb(r.toInt(), g.toInt(), b.toInt())
            }
        }
        // Could add support for hsl(), hsla(), etc. here
        return undefined
    }
}

/**
 * A2UI Map component options.
 * Supports dynamic values for center coordinates, zoom level, and tile server.
 */
export class A2UIMapOptions extends CatalogComponentCommonOptions {
    /** Longitude (center X) */
    centerX: DynamicNumber
    /** Latitude (center Y) */
    centerY: DynamicNumber
    /** Zoom level */
    zoom: DynamicNumber
    /** Tile server URL template */
    tileServer?: DynamicString
    /** Maximum zoom level */
    maxZoom?: DynamicNumber
    /** Minimum zoom level */
    minZoom?: DynamicNumber
    /** Enable panning */
    panEnabled?: boolean
    /** Enable zooming */
    zoomEnabled?: boolean
    /** Enable rotation */
    rotationEnabled?: boolean
    /** Cache size in MB */
    cacheSizeMB?: DynamicNumber
    /** Show debug tile borders */
    debugTiles?: boolean
    /** Array of point latitudes (as strings) */
    pointLatitudes?: DynamicStringList
    /** Array of point longitudes (as strings) */
    pointLongitudes?: DynamicStringList
    /** Array of point labels (as strings) */
    pointLabels?: DynamicStringList
    /** Array of route definitions as JSON strings (dynamic data) */
    routes?: DynamicStringList
    /** Pre-parsed route data from static JSON (avoids JSON ser/des round-trip) */
    parsedRoutes?: MapRoute[]
    /** Map style (e.g., "grid") */
    style?: DynamicString
    /** Interaction event handler */
    onInteraction?: Action

    constructor() {
        super()
        this.centerX = 0
        this.centerY = 0
        this.zoom = 10
    }

    constructor(
        id: string = "",
        centerX: DynamicNumber = 0 as DynamicNumber,
        centerY: DynamicNumber = 0 as DynamicNumber,
        zoom: DynamicNumber = 10 as DynamicNumber,
        tileServer?: DynamicString
    ) {
        super(id)
        this.centerX = centerX
        this.centerY = centerY
        this.zoom = zoom
        if (tileServer !== undefined) this.tileServer = tileServer
    }

    /** Parse from JSON element following A2UI schema */
    static fromJSON(jsonElement: jsonx.JsonElement): A2UIMapOptions | undefined {
        // Check if jsonElement is an object
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) {
            return undefined
        }

        // Parse common properties first (id, accessibility, weight)
        const commonOptions = CatalogComponentCommonOptions.fromJSON(jsonElement)
        if (commonOptions === undefined) {
            return undefined
        }

        let centerX: DynamicNumber | undefined = undefined
        let centerY: DynamicNumber | undefined = undefined
        let zoom: DynamicNumber | undefined = undefined

        // Try new format: center as array [lat, lng]
        const centerElem = jsonElement.tryGetElement("center")
        if (centerElem !== undefined && centerElem.jsonType === jsonx.JsonType.JsonArray) {
            const arr = centerElem.asArray()
            if (arr.length >= 2) {
                // center[0] = latitude (centerY), center[1] = longitude (centerX)
                const latElem = arr[0]
                const lngElem = arr[1]
                const lat = DynamicParser.parseDynamicNumber(latElem)
                const lng = DynamicParser.parseDynamicNumber(lngElem)
                if (lat !== undefined && lng !== undefined) {
                    centerY = lat
                    centerX = lng
                }
            }
        }

        // Fallback to old format: centerX, centerY
        if (centerX === undefined) {
            const centerXElem = jsonElement.tryGetElement("centerX")
            if (centerXElem === undefined) {
                return undefined
            }
            centerX = DynamicParser.parseDynamicNumber(centerXElem)
            if (centerX === undefined) {
                return undefined
            }
        }
        if (centerY === undefined) {
            const centerYElem = jsonElement.tryGetElement("centerY")
            if (centerYElem === undefined) {
                return undefined
            }
            centerY = DynamicParser.parseDynamicNumber(centerYElem)
            if (centerY === undefined) {
                return undefined
            }
        }

        // Extract required zoom field - DynamicNumber
        const zoomElem = jsonElement.tryGetElement("zoom")
        if (zoomElem === undefined) {
            return undefined
        }
        zoom = DynamicParser.parseDynamicNumber(zoomElem)
        if (zoom === undefined) {
            return undefined
        }

        // Validate zoom range
        if (zoom instanceof number && (zoom < 0 || zoom > 19)) {
            return undefined
        }

        const options = new A2UIMapOptions(commonOptions.id, centerX, centerY, zoom)

        // Copy common properties
        options.accessibility = commonOptions.accessibility
        options.weight = commonOptions.weight
        options.columnSpan = commonOptions.columnSpan
        options.rowSpan = commonOptions.rowSpan

        // Parse optional tileServer field - DynamicString
        const tileServerElem = jsonElement.tryGetElement("tileServer")
        if (tileServerElem !== undefined) {
            const tileServer = DynamicParser.parseDynamicString(tileServerElem)
            if (tileServer !== undefined) {
                options.tileServer = tileServer
            }
        }

        // Parse optional maxZoom field - DynamicNumber
        const maxZoomElem = jsonElement.tryGetElement("maxZoom")
        if (maxZoomElem !== undefined) {
            const maxZoom = DynamicParser.parseDynamicNumber(maxZoomElem)
            if (maxZoom !== undefined) {
                options.maxZoom = maxZoom
            }
        }

        // Parse optional minZoom field - DynamicNumber
        const minZoomElem = jsonElement.tryGetElement("minZoom")
        if (minZoomElem !== undefined) {
            const minZoom = DynamicParser.parseDynamicNumber(minZoomElem)
            if (minZoom !== undefined) {
                options.minZoom = minZoom
            }
        }

        // Parse optional cacheSizeMB field - DynamicNumber
        const cacheSizeMBElem = jsonElement.tryGetElement("cacheSizeMB")
        if (cacheSizeMBElem !== undefined) {
            const cacheSizeMB = DynamicParser.parseDynamicNumber(cacheSizeMBElem)
            if (cacheSizeMB !== undefined) {
                options.cacheSizeMB = cacheSizeMB
            }
        }

        // Parse optional style field - DynamicString
        const styleElem = jsonElement.tryGetElement("style")
        if (styleElem !== undefined) {
            const style = DynamicParser.parseDynamicString(styleElem)
            if (style !== undefined) {
                options.style = style
            }
        }


        // Parse optional boolean fields. Nested ifs (not `&&` chains): ArkTS
        // codegen does not carry `!== undefined` narrowing across `&&` or into
        // the body, but does keep it through nested if conditions.
        const panEnabledElem = jsonElement.tryGetElement("panEnabled")
        if (panEnabledElem !== undefined) {
            if (panEnabledElem.jsonType === jsonx.JsonType.JsonTrue || panEnabledElem.jsonType === jsonx.JsonType.JsonFalse) {
                options.panEnabled = panEnabledElem.asBoolean()
            }
        }

        const zoomEnabledElem = jsonElement.tryGetElement("zoomEnabled")
        if (zoomEnabledElem !== undefined) {
            if (zoomEnabledElem.jsonType === jsonx.JsonType.JsonTrue || zoomEnabledElem.jsonType === jsonx.JsonType.JsonFalse) {
                options.zoomEnabled = zoomEnabledElem.asBoolean()
            }
        }

        const rotationEnabledElem = jsonElement.tryGetElement("rotationEnabled")
        if (rotationEnabledElem !== undefined) {
            if (rotationEnabledElem.jsonType === jsonx.JsonType.JsonTrue || rotationEnabledElem.jsonType === jsonx.JsonType.JsonFalse) {
                options.rotationEnabled = rotationEnabledElem.asBoolean()
            }
        }

        const debugTilesElem = jsonElement.tryGetElement("debugTiles")
        if (debugTilesElem !== undefined) {
            if (debugTilesElem.jsonType === jsonx.JsonType.JsonTrue || debugTilesElem.jsonType === jsonx.JsonType.JsonFalse) {
                options.debugTiles = debugTilesElem.asBoolean()
            }
        }

        // If style is "grid", enable debug tiles by default (unless explicitly set)
        if (options.style !== undefined && options.style instanceof string && options.style === "grid" && options.debugTiles === undefined) {
            options.debugTiles = true
        }

        // Parse optional onInteraction field - Action
        const onInteractionElem = jsonElement.tryGetElement("onInteraction")
        if (onInteractionElem !== undefined) {
            const action = ActionParser.parseAction(onInteractionElem)
            if (action !== undefined) {
                options.onInteraction = action
            }
        }

        // Parse optional markers field - array of [lat, lng, label]
        const markersElem = jsonElement.tryGetElement("markers")
        if (markersElem !== undefined && markersElem.jsonType === jsonx.JsonType.JsonArray) {
            const markers = markersElem.asArray()
            const latitudes: string[] = []
            const longitudes: string[] = []
            const labels: string[] = []

            for (const markerElem of markers) {
                if (markerElem.jsonType === jsonx.JsonType.JsonArray) {
                    const markerArr = markerElem.asArray()
                    if (markerArr.length >= 2) {
                        // marker[0] = latitude, marker[1] = longitude
                        // Convert to string whether number or string
                        let latStr: string | undefined = undefined
                        let lngStr: string | undefined = undefined

                        const latElem = markerArr[0]
                        const lngElem = markerArr[1]

                        if (latElem.jsonType === jsonx.JsonType.JsonString) {
                            latStr = latElem.asString()
                        } else if (latElem.jsonType === jsonx.JsonType.JsonNumber) {
                            latStr = latElem.asDouble().toString()
                        }

                        if (lngElem.jsonType === jsonx.JsonType.JsonString) {
                            lngStr = lngElem.asString()
                        } else if (lngElem.jsonType === jsonx.JsonType.JsonNumber) {
                            lngStr = lngElem.asDouble().toString()
                        }

                        if (latStr !== undefined && lngStr !== undefined) {
                            latitudes.push(latStr)
                            longitudes.push(lngStr)
                            // marker[2] = optional label
                            let labelStr: string = ""
                            if (markerArr.length >= 3) {
                                const labelElem = markerArr[2]
                                if (labelElem.jsonType === jsonx.JsonType.JsonString) {
                                    labelStr = labelElem.asString()
                                } else if (labelElem.jsonType === jsonx.JsonType.JsonNumber) {
                                    labelStr = labelElem.asDouble().toString()
                                }
                            }
                            labels.push(labelStr)
                        }
                    }
                }
            }

            if (latitudes.length > 0) {
                options.pointLatitudes = latitudes
                options.pointLongitudes = longitudes
                options.pointLabels = labels
            }
        }

        // Parse optional routes field - array of route objects
        const routesElem = jsonElement.tryGetElement("routes")
        if (routesElem !== undefined && routesElem.jsonType === jsonx.JsonType.JsonArray) {
            const routes = routesElem.asArray()
            const parsedRoutes: MapRoute[] = []

            for (const routeElem of routes) {
                if (routeElem.jsonType === jsonx.JsonType.JsonObject) {
                    // Parse points array
                    const pointsElem = routeElem.tryGetElement("points")
                    if (pointsElem === undefined || pointsElem.jsonType !== jsonx.JsonType.JsonArray) {
                        continue
                    }

                    const pointsArr = pointsElem.asArray()
                    const points: LatLng[] = []
                    for (let i = 0; i < pointsArr.length; i++) {
                        const pointElem = pointsArr[i]

                        let lat: number | undefined = undefined
                        let lng: number | undefined = undefined

                        if (pointElem.jsonType === jsonx.JsonType.JsonArray) {
                            const pointArr = pointElem.asArray()
                            if (pointArr.length >= 2) {
                                const latElem = pointArr[0]
                                const lngElem = pointArr[1]

                                if (latElem.jsonType === jsonx.JsonType.JsonNumber) {
                                    lat = latElem.asDouble()
                                } else if (latElem.jsonType === jsonx.JsonType.JsonString) {
                                    lat = Number.parseFloat(latElem.asString())
                                }

                                if (lngElem.jsonType === jsonx.JsonType.JsonNumber) {
                                    lng = lngElem.asDouble()
                                } else if (lngElem.jsonType === jsonx.JsonType.JsonString) {
                                    lng = Number.parseFloat(lngElem.asString())
                                }
                            }
                        } else if (pointElem.jsonType === jsonx.JsonType.JsonObject) {
                            // Object format: {lat: number, lng: number}
                            const latElem = pointElem.tryGetElement("lat")
                            const lngElem = pointElem.tryGetElement("lng")
                            if (latElem !== undefined && lngElem !== undefined) {
                                if (latElem.jsonType === jsonx.JsonType.JsonNumber &&
                                    lngElem.jsonType === jsonx.JsonType.JsonNumber) {
                                    lat = latElem.asDouble()
                                    lng = lngElem.asDouble()
                                }
                            }
                        } else {
                            // Some JSON parsers may represent number-only arrays differently.
                            // Fallback: try to access the element as an array regardless of jsonType.
                            console.log('[A2UIMapOptions.fromJSON] route point unexpected jsonType:', pointElem.jsonType, 'trying asArray fallback')
                            try {
                                const pointArr = pointElem.asArray()
                                if (pointArr.length >= 2) {
                                    const latElem = pointArr[0]
                                    const lngElem = pointArr[1]
                                    if (latElem.jsonType === jsonx.JsonType.JsonNumber) {
                                        lat = latElem.asDouble()
                                    }
                                    if (lngElem.jsonType === jsonx.JsonType.JsonNumber) {
                                        lng = lngElem.asDouble()
                                    }
                                }
                            } catch (e) {
                                console.error('[A2UIMapOptions.fromJSON] route point asArray fallback failed:', e)
                            }
                        }

                        if (lat !== undefined && lng !== undefined && !isNaN(lat) && !isNaN(lng)) {
                            points.push({ lat: lat, lng: lng })
                        }
                    }

                    if (points.length === 0) {
                        continue
                    }

                    // Parse directly to MapRoute, bypassing JSON serialize/deserialize round-trip
                    const mapRoute: MapRoute = { points }

                    // Parse optional color
                    const colorElem = routeElem.tryGetElement("color")
                    if (colorElem !== undefined && colorElem.jsonType === jsonx.JsonType.JsonString) {
                        const color = parseColorString(colorElem.asString())
                        if (color) mapRoute.color = color
                    }

                    // Parse optional width
                    const widthElem = routeElem.tryGetElement("width")
                    if (widthElem !== undefined && widthElem.jsonType === jsonx.JsonType.JsonNumber) {
                        mapRoute.width = widthElem.asDouble()
                    }

                    // Parse optional opacity
                    const opacityElem = routeElem.tryGetElement("opacity")
                    if (opacityElem !== undefined && opacityElem.jsonType === jsonx.JsonType.JsonNumber) {
                        mapRoute.opacity = opacityElem.asDouble()
                    }

                    parsedRoutes.push(mapRoute)
                }
            }

            if (parsedRoutes.length > 0) {
                options.parsedRoutes = parsedRoutes
            }
        }

        // Extra fields are ignored as per A2UI schema
        return options
    }
}

const MARKER_COLORS: Color[] = [
    Color.rgb(234, 67, 53),    // Soft red
    Color.rgb(66, 133, 244),   // Soft blue
    Color.rgb(52, 168, 83),    // Soft green
    Color.rgb(251, 188, 4),    // Soft amber
    Color.rgb(171, 71, 188),   // Soft purple
    Color.rgb(0, 172, 193),    // Soft teal
    Color.rgb(255, 112, 67),   // Soft deep orange
]

/**
 * Parse point data into MapPoint[] for the map component.
 */
@memo
function parseA2UIMapPoints(
    pointLatitudes: string[] | undefined,
    pointLongitudes: string[] | undefined,
    pointLabels: string[] | undefined,
): MapPoint[] | undefined {
    // Copy the @memo params into plain locals first: the plugin rewrites param
    // accesses (guards do not narrow them), but locals narrow normally — no
    // non-null assertions needed.
    const latitudes = pointLatitudes
    const longitudes = pointLongitudes
    const labels = pointLabels
    if (latitudes === undefined || longitudes === undefined) {
        return undefined
    }

    const count = Math.min(latitudes.length, longitudes.length)
    const mapPoints: MapPoint[] = []
    for (let i = 0; i < count; i++) {
        const lat = Number.parseFloat(latitudes[i])
        const lng = Number.parseFloat(longitudes[i])
        if (isNaN(lat) || isNaN(lng)) continue

        const point: MapPoint = {
            lat: lat,
            lng: lng,
            color: MARKER_COLORS[i % MARKER_COLORS.length],
            size: 28,
            labelFontSize: 15,
            labelBackgroundColor: Color.Black.withAlpha(180),
            labelColor: Color.White
        }

        // Add label if available and not empty (the && chain narrows the plain local).
        // @SuppressWarnings("implicit-truthiness")
        if (labels && i < labels.length && labels[i] && labels[i].length > 0) {
            point.label = labels[i]
        }

        mapPoints.push(point)
    }
    return mapPoints
}

/**
 * Parse route strings into MapRoute[] for the map component.
 */
@memo
function parseA2UIMapRoutes(
    routeStrings: string[] | undefined
): MapRoute[] | undefined {

    // @memo param: copy to a plain local so the guard narrows without `!`.
    const routes = routeStrings
    if (routes === undefined) {
        return undefined
    }

    const mapRoutes: MapRoute[] = []
    for (const routeStr of routes) {
        try {
            const routeElement = JSON.parseJsonElement(routeStr)
            if (routeElement.jsonType !== jsonx.JsonType.JsonObject) {
                console.error("Route JSON is not an object")
                continue
            }

            // Parse points array
            const pointsElem = routeElement.tryGetElement("points")
            if (pointsElem === undefined || pointsElem.jsonType !== jsonx.JsonType.JsonArray) {
                console.error("Route missing points array")
                continue
            }

            const pointsArr = pointsElem.asArray()
            const points: LatLng[] = []
            for (let i = 0; i < pointsArr.length; i++) {
                const pointElem = pointsArr[i]
                if (pointElem.jsonType === jsonx.JsonType.JsonObject) {
                    // Object format: {lat: number, lng: number}
                    const latElem = pointElem.tryGetElement("lat")
                    const lngElem = pointElem.tryGetElement("lng")
                    if (latElem !== undefined && lngElem !== undefined &&
                        latElem.jsonType === jsonx.JsonType.JsonNumber &&
                        lngElem.jsonType === jsonx.JsonType.JsonNumber) {
                        points.push({ lat: latElem.asDouble(), lng: lngElem.asDouble() })
                    } else {
                        console.error(`unknown pointElem ${pointElem}`)
                    }
                } else if (pointElem.jsonType === jsonx.JsonType.JsonArray) {
                    // Array format: [lat, lng]
                    const pointArr = pointElem.asArray()
                    if (pointArr.length >= 2) {
                        let lat: number | undefined = undefined
                        let lng: number | undefined = undefined
                        const latElem = pointArr[0]
                        const lngElem = pointArr[1]

                        if (latElem.jsonType === jsonx.JsonType.JsonNumber) {
                            lat = latElem.asDouble()
                        } else if (latElem.jsonType === jsonx.JsonType.JsonString) {
                            lat = Number.parseFloat(latElem.asString())
                        }

                        if (lngElem.jsonType === jsonx.JsonType.JsonNumber) {
                            lng = lngElem.asDouble()
                        } else if (lngElem.jsonType === jsonx.JsonType.JsonString) {
                            lng = Number.parseFloat(lngElem.asString())
                        }

                        if (lat !== undefined && lng !== undefined && !isNaN(lat) && !isNaN(lng)) {
                            points.push({ lat, lng })
                        }
                    }
                }
            }

            if (points.length === 0) {
                console.error("Route has no valid points")
                continue
            }

            const mapRoute: MapRoute = { points }

            // Parse optional color
            const colorElem = routeElement.tryGetElement("color")
            if (colorElem !== undefined && colorElem.jsonType === jsonx.JsonType.JsonString) {
                const color = parseColorString(colorElem.asString())
                if (color) mapRoute.color = color
            }

            // Parse optional width
            const widthElem = routeElement.tryGetElement("width")
            if (widthElem !== undefined && widthElem.jsonType === jsonx.JsonType.JsonNumber) {
                mapRoute.width = widthElem.asDouble()
            }

            // Parse optional opacity
            const opacityElem = routeElement.tryGetElement("opacity")
            if (opacityElem !== undefined && opacityElem.jsonType === jsonx.JsonType.JsonNumber) {
                mapRoute.opacity = opacityElem.asDouble()
            }

            mapRoutes.push(mapRoute)
        } catch (e) {
            console.error("Failed to parse route JSON:", e)
        }
    }

    return mapRoutes.length > 0 ? mapRoutes : undefined
}

/**
 * A2UI Map component.
 * Resolves dynamic options and delegates to MapWidget for rendering.
 */
@memo
export function A2UIMap(
    options: A2UIMapOptions,
    @memo
    content?: () => void
): void {
    const resolver = currentDynamicValueResolver()

    // Resolve required dynamic values
    const centerX = resolver.resolveDynamicNumber(options.centerX) ?? 0
    const centerY = resolver.resolveDynamicNumber(options.centerY) ?? 0
    const zoom = resolver.resolveDynamicNumber(options.zoom) ?? 10
    // Sync mapState when center/zoom change via RunEffect.
    const mapState = rememberMapState(centerY, centerX, zoom)
    RunEffect(centerX, () => {
        if (mapState.centerX !== centerX) {
            mapState.centerX = centerX
        }
    })
    RunEffect(centerY, () => {
        if (mapState.centerY !== centerY) {
            mapState.centerY = centerY
        }
    })
    RunEffect(zoom, () => {
        if (mapState.zoom !== zoom) {
            mapState.zoom = zoom
        }
    })

    // Resolve optional dynamic values
    const tileServerOpt = options.tileServer
    const tileServer = tileServerOpt !== undefined
        ? resolver.resolveDynamicString(tileServerOpt) : undefined
    const maxZoomOpt = options.maxZoom
    const maxZoom = maxZoomOpt !== undefined
        ? resolver.resolveDynamicNumber(maxZoomOpt) : undefined
    const minZoomOpt = options.minZoom
    const minZoom = minZoomOpt !== undefined
        ? resolver.resolveDynamicNumber(minZoomOpt) : undefined
    const cacheSizeMBOpt = options.cacheSizeMB
    const cacheSizeMB = cacheSizeMBOpt !== undefined
        ? resolver.resolveDynamicNumber(cacheSizeMBOpt) : undefined

    // Resolve raw point/route string arrays (parsing into MapPoint[]/MapRoute[]
    // happens inside createMapData to keep it inside a reactive scope)
    const latitudesOpt = options.pointLatitudes
    const latitudes = latitudesOpt
        ? resolver.resolveDynamicStringList(latitudesOpt) : undefined
    const longitudesOpt = options.pointLongitudes
    const longitudes = longitudesOpt
        ? resolver.resolveDynamicStringList(longitudesOpt) : undefined
    const labelsOpt = options.pointLabels
    const labels = labelsOpt
        ? resolver.resolveDynamicStringList(labelsOpt) : undefined

    MapWidget(
        mapState,
        tileServer,
        maxZoom,
        minZoom,
        options.panEnabled,
        options.zoomEnabled,
        options.rotationEnabled,
        cacheSizeMB,
        latitudes,
        longitudes,
        labels,
        options.parsedRoutes,
        options.routes,
        options.onInteraction,
        resolver,
        options,
        content
    )
}

/** Fire an interaction action; a plain function so the guard narrows without assertions. */
function invokeMapInteraction(action: Action | undefined, resolver: DynamicValueResolver): void {
    if (action !== undefined) action.invoke(resolver)
}

/**
 * MapWidget renders the map Container and handles fullscreen/viewport state.
 */
@memo

function MapWidget(
    mapState: MapState,
    tileServer: string | undefined,
    maxZoom: number | undefined,
    minZoom: number | undefined,
    panEnabled: boolean | undefined,
    zoomEnabled: boolean | undefined,
    rotationEnabled: boolean | undefined,
    cacheSizeMB: number | undefined,
    latitudes: string[] | undefined,
    longitudes: string[] | undefined,
    labels: string[] | undefined,
    parsedRoutes: MapRoute[] | undefined,
    routes: DynamicStringList | undefined,
    onInteraction: Action | undefined,
    resolver: DynamicValueResolver,
    options: A2UIMapOptions,
    @memo
    content?: () => void
): void {
    const isActive = rememberMutableState(false)
    const trackedWidth = rememberMutableState(300.0)
    const viewportWidth = rememberMutableState(0.0)
    const viewportHeight = rememberMutableState(0.0)

    Container(ThemeStyle("A2UI.Map")) {
        if (isActive.value) {
            // Active: stretched with padding creating "outside" tap area for deactivation
            UseStyle({
                sizePolicy: SizePolicy.Stretched,
                padding: indents(24),
                backgroundColor: Color.Black.withAlpha(60),
                hoverable: true,
                clippable: true,
                corners: roundedCorners(0)
            })
        } else {
            UseStyle({
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Fixed,
                height: trackedWidth.value,
                hoverable: true,
                clippable: true,
                corners: roundedCorners(16)
            })
        }

        OnBoundsChange((e: ComponentBoundsChangedEvent) => {
            viewportWidth.value = e.width
            viewportHeight.value = e.height
            if (!isActive.value) {
                trackedWidth.value = e.width
            }
        })

        // Double-tap toggles active state (enables/disables map interactions)
        OnDoubleClick((_event: PointerEvent) => {
            isActive.value = !isActive.value
        })

        // When active: click on padding area (outside map) deactivates
        // When inactive: ctrl+click activates
        OnClick((event: PointerEvent) => {
            if (isActive.value) {
                // Only deactivate if click is in the padding border (not on map content)
                const pad = 24.0
                const localX = event.x - event.componentGlobalX
                const localY = event.y - event.componentGlobalY
                if (localX < pad || localX > viewportWidth.value - pad ||
                    localY < pad || localY > viewportHeight.value - pad) {
                    isActive.value = false
                }
            } else if (event.modifiers.has(KeyboardModifiers.Control)) {
                isActive.value = true
            }
        })

        // Handle map interaction (click) if onInteraction action is provided.
        // The invoke lives in a plain helper: inside a @memo lambda the checker
        // narrows captured values (any `!`/`?.` warns W0015) while the memo
        // rewrite keeps them nullable (direct use errors ESE0010) — an optional
        // helper parameter is the only shape both passes agree on.
        if (onInteraction !== undefined) {
            OnPointerDown((event: PointerEvent) => {
                if (!isActive.value) return
                event.consume()
                invokeMapInteraction(onInteraction, resolver)
            })
        }

        ArkUI3Map(mapState, createMapData(
            tileServer,
            maxZoom,
            minZoom,
            isActive.value && panEnabled !== false,
            isActive.value && zoomEnabled !== false,
            isActive.value && rotationEnabled === true,
            cacheSizeMB,
            latitudes,
            longitudes,
            labels,
            parsedRoutes,
            routes,
            resolver,
            (x: number, y: number) => {
                resolver.updateDynamicNumber(options.centerX, x)
                resolver.updateDynamicNumber(options.centerY, y)
            },
            (z: number) => {
                resolver.updateDynamicNumber(options.zoom, z)
            }
        ))

        if (content !== undefined) {
            Component({
                backgroundColor: Color.Transparent,
                widthPolicy: SizePolicy.Stretched,
                widthSpec: "95%",
                height: 100,
                alignment: Alignment.CenterBottom
            }) {
                content()
            }
        }
    }
}

/**
 * createMapData builds the MapStyle configuration object.
 * Parses raw point/route data into MapPoint[]/MapRoute[] internally.
 */
@memo
function createMapData(
    tileServer: string | undefined,
    maxZoom: number | undefined,
    minZoom: number | undefined,
    panEnabled: boolean | undefined,
    zoomEnabled: boolean | undefined,
    rotationEnabled: boolean | undefined,
    cacheSizeMB: number | undefined,
    latitudes: string[] | undefined,
    longitudes: string[] | undefined,
    labels: string[] | undefined,
    parsedRoutes: MapRoute[] | undefined,
    routes: DynamicStringList | undefined,
    resolver: DynamicValueResolver,
    onCenterChanged: (x: number, y: number) => void,
    onZoomChanged: (z: number) => void
): MapStyle {
    const mapPoints: MapPoint[] | undefined = parseA2UIMapPoints(
        latitudes,
        longitudes,
        labels
    )
    // @memo params: copy to plain locals so ternary guards narrow without `!`.
    const preParsed = parsedRoutes
    const routeStrings = routes
    const mapRoutes: MapRoute[] | undefined = (preParsed !== undefined && preParsed.length > 0)
        ? preParsed
        : (routeStrings ? parseA2UIMapRoutes(resolver.resolveDynamicStringList(routeStrings)) : undefined)

    return {
        tileServer,
        maxZoom,
        minZoom,
        panEnabled,
        zoomEnabled,
        rotationEnabled,
        cacheSizeMB,
        diskCacheMB: 200,
        debugTiles: false,
        points: mapPoints,
        routes: mapRoutes,
        corners: roundedCorners(16),
        onCenterChanged,
        onZoomChanged
    }
}


