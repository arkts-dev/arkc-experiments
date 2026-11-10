/*
* Copyright (c) 2026 Huawei Device Co., Ltd.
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

// Generic macOS launcher for ArkUI3 applications. Hosts the Panda VM via the
// PandaVMLoader entry points compiled into libGraphicsNativeModule.so,
// mirroring the linux launcher (framework/platforms/linux/launcher.cc).
//
// The application entry is the module-level main(): void (RunApplication →
// app.appLoop()), configured via the ARKUI3_APP_ENTRY compile definition —
// the module name, e.g. "arktsx.ui.demo.main" — with an env-var override of
// the same name. RunEntry calls it and blocks until the window closes
// (onDeinitApp → Libc.exit(0) exits the process).
//
// Boot .abc files and native modules are discovered relative to the bundle
// around the executable: <bundle>/<exe>, <bundle>/lib/*.so (and the
// libarkruntime.dylib the loader dlopens from that directory) and
// <bundle>/assets/abc/*.abc (enumerated, etsstdlib.abc first). The bundle is
// what `arkui3 build` installs (platforms/macos/build/<arch>/<mode>/bundle).

// Runs the application to completion. Returns a process exit code:
// 0 = clean exit, 1 = init failure.
int ArkUi3LauncherMain();
