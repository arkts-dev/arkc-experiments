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

#ifndef ES2PANDA_IR_FUNCTION_TYPE_H
#define ES2PANDA_IR_FUNCTION_TYPE_H

#include "ir/typeNode.h"
#include "ir/base/scriptFunctionSignature.h"

namespace ark::es2panda::checker {
class SemanticAnalyzer;
}  // namespace ark::es2panda::checker

namespace ark::es2panda::ir {
class TSTypeParameterDeclaration;

class FunctionType final : public TypeNode {
public:
    explicit FunctionType(FunctionSignature &&signature, ir::ScriptFunctionFlags const funcFlags,
                          ArenaAllocator *const allocator) noexcept
        : TypeNode(AstNodeType::FUNCTION_TYPE, allocator), signature_(std::move(signature)), funcFlags_(funcFlags)
    {
    }

    FunctionType() = delete;
    ~FunctionType() override = default;
    NO_COPY_SEMANTIC(FunctionType);
    NO_MOVE_SEMANTIC(FunctionType);

    [[nodiscard]] bool IsScopeBearer() const noexcept override
    {
        return true;
    }

    [[nodiscard]] varbinder::Scope *Scope() const noexcept override
    {
        return GetHistoryNodeAs<FunctionType>()->scope_;
    }

    void SetScope(varbinder::Scope *scope)
    {
        GetOrCreateHistoryNodeAs<FunctionType>()->scope_ = scope;
    }

    void ClearScope() noexcept override
    {
        SetScope(nullptr);
    }

    const TSTypeParameterDeclaration *TypeParams() const
    {
        return GetHistoryNodeAs<FunctionType>()->signature_.TypeParams();
    }

    TSTypeParameterDeclaration *TypeParams()
    {
        return GetHistoryNodeAs<FunctionType>()->signature_.TypeParams();
    }

    void SetTypeParams(TSTypeParameterDeclaration *typeParams);

    const ArenaVector<ir::Expression *> &Params() const
    {
        return GetHistoryNodeAs<FunctionType>()->signature_.Params();
    }

    void SetParams(ArenaVector<Expression *> &&paramsList);

    const TypeNode *ReturnType() const
    {
        return GetHistoryNodeAs<FunctionType>()->signature_.ReturnType();
    }

    TypeNode *ReturnType()
    {
        return GetHistoryNodeAs<FunctionType>()->signature_.ReturnType();
    }

    void SetReturnType(TypeNode *returnType)
    {
        auto newNode = GetOrCreateHistoryNodeAs<FunctionType>();
        newNode->signature_.SetReturnType(returnType);

        returnType->SetParent(newNode);
    }

    ir::TSInterfaceDeclaration *FunctionalInterface()
    {
        return GetHistoryNodeAs<FunctionType>()->functionalInterface_;
    }

    const ir::TSInterfaceDeclaration *FunctionalInterface() const
    {
        return GetHistoryNodeAs<FunctionType>()->functionalInterface_;
    }

    void SetFunctionalInterface(ir::TSInterfaceDeclaration *functionalInterface)
    {
        GetOrCreateHistoryNodeAs<FunctionType>()->functionalInterface_ = functionalInterface;
    }

    ir::ScriptFunctionFlags Flags()
    {
        return GetHistoryNodeAs<FunctionType>()->funcFlags_;
    }

    ir::ScriptFunctionFlags Flags() const
    {
        return GetHistoryNodeAs<FunctionType>()->funcFlags_;
    }

    bool IsExtensionFunction() const
    {
        return GetHistoryNodeAs<FunctionType>()->signature_.HasReceiver();
    }

    void TransformChildren(const NodeTransformer &cb, std::string_view transformationName) override;
    void Iterate(const NodeTraverser &cb) const override;
    void Dump(ir::AstDumper *dumper) const override;
    void Dump(ir::SrcDumper *dumper) const override;
    checker::Type *GetType([[maybe_unused]] checker::Checker *checker) override;

    void Accept(ASTVisitorT *v) override
    {
        v->Accept(this);
    }

    [[nodiscard]] FunctionType *Clone(ArenaAllocator *allocator, AstNode *parent) override;

private:
    varbinder::Scope *scope_ {};
    FunctionSignature signature_;
    ir::TSInterfaceDeclaration *functionalInterface_ {};
    ir::ScriptFunctionFlags funcFlags_;
};
}  // namespace ark::es2panda::ir

#endif
