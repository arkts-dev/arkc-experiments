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

#ifndef PANDA_RUNTIME_CORETYPES_STRING_H_
#define PANDA_RUNTIME_CORETYPES_STRING_H_

#include <cstdint>
#include <algorithm>
#include <cstring>
#include <vector>
#include "libarkbase/utils/bit_field.h"
#include "libarkbase/utils/span.h"
#include "runtime/include/object_header.h"
#include "libarkbase/utils/utf.h"
#include "runtime/include/language_context.h"
#include "runtime/include/exceptions.h"
#include "runtime/include/object_accessor.h"
#include "runtime/include/mem/panda_containers.h"

namespace ark::coretypes {
class LineString;
class TreeString;
class SlicedString;

class String : public ObjectHeader {
public:
    static constexpr uint32_t STRING_LENGTH_BITS_NUM = 30;
    static constexpr uint32_t MAX_STRING_LENGTH = (1U << STRING_LENGTH_BITS_NUM) - 1;
    enum CompressedStatus { STRING_COMPRESSED, STRING_UNCOMPRESSED };
    using CompressedStatusBit = BitField<CompressedStatus, 0>;
    using IsInternBit = CompressedStatusBit::NextFlag;
    using LengthBits = IsInternBit::NextField<uint32_t, STRING_LENGTH_BITS_NUM>;
    static constexpr uint32_t STRING_LENGTH_SHIFT = LengthBits::START_BIT;
    // The string fields immediately follow ObjectHeader in both managed pointer widths.
    static constexpr uint32_t LENGTH_AND_FLAGS_OFFSET = sizeof(ObjectHeader);
    static constexpr uint32_t MIX_HASHCODE_OFFSET = LENGTH_AND_FLAGS_OFFSET + sizeof(uint32_t);
    static constexpr uint32_t SIZE = MIX_HASHCODE_OFFSET + sizeof(uint32_t);
#if defined(PANDA_TARGET_64) && !defined(PANDA_32_BIT_MANAGED_POINTER)
    static_assert(LENGTH_AND_FLAGS_OFFSET == 2 * sizeof(uint64_t));
#else
    static_assert(LENGTH_AND_FLAGS_OFFSET == sizeof(uint64_t));
#endif
    static_assert(LengthBits::START_BIT + LengthBits::SIZE == sizeof(uint32_t) * BITS_PER_BYTE);

    // The prefix-function is stored in the state and takes O(|pattern|) space. For patterns below this length, the
    // shift of KMP is too short to compensate for the time required to allocate/deallocate the prefix-function.
    //
    // Performance measurement on the device demonstrates that `KMP_MIN_PATTERN_LENGTH` it the correct threshold.
    static constexpr int32_t KMP_MIN_PATTERN_LENGTH = 10;

    PANDA_PUBLIC_API static void SetCompressedStringsEnabled(bool val);

    PANDA_PUBLIC_API static bool GetCompressedStringsEnabled();

    PANDA_PUBLIC_API static String *CreateFromMUtf8(const uint8_t *mutf8Data, size_t mutf8Length, uint32_t utf16Length,
                                                    bool canBeCompressed, const LanguageContext &ctx, PandaVM *vm,
                                                    bool movable = true, bool pinned = false);

    PANDA_PUBLIC_API static String *CreateFromMUtf8(const uint8_t *mutf8Data, uint32_t utf16Length,
                                                    bool canBeCompressed, const LanguageContext &ctx, PandaVM *vm,
                                                    bool movable = true, bool pinned = false);

    PANDA_PUBLIC_API static String *CreateFromMUtf8(const uint8_t *mutf8Data, uint32_t utf16Length,
                                                    const LanguageContext &ctx, PandaVM *vm, bool movable = true,
                                                    bool pinned = false);
    PANDA_PUBLIC_API static String *CreateFromMUtf8(const uint8_t *mutf8Data, const LanguageContext &ctx, PandaVM *vm,
                                                    bool movable = true, bool pinned = false);
    PANDA_PUBLIC_API static String *CreateFromMUtf8(const uint8_t *mutf8Data, uint32_t mutf8Length,
                                                    uint32_t utf16Length, const LanguageContext &ctx, PandaVM *vm,
                                                    bool movable, bool pinned);

