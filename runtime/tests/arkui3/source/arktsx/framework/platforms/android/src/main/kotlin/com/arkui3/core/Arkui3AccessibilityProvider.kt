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
package com.arkui3.core

import android.content.Context
import android.graphics.Rect
import android.os.Bundle
import android.util.Log
import android.view.View
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityManager
import android.view.accessibility.AccessibilityNodeInfo
import android.view.accessibility.AccessibilityNodeProvider

/**
 * Bridges the native [AccessibilityTreeHost] cache to the Android accessibility
 * framework (TalkBack) through a virtual view hierarchy.
 *
 * The host native cache (C++ `std::unordered_map<int64_t, CachedNode>`) is
 * populated by ArkTS via `pushTreeUpdate()`. This provider serves that data
 * to TalkBack via JNI queries — no copy of the tree lives in Java.
 *
 * Virtual view IDs map 1:1 to the native node IDs. The host view ID is
 * [View.NO_ID] (-1); all virtual IDs are non-negative.
 *
 * --- Event Dispatch ---
 * When a virtual view receives focus, we dispatch an [AccessibilityEvent]
 * with [AccessibilityEvent.setSource] pointing to the virtual view. This is
 * the mechanism TalkBack uses to discover which virtual view has focus.
 * Without this, TalkBack cannot navigate the virtual hierarchy.
 */
class Arkui3AccessibilityProvider(private val hostView: View) : AccessibilityNodeProvider() {

    companion object {
        private const val TAG = "KOALA"

        init {
            System.loadLibrary("Arkui3Activity")
        }
    }

    // ─── JNI bridge ─────────────────────────────────────────────────────────

    private external fun nA11yGetNodeCount(): Int
    private external fun nA11yGetRootId(): Long
    private external fun nA11yGetNodeLabel(nodeId: Long): String
    private external fun nA11yGetNodeRole(nodeId: Long): String
    private external fun nA11yGetNodeValue(nodeId: Long): String
    private external fun nA11yGetNodeHint(nodeId: Long): String
    private external fun nA11yGetNodeParentId(nodeId: Long): Long
    private external fun nA11yGetNodeChildCount(nodeId: Long): Int
    private external fun nA11yGetNodeChildId(nodeId: Long, index: Int): Long
    private external fun nA11yIsNodeClickable(nodeId: Long): Boolean
    private external fun nA11yIsNodeCheckable(nodeId: Long): Boolean
    private external fun nA11yIsNodeChecked(nodeId: Long): Boolean
    private external fun nA11yIsNodeEnabled(nodeId: Long): Boolean
    private external fun nA11yIsNodeEditable(nodeId: Long): Boolean
    private external fun nA11yIsNodeScrollable(nodeId: Long): Boolean
    private external fun nA11yIsNodeFocused(nodeId: Long): Boolean
    private external fun nA11yGetNodeHeadingLevel(nodeId: Long): Int
    private external fun nA11yGetNodeBounds(nodeId: Long): Rect?
    private external fun nA11yEnqueueAction(nodeId: Long, actionType: Int): Boolean
    private external fun nA11yEnqueueSetTextAction(nodeId: Long, text: String): Boolean
    private external fun nA11yGetAllNodeIds(): LongArray?
    private external fun nA11yFindNodesByText(query: String): LongArray?
    private external fun nA11yGetFocusedNode(): Long
    private external fun nA11ySetFocusedNode(nodeId: Long)
    private external fun nA11yClearFocusedNode()

    // ─── Helper methods ─────────────────────────────────────────────────────

    private fun findRootId(): Int {
        val rootId = nA11yGetRootId()
        return if (rootId >= 0) rootId.toInt() else HOST_VIEW_ID
    }

    private fun buildContentDescription(nodeId: Long): CharSequence {
        val parts = mutableListOf<String>()
        val label = nA11yGetNodeLabel(nodeId)
        val value = nA11yGetNodeValue(nodeId)
        val hint = nA11yGetNodeHint(nodeId)

        if (label.isNotEmpty()) parts.add(label)
        if (value.isNotEmpty() && value != label) parts.add(value)
        if (hint.isNotEmpty()) parts.add(hint)

        return parts.joinToString(", ")
    }

