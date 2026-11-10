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

import { Assert } from "@koalaui/harness"
import { MapState } from "arktsx.ui/map/mapState"

// Helper to compare floating point numbers with tolerance
function assertClose(actual: number, expected: number, epsilon: number = 1e-10): void {
    Assert.isTrue(Math.abs(actual - expected) < epsilon,
        `Expected ${expected} ± ${epsilon}, got ${actual}`)
}

// Mercator projection helpers (copied from MapState private methods)
function lngToWorldX(lng: number): number {
    return (lng + 180) / 360
}

function latToWorldY(lat: number): number {
    const sin = Math.sin(lat * Math.PI / 180)
    return 0.5 - Math.log((1 + sin) / (1 - sin)) / (4 * Math.PI)
}

function worldXToLng(worldX: number): number {
    return worldX * 360 - 180
}

function worldYToLat(worldY: number): number {
    return 180 / Math.PI * (2 * Math.atan(Math.exp(Math.PI * (1 - 2 * worldY))) - Math.PI / 2)
}

interface LatLngPoint {
    lat: number
    lng: number
}

/**
 * Test MapState coordinate transformations and zoom invariance.
 */
export async function testMapStateCoordinateTransformations(): Promise<void> {
    console.log("[MapStateTest] Testing coordinate transformations")

    // Test 1: Verify latLngToScreen and screenToLatLng are inverse operations
    const test1 = () => {
        console.log("[MapStateTest] Testing inverse coordinate transformations")
        const state = new MapState({ lat: 0, lng: 0 }, 10) // center at (0,0), zoom 10
        const viewportWidth: int = 800
        const viewportHeight: int = 600

        // Test with a few different geographic points
        const testPoints: LatLngPoint[] = [
            { lat: 0, lng: 0 },
            { lat: 51.5074, lng: -0.1278 }, // London
            { lat: 40.7128, lng: -74.0060 }, // New York
            { lat: -33.8688, lng: 151.2093 }, // Sydney
        ]

        for (const point of testPoints) {
            // Convert lat/lng to screen coordinates
            const screen = state.latLngToScreen(
                point.lat, point.lng,
                viewportWidth, viewportHeight,
                state.changeSignal.value
            )

            // Convert back to lat/lng
            const latLng = state.screenToLatLng(
                screen.x, screen.y,
                viewportWidth, viewportHeight
            )

            // Verify round-trip conversion (allow small floating point error)
            assertClose(latLng.lat, point.lat, 1e-9)
            assertClose(latLng.lng, point.lng, 1e-9)

            console.log(`[MapStateTest] Inverse test passed for (${point.lat}, ${point.lng})`)
        }
    }

    // Test 2: Verify round-trip conversion invariance across zoom levels
    // LL -> screen -> LL should return same lat/lng regardless of zoom level
    const test2 = () => {
        console.log("[MapStateTest] Testing round-trip conversion invariance across zoom levels")

        const viewportWidth: int = 800
        const viewportHeight: int = 600
        const testPoints: LatLngPoint[] = [
            { lat: 51.5074, lng: -0.1278 }, // London
            { lat: 40.7128, lng: -74.0060 }, // New York
        ]

        const zoomLevels: int[] = [0, 5, 10, 15, 20]

        for (const point of testPoints) {
            let prevLat: number | null = null
            let prevLng: number | null = null

            for (const zoom of zoomLevels) {
                const state = new MapState({ lat: 0, lng: 0 }, zoom)

                // Convert lat/lng to screen coordinates
                const screen = state.latLngToScreen(
                    point.lat, point.lng,
                    viewportWidth, viewportHeight,
                    state.changeSignal.value
                )

                // Convert back to lat/lng
                const latLng = state.screenToLatLng(
                    screen.x, screen.y,
                    viewportWidth, viewportHeight
                )

                // Verify round-trip returns original point (within tolerance)
                assertClose(latLng.lat, point.lat, 1e-9)
                assertClose(latLng.lng, point.lng, 1e-9)

                // Verify consistency across zoom levels
                if (prevLat !== null && prevLng !== null) {
                    assertClose(latLng.lat, prevLat, 1e-12)
                    assertClose(latLng.lng, prevLng, 1e-12)
                }

                prevLat = latLng.lat
                prevLng = latLng.lng

                console.log(`[MapStateTest] Round-trip test passed for (${point.lat}, ${point.lng}) at zoom ${zoom}`)
            }
        }

        console.log("[MapStateTest] Round-trip invariance across zoom levels test passed")
    }

    // Test 3: Verify world distance invariance under zoom changes
    // The distance between two points in world coordinates (Mercator projection)
    // should be independent of zoom level.
    const test3 = () => {
        console.log("[MapStateTest] Testing world distance invariance under zoom changes")

        // Two geographic points
        const pointA: LatLngPoint = { lat: 51.5074, lng: -0.1278 }  // London
        const pointB: LatLngPoint = { lat: 40.7128, lng: -74.0060 } // New York

        const viewportWidth: int = 800
        const viewportHeight: int = 600

        // Test at different zoom levels
        const zoomLevels: int[] = [0, 5, 10, 15, 20]
        let prevWorldDistance: number | null = null

        for (const zoom of zoomLevels) {
            const state = new MapState({ lat: 0, lng: 0 }, zoom) // center at (0,0), different zoom

            // Convert both points to screen coordinates at this zoom level
            const screenA = state.latLngToScreen(
                pointA.lat, pointA.lng,
                viewportWidth, viewportHeight,
                state.changeSignal.value
            )
            const screenB = state.latLngToScreen(
                pointB.lat, pointB.lng,
                viewportWidth, viewportHeight,
                state.changeSignal.value
            )

            // Convert screen coordinates back to world coordinates
            // Pixel to world conversion: world = centerWorld + (pixel - viewport/2) / (scale * tileSize)
            const tileSize = 256.0
            const scale = Math.pow(2, zoom)

            // Center in world coordinates (since map center is at 0,0)
            const centerWorldX = lngToWorldX(state.centerX)
            const centerWorldY = latToWorldY(state.centerY)

            // Calculate world coordinates from pixel coordinates
            const worldAX = centerWorldX + (screenA.x - viewportWidth / 2) / (scale * tileSize)
            const worldAY = centerWorldY + (screenA.y - viewportHeight / 2) / (scale * tileSize)
            const worldBX = centerWorldX + (screenB.x - viewportWidth / 2) / (scale * tileSize)
            const worldBY = centerWorldY + (screenB.y - viewportHeight / 2) / (scale * tileSize)

            // Compute Euclidean distance in world coordinates
            const worldDistance = Math.sqrt(
                Math.pow(worldBX - worldAX, 2) +
                Math.pow(worldBY - worldAY, 2)
            )

            console.log(`[MapStateTest] Zoom ${zoom}: world distance = ${worldDistance}`)

            // Verify distance is consistent across zoom levels
            if (prevWorldDistance !== null) {
                assertClose(worldDistance, prevWorldDistance, 1e-12)
            }
            prevWorldDistance = worldDistance
        }

        console.log("[MapStateTest] World distance invariance test passed")
    }

    // Test 4: Verify pixel distance scales correctly with zoom
    // Pixel distance should double when zoom increases by 1 (scale factor 2)
    const test4 = () => {
        console.log("[MapStateTest] Testing pixel distance scaling with zoom")

        const pointA: LatLngPoint = { lat: 51.5074, lng: -0.1278 }
        const pointB: LatLngPoint = { lat: 51.5074, lng: -0.1178 } // 0.01° east of London

        const viewportWidth: int = 800
        const viewportHeight: int = 600

        // Base zoom level
        const baseZoom: int = 10
        const baseState = new MapState({ lat: 0, lng: 0 }, baseZoom)

        const screenA1 = baseState.latLngToScreen(
            pointA.lat, pointA.lng,
            viewportWidth, viewportHeight,
            baseState.changeSignal.value
        )
        const screenB1 = baseState.latLngToScreen(
            pointB.lat, pointB.lng,
            viewportWidth, viewportHeight,
            baseState.changeSignal.value
        )

        const pixelDistance1 = Math.sqrt(
            Math.pow(screenB1.x - screenA1.x, 2) +
            Math.pow(screenB1.y - screenA1.y, 2)
        )

        // Higher zoom level
        const higherZoom: int = 15 // +5 zoom levels = scale factor 2^5 = 32
        const higherState = new MapState({ lat: 0, lng: 0 }, higherZoom)

        const screenA2 = higherState.latLngToScreen(
            pointA.lat, pointA.lng,
            viewportWidth, viewportHeight,
            higherState.changeSignal.value
        )
        const screenB2 = higherState.latLngToScreen(
            pointB.lat, pointB.lng,
            viewportWidth, viewportHeight,
            higherState.changeSignal.value
        )

        const pixelDistance2 = Math.sqrt(
            Math.pow(screenB2.x - screenA2.x, 2) +
            Math.pow(screenB2.y - screenA2.y, 2)
        )

        // Expected scaling factor
        const expectedScale = Math.pow(2, higherZoom - baseZoom)
        const actualScale = pixelDistance2 / pixelDistance1

        console.log(`[MapStateTest] Zoom ${baseZoom} -> ${higherZoom}: ` +
                   `pixel distances ${pixelDistance1} -> ${pixelDistance2}, ` +
                   `scale factor ${actualScale}, expected ${expectedScale}`)

        assertClose(actualScale, expectedScale, 1e-10)
        console.log("[MapStateTest] Pixel distance scaling test passed")
    }

    test1()
    test2()
    test3()
    test4()

    console.log("[MapStateTest] All coordinate transformation tests passed")
}