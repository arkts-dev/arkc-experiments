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

#include "filament-backend.h"

#include <filament/Engine.h>
#include <filament/Renderer.h>
#include <filament/Scene.h>
#include <filament/View.h>
#include <filament/Camera.h>
#include <filament/Skybox.h>
#include <filament/SwapChain.h>
#include <filament/RenderTarget.h>
#include <filament/Texture.h>
#include <filament/TransformManager.h>
#include <filament/LightManager.h>
#include <filament/Viewport.h>
#include <filament/IndirectLight.h>
#include <filament/VertexBuffer.h>
#include <filament/IndexBuffer.h>
#include <filament/RenderableManager.h>
#include <filament/Box.h>
#include <geometry/SurfaceOrientation.h>
#include <backend/PixelBufferDescriptor.h>
#include <utils/EntityManager.h>

#include <gltfio/AssetLoader.h>
#include <gltfio/ResourceLoader.h>
#include <gltfio/TextureProvider.h>
#include <gltfio/MaterialProvider.h>
#include <gltfio/FilamentAsset.h>
#include <gltfio/materials/uberarchive.h>

#include <array>
#include <cstdlib>
#include <cstring>
#include <vector>
#include <unordered_map>
#include <algorithm>
#include <cmath>

#include <fcntl.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>

// gltfio headers live under `filament::gltfio`; the alias keeps the backend
// readable without re-qualifying every loader type.
namespace gltfio = filament::gltfio;

namespace scene {

namespace {

// Quaternions cross the IDL as (x, y, z, w); Filament stores (w, x, y, z).
filament::math::quatf makeQuat(const float* xyzW) {
    return filament::math::quatf{ xyzW[3], xyzW[0], xyzW[1], xyzW[2] };
}

// Hard cap on a single GLB asset (128 MiB) so a hostile or corrupt path can't
// trigger an unbounded mapping; the demo assets are single-digit MiB.
constexpr int64_t kMaxModelBytes = 128LL * 1024 * 1024;

// Exposure applied before tone mapping. ACES rolls off everything above ~1.0,
// so cranking physical light intensities barely shows; this is the lever that
// actually brightens the picture.
constexpr float sceneExposure = 1.0f;

// Narkowicz fitted ACES; maps scene-linear HDR to [0, 1] display linear.
float acesTonemap(float x) {
    x = std::max(0.0f, x * sceneExposure);
    const float a = 2.51f, b = 0.03f, c = 2.43f, d = 0.59f, e = 0.14f;
    return std::min(1.0f, (x * (a * x + b)) / (x * (c * x + d) + e));
}

// The color target is RGBA8 (scene-linear, clamped to [0, 1] by the UNORM
// attachment), so a UBYTE readback is lossless relative to the attachment and
// a FLOAT readback buys no extra precision. A single 256-entry LUT folds
// exposure + ACES + linear->sRGB so the readback is tonemapped with one table
// lookup per channel (Skia treats the wrapped buffer as sRGB). Function-local
// static: built once, thread-safely, instead of a mutable file-scope array
// that races if two engines init concurrently.
const std::array<uint8_t, 256>& acesSrgbLut() {
    static const std::array<uint8_t, 256> lut = [] {
        std::array<uint8_t, 256> t{};
        for (int i = 0; i < 256; i++) {
            const float display = acesTonemap(float(i) / 255.0f);
            const float srgb = display <= 0.0031308f ? 12.92f * display
                : 1.055f * std::pow(display, 1.0f / 2.4f) - 0.055f;
            t[i] = uint8_t(std::lround(std::max(0.0f, std::min(1.0f, srgb)) * 255.0f));
        }
        return t;
    }();
    return lut;
}

// A read-only, whole-file mapping. gltfio's AssetLoader references the source
// bytes until releaseSourceData() is called (after loadResources), so the
// mapping outlives the parse and is torn down by the destructor once the
// asset no longer points at it. Mapping the file instead of buffering it into
// a heap vector avoids a full copy for the (multi-MiB) GLB payloads.
class MappedFile {
public:
    MappedFile() = default;
    MappedFile(const MappedFile&) = delete;
    MappedFile& operator=(const MappedFile&) = delete;

    ~MappedFile() {
        if (data_ != MAP_FAILED) ::munmap(data_, size_);
        if (fd_ >= 0) ::close(fd_);
    }

    // Maps `path` read-only into `out`; returns false on any failure (missing
    // file, unreadable, empty, over the size cap, or mmap itself).
    static bool open(const char* path, MappedFile& out) {
        int fd = ::open(path, O_RDONLY);
        if (fd < 0) return false;
        struct stat st{};
        if (::fstat(fd, &st) != 0 || st.st_size <= 0 || st.st_size > kMaxModelBytes) {
            ::close(fd);
            return false;
        }
        void* data = ::mmap(nullptr, size_t(st.st_size), PROT_READ, MAP_PRIVATE, fd, 0);
        if (data == MAP_FAILED) {
            ::close(fd);
            return false;
        }
        out.fd_ = fd;
        out.data_ = data;
        out.size_ = size_t(st.st_size);
        return true;
    }

