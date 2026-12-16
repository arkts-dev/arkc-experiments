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

import {
    Alignment,
    Canvas,
    FontSlant,
    FontStyleBase,
    FontWeight,
    FontWidth,
    Paint,
    PaintMode,
    ParagraphBuilder,
    ParagraphStyle,
    Path,
    Platform,
    Rect,
    Rectangle,
    RoundedRectangle,
    TextStyle,
    Typeface,
    samplingModeDefault,
} from 'arktsx.graphics'
import { ComponentNode } from '../components/component'
import { TextAlignment } from '../components/text'
import { ComponentType } from '../components/types'
import { Color } from '../graphics/color'
import { FontLoader } from '../graphics/fonts'
import { ComponentDrawer } from '../render/drawer'
import { MapState, Tile } from './mapState'
import { LabelPosition, MapOptions } from './mapStyle'
import { TileLoader } from './tileLoader'

/** Tile with its drawing rectangle */
interface TileRectWithTile {
    tile: Tile
    srcRect: Rect
    dstRect: Rect
}

/** Viewport dimensions */
interface Viewport {
    width: number
    height: number
}

/**
 * Custom drawer for map component.
 * Renders OSM tiles based on current map state.
 */
export class MapDrawer extends ComponentDrawer {
    mapState: MapState | undefined = undefined
    tileLoader: TileLoader | undefined = undefined
    mapOptions: MapOptions | undefined = undefined
    placeholderPaint: Paint | undefined = undefined
    debugPaint: Paint | undefined = undefined
    defaultFontStyle: FontStyleBase | undefined = undefined
    typeface: Typeface | undefined = undefined

    constructor() {
        super()
        this.placeholderPaint = Paint.make()
        this.placeholderPaint!.color = 0x1FAAAAAA // Light gray with alpha
        this.debugPaint = Paint.make()
        this.debugPaint!.color = -65536 // Red (0xFFFF0000 as signed 32-bit)
        this.debugPaint!.strokeWidth = 2.0f
        this.debugPaint!.mode = PaintMode.STROKE

        // Cache default font style and typeface to avoid reloading on every draw
        this.defaultFontStyle = FontStyleBase.create(
            FontWeight.NORMAL.valueOf(),
            FontWidth.NORMAL.valueOf(),
            FontSlant.UPRIGHT
        )

        // Try to find a typeface from platform default font families
        // @SuppressWarnings("implicit-truthiness")
        if (Platform.defaultFontFamilies && Platform.defaultFontFamilies.length > 0) {
            if (this.mapOptions?.debugTiles === true) console.log(`[MapDrawer] Platform.defaultFontFamilies: ${Platform.defaultFontFamilies.join(', ')}`)
            for (let i = 0; i < Platform.defaultFontFamilies.length; i++) {
                const familyName = Platform.defaultFontFamilies[i]
                if (this.mapOptions?.debugTiles === true) console.log(`[MapDrawer] Trying font family: ${familyName}`)
                this.typeface = Typeface.makeFromName(familyName, this.defaultFontStyle!)
                if (this.typeface) {
                    if (this.mapOptions?.debugTiles === true) console.log(`[MapDrawer] successfully created typeface for: ${familyName}`)
                    break
                }
            }
        }

        if (!this.typeface) {
            if (this.mapOptions?.debugTiles === true) console.log(`[MapDrawer] no typeface from platform fonts, using default`)
            this.typeface = Typeface.makeDefault()
        }
    }

    private getPlaceholderPaint(): Paint {
        let paint = this.placeholderPaint
        if (!paint) {
            paint = Paint.make()
            paint.color = 0x1FAAAAAA // Light gray with alpha
            this.placeholderPaint = paint
        }
        return paint
    }

    private getDebugPaint(): Paint {
        let paint = this.debugPaint
        if (!paint) {
            paint = Paint.make()
            paint.color = -65536 // Red (0xFFFF0000 as signed 32-bit)
            paint.strokeWidth = 2.0f
            paint.mode = PaintMode.STROKE
            this.debugPaint = paint
        }
        return paint
    }

