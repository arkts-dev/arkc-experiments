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

#include "type-registry.h"
#include <stdio.h>
#include <cstdlib>

TypeRegistry& TypeRegistry::instance() {
    static TypeRegistry instance;
    return instance;
}

void TypeRegistry::registerPointer(KNativePointer ptr, int type, bool isReusable) {
    std::lock_guard<std::recursive_mutex> lock(mutex_);
    auto it = registry_.find(ptr);
    if (it != registry_.end()) {
        // Pointer already registered
        int existingType = it->second.type;
        bool existingReusable = it->second.isReusable;

        if (existingType == type) {
            // Already registered with same type, this can happen for non-managed pointers
            it->second.refcount++;
            fprintf(stderr, "TypeRegistry: pointer %p already registered with same type %s, incrementing refcount to %d\n",
                    ptr, nativeTypeToString(type), it->second.refcount);
            return;
        }

        // Different type - check if we can overwrite
        if (existingReusable) {
            // Old entry is reusable (unmanaged), allow overwrite
            fprintf(stderr, "TypeRegistry: pointer %p was %s (reusable), overwriting with %s (reusable=%s) refcount reset to 1\n",
                    ptr, nativeTypeToString(existingType), nativeTypeToString(type),
                    isReusable ? "true" : "false");
            // Update entry
            it->second.type = type;
            it->second.isReusable = isReusable;
            it->second.refcount = 1;  // Reset refcount when type changes
            // Update backtrace
            std::vector<void*> newBacktrace = captureBacktrace();
            backtraces_[ptr] = newBacktrace;
            return;
        } else {
            // Old entry is not reusable (managed) - this is an error
            fprintf(stderr, "TypeRegistry: pointer %p already registered with non-reusable type %s, new type is %s\n",
                    ptr, nativeTypeToString(existingType), nativeTypeToString(type));
            fprintf(stderr, "Previous registration backtrace:\n");
            auto btIt = backtraces_.find(ptr);
            if (btIt != backtraces_.end()) {
                printBacktrace(btIt->second, "  Previous allocation backtrace:");
            } else {
                fprintf(stderr, "  No backtrace stored for previous registration\n");
            }
            fprintf(stderr, "Current registration backtrace:\n");
            std::vector<void*> newBacktrace = captureBacktrace();
            printBacktrace(newBacktrace, "  Current allocation backtrace:");
            abort();
        }
    }
    // New registration
    registry_[ptr] = RegistryEntry(type, isReusable);
    std::vector<void*> backtrace = captureBacktrace();
    backtraces_[ptr] = backtrace;
    fprintf(stderr, "TypeRegistry: registered %p as type %s (reusable=%s) refcount=1\n",
            ptr, nativeTypeToString(type), isReusable ? "true" : "false");
}

void TypeRegistry::unregisterPointer(KNativePointer ptr) {
    std::lock_guard<std::recursive_mutex> lock(mutex_);
    auto it = registry_.find(ptr);
    if (it == registry_.end()) {
        fprintf(stderr, "TypeRegistry: pointer %p not found during unregister (double unregister?)\n", ptr);
        auto frames = captureBacktrace();
        printBacktrace(frames, "  Unregister backtrace:");
        abort();
    }
    it->second.refcount--;
    fprintf(stderr, "TypeRegistry: unregister %p (type %d), refcount now %d\n",
            ptr, it->second.type, it->second.refcount);
    if (it->second.refcount == 0) {
        registry_.erase(it);
    }
}

bool TypeRegistry::validatePointer(KNativePointer ptr, int expectedType) {
    std::lock_guard<std::recursive_mutex> lock(mutex_);
    auto it = registry_.find(ptr);
    if (it == registry_.end()) {
        return false;
    }
    return isCompatibleType(it->second.type, expectedType);
}

void TypeRegistry::logValidationFailure(KNativePointer ptr, int expectedType) {
    std::lock_guard<std::recursive_mutex> lock(mutex_);
    fprintf(stderr, "Type validation failed: %p expected %s\n", ptr, nativeTypeToString(expectedType));
    auto it = registry_.find(ptr);
    if (it == registry_.end()) {
        fprintf(stderr, "  Pointer not registered in type registry\n");
    } else {
        fprintf(stderr, "  Pointer registered as %s\n", nativeTypeToString(it->second.type));
    }
#if DEBUG_TYPE_VALIDATION
    fprintf(stderr, "Validation failure backtrace:\n");
    std::vector<void*> backtrace = captureBacktrace();
    printBacktrace(backtrace, "  ");
#endif
}

void TypeRegistry::dumpRegistry() {
    std::lock_guard<std::recursive_mutex> lock(mutex_);
    fprintf(stderr, "TypeRegistry dump (%zu entries):\n", registry_.size());
    for (const auto& entry : registry_) {
        fprintf(stderr, "  %p -> type=%d (%s) refcount=%d reusable=%s\n",
                entry.first,
                entry.second.type,
                nativeTypeToString(entry.second.type),
                entry.second.refcount,
                entry.second.isReusable ? "true" : "false");
    }
}

TypeRegistry::~TypeRegistry() {
    dumpRegistry();
}
