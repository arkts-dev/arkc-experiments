//
// Created by eugen on 2/25/26.
//

#ifndef ARKUI_X_NDK_ASSETLOADER_H
#define ARKUI_X_NDK_ASSETLOADER_H

#include <jni.h>
#include <android/asset_manager.h>
#include <android/asset_manager_jni.h>

#include <mutex>
#include <string>

bool copyFileFromAssets(AAssetManager*, const std::string& srcPath, const std::string& dstPath);
std::vector<std::string> copyFilesFromAssetsDirectory(AAssetManager*, const std::string& srcDir, const std::string& dstDir);
bool copyAssetsFromManifest(AAssetManager*, const std::string& dstDir);

struct android_app;
std::string getNativeLibDir(struct android_app* app);

#endif //ARKUI_X_NDK_ASSETLOADER_H
