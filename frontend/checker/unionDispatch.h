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

#ifndef ES2PANDA_CHECKER_UNION_DISPATCH_H
#define ES2PANDA_CHECKER_UNION_DISPATCH_H

#include "ir/expressions/memberExpression.h"

namespace ark::es2panda::checker {

// Each guard proves the receiver type for its operation. The final arm is
// unconditional. A common generic receiver may require a projected method.
struct UnionDispatchArm {
    size_t binding;
    Type *receiver;
    Type *test;
    Signature const *method {};
};

Span<UnionDispatchArm const> PlanUnionDispatch(Checker *checker, Type const *source,
                                              ir::MemberExpression::ComponentAccessorView bindings, bool store);
void CheckUnionDispatch(Checker *checker, ir::MemberExpression *member);

}  // namespace ark::es2panda::checker

#endif
