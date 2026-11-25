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

#include "libarkbase/utils/span.h"

namespace ark::es2panda::checker {
class Type;
class TypeRelation;
class Signature;

// Signature judgments borrow read-only type terms and relation proof state.
// They neither convert expressions nor perform inference. Failed proofs may
// populate completed caches; they do not change source signatures.
// Arrow functions may ignore extra arguments supplied by their caller.
[[nodiscard]] bool SignatureIsIdenticalTo(TypeRelation *relation, Signature const *source, Signature const *target);
// Completed value contracts: declaration-local type arguments must already be
// applied. This is the arrow judgment, without allocating an ArrowType wrapper.
[[nodiscard]] bool SignatureIsSubtypeOf(TypeRelation *relation, Signature const *source, Signature const *target);
// Declaration checks name the part of a signature being compared; they never change type identity.
[[nodiscard]] bool SignatureParametersIdentical(TypeRelation *, Signature const *, Signature const *);
[[nodiscard]] bool SignatureParametersCanOverride(TypeRelation *, Signature const *base, Signature const *derived);
// Compare declaration headers as emitted after primitive lowering, using Ark dispatch variance.
[[nodiscard]] bool RuntimeSignatureOverrides(TypeRelation *, Signature const *base, Signature const *derived);
[[nodiscard]] bool SignatureCanOverride(TypeRelation *, Signature const *base, Signature const *derived);
// LEGACY overload-domain approximation: assignment-compatible parameters and
// optional/rest counts are not a normalized inclusion proof for callable domains.
[[nodiscard]] bool SignatureParametersCoveredBy(TypeRelation *, Signature const *, Signature const *);
[[nodiscard]] bool CheckTypeParameterConstraints(TypeRelation *relation, Span<Type const *const> first,
                                                 Span<Type const *const> second);
}  // namespace ark::es2panda::checker
#endif
