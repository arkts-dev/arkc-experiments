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

#include "graphics.h"
#include "graphics-interop.h"
#include "common-interop.h"

KBoolean impl_checkNativeGeneratorEvents(KNativePointer dataPtr) {
    auto generator = graphics_ptr<GraphicsNativeRenderer>(dataPtr);
    return generator->checkRedraw(generator);
}
KOALA_INTEROP_1(checkNativeGeneratorEvents, KBoolean, KNativePointer)

static void deleteNativeGenerator(GraphicsNativeRenderer* renderer) {
    if (renderer) renderer->onDeinit(renderer);
}
KNativePointer impl_GraphicsNativeRenderer_GetFinalizer() {
    return fnPtr<GraphicsNativeRenderer>(&deleteNativeGenerator);
}
KOALA_INTEROP_DIRECT_0(GraphicsNativeRenderer_GetFinalizer, KNativePointer)

KInt impl_GraphicsNativeRenderer_SendMessageToRenderer(KNativePointer dataPtr, KInt id,
                                                               KInt data1, KInt data2,
                                                               KInt data3, KInt data4,
                                                               KInt data5, KInt data6) {
    auto renderer = graphics_ptr<GraphicsNativeRenderer>(dataPtr);
    return renderer->sendMessage(renderer, id, data1, data2, data3, data4, data5, data6);
}
KOALA_INTEROP_8(GraphicsNativeRenderer_SendMessageToRenderer, KInt, KNativePointer, KInt, KInt, KInt, KInt, KInt, KInt, KInt)

static void deleteNativeModule(SkoalaNativeModule* module) {
    if (module) module->onDeinit(module);
}
KNativePointer impl_SkoalaNativeModule_GetFinalizer() {
    return fnPtr<SkoalaNativeModule>(&deleteNativeModule);
}
KOALA_INTEROP_DIRECT_0(SkoalaNativeModule_GetFinalizer, KNativePointer)

KInt impl_SkoalaNativeModule_SendMessage(KNativePointer dataPtr, KInt id,
                                                   KInt data1, KInt data2,
                                                   KInt data3, KInt data4,
                                                   KInt data5, KInt data6) {
    auto renderer = graphics_ptr<GraphicsNativeRenderer>(dataPtr);
    return renderer->sendMessage(renderer, id, data1, data2, data3, data4, data5, data6);
}
KOALA_INTEROP_8(SkoalaNativeModule_SendMessage, KInt, KNativePointer, KInt, KInt, KInt, KInt, KInt, KInt, KInt)
