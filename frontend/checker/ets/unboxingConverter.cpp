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

#include "unboxingConverter.h"
#include "checker/types/ets/types.h"
#include "checker/checker.h"
#include "util/helpers.h"

namespace ark::es2panda::checker {

checker::Type *UnboxingConverter::Convert(checker::Checker const *checker, checker::Type *type)
{
    if (type->IsUndefinedType()) {
        return checker->GlobalUndefinedType();
    }

    ES2PANDA_ASSERT(type->IsObjectType());
    switch (type->AsObjectType()->UnboxableKind()) {
        case ObjectFlags::BUILTIN_BOOLEAN:
            return checker->GlobalBooleanType();
        case ObjectFlags::BUILTIN_BYTE:
            return checker->GlobalByteType();
        case ObjectFlags::BUILTIN_SHORT:
            return checker->GlobalShortType();
        case ObjectFlags::BUILTIN_CHAR:
            return checker->GlobalCharType();
        case ObjectFlags::BUILTIN_INT:
            return checker->GlobalIntType();
        case ObjectFlags::BUILTIN_LONG:
            return checker->GlobalLongType();
        case ObjectFlags::BUILTIN_FLOAT:
            return checker->GlobalFloatType();
        case ObjectFlags::BUILTIN_DOUBLE:
            return checker->GlobalDoubleType();
        default:
            ES2PANDA_UNREACHABLE();
    }
}

}  // namespace ark::es2panda::checker
