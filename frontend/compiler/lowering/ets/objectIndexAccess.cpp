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

#include "checker/checker.h"
#include "checker/declarations.h"
#include "checker/signatureMatch.h"
#include "checker/types/ets/tupleType.h"
#include "checker/types/globalTypesHolder.h"
#include "compiler/lowering/ets/enumPostCheckLowering.h"
#include "compiler/lowering/util.h"
#include "generated/signatures.h"
#include "ir/astNode.h"
#include "ir/expression.h"
#include "ir/expressions/assignmentExpression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/literals/numberLiteral.h"
#include "ir/expressions/memberExpression.h"
#include "ir/expressions/thisExpression.h"
#include "ir/opaqueTypeNode.h"
#include "objectIndexAccess.h"

#include <cstddef>
#include <string>
#include <utility>

namespace ark::es2panda::compiler {
static ir::CallExpression *CreateIndexCall(public_lib::Context *ctx, ir::MemberExpression *member,
                                           ir::Expression *value = nullptr)
{
    auto bindings = member->GetComponentTypeMemberAccessors();
    if (bindings.empty()) {
        // Enum type names use a generated static index operation.
        ES2PANDA_ASSERT(value == nullptr);
        static const std::string source =
            std::string {"@@E1."} + std::string {Signatures::GET_INDEX_METHOD} + "(@@E2)";
        return ctx->parser->CreateFormattedExpression(source, member->Object(), member->Property())->AsCallExpression();
    }
    ES2PANDA_ASSERT(bindings.Size() == 1);
    auto *match = std::get<checker::SignatureMatch const *>(bindings[0].second);
    auto selected = checker::FindSelectedMethod(ctx->GetChecker(), member->ObjType(), *match);
    auto *receiver = member->Object();
    auto invocation = MethodInvocation::VIRTUAL;
    if (receiver->IsSuperExpression()) {
        invocation = MethodInvocation::DIRECT;
        // A super invocation passes this to the selected base declaration.
        receiver = ctx->AllocNode<ir::ThisExpression>();
        receiver->SetRange(member->Object()->Range());
    }
    auto *allocator = ctx->Allocator();
    auto *callee = CreateMethodReference(ctx, invocation, selected.owner, selected.signature, receiver);
    ArenaVector<ir::Expression *> arguments(allocator->Adapter());
    arguments.push_back(member->Property());
    if (value != nullptr) {
        arguments.push_back(value);
    }
    return CreateCallExpression(ctx, callee, std::move(arguments), match->typeArguments);
}

static ir::CallExpression *LowerIndexAccess(public_lib::Context *ctx, ir::MemberExpression *member,
                                            ir::AssignmentExpression *assignment = nullptr)
{
    auto *checker = ctx->GetChecker();
    auto *original = assignment == nullptr ? static_cast<ir::Expression *>(member) : assignment;
    auto *call = CreateIndexCall(ctx, member, assignment == nullptr ? nullptr : assignment->Right());
    call->SetParent(original->Parent());
    call->SetRange(original->Range());
    if (assignment == nullptr) {
        call->AddModifiers(ir::ModifierFlags::GETTER);
    }
    auto *binder = checker->Binder();
    auto scope = varbinder::LexicalScope<varbinder::Scope>::Enter(binder, NearestScope(original->Parent()));
    CheckLoweredNode(binder, checker, call);
    LowerEnumCallArguments(ctx, call);
    if (assignment != nullptr) {
        call->AddModifiers(ir::ModifierFlags::SETTER);
    }
    return call;
}

static ir::AstNode *ProcessTupleSetAccess(public_lib::Context *ctx, ir::AssignmentExpression *assignmentExpression)
{
    auto *const memberExpression = assignmentExpression->Left()->AsMemberExpression();

    ES2PANDA_ASSERT_POS(memberExpression->Property()->IsNumberLiteral(), memberExpression->Property()->Start());
    auto *const checker = ctx->GetChecker();
    auto const tupleThreshold = checker->GetGlobalTypesHolder()->VariadicTupleTypeThreshold();

    std::size_t value = memberExpression->Property()->AsNumberLiteral()->Number().GetInt();
    ES2PANDA_ASSERT(value >= tupleThreshold);
    value -= tupleThreshold;

    auto const code = "@@E1." + std::string {compiler::Signatures::TUPLE_ARRAY} + '.' +
                      std::string {compiler::Signatures::SET_INDEX_METHOD} + '(' + std::to_string(value) + ", @@E2)";

    auto *loweringResult =
        ctx->parser->CreateFormattedExpression(code, memberExpression->Object(), assignmentExpression->Right());
    loweringResult->SetParent(assignmentExpression->Parent());
    SetSourceRangesRecursively(loweringResult, assignmentExpression->Range());

    auto *const varbinder = checker->Binder();
    auto *scope = NearestScope(assignmentExpression->Parent());
    auto bscope = varbinder::LexicalScope<varbinder::Scope>::Enter(varbinder, scope);
    CheckLoweredNode(varbinder, checker, loweringResult);

    return loweringResult;
}

ir::Expression *CreateTupleRead(public_lib::Context *ctx, ir::Expression *receiver, size_t index,
                                checker::Type *element)
{
    auto threshold = ctx->GetChecker()->GetGlobalTypesHolder()->VariadicTupleTypeThreshold();
    if (index < threshold) {
        return ctx->parser->CreateFormattedExpression("@@E1.$" + std::to_string(index), receiver);
    }
    auto code = "@@E1." + std::string {Signatures::TUPLE_ARRAY} + '.' + std::string {Signatures::GET_INDEX_METHOD} +
                '(' + std::to_string(index - threshold) + ") as @@T2";
    return ctx->parser->CreateFormattedExpression(code, receiver,
                                                  ctx->AllocNode<ir::OpaqueTypeNode>(element, ctx->Allocator()));
}

static ir::AstNode *ProcessTupleGetAccess(public_lib::Context *ctx, ir::MemberExpression *memberExpression,
                                          checker::TupleType const *tupleType)
{
    auto *checker = ctx->GetChecker();
    auto index = memberExpression->Property()->AsNumberLiteral()->Number().GetInt();
    auto *loweringResult = CreateTupleRead(ctx, memberExpression->Object(), index, tupleType->GetTypeAtIndex(index));
    loweringResult->SetParent(memberExpression->Parent());
    loweringResult->SetRange(memberExpression->Property()->Range());

    auto *const varbinder = checker->Binder();
    auto *scope = NearestScope(memberExpression->Parent());
    auto bscope = varbinder::LexicalScope<varbinder::Scope>::Enter(varbinder, scope);
    CheckLoweredNode(varbinder, checker, loweringResult);

    return loweringResult;
}

bool ObjectIndexLowering::PerformForProgram(parser::Program *program)
{
    const auto isGetSetExpression = [](const ir::MemberExpression *const memberExpr) {
        return memberExpr->Kind() == ir::MemberExpressionKind::ELEMENT_ACCESS && memberExpr->ObjType() != nullptr;
    };

    auto tupleReceiver =
        [checker = Context()->GetChecker()](ir::MemberExpression *member) -> checker::TupleType const * {
        if (member->Kind() != ir::MemberExpressionKind::ELEMENT_ACCESS) {
            return nullptr;
        }
        // Prefer the checked receiver, including narrowed and generic tuple types.
        auto *type = member->ReceiverType();
        if (type == nullptr) {
            type = checker->GetMemberLookupType(member->Object()->TsType());
        }
        return type->IsTupleType() ? type->AsTupleType() : nullptr;
    };

    program->Ast()->TransformChildrenRecursivelyPostorder([ctx = Context(), &isGetSetExpression,
                                                           &tupleReceiver](ir::AstNode *ast) -> ir::AstNode * {
        if (ast->IsAssignmentExpression() && ast->AsAssignmentExpression()->Left()->IsMemberExpression()) {
            auto *assignment = ast->AsAssignmentExpression();
            auto *member = assignment->Left()->AsMemberExpression();
            if (isGetSetExpression(member)) {
                return LowerIndexAccess(ctx, member, assignment);
            }
            if (tupleReceiver(member) != nullptr) {
                return ProcessTupleSetAccess(ctx, assignment);
            }
        }
        if (!ast->IsMemberExpression()) {
            return ast;
        }
        auto *member = ast->AsMemberExpression();
        auto *parent = member->Parent();
        bool const writes = parent->IsAssignmentExpression() && parent->AsAssignmentExpression()->Left() == member;
        if (isGetSetExpression(member)) {
            return writes ? ast : LowerIndexAccess(ctx, member);
        }
        if (auto *type = tupleReceiver(member); type != nullptr) {
            // Direct tuple fields remain assignment references. Only
            // writes to the variadic backing array need a separate call.
            auto threshold = ctx->GetChecker()->GetGlobalTypesHolder()->VariadicTupleTypeThreshold();
            if (!writes || static_cast<size_t>(member->Property()->AsNumberLiteral()->Number().GetInt()) < threshold) {
                return ProcessTupleGetAccess(ctx, member, type);
            }
        }
        return ast;
    });

    return true;
}

bool ObjectIndexLowering::PostconditionForProgram(const parser::Program *program)
{
    return !program->Ast()->IsAnyChild([](const ir::AstNode *ast) {
        return ast->IsMemberExpression() &&
               ast->AsMemberExpression()->Kind() == ir::MemberExpressionKind::ELEMENT_ACCESS &&
               ast->AsMemberExpression()->ObjType() != nullptr;
    });
}

}  // namespace ark::es2panda::compiler
