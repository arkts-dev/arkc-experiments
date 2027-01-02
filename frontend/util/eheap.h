/**
 * Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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

#ifndef ES2PANDA_UTIL_EHEAP_H
#define ES2PANDA_UTIL_EHEAP_H

#include "es2pandaMacros.h"
#include "libarkbase/mem/arena_allocator.h"
#include "libarkbase/mem/arena_allocator_stl_adapter.h"

#include <limits>
#include <memory>
#include <vector>
#include <queue>
#include <deque>
#include <stack>
#include <string>
#include <list>
#include <forward_list>
#include <set>
#include <map>
#include <unordered_map>
#include <unordered_set>

namespace ark::es2panda {

namespace lexer {
class SourceMap;
}

class EAllocator;
using SArenaAllocator = ark::ArenaAllocator;

class ScopedAllocatorsManager final {
public:
    static void Initialize();
    static void Finalize();

    NO_COPY_SEMANTIC(ScopedAllocatorsManager);
    NO_MOVE_SEMANTIC(ScopedAllocatorsManager);

    static SArenaAllocator CreateAllocator()
    {
        return SArenaAllocator {SpaceType::SPACE_TYPE_COMPILER, nullptr, true};
    }

    static std::unique_ptr<SArenaAllocator> NewAllocator()
    {
        return std::make_unique<SArenaAllocator>(SpaceType::SPACE_TYPE_COMPILER, nullptr, true);
    }

    ScopedAllocatorsManager() = delete;
    ~ScopedAllocatorsManager() = delete;
};

class EHeap final {
    class EHeapSpace;

public:
    static inline EAllocator CreateAllocator();
    static inline std::unique_ptr<EAllocator> NewAllocator();

    NO_COPY_SEMANTIC(EHeap);
    NO_MOVE_SEMANTIC(EHeap);

private:
    [[nodiscard]] __attribute__((returns_nonnull)) static void *Alloc(size_t sz)
    {
        return gEHeapSpace_->Alloc(sz);
    }

    ALWAYS_INLINE static void Free([[maybe_unused]] void *ptr, [[maybe_unused]] size_t sz)
    {
        // No storage is reclaimed here. ASan can still flag access after container destruction.
        if (LIKELY(gEHeapSpace_ != nullptr)) {
            gEHeapSpace_->Free(ptr, sz);
        }
    }

public:
    static size_t AllocatedSize();
    static size_t CommittedSize();
    static size_t FreedSize();
    static lexer::SourceMap &Sources() noexcept;

    // Keep compiler-owned inputs alive while an independent output is built.
    class ReadOnlyScope final {
    public:
        ReadOnlyScope();
        ~ReadOnlyScope();
        NO_COPY_SEMANTIC(ReadOnlyScope);
        NO_MOVE_SEMANTIC(ReadOnlyScope);
    };

    static bool IsReadOnly() noexcept;

    class Scope final {
    public:
        Scope();
        ~Scope();

        NO_COPY_SEMANTIC(Scope);
        NO_MOVE_SEMANTIC(Scope);
    };

// Enable ptr compression in release and fast-verify:
#if defined(NDEBUG) || defined(PANDA_FAST_VERIFY)
    // NOLINTBEGIN
    template <typename T>
    class EPtr final {
    public:
        EPtr(T *ptr) : raw_(Compress(ptr))
        {
            ES2PANDA_ASSERT(Decompress(raw_) == ptr);
        }
        EPtr() : EPtr(nullptr) {}

        DEFAULT_COPY_SEMANTIC(EPtr);
        DEFAULT_MOVE_SEMANTIC(EPtr);

        T *operator->()
        {
            return Decompress(raw_);
        }

        T *operator->() const
        {
            return Decompress(raw_);
        }

        operator T *()
        {
            return Decompress(raw_);
        }

        operator T *() const
        {
            return Decompress(raw_);
        }

    private:
        static T *Decompress(uint32_t raw)
        {
            if (raw == 0) {
                return nullptr;
            }
            auto ptr = reinterpret_cast<T *>(ToUintPtr(gEHeapSpace_->BaseAddr()) +
                                             (static_cast<uintptr_t>(raw) << EHeapSpace::ALLOC_LOG_ALIGNMENT));
            gEHeapSpace_->AssertInRange(ptr);
            return ptr;
        }

        static uint32_t Compress(T *ptr)
        {
            if (ptr == nullptr) {
                return 0;
            }
            gEHeapSpace_->AssertInRange(static_cast<void const *>(ptr));
            return (ToUintPtr(ptr) - ToUintPtr(gEHeapSpace_->BaseAddr())) >> EHeapSpace::ALLOC_LOG_ALIGNMENT;
        }

        uint32_t raw_;
    };
    // NOLINTEND

#else
    template <typename T>
    using EPtr = T *;
#endif  // defined(NDEBUG) || defined(PANDA_FAST_VERIFY)

    EHeap() = delete;
    ~EHeap() = delete;

private:
    static void InitializeEHeapSpace();
    static void FinalizeEHeapSpace();

    static ALWAYS_INLINE bool IsEHeapInitialized()
    {
        return EHeap::gEHeapSpace_ != nullptr;
    }

    [[noreturn]] __attribute__((noinline)) static void OOMAction();
    [[noreturn]] __attribute__((noinline)) static void BrokenEHeapPointerAction(void const *ptr);

    class EHeapSpace final {
    public:
        explicit EHeapSpace(size_t size);
        ~EHeapSpace();

        NO_COPY_SEMANTIC(EHeapSpace);
        NO_MOVE_SEMANTIC(EHeapSpace);

        [[nodiscard]] __attribute__((returns_nonnull)) void *Alloc(size_t sz);

        ALWAYS_INLINE void Free([[maybe_unused]] void *ptr, size_t sz)
        {
            ES2PANDA_ASSERT(!EHeap::IsReadOnly());
            ASAN_POISON_MEMORY_REGION(ptr, sz);
#ifndef NDEBUG
            freedSize_ += sz;
#endif
        }

        ALWAYS_INLINE void *BaseAddr()
        {
            return buffer_;
        }

        ALWAYS_INLINE void AssertInRange([[maybe_unused]] void const *ptr)
        {
#ifndef NDEBUG
            if (!(ToUintPtr(ptr) >= ToUintPtr(buffer_) && ToUintPtr(ptr) < current_)) {
                BrokenEHeapPointerAction(ptr);
            }
#endif
        }

        size_t AllocatedSize() const
        {
            return current_ - ToUintPtr(buffer_);
        }

        size_t CommittedSize() const
        {
            return currentCommitted_ - ToUintPtr(buffer_);
        }

        size_t FreedSize() const
        {
            return freedSize_;
        }

        static constexpr auto ALLOC_LOG_ALIGNMENT = LOG_ALIGN_3;
        static constexpr auto ALLOC_ALIGNMENT = GetAlignmentInBytes(ALLOC_LOG_ALIGNMENT);

        lexer::SourceMap &Sources() noexcept
        {
            return *sources_;
        }

    private:
        std::unique_ptr<lexer::SourceMap> sources_;
        void *buffer_ {};
        size_t bufferSize_ {};

        uintptr_t current_ {};
        uintptr_t top_ {};
        uintptr_t currentCommitted_ {};

        size_t freedSize_ {};
    };

    friend class EAllocator;
    template <typename T>
    friend class EAllocatorAdapter;

    static EHeapSpace *gEHeapSpace_;
};

template <typename T>
using EPtr = EHeap::EPtr<T>;

template <typename T>
class EAllocatorAdapter;

// New() skips destruction. Use it for plain values and objects backed entirely
// by this arena. Keep owners of external resources in the context or use
// NewOwned() and retain its handle until the last borrower is finished.
struct ArenaDestroy {
    template <typename T>
    void operator()(T *value) const noexcept
    {
        std::destroy_at(value);
    }
};

template <typename T>
using ArenaOwner = std::unique_ptr<T, ArenaDestroy>;

class EAllocator final {
public:
    EAllocator()
    {
        ES2PANDA_ASSERT(EHeap::IsEHeapInitialized());
    }
    ~EAllocator()
    {
        ES2PANDA_ASSERT(EHeap::IsEHeapInitialized());
    }

    NO_COPY_SEMANTIC(EAllocator);
    NO_MOVE_SEMANTIC(EAllocator);

    [[nodiscard]] static void *Alloc(size_t size)
    {
        return EHeap::Alloc(size);
    }

    static ALWAYS_INLINE void Free(void *ptr, size_t sz)
    {
        if (LIKELY(EHeap::IsEHeapInitialized())) {
            return EHeap::Free(ptr, sz);
        }
    }

    template <typename T, typename... Args>
    [[nodiscard]] static std::enable_if_t<!std::is_array_v<T>, T *> New(Args &&...args)
    {
        static_assert(alignof(T) <= EHeap::EHeapSpace::ALLOC_ALIGNMENT, "Over-aligned arena object");
        auto p = reinterpret_cast<void *>(Alloc(sizeof(T)));
        if (UNLIKELY(p == nullptr)) {
            ES2PANDA_UNREACHABLE();
        }
        new (p) T(std::forward<Args>(args)...);
        return reinterpret_cast<T *>(p);
    }

    template <typename T, typename... Args>
    [[nodiscard]] static ArenaOwner<T> NewOwned(Args &&...args)
    {
        return ArenaOwner<T>(New<T>(std::forward<Args>(args)...));
    }

    template <typename T>
    [[nodiscard]] static std::enable_if_t<is_unbounded_array_v<T>, std::remove_extent_t<T> *> New(size_t size)
    {
        using ElementType = std::remove_extent_t<T>;
        static_assert(alignof(ElementType) <= EHeap::EHeapSpace::ALLOC_ALIGNMENT, "Over-aligned arena element");
        if (UNLIKELY(size > std::numeric_limits<size_t>::max() / sizeof(ElementType))) {
            EHeap::OOMAction();
        }
        void *p = Alloc(sizeof(ElementType) * size);
        if (UNLIKELY(p == nullptr)) {
            ES2PANDA_UNREACHABLE();
        }
        auto const data = ToNativePtr<ElementType>(ToUintPtr(p));
        for (size_t i = 0; i < size; ++i) {
            // NOLINTNEXTLINE(cppcoreguidelines-pro-bounds-pointer-arithmetic)
            new (&data[i]) ElementType();
        }
        return data;
    }

    EAllocatorAdapter<void> Adapter();
};

inline EAllocator EHeap::CreateAllocator()
{
    return EAllocator {};
}

inline std::unique_ptr<EAllocator> EHeap::NewAllocator()
{
    return std::make_unique<EAllocator>();
}

template <>
class EAllocatorAdapter<void> {
public:
    using value_type = void;             // NOLINT(readability-identifier-naming)
    using pointer = void *;              // NOLINT(readability-identifier-naming)
    using const_pointer = const void *;  // NOLINT(readability-identifier-naming)

    template <typename U>
    struct Rebind final {
        // NOLINTNEXTLINE(readability-identifier-naming)
        using other = EAllocatorAdapter<U>;
    };

    template <typename U>
    using rebind = Rebind<U>;  // NOLINT(readability-identifier-naming)

    explicit EAllocatorAdapter() = default;
    explicit EAllocatorAdapter([[maybe_unused]] EAllocator *allocator) {}
    template <typename U>
    // NOLINTNEXTLINE(google-explicit-constructor)
    EAllocatorAdapter([[maybe_unused]] const EAllocatorAdapter<U> &other)
    {
    }
    EAllocatorAdapter(const EAllocatorAdapter &) = default;
    EAllocatorAdapter &operator=(const EAllocatorAdapter &) = default;
    EAllocatorAdapter(EAllocatorAdapter &&) = default;
    EAllocatorAdapter &operator=(EAllocatorAdapter &&) = default;
    ~EAllocatorAdapter() = default;

private:
    template <typename U>
    friend class EAllocatorAdapter;
};

template <typename T>
class EAllocatorAdapter {
public:
    using value_type = T;               // NOLINT(readability-identifier-naming)
    using pointer = T *;                // NOLINT(readability-identifier-naming)
    using reference = T &;              // NOLINT(readability-identifier-naming)
    using const_pointer = const T *;    // NOLINT(readability-identifier-naming)
    using const_reference = const T &;  // NOLINT(readability-identifier-naming)
    using size_type = size_t;           // NOLINT(readability-identifier-naming)
    using difference_type = ptrdiff_t;  // NOLINT(readability-identifier-naming)

    template <typename U>
    struct Rebind final {
        // NOLINTNEXTLINE(readability-identifier-naming)
        using other = EAllocatorAdapter<U>;
    };

    template <typename U>
    using rebind = Rebind<U>;  // NOLINT(readability-identifier-naming)

    explicit EAllocatorAdapter() = default;
    explicit EAllocatorAdapter([[maybe_unused]] EAllocator *allocator) {}
    template <typename U>
    // NOLINTNEXTLINE(google-explicit-constructor)
    EAllocatorAdapter([[maybe_unused]] const EAllocatorAdapter<U> &other)
    {
    }
    EAllocatorAdapter(const EAllocatorAdapter &) = default;
    EAllocatorAdapter &operator=(const EAllocatorAdapter &) = default;
    EAllocatorAdapter([[maybe_unused]] EAllocatorAdapter &&other) noexcept {}
    EAllocatorAdapter &operator=([[maybe_unused]] EAllocatorAdapter &&other) noexcept
    {
        return *this;
    }
    ~EAllocatorAdapter() = default;

    // NOLINTNEXTLINE(readability-identifier-naming)
    size_type max_size() const
    {
        return static_cast<size_type>(-1) / sizeof(T);
    }

    // NOLINTNEXTLINE(readability-identifier-naming)
    pointer address(reference x) const
    {
        return &x;
    }
    // NOLINTNEXTLINE(readability-identifier-naming)
    const_reference address(const_reference x) const
    {
        return &x;
    }

    // NOLINTNEXTLINE(readability-identifier-naming)
    pointer allocate(size_type n, [[maybe_unused]] typename EAllocatorAdapter<void>::pointer ptr = nullptr)
    {
        static_assert(alignof(T) <= EHeap::EHeapSpace::ALLOC_ALIGNMENT, "Over-aligned arena element");
        if (UNLIKELY(n > max_size())) {
            EHeap::OOMAction();
        }
        ES2PANDA_ASSERT(n <= max_size());
        return static_cast<T *>(EHeap::Alloc(sizeof(T) * n));
    }

    // NOLINTNEXTLINE(readability-identifier-naming)
    void deallocate(pointer p, size_type n)
    {
        EHeap::Free(p, sizeof(T) * n);
    }

    template <typename U, typename... Args>
    void construct(U *p, Args &&...args)  // NOLINT(readability-identifier-naming)
    {
        ES2PANDA_ASSERT(p != nullptr);
        ::new (static_cast<void *>(p)) U(std::forward<Args>(args)...);
    }
    template <typename U>
    void destroy(U *p)  // NOLINT(readability-identifier-naming)
    {
        p->~U();
    }

private:
    template <typename U>
    friend class EAllocatorAdapter;

    template <typename U>
    // NOLINTNEXTLINE(readability-redundant-declaration)
    friend inline bool operator==(const EAllocatorAdapter<U> &lhs, const EAllocatorAdapter<U> &rhs);
};

template <typename T>
inline bool operator==([[maybe_unused]] const EAllocatorAdapter<T> &lhs,
                       [[maybe_unused]] const EAllocatorAdapter<T> &rhs)
{
    return true;
}

template <typename T>
inline bool operator!=(const EAllocatorAdapter<T> &lhs, const EAllocatorAdapter<T> &rhs)
{
    return !(lhs == rhs);
}

inline EAllocatorAdapter<void> EAllocator::Adapter()
{
    return EAllocatorAdapter<void>(this);
}

}  // namespace ark::es2panda

namespace ark::es2panda {
namespace eallocator_replacer {
using ArenaAllocator = EAllocator;

template <class T>
using ArenaVector = std::vector<T, EAllocatorAdapter<T>>;
template <class T>
using ArenaDeque = std::deque<T, EAllocatorAdapter<T>>;
template <class T, class ArenaContainer = ArenaDeque<T>>
using ArenaStack = std::stack<T, ArenaContainer>;
template <class T, class ArenaContainer = ArenaDeque<T>>
using ArenaQueue = std::queue<T, ArenaContainer>;
template <class T>
using ArenaList = std::list<T, EAllocatorAdapter<T>>;
template <class T>
using ArenaForwardList = std::forward_list<T, EAllocatorAdapter<T>>;
template <class Key, class Compare = std::less<Key>>
using ArenaSet = std::set<Key, Compare, EAllocatorAdapter<Key>>;
template <class Key, class T, class Compare = std::less<Key>>
using ArenaMap = std::map<Key, T, Compare, EAllocatorAdapter<std::pair<const Key, T>>>;
template <class Key, class T, class Compare = std::less<Key>>
using ArenaMultiMap = std::multimap<Key, T, Compare, EAllocatorAdapter<std::pair<const Key, T>>>;
template <class Key, class T, class Hash = std::hash<Key>, class KeyEqual = std::equal_to<Key>>
using ArenaUnorderedMultiMap =
    std::unordered_multimap<Key, T, Hash, KeyEqual, EAllocatorAdapter<std::pair<const Key, T>>>;
template <class Key, class T, class Hash = std::hash<Key>, class KeyEqual = std::equal_to<Key>>
using ArenaUnorderedMap = std::unordered_map<Key, T, Hash, KeyEqual, EAllocatorAdapter<std::pair<const Key, T>>>;
template <class Key1, class Key2, class T>
using ArenaDoubleUnorderedMap =
    ArenaUnorderedMap<Key1, ArenaUnorderedMap<Key2, T, std::hash<Key2>, std::equal_to<Key2>>, std::hash<Key1>,
                      std::equal_to<Key1>>;
template <class Key, class Hash = std::hash<Key>, class KeyEqual = std::equal_to<Key>>
using ArenaUnorderedSet = std::unordered_set<Key, Hash, KeyEqual, EAllocatorAdapter<Key>>;
using ArenaString = std::basic_string<char, std::char_traits<char>, EAllocatorAdapter<char>>;

template <class T>
using SArenaVector = std::vector<T, ark::ArenaAllocatorAdapter<T, false>>;
template <class Key, class T, class Compare = std::less<Key>>
using SArenaMap = std::map<Key, T, Compare, ark::ArenaAllocatorAdapter<std::pair<const Key, T>, false>>;
template <class Key, class T, class Hash = std::hash<Key>, class KeyEqual = std::equal_to<Key>>
using SArenaUnorderedMap =
    std::unordered_map<Key, T, Hash, KeyEqual, ark::ArenaAllocatorAdapter<std::pair<const Key, T>, false>>;
using SArenaString = std::basic_string<char, std::char_traits<char>, ark::ArenaAllocatorAdapter<char>>;

}  // namespace eallocator_replacer

using namespace ark::es2panda::eallocator_replacer;  // NOLINT
}  // namespace ark::es2panda

// NOTE(dkofanov): 'libstdc++' doesn't have allocator-agnostic 'hash<basic_string>' specialization prior to version 13.
// NOLINTNEXTLINE(cert-dcl58-cpp)
namespace std {
template <>
// NOLINTNEXTLINE(altera-struct-pack-align)
struct hash<ark::es2panda::eallocator_replacer::ArenaString> final {
    std::size_t operator()(const ark::es2panda::eallocator_replacer::ArenaString &str) const
    {
        return std::hash<std::string_view> {}(str);
    }
};
}  // namespace std

#endif  // ES2PANDA_UTIL_EHEAP_H
