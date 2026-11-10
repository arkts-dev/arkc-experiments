#include "PandaVMLoader.h"

#include <cstddef>
#ifndef KOALA_WINDOWS
#include <dlfcn.h>
#include <sys/stat.h>
#endif
#ifdef KOALA_IOS
#include <CoreFoundation/CoreFoundation.h>
#endif

static std::string GetAOTFiles(const char* appClassPath);
static void AniMobileLog([[maybe_unused]] FILE* stream, int level, const char* component, const char* msg);

static ani_vm* vmInstance = nullptr;
static ani_env* env = nullptr;

int LoadVirtualMachine(const char* bootFiles, const char* anFiles, const char* userFilesDir, const char* appLibPath, ani_vm** vmInstanceOut)
{
    LOGI("Starting VM %" LOG_PUBLIC "d with bootFiles=%" LOG_PUBLIC "s anFiles=%" LOG_PUBLIC
         "s userFilesDir=%" LOG_PUBLIC "s native=%" LOG_PUBLIC "s",
        0, bootFiles, anFiles, userFilesDir, appLibPath);

#ifdef KOALA_IOS
    // Find libarkruntime.dylib — search multiple locations
    std::string libPath;
    CFBundleRef mainBundle = CFBundleGetMainBundle();
    CFURLRef bundleURL = CFBundleCopyBundleURL(mainBundle);
    if (bundleURL) {
        CFStringRef bundlePathStr = CFURLCopyFileSystemPath(bundleURL, kCFURLPOSIXPathStyle);
        if (bundlePathStr) {
            char buf[PATH_MAX];
            if (CFStringGetCString(bundlePathStr, buf, sizeof(buf), kCFStringEncodingUTF8)) {
                const char* searchPaths[] = {
                    "/Frameworks/Arkui3Framework.framework/Libraries/libarkruntime.dylib",
                    "/Frameworks/libarkruntime.dylib",
                };
                for (const char* suffix : searchPaths) {
                    std::string candidate = std::string(buf) + suffix;
                    if (access(candidate.c_str(), F_OK) == 0) {
                        libPath = candidate;
                        break;
                    }
                }
            }
            CFRelease(bundlePathStr);
        }
        CFRelease(bundleURL);
    }
    if (libPath.empty()) {
        LOGE("Cannot find libarkruntime.dylib");
        return -1;
    }
#elif defined(KOALA_MACOS)
    // The darwin host tools ship .dylib (no libarkruntime.so exists on macOS).
    // appLibPath is the bundle's lib/ directory the launcher derived from its
    // own executable, so the runtime travels with the app and no DYLD_*
    // environment is needed; the dylib's own @loader_path/. rpath then
    // resolves its siblings staged beside it.
    std::string libPath = (appLibPath != nullptr && appLibPath[0] != '\0')
        ? std::string(appLibPath) + "/libarkruntime.dylib"
        : std::string("libarkruntime.dylib");
#else
    std::string libName = "libarkruntime.so";
    std::string libPath = libName;
#endif
    void* handle = loadLibrary(libPath);
    if (!handle) {
        LOGE("Cannot load library %" LOG_PUBLIC "s: %" LOG_PUBLIC "s\n", libPath.c_str(), libraryError());
        return -1;
    }

    void* vm = nullptr;
    int result = 0;

    uint32_t version = ANI_VERSION_1;
    size_t nVMs = 0;
    typedef int (*getVMs_t)(void** pVM, size_t bufLen, size_t* nVMs);
    typedef int (*createVM_t)(const void* args, uint32_t version, void** pVM);
    createVM_t createVM = (createVM_t)findSymbol(handle, "ANI_CreateVM");
    getVMs_t getVMs = (getVMs_t)findSymbol(handle, "ANI_GetCreatedVMs");
    result = getVMs ? getVMs(&vm, 1, &nVMs) : 0;
    if (nVMs == 0 && result == 0) {
        std::vector<ani_option> pandaVMOptions;

        auto const bootFilesOption = "--ext:--boot-panda-files=" + std::string(bootFiles);
        auto const userFiles = std::string(userFilesDir);
        pandaVMOptions.push_back({ bootFilesOption.c_str(), nullptr });

        LOGI("ANI: user .abc files \"%" LOG_PUBLIC "s\" from %" LOG_PUBLIC "s", userFiles.c_str(), userFilesDir);
        LOGI("ANI: boot-panda-files option: \"%" LOG_PUBLIC "s\"", bootFilesOption.c_str());

        pandaVMOptions.push_back({ "--ext:--gc-trigger-type=heap-trigger", nullptr });
        std::string nativeLibraryPathOption = std::string("--ext:--native-library-path=") + appLibPath;
        pandaVMOptions.push_back({ nativeLibraryPathOption.c_str(), nullptr });
        pandaVMOptions.push_back({ "--ext:--verification-mode=ahead-of-time", nullptr });
        // JIT on: the desktop launcher passes no AOT images (anFiles is "" — see
        // framework/platforms/linux/launcher.cc), so with the JIT off every
        // ArkTS scope runs in the bytecode interpreter. Measured on solveme
        // (linux, same build, only this flag differs): 22 fps / 40 ms recompute
        // with the JIT off vs 58 fps / 7.6 ms with it on; camera preview
        // 18.6 fps vs 30 fps (the source rate). The runtime's own default for
        // this option is true.
        //
        // OHOS keeps it off: the JIT's "ArkTs Static Code Space" pages never
        // become executable there, so the first call into JIT code dies with
        // SIGSEGV(SEGV_ACCERR) before the first frame (solveme, Mate 70 Pro).
#if defined(KOALA_OHOS)
        pandaVMOptions.push_back({ "--ext:--compiler-enable-jit=false", nullptr });
#else
        pandaVMOptions.push_back({ "--ext:--compiler-enable-jit=true", nullptr });
#endif

        // Add AOT .an files if provided
        std::string enableAnOption;
        std::string aotFilesOption(anFiles);
        if (!aotFilesOption.empty()) {
            pandaVMOptions.push_back({ "--ext:--enable-an", nullptr });
            LOGI("ANI: AOT .an files: \"%" LOG_PUBLIC "s\"", aotFilesOption.c_str());
            aotFilesOption = "--ext:--aot-files=" + aotFilesOption;
            pandaVMOptions.push_back({ aotFilesOption.c_str(), nullptr });
        }

        pandaVMOptions.push_back({ "--ext:--log-level=info", nullptr });
        pandaVMOptions.push_back({ "--logger", reinterpret_cast<void*>(AniMobileLog) });

        ani_options optionsPtr = { pandaVMOptions.size(), pandaVMOptions.data() };

        result = createVM(&optionsPtr, version, &vm);
        LOGI("createVM: %p => %d", vm, result);
    }

    if (result == 0 && vm != nullptr && vm != (void*)-1) {
        vmInstance = (ani_vm*)vm;
        if (vmInstanceOut != nullptr) {
            *vmInstanceOut = vmInstance;
        }
        result = vmInstance->GetEnv(version, &env);
    } else if (result == 0) {
        LOGE("ANI_CreateVM returned success but VM pointer is invalid: %p", vm);
        result = -1;
    }

    if (result != 0) {
        LOGE("Error creating a VM of kind %" LOG_PUBLIC "d: %" LOG_PUBLIC "d\n", 0, result);
        return result;
    }
    return 0;
}

