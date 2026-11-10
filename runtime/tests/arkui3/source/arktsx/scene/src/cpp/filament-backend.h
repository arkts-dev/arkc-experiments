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

#ifndef SCENE_FILAMENT_BACKEND_H
#define SCENE_FILAMENT_BACKEND_H

#include "scene-backend.h"

#include <memory>

namespace scene {

// SceneBackend implementation over Filament (OpenGL). Owns the Filament
// Engine/Renderer/Scene/View/Camera and renders into an offscreen color texture
// read back to RGBA8 on render(). Linux x64 only for now.
class FilamentBackend : public SceneBackend {
public:
    FilamentBackend();
    ~FilamentBackend() override;

    bool init(uint32_t width, uint32_t height) override;
    void resize(uint32_t width, uint32_t height) override;
    uint32_t createNode() override;
    void destroyNode(uint32_t node) override;
    void setNodePosition(uint32_t node, float x, float y, float z) override;
    void setNodeRotation(uint32_t node, float x, float y, float z, float w) override;
    void setNodeScale(uint32_t node, float x, float y, float z) override;
    void setNodeParent(uint32_t node, uint32_t parent) override;
    void addLight(uint32_t node, int type, float intensity, float r, float g, float b) override;
    void setLightIntensity(uint32_t node, float intensity) override;
    void setLightColor(uint32_t node, float r, float g, float b) override;
    void setCameraPosition(float x, float y, float z) override;
    void setCameraRotation(float x, float y, float z, float w) override;
    void setCameraProjection(float fovY, float near, float far) override;
    void setCameraLookAt(float ex, float ey, float ez,
        float cx, float cy, float cz, float ux, float uy, float uz) override;
    int32_t loadModel(uint32_t node, const char* source) override;
    void destroyModel(int32_t model) override;
    void createPrimitive(uint32_t node, int type) override;
    void setPrimitiveMaterial(uint32_t node, float r, float g, float b,
            float metallic, float roughness) override;
    void setEnvironmentIntensity(float intensity) override;
    void setClearColor(float r, float g, float b, float a) override;
    int render(uint8_t* out, size_t capacity) override;

private:
    struct Impl;
    std::unique_ptr<Impl> mImpl;
};

} // namespace scene

#endif // SCENE_FILAMENT_BACKEND_H