    const void* data() const { return data_; }
    size_t size() const { return size_; }

private:
    int fd_ = -1;
    void* data_ = MAP_FAILED;
    size_t size_ = 0;
};

// Procedural primitives (flat-shaded): positions + normals + uint16 indices.
// Geometry is generated CPU-side and uploaded as a VertexBuffer + IndexBuffer
// by createPrimitive.
constexpr float kPi = 3.14159265f;

filament::math::float3 crossProduct(filament::math::float3 a, filament::math::float3 b) {
    return { a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x };
}

filament::math::float3 normalizeVec(filament::math::float3 v) {
    const float len = std::sqrt(v.x * v.x + v.y * v.y + v.z * v.z);
    if (len <= 0.0f) return v;
    return { v.x / len, v.y / len, v.z / len };
}

// Copies a vector's data into a heap buffer and frees it only after the driver
// has consumed it. Filament's OpenGL driver executes glBufferData at the next
// flush (inside render()), which is *after* createPrimitive returns -- so the
// source vector must not be freed before then, or the GPU reads dangling
// memory and the primitive renders as garbage.
template <typename T>
static filament::VertexBuffer::BufferDescriptor retainedBuffer(const std::vector<T>& data) {
    const size_t bytes = data.size() * sizeof(T);
    void* copy = ::malloc(bytes);
    std::memcpy(copy, data.data(), bytes);
    return filament::VertexBuffer::BufferDescriptor(copy, bytes,
        [](void* buffer, size_t, void*) { ::free(buffer); });
}

struct PrimitiveVertex {
    filament::math::float3 position;
    filament::math::float3 normal;
};

struct PrimitiveMesh {
    std::vector<PrimitiveVertex> vertices;
    std::vector<uint16_t> indices;

    // Adds a triangle wound counter-clockwise (front face outward); the normal
    // is derived from the winding so lighting and culling always agree.
    void tri(filament::math::float3 a, filament::math::float3 b, filament::math::float3 c) {
        filament::math::float3 n = normalizeVec(crossProduct(b - a, c - a));
        uint16_t base = uint16_t(vertices.size());
        vertices.push_back({ a, n });
        vertices.push_back({ b, n });
        vertices.push_back({ c, n });
        indices.push_back(base);
        indices.push_back(uint16_t(base + 1));
        indices.push_back(uint16_t(base + 2));
    }

    void quad(filament::math::float3 a, filament::math::float3 b,
            filament::math::float3 c, filament::math::float3 d) {
        tri(a, b, c);
        tri(a, c, d);
    }
};

PrimitiveMesh makeCube(float size) {
    using namespace filament::math;
    PrimitiveMesh m;
    const float h = size * 0.5f;
    m.quad({ h, -h, -h }, { h, h, -h }, { h, h, h }, { h, -h, h }); // +X
    m.quad({ -h, -h, h }, { -h, h, h }, { -h, h, -h }, { -h, -h, -h }); // -X
    m.quad({ -h, h, -h }, { -h, h, h }, { h, h, h }, { h, h, -h }); // +Y
    m.quad({ -h, -h, h }, { -h, -h, -h }, { h, -h, -h }, { h, -h, h }); // -Y
    m.quad({ -h, -h, h }, { h, -h, h }, { h, h, h }, { -h, h, h }); // +Z
    m.quad({ h, -h, -h }, { -h, -h, -h }, { -h, h, -h }, { h, h, -h }); // -Z
    return m;
}

PrimitiveMesh makeCone(int segments, float radius, float height) {
    using namespace filament::math;
    PrimitiveMesh m;
    const float halfH = height * 0.5f;
    const float3 apex = { 0, halfH, 0 };
    const float3 center = { 0, -halfH, 0 };
    for (int i = 0; i < segments; i++) {
        const float a0 = 2.0f * kPi * float(i) / float(segments);
        const float a1 = 2.0f * kPi * float(i + 1) / float(segments);
        const float3 p0 = { radius * std::cos(a0), -halfH, radius * std::sin(a0) };
        const float3 p1 = { radius * std::cos(a1), -halfH, radius * std::sin(a1) };
        m.tri(p0, apex, p1);      // side, CCW
        m.tri(p0, p1, center);    // base, CCW (normal -Y)
    }
    return m;
}

PrimitiveMesh makeCylinder(int segments, float radius, float height) {
    using namespace filament::math;
    PrimitiveMesh m;
    const float halfH = height * 0.5f;
    for (int i = 0; i < segments; i++) {
        const float a0 = 2.0f * kPi * float(i) / float(segments);
        const float a1 = 2.0f * kPi * float(i + 1) / float(segments);
        const float3 top0 = { radius * std::cos(a0), halfH, radius * std::sin(a0) };
        const float3 top1 = { radius * std::cos(a1), halfH, radius * std::sin(a1) };
        const float3 bot0 = { radius * std::cos(a0), -halfH, radius * std::sin(a0) };
        const float3 bot1 = { radius * std::cos(a1), -halfH, radius * std::sin(a1) };
        m.quad(top0, top1, bot1, bot0);          // side, CCW
        m.tri(top0, { 0, halfH, 0 }, top1);      // top cap (normal +Y)
        m.tri(bot0, bot1, { 0, -halfH, 0 });     // bottom cap (normal -Y)
    }
    return m;
}

PrimitiveMesh makeSphere(int latBands, int lonBands, float radius) {
    using namespace filament::math;
    PrimitiveMesh m;
    for (int lat = 0; lat < latBands; lat++) {
        const float t0 = kPi * float(lat) / float(latBands);
        const float t1 = kPi * float(lat + 1) / float(latBands);
        for (int lon = 0; lon < lonBands; lon++) {
            const float p0 = 2.0f * kPi * float(lon) / float(lonBands);
            const float p1 = 2.0f * kPi * float(lon + 1) / float(lonBands);
            const float3 v00 = { radius * std::sin(t0) * std::cos(p0), radius * std::cos(t0), radius * std::sin(t0) * std::sin(p0) };
            const float3 v01 = { radius * std::sin(t0) * std::cos(p1), radius * std::cos(t0), radius * std::sin(t0) * std::sin(p1) };
            const float3 v10 = { radius * std::sin(t1) * std::cos(p0), radius * std::cos(t1), radius * std::sin(t1) * std::sin(p0) };
            const float3 v11 = { radius * std::sin(t1) * std::cos(p1), radius * std::cos(t1), radius * std::sin(t1) * std::sin(p1) };
            m.quad(v00, v01, v11, v10);
        }
    }
    return m;
}

} // namespace

struct FilamentBackend::Impl {
    filament::Engine* engine = nullptr;
    filament::Renderer* renderer = nullptr;
    filament::Scene* scene = nullptr;
    filament::View* view = nullptr;
    filament::Camera* camera = nullptr;
    filament::Skybox* skybox = nullptr;
    filament::SwapChain* swapChain = nullptr;
    filament::RenderTarget* renderTarget = nullptr;
    filament::Texture* colorTexture = nullptr;
    filament::Texture* depthTexture = nullptr;

