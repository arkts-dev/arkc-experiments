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

/**
 * Cross-platform accessibility bridge.
 *
 * Serializes the semantic tree (SemanticNodeData[]) into a flat binary buffer
 * and pushes it to the native AccessibilityTreeHost cache via IDL interop.
 *
 * The native host serves OHOS/Android/iOS system accessibility callbacks
 * from the cached data — no ArkTS callback needed per query.
 */

import { DirectBuffer } from "arktsx.io"
import { AccessibilityTreeHost } from "arktsx.graphics"
import {
    SemanticNodeData,
    SemanticAction,
    ActionType,
} from "./semantics"
import { SemanticsDirtyTracker } from "./semanticsDirty"

// ---- Binary serialization constants (must match C++ AccessibilityTreeHost.cc) ----

/** Node entry size in bytes. */
const NODE_ENTRY_SIZE: int = 80

// Offsets within a node entry:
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
const OFF_IS_CHECKED: int = 45
const OFF_HEADING_LEVEL: int = 40
const OFF_TEXT_DIRECTION: int = 44
const OFF_BOUNDS_LEFT: int = 48
const OFF_BOUNDS_TOP: int = 52
const OFF_BOUNDS_RIGHT: int = 56
const OFF_BOUNDS_BOTTOM: int = 60
const OFF_CHILD_COUNT: int = 64
const OFF_CHILDREN_OFFSET: int = 68
const OFF_ACTION_COUNT: int = 72
const OFF_ACTIONS_OFFSET: int = 76

/** Header size in bytes: nodeCount (4) + stringPoolSize (4). */
const HEADER_SIZE: int = 8

/** Per-action entry size: actionType (4) + labelOffset (4). */
const ACTION_ENTRY_SIZE: int = 8

/** Sentinel for empty-string offsets. */
const NO_STRING: int = -1

/** Set to true during development to enable per-frame a11y debug logging. */
const DEBUG_A11Y: boolean = false

// ---- Low-level serialization helpers -------------------------------------------

/**
 * Write a 64-bit signed integer in little-endian byte order.
 *
 * Uses two int32 writes: low 32 bits then high 32 bits.
 * For ArkTS long values (node IDs) that fit in int32 range (< 2^31),
 * sign extension correctly sets the upper 32 bits.
 */
function writeLongLE(buf: DirectBuffer, offset: int, value: long): void {
    // Low 32 bits
    buf.writeInt32(offset, (value & 0xFFFFFFFF).toInt())
    // High 32 bits — sign-extend
    const hi: int = (value >= 0 ? 0 : -1)
    buf.writeInt32(offset + 4, hi)
}

/**
 * Write a 32-bit IEEE 754 float in little-endian byte order.
 * Uses preallocated typed arrays to avoid per-frame GC pressure.
 * The f32/i32 arrays must be a Float32Array(1) / Int32Array sharing the same buffer.
 */
function writeFloat32LE(buf: DirectBuffer, offset: int, value: float,
                        f32: Float32Array, i32: Int32Array): void {
    f32[0] = value
    buf.writeInt32(offset, i32[0].toInt())
}

/**
 * Write a null-terminated UTF-8 string to the buffer.
 *
 * Encodes each character to 1-3 byte UTF-8 sequences:
 *   U+0000-U+007F → 1 byte
 *   U+0080-U+07FF → 2 bytes
 *   U+0800-U+FFFF → 3 bytes (BMP range, covers all JS chars)
 *
 * Returns the number of bytes written INCLUDING the null terminator.
 */
function writeCString(buf: DirectBuffer, offset: int, text: string): int {
    let written: int = 0
    for (let i = 0; i < text.length; i++) {
        const ch: int = text.charCodeAt(i)
        if (ch < 0x80) {
            // ASCII: single byte
            buf.writeInt8(offset + written, ch)
            written += 1
        } else if (ch < 0x800) {
            // 2-byte UTF-8
            buf.writeInt8(offset + written, 0xC0 | (ch >> 6))
            buf.writeInt8(offset + written + 1, 0x80 | (ch & 0x3F))
            written += 2
        } else {
            // 3-byte UTF-8 (BMP range, covers all JS chars)
            buf.writeInt8(offset + written, 0xE0 | (ch >> 12))
            buf.writeInt8(offset + written + 1, 0x80 | ((ch >> 6) & 0x3F))
            buf.writeInt8(offset + written + 2, 0x80 | (ch & 0x3F))
            written += 3
        }
    }
    // Null terminator
    buf.writeInt8(offset + written, 0)
    written += 1
    return written
}

