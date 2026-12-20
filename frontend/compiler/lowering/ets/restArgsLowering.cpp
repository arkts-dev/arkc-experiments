/**
 * Copyright (c) 2026 Huawei Device Co., Ltd.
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

#include "checker/checker.h"
#include "checker/types/ets/arrayType.h"
#include "checker/types/signature.h"
#include "compiler/lowering/ets/restArgsLowering.h"
#include "compiler/lowering/ets/spreadLowering.h"
#include "compiler/lowering/util.h"
#include "ir/base/spreadElement.h"
#include "ir/ets/newClassInstanceExpression.h"
#include "ir/expressions/blockExpression.h"
#include "ir/expressions/callExpression.h"

#include <algorithm>

namespace ark::es2panda::compiler {

// Ordinary rest arguments stay in the checked call. Only a source spread
// requires iteration or copying before the physical container is passed.
static void ExpandRestSpread(public_lib::Context *context, ir::Expression *call,
                             checker::Signature const *signature, ArenaVector<ir::Expression *> &args)
{
    if (signature == nullptr || !signature->HasRestParameter() || args.size() <= signature->ArgCount()) {
        return;
    }
    auto first = args.begin() + signature->ArgCount();
    if (std::none_of(first, args.end(), [](auto *arg) { return arg->IsSpreadElement(); })) {
        return;
    }

    auto *checker = context->GetChecker();
    auto *container = signature->RestContainer();
    if (call->IsCallExpression()) {
        auto *expr = call->AsCallExpression();
        auto *type = checker->GetNormalizedType(expr->Callee()->TsType());
        // LEGACY manually bound calls can lack the selected arrow. Lambda
        // lowering still uses the callee type to identify its invoke entry.
        if (expr->ArrowView() != nullptr || (type != nullptr && type->IsArrowType())) {
            if (container->IsTupleType()) {
                return;  // A finite arrow receives its arguments positionally.
            }
            container = checker->CreateArrayType(checker->GetElementTypeOfArray(container));
        }
    }

    CheckedInitializers initializers;
    auto *allocator = context->Allocator();
    ArenaVector<ir::Expression *> inputs(first, args.end(), allocator->Adapter());
    const lexer::SourceRange range {inputs.front()->Start(), inputs.back()->End()};
    auto *copy = CreateSpreadLiteral(context, inputs, container, initializers);
    auto *spread = context->AllocNode<ir::SpreadElement>(ir::AstNodeType::SPREAD_ELEMENT, allocator, copy);
    copy->SetRange(range);
    spread->SetRange(range);
    spread->SetParent(call);
    args.erase(first, args.end());
    args.push_back(spread);
    auto *binder = checker->Binder();
    auto scope = varbinder::LexicalScope<varbinder::Scope>::Enter(binder, NearestScope(call));
    CheckLoweredNode(binder, checker, spread, initializers);
}

bool RestArgsLowering::PerformForProgram(parser::Program *program)
{
    program->Ast()->IterateRecursivelyPostorder([ctx = Context()](ir::AstNode *node) {
        if (node->IsCallExpression()) {
            auto *call = node->AsCallExpression();
            ExpandRestSpread(ctx, call, call->Signature(), call->Arguments());
        } else if (node->IsNewClassInstanceExpression()) {
            auto *call = node->AsNewClassInstanceExpression();
            ExpandRestSpread(ctx, call, call->Signature(), call->GetArguments());
        }
    });
    return true;
}

}  // namespace ark::es2panda::compiler