    /**
     * Dispatch an accessibility event targeting a specific virtual view.
     *
     * This is the KEY METHOD that makes TalkBack navigation work. By setting
     * the source to (hostView, virtualViewId), TalkBack knows which virtual
     * view emitted the event and calls [findFocus] to discover it.
     *
     * IMPORTANT: Must be called synchronously on the UI thread (performAction
     * already runs on the UI thread). Using post() delays the event and
     * TalkBack may miss it.
     */
    private fun sendEventForVirtualView(virtualViewId: Int, eventType: Int) {
        try {
            val event = AccessibilityEvent.obtain(eventType)
            @Suppress("DEPRECATION")
            event.setSource(hostView, virtualViewId)
            event.packageName = hostView.context.packageName
            event.isEnabled = true

            // Dispatch through AccessibilityManager (reliable on API 14+, the standard path).
            val am = hostView.context.getSystemService(Context.ACCESSIBILITY_SERVICE) as? AccessibilityManager
            if (am != null && am.isEnabled) {
                am.sendAccessibilityEvent(event)
                Log.i(TAG, "sendEventForVirtualView(AM): vv=$virtualViewId type=$eventType")
            } else {
                // Fallback: parent chain (older APIs or when AM is unavailable).
                hostView.parent?.requestSendAccessibilityEvent(hostView, event)
                Log.i(TAG, "sendEventForVirtualView(parent-fallback): vv=$virtualViewId type=$eventType")
            }
        } catch (e: Exception) {
            Log.e(TAG, "sendEventForVirtualView failed: $e")
        }
    }

    // ─── AccessibilityNodeProvider overrides ────────────────────────────────

    override fun createAccessibilityNodeInfo(virtualViewId: Int): AccessibilityNodeInfo? {
        val nodeId = virtualViewId.toLong()
        val role = nA11yGetNodeRole(nodeId)

        return if (virtualViewId == HOST_VIEW_ID) {
            val info = AccessibilityNodeInfo.obtain()
            info.setSource(hostView, HOST_VIEW_ID)
            info.className = "com.arkui3.viewhost"
            info.packageName = hostView.context.packageName
            info.contentDescription = "ArkUI3 App"
            info.isVisibleToUser = true
            info.isEnabled = true
            // NOTE: do NOT set isFocusable or add ACTION_ACCESSIBILITY_FOCUS.
            // The host view manages its own focus through the Android View system.
            // Virtual CHILDREN are focusable — the host is just a container.

            val loc = IntArray(2)
            hostView.getLocationOnScreen(loc)
            info.setBoundsInScreen(Rect(loc[0], loc[1],
                loc[0] + hostView.width, loc[1] + hostView.height))

            val rootId = findRootId()
            Log.i(TAG, "createAccessibilityNodeInfo: HOST rootId=$rootId nodeCount=${nA11yGetNodeCount()} focused=${info.isFocused}")
            if (rootId != HOST_VIEW_ID) {
                info.addChild(hostView, rootId)
                Log.i(TAG, "createAccessibilityNodeInfo: HOST added child rootId=$rootId")
            } else {
                Log.w(TAG, "createAccessibilityNodeInfo: HOST no root found!")
            }
            info
        } else if (role.isEmpty() && nA11yGetNodeChildCount(nodeId) == 0) {
            Log.w(TAG, "createAccessibilityNodeInfo: node $nodeId is decorative (no role, no children), skipping")
            null
        } else {
            val info = AccessibilityNodeInfo.obtain(hostView, virtualViewId)
            val hasRole = role.isNotEmpty()

            info.contentDescription = buildContentDescription(nodeId)
            val label = nA11yGetNodeLabel(nodeId)
            if (label.isNotEmpty()) {
                info.text = label
            }
            val value = nA11yGetNodeValue(nodeId)
            if (value.isNotEmpty()) {
                if (info.text.isNullOrEmpty()) {
                    info.text = value
                } else {
                    info.contentDescription = "${info.contentDescription}. $value"
                }
            }

            val bounds = nA11yGetNodeBounds(nodeId)
            if (bounds != null && !bounds.isEmpty) {
                info.setBoundsInParent(bounds)
                info.setBoundsInScreen(bounds)
            }

            info.isEnabled = nA11yIsNodeEnabled(nodeId)

            // Only nodes with a real semantic role (text, button, checkbox, etc.)
            // are focusable. Container nodes (empty role) serve as structural
            // hierarchy links but are skipped by TalkBack navigation.
            if (hasRole) {
                info.isFocusable = true
                info.addAction(AccessibilityNodeInfo.AccessibilityAction.ACTION_ACCESSIBILITY_FOCUS)
            }

            if (nA11yIsNodeClickable(nodeId)) {
                info.isClickable = true
                info.addAction(AccessibilityNodeInfo.AccessibilityAction.ACTION_CLICK)
            }
            if (nA11yIsNodeScrollable(nodeId)) {
                info.addAction(AccessibilityNodeInfo.AccessibilityAction.ACTION_SCROLL_FORWARD)
                info.addAction(AccessibilityNodeInfo.AccessibilityAction.ACTION_SCROLL_BACKWARD)
            }
            if (nA11yIsNodeFocused(nodeId) || nA11yGetFocusedNode() == nodeId) {
                info.isFocused = true
            }
            if (nA11yIsNodeCheckable(nodeId)) {
                info.isCheckable = true
                info.isChecked = nA11yIsNodeChecked(nodeId)
            }
            if (nA11yIsNodeEditable(nodeId)) {
                info.isEditable = true
                info.addAction(AccessibilityNodeInfo.AccessibilityAction.ACTION_SET_TEXT)
            }
            val headingLevel = nA11yGetNodeHeadingLevel(nodeId)
            if (headingLevel > 0) {
                info.isHeading = true
            }

            val childCount = nA11yGetNodeChildCount(nodeId)
            for (i in 0 until childCount) {
                val childId = nA11yGetNodeChildId(nodeId, i)
                if (childId >= 0) {
                    info.addChild(hostView, childId.toInt())
                }
            }
            val parentId = nA11yGetNodeParentId(nodeId)
            if (parentId >= 0) {
                info.setParent(hostView, parentId.toInt())
            } else {
                info.setParent(hostView)
            }

            info.isVisibleToUser = true
            info.packageName = hostView.context.packageName
            info.className = if (hasRole) "com.arkui3.$role" else "android.view.ViewGroup"

            Log.i(TAG, "createAccessibilityNodeInfo: nodeId=$virtualViewId role=$role focusable=$hasRole focused=${info.isFocused} desc=${info.contentDescription} children=$childCount")
            info
        }
    }

