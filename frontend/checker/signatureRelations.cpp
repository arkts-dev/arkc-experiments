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

#include "checker/signatureRelations.h"
#include "checker/typeErasure.h"
#include "checker/types/signature.h"
#include "ir/base/scriptFunction.h"

#include <cstddef>

namespace ark::es2panda::checker {
RuntimeSignature::RuntimeSignature(Signature const *signature, Span<Type *const> leading)
    : header(signature->HasFunction() ? signature->Function()->Signature() : signature),
      declaration(header->HasFunction() && header->Function()->BridgeDeclaration() != nullptr
                      ? header->Function()->BridgeDeclaration()
                      : header),
      implicit(leading)
{
}

size_t RuntimeParameterCount(Signature const *signature)
{
    return signature->ArgCount() + (signature->HasRestParameter() ? 1U : 0U);
}

Type const *RuntimeParameterType(Signature const *signature, size_t index)
{
    ES2PANDA_ASSERT(index < RuntimeParameterCount(signature));
    return index < signature->ArgCount() ? signature->Params()[index]->TsType() : signature->RestVar()->TsType();
}

static bool HaveSameRuntimeParameterCount(RuntimeSignature const &first, RuntimeSignature const &second)
{
    auto left = RuntimeParameterCount(first.header);
    auto right = RuntimeParameterCount(second.header);
    return left + first.implicit.Size() == right + second.implicit.Size() &&
           left == RuntimeParameterCount(first.declaration) && right == RuntimeParameterCount(second.declaration);
}

static RuntimeType const &RuntimeParameter(RuntimeTypeQuery &query, RuntimeSignature const &view, size_t index)
{
    auto offset = static_cast<size_t>(view.header->IsExtensionFunction());
    if (index >= offset && !view.implicit.Empty()) {
        if (index - offset < view.implicit.Size()) {
            return query.Get(view.implicit[index - offset], RuntimeTypeUse::DECLARATION_PARAMETER);
        }
        index -= view.implicit.Size();
    }
    auto *original = RuntimeParameterType(view.declaration, index);
    auto const &slot = query.Get(original, RuntimeTypeUse::DECLARATION_PARAMETER);
    if (view.header == view.declaration) {
        return slot;
    }
    return query.Get(RuntimeParameterType(view.header, index), slot.kind == RuntimeType::Kind::PRIMITIVE
                                                                   ? RuntimeTypeUse::DECLARATION_PARAMETER
                                                                   : RuntimeTypeUse::VALUE);
}

static RuntimeType const &RuntimeResult(RuntimeTypeQuery &query, RuntimeSignature const &view)
{
    auto const &slot = query.Get(view.declaration->ReturnType(), RuntimeTypeUse::DECLARATION_RETURN);
    if (view.header == view.declaration) {
        return slot;
    }
    return query.Get(view.header->ReturnType(), slot.kind == RuntimeType::Kind::PRIMITIVE
                                                    ? RuntimeTypeUse::DECLARATION_RETURN
                                                    : RuntimeTypeUse::RETURN);
}

bool RuntimeSignatureParametersIdentical(RuntimeSignature const &first, RuntimeSignature const &second)
{
    second.header->CheckDomain(first.header->Domain());
    if (!HaveSameRuntimeParameterCount(first, second)) {
        return false;
    }
    // These are emitted key comparisons, including error-recovery spellings.
    // Equal keys do not establish a source relation or prove an invalid type.
    RuntimeTypeQuery query(first.header->Domain());
    for (size_t index = 0; index < RuntimeParameterCount(first.header) + first.implicit.Size(); ++index) {
        if (!RuntimeParameter(query, first, index).SameDescriptor(RuntimeParameter(query, second, index))) {
            return false;
        }
    }
    return true;
}

bool OverrideParameterDescriptorsMatch(Signature const *base, Signature const *derived)
{
    // Compare the inherited contract after substituting its receiver. The
    // generic declaration's original slots belong to the bridge, if needed.
    // Keep each method's own bounds when erasing its local type parameters.
    return RuntimeSignatureParametersIdentical(RuntimeSignature(base, base), RuntimeSignature(derived, derived));
}

bool RuntimeSignatureIsIdenticalTo(Signature const *first, Signature const *second)
{
    return RuntimeSignatureIsIdenticalTo(RuntimeSignature(first), RuntimeSignature(second));
}

bool RuntimeSignatureIsIdenticalTo(RuntimeSignature const &left, RuntimeSignature const &right)
{
    if (!RuntimeSignatureParametersIdentical(left, right)) {
        return false;
    }
    RuntimeTypeQuery query(left.header->Domain());
    return RuntimeResult(query, left).SameDescriptor(RuntimeResult(query, right));
}

}  // namespace ark::es2panda::checker
