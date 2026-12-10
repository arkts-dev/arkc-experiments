/**
 * Copyright (c) 2021-2026 Huawei Device Co., Ltd.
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

#include <algorithm>
#include <cstddef>
#include <cstdint>
#include <cstring>
#include <limits>

#include "runtime/include/object_header.h"

#include "libarkbase/utils/utf.h"
#include "libarkbase/utils/hash.h"
#include "libarkbase/utils/span.h"
#include "runtime/arch/memory_helpers.h"
#include "runtime/coretypes/algorithm/safepointed_knuth_morris_pratt.h"
#include "runtime/coretypes/algorithm/naive_index_of.h"
#include "runtime/include/coretypes/array.h"
#include "runtime/include/runtime.h"
#include "runtime/handle_base-inl.h"
#include "runtime/include/panda_vm.h"
#include "runtime/include/coretypes/string.h"
#include "runtime/include/coretypes/line_string.h"
#include "runtime/include/coretypes/string_flatten.h"
#include "runtime/include/coretypes/tree_string.h"
#include "runtime/include/coretypes/sliced_string.h"

namespace ark::coretypes {

template <typename T1, typename T2>
static int32_t CompareStringSpan(Span<T1> &lhsSp, Span<T2> &rhsSp, int32_t count)
{
    for (int32_t i = 0; i < count; ++i) {
        auto left = static_cast<int32_t>(lhsSp[i]);
        auto right = static_cast<int32_t>(rhsSp[i]);
        if (left != right) {
            return left - right;
        }
    }
    return 0;
}

/* static */
String *String::CreateFromMUtf8(const uint8_t *mutf8Data, size_t mutf8Length, uint32_t utf16Length,
                                bool canBeCompressed, const LanguageContext &ctx, PandaVM *vm, bool movable,
                                bool pinned)
{
    return LineString::CreateFromMUtf8(mutf8Data, mutf8Length, utf16Length, canBeCompressed, ctx, vm, movable, pinned);
}

/* static */
String *String::CreateFromMUtf8(const uint8_t *mutf8Data, uint32_t utf16Length, bool canBeCompressed,
                                const LanguageContext &ctx, PandaVM *vm, bool movable, bool pinned)
{
    return LineString::CreateFromMUtf8(mutf8Data, utf16Length, canBeCompressed, ctx, vm, movable, pinned);
}

/* static */
String *String::CreateFromMUtf8(const uint8_t *mutf8Data, uint32_t utf16Length, const LanguageContext &ctx, PandaVM *vm,
                                bool movable, bool pinned)
{
    return LineString::CreateFromMUtf8(mutf8Data, utf16Length, ctx, vm, movable, pinned);
}

/* static */
String *String::CreateFromMUtf8(const uint8_t *mutf8Data, const LanguageContext &ctx, PandaVM *vm, bool movable,
                                bool pinned)
{
    return LineString::CreateFromMUtf8(mutf8Data, ctx, vm, movable, pinned);
}

/* static */
String *String::CreateFromMUtf8(const uint8_t *mutf8Data, uint32_t mutf8Length, uint32_t utf16Length,
                                const LanguageContext &ctx, PandaVM *vm, bool movable, bool pinned)
{
    return LineString::CreateFromMUtf8(mutf8Data, mutf8Length, utf16Length, ctx, vm, movable, pinned);
}

/* static */
String *String::CreateFromUtf8(const uint8_t *utf8Data, uint32_t utf8Length, const LanguageContext &ctx, PandaVM *vm,
                               bool movable, bool pinned)
{
    return LineString::CreateFromUtf8(utf8Data, utf8Length, ctx, vm, movable, pinned);
}

/* static */
String *String::CreateFromUtf16(const uint16_t *utf16Data, uint32_t utf16Length, bool canBeCompressed,
                                const LanguageContext &ctx, PandaVM *vm, bool movable, bool pinned)
{
    return LineString::CreateFromUtf16(utf16Data, utf16Length, canBeCompressed, ctx, vm, movable, pinned);
}

/* static */
String *String::CreateFromUtf16(const uint16_t *utf16Data, uint32_t utf16Length, const LanguageContext &ctx,
                                PandaVM *vm, bool movable, bool pinned)
{
    return LineString::CreateFromUtf16(utf16Data, utf16Length, ctx, vm, movable, pinned);
}

/* static */
String *String::CreateEmptyString(const LanguageContext &ctx, PandaVM *vm)
{
    return LineString::CreateEmptyLineString(ctx, vm);
}

/* static */
String *String::CreateNewStringFromChars(uint32_t offset, uint32_t length, Array *chararray, const LanguageContext &ctx,
                                         PandaVM *vm)
{
    return LineString::CreateNewLineStringFromChars(offset, length, chararray, ctx, vm);
}

/* static */
String *String::CreateNewStringFromBytes(uint32_t offset, uint32_t length, uint32_t highByte, Array *bytearray,
                                         const LanguageContext &ctx, PandaVM *vm)
{
    return LineString::CreateNewLineStringFromBytes(offset, length, highByte, bytearray, ctx, vm);
}

/* static */
String *String::CreateFromString(String *str, const LanguageContext &ctx, PandaVM *vm)
{
    ASSERT(str != nullptr);
    // allocator may trig gc and move str, need to hold it
    auto *thread = ManagedThread::GetCurrent();
    [[maybe_unused]] HandleScope<ObjectHeader *> scope(thread);
    VMHandle<String> strHandle(thread, str);
    ASSERT(strHandle.GetPtr() != nullptr);
    auto *string = String::AllocLineStringObject(thread, strHandle->GetLength(), !strHandle->IsUtf16(), ctx, vm);
    if (string == nullptr) {
        return nullptr;
    }

    // retrive str after gc
    str = strHandle.GetPtr();

    // After memcpy we should have a full barrier, so this writes should happen-before barrier
    TSAN_ANNOTATE_IGNORE_WRITES_BEGIN();
    string->WriteData(str, 0, string->GetLength(), str->GetLength());
    TSAN_ANNOTATE_IGNORE_WRITES_END();
    // String is supposed to be a constant object, so all its data should be visible by all threads
    arch::FullMemoryBarrier();
    return string;
}

Array *String::GetChars(String *src, uint32_t start, uint32_t utf16Length, const LanguageContext &ctx)
{
    // allocator may trig gc and move 'src', need to hold it
    auto thread = ManagedThread::GetCurrent();
    [[maybe_unused]] HandleScope<ObjectHeader *> scope(thread);
    ASSERT(src != nullptr);
    VMHandle<String> strHandle(thread, src);
    auto *klass = Runtime::GetCurrent()->GetClassLinker()->GetExtension(ctx)->GetClassRoot(ClassRoot::ARRAY_U16);
    Array *array = Array::Create(klass, utf16Length);
    if (array == nullptr) {
        return nullptr;
    }

    for (uint32_t i = 0; i < utf16Length; i++) {
        array->Set<uint16_t>(i, strHandle->At(start + i));
    }
    return array;
}

/* static */
String *String::AllocLineStringObject(ManagedThread *thread, size_t length, bool compressed, const LanguageContext &ctx,
                                      PandaVM *vm, bool movable, bool pinned)
{
    ASSERT(vm != nullptr);
    auto *stringClass =
        Runtime::GetCurrent()->GetClassLinker()->GetExtension(ctx)->GetClassRoot(ClassRoot::LINE_STRING);
    size_t size = compressed ? LineString::ComputeSizeMUtf8(length) : LineString::ComputeSizeUtf16(length);
    String *string = movable ? reinterpret_cast<String *>(
                                   // CC-OFFNXT(G.FMT.06-CPP) project code style
                                   vm->GetHeapManager()->AllocateObject(
                                       stringClass, size, DEFAULT_ALIGNMENT, thread,
                                       mem::ObjectAllocatorBase::ObjMemInitPolicy::REQUIRE_INIT, pinned))
                             : reinterpret_cast<String *>(vm->GetHeapManager()->AllocateNonMovableObject(
                                   // CC-OFFNXT(G.FMT.06-CPP) project code style
                                   stringClass, size, DEFAULT_ALIGNMENT, thread,
                                   mem::ObjectAllocatorBase::ObjMemInitPolicy::REQUIRE_INIT));
    if (string != nullptr) {
        // After setting length we should have a full barrier, so this write should happens-before barrier
        TSAN_ANNOTATE_IGNORE_WRITES_BEGIN();
        string->InitLengthAndFlags(length, compressed);
        string->SetMixHashcode(0);
        TSAN_ANNOTATE_IGNORE_WRITES_END();
        // Witout full memory barrier it is possible that architectures with weak memory order can try fetching string
        // legth before it's set
        arch::FullMemoryBarrier();
    }
    return string;
}