    drawComponent(canvas: Canvas, node: ComponentNode): void {
        // @SuppressWarnings("implicit-truthiness")
        if (this.mapOptions?.debugTiles) console.log(`[MapDrawer] draw called, mapState=${!!this.mapState}, tileLoader=${!!this.tileLoader}, mapOptions=${!!this.mapOptions}`)
        // @SuppressWarnings("implicit-truthiness")
        if (!this.mapState || !this.tileLoader || !this.mapOptions) return

        const rect = this.updateRect(node, true)
        const viewport: Viewport = { width: rect.right - rect.left, height: rect.bottom - rect.top }
        if (this.mapOptions?.debugTiles === true) console.log(`[MapDrawer] rect: left=${rect.left}, top=${rect.top}, right=${rect.right}, bottom=${rect.bottom}, viewport=${viewport.width}x${viewport.height}`)

        // Debug: log rotation value
        const rotation = this.mapState!.rotation
        if (this.mapOptions?.debugTiles === true) console.log(`[MapDrawer] rotation=${rotation}, viewport=${viewport.width}x${viewport.height}`)
        if (this.mapOptions?.debugTiles === true) console.log(`[MapDrawer] rotation !== 0? ${rotation !== 0}`)

        // Get visible tiles for current viewport
        if (this.mapOptions?.debugTiles === true) console.log(`[MapDrawer] mapState: zoom=${this.mapState!.zoom}, center=(${this.mapState!.centerX}, ${this.mapState!.centerY})`)
        const tiles = this.mapState!.getVisibleTiles(viewport.width, viewport.height)
        if (this.mapOptions?.debugTiles === true) console.log(`[MapDrawer] visible tiles count=${tiles.length}`)

        // Calculate tile destination rectangles
        const tileRects = this.calculateTileRects(tiles, viewport.width, viewport.height)
        let firstTileCenterX: number | undefined = undefined
        let firstTileCenterY: number | undefined = undefined
        if (this.mapOptions?.debugTiles === true && tileRects.length > 0) {
            console.log(`[MapDrawer] first tile rect: x=${tileRects[0].dstRect.left}, y=${tileRects[0].dstRect.top}, w=${tileRects[0].dstRect.right - tileRects[0].dstRect.left}`)
            // Compute tile center before rotation
            firstTileCenterX = tileRects[0].dstRect.left + (tileRects[0].dstRect.right - tileRects[0].dstRect.left) / 2
            firstTileCenterY = tileRects[0].dstRect.top + (tileRects[0].dstRect.bottom - tileRects[0].dstRect.top) / 2
            console.log(`[MapDrawer] first tile center before rotation: (${firstTileCenterX}, ${firstTileCenterY})`)
        }

        // Debug: compute center lat/lng screen position using latLngToScreen
        const centerScreen = this.mapState!.latLngToScreen(this.mapState!.centerY, this.mapState!.centerX, viewport.width, viewport.height, this.mapState!.changeSignal.value)
        if (this.mapOptions?.debugTiles === true) console.log(`[MapDrawer] center lat/lng screen position: (${centerScreen.x}, ${centerScreen.y})`)

        // Debug: draw cross at viewport center to verify rotation (no canvas rotation applied - using mathematical rotation)
        if (this.mapOptions?.debugTiles === true) {
            const centerX = viewport.width / 2
            const centerY = viewport.height / 2
            const crossSize = 20.0
            canvas.drawLine((centerX - crossSize).toFloat(), centerY.toFloat(), (centerX + crossSize).toFloat(), centerY.toFloat(), this.getDebugPaint())
            canvas.drawLine(centerX.toFloat(), (centerY - crossSize).toFloat(), centerX.toFloat(), (centerY + crossSize).toFloat(), this.getDebugPaint())
            // Draw line from center to first tile position
            if (tileRects.length > 0) {
                const tileRect = tileRects[0]
                const tileCenterX = tileRect.dstRect.left + (tileRect.dstRect.right - tileRect.dstRect.left) / 2
                const tileCenterY = tileRect.dstRect.top + (tileRect.dstRect.bottom - tileRect.dstRect.top) / 2
                canvas.drawLine(centerX.toFloat(), centerY.toFloat(), tileCenterX.toFloat(), tileCenterY.toFloat(), this.getDebugPaint())
            }
        }

        // Apply canvas rotation for tiles
        if (rotation !== 0) {
            if (this.mapOptions?.debugTiles === true) console.log(`[MapDrawer] applying canvas rotation: ${rotation}° around (${viewport.width / 2}, ${viewport.height / 2})`)
            canvas.save()
            canvas.rotatePivot(rotation.toFloat(), (viewport.width / 2).toFloat(), (viewport.height / 2).toFloat())
        }

        // Notify loader that viewport may have changed (zoom/pan/rotation).
        // Only clears stale tiles if changeSignal actually changed.
        this.tileLoader!.viewportChanged(this.mapState!.changeSignal.value)

        // Draw each tile
        let tilesDrawn = 0
        for (let i = 0; i < tileRects.length; i++) {
            const tileRect = tileRects[i]
            const tile = tileRect.tile
            const tileImage = this.tileLoader!.getTile(tile.z, tile.x, tile.y)
            if (tileImage) {
                if (this.mapOptions?.debugTiles === true && tilesDrawn < 3) {
                    console.log(`[MapDrawer] drawing tile ${tile.z}/${tile.x}/${tile.y} at (${tileRect.dstRect.left}, ${tileRect.dstRect.top})`)
                }
                if (this.mapOptions?.debugTiles === true && tilesDrawn < 3) {
                    console.log(`[MapDrawer] tile ${tile.z}/${tile.x}/${tile.y} dstRect: left=${tileRect.dstRect.left}, top=${tileRect.dstRect.top}, right=${tileRect.dstRect.right}, bottom=${tileRect.dstRect.bottom}`)
                }
                canvas.drawImageRect(tileImage, tileRect.srcRect, tileRect.dstRect, samplingModeDefault, undefined, true)
                tilesDrawn++
            } else {
                // Draw placeholder while loading
                if (this.mapOptions?.debugTiles === true) console.log(`[MapDrawer] tile ${tile.z}/${tile.x}/${tile.y} not loaded, drawing placeholder`)
                canvas.drawRect(tileRect.dstRect.left, tileRect.dstRect.top, tileRect.dstRect.right, tileRect.dstRect.bottom, this.getPlaceholderPaint())
            }
        }
        if (this.mapOptions?.debugTiles === true) console.log(`[MapDrawer] total tiles drawn: ${tilesDrawn}`)

        // Restore canvas rotation if applied
        if (rotation !== 0) {
            canvas.restore()
            if (this.mapOptions?.debugTiles === true) console.log(`[MapDrawer] canvas rotation restored`)
        }


        // Draw routes
        this.drawRoutes(canvas, viewport)
        // Draw markers
        this.drawMarkers(canvas, viewport)

        // Flush pending tile fetches now that all tiles have been requested
        this.tileLoader!.startPendingFetches()
        // if (this.mapOptions!.debugTiles) {
        //     this.drawDebugInfo(canvas, tiles, tileRects, viewport)
        // }
    }

