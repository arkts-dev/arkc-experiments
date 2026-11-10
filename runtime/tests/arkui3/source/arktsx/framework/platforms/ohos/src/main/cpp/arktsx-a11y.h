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

#ifndef ARKTSX_A11Y_H
#define ARKTSX_A11Y_H

#include <cstdint>

struct OH_NativeXComponent;

/**
 * Register the OHOS accessibility provider for the given XComponent.
 *
 * Must be called during surface initialization, after the XComponent
 * handle is available and the AccessibilityTreeHost has been created
 * and registered under the same instanceId (via AccessibilityTreeHost.create()
 * on the ArkTS side → a11y_register_host).
 *
 * @param component  The native XComponent handle.
 * @param instanceId  A stable string identifier for this framework instance
 *                    (used to route callbacks; typically "arkui3-main").
 * @return 0 on success, negative on error.
 */
int32_t a11y_register_provider(OH_NativeXComponent* component, const char* instanceId);

/**
 * Send a PAGE_CONTENT_UPDATE accessibility event.
 * Call after the semantic tree has been updated via pushTreeUpdate().
 */
void a11y_send_tree_updated_event();

#endif // ARKTSX_A11Y_H
