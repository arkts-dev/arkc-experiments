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

#include "AccessibilityTreeHost.h"
#include "graphics-interop-utils.h"
#include "common-interop.h"
#include "PandaVMLoader.h"

#include <cstring>

const std::string AccessibilityTreeHost::kEmptyString;

AccessibilityTreeHost::AccessibilityTreeHost() = default;

AccessibilityTreeHost::~AccessibilityTreeHost() {
    a11y_unregister_host("arkui3-main");
    graphics_unregister_ptr(this);
}

// ─── Multi-instance host registry (no global singleton) ─────────────────────
//
// Maps instanceId → AccessibilityTreeHost*. Replaces the old gGlobalHost
// singleton, enabling multi-window support where each window has its own
// AccessibilityBridge → AccessibilityTreeHost pair.

#include <map>
#include <string>

static std::mutex gHostRegistryMutex;
static std::map<std::string, AccessibilityTreeHost*> gHostRegistry;

extern "C" AccessibilityTreeHost* a11y_get_host(const char* instanceId) {
    if (!instanceId) return nullptr;
    std::lock_guard<std::mutex> lock(gHostRegistryMutex);
    auto it = gHostRegistry.find(instanceId);
    return (it != gHostRegistry.end()) ? it->second : nullptr;
}

extern "C" void a11y_register_host(const char* instanceId, AccessibilityTreeHost* host) {
    if (!instanceId || !host) return;
    std::lock_guard<std::mutex> lock(gHostRegistryMutex);
    gHostRegistry[instanceId] = host;
}

extern "C" void a11y_unregister_host(const char* instanceId) {
    if (!instanceId) return;
    std::lock_guard<std::mutex> lock(gHostRegistryMutex);
    gHostRegistry.erase(instanceId);
}

// ─── Serialization format helpers ────────────────────────────────────────
//
// Buffer layout:
//   Header (8 bytes):
//     nodeCount:  i32 (4)
//     stringPoolSize: i32 (4)
//   String Pool: null-terminated UTF-8 strings concatenated
//   Node Array:  nodeCount entries (each 72 bytes fixed)
//   Child ID Array: i64[] per node (variable, pointed to by childrenOffset)
//   Action Array: (actionType:i32, labelOffset:i32)[] per node (variable)

static inline int32_t readI32(const uint8_t* p, size_t offset) {
    int32_t val;
    std::memcpy(&val, p + offset, 4);
    return val;
}

static inline int64_t readI64(const uint8_t* p, size_t offset) {
    int64_t val;
    std::memcpy(&val, p + offset, 8);
    return val;
}

static inline float readF32(const uint8_t* p, size_t offset) {
    float val;
    std::memcpy(&val, p + offset, 4);
    return val;
}

static inline const char* stringFromPool(const uint8_t* pool, int32_t offset, int32_t poolSize) {
    if (offset < 0 || offset >= poolSize) return "";
    return reinterpret_cast<const char*>(pool + offset);
}

static constexpr size_t NODE_ENTRY_SIZE = 80;

/*
 * Node entry layout (80 bytes):
 *   0:  nodeId:            i64 (8)
 *   8:  parentNodeId:      i64 (8)
 *   16: labelOffset:       i32 (4)
 *   20: roleOffset:        i32 (4)
 *   24: valueOffset:       i32 (4)
 *   28: hintOffset:        i32 (4)
 *   32: errorMsgOffset:    i32 (4)
 *   36: isEnabled:         i8  (1)
 *   37: isRequired:        i8  (1)
 *   38: isInvalid:         i8  (1)
 *   39: isFocused:         i8  (1)
 *   40: headingLevel:      i32 (4)
 *   44: textDirection:     i8  (1)
 *   45: isChecked:         i8  (1)
 *   46-47: padding         (2)
 *   48: boundsLeft:        f32 (4)
 *   52: boundsTop:         f32 (4)
 *   56: boundsRight:       f32 (4)
 *   60: boundsBottom:      f32 (4)
 *   64: childCount:        i32 (4)
 *   68: childrenOffset:    i32 (4)
 *   72: actionCount:       i32 (4)
 *   76: actionsOffset:     i32 (4)
 */

