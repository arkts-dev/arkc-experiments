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

#ifndef ARKUI3_FRAMEWORK_H
#define ARKUI3_FRAMEWORK_H

#ifdef __cplusplus
extern "C" {
#endif

/**
 * C API for the ArkUI3 PandaVM integration.
 * These functions are provided by PandaVMLoader (linked via graphics native module).
 */
int LoadVirtualMachine(const char* bootFilesDir, const char* userFilesDir, const char* appLibPath);
int StartApplication(const char* className, const char* funcName, int width, int height);
int EnterApplication(const char* className, const char* funcName);
int StopApplication(const char* className, const char* funcName);

#ifdef __cplusplus
}
#endif

// Objective-C classes for building iOS applications
#import "Arkui3ViewController.h"
#import "Arkui3AppDelegate.h"

#endif /* ARKUI3_FRAMEWORK_H */