int StartApplication(const char* className, const char* funcName, int width, int height, ForeignContext* foreignContext)
{
    ani_class appClass;
    ani_static_method appMethod;

    if (ANI_OK != env->FindClass(className, &appClass)) {
        LOGI("StartApplication: class not found: %s", className);
        return 1;
    }

    // Set foreign context before starting the app, if provided by the platform.
    // The entry point class inherits setForeignContext from AppEntryLauncher.
    // Soft-fail: apps without haptics/vibration don't need this method.
    if (foreignContext && foreignContext->environment && foreignContext->appContext) {
        LOGI("StartApplication: ForeignContext env=%p ctx=%p", foreignContext->environment, foreignContext->appContext);
        ani_static_method setCtxMethod;
        if (ANI_OK == env->Class_FindStaticMethod(appClass, "setForeignContext", "ll:", &setCtxMethod)) {
            LOGI("StartApplication: calling setForeignContext");
            env->Class_CallStaticMethod_Void(appClass, setCtxMethod,
                reinterpret_cast<ani_long>(foreignContext->environment),
                reinterpret_cast<ani_long>(foreignContext->appContext));
        } else {
            LOGI("StartApplication: setForeignContext method not found on %s", className);
        }
    } else {
        LOGI("StartApplication: no ForeignContext provided (ptr=%p)", foreignContext);
    }

    if (ANI_OK != env->Class_FindStaticMethod(appClass, funcName, "llC{std.core.String}:", &appMethod)) {
        LOGI("StartApplication: method not found: %s.%s", className, funcName);
        return 1;
    }

    ani_string userData = nullptr;
    env->String_NewUTF8("", 0, &userData);
    if (ANI_OK != env->Class_CallStaticMethod_Void(appClass, appMethod, width, height, userData)) {
        LOGI("StartApplication: cannot call: %s.%s", className, funcName);
        return 1;
    }

    return 0;
}