void AccessibilityTreeHost::pushTreeUpdate(const uint8_t* buffer, int32_t byteCount) {
    if (!buffer || byteCount < 8) return;

    int32_t nodeCount = readI32(buffer, 0);
    int32_t stringPoolSize = readI32(buffer, 4);
    if (nodeCount < 0 || stringPoolSize < 0) return;

    const uint8_t* stringPool = buffer + 8;

    // Verify the string pool doesn't extend past the buffer.
    if (static_cast<int64_t>(stringPoolSize) > byteCount - 8) return;

    const uint8_t* nodeBase = stringPool + stringPoolSize;

    // Verify the node array fits within the buffer.
    int64_t nodesEnd = static_cast<int64_t>(stringPoolSize) + 8 +
                       static_cast<int64_t>(nodeCount) * NODE_ENTRY_SIZE;
    if (nodesEnd > byteCount) return;

    // Read child IDs and action data into temporary vectors indexed by node index
    struct TempChildren {
        int32_t childCount = 0;
        const int64_t* childPtr = nullptr;
    };
    struct TempAction {
        int32_t actionCount = 0;
        const uint8_t* actionPtr = nullptr;
    };
    std::vector<TempChildren> tempChildren(nodeCount);
    std::vector<TempAction> tempActions(nodeCount);

    for (int32_t i = 0; i < nodeCount; i++) {
        size_t off = i * NODE_ENTRY_SIZE;
        int32_t childCount = readI32(nodeBase, off + 64);
        int32_t childrenOff = readI32(nodeBase, off + 68);
        int32_t actionCount = readI32(nodeBase, off + 72);
        int32_t actionsOff  = readI32(nodeBase, off + 76);

        tempChildren[i].childCount = childCount;
        if (childCount > 0 && childrenOff >= 0 &&
            static_cast<int64_t>(childrenOff) + static_cast<int64_t>(childCount) * 8 <= byteCount) {
            tempChildren[i].childPtr = reinterpret_cast<const int64_t*>(buffer + childrenOff);
        } else {
            tempChildren[i].childCount = 0;
            tempChildren[i].childPtr = nullptr;
        }

        tempActions[i].actionCount = actionCount;
        if (actionCount > 0 && actionsOff >= 0 &&
            static_cast<int64_t>(actionsOff) + static_cast<int64_t>(actionCount) * 8 <= byteCount) {
            tempActions[i].actionPtr = buffer + actionsOff;
        } else {
            tempActions[i].actionCount = 0;
            tempActions[i].actionPtr = nullptr;
        }
    }

    // Build new node map offline (no lock). Existing shared_ptrs held by
    // concurrent callbacks keep old nodes alive until the callbacks release them.
    std::unordered_map<int64_t, std::shared_ptr<CachedNode>> newMap;

    for (int32_t i = 0; i < nodeCount; i++) {
        size_t off = i * NODE_ENTRY_SIZE;
        auto node = std::make_shared<CachedNode>();

        node->nodeId = readI64(nodeBase, off);
        node->parentNodeId = readI64(nodeBase, off + 8);
        node->label        = stringFromPool(stringPool, readI32(nodeBase, off + 16), stringPoolSize);
        node->role         = stringFromPool(stringPool, readI32(nodeBase, off + 20), stringPoolSize);
        node->value        = stringFromPool(stringPool, readI32(nodeBase, off + 24), stringPoolSize);
        node->hint         = stringFromPool(stringPool, readI32(nodeBase, off + 28), stringPoolSize);
        node->errorMessage = stringFromPool(stringPool, readI32(nodeBase, off + 32), stringPoolSize);
        node->isEnabled    = nodeBase[off + 36] != 0;
        node->isRequired   = nodeBase[off + 37] != 0;
        node->isInvalid    = nodeBase[off + 38] != 0;
        node->isFocused    = nodeBase[off + 39] != 0;

        // Derive booleans from role
        const std::string& role = node->role;
        node->isCheckable  = (role == "checkbox" || role == "switch" || role == "radio");
        node->isChecked    = (nodeBase[off + 45] != 0);  // explicit flag from serializer
        node->isScrollable = (role == "list" || role == "pager" || role == "scrollbar");
        node->isEditable   = (role == "textinput");

        node->headingLevel = readI32(nodeBase, off + 40);
        node->textDirection = nodeBase[off + 44];
        node->boundsLeft   = readF32(nodeBase, off + 48);
        node->boundsTop    = readF32(nodeBase, off + 52);
        node->boundsRight  = readF32(nodeBase, off + 56);
        node->boundsBottom = readF32(nodeBase, off + 60);

        // Populate child IDs
        node->childIds.reserve(tempChildren[i].childCount);
        for (int32_t c = 0; c < tempChildren[i].childCount; c++) {
            node->childIds.push_back(tempChildren[i].childPtr[c]);
        }

        // Populate actions
        node->actions.reserve(tempActions[i].actionCount);
        for (int32_t a = 0; a < tempActions[i].actionCount; a++) {
            size_t aoff = a * 8;
            int32_t actionType = readI32(tempActions[i].actionPtr, aoff);
            int32_t labelOff  = readI32(tempActions[i].actionPtr, aoff + 4);
            const char* label = stringFromPool(stringPool, labelOff, stringPoolSize);
            node->actions.emplace_back(actionType, label);
#ifdef KOALA_A11Y_DEBUG
            LOGI("pushTreeUpdate: nodeId=%lld actionType=%d label=%s", (long long)node->nodeId, actionType, label);
#endif
        }

        // Derive clickable from actual actions (not role string).
        // ActionType::Click = 0 (see semantics.ets ActionType enum).
        node->isClickable = false;
        for (const auto& action : node->actions) {
            if (action.first == 0) {
                node->isClickable = true;
#ifdef KOALA_A11Y_DEBUG
                LOGI("pushTreeUpdate: nodeId=%lld isClickable=true", (long long)node->nodeId);
#endif
                break;
            }
        }

        newMap[node->nodeId] = std::move(node);
    }

    // Swap the new map in under lock. The old map is destroyed after unlock;
    // any shared_ptr copies held by concurrent findNode() callers keep the
    // old CachedNode objects alive.
    {
        std::lock_guard<std::mutex> lock(mMutex);
        mNodeMap.swap(newMap);
    }
}

