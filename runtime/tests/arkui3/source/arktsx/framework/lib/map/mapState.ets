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
import {
    MutableState,
    mutableState,
    remember,
} from 'arkui.incremental.runtime'
import { clamp } from '../utils'
const DEBUG: boolean = false

/** Geographic coordinate point */
export interface LatLng {
    lat: number
    lng: number
}

/** Tile coordinates (OSM XYZ scheme) */
export interface Tile {
    z: number
    x: number
    y: number
}

/** 2D point in screen coordinates */
export interface Point {
    x: number
    y: number
}

/** Viewport dimensions */
export interface Viewport {
    width: number
    height: number
}

/**
 * Map state holding viewport center, zoom, rotation, and tilt.
 * Provides coordinate conversion between lat/lng, tile coordinates, and screen pixels.
 */
export class MapState {
    private _centerY: MutableState<number>  // Latitude
    private _centerX: MutableState<number>  // Longitude
    private _zoom: MutableState<number>     // Zoom level (0-19)
    private _rotation: MutableState<number> // Rotation in degrees
    private _tilt: MutableState<number>     // Tilt angle in degrees
    private _changeSignal: MutableState<int> // Signals when any field changes

    constructor(center: LatLng, zoom: number = 10) {
        this._centerY = mutableState(center.lat)
        this._centerX = mutableState(center.lng)
        this._zoom = mutableState(zoom)
        this._rotation = mutableState<number>(0)
        this._tilt = mutableState<number>(0)
        this._changeSignal = mutableState<int>(0)
    }

    /** Longitude (centerX) getter and setter with wrap-around at ±180° */
    get centerX(): number { return this._centerX.value }
    set centerX(value: number) {
        // Wrap longitude to [-180, 180]
        let wrapped = value % 360
        if (wrapped > 180) wrapped -= 360
        else if (wrapped < -180) wrapped += 360
        this._centerX.value = wrapped
        this._changeSignal.value++
    }

    /** Latitude (centerY) getter and setter with clamping to [-85, 85] (approx Mercator limits) */
    get centerY(): number { return this._centerY.value }
    set centerY(value: number) {
        // Limit latitude to avoid extreme distortion near poles
        const clamped = clamp(value, -85, 85)
        this._centerY.value = clamped
        this._changeSignal.value++
    }

    /** Zoom level getter and setter */
    get zoom(): number { return this._zoom.value }
    set zoom(value: number) {
        if (DEBUG) console.log(`[MapState] zoom setter: ${this._zoom.value} -> ${value}, incrementing changeSignal`)
        this._zoom.value = clamp(value, 0, 19)
        this._changeSignal.value++
    }


    /** Rotation in degrees getter and setter */
    get rotation(): number { return this._rotation.value }
    set rotation(value: number) {
        // Wrap rotation to [0, 360)
        this._rotation.value = value % 360
        this._changeSignal.value++
    }

    /** Tilt angle in degrees getter and setter */
    get tilt(): number { return this._tilt.value }
    set tilt(value: number) {
        this._tilt.value = clamp(value, 0, 60) // Limit tilt
        this._changeSignal.value++
    }

    /** Signal that increments whenever any field changes */
    get changeSignal(): MutableState<int> { return this._changeSignal }

    /**
     * Convert latitude/longitude to screen coordinates for current viewport.
     * @param lat Latitude
     * @param lng Longitude
     * @param viewportWidth Viewport width in pixels
     * @param viewportHeight Viewport height in pixels
     * @returns Screen point
     */
    latLngToScreen(lat: number, lng: number, viewportWidth: number, viewportHeight: number, changeSignal: int): Point {
        if (DEBUG) console.log(`[latLngToScreen] CALLED lat=${lat}, lng=${lng}, viewport=${viewportWidth}x${viewportHeight}, zoom=${this.zoom}, center=(${this.centerX},${this.centerY}), changeSignal=${changeSignal}`)
        // Convert lat/lng to world coordinates (Mercator projection)
        const worldX = this.lngToWorldX(lng)
        const worldY = this.latToWorldY(lat)

        // Get center in world coordinates
        const centerWorldX = this.lngToWorldX(this.centerX)
        const centerWorldY = this.latToWorldY(this.centerY)

        // Calculate pixel coordinates at current zoom
        const scale = Math.pow(2, this.zoom)
        const tileSize = 256.0 // Standard OSM tile size

        // World to pixel conversion
        const pixelX = (worldX - centerWorldX) * scale * tileSize + viewportWidth / 2
        const pixelY = (worldY - centerWorldY) * scale * tileSize + viewportHeight / 2

        // Apply rotation (around viewport center)
        const rad = this.rotation * Math.PI / 180
        const cos = Math.cos(rad)
        const sin = Math.sin(rad)
        const dx = pixelX - viewportWidth / 2
        const dy = pixelY - viewportHeight / 2

        const resultX = dx * cos - dy * sin + viewportWidth / 2
        const resultY = dx * sin + dy * cos + viewportHeight / 2
        if (DEBUG) console.log(`[latLngToScreen] result: (${resultX}, ${resultY}) pixel before rotation: (${pixelX}, ${pixelY}) scale=${Math.pow(2, this.zoom)}`)
        return {
            x: resultX,
            y: resultY
        }
    }

