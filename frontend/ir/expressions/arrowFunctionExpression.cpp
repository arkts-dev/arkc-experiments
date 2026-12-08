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

#include "ir/annotationAllowed.h"
#include "ir/astDump.h"
#include "ir/astNode.h"
#include "ir/astNodeFlags.h"
#include "ir/base/scriptFunction.h"
#include "ir/ets/parameterExpression.h"
#include "ir/expression.h"
#include "ir/expressions/arrowFunctionExpression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/srcDump.h"
#include "ir/statements/variableDeclarator.h"
#include "varbinder/scope.h"
#include "varbinder/variable.h"

namespace ark::es2panda::ir {
void ArrowFunctionExpression::SetFunction(ScriptFunction *func)
{
    this->func_ = func;

    if (func != nullptr) {
        func->SetParent(this);
    }
}

void ArrowFunctionExpression::TransformChildren(const NodeTransformer &cb)
{
    if (auto *transformedNode = cb(func_); func_ != transformedNode) {
        func_->SetTransformedNode(transformedNode);
        func_ = transformedNode->AsScriptFunction();
    }

    TransformAnnotations(cb);
}

void ArrowFunctionExpression::Iterate(const NodeTraverser &cb) const
{
    cb(func_);

    IterateAnnotations(cb);
}

void ArrowFunctionExpression::Dump(ir::AstDumper *dumper) const
{
    dumper->Add({{"type", "ArrowFunctionExpression"},
                 {"function", func_},
                 {"annotations", AstDumper::Optional(Annotations())}});
}

void ArrowFunctionExpression::Dump(ir::SrcDumper *dumper) const
{
    DumpAnnotations(dumper);
    dumper->Add("(");
    if (func_->IsScriptFunction() && func_->AsScriptFunction()->IsAsyncFunc()) {
        dumper->Add("async ");
    }
    func_->Dump(dumper);
    dumper->Add(")");
}

ArrowFunctionExpression::ArrowFunctionExpression(ArrowFunctionExpression const &other, ArenaAllocator *const allocator)
    : AnnotationAllowed<Expression>(static_cast<Expression const &>(other), allocator)
{
    ES2PANDA_ASSERT(other.func_ != nullptr);
    auto *function = other.func_->Clone(allocator, this);
    ES2PANDA_ASSERT(function != nullptr);
    func_ = function->AsScriptFunction();
}

ArrowFunctionExpression *ArrowFunctionExpression::Clone(ArenaAllocator *const allocator, AstNode *const parent)
{
    auto *const clone = allocator->New<ArrowFunctionExpression>(*this, allocator);
    ES2PANDA_ASSERT(clone);

    if (parent != nullptr) {
        clone->SetParent(parent);
    }

    if (HasAnnotations()) {
        clone->SetAnnotations(Annotations());
    }

    clone->SetRange(Range());
    return clone;
}

static void ResetArrowSignature(ScriptFunction *function)
{
    for (auto *param : function->Params()) {
        if (!param->IsParameterExpression()) {
            continue;
        }
        auto *ident = param->AsParameterExpression()->Ident();
        if (ident->TypeAnnotation() == nullptr && ident->Variable() != nullptr) {
            ident->Variable()->SetTsType(nullptr);
            ident->SetTsType(nullptr);
        }
    }
    function->SetPreferredReturnType(nullptr);
    function->SetSignature(nullptr);
}

void ArrowFunctionExpression::CleanCheckInformation()
{
    auto reset = [](AstNode *node) {
        if (node->IsArrowFunctionExpression()) {
            ResetArrowSignature(node->AsArrowFunctionExpression()->Function());
        }
        if (node->IsVariableDeclarator()) {
            auto *id = node->AsVariableDeclarator()->Id();
            if (id->IsIdentifier() && id->Variable() != nullptr) {
                id->Variable()->SetTsType(nullptr);
            }
        }
        if (node->IsOpaqueTypeNode() || !node->IsTyped()) {
            return;
        }
        node->AsTyped()->SetPreferredType(nullptr);
        node->AsTyped()->SetTsType(nullptr);
        if (node->IsExpression()) {
            node->AsExpression()->SetConditionValue(std::nullopt);
        }
        if (node->IsIdentifier() && node->Parent()->IsCallExpression() &&
            node->Parent()->AsCallExpression()->Callee() == node) {
            auto *variable = node->Variable();
            auto *declaration = variable != nullptr ? variable->Declaration() : nullptr;
            // Keep lexical value bindings. Rechecking can select another call
            // signature, but a local variable's declaration does not change.
            if (declaration == nullptr || !variable->HasFlag(varbinder::VariableFlags::LOCAL) ||
                (!declaration->IsParameterDecl() && !declaration->IsVarDecl() &&
                 !declaration->IsLetOrConstDecl() && !declaration->IsReadonlyDecl())) {
                node->AsTyped()->SetVariable(nullptr);
            }
        }
    };
    IterateRecursivelyPostorder(reset);
    reset(this);
}

bool ArrowFunctionExpression::IsVarFromSubscope(const varbinder::Variable *var) const
{
    // The parameter scope's and the function scope's common ancestor lives outside the function, so we have to check
    // them separetely.
    return Function()->Scope()->IsSuperscopeOf(var->GetScope()) ||
           Function()->Scope()->ParamScope()->IsSuperscopeOf(var->GetScope());
}

}  // namespace ark::es2panda::ir
