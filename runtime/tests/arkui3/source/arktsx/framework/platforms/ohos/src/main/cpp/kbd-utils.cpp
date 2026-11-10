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

#include <array>
#include <cstdlib>

#include "kbd-utils.h"
#include "xlog.h"
#include <window_manager/oh_window.h>

int getKeyboardHeight(int32_t windowId, int engineHeight) {
    WindowManager_AvoidArea avoidArea = {};
    int32_t ret = OH_WindowManager_GetWindowAvoidArea(windowId, WINDOW_MANAGER_AVOID_AREA_TYPE_KEYBOARD, &avoidArea);
    if (ret != 0) {
        XLOGE("[InputMethodManager] failed to get keyboard avoid area: %{public}d", ret);
        return 0;
    }

    int statusBarHeight = 0;
    WindowManager_AvoidArea systemArea = {};
    if (OH_WindowManager_GetWindowAvoidArea(windowId, WINDOW_MANAGER_AVOID_AREA_TYPE_SYSTEM, &systemArea) == 0) {
        statusBarHeight = static_cast<int>(systemArea.topRect.height);
    }

    int keyboardTop = avoidArea.bottomRect.posY;
    int keyboardTopInXComponent = keyboardTop - statusBarHeight;
    int keyboardHeight;
    if (keyboardTopInXComponent > 0 && keyboardTopInXComponent < engineHeight) {
        keyboardHeight = engineHeight - keyboardTopInXComponent;
    } else {
        keyboardHeight = static_cast<int>(avoidArea.bottomRect.height);
    }

    return keyboardHeight;
}