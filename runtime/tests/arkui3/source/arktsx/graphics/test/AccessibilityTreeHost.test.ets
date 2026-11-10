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

import { Assert, suite, test } from "@koalaui/harness"
import { AccessibilityTreeHost } from "arktsx.graphics"
import { DirectBuffer } from "arktsx.io"

/**
 * Tests for the AccessibilityTreeHost deserialization and query API.
 *
 * These tests construct binary buffers matching the format produced by
 * AccessibilityBridge / TreeSerializer in the framework layer, push them
 * to the native cache, and verify that all getter methods return correct
 * values. This validates the serializer/deserializer contract without
 * requiring the full framework stack.
 */

// Binary format constants (must match bridge.ets NODE_ENTRY_SIZE etc.)
const NODE_ENTRY_SIZE: int = 80
const HEADER_SIZE: int = 8
const ACTION_ENTRY_SIZE: int = 8

// Offsets within a node entry
const OFF_NODE_ID: int = 0
const OFF_PARENT_ID: int = 8
const OFF_LABEL_OFFSET: int = 16
const OFF_ROLE_OFFSET: int = 20
const OFF_VALUE_OFFSET: int = 24
const OFF_HINT_OFFSET: int = 28
const OFF_ERROR_OFFSET: int = 32
const OFF_IS_ENABLED: int = 36
const OFF_IS_REQUIRED: int = 37
const OFF_IS_INVALID: int = 38
const OFF_IS_FOCUSED: int = 39
const OFF_HEADING_LEVEL: int = 40
const OFF_TEXT_DIRECTION: int = 44
const OFF_IS_CHECKED: int = 45
const OFF_BOUNDS_LEFT: int = 48
const OFF_BOUNDS_TOP: int = 52
const OFF_BOUNDS_RIGHT: int = 56
const OFF_BOUNDS_BOTTOM: int = 60
const OFF_CHILD_COUNT: int = 64
const OFF_CHILDREN_OFFSET: int = 68
const OFF_ACTION_COUNT: int = 72
const OFF_ACTIONS_OFFSET: int = 76

const NO_STRING: int = -1
const POOL_BASE: int = HEADER_SIZE  // string pool starts right after header

// Preallocated typed arrays for IEEE 754 float reinterpretation
const F32: Float32Array = new Float32Array(1)
const I32: Int32Array = new Int32Array(F32.buffer)

// ---- Helpers ---------------------------------------------------------------

function writeLongLE(buf: DirectBuffer, offset: int, value: long): void {
    buf.writeInt32(offset, (value & 0xFFFFFFFF).toInt())
    const hi: int = (value >= 0 ? 0 : -1)
    buf.writeInt32(offset + 4, hi)
}

function writeFloatLE(buf: DirectBuffer, offset: int, value: float): void {
    F32[0] = value
    buf.writeInt32(offset, I32[0].toInt())
}

/**
 * Write a null-terminated string to the buffer (ASCII subset only).
 * Returns bytes written including null terminator.
 */
function writeCString(buf: DirectBuffer, offset: int, text: string): int {
    let written: int = 0
    for (let i = 0; i < text.length; i++) {
        buf.writeInt8(offset + written, text.charCodeAt(i))
        written += 1
    }
    buf.writeInt8(offset + written, 0)
    written += 1
    return written
}

/**
 * Write a single node entry at the given offset.
 * Helper used by multi-node tree construction.
 */