/* static */
String *String::FastSubUtf8String(String *src, uint32_t start, uint32_t length, const LanguageContext &ctx)
{
    PandaVM *vm = Runtime::GetCurrent()->GetPandaVM();
    auto *thread = ManagedThread::GetCurrent();
    VMHandle<String> srcHandle(thread, src);

    // 1. alloc dest line string
    auto *lineStr = String::AllocLineStringObject(thread, length, true, ctx, vm);
    if (lineStr == nullptr) {
        return nullptr;
    }
    VMHandle<String> lineStrHandle(thread, lineStr);

    // 2. flatten src string
    FlatStringInfo srcFlat = FlatStringInfo::FlattenAllString(srcHandle, ctx);

    // 3. copy it
    Span<uint8_t> dest(lineStrHandle->GetDataUtf8Writable(), length);
    // NOLINTNEXTLINE(cppcoreguidelines-pro-bounds-pointer-arithmetic)
    Span<const uint8_t> source(srcFlat.GetDataUtf8() + start, length);
    String::MemCopyChars(dest, length, source, length);
    return lineStrHandle.GetPtr();
}

/* static */
String *String::FastSubUtf16String(String *src, uint32_t start, uint32_t length, const LanguageContext &ctx)
{
    // 1. judge can compressed or not
    auto *thread = ManagedThread::GetCurrent();
    VMHandle<String> srcHandle(thread, src);
    FlatStringInfo srcFlat = FlatStringInfo::FlattenAllString(srcHandle, ctx);
    // NOLINTNEXTLINE(cppcoreguidelines-pro-bounds-pointer-arithmetic)
    bool canBeCompressed = String::CanBeCompressed(srcFlat.GetDataUtf16() + start, length);

    // 2. alloc dest line string
    PandaVM *vm = Runtime::GetCurrent()->GetPandaVM();
    auto *lineStr = String::AllocLineStringObject(thread, length, canBeCompressed, ctx, vm);
    if (lineStr == nullptr) {
        return nullptr;
    }
    VMHandle<String> lineStrHandle(thread, lineStr);

    // maybe happen GC,so get srcFlat again
    srcFlat = FlatStringInfo::FlattenAllString(srcHandle, ctx);

    if (canBeCompressed) {
        // NOLINTNEXTLINE(cppcoreguidelines-pro-bounds-pointer-arithmetic)
        String::CopyChars(lineStrHandle->GetDataUtf8Writable(), srcFlat.GetDataUtf16() + start, length);
    } else {
        uint32_t len = length * (sizeof(uint16_t) / sizeof(uint8_t));
        Span<uint16_t> dest(lineStrHandle->GetDataUtf16Writable(), length);
        // NOLINTNEXTLINE(cppcoreguidelines-pro-bounds-pointer-arithmetic)
        Span<const uint16_t> source(srcFlat.GetDataUtf16() + start, length);
        String::MemCopyChars(dest, len, source, len);
    }
    return lineStrHandle.GetPtr();
}

/* static */
String *String::FastSubString(String *src, uint32_t start, uint32_t length, const LanguageContext &ctx, PandaVM *vm)
{
    if (!(Runtime::GetOptions().IsUseAllStrings())) {
        return LineString::FastSubLineString(String::Cast(src), start, length, ctx, vm);
    }

    ASSERT(src != nullptr);
    ASSERT((start + length) <= src->GetLength());
    auto *thread = ManagedThread::GetCurrent();
    [[maybe_unused]] HandleScope<ObjectHeader *> scope(thread);

    if (length == 0) {
        return reinterpret_cast<String *>(LineString::CreateEmptyLineString(ctx, vm));
    }

    if (start == 0 && length == src->GetLength()) {
        return src;
    }

    // no need to make sliced string if too short
    if (length < SlicedString::MIN_SLICED_STRING_LENGTH) {
        if (src->IsUtf8()) {
            return FastSubUtf8String(src, start, length, ctx);
        }
        return FastSubUtf16String(src, start, length, ctx);
    }

    VMHandle<String> srcHandle(thread, src);
    // src is utf16 , substr if all ASCII chars , no need to slice it
    if (src->IsUtf16()) {
        FlatStringInfo srcFlat = FlatStringInfo::FlattenAllString(srcHandle, ctx);
        // NOLINTNEXTLINE(cppcoreguidelines-pro-bounds-pointer-arithmetic)
        bool canBeCompressed = String::CanBeCompressed(srcFlat.GetDataUtf16() + start, length);
        if (canBeCompressed) {
            auto *lineStr = AllocLineStringObject(thread, length, canBeCompressed, ctx, vm);
            if (lineStr == nullptr) {
                return nullptr;
            }
            VMHandle<String> lineStrHandle(thread, lineStr);

            // maybe happen gc , get srcFlat again
            srcFlat = FlatStringInfo::FlattenAllString(srcHandle, ctx);
            // NOLINTNEXTLINE(cppcoreguidelines-pro-bounds-pointer-arithmetic)
            String::CopyChars(lineStrHandle->GetDataUtf8Writable(), srcFlat.GetDataUtf16() + start, length);
            return lineStrHandle.GetPtr();
        }
    }
    return GetSlicedString(srcHandle.GetPtr(), start, length, ctx, vm);
}

String *String::ConcatLineStringCompressed(VMHandle<String> &str1Handle, VMHandle<String> &str2Handle,
                                           const LanguageContext &ctx, PandaVM *vm)
{
    uint32_t length1 = str1Handle->GetLength();
    uint32_t length2 = str2Handle->GetLength();
    uint32_t newLength = length1 + length2;
    auto newString = String::AllocLineStringObject(ManagedThread::GetCurrent(), newLength, true, ctx, vm);
    if (UNLIKELY(newString == nullptr)) {
        return nullptr;
    }
    VMHandle<String> newStringHandle(ManagedThread::GetCurrent(), newString);

    // After copying we should have a full barrier, so this writes should happen-before barrier
    TSAN_ANNOTATE_IGNORE_WRITES_BEGIN();
    PandaVector<uint8_t> tree8Buf1;
    PandaVector<uint8_t> tree8Buf2;
    // copy left part
    Span<uint8_t> sp(newStringHandle->GetDataUtf8Writable(), newLength);
    Span<const uint8_t> src1(
        str1Handle->IsTreeString() ? str1Handle->GetTreeStringDataUtf8(tree8Buf1) : str1Handle->GetDataUtf8(), length1);
    String::MemCopyChars(sp, newLength, src1, length1);

    // copy right part
    sp = sp.SubSpan(length1);
    Span<const uint8_t> src2(
        str2Handle->IsTreeString() ? str2Handle->GetTreeStringDataUtf8(tree8Buf2) : str2Handle->GetDataUtf8(), length2);
    String::MemCopyChars(sp, length2, src2, length2);
    TSAN_ANNOTATE_IGNORE_WRITES_END();
    // String is supposed to be a constant object, so all its data should be visible by all threads
    arch::FullMemoryBarrier();
    return newStringHandle.GetPtr();
}

String *String::ConcatLineStringUnCompressed(VMHandle<String> &str1Handle, VMHandle<String> &str2Handle,
                                             const LanguageContext &ctx, PandaVM *vm)
{
    uint32_t length1 = str1Handle->GetLength();
    uint32_t length2 = str2Handle->GetLength();
    uint32_t newLength = length1 + length2;

    auto newString = String::AllocLineStringObject(ManagedThread::GetCurrent(), newLength, false, ctx, vm);
    if (UNLIKELY(newString == nullptr)) {
        return nullptr;
    }
    VMHandle<String> newStringHandle(ManagedThread::GetCurrent(), newString);
    // After copying we should have a full barrier, so this writes should happen-before barrier
    TSAN_ANNOTATE_IGNORE_WRITES_BEGIN();

    // copy left part
    PandaVector<uint8_t> tree8Buf1;
    PandaVector<uint16_t> tree16Buf1;
    Span<uint16_t> sp(newStringHandle->GetDataUtf16Writable(), newLength);
    if (str1Handle->IsUtf8()) {
        String::CopyChars(sp.data(),
                          str1Handle->IsTreeString() ? str1Handle->GetTreeStringDataUtf8(tree8Buf1)
                                                     : str1Handle->GetDataUtf8(),
                          length1);
    } else {
        Span<const uint16_t> src1(str1Handle->IsTreeString() ? str1Handle->GetTreeStringDataUtf16(tree16Buf1)
                                                             : str1Handle->GetDataUtf16(),
                                  length1);
        String::MemCopyChars(sp, newLength << 1U, src1, length1 << 1U);
    }
    // copy right part
    PandaVector<uint8_t> tree8Buf2;
    PandaVector<uint16_t> tree16Buf2;
    sp = sp.SubSpan(length1);
    if (str2Handle->IsUtf8()) {
        String::CopyChars(sp.data(),
                          str2Handle->IsTreeString() ? str2Handle->GetTreeStringDataUtf8(tree8Buf2)
                                                     : str2Handle->GetDataUtf8(),
                          length2);
    } else {
        Span<const uint16_t> src2(str2Handle->IsTreeString() ? str2Handle->GetTreeStringDataUtf16(tree16Buf2)
                                                             : str2Handle->GetDataUtf16(),
                                  length2);
        String::MemCopyChars(sp, length2 << 1U, src2, length2 << 1U);
    }

    TSAN_ANNOTATE_IGNORE_WRITES_END();
    // String is supposed to be a constant object, so all its data should be visible by all threads
    arch::FullMemoryBarrier();
    return newStringHandle.GetPtr();
}