// ---- Serializer ---------------------------------------------------------------

interface StringEntry {
    text: string
    offset: int  // filled during pool construction
}

class TreeSerializer {
    private pool: StringEntry[] = []
    /** Map-based dedup for O(1) string lookup (replaces O(n) linear scan). */
    private poolMap: Map<string, int> = new Map<string, int>()
    private poolSize: int = 0

    /** Preallocated typed arrays for IEEE 754 float reinterpretation — avoids per-frame GC. */
    private f32: Float32Array = new Float32Array(1)
    // @SuppressWarnings("receiver-in-field-initializer")
    private i32: Int32Array = new Int32Array(this.f32.buffer)

    /** Intern a string into the pool, return its byte offset within the pool. */
    private internString(text: string): int {
        if (text.length === 0) return NO_STRING
        // O(1) Map lookup
        const cached = this.poolMap.get(text)
        if (cached !== undefined) return cached
        const entry: StringEntry = { text: text, offset: this.poolSize }
        this.pool.push(entry)
        this.poolMap.set(text, entry.offset)
        // +1 for null terminator; UTF-8 may need more, but most strings are ASCII
        // Estimate conservatively: 3 bytes per char + null
        this.poolSize += text.length * 3 + 1
        return entry.offset
    }

    /** Build the complete serialized buffer for a set of semantic nodes. */
    serialize(nodes: SemanticNodeData[]): DirectBuffer {
        this.pool = []
        this.poolMap.clear()
        this.poolSize = 0

        const nodeCount = nodes.length

        // Pass 1: intern all strings and collect child/action sizes
        const childCounts: int[] = []
        const actionCounts: int[] = []
        let totalChildren: int = 0
        let totalActions: int = 0

        for (let i = 0; i < nodeCount; i++) {
            const n = nodes[i]
            this.internString(n.label)
            this.internString(n.role)
            this.internString(n.value)
            this.internString(n.hint)
            this.internString(n.errorMessage)
            // Also intern action labels
            const actions = n.actions
            for (let a = 0; a < actions.length; a++) {
                this.internString(actions[a].label)
            }

            childCounts.push(n.childrenIds.length)
            totalChildren += n.childrenIds.length
            actionCounts.push(actions.length)
            totalActions += actions.length
        }

        const nodesSize = nodeCount * NODE_ENTRY_SIZE
        const childrenSize = totalChildren * 8  // int64 each
        const actionsSize = totalActions * ACTION_ENTRY_SIZE

        const totalSize = HEADER_SIZE + this.poolSize + nodesSize + childrenSize + actionsSize

        // Allocate native memory via DirectBuffer
        const buf = new DirectBuffer(totalSize)

        // --- Write header ---
        buf.writeInt32(0, nodeCount)

        // --- Write string pool and recalculate exact pool size ---
        let poolWritePos: int = HEADER_SIZE
        for (let i = 0; i < this.pool.length; i++) {
            const entry = this.pool[i]
            const actualOffset = poolWritePos - HEADER_SIZE
            entry.offset = actualOffset
            // Fix up the poolMap with the actual offset — internString's
            // initial estimate (text.length * 3 + 1) differs from the real
            // UTF-8 byte count, so the cached value is stale.
            this.poolMap.set(entry.text, actualOffset)
            const written = writeCString(buf, poolWritePos, entry.text)
            poolWritePos += written
        }
        const actualPoolSize = poolWritePos - HEADER_SIZE
        buf.writeInt32(4, actualPoolSize)

        // --- Calculate array start positions ---
        const nodesBase = HEADER_SIZE + actualPoolSize
        const childrenBase = nodesBase + nodesSize
        const actionsBase = childrenBase + childrenSize

        let childWritePos = childrenBase
        let actionWritePos = actionsBase

        // --- Build parent map from childrenIds ---
        // Each node's childrenIds array defines the tree structure.
        // Reverse it to find each node's parent for proper a11y navigation.
        const parentMap: Map<long, long> = new Map<long, long>()
        for (let i = 0; i < nodeCount; i++) {
            const n = nodes[i]
            const childIds = n.childrenIds
            for (let c = 0; c < childIds.length; c++) {
                parentMap.set(childIds[c], n.nodeId)
            }
        }

        // --- Write node entries and variable-length arrays ---
        for (let i = 0; i < nodeCount; i++) {
            const n = nodes[i]
            const nodeOff = nodesBase + i * NODE_ENTRY_SIZE

            // Core identity
            writeLongLE(buf, nodeOff + OFF_NODE_ID, n.nodeId)
            // Compute parent from the childrenIds reverse map.
            // Nodes without a parent in the map are roots (parentId = -1).
            const parentId = parentMap.get(n.nodeId) ?? -1
            writeLongLE(buf, nodeOff + OFF_PARENT_ID, parentId)

            // String offsets (lazily intern again — internString handles dedup)
            const labelOff = n.label.length > 0 ? this.internString(n.label) : NO_STRING
            const roleOff  = n.role.length > 0 ? this.internString(n.role) : NO_STRING
            const valueOff = n.value.length > 0 ? this.internString(n.value) : NO_STRING
            const hintOff  = n.hint.length > 0 ? this.internString(n.hint) : NO_STRING
            const errorOff = n.errorMessage.length > 0 ? this.internString(n.errorMessage) : NO_STRING

            buf.writeInt32(nodeOff + OFF_LABEL_OFFSET, labelOff)
            buf.writeInt32(nodeOff + OFF_ROLE_OFFSET, roleOff)
            buf.writeInt32(nodeOff + OFF_VALUE_OFFSET, valueOff)
            buf.writeInt32(nodeOff + OFF_HINT_OFFSET, hintOff)
            buf.writeInt32(nodeOff + OFF_ERROR_OFFSET, errorOff)

            // Booleans
            buf.writeInt8(nodeOff + OFF_IS_ENABLED, n.isEnabled ? 1 : 0)
            buf.writeInt8(nodeOff + OFF_IS_REQUIRED, n.isRequired ? 1 : 0)
            buf.writeInt8(nodeOff + OFF_IS_INVALID, n.isInvalid ? 1 : 0)
            buf.writeInt8(nodeOff + OFF_IS_FOCUSED, 0)  // focused state managed by native

            // Heading level
            buf.writeInt32(nodeOff + OFF_HEADING_LEVEL, n.headingLevel)

            // Text direction
            buf.writeInt8(nodeOff + OFF_TEXT_DIRECTION, n.textDirection)

            // Checked state (byte 45, was padding)
            buf.writeInt8(nodeOff + OFF_IS_CHECKED, n.isChecked ? 1 : 0)

            // Padding bytes (2 bytes at offset 46-47)
            buf.writeInt8(nodeOff + 46, 0)
            buf.writeInt8(nodeOff + 47, 0)

            // Bounds
            writeFloat32LE(buf, nodeOff + OFF_BOUNDS_LEFT, n.bounds.x, this.f32, this.i32)
            writeFloat32LE(buf, nodeOff + OFF_BOUNDS_TOP, n.bounds.y, this.f32, this.i32)
            writeFloat32LE(buf, nodeOff + OFF_BOUNDS_RIGHT, n.bounds.x + n.bounds.width, this.f32, this.i32)
            writeFloat32LE(buf, nodeOff + OFF_BOUNDS_BOTTOM, n.bounds.y + n.bounds.height, this.f32, this.i32)

            // Children
            const childCount = childCounts[i]
            buf.writeInt32(nodeOff + OFF_CHILD_COUNT, childCount)
            if (childCount > 0) {
                buf.writeInt32(nodeOff + OFF_CHILDREN_OFFSET, childWritePos)
                const childIds = n.childrenIds
                for (let c = 0; c < childCount; c++) {
                    writeLongLE(buf, childWritePos, childIds[c])
                    childWritePos += 8
                }
            } else {
                buf.writeInt32(nodeOff + OFF_CHILDREN_OFFSET, NO_STRING)
            }

            // Actions
            const actionCount = actionCounts[i]
            buf.writeInt32(nodeOff + OFF_ACTION_COUNT, actionCount)
            if (actionCount > 0) {
                buf.writeInt32(nodeOff + OFF_ACTIONS_OFFSET, actionWritePos)
                const actions = n.actions
                for (let a = 0; a < actionCount; a++) {
                    const action = actions[a]
                    const actionLabelOff = action.label.length > 0 ? this.internString(action.label) : NO_STRING
                    const at: int = action.actionType.valueOf()
                    buf.writeInt32(actionWritePos, at)
                    buf.writeInt32(actionWritePos + 4, actionLabelOff)
                    if (DEBUG_A11Y) console.log("[a11y] serialize action: node=" + n.nodeId + " type=" + at + " label=" + action.label)
                    actionWritePos += ACTION_ENTRY_SIZE
                }
            } else {
                buf.writeInt32(nodeOff + OFF_ACTIONS_OFFSET, NO_STRING)
            }
        }

        return buf
    }
}