    /**
     * Convert screen coordinates to latitude/longitude for current viewport.
     * @param x Screen X coordinate
     * @param y Screen Y coordinate
     * @param viewportWidth Viewport width in pixels
     * @param viewportHeight Viewport height in pixels
     * @returns LatLng
     */
    screenToLatLng(x: number, y: number, viewportWidth: number, viewportHeight: number): LatLng {
        // Apply inverse rotation
        const rad = -this.rotation * Math.PI / 180
        const cos = Math.cos(rad)
        const sin = Math.sin(rad)
        const dx = x - viewportWidth / 2
        const dy = y - viewportHeight / 2

        const rotatedX = dx * cos - dy * sin + viewportWidth / 2
        const rotatedY = dx * sin + dy * cos + viewportHeight / 2

        // Pixel to world conversion
        const scale = Math.pow(2, this.zoom)
        const tileSize = 256.0

        const centerWorldX = this.lngToWorldX(this.centerX)
        const centerWorldY = this.latToWorldY(this.centerY)

        const worldX = centerWorldX + (rotatedX - viewportWidth / 2) / (scale * tileSize)
        const worldY = centerWorldY + (rotatedY - viewportHeight / 2) / (scale * tileSize)

        return {
            lat: this.worldYToLat(worldY),
            lng: this.worldXToLng(worldX)
        }
    }

    /**
     * Get list of visible tiles for current viewport and zoom level.
     * Tiles are ordered center-first (spiral outward from viewport center)
     * so that callers (TileLoader) naturally enqueue high-priority tiles first.
     * @param viewportWidth Viewport width in pixels
     * @param viewportHeight Viewport height in pixels
     * @returns Array of visible tiles, center-first
     */
    getVisibleTiles(viewportWidth: number, viewportHeight: number): Tile[] {
        const zoomLevel = Math.floor(this.zoom)
        const scaleInt = Math.pow(2, zoomLevel)
        const scale = Math.pow(2, this.zoom)
        const tileSize = 256.0

        const centerWorldX = this.lngToWorldX(this.centerX)
        const centerWorldY = this.latToWorldY(this.centerY)

        const halfWidthWorld = (viewportWidth / 2) / (tileSize * scale)
        const halfHeightWorld = (viewportHeight / 2) / (tileSize * scale)

        const minWorldX = centerWorldX - halfWidthWorld
        const maxWorldX = centerWorldX + halfWidthWorld
        const minWorldY = centerWorldY - halfHeightWorld
        const maxWorldY = centerWorldY + halfHeightWorld

        let tileMinX = Math.floor(minWorldX * scaleInt)
        let tileMaxX = Math.floor(maxWorldX * scaleInt)
        let tileMinY = Math.floor(minWorldY * scaleInt)
        let tileMaxY = Math.floor(maxWorldY * scaleInt)

        const margin = 1
        tileMinX -= margin
        tileMaxX += margin
        tileMinY -= margin
        tileMaxY += margin

        const maxTile = scaleInt - 1

        // Center tile (fractional position clamped to integer range)
        const centerTileX = Math.round(centerWorldX * scaleInt)
        const centerTileY = Math.round(centerWorldY * scaleInt)

        // Collect tiles into distance buckets for center-first ordering
        const tiles: Tile[] = []
        const cols = tileMaxX - tileMinX + 1
        const rows = tileMaxY - tileMinY + 1
        const total = cols * rows

        // Use Chebyshev distance (ring-based) for spiral ordering
        // Allocate buckets: max ring distance from center
        const maxRing: int = Math.max(
            Math.abs(tileMinX - centerTileX),
            Math.abs(tileMaxX - centerTileX),
            Math.abs(tileMinY - centerTileY),
            Math.abs(tileMaxY - centerTileY)
        ).toInt()
        const buckets: Tile[][] = []
        for (let r: int = 0; r <= maxRing; r++) {
            buckets.push([])
        }

        for (let tileX = tileMinX; tileX <= tileMaxX; tileX++) {
            const wrappedX = ((tileX % scaleInt) + scaleInt) % scaleInt
            for (let tileY = tileMinY; tileY <= tileMaxY; tileY++) {
                const clampedY = Math.max(0, Math.min(maxTile, tileY))
                const ring: int = Math.max(Math.abs(tileX - centerTileX), Math.abs(tileY - centerTileY)).toInt()
                buckets[ring].push({ z: zoomLevel, x: wrappedX, y: clampedY })
            }
        }

        // Flatten buckets: ring 0 (center) first, ring 1 next, etc.
        for (let r: int = 0; r <= maxRing; r++) {
            const bucket = buckets[r]
            for (let i: int = 0; i < bucket.length; i++) {
                tiles.push(bucket[i])
            }
        }

        return tiles
    }

    // Private helper methods for Mercator projection

    /** Convert longitude to world X coordinate (0-1) */
    lngToWorldX(lng: number): number {
        const worldX = (lng + 180) / 360
        //console.log(`[lngToWorldX] lng=${lng}, worldX=${worldX}`)
        return worldX
    }

    /** Convert world X coordinate (0-1) to longitude */
    worldXToLng(worldX: number): number {
        return worldX * 360 - 180
    }

    /** Convert latitude to world Y coordinate (0-1) using Mercator projection */
    latToWorldY(lat: number): number {
        const sin = Math.sin(lat * Math.PI / 180)
        const worldY = 0.5 - Math.log((1 + sin) / (1 - sin)) / (4 * Math.PI)
        return worldY
    }

    /** Convert world Y coordinate (0-1) to latitude using inverse Mercator projection */
    worldYToLat(worldY: number): number {
        return 180 / Math.PI * (2 * Math.atan(Math.exp(Math.PI * (1 - 2 * worldY))) - Math.PI / 2)
    }
}

/**
 * Creates a memoized map state.
 * @param centerLatitude Initial latitude (default: 0)
 * @param centerLongitude Initial longitude (default: 0)
 * @param zoom Initial zoom level (default: 10)
 * @returns Memoized MapState instance
 */
@memo
export function rememberMapState(
    centerLatitude: number = 0,
    centerLongitude: number = 0,
    zoom: number = 10
): MapState {
    return remember(() => new MapState(
        { lat: centerLatitude, lng: centerLongitude }, zoom
    ))
}
