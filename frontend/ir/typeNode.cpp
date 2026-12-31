/**
 * Copyright (c) 2021-2025 Huawei Device Co., Ltd.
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

#include "ir/astNode.h"
#include "ir/ets/typeReference.h"
#include "ir/expressions/identifier.h"
#include "varbinder/declaration.h"
#include "varbinder/variable.h"
#include "typeNode.h"
#include "opaqueTypeNode.h"

namespace ark::es2panda::ir {

lexer::TokenType TypeNode::BoundBuiltin() const
{
    auto *target = IsTypeReference() ? AsTypeReference()->TargetName()->Variable() : nullptr;
    auto *decl = target == nullptr ? nullptr : target->Declaration();
    return decl != nullptr && decl->IsIntrinsicTypeDecl() ? decl->AsIntrinsicTypeDecl()->Builtin()
                                                        : lexer::TokenType::LITERAL_IDENT;
}

TypeNode *TypeNode::Clone(ArenaAllocator *const allocator, AstNode *const parent)
{
    if (auto *const type = TsType(); type != nullptr) {
        auto *const clone = allocator->New<OpaqueTypeNode>(type, allocator);
        ES2PANDA_ASSERT(clone != nullptr);
        if (parent != nullptr) {
            clone->SetParent(parent);
        }
        return clone;
    }
    return this;
}

}  // namespace ark::es2panda::ir