// ---- Accessibility bridge ----------------------------------------------------

/**
 * Cross-platform accessibility bridge.
 *
 * Connects ArkUI3's semantic tree to the platform accessibility framework
 * (OHOS Screen Reader, Android TalkBack, etc.). Each platform registers its
 * own provider via the {@link register} method:
 *
 * ```typescript
 * // Android — wraps JNI engine callbacks
 * bridge.register(
 *     () => a11yInitFn(),
 *     (eventType: int) => a11ySendEvent(eventType)
 * )
 *
 * // OHOS — wraps NativeModuleContext a11y calls
 * bridge.register(
 *     () => NativeModuleContext.a11yInit(instanceId),
 *     (eventType: int) => { NativeModuleContext.a11ySendTreeUpdatedEvent() }
 * )
 * ```
 *
 * The {@link register} method takes two platform-supplied callbacks:
 *   - `initFn`: initializes the native accessibility provider (returns true on success)
 *   - `sendEventFn`: sends an accessibility event to the platform (e.g., content changed)
 *
 * After registration, {@link pushTree} automatically notifies the platform
 * that content has changed on every successful serialization.
 */
export class AccessibilityBridge {
    /** The native tree host (cross-boundary via IDL interop). */
    readonly host: AccessibilityTreeHost

    /**
     * Map from nodeId → SemanticAction[] for action dispatch.
     * Populated on each pushTree() call.
     */
    private actionMap: Map<long, SemanticAction[]> = new Map<long, SemanticAction[]>()

