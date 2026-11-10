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

#ifndef CAMERA_INTEROP_H
#define CAMERA_INTEROP_H

#include <cstdio>
#include <cstring>
#include <cstdlib>
#include <vector>
#include <atomic>
#include <algorithm>

#include "koala-types.h"
#include "common-interop.h"
#include "interop-logging.h"
#include "callback-resource.h"

// Register classpath for CameraNativeModule
KOALA_ANI_INTEROP_MODULE_CLASSPATH(CameraNativeModule, "arktsx.camera.generated.framework.CameraNativeModule")

#endif // CAMERA_INTEROP_H
