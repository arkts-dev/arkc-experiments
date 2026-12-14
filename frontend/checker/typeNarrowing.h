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

#ifndef ES2PANDA_CHECKER_TYPE_NARROWING_H
#define ES2PANDA_CHECKER_TYPE_NARROWING_H

#include "checker/types/typeFlag.h"
#include "util/ustring.h"

namespace ark::es2panda::checker {
class Checker;
class Type;

bool HasOrdinaryClassInstances(Checker *checker, Type const *type);
bool HasFiniteSwitchDomain(Checker *checker, Type *type);
Type *NarrowToTypeBound(Checker *checker, Type *source, Type *bound);
Type *NarrowByCast(Checker *checker, Type *source, Type *target, Type *checkedTarget = nullptr);
Type *NarrowByInstanceof(Checker *checker, Type *source, Type *target, bool diagnostic);
Type *ExcludeInstanceof(Checker *checker, Type *source, Type *target);
util::StringView PrimitiveTypeofTag(TypeFlag flag);
Type *NarrowByTypeof(Checker *checker, Type *source, util::StringView tag, bool matched);
Type *NarrowByEquality(Checker *checker, Type *source, Type *tested, bool strict);
Type *NarrowByInequality(Checker *checker, Type *source, Type *tested, bool strict);
Type *NarrowBySelfInequality(Checker *checker, Type *source);
Type *NarrowByTruthiness(Checker *checker, Type *source, bool truthy);
}  // namespace ark::es2panda::checker

#endif