    private serializer: TreeSerializer = new TreeSerializer()

    /** Whether a platform provider has been registered. */
    private registered: boolean = false

    /** Callback for sending accessibility events. Set by register(). */
    private onSendAccessibilityEvent?: (eventType: int) => void

    /**
     * Optional callback for routing a11y click actions through the app's
     * pointer event system. Called with (nodeId, centerX, centerY) when
     * no SemanticAction.handler exists for the Click action.
     */
    onDispatchClick?: (nodeId: long, x: int, y: int) => void

    /** Bounds map from nodeId → {cx, cy}, populated on pushTree. */
    private nodeCenterMap: Map<long, [int, int]> = new Map<long, [int, int]>()

    // ---- Reader-activity gate state ----------------------------------------

    /**
     * Semantics version serialized by the last pushTree(). The tree is
     * re-walked only when SemanticsDirtyTracker moves past it.
     */
    private pushedVersion: int = -1
    /** Native query counter value observed at the previous frame; -1 = never read. */
    private lastQueryCount: long = -1
    /** Whether a screen reader is currently consuming the tree. */
    private readerActive: boolean = false
    private lastQueryTimeMs: long = 0
    private lastProbeTimeMs: long = 0

    /** After this long without native queries the reader is considered off. */
    private static readonly READER_IDLE_TIMEOUT_MS: int = 10000
    /** Minimum spacing between probe events while no reader is detected. */
    private static readonly PROBE_INTERVAL_MS: int = 500

    constructor() {
        this.host = AccessibilityTreeHost.create()
    }

