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

#include "arktsx-a11y.h"

#include <ace/xcomponent/native_interface_xcomponent.h>
#include <cstring>
#include <unordered_set>
#include "AccessibilityTreeHost.h"
#include "xlog.h"

// ─── Static state ───────────────────────────────────────────────────────────
//
// gProvider is a justified global per the non-const globals policy:
// 1. OHOS's OH_NativeXComponent_GetNativeAccessibilityProvider returns a
//    raw pointer that must be stored for the lifetime of the component.
//    The C API provides no per-instance user data slot on the provider handle.
// 2. Set once during surface initialization (a11y_register_provider), cleared
//    on failure; never modified after successful registration.
// 3. Only accessed from the UI thread (surface callbacks + ArkTS frame loop).
//    a11y_send_tree_updated_event() is the sole reader — it checks for null.

static ArkUI_AccessibilityProvider* gProvider = nullptr;

// ─── Action type mapping ────────────────────────────────────────────────────

/**
 * Map internal ActionType enum (semantics.ets, sequential 0..20) to OHOS
 * ArkUI_Accessibility_ActionType (hex bitmask values). The two enums have
 * different value layouts — explicit mapping is required in both directions.
 */
static ArkUI_Accessibility_ActionType MapToOHOSActionType(int32_t internalType) {
    switch (internalType) {
        case 0:  return ARKUI_ACCESSIBILITY_NATIVE_ACTION_TYPE_CLICK;
        case 1:  return ARKUI_ACCESSIBILITY_NATIVE_ACTION_TYPE_LONG_CLICK;
        case 2:  return ARKUI_ACCESSIBILITY_NATIVE_ACTION_TYPE_SCROLL_FORWARD;
        case 3:  return ARKUI_ACCESSIBILITY_NATIVE_ACTION_TYPE_SCROLL_BACKWARD;
        case 6:  return ARKUI_ACCESSIBILITY_NATIVE_ACTION_TYPE_SET_TEXT;
        case 7:  return ARKUI_ACCESSIBILITY_NATIVE_ACTION_TYPE_SET_CURSOR_POSITION;
        case 10: return ARKUI_ACCESSIBILITY_NATIVE_ACTION_TYPE_CUT;
        case 11: return ARKUI_ACCESSIBILITY_NATIVE_ACTION_TYPE_COPY;
        case 12: return ARKUI_ACCESSIBILITY_NATIVE_ACTION_TYPE_PASTE;
        default: return ARKUI_ACCESSIBILITY_NATIVE_ACTION_TYPE_INVALID;
    }
}

/**
 * Map OHOS ArkUI_Accessibility_ActionType back to internal ActionType enum.
 * Returns -1 for unmapped types (e.g. GAIN_ACCESSIBILITY_FOCUS which is
 * handled by the native callback itself, not dispatched to ArkTS).
 */
static int32_t MapFromOHOSActionType(ArkUI_Accessibility_ActionType action) {
    switch (action) {
        case ARKUI_ACCESSIBILITY_NATIVE_ACTION_TYPE_CLICK:                      return 0;
        case ARKUI_ACCESSIBILITY_NATIVE_ACTION_TYPE_LONG_CLICK:                 return 1;
        case ARKUI_ACCESSIBILITY_NATIVE_ACTION_TYPE_SCROLL_FORWARD:             return 2;
        case ARKUI_ACCESSIBILITY_NATIVE_ACTION_TYPE_SCROLL_BACKWARD:            return 3;
        case ARKUI_ACCESSIBILITY_NATIVE_ACTION_TYPE_SET_TEXT:                   return 6;
        case ARKUI_ACCESSIBILITY_NATIVE_ACTION_TYPE_SET_CURSOR_POSITION:        return 7;
        case ARKUI_ACCESSIBILITY_NATIVE_ACTION_TYPE_CUT:                        return 10;
        case ARKUI_ACCESSIBILITY_NATIVE_ACTION_TYPE_COPY:                       return 11;
        case ARKUI_ACCESSIBILITY_NATIVE_ACTION_TYPE_PASTE:                      return 12;
        default: return -1;  // unmapped (focus, HTML nav, etc.)
    }
}