    override fun findAccessibilityNodeInfosByText(
        text: String,
        virtualViewId: Int
    ): List<AccessibilityNodeInfo>? {
        val ids = nA11yFindNodesByText(text) ?: return null
        if (ids.isEmpty()) return null

        val results = mutableListOf<AccessibilityNodeInfo>()
        for (id in ids) {
            val info = createAccessibilityNodeInfo(id.toInt())
            if (info != null) results.add(info)
        }
        return if (results.isEmpty()) null else results
    }

    override fun findFocus(focus: Int): AccessibilityNodeInfo? {
        val explicitFocus = nA11yGetFocusedNode()
        if (explicitFocus >= 0) {
            Log.i(TAG, "findFocus: explicit focused node=$explicitFocus")
            return createAccessibilityNodeInfo(explicitFocus.toInt())
        }

        // Fallback: scan actual nodes for native-focused or editable
        val ids = nA11yGetAllNodeIds() ?: return null
        for (id in ids) {
            if (nA11yIsNodeFocused(id)) {
                return createAccessibilityNodeInfo(id.toInt())
            }
            if (nA11yIsNodeEditable(id) && focus == AccessibilityNodeInfo.FOCUS_INPUT) {
                return createAccessibilityNodeInfo(id.toInt())
            }
        }
        return null
    }

    /**
     * Find the first descendant of [nodeId] that has a real semantic role
     * (and is therefore focusable). Does a depth-first search of the virtual tree.
     * Returns -1 if no focusable descendant exists.
     */
    private fun findFirstFocusableDescendant(nodeId: Long): Long {
        val childCount = nA11yGetNodeChildCount(nodeId)
        for (i in 0 until childCount) {
            val childId = nA11yGetNodeChildId(nodeId, i)
            if (childId < 0) continue
            val role = nA11yGetNodeRole(childId)
            if (role.isNotEmpty()) return childId
            // Recurse into container nodes
            val descendant = findFirstFocusableDescendant(childId)
            if (descendant >= 0) return descendant
        }
        return -1
    }

