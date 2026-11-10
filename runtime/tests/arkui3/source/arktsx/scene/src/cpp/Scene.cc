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

#include "scene-interop.h"
#include "scene-backend.h"
#include "filament-backend.h"

#include <cstdint>
#include <memory>

// One native scene instance per managed Scene peer. Owns the backend
// (FilamentBackend today), which in turn owns the engine + scene graph.
struct SceneState {
    std::unique_ptr<scene::SceneBackend> backend;

    explicit SceneState(std::unique_ptr<scene::SceneBackend> b)
        : backend(std::move(b)) {}
};

static void deleteScene(SceneState* s) { delete s; }

KNativePointer impl_SceneGraph_GetFinalizer() {
    return fnPtr<SceneState>(&deleteScene);
}
KOALA_INTEROP_DIRECT_0(SceneGraph_GetFinalizer, KNativePointer)

KNativePointer impl_SceneGraph_Create(KInt width, KInt height) {
    auto backend = std::make_unique<scene::FilamentBackend>();
    if (!backend->init(uint32_t(width), uint32_t(height))) {
        return nullptr; // engine creation failed (no GL context, etc.)
    }
    return reinterpret_cast<KNativePointer>(new SceneState(std::move(backend)));
}
KOALA_INTEROP_DIRECT_2(SceneGraph_Create, KNativePointer, KInt, KInt)

KInt impl_SceneGraph_CreateNode(KNativePointer self) {
    auto* s = reinterpret_cast<SceneState*>(self);
    return KInt(s->backend->createNode());
}
KOALA_INTEROP_DIRECT_1(SceneGraph_CreateNode, KInt, KNativePointer)

void impl_SceneGraph_DestroyNode(KNativePointer self, KInt node) {
    auto* s = reinterpret_cast<SceneState*>(self);
    s->backend->destroyNode(uint32_t(node));
}
KOALA_INTEROP_DIRECT_V2(SceneGraph_DestroyNode, KNativePointer, KInt)

void impl_SceneGraph_SetNodePosition(KNativePointer self, KInt node, KFloat x, KFloat y, KFloat z) {
    auto* s = reinterpret_cast<SceneState*>(self);
    s->backend->setNodePosition(uint32_t(node), x, y, z);
}
KOALA_INTEROP_DIRECT_V5(SceneGraph_SetNodePosition, KNativePointer, KInt, KFloat, KFloat, KFloat)

void impl_SceneGraph_SetNodeRotation(KNativePointer self, KInt node, KFloat x, KFloat y, KFloat z, KFloat w) {
    auto* s = reinterpret_cast<SceneState*>(self);
    s->backend->setNodeRotation(uint32_t(node), x, y, z, w);
}
KOALA_INTEROP_DIRECT_V6(SceneGraph_SetNodeRotation, KNativePointer, KInt, KFloat, KFloat, KFloat, KFloat)

void impl_SceneGraph_SetNodeScale(KNativePointer self, KInt node, KFloat x, KFloat y, KFloat z) {
    auto* s = reinterpret_cast<SceneState*>(self);
    s->backend->setNodeScale(uint32_t(node), x, y, z);
}
KOALA_INTEROP_DIRECT_V5(SceneGraph_SetNodeScale, KNativePointer, KInt, KFloat, KFloat, KFloat)

void impl_SceneGraph_SetNodeParent(KNativePointer self, KInt node, KInt parent) {
    auto* s = reinterpret_cast<SceneState*>(self);
    s->backend->setNodeParent(uint32_t(node), uint32_t(parent));
}
KOALA_INTEROP_DIRECT_V3(SceneGraph_SetNodeParent, KNativePointer, KInt, KInt)

void impl_SceneGraph_AddLight(KNativePointer self, KInt node, KInt type, KFloat intensity,
                         KFloat r, KFloat g, KFloat b) {
    auto* s = reinterpret_cast<SceneState*>(self);
    s->backend->addLight(uint32_t(node), int(type), intensity, r, g, b);
}
KOALA_INTEROP_DIRECT_V7(SceneGraph_AddLight, KNativePointer, KInt, KInt, KFloat, KFloat, KFloat, KFloat)

void impl_SceneGraph_SetLightIntensity(KNativePointer self, KInt node, KFloat intensity) {
    auto* s = reinterpret_cast<SceneState*>(self);
    s->backend->setLightIntensity(uint32_t(node), intensity);
}
KOALA_INTEROP_DIRECT_V3(SceneGraph_SetLightIntensity, KNativePointer, KInt, KFloat)

void impl_SceneGraph_SetLightColor(KNativePointer self, KInt node, KFloat r, KFloat g, KFloat b) {
    auto* s = reinterpret_cast<SceneState*>(self);
    s->backend->setLightColor(uint32_t(node), r, g, b);
}
KOALA_INTEROP_DIRECT_V5(SceneGraph_SetLightColor, KNativePointer, KInt, KFloat, KFloat, KFloat)