function writeNode(
    buf: DirectBuffer, nodeOff: int,
    nodeId: long, parentId: long,
    labelOff: int, roleOff: int,
): void {
    writeLongLE(buf, nodeOff + OFF_NODE_ID, nodeId)
    writeLongLE(buf, nodeOff + OFF_PARENT_ID, parentId)
    buf.writeInt32(nodeOff + OFF_LABEL_OFFSET, labelOff)
    buf.writeInt32(nodeOff + OFF_ROLE_OFFSET, roleOff)
    buf.writeInt32(nodeOff + OFF_VALUE_OFFSET, NO_STRING)
    buf.writeInt32(nodeOff + OFF_HINT_OFFSET, NO_STRING)
    buf.writeInt32(nodeOff + OFF_ERROR_OFFSET, NO_STRING)
    buf.writeInt8(nodeOff + OFF_IS_ENABLED, 1)
    buf.writeInt8(nodeOff + OFF_IS_REQUIRED, 0)
    buf.writeInt8(nodeOff + OFF_IS_INVALID, 0)
    buf.writeInt8(nodeOff + OFF_IS_FOCUSED, 0)
    buf.writeInt32(nodeOff + OFF_HEADING_LEVEL, 0)
    buf.writeInt8(nodeOff + OFF_TEXT_DIRECTION, 0)
    buf.writeInt8(nodeOff + OFF_IS_CHECKED, 0)
    // Padding bytes 46-47
    buf.writeInt8(nodeOff + 46, 0)
    buf.writeInt8(nodeOff + 47, 0)
    writeFloatLE(buf, nodeOff + OFF_BOUNDS_LEFT, 0.0.toFloat())
    writeFloatLE(buf, nodeOff + OFF_BOUNDS_TOP, 0.0.toFloat())
    writeFloatLE(buf, nodeOff + OFF_BOUNDS_RIGHT, 100.0.toFloat())
    writeFloatLE(buf, nodeOff + OFF_BOUNDS_BOTTOM, 50.0.toFloat())
    buf.writeInt32(nodeOff + OFF_CHILD_COUNT, 0)
    buf.writeInt32(nodeOff + OFF_CHILDREN_OFFSET, NO_STRING)
    buf.writeInt32(nodeOff + OFF_ACTION_COUNT, 0)
    buf.writeInt32(nodeOff + OFF_ACTIONS_OFFSET, NO_STRING)
}

// ---- Tests -----------------------------------------------------------------