// ─── Helper: populate element info from cached node ─────────────────────────

/**
 * Populate an OHOS accessibility element info from a cached node.
 * The caller must hold a shared_ptr to keep the node alive during this call.
 */
static int32_t PopulateElementInfo(const CachedNode& node,
                                   ArkUI_AccessibilityElementInfo* info) {
    if (!info) return ARKUI_ACCESSIBILITY_NATIVE_RESULT_BAD_PARAMETER;

    // Core identity
    OH_ArkUI_AccessibilityElementInfoSetElementId(
        info, static_cast<int32_t>(node.nodeId));
    OH_ArkUI_AccessibilityElementInfoSetParentId(
        info, static_cast<int32_t>(node.parentNodeId));

    // Component type (use role as the component type string)
    OH_ArkUI_AccessibilityElementInfoSetComponentType(
        info, node.role.c_str());

    // Label (content description)
    if (!node.label.empty()) {
        OH_ArkUI_AccessibilityElementInfoSetContents(info, node.label.c_str());
    }

    // Accessibility text (same as label for now)
    if (!node.label.empty()) {
        OH_ArkUI_AccessibilityElementInfoSetAccessibilityText(
            info, node.label.c_str());
    }

    // Value / description (for checkboxes, switches, etc.)
    if (!node.value.empty()) {
        OH_ArkUI_AccessibilityElementInfoSetAccessibilityDescription(
            info, node.value.c_str());
    }

    // Hint
    if (!node.hint.empty()) {
        OH_ArkUI_AccessibilityElementInfoSetHintText(info, node.hint.c_str());
    }

    // Bounds (convert float → int32_t, screen coords)
    ArkUI_AccessibleRect rect;
    rect.leftTopX = static_cast<int32_t>(node.boundsLeft);
    rect.leftTopY = static_cast<int32_t>(node.boundsTop);
    rect.rightBottomX = static_cast<int32_t>(node.boundsRight);
    rect.rightBottomY = static_cast<int32_t>(node.boundsBottom);
    OH_ArkUI_AccessibilityElementInfoSetScreenRect(info, &rect);

    // Boolean properties
    OH_ArkUI_AccessibilityElementInfoSetEnabled(info, node.isEnabled);
    OH_ArkUI_AccessibilityElementInfoSetFocused(info, node.isFocused);
    OH_ArkUI_AccessibilityElementInfoSetClickable(info, node.isClickable);
    OH_ArkUI_AccessibilityElementInfoSetCheckable(info, node.isCheckable);
    OH_ArkUI_AccessibilityElementInfoSetChecked(info, node.isChecked);
    OH_ArkUI_AccessibilityElementInfoSetScrollable(info, node.isScrollable);
    OH_ArkUI_AccessibilityElementInfoSetEditable(info, node.isEditable);

    // Child node IDs
    if (!node.childIds.empty()) {
        OH_ArkUI_AccessibilityElementInfoSetChildNodeIds(
            info,
            static_cast<int32_t>(node.childIds.size()),
            const_cast<int64_t*>(node.childIds.data()));
    }

    // Actions
    if (!node.actions.empty()) {
        // Allocate action array on stack (max 16 actions per node)
        constexpr int kMaxActions = 16;
        ArkUI_AccessibleAction actions[kMaxActions];
        int32_t count = 0;
        for (const auto& [type, label] : node.actions) {
            if (count >= kMaxActions) break;
            actions[count].actionType = MapToOHOSActionType(type);
            actions[count].description = label.c_str();
            count++;
        }
        OH_ArkUI_AccessibilityElementInfoSetOperationActions(info, count, actions);
    }

    return ARKUI_ACCESSIBILITY_NATIVE_RESULT_SUCCESSFUL;
}

// ─── Provider callbacks ─────────────────────────────────────────────────────

