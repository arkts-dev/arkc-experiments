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

#include "rosen-interop.h"

KNativePointer impl_RuntimeShaderBuilder_GetFinalizer() { return nullptr; }
KOALA_INTEROP_DIRECT_0(RuntimeShaderBuilder_GetFinalizer, KNativePointer)

KNativePointer impl_RuntimeShaderBuilder_MakeFromRuntimeEffect(KNativePointer) { return nullptr; }
KOALA_INTEROP_DIRECT_1(RuntimeShaderBuilder_MakeFromRuntimeEffect, KNativePointer, KNativePointer)

void impl_RuntimeShaderBuilder_UniformInt(KNativePointer, const KStringPtr&, KInt) {}
KOALA_INTEROP_V3(RuntimeShaderBuilder_UniformInt, KNativePointer, KStringPtr, KInt)

void impl_RuntimeShaderBuilder_UniformFloat(KNativePointer, const KStringPtr&, KFloat) {}
KOALA_INTEROP_V3(RuntimeShaderBuilder_UniformFloat, KNativePointer, KStringPtr, KFloat)

void impl_RuntimeShaderBuilder_UniformFloat2(KNativePointer, const KStringPtr&, KFloat, KFloat) {}
KOALA_INTEROP_V4(RuntimeShaderBuilder_UniformFloat2, KNativePointer, KStringPtr, KFloat, KFloat)

KNativePointer impl_RuntimeShaderBuilder_MakeShader(KNativePointer) { return nullptr; }
KOALA_INTEROP_1(RuntimeShaderBuilder_MakeShader, KNativePointer, KNativePointer)
