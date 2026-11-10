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

#ifndef SCENE_BACKEND_H
#define SCENE_BACKEND_H

#include <cstddef>
#include <cstdint>

namespace scene {

// Backend-neutral 3D scene-graph surface. The IDL exposes only these concepts;
// FilamentBackend is the first implementation (another backend can be swapped
// in without changing the ArkTS-facing API). All methods are synchronous and
// called on the engine's thread.
class SceneBackend {
public:
    virtual ~SceneBackend() = default;

    // Creates the engine, renderer, scene, view, camera and the offscreen
    // render target at (width, height). Returns false if the engine (and thus
    // the scene) could not be created.
    virtual bool init(uint32_t width, uint32_t height) = 0;

    // Rebuilds the offscreen color/depth surfaces at the new size.
    virtual void resize(uint32_t width, uint32_t height) = 0;

    // Returns an opaque node handle (a Filament entity id on the first backend).
    virtual uint32_t createNode() = 0;
    virtual void destroyNode(uint32_t node) = 0;

    virtual void setNodePosition(uint32_t node, float x, float y, float z) = 0;
    // quat is (x, y, z, w).
    virtual void setNodeRotation(uint32_t node, float x, float y, float z, float w) = 0;
    virtual void setNodeScale(uint32_t node, float x, float y, float z) = 0;
    // Reparents `node` under `parent`; parent = 0 attaches to the scene root.
    virtual void setNodeParent(uint32_t node, uint32_t parent) = 0;

    virtual void addLight(uint32_t node, int type, float intensity, float r, float g, float b) = 0;
    // Updates an existing light (created via addLight) on `node`.
    virtual void setLightIntensity(uint32_t node, float intensity) = 0;
    virtual void setLightColor(uint32_t node, float r, float g, float b) = 0;

    virtual void setCameraPosition(float x, float y, float z) = 0;
    // quat is (x, y, z, w).
    virtual void setCameraRotation(float x, float y, float z, float w) = 0;
    virtual void setCameraProjection(float fovY, float near, float far) = 0;
    // Positions the camera looking from (ex,ey,ez) at (cx,cy,cz) with the given
    // up vector. A convenience over setCameraPosition/setCameraRotation for
    // orbit/pan controllers.
    virtual void setCameraLookAt(float ex, float ey, float ez,
        float cx, float cy, float cz, float ux, float uy, float uz) = 0;

    // Loads a self-contained glTF (GLB) model from a filesystem path onto the
    // given node. Returns a model handle (>= 0) or -1 on failure.
    virtual int32_t loadModel(uint32_t node, const char* source) = 0;
    virtual void destroyModel(int32_t model) = 0;

    // Creates a procedural primitive (0 = cube, 1 = cone, 2 = cylinder,
    // 3 = sphere) on the node, replacing any existing renderable.
    virtual void createPrimitive(uint32_t node, int type) = 0;

    // Sets the PBR material parameters of a primitive's renderable (color sRGB,
    // metallic/roughness linear, all in [0, 1]).
    virtual void setPrimitiveMaterial(uint32_t node, float r, float g, float b,
            float metallic, float roughness) = 0;

    // Scales the ambient (IBL irradiance) contribution; 0 disables ambient.
    virtual void setEnvironmentIntensity(float intensity) = 0;

    virtual void setClearColor(float r, float g, float b, float a) = 0;

    // Renders one frame into `out` (RGBA8, width*height*4 bytes). Returns the
    // number of bytes written, or < 0 on failure.
    virtual int render(uint8_t* out, size_t capacity) = 0;
};

} // namespace scene

#endif // SCENE_BACKEND_H
