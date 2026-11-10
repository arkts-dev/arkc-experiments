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

/**
 * Structure representing native rendering API.
 * It allows to integrate external rendering source with with Skoala rendering.
 * It works using `NativeRenderer` in Koala, or with `Redrawer.addNativeEventSource`
 * in Skoala.
 */
struct GraphicsNativeRenderer {
    /**
     * User-defined context of the renderer.
     */
    void* context;
    /** Called on load of the renderer library. */
    void (*onLoad)(GraphicsNativeRenderer *renderer);
    /** Called on init of the renderer, with available HW-acceleration context. */
    void (*onInit)(GraphicsNativeRenderer* renderer, void* window, int width, int height);
    /** Called to draw in the HW-acceleration context. */
    void (*onDraw)(GraphicsNativeRenderer* renderer, int width, int height);
    /**
     * Called on deinit of the renderer, with available HW-acceleration context,
     * must release memory of `GraphicsNativeRenderer` instance.
     */
    void (*onDeinit)(GraphicsNativeRenderer* renderer);
    /**
     * Returns != 0 value if to be redrawn. Is being called when Skoala checks for system
     * events and could signal that `onDraw` function is to be called for the next frame.
     */
    int (*checkRedraw)(GraphicsNativeRenderer* renderer);
    /**
     * Send generic message to the native renderer.
     * Exact semantics depends on particular native renderer.
     * Used for a generic interface with the renderer.
     */
    int (*sendMessage)(GraphicsNativeRenderer* renderer, int id, int data1, int data2, int data3, int data4, int data5, int data6);
};

/**
 * Structure representing generic native module.
 */
struct SkoalaNativeModule {
    /**
     * User-defined context of the module.
     */
    void* context;
    /** Called on init of the module. */
    void (*onInit)(SkoalaNativeModule* module, void* osHandle);
    /**
     * Called on deinit of the module,
     * must release memory of `SkoalaNativeModule` instance.
     */
    void (*onDeinit)(SkoalaNativeModule* module);
    /**
     * Send generic message to the native renderer.
     * Exact semantics depends on particular native renderer.
     * Used for a generic interface with the renderer.
     */
    int (*sendMessage)(SkoalaNativeModule* module, int id, int data1, int data2, int data3, int data4, int data5, int data6);
};