/* static */
String *String::Concat(String *str1, String *str2, const LanguageContext &ctx, PandaVM *vm)
{
    if (!(Runtime::GetOptions().IsUseAllStrings())) {
        return LineString::Concat(String::Cast(str1), String::Cast(str2), ctx, vm);
    }

    ASSERT(str1 != nullptr);
    ASSERT(str2 != nullptr);
    // allocator may trig gc and move src, need to hold it
    auto *thread = ManagedThread::GetCurrent();
    [[maybe_unused]] HandleScope<ObjectHeader *> scope(thread);
    VMHandle<String> str1Handle(thread, str1);
    VMHandle<String> str2Handle(thread, str2);

    uint32_t length1 = str1Handle->GetLength();
    uint32_t length2 = str2Handle->GetLength();
    uint32_t newLength = length1 + length2;
    if (newLength == 0) {
        return reinterpret_cast<String *>(LineString::CreateEmptyLineString(ctx, vm));
    }
    if (length1 == 0) {
        return str2Handle.GetPtr();
    }
    if (length2 == 0) {
        return str1Handle.GetPtr();
    }

    // concat with tree string if too long
    bool compressed = String::GetCompressedStringsEnabled() && (str1Handle->IsUtf8()) && (str2Handle->IsUtf8());
    if (newLength >= TreeString::MIN_TREE_STRING_LENGTH) {
        return CreateTreeString(thread, str1Handle, str2Handle, newLength, compressed, ctx, vm);
    }

    // concat with line string if short
    ASSERT(str1Handle->IsLineString());
    ASSERT(str2Handle->IsLineString());
    return compressed ? ConcatLineStringCompressed(str1Handle, str2Handle, ctx, vm)
                      : ConcatLineStringUnCompressed(str1Handle, str2Handle, ctx, vm);
}

/* static */
String *String::GetSlicedString(String *src, uint32_t start, uint32_t length, const LanguageContext &ctx, PandaVM *vm,
                                bool movable, bool pinned)
{
    ASSERT((start + length) <= src->GetLength());
    VMHandle<String> srcHandle(ManagedThread::GetCurrent(), src);

    auto baseStr = String::AllocSlicedStringObject(ctx, vm, movable, pinned);
    if (baseStr == nullptr) {
        return nullptr;
    }
    VMHandle<String> baseStrHandle(ManagedThread::GetCurrent(), baseStr);

    FlatStringInfo srcFlat = FlatStringInfo::FlattenAllString(srcHandle, ctx);
    auto slicedStr = SlicedString::Cast(baseStrHandle.GetPtr());
    slicedStr->InitLengthAndFlags(length, srcFlat.GetString()->IsMUtf8());
    slicedStr->SetMixHashcode(0);

    slicedStr->SetParent(srcFlat.GetString());
    slicedStr->SetStartIndex(start + srcFlat.GetStartIndex());
    return slicedStr;
}

String *String::AllocSlicedStringObject(const LanguageContext &ctx, PandaVM *vm, bool movable, bool pinned)
{
    ASSERT(vm != nullptr);
    auto *thread = ManagedThread::GetCurrent();
    auto *slicedStrCls =
        Runtime::GetCurrent()->GetClassLinker()->GetExtension(ctx)->GetClassRoot(ClassRoot::SLICED_STRING);
    size_t size = SlicedString::SIZE;
    String *slicedStr = nullptr;
    if (movable) {
        slicedStr = reinterpret_cast<String *>(
            vm->GetHeapManager()->AllocateObject(slicedStrCls, size, DEFAULT_ALIGNMENT, thread,
                                                 mem::ObjectAllocatorBase::ObjMemInitPolicy::REQUIRE_INIT, pinned));
    } else {
        slicedStr = reinterpret_cast<String *>(vm->GetHeapManager()->AllocateNonMovableObject(
            slicedStrCls, size, DEFAULT_ALIGNMENT, thread, mem::ObjectAllocatorBase::ObjMemInitPolicy::REQUIRE_INIT));
    }
    if (LIKELY(slicedStr != nullptr)) {
        slicedStr->SetMixHashcode(0);
    }
    return slicedStr;
}

/**
 * @brief Alloc a TreeString
 * @return The TreeString created
 */
String *String::AllocTreeStringObject(ManagedThread *thread, const LanguageContext &ctx, PandaVM *vm, bool movable,
                                      bool pinned)
{
    ASSERT(vm != nullptr);
    auto *treeStrCls = Runtime::GetCurrent()->GetClassLinker()->GetExtension(ctx)->GetClassRoot(ClassRoot::TREE_STRING);
    size_t size = TreeString::SIZE;
    String *treeStr = nullptr;
    if (movable) {
        treeStr = reinterpret_cast<String *>(
            vm->GetHeapManager()->AllocateObject(treeStrCls, size, DEFAULT_ALIGNMENT, thread,
                                                 mem::ObjectAllocatorBase::ObjMemInitPolicy::REQUIRE_INIT, pinned));
    } else {
        treeStr = reinterpret_cast<String *>(vm->GetHeapManager()->AllocateNonMovableObject(
            treeStrCls, size, DEFAULT_ALIGNMENT, thread, mem::ObjectAllocatorBase::ObjMemInitPolicy::REQUIRE_INIT));
    }
    if (LIKELY(treeStr != nullptr)) {
        treeStr->SetMixHashcode(0);
    }
    return treeStr;
}

String *String::CreateTreeString(ManagedThread *thread, VMHandle<String> &leftHandle, VMHandle<String> &rightHandle,
                                 uint32_t length, bool compressed, const LanguageContext &ctx, PandaVM *vm,
                                 bool movable, bool pinned)
{
    auto *baseStr = String::AllocTreeStringObject(thread, ctx, vm, movable, pinned);
    if (baseStr == nullptr) {
        return nullptr;
    }
    auto *treeStr = TreeString::Cast(baseStr);

    // After copying we should have a full barrier, so this writes should happen-before barrier
    TSAN_ANNOTATE_IGNORE_WRITES_BEGIN();

    treeStr->InitLengthAndFlags(length, compressed);
    treeStr->SetMixHashcode(0);

    treeStr->SetLeftSubString(thread, leftHandle.GetPtr());
    treeStr->SetRightSubString(thread, rightHandle.GetPtr());

    TSAN_ANNOTATE_IGNORE_WRITES_END();
    // String is supposed to be a constant object, so all its data should be visible by all threads
    arch::FullMemoryBarrier();
    return treeStr;
}

template <typename Str>  // CC-OFFNXT(G.NAM.03-CPP) false positive, this is a function
int32_t GetIndexOf(Str &subj, Str &pattern, ManagedThread *mThread, int pos)
{
    ASSERT(subj.GetLength() >= pattern.GetLength());
    auto max = static_cast<int32_t>(subj.GetLength() - pattern.GetLength());
    ASSERT(pos >= 0 && max >= pos);
    return pattern.GetLength() < String::KMP_MIN_PATTERN_LENGTH || max == pos
               ? algo::NaiveIndexOf(subj, pattern, mThread, pos, max)
               : algo::KmpIndexOf(subj, pattern, mThread, pos);
}

template <typename Str>  // CC-OFFNXT(G.NAM.03-CPP) false positive, this is a function
int32_t GetLastIndexOf(Str &subj, Str &pattern, ManagedThread *mThread, int pos)
{
    ASSERT(pos >= 0 && subj.GetLength() >= pos + pattern.GetLength() &&
           (subj.GetLength() != pattern.GetLength() || pos == 0));
    return pattern.GetLength() < String::KMP_MIN_PATTERN_LENGTH || pos == 0
               ? algo::NaiveLastIndexOf(subj, pattern, mThread, pos)
               : algo::KmpLastIndexOf(subj, pattern, mThread, pos);
}