    // gltfio model pipeline. materialProvider/assetLoader/resourceLoader are
    // created once and shared by all models; indirectLight provides the ambient
    // irradiance floor so metals are not pitch black under direct lights alone.
    gltfio::MaterialProvider* materialProvider = nullptr;
    gltfio::AssetLoader* assetLoader = nullptr;
    gltfio::ResourceLoader* resourceLoader = nullptr;
    // Decodes embedded PNG/JPEG textures; without it glTF assets load entirely
    // untextured ("Missing texture provider for image/png").
    gltfio::TextureProvider* stbProvider = nullptr;
    filament::IndirectLight* indirectLight = nullptr;

    struct Model {
        gltfio::FilamentAsset* asset = nullptr;
        gltfio::AssetLoader* assetLoader = nullptr;
        gltfio::ResourceLoader* resourceLoader = nullptr;
        gltfio::MaterialProvider* materialProvider = nullptr;
        gltfio::TextureProvider* stbProvider = nullptr;
        uint32_t node = 0;
    };
    std::unordered_map<uint32_t, Model> models;
    // Models detached from the scene this frame but not yet destroyed; they are
    // torn down at the end of the next render(), after flushAndWait() has
    // drained the command stream (see destroyModel / destroyPendingModels).
    std::vector<uint32_t> pendingDestroys;
    uint32_t nextModelId = 1;
    // MaterialInstance per primitive node (created by createPrimitive), tracked
    // so they are destroyed before the material provider tears down -- Filament
    // forbids destroying a material while instances of it are still alive.
    std::unordered_map<uint32_t, filament::MaterialInstance*> primitiveMaterials;

    utils::Entity cameraEntity;
    uint32_t width = 0;
    uint32_t height = 0;

    // Per-node transform components (nodes hold no geometry yet in Phase 1, but
    // their transforms must be tracked so Phase 2 geometry can attach to them).
    struct TransformState {
        float pos[3] = { 0, 0, 0 };
        float quat[4] = { 0, 0, 0, 1 }; // (x, y, z, w)
        float scale[3] = { 1, 1, 1 };
    };
    std::unordered_map<uint32_t, TransformState> transforms;
    // Parent links tracked alongside TransformManager so setNodeParent can
    // reject cycles before they corrupt the transform graph.
    std::unordered_map<uint32_t, uint32_t> parents;

    // Camera pose, tracked separately so partial updates recompose cleanly.
    float cameraPos[3] = { 0, 0, 3 };
    float cameraQuat[4] = { 0, 0, 0, 1 };
    float cameraFovY = 60.0f;
    float cameraNear = 0.1f;
    float cameraFar = 100.0f;