int EnterApplication(const char* className, const char* funcName)
{
    ani_class appClass;
    ani_static_method appMethod;
    ani_boolean result = ANI_FALSE;

    if (ANI_OK != env->FindClass(className, &appClass)) {
        LOGI("EnterApplication: class not found: %s", className);
        return 0;
    }

    if (ANI_OK != env->Class_FindStaticMethod(appClass, funcName, ":z", &appMethod)) {
        LOGI("EnterApplication: method not found: %s.%s", className, funcName);
        return 0;
    }

    if (ANI_OK != env->Class_CallStaticMethod_Boolean(appClass, appMethod, &result)) {
        LOGI("EnterApplication: cannot call: %s.%s", className, funcName);
        return 0;
    }

    return result == ANI_TRUE ? 1 : 0;
}

int StopApplication(const char* className, const char* funcName)
{
    ani_class appClass;
    ani_static_method appMethod;

    if (ANI_OK != env->FindClass(className, &appClass)) {
        LOGI("LoadVirtualMachine: class not found: %s", className);
        return 1;
    }

    if (ANI_OK != env->Class_FindStaticMethod(appClass, funcName, ":", &appMethod)) {
        LOGI("LoadVirtualMachine: method not fouund: %s.%s", className, funcName);
        return 1;
    }

    if (ANI_OK != env->Class_CallStaticMethod_Void(appClass, appMethod)) {
        LOGI("LoadVirtualMachine: cannot call: %s.%s", className, funcName);
        return 1;
    }

    return 0;
}

int RunEntry(const char* moduleName)
{
    // Desktop entry: call the module-level main(): void, which runs
    // RunApplication → app.appLoop() and blocks until the window closes.
    ani_module module;
    if (ANI_OK != env->FindModule(moduleName, &module)) {
        LOGE("RunEntry: module not found: %s", moduleName);
        return 1;
    }

    ani_function mainFunction;
    if (ANI_OK != env->Module_FindFunction(module, "main", ":", &mainFunction)) {
        LOGE("RunEntry: main not found in module %s", moduleName);
        return 1;
    }

    if (ANI_OK != env->Function_Call_Void(mainFunction)) {
        LOGE("RunEntry: main call failed in %s", moduleName);
        return 1;
    }

    return 0;
}

static void AniMobileLog([[maybe_unused]] FILE* stream, int level, const char* component, const char* msg)
{
    switch (level) {
        case ANI_LOGLEVEL_INFO:
        case ANI_LOGLEVEL_DEBUG:
            LOGI("ArkRuntime [%" LOG_PUBLIC "s]: %" LOG_PUBLIC "s", component, msg);
            break;
        case ANI_LOGLEVEL_FATAL:
        case ANI_LOGLEVEL_ERROR:
        case ANI_LOGLEVEL_WARNING:
        default:
            LOGE("ArkRuntime [%" LOG_PUBLIC "s]: %" LOG_PUBLIC "s", component, msg);
            break;
    }
}

#ifdef KOALA_WINDOWS
void* loadLibrary(const std::string& libPath)
{
    abort();
    return nullptr;
}

const char* libraryError()
{
    abort();
    return nullptr;
}

std::string symbolName(const char* name)
{
    abort();
    return "";
}

void* findSymbol(void* library, const char* name)
{
    abort();
    return nullptr;
}
#else
void* loadLibrary(const std::string& libPath)
{
    void* handle = dlopen(libPath.c_str(), RTLD_LOCAL | RTLD_NOW);
    if (!handle) {
        return nullptr;
    }
    return handle;
}

const char* libraryError()
{
    return dlerror();
}

std::string symbolName(const char* name)
{
    return name;
}

void* findSymbol(void* library, const char* name)
{
    return dlsym(library, symbolName(name).c_str());
}
#endif

static std::string GetAOTFiles(const char* appClassPath)
{
    return {};
}