    PANDA_PUBLIC_API static String *CreateFromUtf8(const uint8_t *utf8Data, uint32_t utf8Length,
                                                   const LanguageContext &ctx, PandaVM *vm, bool movable = true,
                                                   bool pinned = false);

    PANDA_PUBLIC_API static String *CreateFromUtf16(const uint16_t *utf16Data, uint32_t utf16Length,
                                                    bool canBeCompressed, const LanguageContext &ctx, PandaVM *vm,
                                                    bool movable = true, bool pinned = false);

    PANDA_PUBLIC_API static String *CreateFromUtf16(const uint16_t *utf16Data, uint32_t utf16Length,
                                                    const LanguageContext &ctx, PandaVM *vm, bool movable = true,
                                                    bool pinned = false);
    PANDA_PUBLIC_API static String *CreateEmptyString(const LanguageContext &ctx, PandaVM *vm);

    /**
     * @brief create string from another string
     * @param [in] str : original string
     * @return The string created
     */
    PANDA_PUBLIC_API static String *CreateFromString(String *str, const LanguageContext &ctx, PandaVM *vm);

    /**
     * @brief extract an char array from src string with utf16Length chars , positioned from the start char from src
     * string
     * @param [in] src : original string
     * @param [in] start : the start index in original string
     * @param [in] utf16Length : how many number of chars to extract
     * @return the char array extracted
     */
    PANDA_PUBLIC_API static Array *GetChars(String *src, uint32_t start, uint32_t utf16Length,
                                            const LanguageContext &ctx);

    /**
     * @brief Alloc a LineString with specified chars
     * @param [in]length : number of chars stored in LineString
     * @param [in]compressed : true if compressedStringsEnabled_ and all ASCII chars stored , indicates that can be
     * stored one byte one char in mutf8 format
     * @return The LineString created
     */
    static String *AllocLineStringObject(ManagedThread *thread, size_t length, bool compressed,
                                         const LanguageContext &ctx, PandaVM *vm = nullptr, bool movable = true,
                                         bool pinned = false);

    /**
     * @brief make slice of src string
     * @param [in]src : parent string , will flatten it
     * @param [in]start : startIndex to the parent string
     * @param [in]length : number of chars to get
     * @return The SlicedString created
     */
    static String *GetSlicedString(String *src, uint32_t start, uint32_t length, const LanguageContext &ctx,
                                   PandaVM *vm, bool movable = true, bool pinned = false);

    /**
     * @brief Create TreeString from given child Strings
     * @param [in]left : left child string
     * @param [in]right : right child string
     * @param [in]length : equals left.length + right.length , indicates the whole number of chars in tree
     * @param [in]compressed : true if all chars stored in tree are ASCII
     * @return The TreeString created
     */
    static String *CreateTreeString(ManagedThread *thread, VMHandle<String> &leftHandle, VMHandle<String> &rightHandle,
                                    uint32_t length, bool compressed, const LanguageContext &ctx, PandaVM *vm,
                                    bool movable = true, bool pinned = false);

    /**
     * @brief Concat two compressed Strings
     * @param [in]str1Handle : the first string to be concated
     * @param [in]str2Handle : the second string to be concated
     * @return The concated string
     */
    static String *ConcatLineStringCompressed(VMHandle<String> &str1Handle, VMHandle<String> &str2Handle,
                                              const LanguageContext &ctx, PandaVM *vm);

    /**
     * @brief Concat two uncompressed Strings
     * @param [in]str1Handle : the first string to be concated
     * @param [in]str2Handle : the second string to be concated
     * @return The concated string
     */
    static String *ConcatLineStringUnCompressed(VMHandle<String> &str1Handle, VMHandle<String> &str2Handle,
                                                const LanguageContext &ctx, PandaVM *vm);

