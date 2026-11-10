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
import { Title } from "../utils/headers"
import { Column, Row, Text, Button, Divider, DividerAxis, Container, Alignment, indents, OnClick, Color, SizePolicy, shadow, roundedCorners, tr } from "arktsx.ui"
import { PointerEvent } from "arktsx.graphics"
import { rememberMutableState, MutableState } from "arkui.incremental.runtime"
import { AmbientContext } from "arktsx.ui"
import { ResourceManager, ResourceCacheConfig } from "arktsx.ui/utils"

@memo
export function TabResources(): void {
    console.log("[TabResources] rendering")
    const context = AmbientContext()
    const resourceManager = context.getResourceManager()

    // State for demo
    const loadStatus = rememberMutableState<string>(tr("readyToLoad"))
    const cacheStats = rememberMutableState<string>(tr("cacheStatsNotLoaded"))
    const loadCount = rememberMutableState<number>(0)

    // Register test resources
    const registerTestResources = () => {
        try {
            // Register a test binary resource from the test server
            resourceManager.registerResource("demo.test.binary", "http://127.0.0.1:4000/resources/test.bin")

            // Register with density variants (example)
            resourceManager.registerResourceWithDensity("demo.test.icon", "images/icon.png", [1, 2, 3])

            // Register platform-specific resources (examples)
            resourceManager.registerAsset("demo.asset.logo", "images/logo.png")
            resourceManager.registerBundleResource("demo.bundle.background", "Background.jpg")
            resourceManager.registerHarmonyResource("demo.harmony.graphic", "graphic_button")

            loadStatus.value = "Registered test resources:\n" +
                "- demo.test.binary → http://127.0.0.1:4000/resources/test.bin\n" +
                "- demo.test.icon → images/icon.png (@1x, @2x, @3x)\n" +
                "- demo.asset.logo → asset://images/logo.png\n" +
                "- demo.bundle.background → bundle://Background.jpg\n" +
                "- demo.harmony.graphic → resource://graphic_button"
        } catch (error) {
            loadStatus.value = tr("errorRegisteringResources", [error.message])
        }
    }

    // Load a test resource (async logic)
    const loadTestResource = async () => {
        try {
            loadStatus.value = "Loading demo.test.binary..."

            // Check if resource is registered
            if (!resourceManager.hasResource("demo.test.binary")) {
                registerTestResources()
            }

            // Load the resource
            const data = await resourceManager.loadResourceData("demo.test.binary")

            loadCount.value += 1
            loadStatus.value = `Loaded demo.test.binary successfully!\n` +
                `Size: ${data.size} bytes\n` +
                `Load count: ${loadCount.value}\n` +
                `Resource URL: ${resourceManager.getResourceUrl("demo.test.binary")}`
        } catch (error) {
            loadStatus.value = tr("errorLoadingResource", [error.message])
        }
    }

    // Get cache statistics
    const updateCacheStats = () => {
        try {
            const stats = resourceManager.getCacheStats()
            cacheStats.value = `Cache Statistics:\n` +
                `- Data cache: ${stats.dataCacheSize} items\n` +
                `- Font cache: ${stats.fontCacheSize} items\n` +
                `- Image painter cache: ${stats.painterCacheSize} items\n` +
                `- HTTP cache: ${stats.httpCacheSize} items (reserved)`
        } catch (error) {
            cacheStats.value = tr("errorGettingCacheStats", [error.message])
        }
    }

    // Configure cache sizes
    const configureCaches = () => {
        try {
            const config: ResourceCacheConfig = {
                dataCacheSize: 50,
                fontLoaderCacheSize: 20,
                fontRegisteredCacheSize: 10,
                painterCacheSize: 30
            }
            ResourceManager.configureCaches(config)
            updateCacheStats()
            loadStatus.value = "Cache configured:\n" +
                "- Data cache: 50 items\n" +
                "- Font loader cache: 20 items\n" +
                "- Font registered cache: 10 items\n" +
                "- Image painter cache: 30 items"
        } catch (error) {
            loadStatus.value = tr("errorConfiguringCache", [error.message])
        }
    }

    // Prefetch resources
    const prefetchResources = () => {
        try {
            resourceManager.prefetchResources(["demo.test.binary"])
            loadStatus.value = "Prefetching demo.test.binary in background..."
        } catch (error) {
            loadStatus.value = tr("errorPrefetching", [error.message])
        }
    }

    // Clear all caches
    const clearCaches = () => {
        try {
            resourceManager.clearCaches()
            updateCacheStats()
            loadStatus.value = tr("allCachesCleared")
        } catch (error) {
            loadStatus.value = tr("errorClearingCaches", [error.message])
        }
    }

    // Get registered resource IDs
    const showRegisteredResources = () => {
        try {
            const ids = resourceManager.getRegisteredResourceIds()
            if (ids.length === 0) {
                loadStatus.value = tr("noResourcesRegistered")
            } else {
                loadStatus.value = tr("registeredResources", [ids.length.toString(), ids.join("\n")])
            }
        } catch (error) {
            loadStatus.value = tr("errorGettingRegisteredResources", [error.message])
        }
    }

    // Button handler for loading test resource
    const handleLoadTestResource = (event: PointerEvent) => {
        loadTestResource()
    }

    // Button handlers for other actions
    const handleUpdateCacheStats = (event: PointerEvent) => {
        updateCacheStats()
    }

    const handleConfigureCaches = (event: PointerEvent) => {
        configureCaches()
    }

    const handlePrefetchResources = (event: PointerEvent) => {
        prefetchResources()
    }

    const handleClearCaches = (event: PointerEvent) => {
        clearCaches()
    }

    const handleShowRegisteredResources = (event: PointerEvent) => {
        showRegisteredResources()
    }


    Column({
        contentAlignment: Alignment.CenterTop,
        contentGap: 10,
        padding: indents(20, 20),
    }) {
        // Debug marker
        Title("resources")

        // Title
        Container({
            sizePolicy: SizePolicy.Wrapped,
            onAppear: () => {
                if (loadCount.value === 0) {
                    registerTestResources()
                    updateCacheStats()
                }
            }
        }) {
            Text(tr("resourceManagerDemo"), { fontSize: 20, color: Color.Navy })
        }

        Divider({ axis: DividerAxis.Horizontal, backgroundColor: Color.LightGray })

        // Status display
        Container({
            width: 600,
            minHeight: 150,
            backgroundColor: Color.WhiteSmoke,
            padding: indents(10, 10),
            corners: roundedCorners(8),
            shadow: shadow(2),
        }) {
            Text(loadStatus.value, { fontSize: 12, color: Color.Black })
        }

        // Cache stats display
        Container({
            width: 600,
            minHeight: 100,
            backgroundColor: Color.AliceBlue,
            padding: indents(10, 10),
            corners: roundedCorners(8),
            shadow: shadow(1),
        }) {
            Text(cacheStats.value, { fontSize: 11, color: Color.DarkSlateGray })
        }

        // Buttons row 1
        Row({ contentGap: 10, sizePolicy: SizePolicy.Wrapped }) {
            Button({
                width: 180,
                height: 40,
                onClick: handleLoadTestResource,
            }, () => {
                Text(tr("loadTestResource"), { fontSize: 12 })
            })

            Button({
                width: 180,
                height: 40,
                onClick: handleUpdateCacheStats,
            }, () => {
                Text(tr("refreshCacheStats"), { fontSize: 12 })
            })

            Button({
                width: 180,
                height: 40,
                onClick: handleConfigureCaches,
            }, () => {
                Text(tr("configureCaches"), { fontSize: 12 })
            })
        }

        // Buttons row 2
        Row({ contentGap: 10, sizePolicy: SizePolicy.Wrapped }) {
            Button({
                width: 180,
                height: 40,
                onClick: handlePrefetchResources,
            }, () => {
                Text(tr("prefetchResources"), { fontSize: 12 })
            })

            Button({
                width: 180,
                height: 40,
                onClick: handleClearCaches,
            }, () => {
                Text(tr("clearAllCaches"), { fontSize: 12 })
            })

            Button({
                width: 180,
                height: 40,
                onClick: handleShowRegisteredResources,
            }, () => {
                Text(tr("showRegistered"), { fontSize: 12 })
            })
        }

        // Information section
        Container({
            width: 600,
            minHeight: 80,
            backgroundColor: Color.Lavender,
            padding: indents(10, 10),
            corners: roundedCorners(8),
        }) {
            Column({ contentGap: 5 }) {
                Text(tr("resourceManagerFeatures"), { fontSize: 14, color: Color.DarkBlue })
                Text(tr("featureLogicalIds"), { fontSize: 11 })
                Text(tr("featurePlatformResources"), { fontSize: 11 })
                Text(tr("featureDensityVariants"), { fontSize: 11 })
                Text(tr("featureLruCaching"), { fontSize: 11 })
                Text(tr("featureBackgroundPrefetching"), { fontSize: 11 })
                Text(tr("featureCentralizedAccess"), { fontSize: 11 })
            }
        }
    }
}
