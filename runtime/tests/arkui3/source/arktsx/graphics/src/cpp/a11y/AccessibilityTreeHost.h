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

#ifndef ACCESSIBILITY_TREE_HOST_H
#define ACCESSIBILITY_TREE_HOST_H

#include <cstdint>
#include <memory>
#include <string>
#include <unordered_map>
#include <vector>
#include <mutex>
#include <atomic>

/**
 * Single cached semantic node, decoded from the flat buffer
 * pushed by ArkTS via pushTreeUpdate().
 */
struct CachedNode {
    int64_t nodeId = 0;
    int64_t parentNodeId = -1;
    std::string label;
    std::string role;
    std::string value;
    std::string hint;
    std::string errorMessage;
    bool isEnabled = true;
    bool isFocused = false;
    bool isClickable = false;
    bool isCheckable = false;
    bool isChecked = false;
    bool isScrollable = false;
    bool isEditable = false;
    bool isRequired = false;
    bool isInvalid = false;
    int32_t headingLevel = 0;
    int32_t textDirection = 2; // Auto
    float boundsLeft = 0.0f;
    float boundsTop = 0.0f;
    float boundsRight = 0.0f;
    float boundsBottom = 0.0f;
    std::vector<int64_t> childIds;
    std::vector<std::pair<int32_t, std::string>> actions; // (actionType, label)
};

/**
 * Named constants for caching node string fields.
 * These are internal to the native code — the host has dedicated
 * interop methods for each property.
 */
enum class NodeStringField : int32_t {
    Label = 0,
    Role = 1,
    Value = 2,
    Hint = 3,
    ErrorMessage = 4,
};

/**
 * Pending accessibility action queued by the platform provider for
 * dispatch back to ArkTS.
 */
struct PendingAction {
    int64_t nodeId = -1;
    int32_t actionType = 0;
    std::string actionText;  // payload for SET_TEXT actions
};

/**
 * Native cache for the cross-boundary semantic accessibility tree.
 *
 * One instance per window. Receives serialized tree data from ArkTS
 * via pushTreeUpdate(), then serves queries from the OHOS
 * AccessibilityProvider callbacks (which may arrive on any thread).
 */
class AccessibilityTreeHost {
public:
    AccessibilityTreeHost();
    ~AccessibilityTreeHost();

    /** Decode and cache a serialized tree buffer from ArkTS. */
    void pushTreeUpdate(const uint8_t* buffer, int32_t byteCount);

    /** Number of nodes in the current tree. */
    int32_t getNodeCount() const;

    /**
     * Return all node IDs in the current tree.
     * Copies the key set under lock; safe to iterate without holding the lock.
     */
    std::vector<int64_t> getAllNodeIds() const;

    /**
     * Search nodes by text (case-insensitive for ASCII, searches label/value/hint).
     * Used by Android TalkBack's text search. Runs under lock — one JNI call
     * instead of N per-node label queries.
     */
    std::vector<int64_t> findNodesByText(const std::string& query) const;

    /**
     * Look up a node by ID. Returns a refcounted pointer that keeps the node
     * alive even if a concurrent pushTreeUpdate() rebuilds the map.
     * Thread-safe: acquires mMutex, copies the shared_ptr, releases mMutex.
     */
    std::shared_ptr<const CachedNode> findNode(int64_t nodeId) const;

    // Per-node property accessors (used by interop).
    // String getters return by value (copy under lock) — a reference to a node's
    // string field would dangle once a concurrent pushTreeUpdate() swaps the map.
    int64_t getNodeParentId(int64_t nodeId) const;
    std::string getNodeLabel(int64_t nodeId) const;
    std::string getNodeRole(int64_t nodeId) const;
    std::string getNodeValue(int64_t nodeId) const;
    std::string getNodeHint(int64_t nodeId) const;
    std::string getNodeErrorMessage(int64_t nodeId) const;
    bool getNodeEnabled(int64_t nodeId) const;
    bool getNodeFocused(int64_t nodeId) const;
    bool getNodeClickable(int64_t nodeId) const;
    bool getNodeCheckable(int64_t nodeId) const;
    bool getNodeChecked(int64_t nodeId) const;
    bool getNodeScrollable(int64_t nodeId) const;
    bool getNodeEditable(int64_t nodeId) const;
    int32_t getNodeHeadingLevel(int64_t nodeId) const;
    int32_t getNodeTextDirection(int64_t nodeId) const;
    float getNodeBoundsLeft(int64_t nodeId) const;
    float getNodeBoundsTop(int64_t nodeId) const;
    float getNodeBoundsRight(int64_t nodeId) const;
    float getNodeBoundsBottom(int64_t nodeId) const;
    int32_t getNodeChildCount(int64_t nodeId) const;
    int64_t getNodeChildId(int64_t nodeId, int32_t childIndex) const;
    int32_t getNodeActionCount(int64_t nodeId) const;
    int32_t getNodeActionType(int64_t nodeId, int32_t actionIndex) const;
    std::string getNodeActionLabel(int64_t nodeId, int32_t actionIndex) const;

    /** Set/get the currently a11y-focused node. */
    void setFocusedNode(int64_t nodeId);
    int64_t getFocusedNode() const;

    /**
     * Total count of reader-driven queries served since construction.
     * Every public query entry point (node/property getters, tree walks,
     * focus and action requests coming from the platform accessibility
     * provider) increments this; ArkTS-driven calls (pushTreeUpdate, the
     * per-frame dequeue/complete action polling) do not. ArkTS compares the
     * counter between frames to detect whether a screen reader is consuming
     * the tree and gates the per-frame semantic re-serialization on it.
     */
    int64_t getQueryCount() const;

    /** Action queue: native → ArkTS dispatch. Thread-safe. */
    bool enqueueAction(int64_t nodeId, int32_t actionType);
    bool enqueueSetTextAction(int64_t nodeId, const char* text);
    int64_t dequeueActionNodeId();
    int32_t dequeueActionType();
    std::string getPendingActionText() const;
    void completePendingAction(bool success);

private:
    mutable std::mutex mMutex;
    // Refcounted nodes: callbacks hold shared_ptr references that keep nodes
    // alive even after pushTreeUpdate() swaps out the old map.
    std::unordered_map<int64_t, std::shared_ptr<CachedNode>> mNodeMap;
    std::atomic<int64_t> mFocusedNodeId{-1};
    // Reader-activity counter — see getQueryCount(). Relaxed: the value is
    // only compared for deltas between frames, never used for ordering.
    mutable std::atomic<int64_t> mQueryCount{0};

    void noteQuery() const;

    // Simple single-slot action ring buffer (one pending action at a time)
    std::mutex mActionMutex;
    PendingAction mPendingAction;
    std::atomic<bool> mActionPending{false};

    const CachedNode* findNodeLocked(int64_t nodeId) const;

public:
    // Sentinel for "not found" queries. Public because interop free functions reference it.
    static const std::string kEmptyString;
};

/**
 * Multi-instance host registry — no global singletons.
 *
 * AccessibilityTreeHost.create() (ArkTS → IDL → native) registers the new
 * host under a default instanceId. The OHOS a11y provider callbacks use
 * a11y_get_host(instanceId) to route to the correct per-window host.
 *
 * Thread-safe: protected by an internal mutex.
 */
#ifdef __cplusplus
extern "C" {
#endif

AccessibilityTreeHost* a11y_get_host(const char* instanceId);
void a11y_register_host(const char* instanceId, AccessibilityTreeHost* host);
void a11y_unregister_host(const char* instanceId);

#ifdef __cplusplus
}
#endif

#endif // ACCESSIBILITY_TREE_HOST_H