    static String *Concat(String *str1, String *str2, const LanguageContext &ctx, PandaVM *vm);

    PANDA_PUBLIC_API static String *CreateNewStringFromChars(uint32_t offset, uint32_t length, Array *chararray,
                                                             const LanguageContext &ctx, PandaVM *vm);

    PANDA_PUBLIC_API static String *CreateNewStringFromBytes(uint32_t offset, uint32_t length, uint32_t highByte,
                                                             Array *bytearray, const LanguageContext &ctx, PandaVM *vm);

    static String *FastSubString(String *src, uint32_t start, uint32_t utf16Length, const LanguageContext &ctx,
                                 PandaVM *vm = nullptr);
    static String *FastSubUtf16String(String *src, uint32_t start, uint32_t length, const LanguageContext &ctx);
    static String *FastSubUtf8String(String *src, uint32_t start, uint32_t length, const LanguageContext &ctx);

    static String *DoReplace(String *src, uint16_t oldC, uint16_t newC, const LanguageContext &ctx, PandaVM *vm);

    static bool CanBeCompressedUtf16(const uint16_t *utf16Data, uint32_t utf16Length, uint16_t non);
    static bool CanBeCompressedMUtf8(const uint8_t *mutf8Data, uint32_t mutf8Length, uint16_t non);
    static bool CanBeCompressedMUtf8(const uint8_t *mutf8Data);

    int32_t IndexOf(String *pattern, const LanguageContext &ctx, int pos = 0);
    int32_t LastIndexOf(String *pattern, const LanguageContext &ctx, int pos = INT32_MAX);

    static int32_t IndexOf(VMHandle<String> &receiver, VMHandle<String> &search, const LanguageContext &ctx,
                           ManagedThread *mThread, int pos);
    static int32_t LastIndexOf(VMHandle<String> &receiver, VMHandle<String> &search, const LanguageContext &ctx,
                               ManagedThread *mThread, int pos);

    static int32_t Compare(VMHandle<String> &left, VMHandle<String> &right, const LanguageContext &ctx);

    /**
     * @brief compare this string to another string specified by rstr
     * @param [in] rstr : another string
     * @return negative if this string less than rstr string according to dictionary order
     *         zero if this string equals to rstr string
     *         positive if this string greater than rstr string
     */
    PANDA_PUBLIC_API int32_t Compare(String *rstr, const LanguageContext &ctx);

    static bool StringsAreEqual(String *str1, String *str2);
    PANDA_PUBLIC_API static bool StringsAreEqualMUtf8(String *str1, const uint8_t *mutf8Data, uint32_t utf16Length);
    static bool StringsAreEqualMUtf8(String *str1, const uint8_t *mutf8Data, uint32_t utf16Length,
                                     bool canBeCompressed);

    PANDA_PUBLIC_API static bool StringsAreEqualUtf16(String *str1, const uint16_t *utf16Data,
                                                      uint32_t utf16DataLength);

    static bool IsMutf8EqualsUtf16(const uint8_t *utf8Data, const uint16_t *utf16Data, uint32_t utf16DataLength);

    PANDA_PUBLIC_API static uint32_t ComputeHashcodeMutf8(const uint8_t *mutf8Data, uint32_t utf16Length,
                                                          bool canBeCompressed);

    static uint32_t ComputeHashcodeMutf8(const uint8_t *mutf8Data, uint32_t utf16Length)
    {
        bool canBeCompressed = CanBeCompressedMUtf8(mutf8Data);
        return ComputeHashcodeMutf8(mutf8Data, utf16Length, canBeCompressed);
    }

    PANDA_PUBLIC_API static uint32_t ComputeHashcodeUtf16(const uint16_t *utf16Data, uint32_t length);

