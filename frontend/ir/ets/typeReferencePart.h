/*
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

#ifndef ES2PANDA_IR_TYPE_REFERENCE_PART_H
#define ES2PANDA_IR_TYPE_REFERENCE_PART_H

#include "ir/typeNode.h"

namespace ark::es2panda::ir {

class TypeReferencePart final : public TypeNode {
public:
    explicit TypeReferencePart(ir::Expression *name, ir::TSTypeParameterInstantiation *typeParams,
                               ir::TypeReferencePart *prev, ArenaAllocator *const allocator)
        : TypeNode(AstNodeType::TYPE_REFERENCE_PART, allocator), name_(name), typeParams_(typeParams), prev_(prev)
    {
    }

    explicit TypeReferencePart(ir::Expression *name, ArenaAllocator *const allocator)
        : TypeNode(AstNodeType::TYPE_REFERENCE_PART, allocator), name_(name)
    {
    }

    ir::TypeReferencePart *Previous()
    {
        return GetHistoryNodeAs<TypeReferencePart>()->prev_;
    }

    const ir::TypeReferencePart *Previous() const
    {
        return GetHistoryNodeAs<TypeReferencePart>()->prev_;
    }

    void SetPrevious(ir::TypeReferencePart *prev);

    ir::Expression *Name()
    {
        return GetHistoryNodeAs<TypeReferencePart>()->name_;
    }

    void SetName(ir::Expression *name);

    ir::TSTypeParameterInstantiation *TypeParams()
    {
        return GetHistoryNodeAs<TypeReferencePart>()->typeParams_;
    }

    void SetTypeParams(ir::TSTypeParameterInstantiation *typeParams);

    const ir::TSTypeParameterInstantiation *TypeParams() const
    {
        return GetHistoryNodeAs<TypeReferencePart>()->typeParams_;
    }

    const ir::Expression *Name() const
    {
        return GetHistoryNodeAs<TypeReferencePart>()->name_;
    }

    void TransformChildren(const NodeTransformer &cb, std::string_view transformationName) override;
    void Iterate(const NodeTraverser &cb) const override;
    void Dump(ir::AstDumper *dumper) const override;
    void Dump(ir::SrcDumper *dumper) const override;
    checker::Type *GetType([[maybe_unused]] checker::Checker *checker) override;
    ir::Identifier *GetIdent();

    void Accept(ASTVisitorT *v) override
    {
        v->Accept(this);
    }

    [[nodiscard]] TypeReferencePart *Clone(ArenaAllocator *allocator, AstNode *parent) override;

private:
    checker::Type *HandleInternalTypes(checker::Checker *checker);

    friend class SizeOfNodeTest;

    EPtr<ir::Expression> name_;
    EPtr<ir::TSTypeParameterInstantiation> typeParams_ {};
    EPtr<ir::TypeReferencePart> prev_ {};
};
}  // namespace ark::es2panda::ir

#endif