static int32_t FindNodesById(const char* instanceId, int64_t elementId,
                             ArkUI_AccessibilitySearchMode mode,
                             int32_t requestId,
                             ArkUI_AccessibilityElementInfoList* elementList) {
    (void)requestId;

    auto* host = a11y_get_host(instanceId);
    if (!host || !elementList) return ARKUI_ACCESSIBILITY_NATIVE_RESULT_BAD_PARAMETER;

    auto node = host->findNode(elementId);
    if (!node) return ARKUI_ACCESSIBILITY_NATIVE_RESULT_FAILED;

    // Add the requested element
    ArkUI_AccessibilityElementInfo* info =
        OH_ArkUI_AddAndGetAccessibilityElementInfo(elementList);
    if (!info) return ARKUI_ACCESSIBILITY_NATIVE_RESULT_OUT_OF_MEMORY;

    int32_t ret = PopulateElementInfo(*node, info);
    if (ret != ARKUI_ACCESSIBILITY_NATIVE_RESULT_SUCCESSFUL) return ret;

    // If prefetch children is requested, add immediate children
    if (mode & ARKUI_ACCESSIBILITY_NATIVE_SEARCH_MODE_PREFETCH_CHILDREN) {
        for (int64_t childId : node->childIds) {
            auto child = host->findNode(childId);
            if (!child) continue;
            ArkUI_AccessibilityElementInfo* childInfo =
                OH_ArkUI_AddAndGetAccessibilityElementInfo(elementList);
            if (childInfo) PopulateElementInfo(*child, childInfo);
        }
    }

    // If prefetch recursive children is requested, add ALL descendants
    if (mode & ARKUI_ACCESSIBILITY_NATIVE_SEARCH_MODE_PREFETCH_RECURSIVE_CHILDREN) {
        // BFS traversal — each findNode returns a shared_ptr keeping the node alive.
        // A visited set guards against cycles in malformed trees (a child pointing
        // back to an ancestor would otherwise loop forever).
        std::unordered_set<int64_t> visited;
        visited.insert(node->nodeId);
        std::vector<int64_t> queue(node->childIds.begin(), node->childIds.end());
        size_t head = 0;
        while (head < queue.size()) {
            int64_t childId = queue[head++];
            if (!visited.insert(childId).second) continue;  // already visited
            auto child = host->findNode(childId);
            if (!child) continue;
            ArkUI_AccessibilityElementInfo* childInfo =
                OH_ArkUI_AddAndGetAccessibilityElementInfo(elementList);
            if (childInfo) PopulateElementInfo(*child, childInfo);
            for (int64_t grandchild : child->childIds) {
                if (visited.count(grandchild) == 0) {
                    queue.push_back(grandchild);
                }
            }
        }
    }

    return ARKUI_ACCESSIBILITY_NATIVE_RESULT_SUCCESSFUL;
}

static int32_t FindNodesByText(const char* instanceId, int64_t elementId,
                               const char* text, int32_t requestId,
                               ArkUI_AccessibilityElementInfoList* elementList) {
    (void)requestId;

    auto* host = a11y_get_host(instanceId);
    if (!host || !text || !elementList)
        return ARKUI_ACCESSIBILITY_NATIVE_RESULT_BAD_PARAMETER;

    // Search all nodes whose label, value, or hint contains the text.
    // Collect node IDs under lock, then iterate without holding it.
    auto nodeIds = host->getAllNodeIds();
    for (int64_t id : nodeIds) {
        auto node = host->findNode(id);
        if (!node) continue;
        if (node->label.find(text) != std::string::npos ||
            node->value.find(text) != std::string::npos ||
            node->hint.find(text) != std::string::npos) {
            ArkUI_AccessibilityElementInfo* info =
                OH_ArkUI_AddAndGetAccessibilityElementInfo(elementList);
            if (info) PopulateElementInfo(*node, info);
        }
    }

    return ARKUI_ACCESSIBILITY_NATIVE_RESULT_SUCCESSFUL;
}