    static std::pair<int32_t, int32_t> NormalizeSubStringIndexes(int32_t beginIndex, int32_t endIndex,
                                                                 const coretypes::String *str)
    {
        auto strLen = str->GetLength();
        std::pair<int32_t, int32_t> normIndexes = {beginIndex, endIndex};

        // If begin_index < 0, then it is assumed to be equal to zero.
        if (normIndexes.first < 0) {
            normIndexes.first = 0;
        } else if (static_cast<decltype(strLen)>(normIndexes.first) > strLen) {
            // If begin_index > str_len, then it is assumed to be equal to str_len.
            normIndexes.first = static_cast<int32_t>(strLen);
        }
        // If end_index < 0, then it is assumed to be equal to zero.
        if (normIndexes.second < 0) {
            normIndexes.second = 0;
        } else if (static_cast<decltype(strLen)>(normIndexes.second) > strLen) {
            // If end_index > str_len, then it is assumed to be equal to str_len.
            normIndexes.second = static_cast<int32_t>(strLen);
        }
        // If begin_index > end_index, then these are swapped.
        if (normIndexes.first > normIndexes.second) {
            std::swap(normIndexes.first, normIndexes.second);
        }
        ASSERT((normIndexes.second - normIndexes.first) >= 0);
        return normIndexes;
    }

    Array *ToCharArray(const LanguageContext &ctx)
    {
        return GetChars(this, 0, GetLength(), ctx);
    }

    inline size_t CopyDataMUtf8(uint8_t *buf, size_t maxLength, bool isCString)
    {
        // May need alternative implementation like copydatautf8 in 1.0
        if (isCString) {
            ASSERT(maxLength != 0);
            // NOLINTNEXTLINE(cppcoreguidelines-pro-bounds-pointer-arithmetic)
            buf[maxLength - 1] = '\0';
            return CopyDataRegionMUtf8(buf, 0, GetLength(), maxLength) + 1;  // add place for zero at the end
        }

        return CopyDataRegionMUtf8(buf, 0, GetLength(), maxLength);
    }

    PANDA_PUBLIC_API size_t CopyDataRegionMUtf8(uint8_t *buf, size_t start, size_t length, size_t maxLength);

    PANDA_PUBLIC_API uint32_t CopyDataUtf16(uint16_t *buf, uint32_t maxLength);

    /**
     * @brief copy data from this string to buf
     * @param [in] buf : dest buf
     * @param [in] start : start char offset in this string
     * @param [in] length : how many chars to copy
     * @param [in] maxLength : max chars of dest buf
     * @return how many bytes to copy
     */
    PANDA_PUBLIC_API uint32_t CopyDataRegionUtf16(uint16_t *buf, uint32_t start, uint32_t length, uint32_t maxLength);

    static String *Cast(ObjectHeader *object)
    {
        return static_cast<String *>(object);
    }

    PANDA_PUBLIC_API static LineString *Cast(String *str);

    static size_t ComputeSizeMUtf8(uint32_t length)
    {
        return SIZE + length;
    }

    static size_t ComputeDataSizeUtf16(uint32_t length)
    {
        return length * sizeof(uint16_t);
    }

    static size_t ComputeSizeUtf16(uint32_t length)
    {
        return SIZE + ComputeDataSizeUtf16(length);
    }

    bool IsEmpty() const
    {
        // do not shift right length because it is always zero for empty string
        return GetLength() == 0;
    }

    PANDA_PUBLIC_API uint32_t GetHashcode();

    static constexpr uint32_t GetLengthOffset()
    {
        return MEMBER_OFFSET(String, length_);
    }

    static constexpr uint32_t GetHashcodeOffset()
    {
        return MEMBER_OFFSET(String, hashcode_);
    }

    static constexpr uint32_t GetDataOffset()
    {
        return SIZE;
    }

    uint32_t GetLength() const
    {
        return LengthBits::Decode(length_);
    }

    size_t GetUtf16Length() const
    {
        return GetLength();
    }

    PANDA_PUBLIC_API size_t GetMUtf8Length();

    PANDA_PUBLIC_API size_t GetUtf8Length();