    /**
     * Calculate source and destination rectangles for each tile.
     */
    private calculateTileRects(tiles: Tile[], viewportWidth: number, viewportHeight: number): TileRectWithTile[] {
        const tileSize = 256.0
        const zoom = this.mapState!.zoom
        const zoomInt = Math.floor(zoom)
        const scaleInt = Math.pow(2, zoomInt)
        const scaleFrac = Math.pow(2, zoom - zoomInt)
        const scale = scaleInt * scaleFrac
        const scaledTileSize = tileSize * scaleFrac
        const centerWorldX = this.mapState!.lngToWorldX(this.mapState!.centerX)
        const centerWorldY = this.mapState!.latToWorldY(this.mapState!.centerY)

        const result: TileRectWithTile[] = []

        for (const tile of tiles) {
            const tileWorldX = tile.x / scaleInt
            const tileWorldY = tile.y / scaleInt

            const pixelX = (tileWorldX - centerWorldX) * scale * tileSize + viewportWidth / 2
            const pixelY = (tileWorldY - centerWorldY) * scale * tileSize + viewportHeight / 2

            // Debug logging for first few tiles
            if (this.mapOptions?.debugTiles === true && result.length < 2) {
                console.log(`[MapDrawer.calculateTileRects] tile ${tile.z}/${tile.x}/${tile.y}:`)
                console.log(`  zoom=${zoom}, scaleInt=${scaleInt}, scaleFrac=${scaleFrac}, scale=${scale}, scaledTileSize=${scaledTileSize}`)
                console.log(`  tileWorld: (${tileWorldX}, ${tileWorldY})`)
                console.log(`  centerWorld: (${centerWorldX}, ${centerWorldY}) diff=(${tileWorldX - centerWorldX}, ${tileWorldY - centerWorldY})`)
                console.log(`  map center lat/lng: (${this.mapState!.centerY}, ${this.mapState!.centerX})`)
                console.log(`  pixel position: (${pixelX}, ${pixelY})`)
            }

            const srcRect = Rectangle.makeXYWH(0.0f, 0.0f, tileSize.toFloat(), tileSize.toFloat())
            const dstRect = Rectangle.makeXYWH(pixelX.toFloat(), pixelY.toFloat(), scaledTileSize.toFloat(), scaledTileSize.toFloat())

            result.push({ tile, srcRect, dstRect })
        }

        return result
    }