int32_t AccessibilityTreeHost::getNodeCount() const {
    noteQuery();
    std::lock_guard<std::mutex> lock(mMutex);
    return static_cast<int32_t>(mNodeMap.size());
}

void AccessibilityTreeHost::noteQuery() const {
    mQueryCount.fetch_add(1, std::memory_order_relaxed);
}

int64_t AccessibilityTreeHost::getQueryCount() const {
    return mQueryCount.load(std::memory_order_relaxed);
}

std::shared_ptr<const CachedNode> AccessibilityTreeHost::findNode(int64_t nodeId) const {
    noteQuery();
    std::lock_guard<std::mutex> lock(mMutex);
    auto it = mNodeMap.find(nodeId);
    return (it != mNodeMap.end()) ? it->second : nullptr;
}

const CachedNode* AccessibilityTreeHost::findNodeLocked(int64_t nodeId) const {
    auto it = mNodeMap.find(nodeId);
    return (it != mNodeMap.end()) ? it->second.get() : nullptr;
}

std::vector<int64_t> AccessibilityTreeHost::getAllNodeIds() const {
    noteQuery();
    std::lock_guard<std::mutex> lock(mMutex);
    std::vector<int64_t> ids;
    ids.reserve(mNodeMap.size());
    for (const auto& [id, node] : mNodeMap) {
        ids.push_back(id);
    }
    return ids;
}

