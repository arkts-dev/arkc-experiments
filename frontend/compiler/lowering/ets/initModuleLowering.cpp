/**
 * Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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

#include "compiler/lowering/ets/initModuleLowering.h"

#include "compiler/lowering/util.h"
#include "generated/signatures.h"
#include "ir/ets/intrinsicNode.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/literals/stringLiteral.h"
#include "ir/expressions/memberExpression.h"
#include "ir/statements/expressionStatement.h"
#include "parser/parser.h"
#include "parser/program/program.h"

namespace ark::es2panda::compiler {

bool InitModuleLowering::Perform()
{
    auto *ctx = Context();
    auto *allocator = ctx->Allocator();
    for (auto [statement, target] : ctx->parser->ModuleInitializations()) {
        if (target == nullptr) {
            // The import diagnostic already explains the failure. Never bind a failed directive as a call.
            auto *error = ctx->AllocNode<ir::Identifier>(allocator);
            error->SetRange(statement->GetExpression()->Range());
            statement->SetExpression(error);
            continue;
        }
        // The target's declared module name is known once its header has been parsed.
        ArenaVector<ir::Expression *> params(allocator->Adapter());
        params.push_back(ctx->AllocNode<ir::StringLiteral>(util::StringView(target->ModuleName())));
        auto *module = ctx->AllocNode<ir::IntrinsicNode>("typereference", std::move(params));
        auto *init = ctx->AllocNode<ir::Identifier>(Signatures::CLASS_INITIALIZE_METHOD, allocator);
        auto *callee = ctx->AllocNode<ir::MemberExpression>(module, init, ir::MemberExpressionKind::PROPERTY_ACCESS,
                                                           false, false);
        auto *call = ctx->AllocNode<ir::CallExpression>(callee, ArenaVector<ir::Expression *>(allocator->Adapter()),
                                                       nullptr, false);
        SetSourceRangesRecursively(call, statement->GetExpression()->Range());
        statement->SetExpression(call);
    }
    return true;
}

}  // namespace ark::es2panda::compiler
