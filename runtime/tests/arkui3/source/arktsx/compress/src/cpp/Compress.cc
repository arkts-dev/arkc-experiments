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

#include "compress-interop.h"

#include <cstring>

// All length arguments are byte counts. zlib's avail_in/avail_out are 32-bit,
// so individual buffers are limited to < 4 GiB (DirectBuffer lengths are 32-bit
// anyway, so this never truncates in practice).

KLong impl_Compress_CompressBound(KLong sourceLength) {
    return static_cast<KLong>(compressBound(static_cast<uLong>(sourceLength)));
}
KOALA_INTEROP_DIRECT_1(Compress_CompressBound, KLong, KLong)

KLong impl_Compress_Deflate(KNativePointer source, KLong sourceLength, KNativePointer destination, KLong destinationLength, KInt level, KInt windowBits) {
    if (source == nullptr || destination == nullptr) {
        return Z_STREAM_ERROR;
    }
    z_stream stream;
    memset(&stream, 0, sizeof(stream));
    int rc = deflateInit2(&stream, static_cast<int>(level), Z_DEFLATED, static_cast<int>(windowBits), 8, Z_DEFAULT_STRATEGY);
    if (rc != Z_OK) {
        return rc;
    }
    stream.next_in = reinterpret_cast<Bytef*>(source);
    stream.avail_in = static_cast<uInt>(sourceLength);
    stream.next_out = reinterpret_cast<Bytef*>(destination);
    stream.avail_out = static_cast<uInt>(destinationLength);
    rc = deflate(&stream, Z_FINISH);
    KLong produced = destinationLength - static_cast<KLong>(stream.avail_out);
    deflateEnd(&stream);
    if (rc != Z_STREAM_END) {
        return rc;
    }
    return produced;
}
KOALA_INTEROP_DIRECT_6(Compress_Deflate, KLong, KNativePointer, KLong, KNativePointer, KLong, KInt, KInt)

KLong impl_Compress_Inflate(KNativePointer source, KLong sourceLength, KNativePointer destination, KLong destinationLength, KInt windowBits) {
    if (source == nullptr || destination == nullptr) {
        return Z_STREAM_ERROR;
    }
    z_stream stream;
    memset(&stream, 0, sizeof(stream));
    int rc = inflateInit2(&stream, static_cast<int>(windowBits));
    if (rc != Z_OK) {
        return rc;
    }
    stream.next_in = reinterpret_cast<Bytef*>(source);
    stream.avail_in = static_cast<uInt>(sourceLength);
    stream.next_out = reinterpret_cast<Bytef*>(destination);
    stream.avail_out = static_cast<uInt>(destinationLength);
    rc = inflate(&stream, Z_FINISH);
    KLong produced = destinationLength - static_cast<KLong>(stream.avail_out);
    inflateEnd(&stream);
    if (rc != Z_STREAM_END) {
        return rc;
    }
    return produced;
}
KOALA_INTEROP_DIRECT_5(Compress_Inflate, KLong, KNativePointer, KLong, KNativePointer, KLong, KInt)

KLong impl_Compress_Crc32(KNativePointer data, KLong length) {
    if (data == nullptr && length > 0) {
        return 0;
    }
    uLong crc = crc32(0L, Z_NULL, 0);
    crc = crc32(crc, reinterpret_cast<const Bytef*>(data), static_cast<uInt>(length));
    return static_cast<KLong>(crc);
}
KOALA_INTEROP_DIRECT_2(Compress_Crc32, KLong, KNativePointer, KLong)

KStringPtr impl_Compress_Version() {
    return stringToKStringPtr(std::string(zlibVersion()));
}
KOALA_INTEROP_0(Compress_Version, KStringPtr)