// ─── Property accessors ───────────────────────────────────────────────────

#define NODE_PROP_GETTER(RetType, Name, Field, Default) \
    RetType AccessibilityTreeHost::get##Name(int64_t nodeId) const { \
        noteQuery(); \
        std::lock_guard<std::mutex> lock(mMutex); \
        auto* n = findNodeLocked(nodeId); \
        return n ? n->Field : Default; \
    }

NODE_PROP_GETTER(int64_t, NodeParentId, parentNodeId, -1)
NODE_PROP_GETTER(bool, NodeEnabled, isEnabled, true)
NODE_PROP_GETTER(bool, NodeFocused, isFocused, false)
NODE_PROP_GETTER(bool, NodeClickable, isClickable, false)
NODE_PROP_GETTER(bool, NodeCheckable, isCheckable, false)
NODE_PROP_GETTER(bool, NodeChecked, isChecked, false)
NODE_PROP_GETTER(bool, NodeScrollable, isScrollable, false)
NODE_PROP_GETTER(bool, NodeEditable, isEditable, false)
NODE_PROP_GETTER(int32_t, NodeHeadingLevel, headingLevel, 0)
NODE_PROP_GETTER(int32_t, NodeTextDirection, textDirection, 2)
NODE_PROP_GETTER(float, NodeBoundsLeft, boundsLeft, 0.0f)
NODE_PROP_GETTER(float, NodeBoundsTop, boundsTop, 0.0f)
NODE_PROP_GETTER(float, NodeBoundsRight, boundsRight, 0.0f)
NODE_PROP_GETTER(float, NodeBoundsBottom, boundsBottom, 0.0f)

#undef NODE_PROP_GETTER

std::string AccessibilityTreeHost::getNodeLabel(int64_t nodeId) const {
    noteQuery();
    std::lock_guard<std::mutex> lock(mMutex);
    auto* n = findNodeLocked(nodeId);
    return n ? n->label : kEmptyString;
}

std::string AccessibilityTreeHost::getNodeRole(int64_t nodeId) const {
    noteQuery();
    std::lock_guard<std::mutex> lock(mMutex);
    auto* n = findNodeLocked(nodeId);
    return n ? n->role : kEmptyString;
}

std::string AccessibilityTreeHost::getNodeValue(int64_t nodeId) const {
    noteQuery();
    std::lock_guard<std::mutex> lock(mMutex);
    auto* n = findNodeLocked(nodeId);
    return n ? n->value : kEmptyString;
}

std::string AccessibilityTreeHost::getNodeHint(int64_t nodeId) const {
    noteQuery();
    std::lock_guard<std::mutex> lock(mMutex);
    auto* n = findNodeLocked(nodeId);
    return n ? n->hint : kEmptyString;
}

std::string AccessibilityTreeHost::getNodeErrorMessage(int64_t nodeId) const {
    noteQuery();
    std::lock_guard<std::mutex> lock(mMutex);
    auto* n = findNodeLocked(nodeId);
    return n ? n->errorMessage : kEmptyString;
}

int32_t AccessibilityTreeHost::getNodeChildCount(int64_t nodeId) const {
    noteQuery();
    std::lock_guard<std::mutex> lock(mMutex);
    auto* n = findNodeLocked(nodeId);
    return n ? static_cast<int32_t>(n->childIds.size()) : 0;
}

int64_t AccessibilityTreeHost::getNodeChildId(int64_t nodeId, int32_t childIndex) const {
    noteQuery();
    std::lock_guard<std::mutex> lock(mMutex);
    auto* n = findNodeLocked(nodeId);
    if (!n || childIndex < 0 || static_cast<size_t>(childIndex) >= n->childIds.size()) return -1;
    return n->childIds[childIndex];
}

