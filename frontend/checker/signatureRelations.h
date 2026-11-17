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

#ifndef ES2PANDA_CHECKER_SIGNATURE_RELATIONS_H
#define ES2PANDA_CHECKER_SIGNATURE_RELATIONS_H

#include "util/eheap.h"

namespace ark::es2panda::checker {
class Type;
class TypeRelation;
class Signature;

// Signature judgments borrow the current relation environment. These entry
// points retain partial relation effects; failure
// does not imply rollback of checking, conversions or inference.
// Arrow functions may ignore extra arguments supplied by their caller.
[[nodiscard]] bool ArrowSignatureIsSupertypeOf(TypeRelation *relation, Signature *super, Signature *sub);
[[nodiscard]] bool SignatureIsIdenticalTo(TypeRelation *relation, Signature const *source, Signature const *target);
[[nodiscard]] bool SignatureIsSupertypeOf(TypeRelation *relation, Signature const *super, Signature const *sub);
// Declaration checks name the part of a signature being compared; they never change type identity.
[[nodiscard]] bool SignatureParametersIdentical(TypeRelation *, Signature const *, Signature const *);
[[nodiscard]] bool SignatureParametersCanOverride(TypeRelation *, Signature const *base, Signature const *derived);
// Compare declaration headers as emitted after primitive lowering, using Ark dispatch variance.
[[nodiscard]] bool RuntimeSignatureOverrides(TypeRelation *, Signature const *base, Signature const *derived);
[[nodiscard]] bool SignatureCanOverride(TypeRelation *, Signature const *base, Signature const *derived);
[[nodiscard]] bool SignatureParametersCoveredBy(TypeRelation *, Signature *, Signature *);
[[nodiscard]] bool SignatureIsCoveredBy(TypeRelation *relation, Signature *super, Signature *sub);
[[nodiscard]] bool CheckTypeParameterConstraints(TypeRelation *relation, ArenaVector<Type *> const &first,
                                                 ArenaVector<Type *> const &second);
}  // namespace ark::es2panda::checker
#endif