static int32_t FindFocused(const char* instanceId, int64_t elementId,
                            ArkUI_AccessibilityFocusType focusType,
                            int32_t requestId,
                            ArkUI_AccessibilityElementInfo* elementInfo) {
    (void)elementId;
    (void)requestId;

    auto* host = a11y_get_host(instanceId);
    if (!host || !elementInfo) return ARKUI_ACCESSIBILITY_NATIVE_RESULT_BAD_PARAMETER;

    int64_t focusedId = host->getFocusedNode();
    if (focusedId < 0) return ARKUI_ACCESSIBILITY_NATIVE_RESULT_FAILED;

    auto node = host->findNode(focusedId);
    if (!node) return ARKUI_ACCESSIBILITY_NATIVE_RESULT_FAILED;

    return PopulateElementInfo(*node, elementInfo);
}

static int32_t FindNextFocus(const char* instanceId, int64_t elementId,
                              ArkUI_AccessibilityFocusMoveDirection direction,
                              int32_t requestId,
                              ArkUI_AccessibilityElementInfo* elementInfo) {
    (void)requestId;

    auto* host = a11y_get_host(instanceId);
    if (!host || !elementInfo) return ARKUI_ACCESSIBILITY_NATIVE_RESULT_BAD_PARAMETER;

    // Simple forward/backward traversal through all nodes
    // TODO: proper spatial/directional navigation
    auto node = host->findNode(elementId);
    if (!node) {
        // If elementId not found, try moving from root (id=0)
        node = host->findNode(0);
        if (node && !node->childIds.empty()) {
            node = host->findNode(node->childIds[0]);
        }
        if (node) return PopulateElementInfo(*node, elementInfo);
        return ARKUI_ACCESSIBILITY_NATIVE_RESULT_FAILED;
    }

    // Forward: return first child, or first sibling, or parent's next sibling
    if (direction == ARKUI_ACCESSIBILITY_NATIVE_DIRECTION_FORWARD) {
        if (!node->childIds.empty()) {
            // First child
            auto child = host->findNode(node->childIds[0]);
            if (child) return PopulateElementInfo(*child, elementInfo);
        }
        // Try siblings via parent
        if (node->parentNodeId >= 0) {
            auto parent = host->findNode(node->parentNodeId);
            if (parent) {
                for (size_t i = 0; i + 1 < parent->childIds.size(); i++) {
                    if (parent->childIds[i] == elementId) {
                        auto next = host->findNode(parent->childIds[i + 1]);
                        if (next) return PopulateElementInfo(*next, elementInfo);
                        break;
                    }
                }
            }
        }
    }

    // Backward: return previous sibling
    if (direction == ARKUI_ACCESSIBILITY_NATIVE_DIRECTION_BACKWARD) {
        if (node->parentNodeId >= 0) {
            auto parent = host->findNode(node->parentNodeId);
            if (parent) {
                for (size_t i = 1; i < parent->childIds.size(); i++) {
                    if (parent->childIds[i] == elementId) {
                        auto prev = host->findNode(parent->childIds[i - 1]);
                        if (prev) return PopulateElementInfo(*prev, elementInfo);
                        break;
                    }
                }
            }
        }
    }

    return ARKUI_ACCESSIBILITY_NATIVE_RESULT_FAILED;
}

static int32_t ExecuteAction(const char* instanceId, int64_t elementId,
                              ArkUI_Accessibility_ActionType action,
                              ArkUI_AccessibilityActionArguments* actionArguments,
                              int32_t requestId) {
    (void)actionArguments;
    (void)requestId;

    auto* host = a11y_get_host(instanceId);
    if (!host) return ARKUI_ACCESSIBILITY_NATIVE_RESULT_BAD_PARAMETER;

    // Map OHOS action types to internal action types and queue for ArkTS
    int32_t internalType = MapFromOHOSActionType(action);
    if (internalType < 0) {
        // Unmapped action (e.g. GAIN_ACCESSIBILITY_FOCUS) — handled natively
        return ARKUI_ACCESSIBILITY_NATIVE_RESULT_SUCCESSFUL;
    }

    // Enqueue the action. ArkTS drains the queue on each frame.
    bool queued = host->enqueueAction(elementId, internalType);
    if (!queued) {
        XLOGI("a11y action queue full, dropping action node=%{public}lld type=%{public}d",
              static_cast<long long>(elementId), internalType);
    }

    return queued ? ARKUI_ACCESSIBILITY_NATIVE_RESULT_SUCCESSFUL
                  : ARKUI_ACCESSIBILITY_NATIVE_RESULT_FAILED;
}

