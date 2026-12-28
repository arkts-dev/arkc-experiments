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

#include <cstddef>

namespace ark::es2panda::checker {
class Checker;
class Signature;
class Type;
class TypeRelation;

// One slot per declared parameter, including a tuple or open rest.
// A projected signature can have slots that its source declaration lacks.
[[nodiscard]] size_t RuntimeParameterCount(Signature const *signature);
[[nodiscard]] Type const *RuntimeParameterType(Signature const *signature, size_t index);

// Borrow a header and its declaration's slot conventions. The explicit form
// keeps a supplied projection instead of recovering its function's declaration.
// Planned adapters must still be constructed, bound and checked normally.
struct RuntimeSignature final {
    explicit RuntimeSignature(Signature const *signature, Span<Type *const> leading = {});
    RuntimeSignature(Signature const *checkedHeader, Signature const *originalDeclaration)
        : header(checkedHeader), declaration(originalDeclaration) {}

    Signature const *const header;
    Signature const *const declaration;
    // Hidden invocation slots come after an extension receiver. They have
    // no corresponding parameter in the checked declaration.
    Span<Type *const> const implicit {};
};

// Signature judgments borrow read-only type terms and relation proof state.
// They neither convert expressions nor perform inference. Failed proofs may
// populate completed caches; they do not change source signatures.
[[nodiscard]] bool SignatureIsIdenticalTo(TypeRelation *relation, Signature const *source, Signature const *target);
// Completed value contracts: declaration-local type arguments must already be
// applied. This is the arrow judgment, without allocating an ArrowType wrapper.
[[nodiscard]] bool SignatureIsSubtypeOf(TypeRelation *relation, Signature const *source, Signature const *target);
// Declaration checks name the part of a signature being compared; they never change type identity.
[[nodiscard]] bool VisibleParametersIdentical(TypeRelation *, Signature const *, Signature const *);
[[nodiscard]] bool SignatureParametersIdentical(TypeRelation *, Signature const *, Signature const *);
[[nodiscard]] bool OverrideParameterDescriptorsMatch(Signature const *base, Signature const *derived);
[[nodiscard]] bool OverloadsCoincideAfterSubstitution(Checker *, Signature const *, Signature const *);
// Compare emitted signature keys, independently of method names and staticness.
// Parameter-only identity is used where source overloads cannot differ by result.
// Runtime header queries borrow the signatures' compilation domain and do not
// depend on an active checker or source-relation proof state.
[[nodiscard]] bool RuntimeSignatureIsIdenticalTo(Signature const *, Signature const *);
[[nodiscard]] bool RuntimeSignatureIsIdenticalTo(RuntimeSignature const &, RuntimeSignature const &);
[[nodiscard]] bool RuntimeSignatureParametersIdentical(RuntimeSignature const &, RuntimeSignature const &);
}  // namespace ark::es2panda::checker
#endif