int32_t String::IndexOf(String *pattern, const LanguageContext &ctx, int32_t pos)
{
    auto subjCount = static_cast<int32_t>(this->GetLength());
    auto patternCount = static_cast<int32_t>(pattern->GetLength());

    pos = std::max(pos, 0);
    if (patternCount == 0) {
        return std::min(subjCount, pos);
    }

    int32_t max = subjCount - patternCount;
    if (max < pos) {
        return -1;
    }

    auto *thread = ManagedThread::GetCurrent();
    if (this->IsLineString() && pattern->IsLineString()) {
        return GetIndexOf(*this, *pattern, thread, pos);
    }

    [[maybe_unused]] HandleScope<ObjectHeader *> scope(thread);
    VMHandle<coretypes::String> receiver(thread, this);
    VMHandle<coretypes::String> search(thread, pattern);
    return String::IndexOf(receiver, search, ctx, thread, pos);
}

int32_t String::LastIndexOf(String *pattern, const LanguageContext &ctx, int32_t pos)
{
    auto subjCount = static_cast<int32_t>(this->GetLength());
    auto patternCount = static_cast<int32_t>(pattern->GetLength());

    int32_t max = subjCount - patternCount;
    pos = std::min(pos, max);
    if (pos < 0) {
        return -1;
    }

    if (patternCount == 0) {
        return pos;
    }

    auto *thread = ManagedThread::GetCurrent();
    if (this->IsLineString() && pattern->IsLineString()) {
        return GetLastIndexOf(*this, *pattern, thread, pos);
    }

    [[maybe_unused]] HandleScope<ObjectHeader *> scope(thread);
    VMHandle<coretypes::String> receiver(thread, this);
    VMHandle<coretypes::String> search(thread, pattern);
    return String::LastIndexOf(receiver, search, ctx, thread, pos);
}

/* static */
int32_t String::IndexOf(VMHandle<String> &receiver, VMHandle<String> &search, const LanguageContext &ctx,
                        ManagedThread *mThread, int pos)
{
    auto *lhstring = receiver.GetPtr();
    auto *rhstring = search.GetPtr();
    if (lhstring == nullptr || rhstring == nullptr) {
        return -1;
    }

    ASSERT(mThread == ManagedThread::GetCurrent());
    [[maybe_unused]] HandleScope<ObjectHeader *> scope(mThread);
    FlatStringInfo lhs = FlatStringInfo::FlattenAllString(receiver, ctx);
    VMHandle<String> string(mThread, lhs.GetString());
    FlatStringInfo rhs = FlatStringInfo::FlattenAllString(search, ctx);
    lhs.SetString(string.GetPtr());

    return GetIndexOf(lhs, rhs, mThread, pos);
}

/* static */
int32_t String::LastIndexOf(VMHandle<String> &receiver, VMHandle<String> &search, const LanguageContext &ctx,
                            ManagedThread *mThread, int pos)
{
    auto *lhstring = receiver.GetPtr();
    auto *rhstring = search.GetPtr();
    if (lhstring == nullptr || rhstring == nullptr) {
        return -1;
    }

    ASSERT(mThread == ManagedThread::GetCurrent());
    [[maybe_unused]] HandleScope<ObjectHeader *> scope(mThread);
    FlatStringInfo lhs = FlatStringInfo::FlattenAllString(receiver, ctx);
    VMHandle<String> string(mThread, lhs.GetString());
    FlatStringInfo rhs = FlatStringInfo::FlattenAllString(search, ctx);
    lhs.SetString(string.GetPtr());

    return GetLastIndexOf(lhs, rhs, mThread, pos);
}

/* static */
int32_t String::Compare(VMHandle<String> &left, VMHandle<String> &right, const LanguageContext &ctx)
{
    if (left.GetPtr() == right.GetPtr()) {
        return 0;
    }

    static constexpr bool withNativeMemory = true;
    FlatStringInfo lflat = FlatStringInfo::FlattenAllString(left, ctx, withNativeMemory);
    FlatStringInfo rflat = FlatStringInfo::FlattenAllString(right, ctx, withNativeMemory);

    int32_t lCount = static_cast<int32_t>(lflat.GetLength());  // NOLINT(modernize-use-auto)
    int32_t rCount = static_cast<int32_t>(rflat.GetLength());  // NOLINT(modernize-use-auto)

    int32_t countDiff = lCount - rCount;
    int32_t minCount = (countDiff < 0) ? lCount : rCount;

    if (lflat.IsUtf8()) {
        // left utf8 , right utf8
        if (right.GetPtr()->IsMUtf8()) {
            Span<const uint8_t> lspan(lflat.GetDataUtf8(), lCount);
            Span<const uint8_t> rspan(rflat.GetDataUtf8(), rCount);
            int32_t charDiff = CompareStringSpan(lspan, rspan, minCount);
            if (charDiff != 0) {
                return charDiff;
            }

            // left utf8 , right utf16
        } else {
            Span<const uint8_t> lspan(lflat.GetDataUtf8(), lCount);
            Span<const uint16_t> rspan(rflat.GetDataUtf16(), rCount);
            int32_t charDiff = CompareStringSpan(lspan, rspan, minCount);
            if (charDiff != 0) {
                return charDiff;
            }
        }
    } else {
        // left utf16 , right utf16
        if (right.GetPtr()->IsUtf16()) {
            Span<const uint16_t> lspan(lflat.GetDataUtf16(), lCount);
            Span<const uint16_t> rspan(rflat.GetDataUtf16(), rCount);
            int32_t charDiff = CompareStringSpan(lspan, rspan, minCount);
            if (charDiff != 0) {
                return charDiff;
            }
            // left utf16 , right utf8
        } else {
            Span<const uint16_t> lspan(lflat.GetDataUtf16(), lCount);
            Span<const uint8_t> rspan(rflat.GetDataUtf8(), rCount);
            int32_t charDiff = CompareStringSpan(lspan, rspan, minCount);
            if (charDiff != 0) {
                return charDiff;
            }
        }
    }
    return countDiff;
}

int32_t String::Compare(String *rstr, const LanguageContext &ctx)
{
    if (this == rstr) {
        return 0;
    }

    auto thread = ManagedThread::GetCurrent();
    [[maybe_unused]] HandleScope<ObjectHeader *> scope(thread);
    VMHandle<String> leftHandle(thread, this);
    VMHandle<String> rightHandle(thread, rstr);

    return Compare(leftHandle, rightHandle, ctx);
}

/* static */
bool String::CanBeCompressedUtf16(const uint16_t *utf16Data, uint32_t utf16Length, uint16_t non)
{
    bool isCompressed = true;
    Span<const uint16_t> data(utf16Data, utf16Length);
    for (uint32_t i = 0; i < utf16Length; i++) {
        if (!String::IsASCIICharacter(data[i]) && data[i] != non) {
            isCompressed = false;
            break;
        }
    }
    return isCompressed;
}

/* static */
bool String::CanBeCompressedMUtf8(const uint8_t *mutf8Data, uint32_t mutf8Length, uint16_t non)
{
    bool isCompressed = true;
    Span<const uint8_t> data(mutf8Data, mutf8Length);
    for (uint32_t i = 0; i < mutf8Length; i++) {
        if (!String::IsASCIICharacter(data[i]) && data[i] != non) {
            isCompressed = false;
            break;
        }
    }
    return isCompressed;
}

String *String::DoReplace(String *src, uint16_t oldC, uint16_t newC, const LanguageContext &ctx, PandaVM *vm)
{
    ASSERT(src != nullptr);
    auto length = static_cast<int32_t>(src->GetLength());
    bool canBeCompressed = String::IsASCIICharacter(newC);

    // allocator may trig gc and move src, need to hold it
    auto thread = ManagedThread::GetCurrent();
    [[maybe_unused]] HandleScope<ObjectHeader *> scope(thread);
    VMHandle<String> srcHandle(thread, src);
    FlatStringInfo srcFlat = FlatStringInfo::FlattenAllString(srcHandle, ctx);
    if (srcFlat.IsUtf16()) {
        const uint16_t *flatData16 = srcFlat.GetDataUtf16();
        ASSERT(flatData16 != nullptr);
        canBeCompressed = canBeCompressed && CanBeCompressedUtf16(flatData16, length, oldC);
    } else {
        const uint8_t *flatData8 = srcFlat.GetDataUtf8();
        ASSERT(flatData8 != nullptr);
        canBeCompressed = canBeCompressed && CanBeCompressedMUtf8(flatData8, length, oldC);
    }

    auto *string = String::AllocLineStringObject(thread, length, canBeCompressed, ctx, vm);
    if (string == nullptr) {
        return nullptr;
    }

    ASSERT(string->GetHashcode() == 0);

    // After replacing we should have a full barrier, so this writes should happen-before barrier
    TSAN_ANNOTATE_IGNORE_WRITES_BEGIN();
    if (srcFlat.IsUtf16()) {
        if (canBeCompressed) {
            auto replace = [oldC, newC](uint16_t c) { return static_cast<uint8_t>((oldC != c) ? c : newC); };
            // NOLINTNEXTLINE(cppcoreguidelines-pro-bounds-pointer-arithmetic)
            std::transform(srcFlat.GetDataUtf16(), srcFlat.GetDataUtf16() + length, string->GetDataUtf8Writable(),
                           replace);
        } else {
            auto replace = [oldC, newC](uint16_t c) { return (oldC != c) ? c : newC; };
            // NOLINTNEXTLINE(cppcoreguidelines-pro-bounds-pointer-arithmetic)
            std::transform(srcFlat.GetDataUtf16(), srcFlat.GetDataUtf16() + length, string->GetDataUtf16Writable(),
                           replace);
        }
    } else {
        if (canBeCompressed) {
            auto replace = [oldC, newC](uint16_t c) { return static_cast<uint8_t>((oldC != c) ? c : newC); };
            // NOLINTNEXTLINE(cppcoreguidelines-pro-bounds-pointer-arithmetic)
            std::transform(srcFlat.GetDataUtf8(), srcFlat.GetDataUtf8() + length, string->GetDataUtf8Writable(),
                           replace);
        } else {
            auto replace = [oldC, newC](uint16_t c) { return (oldC != c) ? c : newC; };
            // NOLINTNEXTLINE(cppcoreguidelines-pro-bounds-pointer-arithmetic)
            std::transform(srcFlat.GetDataUtf8(), srcFlat.GetDataUtf8() + length, string->GetDataUtf16Writable(),
                           replace);
        }
    }
    TSAN_ANNOTATE_IGNORE_WRITES_END();
    // String is supposed to be a constant object, so all its data should be visible by all threads
    arch::FullMemoryBarrier();
    return string;
}

