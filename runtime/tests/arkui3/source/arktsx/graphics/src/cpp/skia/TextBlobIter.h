/*
 * Copyright (c) 2022-2023 Huawei Device Co., Ltd.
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

#pragma once

#include "SkTextBlob.h"

class TextBlobIter {
public:
    TextBlobIter(SkTextBlob* blob): _buffer(), _iter(*blob), _hasNext(), _blob(sk_ref_sp(blob)) {
        fetch();
    }

    bool fetch() {
        _hasNext = _iter.next(&_buffer);
        return _hasNext;
    }

    bool hasNext() const {
        return _hasNext;
    }

    sk_sp<SkTypeface> getTypeface() const {
        return sk_ref_sp(_buffer.fTypeface);
    }

    int getGlyphCount() const {
        return _buffer.fGlyphCount;
    }

    int writeGlyphs(uint16_t* dst, int max) const {
        int count = std::min(max, _buffer.fGlyphCount);
        std::memcpy(dst, _buffer.fGlyphIndices, count * sizeof(uint16_t));
        return _buffer.fGlyphCount;
    }

private:
    SkTextBlob::Iter::Run _buffer;
    SkTextBlob::Iter _iter;
    bool _hasNext;
    sk_sp<SkTextBlob> _blob;
};
