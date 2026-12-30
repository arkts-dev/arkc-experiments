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

#include "extensionAccessorLowering.h"
#include "checker/checker.h"
#include "checker/semanticAnalyzerHelpers.h"
#include "checker/types/signature.h"
#include "compiler/lowering/util.h"
#include "ir/base/scriptFunction.h"
#include "ir/ets/parameterExpression.h"
#include "ir/expressions/arrowFunctionExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/thisExpression.h"
#include "ir/opaqueTypeNode.h"
#include "varbinder/binder.h"
#include "varbinder/variable.h"

namespace ark::es2panda::compiler {

void MaterializeArrowParameters(public_lib::Context *context, ir::ScriptFunction *function)
{
    auto *signature = function->Signature();
    if (signature == nullptr || function->Params().size() >= signature->ArgCount()) {
        return;
    }
    auto *allocator = context->Allocator();
    auto *binder = context->GetChecker()->Binder();
    auto scope = varbinder::LexicalScope<varbinder::FunctionParamScope>::Enter(binder, function->Scope()->ParamScope());
    for (size_t i = function->Params().size(); i < signature->ArgCount(); ++i) {
        auto *type = signature->Params()[i]->TsType();
        auto name = i == 0 && signature->IsExtensionFunction() ? varbinder::Binder::MANDATORY_PARAM_THIS
                                                               : GenName(context).View();
        auto *annotation = context->AllocNode<ir::OpaqueTypeNode>(type, allocator);
        auto *id = context->AllocNode<ir::Identifier>(name, allocator);
        using Kind = ir::ParameterExpression::Kind;
        auto kind = i < signature->MinArgCount() ? Kind::REQUIRED : Kind::OPTIONAL;
        auto *param = context->AllocNode<ir::ParameterExpression>(id, annotation, kind, allocator);
        param->SetParent(function);
        param->SetRange(function->Range());
        auto *variable = binder->AddParamDecl(param);
        variable->SetTsType(type);
        param->SetVariable(variable);
        id->SetTsType(type);
        param->SetTsType(type);
        function->EmplaceParams(param);
    }
}

static ir::AstNode *LowerExtensionReceiverReference(public_lib::Context *context, ir::ThisExpression *node)
{
    auto *function = checker::FindExtensionReceiverFunction(node);
    if (function == nullptr) {
        return node;
    }
    auto *receiver = function->Params().front()->AsParameterExpression()->Variable();
    auto *reference = context->AllocNode<ir::Identifier>(receiver->Name(), context->Allocator());
    reference->SetParent(node->Parent());
    reference->SetRange(node->Range());
    reference->SetVariable(receiver);
    reference->SetTsType(node->TsType());
    return reference;
}

bool CallTargetPhase::PerformForProgram(parser::Program *program)
{
    program->Ast()->TransformChildrenRecursivelyPreorder(
        [context = Context()](ir::AstNode *node) -> ir::AstNode * {
            if (node->IsArrowFunctionExpression()) {
                MaterializeArrowParameters(context, node->AsArrowFunctionExpression()->Function());
            } else if (node->IsThisExpression()) {
                return LowerExtensionReceiverReference(context, node->AsThisExpression());
            }
            return node;
        });
    return true;
}

}  // namespace ark::es2panda::compiler
