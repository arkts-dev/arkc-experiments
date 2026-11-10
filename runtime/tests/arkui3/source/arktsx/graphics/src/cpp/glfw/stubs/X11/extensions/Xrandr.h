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

/*
 * Minimal Xrandr stub for building without libxrandr-dev.
 *
 * GLFW's glfw3native.h includes <X11/extensions/Xrandr.h> only for the
 * RRCrtc/RROutput typedefs used by glfwGetX11Adapter/glfwGetX11Monitor —
 * neither of which the graphics backend calls. Declaring just these two
 * typedefs (they are `unsigned long` in the real header) lets glfw.cc compile
 * on CI runners that install Xlib but not the Xrandr development headers.
 * When the real <X11/extensions/Xrandr.h> is present it is equivalent.
 */
#ifndef XRANDR_STUB_H
#define XRANDR_STUB_H

typedef unsigned long RROutput;
typedef unsigned long RRCrtc;

#endif /* XRANDR_STUB_H */
