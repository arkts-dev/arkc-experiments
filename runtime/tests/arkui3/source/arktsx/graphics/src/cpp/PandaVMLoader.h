#pragma once

#include <string>
#include <vector>
#include "ani.h"
#include "interop-logging.h"

#ifndef SK_BUILD_FOR_OHOS

#ifdef LOGI
#undef LOGI
#endif

#ifdef LOGE
#undef LOGE
#endif

#ifdef KOALA_ANDROID
#include <android/log.h>

#define LOGI(fmt, ...) __android_log_print(ANDROID_LOG_INFO, "KOALA", fmt, ##__VA_ARGS__);
#define LOGE(fmt, ...) __android_log_print(ANDROID_LOG_ERROR, "KOALA", fmt, ##__VA_ARGS__);

#elif KOALA_IOS
#include <stdio.h>

#define LOGI(fmt, ...) do { \
    fprintf(stdout, "[KOALA] " fmt "\n", ##__VA_ARGS__); \
    fflush(stdout); \
} while(0)

#define LOGE(fmt, ...) do { \
    fprintf(stderr, "[KOALA ERROR] " fmt "\n", ##__VA_ARGS__); \
    fflush(stderr); \
} while(0)

#elif KOALA_LINUX || KOALA_MACOS || KOALA_WINDOWS

#include <stdio.h>

#define LOGI(fmt, ...) do { \
    fprintf(stdout, "[KOALA] " fmt "\n", ##__VA_ARGS__); \
    fflush(stdout); \
} while(0)

#define LOGE(fmt, ...) do { \
    fprintf(stderr, "[KOALA ERROR] " fmt "\n", ##__VA_ARGS__); \
    fflush(stderr); \
} while(0)

#else

#define LOGI(fmt, ...)
#define LOGE(fmt, ...)

#endif

#endif // SK_BUILD_FOR_OHOS

struct ForeignVMContext;

// Platform context passed from native entry point (main.cpp / Arkui3ViewController)
// to ArkTS via StartApplication → setForeignContext → provideForeignContext.
// Two independent definitions exist (here and in main.cpp / Arkui3ViewController.mm) —
// no common header needed since they're separate TUs.
struct ForeignContext {
    void* environment;   // JavaVM* on Android, nullptr on other platforms
    void* appContext;    // jobject Activity on Android, nullptr on other platforms
};

using KInt = int;

extern "C" {
    int LoadVirtualMachine(const char* bootFiles, const char* anFiles, const char* userFilesDir, const char* appLibPath, ani_vm** vmInstanceOut = nullptr);
    int StartApplication(const char* className, const char* funcName, int width, int height, ForeignContext* foreignContext = nullptr);
    // Returns 1 while the application wants to keep running, 0 when it exited or on error.
    int EnterApplication(const char* className, const char* funcName);
    int StopApplication(const char* className, const char* funcName);
    // Desktop entry: calls the module-level main(): void (RunApplication →
    // app.appLoop()) and blocks until the window closes. Returns 0 on success.
    int RunEntry(const char* moduleName);
}

// Dynamic Loader

void* findSymbol(void* library, const char* name);
void* loadLibrary(const std::string& libPath);
const char* libraryError();
std::string symbolName(const char* name);