int32_t AccessibilityTreeHost::getNodeActionCount(int64_t nodeId) const {
    noteQuery();
    std::lock_guard<std::mutex> lock(mMutex);
    auto* n = findNodeLocked(nodeId);
    return n ? static_cast<int32_t>(n->actions.size()) : 0;
}

int32_t AccessibilityTreeHost::getNodeActionType(int64_t nodeId, int32_t actionIndex) const {
    noteQuery();
    std::lock_guard<std::mutex> lock(mMutex);
    auto* n = findNodeLocked(nodeId);
    if (!n || actionIndex < 0 || static_cast<size_t>(actionIndex) >= n->actions.size()) return -1;
    return n->actions[actionIndex].first;
}

std::string AccessibilityTreeHost::getNodeActionLabel(int64_t nodeId, int32_t actionIndex) const {
    noteQuery();
    std::lock_guard<std::mutex> lock(mMutex);
    auto* n = findNodeLocked(nodeId);
    if (!n || actionIndex < 0 || static_cast<size_t>(actionIndex) >= n->actions.size()) return kEmptyString;
    return n->actions[actionIndex].second;
}

void AccessibilityTreeHost::setFocusedNode(int64_t nodeId) {
    noteQuery();
    mFocusedNodeId.store(nodeId);
}

int64_t AccessibilityTreeHost::getFocusedNode() const {
    noteQuery();
    return mFocusedNodeId.load();
}

// ─── Action queue ─────────────────────────────────────────────────────────

bool AccessibilityTreeHost::enqueueAction(int64_t nodeId, int32_t actionType) {
    noteQuery();
    std::lock_guard<std::mutex> lock(mActionMutex);
    if (mActionPending.load()) return false;  // queue full
    mPendingAction.nodeId = nodeId;
    mPendingAction.actionType = actionType;
    mPendingAction.actionText.clear();
    mActionPending.store(true);
    return true;
}

bool AccessibilityTreeHost::enqueueSetTextAction(int64_t nodeId, const char* text) {
    noteQuery();
    std::lock_guard<std::mutex> lock(mActionMutex);
    if (mActionPending.load()) return false;
    mPendingAction.nodeId = nodeId;
    mPendingAction.actionType = 6;  // ActionType::SetText
    mPendingAction.actionText = text ? text : "";
    mActionPending.store(true);
    return true;
}

int64_t AccessibilityTreeHost::dequeueActionNodeId() {
    if (!mActionPending.load()) return -1;
    return mPendingAction.nodeId;
}

int32_t AccessibilityTreeHost::dequeueActionType() {
    if (!mActionPending.load()) return -1;
    return mPendingAction.actionType;
}

std::string AccessibilityTreeHost::getPendingActionText() const {
    return mPendingAction.actionText;
}

void AccessibilityTreeHost::completePendingAction(bool /*success*/) {
    mActionPending.store(false);
}

// ─── Text search (used by Android TalkBack via JNI) ────────────────────────

static char asciiToLower(char c) {
    return (c >= 'A' && c <= 'Z') ? static_cast<char>(c + 32) : c;
}

static bool containsIgnoreCase(const std::string& haystack, const std::string& needle) {
    if (needle.empty()) return false;
    if (haystack.size() < needle.size()) return false;
    for (size_t i = 0; i <= haystack.size() - needle.size(); i++) {
        size_t j = 0;
        for (; j < needle.size(); j++) {
            if (asciiToLower(haystack[i + j]) != asciiToLower(needle[j])) break;
        }
        if (j == needle.size()) return true;
    }
    return false;
}

std::vector<int64_t> AccessibilityTreeHost::findNodesByText(const std::string& query) const {
    noteQuery();
    std::lock_guard<std::mutex> lock(mMutex);
    std::vector<int64_t> result;
    for (const auto& [id, node] : mNodeMap) {
        if (containsIgnoreCase(node->label, query) ||
            containsIgnoreCase(node->value, query) ||
            containsIgnoreCase(node->hint, query)) {
            result.push_back(id);
        }
    }
    return result;
}

