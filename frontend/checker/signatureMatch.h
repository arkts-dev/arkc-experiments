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

#ifndef ES2PANDA_CHECKER_SIGNATURE_MATCH_H
#define ES2PANDA_CHECKER_SIGNATURE_MATCH_H

#include "libarkbase/utils/arena_containers.h"
#include "libarkbase/utils/span.h"

#include <cstddef>
#include <optional>

namespace ark::es2panda::ir {
class CallExpression;
class Expression;
}

namespace ark::es2panda::checker {
class Checker;
class MethodType;
class Signature;
class Type;

// The call position may belong to the declaration prefix, a tuple-rest
// element, or the element type of an array rest.
Type *GetCallParameterType(Checker const *checker, Signature const *signature, size_t index, bool spread);

// Keep the selected source declaration independent of its call-local generic
// application. Invocation lowering must retain the checked source protocol.
struct SignatureMatch final {
    Signature const *const source;
    Signature const *const applied;
    // Ordered arguments of this application, including inferred/defaulted ones.
    // The borrowed storage belongs to the checker arena, not the source AST.
    Span<Type *const> const typeArguments {};
};

void CheckRejectedArguments(Checker *checker, ArenaVector<ir::Expression *> const &arguments);

std::optional<SignatureMatch> MatchArgumentsWithValues(Checker *checker, Span<Signature const *const> signatures,
                                                       const ArenaVector<ir::Expression *> &syntax,
                                                       Span<Type *const> values, ir::Expression *use);

std::optional<SignatureMatch> MatchClassCall(Checker *checker, MethodType *method, ir::CallExpression *call,
                                             Type *factory);
}  // namespace ark::es2panda::checker

#endif  // ES2PANDA_CHECKER_SIGNATURE_MATCH_H