    ~Impl() {
        if (!engine) return;

        // Models reference the scene and their per-model loaders; destroy them
        // first. Switched-away models are kept alive until here (see
        // destroyModel), so this is their real teardown.
        for (auto& entry : models) {
            Impl::Model& m = entry.second;
            if (m.asset) {
                scene->removeEntities(m.asset->getEntities(), m.asset->getEntityCount());
                m.assetLoader->destroyAsset(m.asset);
            }
            if (m.resourceLoader) delete m.resourceLoader;
            if (m.stbProvider) delete m.stbProvider;
            if (m.assetLoader) gltfio::AssetLoader::destroy(&m.assetLoader);
            if (m.materialProvider) delete m.materialProvider;
        }
        models.clear();
        if (assetLoader) gltfio::AssetLoader::destroy(&assetLoader);
        if (resourceLoader) delete resourceLoader;
        // The stb texture decoder is owned here (ResourceLoader only borrows
        // it); delete after the loader so its background threads are reaped.
        if (stbProvider) delete stbProvider;
        auto& rm = engine->getRenderableManager();
        for (auto& entry : primitiveMaterials) {
            utils::Entity e = utils::Entity::import(int32_t(entry.first));
            if (rm.hasComponent(e)) rm.destroy(e);
        }
        for (auto& entry : primitiveMaterials) {
            if (entry.second) engine->destroy(entry.second);
        }
        primitiveMaterials.clear();
        if (materialProvider) {
            materialProvider->destroyMaterials();
            delete materialProvider;
        }

        if (colorTexture) engine->destroy(colorTexture);
        if (depthTexture) engine->destroy(depthTexture);
        if (renderTarget) engine->destroy(renderTarget);
        if (swapChain) engine->destroy(swapChain);
        if (skybox) engine->destroy(skybox);
        if (indirectLight) engine->destroy(indirectLight);
        engine->destroyCameraComponent(cameraEntity);
        utils::EntityManager::get().destroy(cameraEntity);
        if (view) engine->destroy(view);
        if (scene) engine->destroy(scene);
        if (renderer) engine->destroy(renderer);
        filament::Engine::destroy(&engine);
    }

    // Rebuilds the offscreen color+depth textures and render target at the
    // current width/height, and rewires the view + swapchain.
    void rebuildSurfaces() {
        engine->destroy(colorTexture);
        engine->destroy(depthTexture);
        engine->destroy(renderTarget);
        engine->destroy(swapChain);

        colorTexture = filament::Texture::Builder()
            .width(width).height(height).levels(1)
            .usage(filament::Texture::Usage::COLOR_ATTACHMENT |
                   filament::Texture::Usage::SAMPLEABLE |
                   filament::Texture::Usage::BLIT_SRC)
            .format(filament::Texture::InternalFormat::RGBA8)
            .build(*engine);
        depthTexture = filament::Texture::Builder()
            .width(width).height(height).levels(1)
            .usage(filament::Texture::Usage::DEPTH_ATTACHMENT)
            .format(filament::Texture::InternalFormat::DEPTH24)
            .build(*engine);
        renderTarget = filament::RenderTarget::Builder()
            .texture(filament::RenderTarget::AttachmentPoint::COLOR0, colorTexture)
            .texture(filament::RenderTarget::AttachmentPoint::DEPTH, depthTexture)
            .build(*engine);
        view->setRenderTarget(renderTarget);
        view->setViewport(filament::Viewport{ 0, 0, width, height });

        swapChain = engine->createSwapChain(width, height);
        applyCameraProjection();
    }

    void applyCameraProjection() {
        camera->setProjection(double(cameraFovY), double(width) / double(height),
            double(cameraNear), double(cameraFar), filament::Camera::Fov::VERTICAL);
    }

    void applyCameraModel() {
        filament::math::mat4f model =
            filament::math::mat4f::translation(
                filament::math::float3{ cameraPos[0], cameraPos[1], cameraPos[2] }) *
            filament::math::mat4f(makeQuat(cameraQuat));
        camera->setModelMatrix(model);
    }

    void applyNodeTransform(uint32_t node) {
        auto it = transforms.find(node);
        if (it == transforms.end()) return;
        const TransformState& t = it->second;
        utils::Entity e = utils::Entity::import(int32_t(node));
        auto& tcm = engine->getTransformManager();
        if (!tcm.hasComponent(e)) return;
        filament::math::mat4f m =
            filament::math::mat4f::translation(
                filament::math::float3{ t.pos[0], t.pos[1], t.pos[2] }) *
            filament::math::mat4f(makeQuat(t.quat)) *
            filament::math::mat4f::scaling(
                filament::math::float3{ t.scale[0], t.scale[1], t.scale[2] });
        tcm.setTransform(tcm.getInstance(e), m);
        // Lights: nothing else to do — Filament derives the light's world
        // direction/position from this transform when the scene gathers
        // lights each frame (local direction is the (0,-1,0) reference).
    }