// static
bool String::CanBeCompressedMUtf8(const uint8_t *mutf8Data)
{
    return utf::IsMUtf8OnlySingleBytes(mutf8Data);
}

bool String::StringsAreEqualMUtf8(String *str1, const uint8_t *mutf8Data, uint32_t utf16Length)
{
    ASSERT(utf16Length == utf::MUtf8ToUtf16Size(mutf8Data));
    if (str1->GetLength() != utf16Length) {
        return false;
    }
    bool canBeCompressed = CanBeCompressedMUtf8(mutf8Data);
    return StringsAreEqualMUtf8(str1, mutf8Data, utf16Length, canBeCompressed);
}

/* static */
bool String::IsMutf8EqualsUtf16(const uint8_t *utf8Data, const uint16_t *utf16Data, uint32_t utf16DataLength)
{
    auto allocator = Runtime::GetCurrent()->GetInternalAllocator();
    auto tmpBuffer = allocator->AllocArray<uint16_t>(utf16DataLength);
    utf::ConvertMUtf8ToUtf16(utf8Data, utf::Mutf8Size(utf8Data), tmpBuffer);
    Span<const uint16_t> data1(tmpBuffer, utf16DataLength);
    Span<const uint16_t> data2(utf16Data, utf16DataLength);
    bool result = String::StringsAreEquals(data1, data2);
    allocator->Delete(tmpBuffer);
    return result;
}

/* static */
bool String::StringsAreEqualMUtf8(String *str1, const uint8_t *mutf8Data, uint32_t utf16Length, bool canBeCompressed)
{
    bool result = true;
    if (str1->GetLength() != utf16Length) {
        result = false;
    } else {
        bool str1CanBeCompressed = !str1->IsUtf16();
        bool data2CanBeCompressed = canBeCompressed;
        if (str1CanBeCompressed != data2CanBeCompressed) {
            return false;
        }
        ASSERT(str1CanBeCompressed == data2CanBeCompressed);
        if (str1CanBeCompressed) {
            std::vector<uint8_t> bufStr1Utf8;
            int32_t str1Count = static_cast<int32_t>(str1->GetLength());  // NOLINT(modernize-use-auto)
            const uint8_t *str1Utf8DataFlat = GetDataFlat<uint8_t>(str1, bufStr1Utf8);
            Span<const uint8_t> data1(str1Utf8DataFlat, str1Count);
            Span<const uint8_t> data2(mutf8Data, utf16Length);
            result = String::StringsAreEquals(data1, data2);
        } else {
            std::vector<uint16_t> bufStr1Utf16;
            const uint16_t *str1Utf16DataFlat = GetDataFlat<uint16_t>(str1, bufStr1Utf16);
            result = IsMutf8EqualsUtf16(mutf8Data, str1Utf16DataFlat, str1->GetLength());
        }
    }
    return result;
}

uint32_t String::ComputeHashcode() const
{
#if defined(PANDA_32_BIT_MANAGED_POINTER)
    return ComputeRawHashcode32bits();
#else
    auto [hash, isInteger] = ComputeRawHashcode();
    return MixHashcode(hash, isInteger);
#endif
}

#if defined(PANDA_32_BIT_MANAGED_POINTER)
uint32_t String::ComputeRawHashcode32bits() const
{
    uint32_t length = GetLength();
    if (length == 0) {
        return 0;
    }

    if (IsUtf8()) {
        std::vector<uint8_t> buf;
        const uint8_t *data = GetDataFlat<uint8_t>(this, buf);
        // String can not convert to integer number, using normal hashcode computing algorithm.
        return ComputeStringHash(data, length, 0);
    }
    std::vector<uint16_t> buf;
    const uint16_t *data = GetDataFlat<uint16_t>(this, buf);
    // If rawSeed has certain value, and second string uses UTF16 encoding,
    // then merged string can not be small integer number.
    return ComputeStringHash(data, length, 0);
}
#else

std::pair<uint32_t, bool> String::ComputeRawHashcode() const
{
    uint32_t hash = 0;
    uint32_t length = GetLength();
    if (length == 0) {
        return {hash, false};
    }

    if (IsUtf8()) {
        std::vector<uint8_t> buf;
        const uint8_t *data = GetDataFlat<uint8_t>(this, buf);
        // String using UTF8 encoding, and length smaller than 10, try to compute integer hash.
        if (length < MAX_ELEMENT_INDEX_LEN && this->HashIntegerString(data, length, &hash, 0)) {
            return {hash, true};
        }
        // String can not convert to integer number, using normal hashcode computing algorithm.
        hash = ComputeStringHash(data, length, 0);
        return {hash, false};
    } else {
        std::vector<uint16_t> buf;
        const uint16_t *data = GetDataFlat<uint16_t>(this, buf);
        // If rawSeed has certain value, and second string uses UTF16 encoding,
        // then merged string can not be small integer number.
        hash = ComputeStringHash(data, length, 0);
        return {hash, false};
    }
}

template <typename T>
static bool IsDecimalDigitChar(const T c)
{
    return (c >= '0' && c <= '9');
}

static bool ComputeIntegerHash(uint32_t *num, uint8_t c)
{
    if (!IsDecimalDigitChar(c)) {
        return false;
    }
    int charDate = c - '0';
    *num = (*num) * 10 + charDate;  // 10: decimal factor
    return true;
}

template <typename T>
bool String::HashIntegerString(const T *data, size_t size, uint32_t *hash, uint32_t hashSeed)
{
    if (hashSeed == 0) {
        if (IsDecimalDigitChar(data[0]) && data[0] != '0') {
            uint32_t num = data[0] - '0';
            uint32_t i = 1;
            do {
                // NOLINTNEXTLINE(C_RULE_ID_FUNCTION_NESTING_LEVEL)
                // CC-OFFNXT(G.FUN.01-CPP) solid logic
                if (i == size) {
                    // compute mix hash
                    if (num <= MAX_INTEGER_HASH_NUMBER) {
                        *hash = MixHashcode(num, IS_INTEGER);
                        return true;
                    }
                    return false;
                }
            } while (ComputeIntegerHash(&num, data[i++]));
        }
        if (size == 1 && (data[0] == '0')) {
            *hash = MixHashcode(0, IS_INTEGER);
            return true;
        }
    } else {
        if (IsDecimalDigitChar(data[0])) {
            uint32_t num = hashSeed * 10 + (data[0] - '0');  // 10: decimal factor
            uint32_t i = 1;
            do {
                // NOLINTNEXTLINE(C_RULE_ID_FUNCTION_NESTING_LEVEL)
                // CC-OFFNXT(G.FUN.01-CPP) solid logic
                if (i == size) {
                    // compute mix hash
                    if (num <= MAX_INTEGER_HASH_NUMBER) {
                        *hash = MixHashcode(num, IS_INTEGER);
                        return true;
                    }
                    return false;
                }
            } while (ComputeIntegerHash(&num, data[i++]));
        }
    }
    return false;
}
#endif