    /**
     * Draw routes/polylines on the map.
     */
    private drawRoutes(canvas: Canvas, viewport: Viewport): void {
        // console.log(`[MapDrawer] drawRoutes called, mapState=${!!this.mapState}, mapOptions=${!!this.mapOptions}, routes=${this.mapOptions?.routes?.length ?? 0}`)
        const mapState = this.mapState
        const mapOptions = this.mapOptions
        // @SuppressWarnings("implicit-truthiness")
        if (!mapState || !mapOptions) return
        // Narrowing does not carry into the loops below; bind a non-optional alias.
        const state: MapState = mapState
        const routes = mapOptions.routes
        if (!routes || routes.length === 0) return

        for (const route of routes) {
            if (route.points.length < 2) continue

            // Convert lat/lng points to screen coordinates
            const path = Path.make()
            let first = true
            let pointIndex = 0
            for (const point of route.points) {
                const screenPos = state.latLngToScreen(point.lat, point.lng, viewport.width, viewport.height, state.changeSignal.value)
                if (first) {
                    // console.log(`[MapDrawer] route start point ${pointIndex}: lat=${point.lat}, lng=${point.lng}, x=${screenPos.x}, y=${screenPos.y}`)
                    path.moveTo(screenPos.x.toFloat(), screenPos.y.toFloat())
                    first = false
                } else {
                    // console.log(`[MapDrawer] route point ${pointIndex}: lat=${point.lat}, lng=${point.lng}, x=${screenPos.x}, y=${screenPos.y}`)
                    path.lineTo(screenPos.x.toFloat(), screenPos.y.toFloat())
                }
                pointIndex++
            }
            // console.log(`[MapDrawer] route total points: ${pointIndex}`)

            const paint = Paint.make()
            paint.color = (route.color ?? Color.Blue).withAlpha(((route.opacity ?? 1.0) * 255).toInt()).value
            paint.strokeWidth = (route.width ?? 2.0).toFloat()
            paint.mode = PaintMode.STROKE
            paint.isAntiAlias = true

            canvas.drawPath(path, paint)
            path.close()
            paint.close()
        }
    }

