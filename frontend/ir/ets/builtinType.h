/*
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

#ifndef ES2PANDA_IR_BUILTIN_TYPE_H
#define ES2PANDA_IR_BUILTIN_TYPE_H

#include "ir/typeNode.h"
#include "lexer/token/token.h"

namespace ark::es2panda::ir {
// A type keyword has a fixed meaning and no identifier to bind.
// Preserve its spelling even when two keywords denote the same type.
class BuiltinType final : public TypeNode {
public:
    explicit BuiltinType(lexer::TokenType keyword, ArenaAllocator *allocator)
        : TypeNode(AstNodeType::BUILTIN_TYPE, allocator), keyword_(keyword)
    {
        ES2PANDA_ASSERT(lexer::Token::IsBuiltinType(keyword));
    }

    lexer::TokenType Keyword() const
    {
        return keyword_;
    }

    void TransformChildren(const NodeTransformer &cb) override;
    void Iterate(const NodeTraverser &cb) const override;
    void Dump(ir::AstDumper *dumper) const override;
    void Dump(ir::SrcDumper *dumper) const override;

    void Accept(ASTVisitorT *v) override
    {
        v->Accept(this);
    }

    [[nodiscard]] BuiltinType *Clone(ArenaAllocator *allocator, AstNode *parent) override;

private:
    const lexer::TokenType keyword_;
};
}  // namespace ark::es2panda::ir

#endif