export function main(): void {
    suite("AccessibilityTreeHost") {

        test("Create and getNodeCount (empty)") {
            const host = AccessibilityTreeHost.create()
            Assert.isDefined(host)
            Assert.equal(host.getNodeCount(), 0)
        }

        test("pushTreeUpdate: single node with label and role") {
            const host = AccessibilityTreeHost.create()

            // Build a simple one-node tree: button with label "OK", role "button"
            const label = "OK"
            const role = "button"
            const strings: string[] = [label, role]
            const poolOffsets: int[] = [0, label.length + 1]
            let poolSize: int = strings[0].length + 1 + strings[1].length + 1

            const totalSize = HEADER_SIZE + poolSize + NODE_ENTRY_SIZE
            const buf = new DirectBuffer(totalSize)
            buf.writeInt32(0, 1)  // nodeCount = 1
            buf.writeInt32(4, poolSize)

            let poolPos = POOL_BASE
            for (let i = 0; i < strings.length; i++) {
                poolPos += writeCString(buf, poolPos, strings[i])
            }

            const nodeOff = POOL_BASE + poolSize
            writeNode(buf, nodeOff, 42, -1, poolOffsets[0], poolOffsets[1])

            host.pushTreeUpdate(buf.address(), buf.length())

            Assert.equal(host.getNodeCount(), 1)
            Assert.equal(host.getNodeLabel(42), "OK")
            Assert.equal(host.getNodeRole(42), "button")
            Assert.equal(host.getNodeParentId(42), -1)
            Assert.isTrue(host.getNodeEnabled(42))
            Assert.isFalse(host.getNodeFocused(42))
            Assert.equal(host.getNodeChildCount(42), 0)
            Assert.equal(host.getNodeActionCount(42), 0)

            buf.close()
        }

        test("pushTreeUpdate: bounds") {
            const host = AccessibilityTreeHost.create()

            const label = "Box"
            const role = "image"
            const strings: string[] = [label, role]
            let poolSize: int = 0
            for (let i = 0; i < strings.length; i++) {
                poolSize += strings[i].length + 1
            }

            const totalSize = HEADER_SIZE + poolSize + NODE_ENTRY_SIZE
            const buf = new DirectBuffer(totalSize)
            buf.writeInt32(0, 1)
            buf.writeInt32(4, poolSize)

            let poolPos = POOL_BASE
            for (let i = 0; i < strings.length; i++) {
                poolPos += writeCString(buf, poolPos, strings[i])
            }

            const nodeOff = POOL_BASE + poolSize
            const poolOffs: int[] = [0, label.length + 1]
            writeNode(buf, nodeOff, 99, -1, poolOffs[0], poolOffs[1])

            // Override bounds with specific values
            writeFloatLE(buf, nodeOff + OFF_BOUNDS_LEFT, 10.0.toFloat())
            writeFloatLE(buf, nodeOff + OFF_BOUNDS_TOP, 20.0.toFloat())
            writeFloatLE(buf, nodeOff + OFF_BOUNDS_RIGHT, 110.0.toFloat())
            writeFloatLE(buf, nodeOff + OFF_BOUNDS_BOTTOM, 60.0.toFloat())

            host.pushTreeUpdate(buf.address(), buf.length())

            Assert.equal(host.getNodeCount(), 1)
            Assert.equal(host.getNodeBoundsLeft(99).toInt(), 10)
            Assert.equal(host.getNodeBoundsTop(99).toInt(), 20)
            Assert.equal(host.getNodeBoundsRight(99).toInt(), 110)
            Assert.equal(host.getNodeBoundsBottom(99).toInt(), 60)

            buf.close()
        }

        test("pushTreeUpdate: parent-child relationship") {
            const host = AccessibilityTreeHost.create()

            // 6 strings: [label0, role0, label1, role1, label2, role2]
            const s0 = "Group"
            const s1 = "group"
            const s2 = "Btn1"
            const s3 = "button"
            const s4 = "Btn2"
            const s5 = "button"
            const off0: int = 0
            const off1: int = off0 + s0.length + 1
            const off2: int = off1 + s1.length + 1
            const off3: int = off2 + s2.length + 1
            const off4: int = off3 + s3.length + 1
            const off5: int = off4 + s4.length + 1
            const poolSize: int = off5 + s5.length + 1

            const nodeCount: int = 3
            const nodesSize = nodeCount * NODE_ENTRY_SIZE
            const childrenSize = 2 * 8  // root has 2 children
            const totalSize = HEADER_SIZE + poolSize + nodesSize + childrenSize

            const buf = new DirectBuffer(totalSize)
            buf.writeInt32(0, nodeCount)
            buf.writeInt32(4, poolSize)

            let poolPos = POOL_BASE
            poolPos += writeCString(buf, poolPos, s0)
            poolPos += writeCString(buf, poolPos, s1)
            poolPos += writeCString(buf, poolPos, s2)
            poolPos += writeCString(buf, poolPos, s3)
            poolPos += writeCString(buf, poolPos, s4)
            poolPos += writeCString(buf, poolPos, s5)

            const nodesBase = POOL_BASE + poolSize
            const childrenBase = nodesBase + nodesSize

            // Node 0: root (id=1, parent=-1), 2 children
            writeNode(buf, nodesBase, 1, -1, off0, off1)
            buf.writeInt32(nodesBase + OFF_CHILD_COUNT, 2)
            buf.writeInt32(nodesBase + OFF_CHILDREN_OFFSET, childrenBase)
            writeLongLE(buf, childrenBase, 2)
            writeLongLE(buf, childrenBase + 8, 3)

            // Node 1: child 1 (id=2, parent=1)
            writeNode(buf, nodesBase + NODE_ENTRY_SIZE, 2, 1, off2, off3)

            // Node 2: child 2 (id=3, parent=1)
            writeNode(buf, nodesBase + 2 * NODE_ENTRY_SIZE, 3, 1, off4, off5)

            host.pushTreeUpdate(buf.address(), buf.length())

            Assert.equal(host.getNodeCount(), 3)

            // Parent relationships
            Assert.equal(host.getNodeParentId(1), -1)
            Assert.equal(host.getNodeParentId(2), 1)
            Assert.equal(host.getNodeParentId(3), 1)

            // Root has 2 children
            Assert.equal(host.getNodeChildCount(1), 2)
            Assert.equal(host.getNodeChildId(1, 0), 2)
            Assert.equal(host.getNodeChildId(1, 1), 3)

            // Children have no children
            Assert.equal(host.getNodeChildCount(2), 0)
            Assert.equal(host.getNodeChildCount(3), 0)

            // Labels
            Assert.equal(host.getNodeLabel(1), "Group")
            Assert.equal(host.getNodeLabel(2), "Btn1")
            Assert.equal(host.getNodeLabel(3), "Btn2")

            buf.close()
        }

        test("pushTreeUpdate: checked state via isChecked byte") {
            const host = AccessibilityTreeHost.create()

            const label = "Accept"
            const role = "checkbox"
            const strings: string[] = [label, role]
            const poolOffsets: int[] = [0, label.length + 1]
            let poolSize: int = 0
            for (let i = 0; i < strings.length; i++) {
                poolSize += strings[i].length + 1
            }

            const totalSize = HEADER_SIZE + poolSize + NODE_ENTRY_SIZE
            const buf = new DirectBuffer(totalSize)
            buf.writeInt32(0, 1)
            buf.writeInt32(4, poolSize)

            let poolPos = POOL_BASE
            for (let i = 0; i < strings.length; i++) {
                poolPos += writeCString(buf, poolPos, strings[i])
            }

            const nodeOff = POOL_BASE + poolSize
            writeNode(buf, nodeOff, 10, -1, poolOffsets[0], poolOffsets[1])

            // Override: set isChecked = true and role = checkbox
            buf.writeInt8(nodeOff + OFF_IS_CHECKED, 1)

            host.pushTreeUpdate(buf.address(), buf.length())

            Assert.equal(host.getNodeCount(), 1)
            Assert.isTrue(host.getNodeCheckable(10))   // role = checkbox
            Assert.isTrue(host.getNodeChecked(10))      // isChecked byte = 1

            buf.close()
        }

        test("pushTreeUpdate: unchecked checkbox is not checked") {
            const host = AccessibilityTreeHost.create()

            const label = "Decline"
            const role = "checkbox"
            const strings: string[] = [label, role]
            const poolOffsets: int[] = [0, label.length + 1]
            let poolSize: int = 0
            for (let i = 0; i < strings.length; i++) {
                poolSize += strings[i].length + 1
            }

            const totalSize = HEADER_SIZE + poolSize + NODE_ENTRY_SIZE
            const buf = new DirectBuffer(totalSize)
            buf.writeInt32(0, 1)
            buf.writeInt32(4, poolSize)

            let poolPos = POOL_BASE
            for (let i = 0; i < strings.length; i++) {
                poolPos += writeCString(buf, poolPos, strings[i])
            }

            const nodeOff = POOL_BASE + poolSize
            writeNode(buf, nodeOff, 11, -1, poolOffsets[0], poolOffsets[1])
            // isChecked remains 0 (default from writeNode)

            host.pushTreeUpdate(buf.address(), buf.length())

            Assert.equal(host.getNodeCount(), 1)
            Assert.isTrue(host.getNodeCheckable(11))
            Assert.isFalse(host.getNodeChecked(11))

            buf.close()
        }

        test("pushTreeUpdate: heading level") {
            const host = AccessibilityTreeHost.create()

            const label = "Title"
            const role = "text"
            const strings: string[] = [label, role]
            const poolOffsets: int[] = [0, label.length + 1]
            let poolSize: int = 0
            for (let i = 0; i < strings.length; i++) {
                poolSize += strings[i].length + 1
            }

            const totalSize = HEADER_SIZE + poolSize + NODE_ENTRY_SIZE
            const buf = new DirectBuffer(totalSize)
            buf.writeInt32(0, 1)
            buf.writeInt32(4, poolSize)

            let poolPos = POOL_BASE
            for (let i = 0; i < strings.length; i++) {
                poolPos += writeCString(buf, poolPos, strings[i])
            }

            const nodeOff = POOL_BASE + poolSize
            writeNode(buf, nodeOff, 100, -1, poolOffsets[0], poolOffsets[1])
            buf.writeInt32(nodeOff + OFF_HEADING_LEVEL, 2)

            host.pushTreeUpdate(buf.address(), buf.length())

            Assert.equal(host.getNodeHeadingLevel(100), 2)

            buf.close()
        }

        test("Action queue: enqueue, dequeue text, complete") {
            const host = AccessibilityTreeHost.create()

            // Initially empty
            Assert.isTrue(host.dequeueActionNodeId() < 0)

            // Enqueue SET_TEXT action (actionType=6)
            host.enqueueSetTextAction(42, "Hello World")
            Assert.equal(host.dequeueActionNodeId(), 42)
            Assert.equal(host.dequeueActionType(), 6)
            Assert.equal(host.getPendingActionText(), "Hello World")

            // Complete
            host.completePendingAction(true)

            // Queue should be empty again
            Assert.isTrue(host.dequeueActionNodeId() < 0)
        }

        test("Action queue: sequential actions") {
            const host = AccessibilityTreeHost.create()

            // Enqueue first
            host.enqueueSetTextAction(1, "First")
            Assert.equal(host.dequeueActionNodeId(), 1)
            Assert.equal(host.getPendingActionText(), "First")
            host.completePendingAction(true)
            Assert.isTrue(host.dequeueActionNodeId() < 0)

            // Enqueue second
            host.enqueueSetTextAction(2, "Second")
            Assert.equal(host.dequeueActionNodeId(), 2)
            Assert.equal(host.getPendingActionText(), "Second")
            host.completePendingAction(true)
            Assert.isTrue(host.dequeueActionNodeId() < 0)
        }

        test("Focused node: setFocusedNode does not crash") {
            const host = AccessibilityTreeHost.create()

            const label = "Btn"
            const role = "button"
            const strings: string[] = [label, role]
            const poolOffsets: int[] = [0, label.length + 1]
            let poolSize: int = 0
            for (let i = 0; i < strings.length; i++) {
                poolSize += strings[i].length + 1
            }

            const totalSize = HEADER_SIZE + poolSize + NODE_ENTRY_SIZE
            const buf = new DirectBuffer(totalSize)
            buf.writeInt32(0, 1)
            buf.writeInt32(4, poolSize)
            let poolPos = POOL_BASE
            for (let i = 0; i < strings.length; i++) {
                poolPos += writeCString(buf, poolPos, strings[i])
            }
            const nodeOff = POOL_BASE + poolSize
            writeNode(buf, nodeOff, 99, -1, poolOffsets[0], poolOffsets[1])

            host.pushTreeUpdate(buf.address(), buf.length())
            buf.close()

            // setFocusedNode sets a host-level atomic, separate from the
            // tree cache's isFocused byte. Just verify it doesn't crash.
            host.setFocusedNode(99)
            Assert.isTrue(true)  // reached without exception
        }

        test("pushTreeUpdate: tree replacement clears old nodes") {
            const host = AccessibilityTreeHost.create()

            // Push first tree (node 1)
            const buildBuf = (nodeId: long, label: string, role: string): DirectBuffer => {
                const strings: string[] = [label, role]
                const poolOffsets: int[] = [0, label.length + 1]
                let poolSize: int = 0
                for (let i = 0; i < strings.length; i++) {
                    poolSize += strings[i].length + 1
                }

                const totalSize = HEADER_SIZE + poolSize + NODE_ENTRY_SIZE
                const buf = new DirectBuffer(totalSize)
                buf.writeInt32(0, 1)
                buf.writeInt32(4, poolSize)
                let pos = POOL_BASE
                for (let i = 0; i < strings.length; i++) {
                    pos += writeCString(buf, pos, strings[i])
                }
                writeNode(buf, POOL_BASE + poolSize, nodeId, -1, poolOffsets[0], poolOffsets[1])
                return buf
            }

            const buf1 = buildBuf(1, "First", "button")
            host.pushTreeUpdate(buf1.address(), buf1.length())
            buf1.close()
            Assert.equal(host.getNodeCount(), 1)
            Assert.equal(host.getNodeLabel(1), "First")

            const buf2 = buildBuf(2, "Second", "text")
            host.pushTreeUpdate(buf2.address(), buf2.length())
            buf2.close()
            Assert.equal(host.getNodeCount(), 1)
            Assert.equal(host.getNodeLabel(2), "Second")

            // Old node 1 should be gone (returns empty string)
            Assert.equal(host.getNodeLabel(1), "")
        }

        test("pushTreeUpdate: empty buffer (< 8 bytes) is ignored") {
            const host = AccessibilityTreeHost.create()

            const empty = new DirectBuffer(4)
            empty.writeInt32(0, 0)
            host.pushTreeUpdate(empty.address(), empty.length())
            empty.close()

            Assert.equal(host.getNodeCount(), 0)
        }

        test("Node role derivation: checkable roles") {
            const host = AccessibilityTreeHost.create()

            // Node 1: checkbox, Node 2: switch, Node 3: radio
            const l0 = "Check"
            const r0 = "checkbox"
            const l1 = "Toggle"
            const r1 = "switch"
            const l2 = "Option"
            const r2 = "radio"

            const oL0: int = 0
            const oR0: int = oL0 + l0.length + 1
            const oL1: int = oR0 + r0.length + 1
            const oR1: int = oL1 + l1.length + 1
            const oL2: int = oR1 + r1.length + 1
            const oR2: int = oL2 + l2.length + 1
            const poolSize: int = oR2 + r2.length + 1

            const nodeCount: int = 3
            const totalSize = HEADER_SIZE + poolSize + nodeCount * NODE_ENTRY_SIZE
            const buf = new DirectBuffer(totalSize)
            buf.writeInt32(0, nodeCount)
            buf.writeInt32(4, poolSize)

            let poolPos = POOL_BASE
            poolPos += writeCString(buf, poolPos, l0)
            poolPos += writeCString(buf, poolPos, r0)
            poolPos += writeCString(buf, poolPos, l1)
            poolPos += writeCString(buf, poolPos, r1)
            poolPos += writeCString(buf, poolPos, l2)
            poolPos += writeCString(buf, poolPos, r2)

            const nodesBase = POOL_BASE + poolSize
            writeNode(buf, nodesBase, 1, -1, oL0, oR0)
            writeNode(buf, nodesBase + NODE_ENTRY_SIZE, 2, -1, oL1, oR1)
            writeNode(buf, nodesBase + 2 * NODE_ENTRY_SIZE, 3, -1, oL2, oR2)

            host.pushTreeUpdate(buf.address(), buf.length())
            buf.close()

            Assert.isTrue(host.getNodeCheckable(1))
            Assert.isFalse(host.getNodeScrollable(1))
            Assert.isFalse(host.getNodeEditable(1))
            Assert.isTrue(host.getNodeCheckable(2))
            Assert.isFalse(host.getNodeScrollable(2))
            Assert.isFalse(host.getNodeEditable(2))
            Assert.isTrue(host.getNodeCheckable(3))
            Assert.isFalse(host.getNodeScrollable(3))
            Assert.isFalse(host.getNodeEditable(3))
        }

        test("Node role derivation: scrollable and editable") {
            const host = AccessibilityTreeHost.create()

            const labels: string[] = ["Items", "Name"]
            const roles: string[] = ["list", "textinput"]
            let poolSize: int = 0
            for (let i = 0; i < 2; i++) {
                poolSize += labels[i].length + 1 + roles[i].length + 1
            }

            const nodeCount: int = 2
            const totalSize = HEADER_SIZE + poolSize + nodeCount * NODE_ENTRY_SIZE
            const buf = new DirectBuffer(totalSize)
            buf.writeInt32(0, nodeCount)
            buf.writeInt32(4, poolSize)

            let poolPos = POOL_BASE
            for (let i = 0; i < 2; i++) {
                poolPos += writeCString(buf, poolPos, labels[i])
                poolPos += writeCString(buf, poolPos, roles[i])
            }

            const nodesBase = POOL_BASE + poolSize
            const labelOff0: int = 0
            const roleOff0: int = labels[0].length + 1
            const labelOff1: int = labels[0].length + 1 + roles[0].length + 1
            const roleOff1: int = labels[0].length + 1 + roles[0].length + 1 + labels[1].length + 1

            writeNode(buf, nodesBase, 4, -1, labelOff0, roleOff0)
            writeNode(buf, nodesBase + NODE_ENTRY_SIZE, 5, -1, labelOff1, roleOff1)

            host.pushTreeUpdate(buf.address(), buf.length())
            buf.close()

            Assert.isTrue(host.getNodeScrollable(4))
            Assert.isTrue(host.getNodeEditable(5))
        }

        test("Query non-existent node returns defaults") {
            const host = AccessibilityTreeHost.create()

            Assert.equal(host.getNodeLabel(99999), "")
            Assert.equal(host.getNodeRole(99999), "")
            Assert.equal(host.getNodeValue(99999), "")
            Assert.equal(host.getNodeHint(99999), "")
            Assert.equal(host.getNodeParentId(99999), -1)
            Assert.equal(host.getNodeChildCount(99999), 0)
            Assert.equal(host.getNodeActionCount(99999), 0)
        }

        test("getQueryCount: reader queries increment, ArkTS calls do not") {
            const host = AccessibilityTreeHost.create()

            const before = host.getQueryCount()
            // Reader-driven getters must count
            host.getNodeCount()
            host.getNodeLabel(42)
            host.getNodeBoundsLeft(42)
            host.setFocusedNode(7)
            const afterQueries = host.getQueryCount()
            Assert.isTrue(afterQueries > before)

            // ArkTS-driven per-frame calls must not count (they would keep a
            // stopped reader looking active)
            const emptyTree = new DirectBuffer(HEADER_SIZE)
            emptyTree.writeInt32(0, 0)  // nodeCount = 0
            emptyTree.writeInt32(4, 0)  // stringPoolSize = 0
            host.pushTreeUpdate(emptyTree.address(), emptyTree.length())
            emptyTree.close()
            host.dequeueActionNodeId()
            host.dequeueActionType()
            host.completePendingAction(true)
            Assert.equal(host.getQueryCount(), afterQueries)
        }
    }
}