// ─── KOALA_INTEROP bindings ───────────────────────────────────────────────

// Factory + finalizer
KNativePointer impl_AccessibilityTreeHost_Create() {
    auto* host = new AccessibilityTreeHost();
    a11y_register_host("arkui3-main", host);
    LOGI("impl_AccessibilityTreeHost_Create: host=%p", (void*)host);
    return graphics_register_ptr(host);
}
KOALA_INTEROP_DIRECT_0(AccessibilityTreeHost_Create, KNativePointer)

KNativePointer impl_AccessibilityTreeHost_GetFinalizer() {
    return fnPtr<AccessibilityTreeHost>([](AccessibilityTreeHost* h) { delete h; });
}
KOALA_INTEROP_DIRECT_0(AccessibilityTreeHost_GetFinalizer, KNativePointer)

// Tree push (needs ani_env for KInteropBuffer, but we use raw pointer)
void impl_AccessibilityTreeHost_PushTreeUpdate(KNativePointer hostPtr, KNativePointer dataPtr, KInt byteCount) {
    auto* host = graphics_ptr<AccessibilityTreeHost>(hostPtr);
#ifdef KOALA_A11Y_DEBUG
    LOGI("impl_AccessibilityTreeHost_PushTreeUpdate: host=%p, data=%p, bytes=%d",
         (void*)host, (void*)(uintptr_t)dataPtr, (int)byteCount);
#endif
    if (host) {
        host->pushTreeUpdate(reinterpret_cast<const uint8_t*>(dataPtr), byteCount);
    }
}
KOALA_INTEROP_DIRECT_V3(AccessibilityTreeHost_PushTreeUpdate, KNativePointer, KNativePointer, KInt)

// Node count
KInt impl_AccessibilityTreeHost_GetNodeCount(KNativePointer hostPtr) {
    auto* host = graphics_ptr<AccessibilityTreeHost>(hostPtr);
    return host ? host->getNodeCount() : 0;
}
KOALA_INTEROP_DIRECT_1(AccessibilityTreeHost_GetNodeCount, KInt, KNativePointer)

// Reader-activity counter
KLong impl_AccessibilityTreeHost_GetQueryCount(KNativePointer hostPtr) {
    auto* host = graphics_ptr<AccessibilityTreeHost>(hostPtr);
    return host ? host->getQueryCount() : 0;
}
KOALA_INTEROP_DIRECT_1(AccessibilityTreeHost_GetQueryCount, KLong, KNativePointer)

// String-returning getters (NORMAL — need ani_env* for KStringPtr)
KStringPtr impl_AccessibilityTreeHost_GetNodeLabel(KNativePointer hostPtr, KLong nodeId) {
    auto* host = graphics_ptr<AccessibilityTreeHost>(hostPtr);
    std::string s = host ? host->getNodeLabel(nodeId) : AccessibilityTreeHost::kEmptyString;
    return KStringPtr(s.c_str());
}
KOALA_INTEROP_2(AccessibilityTreeHost_GetNodeLabel, KStringPtr, KNativePointer, KLong)

KStringPtr impl_AccessibilityTreeHost_GetNodeRole(KNativePointer hostPtr, KLong nodeId) {
    auto* host = graphics_ptr<AccessibilityTreeHost>(hostPtr);
    std::string s = host ? host->getNodeRole(nodeId) : AccessibilityTreeHost::kEmptyString;
    return KStringPtr(s.c_str());
}
KOALA_INTEROP_2(AccessibilityTreeHost_GetNodeRole, KStringPtr, KNativePointer, KLong)

