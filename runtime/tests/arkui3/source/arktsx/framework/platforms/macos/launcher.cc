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

// Generic macOS launcher for ArkUI3 applications. Hosts the Panda VM via the
// PandaVMLoader entry points compiled into libGraphicsNativeModule.so,
// mirroring the linux launcher (framework/platforms/linux/launcher.cc).
// Configuration contract: see launcher.h.

#include "launcher.h"

#include <mach-o/dyld.h>

#include <algorithm>
#include <cstdio>
#include <cstdlib>
#include <filesystem>
#include <iostream>
#include <string>
#include <type_traits>
#include <vector>

namespace fs = std::filesystem;

#ifndef ARKUI3_APP_ENTRY
#define ARKUI3_APP_ENTRY ""
#endif

extern "C" {
int LoadVirtualMachine(const char* bootFiles, const char* anFiles, const char* userFilesDir, const char* appLibPath, void** vmInstanceOut);
int RunEntry(const char* moduleName);
}

// _NSGetExecutablePath gives the launched binary (macOS' analog of
// /proc/self/exe); canonical() resolves the bundle's symlinked/relative form.
static std::string executablePath()
{
    uint32_t size = 0;
    _NSGetExecutablePath(nullptr, &size);
    std::vector<char> buffer(size);
    if (_NSGetExecutablePath(buffer.data(), &size) != 0) {
        std::cerr << "[arkui3] cannot resolve the executable path" << std::endl;
        return std::string();
    }

    std::error_code error;
    fs::path resolved = fs::canonical(buffer.data(), error);
    if (error) {
        return std::string(buffer.data());
    }
    return resolved.string();
}

static std::string parentDirectory(const std::string& path)
{
    fs::path p(path);
    fs::path parent = p.parent_path();
    if (parent.empty() || parent == ".") {
        return std::string();
    }
    return parent.string();
}

template <typename T>
std::string join(const std::vector<T>& vec, const std::string& delim) {
    if (vec.empty()) return {};
    std::string result;
    for (size_t i = 0; i < vec.size(); i++) {
        if (i != 0 ) result += delim;
        if constexpr (std::is_arithmetic_v<T>) {
            result += std::to_string(vec[i]);
        } else {
            result += vec[i];
        }
    }
    return result;
}

static std::string listAbcFiles(const std::string& dir)
{
    std::error_code error;
    fs::directory_iterator entries(dir, error);
    if (error)
        return "";

    std::vector<std::string> files;
    for (const auto& entry : entries) {
        std::string name = entry.path().filename().string();
        if (name.ends_with(".abc")) {
            files.push_back(dir + "/" + name);
        }
    }

    std::sort(files.begin(), files.end(), [](const std::string& a, const std::string& b) {
        bool aStd = a.find("etsstdlib") != std::string::npos;
        bool bStd = b.find("etsstdlib") != std::string::npos;
        if (aStd != bStd)
            return aStd;   // etsstdlib first
        return a < b;
    });

    return join(files, ":");
}

int ArkUi3LauncherMain()
{
    const char* envEntry = getenv("ARKUI3_APP_ENTRY");
    const char* entryModule = (envEntry != nullptr && envEntry[0] != '\0') ? envEntry : ARKUI3_APP_ENTRY;
    if (entryModule[0] == '\0') {
        fprintf(stderr, "[arkui3] no entry module: set the ARKUI3_APP_ENTRY compile definition or environment variable\n");
        return 1;
    }

    // Bundle layout: <bundle>/<exe>, <bundle>/lib/*.so + libarkruntime.dylib,
    // <bundle>/assets/abc/*.abc (platforms/macos/build/<arch>/<mode>/bundle,
    // installed by cmake).
    const std::string appDir = parentDirectory(executablePath());
    const std::string abcDir = appDir + "/assets/abc";
    const std::string nativeLibDir = appDir + "/lib";

    fprintf(stderr, "[arkui3] launcher: entry=%s abcDir=%s libdir=%s\n",
        entryModule, abcDir.c_str(), nativeLibDir.c_str());

    const std::string bootFiles = listAbcFiles(abcDir);
    if (bootFiles.empty()) {
        fprintf(stderr, "[arkui3] no .abc files found in %s (run `arkui3 build` first)\n", abcDir.c_str());
        return 1;
    }
    fprintf(stderr, "[arkui3] boot files: %s\n", bootFiles.c_str());

    // LoadVirtualMachine dlopens libarkruntime.dylib from nativeLibDir on
    // macOS (PandaVMLoader), and the VM loads the native modules from the same
    // directory through --native-library-path.
    if (LoadVirtualMachine(bootFiles.c_str(), "", "", nativeLibDir.c_str(), nullptr) != 0) {
        fprintf(stderr, "[arkui3] VM load failed (check libarkruntime.dylib, boot .abc paths and native modules dir)\n");
        return 1;
    }

    // RunEntry calls module main() → RunApplication → app.appLoop(); it blocks
    // until the window closes (onDeinitApp → Libc.exit(0) exits the process).
    return RunEntry(entryModule);
}
