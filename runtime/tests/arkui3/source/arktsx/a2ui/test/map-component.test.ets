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

import { Assert } from "@koalaui/harness"
import { A2UIMapOptions } from "arktsx.a2ui"

/**
 * Test Map component parsing from restaurant test service JSON format
 */
export async function main(): Promise<void> {
    console.log("[MapComponentTest] Testing Map component parsing");

    // Test 1: Parse basic map with center array and markers (restaurant test service format)
    {
        const jsonStr = `{
            "id": "restaurantMap",
            "component": "Map",
            "center": [40.7128, -74.0060],
            "zoom": 12,
            "style": "grid",
            "onInteraction": {
                "event": {
                    "name": "mapInteraction",
                    "context": {}
                }
            },
            "markers": [
                [40.7128, -74.0060, "Pasta Paradise"],
                [40.7135, -74.0085, "Sushi Zen"],
                [40.7110, -74.0035, "Burger Barn"]
            ]
        }`

        const jsonElement = JSON.parseJsonElement(jsonStr)
        console.log("[MapComponentTest] JSON parsed")
        Assert.isDefined(jsonElement)

        const options = A2UIMapOptions.fromJSON(jsonElement)
        console.log("[MapComponentTest] MapOptions parsed")
        Assert.isDefined(options, "MapOptions should parse successfully")
        console.log("[MapComponentTest] MapOptions defined")

        if (options) {
            console.log("[MapComponentTest] options.id = " + options.id)
            // Verify parsed values
            Assert.equal(options.id, "restaurantMap")
            console.log("[MapComponentTest] id assertion passed")

            // Center coordinates should be parsed from array
            Assert.isDefined(options.centerX)
            console.log("[MapComponentTest] centerX defined")
            Assert.isDefined(options.centerY)
            console.log("[MapComponentTest] centerY defined")
            Assert.isDefined(options.zoom)
            console.log("[MapComponentTest] zoom defined")

            // Style should be "grid" which enables debugTiles
            console.log("[MapComponentTest] Checking style, options.style = " + options.style)
            Assert.isDefined(options.style)
            console.log("[MapComponentTest] style defined")
            Assert.equal(options.style, "grid")
            console.log("[MapComponentTest] style equals 'grid'")
            console.log("[MapComponentTest] options.debugTiles = " + options.debugTiles)
            Assert.equal(options.debugTiles, true)
            console.log("[MapComponentTest] debugTiles is true")

            // onInteraction action should be parsed
            console.log("[MapComponentTest] Checking onInteraction, options.onInteraction = " + options.onInteraction)
            Assert.isDefined(options.onInteraction)
            console.log("[MapComponentTest] onInteraction defined")

            // Markers should be parsed into point arrays
            console.log("[MapComponentTest] Checking point arrays")
            console.log("[MapComponentTest] pointLatitudes = " + options.pointLatitudes)
            console.log("[MapComponentTest] pointLongitudes = " + options.pointLongitudes)
            console.log("[MapComponentTest] pointLabels = " + options.pointLabels)
            Assert.isDefined(options.pointLatitudes)
            console.log("[MapComponentTest] pointLatitudes defined")
            Assert.isDefined(options.pointLongitudes)
            console.log("[MapComponentTest] pointLongitudes defined")
            Assert.isDefined(options.pointLabels)
            console.log("[MapComponentTest] pointLabels defined")

            // For static values, these should be string arrays
            // @SuppressWarnings("unchecked-cast")
            const latitudes = options.pointLatitudes as string[]
            // @SuppressWarnings("unchecked-cast")
            const longitudes = options.pointLongitudes as string[]
            // @SuppressWarnings("unchecked-cast")
            const labels = options.pointLabels as string[]

            console.log("[MapComponentTest] latitudes = " + latitudes)
            console.log("[MapComponentTest] longitudes = " + longitudes)
            console.log("[MapComponentTest] labels = " + labels)

            // @SuppressWarnings("implicit-truthiness")
            if (latitudes && longitudes && labels) {
                console.log("[MapComponentTest] Inside if block")
                // Check counts match
                console.log("[MapComponentTest] latitudes.length = " + latitudes.length)
                Assert.equal(latitudes.length, 3)
                console.log("[MapComponentTest] latitudes length assertion passed")
                Assert.equal(longitudes.length, 3)
                console.log("[MapComponentTest] longitudes length assertion passed")
                Assert.equal(labels.length, 3)
                console.log("[MapComponentTest] labels length assertion passed")

                // Check first marker
                console.log("[MapComponentTest] latitudes[0] = " + latitudes[0])
                console.log("[MapComponentTest] expected '40.7128'")
                // Compare as numbers to avoid floating point representation differences
                const latNum = Number.parseFloat(latitudes[0])
                const expectedLatNum = 40.7128
                Assert.equal(latNum, expectedLatNum)
                console.log("[MapComponentTest] latitude assertion passed")
                console.log("[MapComponentTest] longitudes[0] = " + longitudes[0])
                console.log("[MapComponentTest] expected '-74.0060'")
                const lngNum = Number.parseFloat(longitudes[0])
                const expectedLngNum = -74.0060
                Assert.equal(lngNum, expectedLngNum)
                console.log("[MapComponentTest] longitude assertion passed")
                Assert.equal(labels[0], "Pasta Paradise")
                console.log("[MapComponentTest] label assertion passed")
            }
        }
        console.log("[MapComponentTest] Test 1 completed")
    }


    // Test 2: Parse map with dynamic values (data binding)
    {
        console.log("[MapComponentTest] Starting Test 2: dynamic values")
        const jsonStr = `{
            "id": "dynamicMap",
            "component": "Map",
            "center": [{"path": "/mapCenterLat"}, {"path": "/mapCenterLng"}],
            "zoom": {"path": "/mapZoom"},
            "markers": {"path": "/restaurantMarkers"}
        }`

        console.log("[MapComponentTest] Parsing JSON for dynamic values")
        const jsonElement = JSON.parseJsonElement(jsonStr)
        console.log("[MapComponentTest] JSON parsed for dynamic values")
        const options = A2UIMapOptions.fromJSON(jsonElement)
        console.log("[MapComponentTest] MapOptions.fromJSON returned: " + options)
        Assert.isDefined(options, "Dynamic values should parse")

        if (options) {
            console.log("[MapComponentTest] Dynamic options parsed, id = " + options.id)
            Assert.equal(options.id, "dynamicMap")
            // Dynamic values are stored as DataBinding objects
            // We just need to ensure they're parsed without errors
            console.log("[MapComponentTest] Checking centerX: " + options.centerX)
            Assert.isDefined(options.centerX)
            console.log("[MapComponentTest] Checking centerY: " + options.centerY)
            Assert.isDefined(options.centerY)
            console.log("[MapComponentTest] Checking zoom: " + options.zoom)
            Assert.isDefined(options.zoom)
            console.log("[MapComponentTest] Checking pointLatitudes: " + options.pointLatitudes)
            // For dynamic markers (data binding), pointLatitudes may be undefined
            // That's acceptable - markers will be resolved at runtime
            console.log("[MapComponentTest] Test 2 completed")
        }
    }

    console.log("[MapComponentTest] All tests passed")
}
