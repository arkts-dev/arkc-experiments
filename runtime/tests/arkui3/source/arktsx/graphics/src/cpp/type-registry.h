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

#ifndef GRAPHICS_TYPE_REGISTRY_H
#define GRAPHICS_TYPE_REGISTRY_H

#ifndef DEBUG_TYPE_VALIDATION
#define DEBUG_TYPE_VALIDATION 0
#endif

#include <unordered_map>
#include <mutex>
#include <vector>
#include "common-interop.h"

#if DEBUG_TYPE_VALIDATION
#include <execinfo.h>
#include <cstring>
#endif

// Include backend-specific type definitions (type-ids.h is in backend dir)
#include "type-ids.h"

struct RegistryEntry {
    int type;
    bool isReusable;  // true for unmanaged objects that can be reused with different types
    int refcount;     // number of times this pointer has been registered (for duplicate registration tracking)

    RegistryEntry() : type(0), isReusable(false), refcount(1) {}
    RegistryEntry(int t, bool reusable) : type(t), isReusable(reusable), refcount(1) {}
};

class TypeRegistry {
public:
    static TypeRegistry& instance();

    void registerPointer(KNativePointer ptr, int type, bool isReusable = false);
    void unregisterPointer(KNativePointer ptr);
    bool validatePointer(KNativePointer ptr, int expectedType);
    void logValidationFailure(KNativePointer ptr, int expectedType);

    // Debug utility
    void dumpRegistry();

    ~TypeRegistry();

private:
    TypeRegistry() = default;

    std::unordered_map<KNativePointer, RegistryEntry> registry_;
    std::unordered_map<KNativePointer, std::vector<void*>> backtraces_;
    std::recursive_mutex mutex_;

    // Capture backtrace (returns vector of addresses)
    std::vector<void*> captureBacktrace(int maxFrames = 64) {
#if DEBUG_TYPE_VALIDATION
        std::vector<void*> frames(maxFrames);
        int frameCount = backtrace(frames.data(), maxFrames);
        frames.resize(frameCount > 0 ? frameCount : 0);
        return frames;
#else
        return std::vector<void*>();
#endif
    }

    // Print backtrace to stderr
    void printBacktrace(const std::vector<void*>& frames, const char* label = nullptr) {
#if DEBUG_TYPE_VALIDATION
        if (label) {
            fprintf(stderr, "%s\n", label);
        }

        char** symbols = backtrace_symbols(frames.data(), frames.size());
        if (symbols) {
            for (size_t i = 0; i < frames.size(); i++) {
                fprintf(stderr, "  #%zu %p %s\n", i, frames[i], symbols[i]);
            }
            free(symbols);
        } else {
            for (size_t i = 0; i < frames.size(); i++) {
                fprintf(stderr, "  #%zu %p\n", i, frames[i]);
            }
        }
#else
        (void)frames;
        (void)label;
#endif
    }
};

// Conditional validation macros
#if DEBUG_TYPE_VALIDATION
    #define REGISTER_POINTER(ptr, type, reusable) TypeRegistry::instance().registerPointer((ptr), static_cast<int>(type), (reusable))
    #define UNREGISTER_POINTER(ptr) TypeRegistry::instance().unregisterPointer((ptr))
    #define VALIDATE_POINTER(ptr, expectedType) \
        if (!TypeRegistry::instance().validatePointer((ptr), static_cast<int>(expectedType))) { \
            TypeRegistry::instance().logValidationFailure((ptr), static_cast<int>(expectedType)); \
            abort(); \
        }
#else
    #define REGISTER_POINTER(ptr, type, reusable) ((void)0)
    #define UNREGISTER_POINTER(ptr) ((void)0)
    #define VALIDATE_POINTER(ptr, expectedType) ((void)0)
#endif

#endif // GRAPHICS_TYPE_REGISTRY_H
