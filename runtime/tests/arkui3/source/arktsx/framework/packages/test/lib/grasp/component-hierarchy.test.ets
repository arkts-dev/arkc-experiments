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
import { initCurrentStateManager } from 'arkui.incremental.runtime'
import { ComponentHierarchyDumper, DUMP_SCHEMA_VERSION } from "../../../../lib/grasp/component-hierarchy.ets"
import { ComponentNode } from "../../../../lib/components/component"
import { ComponentType } from "../../../../lib/components/types"
import { Assert, Async } from "@koalaui/harness"
import { Color } from "../../../../lib/graphics/color"
import { SemanticDrawer } from "../../../../lib/accessibility/semantic-drawer"

export async function testComponentHierarchyVisibility(): Promise<void> {
    initCurrentStateManager(true)
    await Async.suite("ComponentHierarchyDumper visibility", async () => {
        // Test 1: Basic visible component inside root bounds
        await Async.test("Component inside root bounds should be visible", async () => {
            const root = new ComponentNode(ComponentType.WindowNode)
            root.boxWidth = 800f
            root.boxHeight = 600f
            root.setGlobalPosition(0f, 0f)

            const child = new ComponentNode()
            child.boxWidth = 100f
            child.boxHeight = 50f
            child.setGlobalPosition(10f, 10f)
            child.style.visible = true
            child.discarded = false

            const visible = ComponentHierarchyDumper.computeVisibility(child, root)
            Assert.isTrue(visible)
        })

        // Test 2: Component outside root bounds (to the right)
        await Async.test("Component outside root bounds should not be visible", async () => {
            const root = new ComponentNode(ComponentType.WindowNode)
            root.boxWidth = 800f
            root.boxHeight = 600f
            root.setGlobalPosition(0f, 0f)

            const child = new ComponentNode()
            child.boxWidth = 100f
            child.boxHeight = 50f
            child.setGlobalPosition(900f, 10f)
            child.style.visible = true
            child.discarded = false

            const visible = ComponentHierarchyDumper.computeVisibility(child, root)
            Assert.isTrue(!visible)
        })

        // Test 3: Component outside root bounds (below)
        await Async.test("Component below root bounds should not be visible", async () => {
            const root = new ComponentNode(ComponentType.WindowNode)
            root.boxWidth = 800f
            root.boxHeight = 600f
            root.setGlobalPosition(0f, 0f)

            const child = new ComponentNode()
            child.boxWidth = 100f
            child.boxHeight = 50f
            child.setGlobalPosition(10f, 700f)
            child.style.visible = true
            child.discarded = false

            const visible = ComponentHierarchyDumper.computeVisibility(child, root)
            Assert.isTrue(!visible)
        })

        // Test 4: Component partially intersecting root bounds
        await Async.test("Partially intersecting component should be visible", async () => {
            const root = new ComponentNode(ComponentType.WindowNode)
            root.boxWidth = 800f
            root.boxHeight = 600f
            root.setGlobalPosition(0f, 0f)

            const child = new ComponentNode()
            child.boxWidth = 100f
            child.boxHeight = 50f
            child.setGlobalPosition(750f, 10f)
            child.style.visible = true
            child.discarded = false

            const visible = ComponentHierarchyDumper.computeVisibility(child, root)
            Assert.isTrue(visible)
        })

        // Test 5: Component with visible = false
        await Async.test("Component with visible = false should not be visible", async () => {
            const root = new ComponentNode(ComponentType.WindowNode)
            root.boxWidth = 800f
            root.boxHeight = 600f
            root.setGlobalPosition(0f, 0f)

            const child = new ComponentNode()
            child.boxWidth = 100f
            child.boxHeight = 50f
            child.setGlobalPosition(10f, 10f)
            child.style.visible = true
            child.style.visible = false
            child.discarded = false

            const visible = ComponentHierarchyDumper.computeVisibility(child, root)
            Assert.isTrue(!visible)
        })

        // Test 6: Component with style.visible = false
        await Async.test("Component with style.visible=false should not be visible", async () => {
            const root = new ComponentNode(ComponentType.WindowNode)
            root.boxWidth = 800f
            root.boxHeight = 600f
            root.setGlobalPosition(0f, 0f)

            const child = new ComponentNode()
            child.boxWidth = 100f
            child.boxHeight = 50f
            child.setGlobalPosition(10f, 10f)
            child.style.visible = false
            child.discarded = false

            const visible = ComponentHierarchyDumper.computeVisibility(child, root)
            Assert.isTrue(!visible)
        })

        // Test 7: Component discarded = true
        await Async.test("Discarded component should not be visible", async () => {
            const root = new ComponentNode(ComponentType.WindowNode)
            root.boxWidth = 800f
            root.boxHeight = 600f
            root.setGlobalPosition(0f, 0f)

            const child = new ComponentNode()
            child.boxWidth = 100f
            child.boxHeight = 50f
            child.setGlobalPosition(10f, 10f)
            child.style.visible = true
            child.discarded = true

            const visible = ComponentHierarchyDumper.computeVisibility(child, root)
            Assert.isTrue(!visible)
        })

        // Test 8: Component too small (boxWidth < 0.1)
        await Async.test("Component too small should not be visible", async () => {
            const root = new ComponentNode(ComponentType.WindowNode)
            root.boxWidth = 800f
            root.boxHeight = 600f
            root.setGlobalPosition(0f, 0f)

            const child = new ComponentNode()
            child.boxWidth = 0.05f
            child.boxHeight = 50f
            child.setGlobalPosition(10f, 10f)
            child.style.visible = true
            child.discarded = false

            const visible = ComponentHierarchyDumper.computeVisibility(child, root)
            Assert.isTrue(!visible)
        })

        // Test 9: Component too small (boxHeight < 0.1)
        await Async.test("Component too small should not be visible", async () => {
            const root = new ComponentNode(ComponentType.WindowNode)
            root.boxWidth = 800f
            root.boxHeight = 600f
            root.setGlobalPosition(0f, 0f)

            const child = new ComponentNode()
            child.boxWidth = 100f
            child.boxHeight = 0.05f
            child.setGlobalPosition(10f, 10f)
            child.style.visible = true
            child.discarded = false

            const visible = ComponentHierarchyDumper.computeVisibility(child, root)
            Assert.isTrue(!visible)
        })

        // Test 10: Component with negative coordinates (above/left of root)
        await Async.test("Component with negative x but intersecting should be visible", async () => {
            const root = new ComponentNode(ComponentType.WindowNode)
            root.boxWidth = 800f
            root.boxHeight = 600f
            root.setGlobalPosition(0f, 0f)

            const child = new ComponentNode()
            child.boxWidth = 100f
            child.boxHeight = 50f
            child.setGlobalPosition(-50f, 10f)
            child.style.visible = true
            child.discarded = false

            const visible = ComponentHierarchyDumper.computeVisibility(child, root)
            Assert.isTrue(visible)
        })
    })
}