    /**
     * Per-frame gate deciding whether pushTree() should run this frame.
     *
     * The platform screen reader never reaches ArkTS — it queries the native
     * AccessibilityTreeHost cache directly. Reader activity is therefore
     * detected by the native query counter moving between frames:
     *   - queries observed → reader is on; while it stays on, a semantics
     *     change (version moved past the last push) re-pushes the tree;
     *   - first observed query (reader just connected) forces a full push so
     *     the reader does not see an empty or stale cache;
     *   - a semantics change with no detected reader sends a throttled
     *     content-changed event as a probe — a connected reader reacts with
     *     queries (activating the full path next frame), a absent one
     *     ignores it, so the expensive walk is skipped.
     *
     * The reader is considered off after READER_IDLE_TIMEOUT_MS without
     * queries; the probe re-activates it within one interval.
     */
    beginFrame(nowMs: long): boolean {
        const queries = this.host.getQueryCount()
        if (this.lastQueryCount < 0) this.lastQueryCount = queries
        const queryDelta = queries - this.lastQueryCount
        this.lastQueryCount = queries

        if (queryDelta > 0) {
            this.lastQueryTimeMs = nowMs
            if (!this.readerActive) {
                this.readerActive = true
                return true  // just connected — push regardless of dirty state
            }
        } else if (this.readerActive &&
            (nowMs - this.lastQueryTimeMs).toInt() > AccessibilityBridge.READER_IDLE_TIMEOUT_MS) {
            this.readerActive = false
        }

        const semanticsChanged = SemanticsDirtyTracker.current().version !== this.pushedVersion
        if (semanticsChanged) {
            if (this.readerActive) return true
            if ((nowMs - this.lastProbeTimeMs).toInt() >= AccessibilityBridge.PROBE_INTERVAL_MS) {
                this.lastProbeTimeMs = nowMs
                this.sendTreeUpdatedEvent()
            }
        }
        return false
    }

    /**
     * Register a platform accessibility provider.
     *
     * Must be called once — subsequent calls are no-ops. The two callbacks
     * are supplied by the platform integration layer:
     *
     * @param initFn      Initializes the native a11y provider. Returns true on success.
     * @param sendEventFn Sends an accessibility event to the platform framework
     *                    (TalkBack for Android, Screen Reader for OHOS).
     *                    The eventType parameter is platform-specific:
     *                    Android uses TYPE_* constants; OHOS ignores it.
     */
    register(
        initFn: () => boolean,
        sendEventFn?: (eventType: int) => void
    ): boolean {
        if (this.registered) return true

        const ok = initFn()
        if (ok) {
            this.registered = true
            this.onSendAccessibilityEvent = sendEventFn
        }
        return ok
    }

    /**
     * Push the full semantic tree to native.
     *
     * Serializes SemanticNodeData[] to flat binary buffer, calls
     * host.pushTreeUpdate() via IDL interop, then frees the buffer.
     *
     * Called when beginFrame() reports the tree must be re-sent: semantics
     * changed while a reader is consuming the tree, or a reader just
     * connected. After a successful push, notifies the platform that content
     * changed so the system accessibility service re-queries the tree.
     */
    pushTree(nodes: SemanticNodeData[]): void {
        this.pushedVersion = SemanticsDirtyTracker.current().version
        if (DEBUG_A11Y) console.log(`[a11y] pushTree: ${nodes.length} nodes`)

        // Build action map + center map for dispatch
        this.actionMap.clear()
        this.nodeCenterMap.clear()
        for (let i = 0; i < nodes.length; i++) {
            const node = nodes[i]
            if (DEBUG_A11Y) console.log(`[a11y] pushTree node ${node.nodeId}: role="${node.role}" label="${node.label}" actions=${node.actions.length} children=${node.childrenIds.length} bounds=[${node.bounds.x.toInt()},${node.bounds.y.toInt()},${node.bounds.width.toInt()}x${node.bounds.height.toInt()}]`)
            if (node.actions.length > 0) {
                this.actionMap.set(node.nodeId, node.actions)
            }
            // Cache center point for click routing
            const cx = (node.bounds.x + node.bounds.width / 2).toInt()
            const cy = (node.bounds.y + node.bounds.height / 2).toInt()
            this.nodeCenterMap.set(node.nodeId, [cx, cy])
        }

        // Serialize and push
        const buf = this.serializer.serialize(nodes)
        this.host.pushTreeUpdate(buf.address(), buf.length())
        buf.close()

        // Notify the platform that content has changed.
        this.sendTreeUpdatedEvent()
    }

    // ---- Action dispatch (called per frame) -----------------------------------