    /**
     * Draw markers/points on the map as geo pin shapes.
     */
    private drawMarkers(canvas: Canvas, viewport: Viewport): void {
        // @SuppressWarnings("implicit-truthiness")
        if (this.mapOptions?.debugTiles) console.log(`[MapDrawer] drawMarkers called, mapState=${!!this.mapState}, mapOptions=${!!this.mapOptions}, points=${this.mapOptions?.points?.length ?? 0}`)
        const mapState = this.mapState
        const mapOptions = this.mapOptions
        // @SuppressWarnings("implicit-truthiness")
        if (!mapState || !mapOptions) return
        // Narrowing does not carry into the loop below; bind a non-optional alias.
        const state: MapState = mapState
        const points = mapOptions.points
        if (!points || points.length === 0) return

        let firstPoint = true
        for (const point of points) {
            // Convert lat/lng to screen coordinates
            const screenPos = state.latLngToScreen(point.lat, point.lng, viewport.width, viewport.height, state.changeSignal.value)

            const markerSize = point.size ?? 28.0
            const r = markerSize / 2.0
            const cx = screenPos.x
            const headY = screenPos.y - r * 2.0
            const tipY = screenPos.y
            const neckHalfW = r * 0.5

            // Cull markers outside visible area
            const totalH = r * 2 + r * 2.0
            if (cx + r < -100 || cx - r >= viewport.width * 2 ||
                screenPos.y < -100 || screenPos.y - totalH >= viewport.height * 2) {
                continue
            }

            if (firstPoint) {
                firstPoint = false
                if (this.mapOptions?.debugTiles === true) console.log(`[MapDrawer] first marker screen position: (${screenPos.x}, ${screenPos.y}) rotation=${mapState.rotation}`)
            }

            const markerColor = point.color ?? Color.rgb(234, 67, 53)
            const borderColor = Color.White

            // Tail path: from left neck -> tip -> right neck -> close (circle covers the top)
            const tailPath = Path.make()
            tailPath.moveTo((cx - neckHalfW).toFloat(), (headY + r * 0.8).toFloat())
            tailPath.lineTo(cx.toFloat(), tipY.toFloat())
            tailPath.lineTo((cx + neckHalfW).toFloat(), (headY + r * 0.8).toFloat())
            tailPath.closePath()

            // Shadow (offset)
            const shadowPaint = Paint.make()
            shadowPaint.color = Color.Black.withAlpha(35).value
            shadowPaint.isAntiAlias = true
            canvas.save()
            canvas.translate(1.0f, 2.0f)
            canvas.drawPath(tailPath, shadowPaint)
            canvas.drawCircle(cx.toFloat(), headY.toFloat(), r.toFloat(), shadowPaint)
            canvas.restore()
            shadowPaint.close()

            // Tail body
            const tailPaint = Paint.make()
            tailPaint.color = markerColor.value
            tailPaint.isAntiAlias = true
            canvas.drawPath(tailPath, tailPaint)
            tailPaint.close()

            // Head circle body
            const headPaint = Paint.make()
            headPaint.color = markerColor.value
            headPaint.isAntiAlias = true
            canvas.drawCircle(cx.toFloat(), headY.toFloat(), r.toFloat(), headPaint)
            headPaint.close()

            // Border ring (stroke)
            const borderPaint = Paint.make()
            borderPaint.color = borderColor.value
            borderPaint.strokeWidth = (r * 0.15).toFloat()
            borderPaint.mode = PaintMode.STROKE
            borderPaint.isAntiAlias = true
            canvas.drawCircle(cx.toFloat(), headY.toFloat(), (r * 0.75).toFloat(), borderPaint)
            borderPaint.close()

            // White inner dot
            const dotPaint = Paint.make()
            dotPaint.color = Color.White.value
            dotPaint.isAntiAlias = true
            canvas.drawCircle(cx.toFloat(), headY.toFloat(), (r * 0.35).toFloat(), dotPaint)
            dotPaint.close()

            tailPath.close()

            // Draw label if present
            // @SuppressWarnings("implicit-truthiness")
            if (point.label) {
                const fontSize = point.labelFontSize ?? 14.0
                const labelBgColor = point.labelBackgroundColor ?? Color.Black.withAlpha(128)
                const labelTextColor = point.labelColor ?? Color.White
                const position = point.labelPosition ?? LabelPosition.Bottom

                // Determine label offset based on position
                let labelX: number = 0.0
                let labelY: number = 0.0
                let textAlign: TextAlignment = TextAlignment.Start
                const fontSizeInt: int = Math.round(fontSize).toInt()
                const textHeightEstimate: int = fontSizeInt + 8
                if (position === LabelPosition.Top) {
                    labelX = screenPos.x
                    labelY = headY - r - 4
                    textAlign = TextAlignment.Center
                } else if (position === LabelPosition.Bottom) {
                    labelX = screenPos.x
                    labelY = tipY + 4
                    textAlign = TextAlignment.Center
                } else if (position === LabelPosition.Left) {
                    labelX = screenPos.x - r - 4
                    labelY = headY - textHeightEstimate / 2
                    textAlign = TextAlignment.End
                } else if (position === LabelPosition.Right) {
                    labelX = screenPos.x + r + 4
                    labelY = headY - textHeightEstimate / 2
                }

                // Create paragraph for text measurement and rendering
                // Use cached typeface (loaded in constructor)
                const typeface = this.typeface

                // Create paragraph with text
                const paragraphStyle = ParagraphStyle.make()
                paragraphStyle.alignment = Alignment.LEFT
                const builder = ParagraphBuilder.make(paragraphStyle, FontLoader.fontCollection)
                const textStyle = TextStyle.make()
                textStyle.fontSize = fontSizeInt.toFloat()
                textStyle.color = labelTextColor.value
                if (typeface) {
                    textStyle.typeface = typeface
                }
                builder.pushStyle(textStyle)
                builder.addText(point.label!)
                const paragraph = builder.build()
                paragraph.layout(10000.0) // Large width for single line
                const textWidth = paragraph.getMaxIntrinsicWidth()
                const paragraphHeight = paragraph.getHeight()
                const baseline = paragraph.getAlphabeticBaseline()

                // Padding matches MapMarker: left/right 6, top/bottom 3
                const paddingLeft = 6
                const paddingRight = 6
                const paddingTop = 3
                const paddingBottom = 3
                const rectWidth = textWidth + paddingLeft + paddingRight
                const rectHeight = paragraphHeight + paddingTop + paddingBottom

                // Calculate text position based on labelX, labelY and textAlign
                // labelX, labelY represent the intended reference point for the label
                // For Center alignment (Top/Bottom): labelX is horizontal center, labelY is baseline position
                // For Start alignment (Right): labelX is left edge, labelY is vertical center
                // For End alignment (Left): labelX is right edge, labelY is vertical center
                let textX = 0.0
                let textY = 0.0

                if (textAlign === TextAlignment.Center) {
                    // Center alignment: text centered horizontally, baseline at labelY
                    textX = labelX - textWidth / 2
                    textY = labelY - baseline  // paragraph.paint uses top-left origin, so subtract baseline
                } else if (textAlign === TextAlignment.End) {
                    // End alignment (Left position): text right-aligned, vertical center
                    textX = labelX - textWidth
                    textY = labelY - paragraphHeight / 2  // Center vertically
                } else { // TextAlignment.Start (Right position)
                    // Start alignment: text left-aligned, vertical center
                    textX = labelX
                    textY = labelY - paragraphHeight / 2  // Center vertically
                }

                // Calculate rectangle position around text with padding
                let rectX = textX - paddingLeft
                let rectY = textY - paddingTop

                // Draw background rounded rectangle if not transparent
                if (labelBgColor.alpha > 0) {
                    const bgPaint = Paint.make()
                    bgPaint.color = labelBgColor.value
                    bgPaint.isAntiAlias = true
                    const radius = 6.0f // matches MapMarker's RoundedCorners.dp(6)
                    const radii = new ValueArray<float>(4)
                    radii[0] = radius
                    radii[1] = radius
                    radii[2] = radius
                    radii[3] = radius
                    const roundedRect = RoundedRectangle.makeLTRB(
                        rectX.toFloat(),
                        rectY.toFloat(),
                        (rectX + rectWidth).toFloat(),
                        (rectY + rectHeight).toFloat(),
                        radii
                    )
                    canvas.drawRRect(roundedRect, bgPaint)
                    bgPaint.close()
                }

                // Draw text using paragraph
                // Set foreground paint for the entire paragraph
                const textPaint = Paint.make()
                textPaint.color = labelTextColor.value
                textPaint.isAntiAlias = true
                paragraph.updateForegroundPaint(0, point.label!.length, textPaint)
                paragraph.paint(canvas, textX.toFloat(), textY.toFloat())
                textPaint.close()
                paragraph.close()
                builder.close()
            }
        }
    }
    clean(): void {
        super.clean()
        //console.trace(`clean`)
        const placeholderPaint = this.placeholderPaint
        if (placeholderPaint) {
            placeholderPaint.close()
            this.placeholderPaint = undefined
        }
        const debugPaint = this.debugPaint
        if (debugPaint) {
            debugPaint.close()
            this.debugPaint = undefined
        }
        this.typeface = undefined
        this.defaultFontStyle = undefined
    }
}

/**
 * Custom node for map component.
 */
export class MapCoreNode extends ComponentNode {
    public get mapDrawer(): MapDrawer { return this._drawer as MapDrawer }

    constructor() {
        super(ComponentType.MapNode)
        this._drawer = new MapDrawer()
    }

    refresh(): void {
        this.markFxDirty()
    }

    /**
     * Apply map state, options, and tile loader to the node.
     */
    apply(state: MapState, options: MapOptions | undefined, tileLoader: TileLoader): void {
        if (this.mapDrawer.mapState != state) {
            if (options?.debugTiles === true) console.log(`[MapCoreNode] marking dirty`)
            this.refresh()
        }
        if (this.mapDrawer.mapOptions != options) {
            if (options?.debugTiles === true) console.log(`[MapCoreNode] marking dirty`)
            this.refresh()
        }
        this.mapDrawer.mapState = state
        this.mapDrawer.mapOptions = options
        this.mapDrawer.tileLoader = tileLoader
    }
}
