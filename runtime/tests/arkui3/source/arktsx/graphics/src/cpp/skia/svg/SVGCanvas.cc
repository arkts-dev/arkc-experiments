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

#include "SkCanvas.h"
#include "SkSVGCanvas.h"
#include "SkStream.h"
#include "common-interop.h"
#include "graphics-interop-utils.h"

KNativePointer impl_svg_SVGCanvas_Make(KFloat left, KFloat top, KFloat right, KFloat bottom, KNativePointer wstreamPtr, KInt flags) {
    SkRect bounds {left, top, right, bottom};
    auto instance = SkSVGCanvas::Make(bounds, graphics_ptr<SkWStream>(wstreamPtr), flags).release();
    return graphics_register_ptr(instance);
}
KOALA_INTEROP_6(svg_SVGCanvas_Make, KNativePointer, KFloat, KFloat, KFloat, KFloat, KNativePointer, KInt)