    /**
     * @brief Check whether a UTF-16 code unit is an ASCII character.
     *
     * Determines whether the given 16-bit character is within the standard ASCII range (0x01–0x7F).
     *
     * @param data The UTF-16 code unit to check.
     * @return true if the character is ASCII; false otherwise.
     */
    static bool IsASCIICharacter(uint16_t data)
    {
        return data != 0 && data <= utf::UTF8_1B_MAX;
    }

    bool IsUtf16() const
    {
        return CompressedStatusBit::Decode(length_) == STRING_UNCOMPRESSED;
    }

    bool IsUtf8() const
    {
        return IsMUtf8();
    }

    bool IsMUtf8() const
    {
        return !IsUtf16();
    }

    bool IsLineString() const
    {
        return ClassAddr<BaseClass>()->IsLineStringClass();
    }

    bool IsTreeString() const
    {
        return ClassAddr<BaseClass>()->IsTreeStringClass();
    }

    bool IsSlicedString() const
    {
        return ClassAddr<BaseClass>()->IsSlicedStringClass();
    }

    PANDA_PUBLIC_API LineString *ToLineString();
    PANDA_PUBLIC_API const LineString *ToLineString() const;

    PANDA_PUBLIC_API const SlicedString *ToSlicedString() const;

    PANDA_PUBLIC_API TreeString *ToTreeString();

    // Raw data access is valid for flat strings only. Use GetTreeStringData* with
    // a caller-owned buffer for trees that need materialization.
    PANDA_PUBLIC_API uint16_t *GetDataUtf16();

    const uint16_t *GetDataUtf16() const
    {
        return const_cast<String *>(this)->GetDataUtf16();
    }

    PANDA_PUBLIC_API uint16_t *GetTreeStringDataUtf16(PandaVector<uint16_t> &buf);

    PANDA_PUBLIC_API uint8_t *GetDataUtf8();

    const uint8_t *GetDataUtf8() const
    {
        return const_cast<String *>(this)->GetDataUtf8();
    }

    PANDA_PUBLIC_API uint8_t *GetTreeStringDataUtf8(PandaVector<uint8_t> &buf);

    uint8_t *GetDataMUtf8()
    {
        ASSERT_PRINT(IsUtf8(), "String: Read data as mutf8 for utf16 string");
        return GetDataUtf8();
    }

    uint8_t *GetTreeStringDataMUtf8(PandaVector<uint8_t> &buf)
    {
        return GetTreeStringDataUtf8(buf);
    }

    PANDA_PUBLIC_API uint8_t *GetDataUtf8Writable();

    PANDA_PUBLIC_API uint16_t *GetDataUtf16Writable();

    PANDA_PUBLIC_API size_t ObjectSize() const;

    /**
     * @brief extract char from this string positioned at index
     * @param [in] index : index to positioned
     * @return the char
     */
    template <bool VERIFY = true>
    uint16_t At(int32_t index)
    {
        if constexpr (VERIFY) {
            if (index < 0 || index >= static_cast<int32_t>(GetLength())) {
                return 0;
            }
        }
        return AtUnchecked(index);
    }

    /**
     * @brief copy data from src to dest , dest is specified by this line string
     * @param [in] src : original data
     * @param [in] start : write to dest positioned at start offset
     * @param [in] destSize :  dest max size
     * @param [in] length : how many chars to copy
     */
    PANDA_PUBLIC_API void WriteData(String *src, uint32_t start, uint32_t destSize, uint32_t length);

    /**
     * @brief copy data from this string to buf
     * @param [in] buf : dest buf
     * @param [in] start : start offset in this string
     * @param [in] length : number of bytes to convert and copy
     * @param [in] maxLength : max length of dest buf
     * @note if this string is utf16, then it will convert the whole string to buffer
     * @return how many bytes to copy
     */
    PANDA_PUBLIC_API size_t CopyDataRegionUtf8(uint8_t *buf, size_t start, size_t length, size_t maxLength);

