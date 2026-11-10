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

#ifndef ASSEMBLER_INTEROP_H
#define ASSEMBLER_INTEROP_H

#include <cstring>
#include <string>
#include <vector>

#include "koala-types.h"
#include "common-interop.h"
#include "interop-logging.h"

inline KStringPtr stringToKStringPtr(const std::string &str)
{
    return KStringPtr(str.c_str(), str.length(), true);
}

inline std::string kStringPtrToString(const KStringPtr &str)
{
    if (str.isNull()) {
        return std::string();
    }
    return std::string(str.c_str(), str.length());
}

struct AssemblerState {
    std::string lastError;
    std::vector<uint8_t> output; /* last assembled .abc bytes */
};

#endif // ASSEMBLER_INTEROP_H