bool String::StringsAreEqualDiffUtfEncoding(String *left, String *right)
{
    std::vector<uint16_t> bufLeftUft16;
    std::vector<uint16_t> bufRightUft16;
    std::vector<uint8_t> bufLeftUft8;
    std::vector<uint8_t> bufRightUft8;
    int32_t lhsCount = static_cast<int32_t>(left->GetLength());
    int32_t rhsCount = static_cast<int32_t>(right->GetLength());
    if (!left->IsUtf16() && !right->IsUtf16()) {
        const uint8_t *data1 = GetDataFlat<uint8_t>(left, bufLeftUft8);
        const uint8_t *data2 = GetDataFlat<uint8_t>(right, bufRightUft8);
        Span<const uint8_t> lhsSp(data1, lhsCount);
        Span<const uint8_t> rhsSp(data2, rhsCount);
        return String::StringsAreEquals(lhsSp, rhsSp);
    }
    if (!left->IsUtf16()) {
        const uint8_t *data1 = GetDataFlat<uint8_t>(left, bufLeftUft8);
        const uint16_t *data2 = GetDataFlat<uint16_t>(right, bufRightUft16);
        Span<const uint8_t> lhsSp(data1, lhsCount);
        Span<const uint16_t> rhsSp(data2, rhsCount);
        return String::StringsAreEquals(lhsSp, rhsSp);
    }
    if (!right->IsUtf16()) {
        const uint16_t *data1 = GetDataFlat<uint16_t>(left, bufLeftUft16);
        const uint8_t *data2 = GetDataFlat<uint8_t>(right, bufRightUft8);
        Span<const uint16_t> lhsSp(data1, lhsCount);
        Span<const uint8_t> rhsSp(data2, rhsCount);
        return String::StringsAreEquals(lhsSp, rhsSp);
    }
    const uint16_t *data1 = GetDataFlat<uint16_t>(left, bufLeftUft16);
    const uint16_t *data2 = GetDataFlat<uint16_t>(right, bufRightUft16);
    Span<const uint16_t> lhsSp(data1, lhsCount);
    Span<const uint16_t> rhsSp(data2, rhsCount);
    return StringsAreEquals(lhsSp, rhsSp);
}

bool String::StringsAreEqual(String *str1, String *str2)
{
    ASSERT(str1 != nullptr);
    ASSERT(str2 != nullptr);
    if (str1 == str2) {
        return true;
    }
    uint32_t str1Len = str1->GetLength();
    if (str1Len != str2->GetLength()) {
        return false;
    }
    if (str1Len == 0) {
        return true;
    }

    uint32_t str1Hash;
    uint32_t str2Hash;
    if (str1->TryGetHashCode(&str1Hash) && str2->TryGetHashCode(&str2Hash)) {
        if (str1Hash != str2Hash) {
            return false;
        }
    }
    return StringsAreEqualDiffUtfEncoding(str1, str2);
}

bool String::StringsAreEqualUtf16(String *str1, const uint16_t *utf16Data, uint32_t utf16Len)
{
    uint32_t length = str1->GetLength();
    if (length != utf16Len) {
        return false;
    }
    if (str1->IsUtf8()) {
        std::vector<uint8_t> buf;
        const uint8_t *data = GetDataFlat<uint8_t>(str1, buf);
        return IsUtf8EqualsUtf16(data, length, utf16Data, utf16Len);
    }
    std::vector<uint16_t> buf;
    Span<const uint16_t> data1(GetDataFlat<uint16_t>(str1, buf), length);
    Span<const uint16_t> data2(utf16Data, utf16Len);
    return String::StringsAreEquals(data1, data2);
}

// A flat tree has no right-hand content. Follow its left child without materializing
// a backing buffer; slices borrow a region of their line parent.
template <class Char>
const Char *String::GetFlatData() const
{
    const String *src = this;
    while (src->IsTreeString()) {
        const auto *tree = TreeString::ConstCast(src);
        ASSERT(tree->IsFlat());
        src = tree->GetLeftSubString();
    }
    uint32_t start = 0;
    if (src->IsSlicedString()) {
        const auto *slice = src->ToSlicedString();
        start = slice->GetStartIndex();
        src = slice->GetParent();
    }
    const auto *line = src->ToLineString();
    if constexpr (std::is_same_v<Char, uint8_t>) {
        return line->GetDataUtf8() + start;
    } else {
        static_assert(std::is_same_v<Char, uint16_t>);
        return line->GetDataUtf16() + start;
    }
}

template <class Char, class Vec>
const Char *String::GetDataFlat(const String *src, Vec &buf)
{
    static_assert(std::is_same_v<Char, typename Vec::value_type>);
    ASSERT(src->IsUtf8() == (std::is_same_v<Char, uint8_t>));
    if (!src->IsFlat()) {
        buf.resize(src->GetLength());
        WriteToFlat(src, buf.data(), src->GetLength());
        return buf.data();
    }
    return src->GetFlatData<Char>();
}

template <typename Char>
// CC-OFFNXT(huge_depth, huge_method, G.FUN.01-CPP) solid logic
void String::WriteToFlat(const String *src, Char *buf, uint32_t maxLength)
{
    // No safepoints while copying raw character data.
    uint32_t length = src->GetLength();
    if (length == 0) {
        return;
    }
    while (true) {
        ASSERT(length <= maxLength && length > 0);
        ASSERT(length <= src->GetLength());
        switch (src->ClassAddr<BaseClass>()->GetStringType()) {
            case StringType::LINE_STRING_CLASS: {
                if (src->IsUtf8()) {
                    CopyChars(buf, src->ToLineString()->GetDataUtf8(), length);
                } else {
                    CopyChars(buf, src->ToLineString()->GetDataUtf16(), length);
                }
                return;
            }
            case StringType::TREE_STRING_CLASS: {
                const TreeString *treeSrc = TreeString::ConstCast(src);
                String *left = treeSrc->GetLeftSubString();
                String *right = treeSrc->GetRightSubString();
                uint32_t leftLength = left->GetLength();
                uint32_t rightLength = right->GetLength();
                // NOLINTNEXTLINE(C_RULE_ID_FUNCTION_NESTING_LEVEL)
                if (rightLength >= leftLength) {
                    // right string is longer. So recurse over left.
                    WriteToFlat(left, buf, maxLength);
                    // CC-OFFNXT(G.FUN.01-CPP) solid logic
                    if (left == right) {
                        CopyChars(buf + leftLength, buf, leftLength);
                        return;
                    }
                    buf += leftLength;
                    maxLength -= leftLength;
                    src = right;
                    length -= leftLength;
                } else {
                    // left string is longer.  So recurse over right.
                    // if src{left:A,right:B} is half flat to {left:A+B,right:empty} by another thread
                    // but the other thread didn't end, and this thread get  {left:A+B,right:B}
                    // it may cause write buffer overflower in line 424, buf + leftLength is overflower.
                    // so use 'length > leftLength' instead of 'rightLength > 0'
                    // CC-OFFNXT(G.FUN.01-CPP) solid logic
                    if (length > leftLength) {
                        if (rightLength == 1) {
                            buf[leftLength] = static_cast<Char>(right->At<false>(0));
                        } else if ((right->IsLineString()) && right->IsUtf8()) {
                            CopyChars(buf + leftLength, right->ToLineString()->GetDataUtf8(), rightLength);
                        } else {
                            WriteToFlat(right, buf + leftLength, maxLength - leftLength);
                        }
                        length -= rightLength;
                    }
                    maxLength = leftLength;
                    src = left;
                }
                continue;
            }
            case StringType::SLICED_STRING_CLASS: {
                String *parent = SlicedString::ConstCast(src)->GetParent();
                if (src->IsUtf8()) {
                    CopyChars(buf,
                              parent->ToLineString()->GetDataUtf8() + SlicedString::ConstCast(src)->GetStartIndex(),
                              length);
                } else {
                    CopyChars(buf,
                              parent->ToLineString()->GetDataUtf16() + SlicedString::ConstCast(src)->GetStartIndex(),
                              length);
                }
                return;
            }
            default:
                UNREACHABLE();
        }
    }
}

bool String::CanBeCompressed(const uint16_t *utf16Data, uint32_t utf16Len)
{
    uint32_t index = 0;
    for (; index + 4 <= utf16Len; index += 4) {  // 4: process the data in chunks of 4 elements to improve speed
        // Check if all four characters in the current block are ASCII characters
        if (!IsASCIICharacter(utf16Data[index]) ||
            !IsASCIICharacter(utf16Data[index + 1]) ||  // 1: the second element of the block
            !IsASCIICharacter(utf16Data[index + 2]) ||  // 2: the third element of the block
            !IsASCIICharacter(utf16Data[index + 3])) {  // 3: the fourth element of the block
            return false;
        }
    }
    // Check remaining characters if they are ASCII
    for (; index < utf16Len; ++index) {
        if (!IsASCIICharacter(utf16Data[index])) {
            return false;
        }
    }
    return true;
}