static int32_t ClearFocused(const char* instanceId) {
    auto* host = a11y_get_host(instanceId);
    if (!host) return ARKUI_ACCESSIBILITY_NATIVE_RESULT_BAD_PARAMETER;

    host->setFocusedNode(-1);
    return ARKUI_ACCESSIBILITY_NATIVE_RESULT_SUCCESSFUL;
}

static int32_t GetCursorPosition(const char* instanceId, int64_t elementId,
                                  int32_t requestId, int32_t* index) {
    (void)instanceId;  // host not needed — cursor not supported for custom text
    (void)elementId;
    (void)requestId;

    // Cursor position not supported for custom-rendered text
    if (index) *index = -1;
    return ARKUI_ACCESSIBILITY_NATIVE_RESULT_SUCCESSFUL;
}

// ─── Send events ─────────────────────────────────────────────────────────────

void a11y_send_tree_updated_event() {
    if (!gProvider) return;

    ArkUI_AccessibilityEventInfo* event = OH_ArkUI_CreateAccessibilityEventInfo();
    if (!event) return;

    OH_ArkUI_AccessibilityEventSetEventType(
        event, ARKUI_ACCESSIBILITY_NATIVE_EVENT_TYPE_PAGE_CONTENT_UPDATE);

    OH_ArkUI_SendAccessibilityAsyncEvent(gProvider, event, nullptr);
    OH_ArkUI_DestoryAccessibilityEventInfo(event);
}

// ─── Registration ────────────────────────────────────────────────────────────

int32_t a11y_register_provider(OH_NativeXComponent* component,
                                const char* instanceId) {
    if (!component || !instanceId) {
        XLOGE("a11y_register_provider: null parameter");
        return ARKUI_ACCESSIBILITY_NATIVE_RESULT_BAD_PARAMETER;
    }

    // Verify the host is registered for this instanceId
    auto* host = a11y_get_host(instanceId);
    if (!host) {
        XLOGI("a11y_register_provider: no AccessibilityTreeHost registered for "
              "instanceId=%{public}s. Provider will be registered but callbacks "
              "will return empty results until AccessibilityTreeHost.create() "
              "is called on the ArkTS side.", instanceId);
    }

    // Get the accessibility provider from the XComponent
    int32_t ret = OH_NativeXComponent_GetNativeAccessibilityProvider(
        component, &gProvider);
    if (ret != OH_NATIVEXCOMPONENT_RESULT_SUCCESS || !gProvider) {
        XLOGE("a11y_register_provider: failed to get provider, ret=%{public}d", ret);
        return ret;
    }

    // Set up callbacks
    ArkUI_AccessibilityProviderCallbacksWithInstance callbacks = {};
    callbacks.findAccessibilityNodeInfosById = FindNodesById;
    callbacks.findAccessibilityNodeInfosByText = FindNodesByText;
    callbacks.findFocusedAccessibilityNode = FindFocused;
    callbacks.findNextFocusAccessibilityNode = FindNextFocus;
    callbacks.executeAccessibilityAction = ExecuteAction;
    callbacks.clearFocusedFocusAccessibilityNode = ClearFocused;
    callbacks.getAccessibilityNodeCursorPosition = GetCursorPosition;

    ret = OH_ArkUI_AccessibilityProviderRegisterCallbackWithInstance(
        instanceId, gProvider, &callbacks);
    if (ret != ARKUI_ACCESSIBILITY_NATIVE_RESULT_SUCCESSFUL) {
        XLOGE("a11y_register_provider: callback registration failed, ret=%{public}d", ret);
        gProvider = nullptr;
        return ret;
    }

    XLOGI("a11y_register_provider: registered successfully, instanceId=%{public}s", instanceId);
    return ARKUI_ACCESSIBILITY_NATIVE_RESULT_SUCCESSFUL;
}