    override fun performAction(
        virtualViewId: Int,
        action: Int,
        arguments: Bundle?
    ): Boolean {
        val nodeId = virtualViewId.toLong()
        Log.i(TAG, "performAction: nodeId=$virtualViewId action=$action")

        return when (action) {
            AccessibilityNodeInfo.ACTION_CLICK -> {
                nA11yEnqueueAction(nodeId, 0)
            }
            AccessibilityNodeInfo.ACTION_ACCESSIBILITY_FOCUS -> {
                if (virtualViewId == HOST_VIEW_ID) {
                    // HOST node is not focusable through the provider.
                    // The SurfaceView handles its own focus via the Android View system.
                    Log.i(TAG, "performAction: HOST focus — ignoring (handled by View)")
                    return false
                }
                // If this is a container node (no semantic role), redirect focus
                // to the first focusable descendant. This lets TalkBack navigate
                // into the virtual tree without getting stuck on layout containers.
                if (nA11yGetNodeRole(nodeId).isEmpty()) {
                    val firstFocusable = findFirstFocusableDescendant(nodeId)
                    if (firstFocusable >= 0) {
                        Log.i(TAG, "performAction: redirecting focus from container $virtualViewId to $firstFocusable")
                        return performAction(firstFocusable.toInt(), action, arguments)
                    }
                    Log.w(TAG, "performAction: container $virtualViewId has no focusable descendants")
                    return false
                }
                // Virtual view focus: track in native cache AND notify TalkBack
                // using TYPE_WINDOW_CONTENT_CHANGED to trigger full tree re-explore.
                // TalkBack then discovers the focused node via isFocused in node info.
                nA11ySetFocusedNode(nodeId)
                Log.i(TAG, "performAction: focused virtual view $virtualViewId")
                // Send both a content-changed event (triggers re-explore) and
                // a focus event via parent chain for wider compatibility.
                sendEventForVirtualView(virtualViewId,
                    AccessibilityEvent.TYPE_VIEW_ACCESSIBILITY_FOCUSED)
                // Also send TYPE_WINDOW_CONTENT_CHANGED to trigger full tree scan
                hostView.post {
                    val contentEvent = AccessibilityEvent.obtain(
                        AccessibilityEvent.TYPE_WINDOW_CONTENT_CHANGED)
                    contentEvent.contentChangeTypes = AccessibilityEvent.CONTENT_CHANGE_TYPE_SUBTREE
                    hostView.parent?.requestSendAccessibilityEvent(hostView, contentEvent)
                    Log.i(TAG, "sendEventForVirtualView: TYPE_WINDOW_CONTENT_CHANGED dispatched")
                }
                true
            }
            AccessibilityNodeInfo.ACTION_CLEAR_ACCESSIBILITY_FOCUS -> {
                if (virtualViewId == HOST_VIEW_ID) {
                    Log.i(TAG, "performAction: HOST clear-focus — ignoring (handled by View)")
                    return false
                }
                nA11yClearFocusedNode()
                sendEventForVirtualView(virtualViewId,
                    AccessibilityEvent.TYPE_VIEW_ACCESSIBILITY_FOCUS_CLEARED)
                true
            }
            AccessibilityNodeInfo.ACTION_SCROLL_FORWARD -> {
                nA11yEnqueueAction(nodeId, 2)
            }
            AccessibilityNodeInfo.ACTION_SCROLL_BACKWARD -> {
                nA11yEnqueueAction(nodeId, 3)
            }
            AccessibilityNodeInfo.ACTION_SET_TEXT -> {
                val text = arguments?.getCharSequence(
                    AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE
                )?.toString() ?: return false
                nA11yEnqueueSetTextAction(nodeId, text)
            }
            else -> {
                Log.w(TAG, "performAction: unhandled action=$action on node $nodeId")
                false
            }
        }
    }
}

/**
 * A concrete [View.AccessibilityDelegate] that returns our
 * [Arkui3AccessibilityProvider]. Used from JNI as a fallback
 * setup hook (the primary setup is in [Arkui3Activity.onCreate]).
 */
class A11yDelegate(private val hostView: View) : View.AccessibilityDelegate() {
    override fun getAccessibilityNodeProvider(host: View): AccessibilityNodeProvider {
        return Arkui3AccessibilityProvider(host)
    }
}