template <typename T>
uint32_t String::ComputeStringHash(const T *data, size_t size, uint32_t hashSeed)
{
    uint32_t hash = hashSeed;
    for (uint32_t i = 0; i < size; i++) {
        hash = (hash << 5U) - hash + data[i];
    }
    return hash;
}

// Decode the bounded legacy UTF-8 representation. Bytes left after a truncated
// final sequence and standalone continuation bytes are widened individually.
static size_t FixUtf8Len(const uint8_t *utf8, size_t utf8Len)
{
    size_t trimSize = 0;
    if (utf8Len >= 1 && utf8[utf8Len - 1] >= utf::UTF8_2B_FIRST) {
        trimSize = 1;
    }
    if (utf8Len >= 2 && utf8[utf8Len - 2] >= utf::UTF8_3B_FIRST) {
        trimSize = 2;
    }
    if (utf8Len >= 3 && utf8[utf8Len - 3] >= utf::UTF8_4B_FIRST) {
        trimSize = 3;
    }
    return utf8Len - trimSize;
}

namespace {
struct DecodedStringCodePoint {
    uint32_t codePoint;
    size_t length;
};
}  // namespace

static DecodedStringCodePoint DecodeStringUtf8(const uint8_t *data, size_t remaining)
{
    constexpr uint8_t TRAIL_MASK = 0x3F;
    auto d0 = data[0];
    if (remaining >= 4 && d0 >= utf::UTF8_4B_FIRST) {
        return {static_cast<uint32_t>(((d0 & 0x7U) << utf::EIGHTEEN) | ((data[1] & TRAIL_MASK) << utf::TWELVE) |
                                      ((data[2] & TRAIL_MASK) << utf::SIX) | (data[3] & TRAIL_MASK)),
                4};
    }
    if (remaining >= 3 && (d0 & 0xF0U) == utf::UTF8_3B_FIRST) {
        return {static_cast<uint32_t>(((d0 & 0xFU) << utf::TWELVE) | ((data[1] & TRAIL_MASK) << utf::SIX) |
                                      (data[2] & TRAIL_MASK)),
                3};
    }
    if (remaining >= 2 && (d0 & 0xE0U) == utf::UTF8_2B_FIRST) {
        return {static_cast<uint32_t>(((d0 & 0x1FU) << utf::SIX) | (data[1] & TRAIL_MASK)), 2};
    }
    return {d0, 1};
}

template <class Emit>
static bool VisitUtf16(const uint8_t *data, size_t length, Emit emit)
{
    size_t safeEnd = FixUtf8Len(data, length);
    for (size_t pos = 0; pos < length;) {
        auto [cp, size] =
            pos < safeEnd ? DecodeStringUtf8(data + pos, length - pos) : DecodedStringCodePoint {data[pos], 1};
        pos += size;
        if (cp >= utf::DECODE_SECOND_FACTOR) {
            cp -= utf::DECODE_SECOND_FACTOR;
            constexpr uint32_t LOW_SURROGATE_MASK = 0x3FFU;
            if (!emit(static_cast<uint16_t>((cp >> utf::TEN) | utf::DECODE_LEAD_LOW))) {
                return false;
            }
            cp = (cp & LOW_SURROGATE_MASK) | utf::DECODE_TRAIL_LOW;
        }
        if (!emit(static_cast<uint16_t>(cp))) {
            return false;
        }
    }
    return true;
}

bool String::IsUtf8EqualsUtf16(const uint8_t *utf8Data, size_t utf8Len, const uint16_t *utf16Data, uint32_t utf16Len)
{
    uint32_t pos = 0;
    return VisitUtf16(utf8Data, utf8Len, [&](uint16_t unit) { return pos < utf16Len && utf16Data[pos++] == unit; }) &&
           pos == utf16Len;
}

#if defined(PANDA_32_BIT_MANAGED_POINTER)
uint32_t String::ComputeHashcodeUtf8(const uint8_t *utf8Data, size_t utf8Len, bool canBeCompress)
{
    if (canBeCompress) {
        return ComputeStringHash(utf8Data, utf8Len, 0);
    }
    uint32_t hash = 0;
    VisitUtf16(utf8Data, utf8Len, [&hash](uint16_t unit) {
        hash = hash * 31U + unit;
        return true;
    });
    return hash;
}
#else
uint32_t String::ComputeHashcodeUtf8(const uint8_t *utf8Data, size_t utf8Len, bool canBeCompress)
{
    if (utf8Len == 0) {
        return MixHashcode(0, NOT_INTEGER);
    }
    if (canBeCompress) {
        uint32_t mixHash = 0;
        // String using UTF8 encoding, and length smaller than 10, try to compute integer hash.
        if (utf8Len < MAX_ELEMENT_INDEX_LEN && HashIntegerString(utf8Data, utf8Len, &mixHash, 0)) {
            return mixHash;
        }
        uint32_t hash = ComputeStringHash(utf8Data, utf8Len, 0);
        return MixHashcode(hash, NOT_INTEGER);
    }
    uint32_t hash = 0;
    VisitUtf16(utf8Data, utf8Len, [&hash](uint16_t unit) {
        hash = hash * 31U + unit;
        return true;
    });
    return MixHashcode(hash, NOT_INTEGER);
}
#endif

#if defined(PANDA_32_BIT_MANAGED_POINTER)
uint32_t String::ComputeHashcodeUtf16(const uint16_t *utf16Data, uint32_t length)
{
    return ComputeStringHash(utf16Data, length, 0);
}
#else
/* static */
uint32_t String::ComputeHashcodeUtf16(const uint16_t *utf16Data, uint32_t length)
{
    if (length == 0) {
        return MixHashcode(0, NOT_INTEGER);
    }
    uint32_t mixHash = 0;
    // String length smaller than 10, try to compute integer hash.
    if (length < MAX_ELEMENT_INDEX_LEN && HashIntegerString(utf16Data, length, &mixHash, 0)) {
        return mixHash;
    }
    uint32_t hash = ComputeStringHash(utf16Data, length, 0);
    return MixHashcode(hash, NOT_INTEGER);
}
#endif

void String::SetCompressedStringsEnabled(bool val)
{
    LineString::SetCompressedStringsEnabled(val);
}
bool String::GetCompressedStringsEnabled()
{
    return LineString::GetCompressedStringsEnabled();
}
LineString *String::Cast(String *str)
{
    return LineString::Cast(str);
}
LineString *String::ToLineString()
{
    ASSERT(IsLineString());
    return static_cast<LineString *>(this);
}
const LineString *String::ToLineString() const
{
    ASSERT(IsLineString());
    return static_cast<const LineString *>(this);
}
const SlicedString *String::ToSlicedString() const
{
    return SlicedString::ConstCast(this);
}
TreeString *String::ToTreeString()
{
    return TreeString::Cast(this);
}

String *TreeString::GetLeftSubString() const
{
    return String::Cast(ObjectAccessor::GetObject(this, LEFT_OFFSET));
}
String *TreeString::GetRightSubString() const
{
    return String::Cast(ObjectAccessor::GetObject(this, RIGHT_OFFSET));
}
void TreeString::SetLeftSubString(ManagedThread *thread, String *str)
{
    ObjectAccessor::SetObject(thread, this, LEFT_OFFSET, str);
}
void TreeString::SetRightSubString(ManagedThread *thread, String *str)
{
    ObjectAccessor::SetObject(thread, this, RIGHT_OFFSET, str);
}
bool TreeString::IsFlat() const
{
    return GetRightSubString()->IsEmpty();
}
String *SlicedString::GetParent() const
{
    return String::Cast(ObjectAccessor::GetObject(this, PARENT_OFFSET));
}
void SlicedString::SetParent(String *str)
{
    ObjectAccessor::SetObject(this, PARENT_OFFSET, str);
}

bool String::IsFlat() const
{
    return !IsTreeString() || TreeString::ConstCast(this)->IsFlat();
}
uint16_t String::AtUnchecked(int32_t index) const
{
    const String *str = this;
    while (str->IsTreeString()) {
        auto *tree = TreeString::ConstCast(str);
        auto *left = tree->GetLeftSubString();
        if (index < static_cast<int32_t>(left->GetLength())) {
            str = left;
        } else {
            index -= static_cast<int32_t>(left->GetLength());
            str = tree->GetRightSubString();
        }
    }
    // Keep the bounds check on the logical leaf, before adding a slice's parent offset.
    ASSERT(index >= 0 && static_cast<uint32_t>(index) < str->GetLength());
    if (str->IsSlicedString()) {
        auto *slice = str->ToSlicedString();
        index += slice->GetStartIndex();
        str = slice->GetParent();
    }
    auto *line = str->ToLineString();
    return str->IsUtf16() ? line->GetDataUtf16()[index] : line->GetDataUtf8()[index];
}