    void InitLengthAndFlags(uint32_t length, bool compressed, bool isIntern = false)
    {
        ASSERT(length <= MAX_STRING_LENGTH);
        length_ = LengthBits::Encode(length) | IsInternBit::Encode(isIntern) |
                  CompressedStatusBit::Encode(compressed ? STRING_COMPRESSED : STRING_UNCOMPRESSED);
    }

    void SetMixHashcode(uint32_t hashcode)
    {
        hashcode_ = hashcode;
    }
    PANDA_PUBLIC_API bool TryGetHashCode(uint32_t *hash) const;
    PANDA_PUBLIC_API bool IsFlat() const;

    template <class Char>
    static void WriteToFlat(const String *src, Char *buf, uint32_t maxLength);
    template <typename T, typename T1>
    static bool StringsAreEquals(Span<const T> &str1, Span<const T1> &str2);
    template <typename T>
    static bool MemCopyChars(Span<T> &dst, size_t dstMax, Span<const T> &src, size_t count);
    template <typename DstType, typename SrcType>
    static void CopyChars(DstType *dst, SrcType *src, uint32_t count);
    PANDA_PUBLIC_API static bool CanBeCompressed(const uint16_t *data, uint32_t length);
    template <typename T1, typename T2>
    static int32_t IndexOf(Span<const T1> &lhsSp, Span<const T2> &rhsSp, int32_t pos, int32_t max);
    template <typename T1, typename T2>
    static int32_t LastIndexOf(Span<const T1> &lhsSp, Span<const T2> &rhsSp, int32_t pos);

protected:
    /**
     * @brief Alloc a SlicedString
     * @return The SlicedString created
     */
    static String *AllocSlicedStringObject(const LanguageContext &ctx, PandaVM *vm = nullptr, bool movable = true,
                                           bool pinned = false);

