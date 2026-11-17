/**
 * Copyright (c) 2021-2026 Huawei Device Co., Ltd.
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

#ifndef ES2PANDA_CHECKER_TYPE_ERASURE_H
#define ES2PANDA_CHECKER_TYPE_ERASURE_H
#include <cstdint>
#include <vector>
#include "checker/types/typeFlag.h"
namespace ark::es2panda::checker {
class Checker;
class Type;
class ObjectType;
// A temporary projection of the emitted type. It borrows nominal identities;
// it does not change source arguments, bounds or qualifiers.
struct RuntimeType {
    enum class Kind { INVALID, PRIMITIVE, NOMINAL, ARRAY, UNION, ANY, NEVER, NULL_TYPE };
    Kind kind;
    TypeFlag primitive {TypeFlag::NONE};
    ObjectType const *nominal {nullptr};
    uint32_t rank {0};
    std::vector<RuntimeType> members {};
    bool operator==(RuntimeType const &other) const;
};
RuntimeType GetRuntimeType(Checker *checker, Type const *type);
}
#endif
