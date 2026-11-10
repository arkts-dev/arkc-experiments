/*
 * Copyright (c) 2026 Huawei Device Co., Ltd.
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

#ifndef NANOSVG_DOM_H
#define NANOSVG_DOM_H

#include "nanosvg.h"

// Shared NanoSVG DOM struct used by both Android and Rosen backends.
// Only the rendering path differs (JNI vs OH_Drawing); the parsed SVG
// data model and mutable properties are identical.
struct NanoSVGDOM {
    NSVGimage* image;
    float width;
    float height;
    float x;
    float y;
    int preserveAspectRatioAlign;
    int preserveAspectRatioMeetOrSlice;
    float viewBox[4];
    bool hasViewBox;

    NanoSVGDOM() : image(nullptr), width(0), height(0),
        x(0), y(0),
        preserveAspectRatioAlign(0), preserveAspectRatioMeetOrSlice(0),
        hasViewBox(false)
    {
        viewBox[0] = 0; viewBox[1] = 0; viewBox[2] = 0; viewBox[3] = 0;
    }
    ~NanoSVGDOM() {
        if (image) nsvgDelete(image);
    }
};

#endif // NANOSVG_DOM_H
