/**
 * Copyright (c) 2021-2025 Huawei Device Co., Ltd.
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

#ifndef PANDA_PLUGINS_ETS_REFLECT_ATTRIBUTES_H_
#define PANDA_PLUGINS_ETS_REFLECT_ATTRIBUTES_H_

#include "types/ets_primitives.h"

namespace ark::ets {

// Keep these encodings in sync with ReflectInternals.ets.
enum class EtsReflectAttributes : EtsInt {
    STATIC = 1U << 0U,       // Field, Method
    READONLY = 1U << 1U,     // Field
    FINAL = 1U << 2U,        // Method, Class
    ABSTRACT = 1U << 3U,     // Method
    CONSTRUCTOR = 1U << 4U,  // Method
    NATIVE = 1U << 7U,       // Method, Lambda
    ASYNC = 1U << 8U,        // Method, Lambda
    GETTER = 1U << 9U,       // Method
    SETTER = 1U << 10U       // Method
};

enum class EtsReflectAccessModifier : EtsByte { PUBLIC = 0, PRIVATE = 1, PROTECTED = 2 };

}  // namespace ark::ets

#endif  // PANDA_PLUGINS_ETS_REFLECT_ATTRIBUTES_H_
