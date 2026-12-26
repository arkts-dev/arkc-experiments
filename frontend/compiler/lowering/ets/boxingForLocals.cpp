/**
 * Copyright (c) 2024-2026 Huawei Device Co., Ltd.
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
#include "checker/typeCreation.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/typeRelation.h"
#include "compiler/lowering/ets/boxingForLocals.h"
#include "compiler/lowering/util.h"
#include "compiler/tir/build.h"
#include "ir/astNodeHelpers.h"
#include "ir/base/catchClause.h"
#include "ir/base/scriptFunction.h"
#include "ir/ets/newClassInstanceExpression.h"
#include "ir/ets/parameterExpression.h"
#include "ir/expressions/assignmentExpression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/literals/nullLiteral.h"
#include "ir/expressions/literals/undefinedLiteral.h"
#include "ir/opaqueTypeNode.h"
#include "ir/statements/blockStatement.h"
#include "ir/statements/variableDeclaration.h"
#include "ir/statements/variableDeclarator.h"
#include "util/nodeAllocator.h"
#include "varbinder/scope.h"

#include <algorithm>
#include <vector>

namespace ark::es2panda::compiler {

// A closure can observe a write in the declaring function even if it only
// reads the binding. CAPTURED_MODIFIED covers writes across the boundary only.
LocalUsage AnalyzeLocals(ir::ScriptFunction const *func, BodyTransforms const *transforms)
{
    LocalUsage usage;
    func->IterateRecursively([&](ir::AstNode *node) {
        if (!node->IsIdentifier() || ir::BindingWrite(node->AsIdentifier()) == nullptr) {
            return;
        }
        auto *var = node->AsIdentifier()->Variable();
        if (var != nullptr && var->HasFlag(varbinder::VariableFlags::LOCAL) &&
            !var->HasFlag(varbinder::VariableFlags::PER_ITERATION) &&
            !var->HasFlag(varbinder::VariableFlags::PROPERTY) && !var->IsGlobalVariable()) {
            usage.written.insert(var);
        }
    });
    if (usage.written.empty()) {
        return usage;
    }

    func->IterateRecursively([&](ir::AstNode *node) {
        if (!node->IsIdentifier()) {
            return;
        }
        auto *var = node->AsIdentifier()->Variable();
        if (usage.written.count(var) == 0 || usage.shared.count(var) != 0) {
            return;
        }
        if (varbinder::EnclosingCaptureScope(NearestScope(node)) != varbinder::EnclosingCaptureScope(var->GetScope())) {
            usage.shared.insert(var);
            return;
        }
        // A lazy argument introduces a closure boundary absent from the source scopes.
        if (transforms != nullptr && !transforms->arguments.empty()) {
            for (auto *parent = node;
                 parent != nullptr && parent != var->GetScope()->Node() && !parent->IsScriptFunction();
                 parent = parent->Parent()) {
                if (transforms->IsThunk(parent)) {
                    usage.shared.insert(var);
                    break;
                }
            }
        }
    });
    return usage;
}

static ir::Identifier *Reference(public_lib::Context *ctx, varbinder::Variable *var, ir::AstNode const *source)
{
    auto *id = ctx->AllocNode<ir::Identifier>(var->Name(), ctx->allocator);
    id->SetVariable(var);
    id->SetTsType(var->TsType());
    id->SetRange(source->Range());
    return id;
}

CaptureBox PlanCaptureBox(checker::Checker *checker, checker::Type *type, bool initialized)
{
    checker::Type *defaultArgument = nullptr;
    if (!initialized) {
        if (checker->Relation()->IsIdenticalTo(type, checker->GlobalNullType())) {
            defaultArgument = checker->GlobalNullType();
        } else if (!type->IsObjectType() || !type->IsUnboxableObject()) {
            // Definite assignment governs the reads. Until the first store,
            // a reference cell can contain undefined even when the local cannot.
            defaultArgument = checker->GlobalUndefinedType();
            type = checker::CreateUnionType(checker, {type, defaultArgument});
        }
    }
    auto *box = checker->GlobalBuiltinBoxType(type);
    auto const &ctors = box->ConstructSignatures(checker);
    size_t const count = initialized || defaultArgument != nullptr ? 1U : 0U;
    auto ctor = std::find_if(ctors.begin(), ctors.end(), [count](auto *sig) { return sig->ArgCount() == count; });
    ES2PANDA_ASSERT(ctor != ctors.end());
    return {box, *ctor, defaultArgument};
}

static ir::NewClassInstanceExpression *CreateBox(public_lib::Context *ctx, ir::Identifier *id, ir::Expression *value)
{
    auto plan = PlanCaptureBox(ctx->GetChecker(), id->Variable()->TsType(), value != nullptr);
    auto args = ArenaVector<ir::Expression *>(ctx->allocator->Adapter());
    if (plan.defaultArgument != nullptr) {
        value = plan.defaultArgument->IsNullType() ? static_cast<ir::Expression *>(ctx->AllocNode<ir::NullLiteral>())
                                                   : ctx->AllocNode<ir::UndefinedLiteral>();
        value->SetTsType(plan.defaultArgument);
        value->SetRange(id->Range());
    }
    if (value != nullptr) {
        args.push_back(value);
    }
    auto *ref = ctx->AllocNode<ir::OpaqueTypeNode>(plan.type, ctx->allocator);
    ref->SetRange(id->Range());
    auto *init =
        util::NodeAllocator::ForceSetParent<ir::NewClassInstanceExpression>(ctx->allocator, ref, std::move(args));
    init->SetSignature(plan.constructor);
    init->SetTsType(plan.type);
    init->SetRange(id->Range());
    return init;
}

static ir::VariableDeclarator *DeclareBox(public_lib::Context *ctx, ir::Identifier *id, ir::Expression *value,
                                          varbinder::Scope *scope, util::StringView name)
{
    auto *init = CreateBox(ctx, id, value);
    auto *allocator = ctx->allocator;
    auto *binding = ctx->AllocNode<ir::Identifier>(name, allocator);
    auto *decl = util::NodeAllocator::ForceSetParent<ir::VariableDeclarator>(
        allocator, ir::VariableDeclaratorFlag::CONST, binding, init);
    auto *variable = allocator->New<varbinder::LocalVariable>(allocator->New<varbinder::ConstDecl>(name, binding),
                                                              varbinder::VariableFlags::LOCAL |
                                                                  varbinder::VariableFlags::INITIALIZED);
    variable->SetScope(scope);
    variable->SetTsType(init->TsType());
    scope->InsertBinding(name, variable);
    binding->SetVariable(variable);
    binding->SetTsType(init->TsType());
    binding->SetRange(id->Range());
    decl->SetTsType(init->TsType());
    decl->SetRange(id->Range());
    return decl;
}

static ir::VariableDeclaration *BoxParameter(public_lib::Context *ctx, ir::Identifier *id, ir::BlockStatement *body)
{
    auto *decl = DeclareBox(ctx, id, Reference(ctx, id->Variable(), id), body->Scope(), GenName(ctx).View());
    ArenaVector<ir::VariableDeclarator *> decls {ctx->allocator->Adapter()};
    decls.push_back(decl);
    auto *statement = util::NodeAllocator::ForceSetParent<ir::VariableDeclaration>(
        ctx->allocator, ir::VariableDeclaration::VariableDeclarationKind::CONST, ctx->allocator, std::move(decls));
    statement->SetParent(body);
    statement->SetRange(id->Range());
    return statement;
}

static ir::Expression *AccessBox(public_lib::Context *ctx, varbinder::Variable *box, ir::Expression *source,
                                 ir::Expression *value)
{
    auto *checker = ctx->GetChecker();
    auto *owner = box->TsType()->AsObjectType();
    auto *method =
        owner->GetOwnProperty(checker, checker::PropertyType::INSTANCE_METHOD, value == nullptr ? "get" : "set");
    ArenaVector<ir::Expression *> args {ctx->allocator->Adapter()};
    if (value != nullptr) {
        args.push_back(value);
    }
    auto *call = CreateBoundInstanceCall(ctx, source, Reference(ctx, box, source), method, std::move(args));
    auto *entry = call->Signature();
    // Guard the checked use directly from the declaration slot. The cell's
    // element type may be wider than either the read or the assigned value.
    auto *result = source->TsType();
    if (value != nullptr && result->IsNeverType()) {
        result = entry->ReturnType();
    }
    call->SetTsType(result);
    call->SetUncheckedType(
        checker->GuaranteedTypeForUncheckedCast(entry->Function()->Signature()->ReturnType(), result));
    return call;
}

static void HandleScriptFunction(public_lib::Context *ctx, ir::ScriptFunction *func)
{
    auto shared = AnalyzeLocals(func).shared;
    if (shared.empty()) {
        return;
    }
    auto boxes = ArenaMap<varbinder::Variable *, varbinder::Variable *>(ctx->allocator->Adapter());
    std::vector<ir::VariableDeclaration *> parameters;
    func->TransformChildrenRecursivelyPostorder([&](ir::AstNode *node) -> ir::AstNode * {
        if (node->IsVariableDeclarator() && node->AsVariableDeclarator()->Id()->IsIdentifier() &&
            shared.count(node->AsVariableDeclarator()->Id()->Variable()) != 0) {
            auto *decl = node->AsVariableDeclarator();
            auto *id = decl->Id()->AsIdentifier();
            auto *scope = id->Variable()->GetScope();
            scope->EraseBinding(id->Name());
            auto *replacement = DeclareBox(ctx, id, decl->Init(), scope, id->Name());
            replacement->SetParent(decl->Parent());
            replacement->SetRange(decl->Range());
            boxes.emplace(id->Variable(), replacement->Id()->Variable());
            return replacement;
        }
        if (node->IsAssignmentExpression() && node->AsAssignmentExpression()->Left()->IsIdentifier()) {
            auto *assignment = node->AsAssignmentExpression();
            auto found = boxes.find(assignment->Left()->Variable());
            if (found != boxes.end()) {
                ES2PANDA_ASSERT(assignment->OperatorType() == lexer::TokenType::PUNCTUATOR_SUBSTITUTION);
                return AccessBox(ctx, found->second, assignment, assignment->Right());
            }
        }
        if (!node->IsIdentifier() || shared.count(node->AsIdentifier()->Variable()) == 0) {
            return node;
        }
        auto *id = node->AsIdentifier();
        auto *parent = node->Parent();
        if (parent->IsSpreadElement() && parent->Parent()->IsParameterExpression()) {
            parent = parent->Parent();
        }
        if ((parent->IsParameterExpression() && parent->AsParameterExpression()->Ident() == id) ||
            (parent->IsCatchClause() && parent->AsCatchClause()->Param() == id)) {
            auto *body = parent->IsCatchClause() ? parent->AsCatchClause()->Body()
                                                 : parent->Parent()->AsScriptFunction()->Body()->AsBlockStatement();
            auto *decl = BoxParameter(ctx, id, body);
            parameters.push_back(decl);
            boxes.emplace(id->Variable(), decl->Declarators().front()->Id()->Variable());
        } else if (!(parent->IsAssignmentExpression() && parent->AsAssignmentExpression()->Left() == id)) {
            if (auto found = boxes.find(id->Variable()); found != boxes.end()) {
                return AccessBox(ctx, found->second, id, nullptr);
            }
        }
        return node;
    });
    // Initializers read the incoming slots directly, outside the source rewrite.
    for (auto it = parameters.rbegin(); it != parameters.rend(); ++it) {
        auto &body = (*it)->Parent()->AsBlockStatement()->StatementsForUpdates();
        body.insert(body.begin(), *it);
    }
}

bool BoxingForLocals::PerformForProgram(parser::Program *program)
{
    std::function<void(ir::AstNode *)> visit = [&](ir::AstNode *node) {
        if (node->IsScriptFunction()) {
            HandleScriptFunction(Context(), node->AsScriptFunction());
        } else {
            node->Iterate(visit);
        }
    };
    program->Ast()->Iterate(visit);
    return true;
}

}  // namespace ark::es2panda::compiler