KStringPtr impl_AccessibilityTreeHost_GetNodeValue(KNativePointer hostPtr, KLong nodeId) {
    auto* host = graphics_ptr<AccessibilityTreeHost>(hostPtr);
    std::string s = host ? host->getNodeValue(nodeId) : AccessibilityTreeHost::kEmptyString;
    return KStringPtr(s.c_str());
}
KOALA_INTEROP_2(AccessibilityTreeHost_GetNodeValue, KStringPtr, KNativePointer, KLong)

KStringPtr impl_AccessibilityTreeHost_GetNodeHint(KNativePointer hostPtr, KLong nodeId) {
    auto* host = graphics_ptr<AccessibilityTreeHost>(hostPtr);
    std::string s = host ? host->getNodeHint(nodeId) : AccessibilityTreeHost::kEmptyString;
    return KStringPtr(s.c_str());
}
KOALA_INTEROP_2(AccessibilityTreeHost_GetNodeHint, KStringPtr, KNativePointer, KLong)

KStringPtr impl_AccessibilityTreeHost_GetNodeErrorMessage(KNativePointer hostPtr, KLong nodeId) {
    auto* host = graphics_ptr<AccessibilityTreeHost>(hostPtr);
    std::string s = host ? host->getNodeErrorMessage(nodeId) : AccessibilityTreeHost::kEmptyString;
    return KStringPtr(s.c_str());
}
KOALA_INTEROP_2(AccessibilityTreeHost_GetNodeErrorMessage, KStringPtr, KNativePointer, KLong)

