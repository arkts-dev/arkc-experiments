//
// Created by eugen on 2/25/26.
//
#include "AssetLoader.h"

#include <game-activity/native_app_glue/android_native_app_glue.h>
#include <game-activity/GameActivity.h>

#include <android/asset_manager.h>
#include <android/asset_manager_jni.h>
#include <android/log.h>
#include <string>

#include <fstream>
#include <vector>
#include <cerrno>
#include <cstring>
#include <sstream>
#include <sys/stat.h>

bool copyFileFromAssets(AAssetManager* assetManager, const std::string& srcPath, const std::string& dstPath) {
    if (!assetManager) {
        return false;
    }

    // Open the asset file
    AAsset* asset = AAssetManager_open(assetManager, srcPath.c_str(), AASSET_MODE_STREAMING);
    if (!asset) {
        return false;
    }

    // Open destination file
    std::ofstream dstFile(dstPath, std::ios::binary);
    if (!dstFile.is_open()) {
        AAsset_close(asset);
        return false;
    }

    // Read and write in chunks
    const size_t bufferSize = 8192; // 8KB chunks
    std::vector<char> buffer(bufferSize);
    int bytesRead;

    while ((bytesRead = AAsset_read(asset, buffer.data(), buffer.size())) > 0) {
        dstFile.write(buffer.data(), bytesRead);
        if (!dstFile.good()) {
            AAsset_close(asset);
            dstFile.close();
            return false;
        }
    }

    AAsset_close(asset);
    dstFile.close();

    return dstFile.good();
}

std::vector<std::string> copyFilesFromAssetsDirectory(AAssetManager* assetManager, const std::string& srcDir, const std::string& dstDir) {
    if (!assetManager) {
        return {};
    }

    AAssetDir* assetDir = AAssetManager_openDir(assetManager, srcDir.c_str());
    const char* assetName = assetDir ? AAssetDir_getNextFileName(assetDir) : nullptr;
    std::vector<std::string> result;

    while (assetName) {
        std::string const srcName = assetName;
        std::string const dstPath = dstDir + "/" + srcName;

        if (!copyFileFromAssets(assetManager, srcDir + "/" + srcName, dstPath)) {
            break;
        }

        result.push_back(dstPath);
        assetName = AAssetDir_getNextFileName(assetDir);
    }

    if (assetDir) {
        AAssetDir_close(assetDir);
    }

    return result;
}

// Reject manifest entries that could escape dstDir: absolute paths and any "."
// or ".." path segment. Defense-in-depth against a tampered or mistrusted manifest.
static bool isUnsafeManifestPath(const std::string& path) {
    if (path.empty() || path[0] == '/') return true;
    std::string::size_type pos = 0;
    while (pos < path.size()) {
        const std::string::size_type slash = path.find('/', pos);
        const std::string segment = path.substr(pos, slash == std::string::npos ? std::string::npos : slash - pos);
        if (segment == ".." || segment == ".") return true;
        if (slash == std::string::npos) break;
        pos = slash + 1;
    }
    return false;
}

static bool ensureDir(const std::string& path) {
    struct stat st;
    if (stat(path.c_str(), &st) == 0) {
        return S_ISDIR(st.st_mode);
    }
    if (mkdir(path.c_str(), 0755) == 0) {
        return true;
    }
    // mkdir may have raced another thread; re-check
    return stat(path.c_str(), &st) == 0 && S_ISDIR(st.st_mode);
}

bool copyAssetsFromManifest(AAssetManager* assetManager, const std::string& dstDir) {
    // The CLI runner writes a newline-delimited list of asset paths (relative to
    // the "resources/" container) into resources-manifest.txt. We read it here because
    // AAssetManager_openDir/AAssetDir_getNextFileName do not enumerate nested
    // subdirectories on Android.
    AAsset* manifest = AAssetManager_open(assetManager, "resources-manifest.txt", AASSET_MODE_BUFFER);
    if (!manifest) {
        __android_log_print(ANDROID_LOG_WARN, "AssetLoader", "copyAssetsFromManifest: 'resources-manifest.txt' not found");
        return false;
    }

    const char* data = static_cast<const char*>(AAsset_getBuffer(manifest));
    const size_t length = AAsset_getLength(manifest);
    const std::string content(data, length);
    AAsset_close(manifest);

    std::stringstream ss(content);
    std::string line;
    int count = 0;
    while (std::getline(ss, line)) {
        if (!line.empty() && line.back() == '\r') {
            line.pop_back();
        }
        if (line.empty()) continue;
        if (isUnsafeManifestPath(line)) {
            __android_log_print(ANDROID_LOG_WARN, "AssetLoader", "copyAssetsFromManifest: skipping unsafe path '%s'", line.c_str());
            continue;
        }
        const std::string dstPath = dstDir + "/" + line;
        const std::string::size_type slash = dstPath.find_last_of('/');
        if (slash != std::string::npos) {
            ensureDir(dstPath.substr(0, slash));
        }
        copyFileFromAssets(assetManager, "resources/" + line, dstPath);
        ++count;
    }

    __android_log_print(ANDROID_LOG_INFO, "AssetLoader", "copyAssetsFromManifest: copied %d files", count);
    return true;
}

std::string getNativeLibDir(struct android_app* state) {
    JNIEnv* env;
    state->activity->vm->AttachCurrentThread(&env, NULL);

    // 1. Get the GameActivity class (state->activity->javaGameActivity)
    jobject gameActivityObj = state->activity->javaGameActivity;
    jclass activityClazz = env->GetObjectClass(gameActivityObj);
    if (env->ExceptionCheck()) { env->ExceptionClear(); state->activity->vm->DetachCurrentThread(); return ""; }

    // 2. Get ApplicationInfo from the Activity
    jmethodID getAppInfo = env->GetMethodID(activityClazz, "getApplicationInfo", "()Landroid/content/pm/ApplicationInfo;");
    if (env->ExceptionCheck()) { env->ExceptionClear(); state->activity->vm->DetachCurrentThread(); return ""; }
    jobject appInfo = env->CallObjectMethod(gameActivityObj, getAppInfo);
    if (env->ExceptionCheck() || !appInfo) { env->ExceptionClear(); state->activity->vm->DetachCurrentThread(); return ""; }

    // 3. Get the nativeLibraryDir field from ApplicationInfo
    jclass appInfoClazz = env->FindClass("android/content/pm/ApplicationInfo");
    if (env->ExceptionCheck()) { env->ExceptionClear(); state->activity->vm->DetachCurrentThread(); return ""; }
    jfieldID libDirField = env->GetFieldID(appInfoClazz, "nativeLibraryDir", "Ljava/lang/String;");
    if (env->ExceptionCheck()) { env->ExceptionClear(); state->activity->vm->DetachCurrentThread(); return ""; }
    jstring jPath = (jstring)env->GetObjectField(appInfo, libDirField);
    if (env->ExceptionCheck() || !jPath) { env->ExceptionClear(); state->activity->vm->DetachCurrentThread(); return ""; }

    // 4. Convert JNI string to C++ string
    const char* pathChars = env->GetStringUTFChars(jPath, NULL);
    if (!pathChars) { state->activity->vm->DetachCurrentThread(); return ""; }
    std::string path(pathChars);

    // Clean up
    env->ReleaseStringUTFChars(jPath, pathChars);
    state->activity->vm->DetachCurrentThread();

    return path;
}
