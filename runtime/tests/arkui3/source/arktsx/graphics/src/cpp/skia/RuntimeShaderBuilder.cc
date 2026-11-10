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

#include "SkM44.h"
#include "SkRuntimeEffect.h"

#include "graphics-interop.h"
#include "graphics-interop-utils.h"

static void deleteRuntimeShaderBuilder(SkRuntimeShaderBuilder* builder) {
    graphics_unregister_ptr(builder);
    delete builder;
}

KNativePointer impl_RuntimeShaderBuilder_GetFinalizer() {
    return fnPtr<SkRuntimeShaderBuilder>(&deleteRuntimeShaderBuilder);
}
KOALA_INTEROP_DIRECT_0(RuntimeShaderBuilder_GetFinalizer, KNativePointer)

KNativePointer impl_RuntimeShaderBuilder_MakeFromRuntimeEffect(KNativePointer effectPtr) {
    auto runtimeEffect = sk_ref_sp<SkRuntimeEffect>(graphics_ptr<SkRuntimeEffect>(effectPtr));
    return graphics_register_ptr(new SkRuntimeShaderBuilder(runtimeEffect));
}
KOALA_INTEROP_DIRECT_1(RuntimeShaderBuilder_MakeFromRuntimeEffect, KNativePointer, KNativePointer)

void impl_RuntimeShaderBuilder_UniformInt(KNativePointer builderPtr, const KStringPtr& uniformName, KInt uniformValue) {
    graphics_ptr<SkRuntimeShaderBuilder>(builderPtr)->uniform(uniformName.c_str()) = uniformValue;
}
KOALA_INTEROP_V3(RuntimeShaderBuilder_UniformInt, KNativePointer, KStringPtr, KInt)

void impl_RuntimeShaderBuilder_UniformFloat(KNativePointer builderPtr, const KStringPtr& uniformName, KFloat uniformValue) {
    graphics_ptr<SkRuntimeShaderBuilder>(builderPtr)->uniform(uniformName.c_str()) = uniformValue;
}
KOALA_INTEROP_V3(RuntimeShaderBuilder_UniformFloat, KNativePointer, KStringPtr, KFloat)

void impl_RuntimeShaderBuilder_UniformFloat2(KNativePointer builderPtr, const KStringPtr& uniformName, KFloat uniformValue1,
                                                       KFloat uniformValue2) {
    graphics_ptr<SkRuntimeShaderBuilder>(builderPtr)->uniform(uniformName.c_str()) = SkV2 { uniformValue1, uniformValue2 };
}
KOALA_INTEROP_V4(RuntimeShaderBuilder_UniformFloat2, KNativePointer, KStringPtr, KFloat, KFloat)

KNativePointer impl_RuntimeShaderBuilder_MakeShader(KNativePointer builderPtr) {
    auto builder = graphics_ptr<SkRuntimeShaderBuilder>(builderPtr);
    auto shader = builder->makeShader();
    return graphics_register_ptr(shader.release());
}
KOALA_INTEROP_1(RuntimeShaderBuilder_MakeShader, KNativePointer, KNativePointer)