// Primitive-returning getters (DIRECT — fast path)
#define INTEROP_PRIM_GETTER(Name, CppType, KType) \
    KType impl_AccessibilityTreeHost_Get##Name(KNativePointer hostPtr, KLong nodeId) { \
        auto* host = graphics_ptr<AccessibilityTreeHost>(hostPtr); \
        return host ? static_cast<KType>(host->get##Name(nodeId)) : static_cast<KType>(0); \
    } \
    KOALA_INTEROP_DIRECT_2(AccessibilityTreeHost_Get##Name, KType, KNativePointer, KLong)

INTEROP_PRIM_GETTER(NodeParentId, int64_t, KLong)
INTEROP_PRIM_GETTER(NodeEnabled, bool, KBoolean)
INTEROP_PRIM_GETTER(NodeFocused, bool, KBoolean)
INTEROP_PRIM_GETTER(NodeClickable, bool, KBoolean)
INTEROP_PRIM_GETTER(NodeCheckable, bool, KBoolean)
INTEROP_PRIM_GETTER(NodeChecked, bool, KBoolean)
INTEROP_PRIM_GETTER(NodeScrollable, bool, KBoolean)
INTEROP_PRIM_GETTER(NodeEditable, bool, KBoolean)
INTEROP_PRIM_GETTER(NodeHeadingLevel, int32_t, KInt)
INTEROP_PRIM_GETTER(NodeTextDirection, int32_t, KInt)
INTEROP_PRIM_GETTER(NodeBoundsLeft, float, KFloat)
INTEROP_PRIM_GETTER(NodeBoundsTop, float, KFloat)
INTEROP_PRIM_GETTER(NodeBoundsRight, float, KFloat)
INTEROP_PRIM_GETTER(NodeBoundsBottom, float, KFloat)
INTEROP_PRIM_GETTER(NodeChildCount, int32_t, KInt)

#undef INTEROP_PRIM_GETTER

// Multi-param getters
KLong impl_AccessibilityTreeHost_GetNodeChildId(KNativePointer hostPtr, KLong nodeId, KInt childIndex) {
    auto* host = graphics_ptr<AccessibilityTreeHost>(hostPtr);
    return host ? host->getNodeChildId(nodeId, childIndex) : -1;
}
KOALA_INTEROP_DIRECT_3(AccessibilityTreeHost_GetNodeChildId, KLong, KNativePointer, KLong, KInt)

KInt impl_AccessibilityTreeHost_GetNodeActionCount(KNativePointer hostPtr, KLong nodeId) {
    auto* host = graphics_ptr<AccessibilityTreeHost>(hostPtr);
    return host ? host->getNodeActionCount(nodeId) : 0;
}
KOALA_INTEROP_DIRECT_2(AccessibilityTreeHost_GetNodeActionCount, KInt, KNativePointer, KLong)

KInt impl_AccessibilityTreeHost_GetNodeActionType(KNativePointer hostPtr, KLong nodeId, KInt actionIndex) {
    auto* host = graphics_ptr<AccessibilityTreeHost>(hostPtr);
    return host ? host->getNodeActionType(nodeId, actionIndex) : -1;
}
KOALA_INTEROP_DIRECT_3(AccessibilityTreeHost_GetNodeActionType, KInt, KNativePointer, KLong, KInt)

KStringPtr impl_AccessibilityTreeHost_GetNodeActionLabel(KNativePointer hostPtr, KLong nodeId, KInt actionIndex) {
    auto* host = graphics_ptr<AccessibilityTreeHost>(hostPtr);
    std::string s = host ? host->getNodeActionLabel(nodeId, actionIndex) : AccessibilityTreeHost::kEmptyString;
    return KStringPtr(s.c_str());
}
KOALA_INTEROP_3(AccessibilityTreeHost_GetNodeActionLabel, KStringPtr, KNativePointer, KLong, KInt)

// Focus management
void impl_AccessibilityTreeHost_SetFocusedNode(KNativePointer hostPtr, KLong nodeId) {
    auto* host = graphics_ptr<AccessibilityTreeHost>(hostPtr);
    if (host) host->setFocusedNode(nodeId);
}
KOALA_INTEROP_DIRECT_V2(AccessibilityTreeHost_SetFocusedNode, KNativePointer, KLong)

// Action queue
KLong impl_AccessibilityTreeHost_DequeueActionNodeId(KNativePointer hostPtr) {
    auto* host = graphics_ptr<AccessibilityTreeHost>(hostPtr);
    return host ? host->dequeueActionNodeId() : -1;
}
KOALA_INTEROP_DIRECT_1(AccessibilityTreeHost_DequeueActionNodeId, KLong, KNativePointer)

KInt impl_AccessibilityTreeHost_DequeueActionType(KNativePointer hostPtr) {
    auto* host = graphics_ptr<AccessibilityTreeHost>(hostPtr);
    return host ? host->dequeueActionType() : -1;
}
KOALA_INTEROP_DIRECT_1(AccessibilityTreeHost_DequeueActionType, KInt, KNativePointer)

void impl_AccessibilityTreeHost_CompletePendingAction(KNativePointer hostPtr, KBoolean success) {
    auto* host = graphics_ptr<AccessibilityTreeHost>(hostPtr);
    if (host) host->completePendingAction(success);
}
KOALA_INTEROP_DIRECT_V2(AccessibilityTreeHost_CompletePendingAction, KNativePointer, KBoolean)

// SET_TEXT action with text payload
void impl_AccessibilityTreeHost_EnqueueSetTextAction(KNativePointer hostPtr, KLong nodeId, const KStringPtr& text) {
    auto* host = graphics_ptr<AccessibilityTreeHost>(hostPtr);
    if (host) {
        host->enqueueSetTextAction(nodeId, text.c_str());
    }
}
KOALA_INTEROP_V3(AccessibilityTreeHost_EnqueueSetTextAction, KNativePointer, KLong, KStringPtr)

KStringPtr impl_AccessibilityTreeHost_GetPendingActionText(KNativePointer hostPtr) {
    auto* host = graphics_ptr<AccessibilityTreeHost>(hostPtr);
    return KStringPtr(host ? host->getPendingActionText().c_str() : "");
}
KOALA_INTEROP_1(AccessibilityTreeHost_GetPendingActionText, KStringPtr, KNativePointer)