    /**
     * Check for pending accessibility actions from native and dispatch them.
     * Must be called on each frame (e.g., in layoutPhase or vsync).
     */
    dispatchActions(): void {
        const nodeId = this.host.dequeueActionNodeId()
        if (nodeId < 0) return  // no pending actions

        const actionType: int = this.host.dequeueActionType()
        if (DEBUG_A11Y) console.log(`[a11y] dispatchActions: nodeId=${nodeId} actionType=${actionType}`)
        const nodeActions = this.actionMap.get(nodeId)
        let handled: boolean = false

        // Handle SET_TEXT specially — the text payload is stored in native
        if (actionType === ActionType.SetText.valueOf()) {
            const text = this.host.getPendingActionText()
            if (nodeActions !== undefined) {
                for (let i = 0; i < nodeActions.length; i++) {
                    if (nodeActions[i].actionType.valueOf() === ActionType.SetText.valueOf()) {
                        const handler = nodeActions[i].handler
                        if (handler !== undefined) {
                            handler()
                            handled = true
                        }
                        break
                    }
                }
            }
            // Even without a handler, clear the action so the queue doesn't stall
            this.host.completePendingAction(true)
            return
        }

        if (nodeActions !== undefined) {
            for (let i = 0; i < nodeActions.length; i++) {
                if (nodeActions[i].actionType.valueOf() === actionType) {
                    const handler = nodeActions[i].handler
                    if (handler !== undefined) {
                        handler()
                        handled = true
                    }
                    break
                }
            }
        }

        // Handle Click via the pointer event callback if no handler found
        if (!handled && actionType === ActionType.Click.valueOf()) {
            const cb = this.onDispatchClick
            if (DEBUG_A11Y) console.log(`[a11y] dispatchActions Click: handled=${handled} onDispatchClick=${cb !== undefined ? "set" : "null"} nodeCenterMap has=${this.nodeCenterMap.get(nodeId) !== undefined ? "yes" : "no"}`)
            if (cb !== undefined) {
                const center = this.nodeCenterMap.get(nodeId)
                if (center !== undefined) {
                    if (DEBUG_A11Y) console.log(`[a11y] dispatchActions: firing onClick at (${center[0]}, ${center[1]})`)
                    cb(nodeId, center[0], center[1])
                    handled = true
                } else {
                    if (DEBUG_A11Y) console.log(`[a11y] dispatchActions: nodeCenterMap missing for nodeId=${nodeId}`)
                }
            } else {
                if (DEBUG_A11Y) console.log(`[a11y] dispatchActions: onDispatchClick not set!`)
            }
        }

        this.host.completePendingAction(handled)
    }

    // ---- Event dispatch ------------------------------------------------------

    /**
     * Send a content-changed accessibility event to notify the platform that
     * the semantic tree has been updated. Called automatically by pushTree().
     *
     * Uses the Android TYPE_WINDOW_CONTENT_CHANGED event type constant, which
     * is also the standard "content updated" signal across platforms. The
     * platform callback interprets it as appropriate (OHOS maps it to
     * PAGE_CONTENT_UPDATE internally).
     */
    sendTreeUpdatedEvent(): void {
        this.sendAccessibilityEvent(AndroidAccessibilityEventType.TYPE_WINDOW_CONTENT_CHANGED)
    }

    /**
     * Send an arbitrary accessibility event type to the platform.
     *
     * Use this for non-standard events like TYPE_ANNOUNCEMENT (to speak a
     * message without moving focus) or TYPE_VIEW_CLICKED (to confirm an
     * action was performed).
     */
    sendAccessibilityEvent(eventType: int): void {
        const fn = this.onSendAccessibilityEvent
        if (fn !== undefined) {
            fn(eventType)
        }
    }
}

// ---- Android accessibility event type constants -------------------------------

/**
 * Android accessibility event types (subset of android.view.accessibility.AccessibilityEvent).
 *
 * These mirror the Android SDK constants to avoid a runtime dependency.
 * Also used as the canonical event-type representation across all platforms —
 * the platform callback interprets the value in its own terms.
 */
export class AndroidAccessibilityEventType {
    /** Window content changed — triggers re-query by TalkBack / Screen Reader. */
    static readonly TYPE_WINDOW_CONTENT_CHANGED: int = 0x00000800  // 2048

    /** View was clicked. */
    static readonly TYPE_VIEW_CLICKED: int = 0x00000001

    /** View received accessibility focus. */
    static readonly TYPE_VIEW_FOCUSED: int = 0x00000008

    /** View text changed. */
    static readonly TYPE_VIEW_TEXT_CHANGED: int = 0x00000010

    /** Announcement — read by TalkBack without moving focus. */
    static readonly TYPE_ANNOUNCEMENT: int = 0x00004000  // 16384
}