size_t String::ObjectSize() const
{
    if (IsLineString()) {
        return IsUtf16() ? ComputeSizeUtf16(GetLength()) : ComputeSizeMUtf8(GetLength());
    }
    if (IsSlicedString()) {
        return SlicedString::SIZE;
    }
    ASSERT(IsTreeString());
    return TreeString::SIZE;
}

bool String::TryGetHashCode(uint32_t *hash) const
{
    if (hashcode_ == 0 && GetLength() != 0) {
        return false;
    }
    *hash = hashcode_;
    return true;
}
uint32_t String::GetHashcode()
{
    if (hashcode_ == 0 && GetLength() != 0) {
        hashcode_ = ComputeHashcode();
    }
    return hashcode_;
}
#if !defined(PANDA_32_BIT_MANAGED_POINTER)
uint32_t String::MixHashcode(uint32_t hashcode, bool isInteger)
{
    return isInteger ? (hashcode | IS_INTEGER_MASK) : (hashcode & ~IS_INTEGER_MASK);
}
#endif
uint32_t String::ComputeHashcodeMutf8(const uint8_t *mutf8Data, [[maybe_unused]] uint32_t utf16Length, bool compressed)
{
    return ComputeHashcodeUtf8(mutf8Data, utf::Mutf8Size(mutf8Data), compressed);
}
uint8_t *String::GetDataUtf8Writable()
{
    return ToLineString()->GetDataUtf8();
}
uint16_t *String::GetDataUtf16Writable()
{
    return ToLineString()->GetDataUtf16();
}
uint8_t *String::GetDataUtf8()
{
    ASSERT(IsUtf8());
    return const_cast<uint8_t *>(GetFlatData<uint8_t>());
}
uint16_t *String::GetDataUtf16()
{
    ASSERT(IsUtf16());
    return const_cast<uint16_t *>(GetFlatData<uint16_t>());
}
uint8_t *String::GetTreeStringDataUtf8(PandaVector<uint8_t> &buf)
{
    ASSERT(IsTreeString() && IsUtf8());
    return const_cast<uint8_t *>(GetDataFlat<uint8_t>(this, buf));
}
uint16_t *String::GetTreeStringDataUtf16(PandaVector<uint16_t> &buf)
{
    ASSERT(IsTreeString() && IsUtf16());
    return const_cast<uint16_t *>(GetDataFlat<uint16_t>(this, buf));
}
size_t String::GetMUtf8Length()
{
    if (IsUtf8()) {
        return GetLength() + 1;
    }
    std::vector<uint16_t> buf;
    return utf::Utf16ToMUtf8Size(GetDataFlat<uint16_t>(this, buf), GetLength());
}
size_t String::GetUtf8Length()
{
    if (IsUtf8()) {
        return GetLength();
    }
    std::vector<uint16_t> buf;
    return utf::Utf16ToUtf8Size(GetDataFlat<uint16_t>(this, buf), GetLength(), false) - 1;
}
uint32_t String::CopyDataUtf16(uint16_t *buf, uint32_t maxLength)
{
    uint32_t length = GetLength();
    if (length > maxLength) {
        return 0;
    }
    if (IsUtf16()) {
        return CopyDataRegionUtf16(buf, 0, length, maxLength);
    }
    std::vector<uint8_t> tmp;
    uint32_t pos = 0;
    VisitUtf16(GetDataFlat<uint8_t>(this, tmp), length, [&](uint16_t unit) {
        ASSERT(pos < maxLength);
        buf[pos++] = unit;
        return true;
    });
    return pos;
}
uint32_t String::CopyDataRegionUtf16(uint16_t *buf, uint32_t start, uint32_t length, uint32_t maxLength)
{
    if (length > maxLength) {
        return 0;
    }
    uint32_t len = GetLength();
    if (start + length > len) {
        return 0;
    }
    if (IsUtf16()) {
        std::vector<uint16_t> tmpBuf;
        const uint16_t *data = GetDataFlat<uint16_t>(this, tmpBuf);
        // NOLINTNEXTLINE(cppcoreguidelines-pro-bounds-pointer-arithmetic)
        if (memcpy_s(buf, sizeof(uint16_t) * maxLength, data + start, ComputeDataSizeUtf16(length)) != EOK) {
            LOG(FATAL, RUNTIME) << __func__ << " length is higher than buf size";
        }
    } else {
        std::vector<uint8_t> tmpBuf;
        const uint8_t *data = GetDataFlat<uint8_t>(this, tmpBuf);
        const uint8_t *src8 = data + start;  // NOLINT(cppcoreguidelines-pro-bounds-pointer-arithmetic)
        for (uint32_t i = 0; i < length; ++i) {
            buf[i] = src8[i];  // NOLINT(cppcoreguidelines-pro-bounds-pointer-arithmetic)
        }
    }
    return length;
}
size_t String::CopyDataRegionUtf8(uint8_t *buf, size_t start, size_t length, size_t maxLength)
{
    if (length > maxLength) {
        return 0;
    }
    uint32_t len = GetUtf8Length();
    if (start + length > len) {
        return 0;
    }
    if (!IsUtf16()) {
        return CopyDataRegionMUtf8(buf, start, length, maxLength);
    }
    length = this->GetUtf16Length();
    std::vector<uint16_t> tmpBuf;
    const uint16_t *data = GetDataFlat<uint16_t>(this, tmpBuf);
    return ark::utf::ConvertRegionUtf16ToUtf8(data, buf, length, maxLength, start, false);
}

size_t String::CopyDataRegionMUtf8(uint8_t *buf, size_t start, size_t length, size_t maxLength)
{
    if (start + length > GetLength()) {
        return 0;
    }
    if (IsUtf8()) {
        if (length > (std::numeric_limits<size_t>::max() / 2U - 1U)) {
            UNREACHABLE();
        }
        std::vector<uint8_t> tmp;
        auto *data = GetDataFlat<uint8_t>(this, tmp) + start;
        auto count = std::min(length, maxLength);
        std::copy_n(data, count, buf);
        return count;
    }
    std::vector<uint16_t> tmp;
    const uint16_t *data = GetDataFlat<uint16_t>(this, tmp);
    size_t written = 0;
    size_t end = start + std::min(length, maxLength);
    // Unpaired surrogates are encoded as individual code units, rather than replaced.
    for (size_t i = start; i < end; ++i) {
        uint16_t next = 0;
        if (data[i] >= utf::DECODE_LEAD_LOW && data[i] <= utf::DECODE_LEAD_HIGH && i + 1 < end &&
            data[i + 1] >= utf::DECODE_TRAIL_LOW && data[i + 1] <= utf::DECODE_TRAIL_HIGH) {
            next = data[i + 1];
        }
        auto ch = utf::ConvertUtf16ToUtf8(data[i], next, true);
        if (written + ch.n > maxLength) {
            break;
        }
        std::copy_n(ch.ch.data(), ch.n, buf + written);
        written += ch.n;
        if (ch.n == utf::UtfLength::FOUR) {
            ++i;
        }
    }
    return written;
}
void String::WriteData(String *src, uint32_t start, uint32_t destSize, uint32_t length)
{
    ASSERT(IsLineString());
    if (IsUtf8()) {
        ASSERT(src->IsUtf8());
        std::vector<uint8_t> buf;
        const uint8_t *data = GetDataFlat<uint8_t>(src, buf);
        // NOLINTNEXTLINE(cppcoreguidelines-pro-bounds-pointer-arithmetic)
        if (length != 0 && memcpy_s(GetDataUtf8Writable() + start, destSize, data, length) != EOK) {
            UNREACHABLE();
        }
    } else if (src->IsUtf8()) {
        // NOLINTNEXTLINE(cppcoreguidelines-pro-bounds-pointer-arithmetic)
        std::vector<uint8_t> buf;
        const uint8_t *data = GetDataFlat<uint8_t>(src, buf);
        Span<uint16_t> to(GetDataUtf16Writable() + start, length);
        Span<const uint8_t> from(data, length);
        for (uint32_t i = 0; i < length; i++) {
            to[i] = from[i];
        }
    } else {
        std::vector<uint16_t> buf;
        const uint16_t *data = GetDataFlat<uint16_t>(src, buf);
        // NOLINTNEXTLINE(cppcoreguidelines-pro-bounds-pointer-arithmetic)
        if (length != 0 && memcpy_s(GetDataUtf16Writable() + start, destSize * sizeof(uint16_t), data,
                                    length * sizeof(uint16_t)) != EOK) {
            UNREACHABLE();
        }
    }
}

template void String::WriteToFlat<uint8_t>(const String *, uint8_t *, uint32_t);
template void String::WriteToFlat<uint16_t>(const String *, uint16_t *, uint32_t);

}  // namespace ark::coretypes