    // Destroys models queued by destroyModel. Called at the end of render(),
    // after flushAndWait() has drained the command stream, so a destroyed
    // model's GPU resources (textures, buffers) are never freed while the
    // freshly-loaded model is still uploading/using theirs.
    void destroyPendingModels() {
        for (uint32_t id : pendingDestroys) {
            auto it = models.find(id);
            if (it == models.end()) continue;
            Model& m = it->second;
            if (m.asset) m.assetLoader->destroyAsset(m.asset);
            if (m.resourceLoader) delete m.resourceLoader;
            if (m.stbProvider) delete m.stbProvider;
            if (m.assetLoader) gltfio::AssetLoader::destroy(&m.assetLoader);
            if (m.materialProvider) delete m.materialProvider;
            models.erase(it);
        }
        pendingDestroys.clear();
    }
};

FilamentBackend::FilamentBackend() : mImpl(std::make_unique<Impl>()) {}
FilamentBackend::~FilamentBackend() = default;

bool FilamentBackend::init(uint32_t width, uint32_t height) {
    Impl& im = *mImpl;
    im.engine = filament::Engine::create(filament::Engine::Backend::OPENGL);
    if (!im.engine) return false;

    im.width = width;
    im.height = height;
    im.renderer = im.engine->createRenderer();
    im.scene = im.engine->createScene();
    im.view = im.engine->createView();

    im.cameraEntity = utils::EntityManager::get().create();
    im.camera = im.engine->createCamera(im.cameraEntity);

    // gltfio model pipeline (ubershaders avoid runtime material compilation).
    im.materialProvider = gltfio::createUbershaderProvider(
        im.engine, UBERARCHIVE_DEFAULT_DATA, UBERARCHIVE_DEFAULT_SIZE);
    gltfio::AssetConfiguration assetConfig{};
    assetConfig.engine = im.engine;
    assetConfig.materials = im.materialProvider;
    im.assetLoader = gltfio::AssetLoader::create(assetConfig);
    gltfio::ResourceConfiguration resourceConfig{};
    resourceConfig.engine = im.engine;
    resourceConfig.normalizeSkinningWeights = true;
    im.resourceLoader = new gltfio::ResourceLoader(resourceConfig);
    im.stbProvider = gltfio::createStbProvider(im.engine);
    im.resourceLoader->addTextureProvider("image/png", im.stbProvider);
    im.resourceLoader->addTextureProvider("image/jpeg", im.stbProvider);

    // Ambient irradiance floor (uniform SH band) so metals render instead of
    // clipping to black under direct lights alone; intensity is tunable.
    filament::math::float3 ambientIrradiance{ 0.15f, 0.15f, 0.15f };
    im.indirectLight = filament::IndirectLight::Builder()
        .irradiance(1, &ambientIrradiance)
        .intensity(30000.0f)
        .build(*im.engine);
    im.scene->setIndirectLight(im.indirectLight);

    // Clear an opaque view's background via a solid-color skybox (Renderer
    // ClearOptions clears the swapchain, not a custom offscreen render target).
    im.skybox = filament::Skybox::Builder()
        .color(filament::math::float4{ 0, 0, 0, 1 })
        .build(*im.engine);
    im.scene->setSkybox(im.skybox);

    im.view->setScene(im.scene);
    im.view->setCamera(im.camera);
    // Post-processing stays off: render() reads back scene-linear HDR and
    // tone-maps + sRGB-encodes on the CPU. A UBYTE readback of the target
    // would clamp highlights before tonemapping (see render()).
    im.view->setPostProcessingEnabled(false);
    im.view->setDithering(filament::View::Dithering::NONE);

    im.rebuildSurfaces();
    if (!im.swapChain) return false;

    im.applyCameraProjection();
    im.applyCameraModel();
    return true;
}

void FilamentBackend::resize(uint32_t width, uint32_t height) {
    Impl& im = *mImpl;
    if (width == im.width && height == im.height) return;
    im.width = width;
    im.height = height;
    im.rebuildSurfaces();
}

uint32_t FilamentBackend::createNode() {
    Impl& im = *mImpl;
    utils::Entity e = utils::EntityManager::get().create();
    im.engine->getTransformManager().create(e);
    uint32_t id = uint32_t(e.getId());
    im.transforms.emplace(id, Impl::TransformState{});
    return id;
}

void FilamentBackend::destroyNode(uint32_t node) {
    Impl& im = *mImpl;
    im.transforms.erase(node);
    im.parents.erase(node);
    // Drop any dangling links that pointed at the destroyed node.
    for (auto it = im.parents.begin(); it != im.parents.end();) {
        if (it->second == node) it = im.parents.erase(it);
        else ++it;
    }
    utils::Entity e = utils::Entity::import(int32_t(node));
    auto& tcm = im.engine->getTransformManager();
    if (tcm.hasComponent(e)) tcm.destroy(e);
    auto& lm = im.engine->getLightManager();
    if (lm.hasComponent(e)) lm.destroy(e);
    auto& rm = im.engine->getRenderableManager();
    if (rm.hasComponent(e)) rm.destroy(e);
    auto it = im.primitiveMaterials.find(node);
    if (it != im.primitiveMaterials.end()) {
        im.engine->destroy(it->second);
        im.primitiveMaterials.erase(it);
    }
    utils::EntityManager::get().destroy(e);
}

void FilamentBackend::setNodePosition(uint32_t node, float x, float y, float z) {
    Impl& im = *mImpl;
    auto it = im.transforms.find(node);
    if (it == im.transforms.end()) return;
    it->second.pos[0] = x; it->second.pos[1] = y; it->second.pos[2] = z;
    im.applyNodeTransform(node);
}

void FilamentBackend::setNodeRotation(uint32_t node, float x, float y, float z, float w) {
    Impl& im = *mImpl;
    auto it = im.transforms.find(node);
    if (it == im.transforms.end()) return;
    it->second.quat[0] = x; it->second.quat[1] = y; it->second.quat[2] = z; it->second.quat[3] = w;
    im.applyNodeTransform(node);
}

void FilamentBackend::setNodeScale(uint32_t node, float x, float y, float z) {
    Impl& im = *mImpl;
    auto it = im.transforms.find(node);
    if (it == im.transforms.end()) return;
    it->second.scale[0] = x; it->second.scale[1] = y; it->second.scale[2] = z;
    im.applyNodeTransform(node);
}

void FilamentBackend::setNodeParent(uint32_t node, uint32_t parent) {
    Impl& im = *mImpl;
    utils::Entity child = utils::Entity::import(int32_t(node));
    auto& tcm = im.engine->getTransformManager();
    if (!tcm.hasComponent(child)) return;
    auto childInst = tcm.getInstance(child);
    // Instance{} (null) is the scene root, so parent == 0 detaches the node.
    if (parent == 0) {
        im.parents.erase(node);
        tcm.setParent(childInst, filament::TransformManager::Instance{});
        return;
    }
    utils::Entity parentEntity = utils::Entity::import(int32_t(parent));
    if (!tcm.hasComponent(parentEntity)) return;
    // Reject cycles: walking up from `parent` must never reach `node`.
    for (uint32_t cur = parent; cur != 0;) {
        if (cur == node) return;
        auto it = im.parents.find(cur);
        if (it == im.parents.end()) break;
        cur = it->second;
    }
    im.parents[node] = parent;
    tcm.setParent(childInst, tcm.getInstance(parentEntity));
}

void FilamentBackend::addLight(uint32_t node, int type, float intensity, float r, float g, float b) {
    Impl& im = *mImpl;
    utils::Entity e = utils::Entity::import(int32_t(node));
    using Type = filament::LightManager::Type;
    Type lightType;
    switch (type) {
        case 1: lightType = Type::POINT; break;
        case 2: lightType = Type::SPOT; break;
        default: lightType = Type::DIRECTIONAL; break;
    }
    filament::LightManager::Builder builder(lightType);
    builder.color(filament::math::float3{ r, g, b });
    // Direction stays the LOCAL reference (0,-1,0) and position the LOCAL
    // origin: Filament multiplies both by the entity's world transform when
    // gathering lights each frame, so the node's transform alone aims/moves
    // the light. Writing rotated values here would rotate twice.
    if (lightType == Type::DIRECTIONAL) {
        builder.intensity(intensity); // lux
    } else {
        builder.intensityCandela(intensity);
        // Falloff defaults to 1 m, beyond which a point/spot light is EXACTLY
        // zero — cover studio-size stages.
        builder.falloff(20.0f);
    }
    builder.build(*im.engine, e);
    // A light only illuminates when its entity is part of the scene — the
    // component alone is not enough. Without this, every light is a no-op and
    // models render with only the ambient floor.
    im.scene->addEntity(e);
}

void FilamentBackend::setLightIntensity(uint32_t node, float intensity) {
    Impl& im = *mImpl;
    utils::Entity e = utils::Entity::import(int32_t(node));
    auto& lm = im.engine->getLightManager();
    if (!lm.hasComponent(e)) return;
    auto inst = lm.getInstance(e);
    if (lm.getType(inst) == filament::LightManager::Type::DIRECTIONAL) {
        lm.setIntensity(inst, intensity);
    } else {
        lm.setIntensityCandela(inst, intensity);
    }
}

void FilamentBackend::setLightColor(uint32_t node, float r, float g, float b) {
    Impl& im = *mImpl;
    utils::Entity e = utils::Entity::import(int32_t(node));
    auto& lm = im.engine->getLightManager();
    if (!lm.hasComponent(e)) return;
    lm.setColor(lm.getInstance(e), filament::math::float3{ r, g, b });
}

void FilamentBackend::setCameraPosition(float x, float y, float z) {
    Impl& im = *mImpl;
    im.cameraPos[0] = x; im.cameraPos[1] = y; im.cameraPos[2] = z;
    im.applyCameraModel();
}

void FilamentBackend::setCameraRotation(float x, float y, float z, float w) {
    Impl& im = *mImpl;
    im.cameraQuat[0] = x; im.cameraQuat[1] = y; im.cameraQuat[2] = z; im.cameraQuat[3] = w;
    im.applyCameraModel();
}

void FilamentBackend::setCameraProjection(float fovY, float near, float far) {
    Impl& im = *mImpl;
    im.cameraFovY = fovY;
    im.cameraNear = near;
    im.cameraFar = far;
    im.applyCameraProjection();
}

void FilamentBackend::setCameraLookAt(float ex, float ey, float ez,
        float cx, float cy, float cz, float ux, float uy, float uz) {
    mImpl->camera->lookAt(
        filament::math::double3{ double(ex), double(ey), double(ez) },
        filament::math::double3{ double(cx), double(cy), double(cz) },
        filament::math::double3{ double(ux), double(uy), double(uz) });
}

int32_t FilamentBackend::loadModel(uint32_t node, const char* source) {
    Impl& im = *mImpl;
    if (source == nullptr) return -1;
    MappedFile mapped;
    if (!MappedFile::open(source, mapped)) return -1;
    const uint8_t* bytes = static_cast<const uint8_t*>(mapped.data());

    // Per-load gltfio chain: a shared UbershaderProvider's material cache
    // leaks state across destroyAsset/createAsset cycles (a reloaded model
    // picked up the previous model's cached variants), so each model gets an
    // isolated provider/loader pair that dies with it.
    gltfio::MaterialProvider* materialProvider = gltfio::createUbershaderProvider(
        im.engine, UBERARCHIVE_DEFAULT_DATA, UBERARCHIVE_DEFAULT_SIZE);
    gltfio::AssetConfiguration assetConfig{};
    assetConfig.engine = im.engine;
    assetConfig.materials = materialProvider;
    gltfio::AssetLoader* assetLoader = gltfio::AssetLoader::create(assetConfig);
    gltfio::ResourceConfiguration resourceConfig{};
    resourceConfig.engine = im.engine;
    resourceConfig.normalizeSkinningWeights = true;
    gltfio::ResourceLoader* resourceLoader = new gltfio::ResourceLoader(resourceConfig);
    gltfio::TextureProvider* stbProvider = gltfio::createStbProvider(im.engine);
    resourceLoader->addTextureProvider("image/png", stbProvider);
    resourceLoader->addTextureProvider("image/jpeg", stbProvider);

    gltfio::FilamentAsset* asset = assetLoader->createAsset(bytes, uint32_t(mapped.size()));
    if (!asset) {
        delete resourceLoader;
        delete stbProvider;
        gltfio::AssetLoader::destroy(&assetLoader);
        materialProvider->destroyMaterials();
        delete materialProvider;
        return -1;
    }
    if (!resourceLoader->loadResources(asset)) {
        assetLoader->destroyAsset(asset);
        delete resourceLoader;
        delete stbProvider;
        gltfio::AssetLoader::destroy(&assetLoader);
        materialProvider->destroyMaterials();
        delete materialProvider;
        return -1;
    }
    asset->releaseSourceData();

    im.scene->addEntities(asset->getEntities(), asset->getEntityCount());

    // Reparent the asset's transform root under the owning node so the node's
    // position/rotation/scale moves the whole model.
    utils::Entity root = asset->getRoot();
    utils::Entity nodeEntity = utils::Entity::import(int32_t(node));
    auto& tcm = im.engine->getTransformManager();
    if (tcm.hasComponent(root) && tcm.hasComponent(nodeEntity)) {
        tcm.setParent(tcm.getInstance(root), tcm.getInstance(nodeEntity));
    }

    uint32_t modelId = im.nextModelId++;
    im.models.emplace(modelId, Impl::Model{ asset, assetLoader, resourceLoader, materialProvider, stbProvider, node });
    return int32_t(modelId);
}

void FilamentBackend::destroyModel(int32_t model) {
    Impl& im = *mImpl;
    auto it = im.models.find(uint32_t(model));
    if (it == im.models.end()) return;
    gltfio::FilamentAsset* asset = it->second.asset;
    // Detach the model from the scene so it stops rendering, and defer its
    // actual destruction to the end of the next render(). Filament's
    // destroyAsset frees GPU resources (textures, buffers) via deferred engine
    // commands, so destroying it here would race the next loadModel's freshly
    // uploaded resources. destroyPendingModels() tears it down after
    // flushAndWait() has drained the command stream.
    im.scene->removeEntities(asset->getEntities(), asset->getEntityCount());
    // The ArkTS layer destroys the owning node right after this call; detach
    // the asset root first so that node teardown doesn't orphan a child.
    utils::Entity root = asset->getRoot();
    auto& tcm = im.engine->getTransformManager();
    if (tcm.hasComponent(root)) {
        tcm.setParent(tcm.getInstance(root), filament::TransformManager::Instance{});
    }
    im.pendingDestroys.push_back(uint32_t(model));
}

void FilamentBackend::setEnvironmentIntensity(float intensity) {
    if (mImpl->indirectLight) mImpl->indirectLight->setIntensity(intensity);
}

void FilamentBackend::setClearColor(float r, float g, float b, float a) {
    mImpl->skybox->setColor(filament::math::float4{ r, g, b, a });
}

int FilamentBackend::render(uint8_t* out, size_t capacity) {
    Impl& im = *mImpl;
    const size_t pixels = size_t(im.width) * size_t(im.height);
    const size_t needed = pixels * 4;
    if (capacity < needed) return -1;
    if (!im.renderer->beginFrame(im.swapChain)) return -2;
    im.renderer->render(im.view);
    // The view runs without post-processing and the target is RGBA8, so the
    // attachment already holds scene-linear values clamped to [0, 1]; a UBYTE
    // readback is lossless against it. Tone-map + sRGB-encode in place via a
    // single combined LUT.
    im.renderer->readPixels(im.renderTarget, 0, 0, im.width, im.height,
        filament::backend::PixelBufferDescriptor(out, needed,
            filament::backend::PixelDataFormat::RGBA,
            filament::backend::PixelDataType::UBYTE));
    im.renderer->endFrame();
    im.engine->flushAndWait();
    im.destroyPendingModels();
    for (size_t i = 0; i < pixels; i++) {
        out[i * 4 + 0] = acesSrgbLut()[out[i * 4 + 0]];
        out[i * 4 + 1] = acesSrgbLut()[out[i * 4 + 1]];
        out[i * 4 + 2] = acesSrgbLut()[out[i * 4 + 2]];
        out[i * 4 + 3] = 255;
    }
    return int(needed);
}

void FilamentBackend::createPrimitive(uint32_t node, int type) {
    Impl& im = *mImpl;
    utils::Entity e = utils::Entity::import(int32_t(node));

    PrimitiveMesh mesh;
    switch (type) {
        case 0: mesh = makeCube(1.0f); break;
        case 1: mesh = makeCone(24, 0.7f, 1.2f); break;
        case 2: mesh = makeCylinder(24, 0.7f, 1.2f); break;
        case 3: mesh = makeSphere(16, 24, 0.9f); break;
        default: return;
    }
    if (mesh.vertices.empty()) return;

    // The TANGENTS attribute packs the tangent frame (including the normal) as
    // a quaternion; SurfaceOrientation derives it from the flat-shaded normals.
    std::vector<filament::math::float3> normals(mesh.vertices.size());
    for (size_t i = 0; i < mesh.vertices.size(); i++) normals[i] = mesh.vertices[i].normal;
    filament::geometry::SurfaceOrientation* orientation = filament::geometry::SurfaceOrientation::Builder()
        .vertexCount(mesh.vertices.size())
        .normals(normals.data())
        .build();
    std::vector<filament::math::short4> quats(mesh.vertices.size());
    orientation->getQuats(quats.data(), mesh.vertices.size(), sizeof(filament::math::short4));
    delete orientation;

    auto* vb = filament::VertexBuffer::Builder()
        .vertexCount(uint32_t(mesh.vertices.size()))
        .bufferCount(5)
        .attribute(filament::VertexAttribute::POSITION, 0,
            filament::VertexBuffer::AttributeType::FLOAT3, 0, 0)
        .attribute(filament::VertexAttribute::TANGENTS, 1,
            filament::VertexBuffer::AttributeType::SHORT4)
        .normalized(filament::VertexAttribute::TANGENTS)
        .attribute(filament::VertexAttribute::UV0, 2,
            filament::VertexBuffer::AttributeType::FLOAT2)
        .attribute(filament::VertexAttribute::UV1, 3,
            filament::VertexBuffer::AttributeType::FLOAT2)
        .attribute(filament::VertexAttribute::COLOR, 4,
            filament::VertexBuffer::AttributeType::FLOAT4)
        .build(*im.engine);
    std::vector<filament::math::float3> positions(mesh.vertices.size());
    for (size_t i = 0; i < mesh.vertices.size(); i++) positions[i] = mesh.vertices[i].position;
    vb->setBufferAt(*im.engine, 0, retainedBuffer(positions));
    vb->setBufferAt(*im.engine, 1, retainedBuffer(quats));
    // The gltfio base material unconditionally multiplies baseColor by the
    // vertex COLOR attribute, so provide a constant white so it stays neutral.
    std::vector<filament::math::float2> uv(mesh.vertices.size(), {0.0f, 0.0f});
    std::vector<filament::math::float4> colors(mesh.vertices.size(), {1.0f, 1.0f, 1.0f, 1.0f});
    vb->setBufferAt(*im.engine, 2, retainedBuffer(uv));
    vb->setBufferAt(*im.engine, 3, retainedBuffer(uv));
    vb->setBufferAt(*im.engine, 4, retainedBuffer(colors));

    auto* ib = filament::IndexBuffer::Builder()
        .indexCount(uint32_t(mesh.indices.size()))
        .bufferType(filament::IndexBuffer::IndexType::USHORT)
        .build(*im.engine);
    ib->setBuffer(*im.engine, retainedBuffer(mesh.indices));

    // An opaque lit material from the shared uberarchive provider. Parameters
    // (base color, metallic, roughness) are set from managed code via
    // setPrimitiveMaterial.
    gltfio::MaterialKey key{};
    gltfio::UvMap uvmap{};
    filament::MaterialInstance* materialInstance =
        im.materialProvider->createMaterialInstance(&key, &uvmap, "primitive");
    im.primitiveMaterials[node] = materialInstance;

    filament::RenderableManager::Builder(1)
        .boundingBox(filament::Box().set(
            filament::math::float3{ -1.5f, -1.5f, -1.5f },
            filament::math::float3{ 1.5f, 1.5f, 1.5f }))
        .geometry(0, filament::RenderableManager::PrimitiveType::TRIANGLES,
            vb, ib, 0, uint32_t(mesh.indices.size()))
        .material(0, materialInstance)
        .culling(true)
        .build(*im.engine, e);

    // A renderable only draws when its entity is part of the scene.
    im.scene->addEntity(e);
}

void FilamentBackend::setPrimitiveMaterial(uint32_t node, float r, float g, float b,
        float metallic, float roughness) {
    Impl& im = *mImpl;
    utils::Entity e = utils::Entity::import(int32_t(node));
    auto& rm = im.engine->getRenderableManager();
    if (!rm.hasComponent(e)) return;
    filament::MaterialInstance* materialInstance = rm.getMaterialInstanceAt(rm.getInstance(e), 0);
    if (materialInstance == nullptr) return;
    materialInstance->setParameter("baseColorFactor", filament::RgbaType::sRGB,
        filament::math::float4{ r, g, b, 1.0f });
    materialInstance->setParameter("metallicFactor", metallic);
    materialInstance->setParameter("roughnessFactor", roughness);
}

} // namespace scene