    /**
     * @brief Alloc a TreeString
     * @return The TreeString created
     */
    static String *AllocTreeStringObject(ManagedThread *thread, const LanguageContext &ctx, PandaVM *vm = nullptr,
                                         bool movable = true, bool pinned = false);

private:
    template <class Char, class Vec>
    static const Char *GetDataFlat(const String *src, Vec &buf);
    template <class Char>
    const Char *GetFlatData() const;
    PANDA_PUBLIC_API uint16_t AtUnchecked(int32_t index) const;
    uint32_t ComputeHashcode() const;
    static uint32_t ComputeHashcodeUtf8(const uint8_t *utf8Data, size_t utf8Len, bool compressed);
    static bool StringsAreEqualDiffUtfEncoding(String *left, String *right);
    static bool IsUtf8EqualsUtf16(const uint8_t *utf8Data, size_t utf8Len, const uint16_t *utf16Data,
                                  uint32_t utf16Len);
    template <typename T>
    static uint32_t ComputeStringHash(const T *data, size_t size, uint32_t hashSeed);
#if !defined(PANDA_32_BIT_MANAGED_POINTER)
    static constexpr uint32_t IS_INTEGER_MASK = 1U << 31U;
    static constexpr uint32_t MAX_INTEGER_HASH_NUMBER = 0x3B9AC9FF;
    static constexpr uint32_t MAX_ELEMENT_INDEX_LEN = 10;
    enum IsIntegerStatus {NOT_INTEGER, IS_INTEGER};
    static uint32_t MixHashcode(uint32_t hashcode, bool isInteger);
    template <typename T>
    static bool HashIntegerString(const T *data, size_t size, uint32_t *hash, uint32_t hashSeed);
    std::pair<uint32_t, bool> ComputeRawHashcode() const;
#else
    uint32_t ComputeRawHashcode32bits() const;
#endif
    // Bits 0 and 1 store the compression and intern flags; bits 2..31 store length.
    uint32_t length_;
    uint32_t hashcode_;
};

template <typename T, typename T1>
bool String::StringsAreEquals(Span<const T> &str1, Span<const T1> &str2)
{
    ASSERT(str1.Size() <= str2.Size());
    size_t size = str1.Size();
    if constexpr (std::is_same_v<T, T1>) {
        return !memcmp(str1.data(), str2.data(), size * sizeof(T));
    } else {
        for (size_t i = 0; i < size; i++) {
            auto left = static_cast<uint16_t>(str1[i]);
            auto right = static_cast<uint16_t>(str2[i]);
            if (left != right) {
                return false;
            }
        }
        return true;
    }
}

template <typename DstType, typename SrcType>
void String::CopyChars(DstType *dst, SrcType *src, uint32_t count)
{
    Span<SrcType> srcSp(src, count);
    Span<DstType> dstSp(dst, count);
    for (uint32_t i = 0; i < count; i++) {
        dstSp[i] = srcSp[i];
    }
}

template <typename T>
bool String::MemCopyChars(Span<T> &dst, size_t dstMax, Span<const T> &src, size_t count)
{
    ASSERT(dstMax >= count);
    ASSERT(dst.Size() >= src.Size());
    if (memcpy_s(dst.data(), dstMax, src.data(), count) != EOK) {
        // LOG_FULL(FATAL) << "memcpy_s failed";
        UNREACHABLE();
    }
    return true;
}

template <typename T1, typename T2>
int32_t String::LastIndexOf(Span<const T1> &lhsSp, Span<const T2> &rhsSp, int32_t pos)
{
    int rhsSize = static_cast<int>(rhsSp.size());
    ASSERT(rhsSize > 0);
    auto first = rhsSp[0];
    for (int32_t i = pos; i >= 0; i--) {
        if (lhsSp[i] != first) {
            continue;
        }
        /* Found first character, now look at the rest of rhsSp */
        int j = 1;
        while (j < rhsSize) {
            if (rhsSp[j] != lhsSp[i + j]) {
                break;
            }
            j++;
        }
        if (j == rhsSize) {
            return i;
        }
    }
    return -1;
}

template <typename T1, typename T2>
int32_t String::IndexOf(Span<const T1> &lhsSp, Span<const T2> &rhsSp, int32_t pos, int32_t max)
{
    auto first = static_cast<int32_t>(rhsSp[0]);
    for (int32_t i = pos; i <= max; i++) {
        if (static_cast<int32_t>(lhsSp[i]) != first) {
            i++;
            while (i <= max && static_cast<int32_t>(lhsSp[i]) != first) {
                i++;
            }
        }
        /* Found first character, now look at the rest of rhsSp */
        if (i <= max) {
            int j = i + 1;
            int end = j + static_cast<int>(rhsSp.size()) - 1;

            for (int k = 1; j < end && static_cast<int32_t>(lhsSp[j]) == static_cast<int32_t>(rhsSp[k]); j++, k++) {
            }
            if (j == end) {
                /* Found whole string. */
                return i;
            }
        }
    }
    return -1;
}

static_assert(sizeof(String) == String::SIZE);

constexpr uint32_t STRING_LENGTH_OFFSET = sizeof(ObjectHeader);
static_assert(STRING_LENGTH_OFFSET == ark::coretypes::String::GetLengthOffset());

constexpr uint32_t STRING_HASHCODE_OFFSET = STRING_LENGTH_OFFSET + sizeof(uint32_t);
static_assert(STRING_HASHCODE_OFFSET == ark::coretypes::String::GetHashcodeOffset());

constexpr uint32_t STRING_DATA_OFFSET = STRING_HASHCODE_OFFSET + sizeof(uint32_t);
static_assert(STRING_DATA_OFFSET == ark::coretypes::String::GetDataOffset());
constexpr uint32_t STRING_TYPE_LINE = static_cast<uint32_t>(StringType::LINE_STRING_CLASS);
constexpr uint32_t STRING_TYPE_SLICE = static_cast<uint32_t>(StringType::SLICED_STRING_CLASS);
constexpr uint32_t STRING_TYPE_TREE = static_cast<uint32_t>(StringType::TREE_STRING_CLASS);

}  // namespace ark::coretypes

#endif  // PANDA_RUNTIME_CORETYPES_STRING_H_