export async function testComponentHierarchyColors(): Promise<void> {
    await Async.suite("ComponentHierarchyDumper colors", async () => {
        await Async.test("Component with background color should include backgroundColor", async () => {
            const root = new ComponentNode(ComponentType.WindowNode)
            root.boxWidth = 800f
            root.boxHeight = 600f
            root.setGlobalPosition(0f, 0f)
            root.style.color = Color.rgb(255, 0, 0) // Red background
            root.style.foreground = Color.rgb(0, 255, 0) // Green foreground

            const jsonStr = ComponentHierarchyDumper.dumpHierarchy(root, true)
            const parsed = JSON.parseJsonElement(jsonStr)

            // Check that backgroundColor exists and is correct
            const bgColorElem = parsed.tryGetElement("backgroundColor")
            Assert.isTrue(bgColorElem !== undefined, "backgroundColor should be present")
            if (bgColorElem !== undefined) {
                Assert.isTrue(bgColorElem.asString() === "ff0000", "Background color should be ff0000")
            }

            // Check that foregroundColor exists and is correct
            const fgColorElem = parsed.tryGetElement("foregroundColor")
            Assert.isTrue(fgColorElem !== undefined, "foregroundColor should be present")
            if (fgColorElem !== undefined) {
                Assert.isTrue(fgColorElem.asString() === "00ff00", "Foreground color should be 00ff00")
            }
        })
    })
}

export async function testComponentHierarchySchema(): Promise<void> {
    initCurrentStateManager(true)
    await Async.suite("ComponentHierarchyDumper dump schema", async () => {
        await Async.test("Heuristic dump (includeInvisible) carries schemaVersion on root", async () => {
            const root = new ComponentNode(ComponentType.WindowNode)
            root.boxWidth = 800f
            root.boxHeight = 600f
            root.setGlobalPosition(0f, 0f)

            const parsed = JSON.parseJsonElement(ComponentHierarchyDumper.dumpHierarchy(root, true))
            const v = parsed.tryGetElement("schemaVersion")
            Assert.isTrue(v !== undefined, "schemaVersion should be present on root")
            if (v !== undefined) {
                Assert.equal(Double.toInt(v.asDouble()), DUMP_SCHEMA_VERSION)
            }
        })

        await Async.test("Visible-filtered dump carries schemaVersion on promoted root", async () => {
            const root = new ComponentNode(ComponentType.WindowNode)
            root.boxWidth = 800f
            root.boxHeight = 600f
            root.setGlobalPosition(0f, 0f)
            root.style.visible = true
            root.discarded = false

            const parsed = JSON.parseJsonElement(ComponentHierarchyDumper.dumpHierarchy(root, false))
            const v = parsed.tryGetElement("schemaVersion")
            Assert.isTrue(v !== undefined, "schemaVersion should survive visibility filtering")
            if (v !== undefined) {
                Assert.equal(Double.toInt(v.asDouble()), DUMP_SCHEMA_VERSION)
            }
        })

        await Async.test("Semantics dump carries schemaVersion on root", async () => {
            const root = new ComponentNode(ComponentType.WindowNode)
            root.boxWidth = 800f
            root.boxHeight = 600f
            root.setGlobalPosition(0f, 0f)

            const jsonStr = ComponentHierarchyDumper.dumpHierarchyWithSemantics(root, new SemanticDrawer(), true)
            const parsed = JSON.parseJsonElement(jsonStr)
            const v = parsed.tryGetElement("schemaVersion")
            Assert.isTrue(v !== undefined, "schemaVersion should be present on semantics dump root")
            if (v !== undefined) {
                Assert.equal(Double.toInt(v.asDouble()), DUMP_SCHEMA_VERSION)
            }
        })
    })
}

// Add to test suite
export async function testComponentHierarchyDumper(): Promise<void> {
    await testComponentHierarchyVisibility()
    await testComponentHierarchyColors()
    await testComponentHierarchySchema()
}