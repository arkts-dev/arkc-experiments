/**
 * Copyright (c) 2025 Huawei Device Co., Ltd.
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *     http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

#ifndef NAMEMANGLER_H
#define NAMEMANGLER_H

#include <string>
#include "ustring.h"

namespace ark::es2panda::util {

inline constexpr auto *LAMBDA_CLASS_PREFIX = "%%lambda-";

class NameMangler final {
public:
    enum LangFeatureType {
        ASYNC,
        GET,
        PARTIAL,
        PROPERTY,
        SET,
    };

    static std::string CreateMangledNameByTypeAndName(LangFeatureType type, const util::StringView &nodeName);
    static std::string CreateMangledNameForLambdaInvoke(size_t invokeCounter);
    static std::string CreateMangledNameForLambdaObject(const util::StringView &lambdaInvokeName);
    static std::string CreateMangledNameForUnionProperty(const std::string &propTypeName);
    static std::string CreateMangledNameForAnnotation(const std::string &baseName, const std::string &annotationName);
    static std::string AppendToAnnotationName(const std::string &annotationName, const std::string &secondPart);

    static std::string GetOriginalClassNameFromPartial(const std::string &partialName);

private:
    NameMangler() = delete;
};
}  // namespace ark::es2panda::util

#endif  // NAMEMANGLER_H