void impl_SceneGraph_SetCameraPosition(KNativePointer self, KFloat x, KFloat y, KFloat z) {
    auto* s = reinterpret_cast<SceneState*>(self);
    s->backend->setCameraPosition(x, y, z);
}
KOALA_INTEROP_DIRECT_V4(SceneGraph_SetCameraPosition, KNativePointer, KFloat, KFloat, KFloat)

void impl_SceneGraph_SetCameraRotation(KNativePointer self, KFloat x, KFloat y, KFloat z, KFloat w) {
    auto* s = reinterpret_cast<SceneState*>(self);
    s->backend->setCameraRotation(x, y, z, w);
}
KOALA_INTEROP_DIRECT_V5(SceneGraph_SetCameraRotation, KNativePointer, KFloat, KFloat, KFloat, KFloat)

void impl_SceneGraph_SetCameraProjection(KNativePointer self, KFloat fovY, KFloat near, KFloat far) {
    auto* s = reinterpret_cast<SceneState*>(self);
    s->backend->setCameraProjection(fovY, near, far);
}
KOALA_INTEROP_DIRECT_V4(SceneGraph_SetCameraProjection, KNativePointer, KFloat, KFloat, KFloat)

void impl_SceneGraph_SetClearColor(KNativePointer self, KFloat r, KFloat g, KFloat b, KFloat a) {
    auto* s = reinterpret_cast<SceneState*>(self);
    s->backend->setClearColor(r, g, b, a);
}
KOALA_INTEROP_DIRECT_V5(SceneGraph_SetClearColor, KNativePointer, KFloat, KFloat, KFloat, KFloat)

void impl_SceneGraph_SetCameraLookAt(KNativePointer self, KFloat ex, KFloat ey, KFloat ez,
        KFloat cx, KFloat cy, KFloat cz, KFloat ux, KFloat uy, KFloat uz) {
    auto* s = reinterpret_cast<SceneState*>(self);
    s->backend->setCameraLookAt(ex, ey, ez, cx, cy, cz, ux, uy, uz);
}
KOALA_INTEROP_DIRECT_V10(SceneGraph_SetCameraLookAt, KNativePointer,
    KFloat, KFloat, KFloat, KFloat, KFloat, KFloat, KFloat, KFloat, KFloat)

KInt impl_SceneGraph_LoadModel(KNativePointer self, KInt node, const KStringPtr& source) {
    auto* s = reinterpret_cast<SceneState*>(self);
    if (source.isNull()) return KInt(-1);
    return KInt(s->backend->loadModel(uint32_t(node), source.c_str()));
}
KOALA_INTEROP_3(SceneGraph_LoadModel, KInt, KNativePointer, KInt, KStringPtr)

void impl_SceneGraph_DestroyModel(KNativePointer self, KInt model) {
    auto* s = reinterpret_cast<SceneState*>(self);
    s->backend->destroyModel(int32_t(model));
}
KOALA_INTEROP_DIRECT_V2(SceneGraph_DestroyModel, KNativePointer, KInt)

void impl_SceneGraph_CreatePrimitive(KNativePointer self, KInt node, KInt type) {
    auto* s = reinterpret_cast<SceneState*>(self);
    s->backend->createPrimitive(uint32_t(node), int(type));
}
KOALA_INTEROP_DIRECT_V3(SceneGraph_CreatePrimitive, KNativePointer, KInt, KInt)

void impl_SceneGraph_SetPrimitiveMaterial(KNativePointer self, KInt node, KFloat r, KFloat g,
        KFloat b, KFloat metallic, KFloat roughness) {
    auto* s = reinterpret_cast<SceneState*>(self);
    s->backend->setPrimitiveMaterial(uint32_t(node), r, g, b, metallic, roughness);
}
KOALA_INTEROP_DIRECT_V7(SceneGraph_SetPrimitiveMaterial, KNativePointer, KInt, KFloat, KFloat, KFloat, KFloat, KFloat)

void impl_SceneGraph_SetEnvironmentIntensity(KNativePointer self, KFloat intensity) {
    auto* s = reinterpret_cast<SceneState*>(self);
    s->backend->setEnvironmentIntensity(intensity);
}
KOALA_INTEROP_DIRECT_V2(SceneGraph_SetEnvironmentIntensity, KNativePointer, KFloat)

KInt impl_SceneGraph_Render(KNativePointer self, KNativePointer output, KInt capacity) {
    auto* s = reinterpret_cast<SceneState*>(self);
    return KInt(s->backend->render(reinterpret_cast<uint8_t*>(output), size_t(capacity)));
}
KOALA_INTEROP_DIRECT_3(SceneGraph_Render, KInt, KNativePointer, KNativePointer, KInt)

void impl_SceneGraph_Resize(KNativePointer self, KInt width, KInt height) {
    auto* s = reinterpret_cast<SceneState*>(self);
    s->backend->resize(uint32_t(width), uint32_t(height));
}
KOALA_INTEROP_DIRECT_V3(SceneGraph_Resize, KNativePointer, KInt, KInt)
