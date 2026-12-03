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
#include "checker/semanticAnalyzerHelpers.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/ets/unionType.h"
#include "checker/types/typeRelation.h"
#include "compiler/lowering/ets/objectIterator.h"
#include "compiler/lowering/ets/setJumpTarget.h"
#include "compiler/lowering/loopBody.h"
#include "compiler/lowering/util.h"
#include "generated/signatures.h"
#include "ir/astNode.h"
#include "ir/expressions/identifier.h"
#include "ir/opaqueTypeNode.h"
#include "ir/statement.h"
#include "ir/statements/blockStatement.h"
#include "ir/statements/forOfStatement.h"
#include "ir/statements/variableDeclaration.h"
#include "ir/statements/whileStatement.h"
#include "libarkbase/macros.h"
#include "parser/parser.h"

#include <cstddef>
#include <string>
#include <string_view>

namespace ark::es2panda::compiler {

static constexpr std::size_t const WHILE_LOOP_POSITION = 1U;

std::string_view ObjectIteratorLowering::Name() const
{
    return "ObjectIteratorLowering";
}

static ir::Identifier *GetLoopVariable(public_lib::Context *context, ir::ForOfStatement *forOfStatement)
{
    if (auto *const left = forOfStatement->Left(); left->IsVariableDeclaration()) {
        auto *const declaration = left->AsVariableDeclaration();
        return declaration->Declarators().at(0U)->Id()->AsIdentifier()->Clone(context->Allocator(), nullptr);
    }

    if (auto *const left = forOfStatement->Left(); left->IsIdentifier()) {
        auto *loopVariableIdent = Gensym(context);
        ES2PANDA_ASSERT(loopVariableIdent != nullptr);
        loopVariableIdent->SetName(left->AsIdentifier()->Name());
        return loopVariableIdent;
    }

    ES2PANDA_UNREACHABLE();
}

static std::string GetDeclarationPrefix(ir::ForOfStatement *forOfStatement)
{
    if (auto *const left = forOfStatement->Left(); left->IsVariableDeclaration()) {
        return left->AsVariableDeclaration()->Kind() != ir::VariableDeclaration::VariableDeclarationKind::CONST
                   ? "let "
                   : "const ";
    }
    return "";
}

static ir::Statement *GenerateLoweredStatement(public_lib::Context *context, ir::ForOfStatement *forOfStatement,
                                               ir::Expression *iterator, checker::Type *elementType,
                                               checker::Type *bindingType)
{
    auto *parser = context->parser;
    auto *allocator = context->Allocator();
    auto *iterIdent = Gensym(context);
    auto *nextIdent = Gensym(context);
    auto *loopVariableIdent = GetLoopVariable(context, forOfStatement);
    loopVariableIdent->SetVariable(nullptr);
    loopVariableIdent->SetTsType(nullptr);
    loopVariableIdent->SetTypeAnnotation(nullptr);
    std::string declPrefix = GetDeclarationPrefix(forOfStatement);
    std::string const stdWhile =
        "const @@I1 = @@E2; while (true) { const @@I3 = @@I4.next(); "
        "if (@@I5.done) break; " +
        declPrefix + "@@I6" + (declPrefix.empty() ? "" : ": @@T9") + " = (@@I7.value as @@T8); }";
    return parser->CreateFormattedStatement(stdWhile, iterIdent, iterator, nextIdent,
                                            iterIdent->Clone(allocator, nullptr), nextIdent->Clone(allocator, nullptr),
                                            loopVariableIdent, nextIdent->Clone(allocator, nullptr), elementType,
                                            bindingType);
}

ir::Expression *CreateIteratorCall(public_lib::Context *ctx, ir::Expression *source, checker::Type *sourceType,
                                   checker::Type *elementType)
{
    auto call = [ctx](ir::Expression *expr) {
        return ctx->parser->CreateFormattedExpression("(@@E1)." + std::string(Signatures::ITERATOR_METHOD) + "()", expr);
    };
    auto *checker = ctx->GetChecker();
    if (!checker->GetMemberLookupType(sourceType)->IsUnionType()) {
        return call(source);
    }

    ArenaVector<checker::Type *> arguments({elementType}, ctx->Allocator()->Adapter());
    auto *relation = checker->Relation();
    auto *iterable = checker->GlobalBuiltinIterableType()->SubstituteArguments(relation, arguments);
    if (relation->IsSubtypeOf(sourceType, iterable)) {
        // Every receiver implements this interface entry, including classes
        // that also implement a more specific interface redeclaring it.
        return call(ctx->parser->CreateFormattedExpression("(@@E1 as @@T2)", source, iterable));
    }
    // A structural iterable supplies its own method. Every returned iterator
    // implements Iterator<E>, which is covariant in the checked element type.
    auto *iterator = checker->GlobalBuiltinIteratorType()->SubstituteArguments(relation, arguments);
    return ctx->parser->CreateFormattedExpression("(@@E1 as @@T2)", call(source), iterator);
}

static ir::Statement *ProcessObjectIterator(public_lib::Context *context, ir::ForOfStatement *forOfStatement,
                                            checker::Type *sourceType)
{
    auto *const checker = context->GetChecker();

    auto *const varbinder = context->GetChecker()->Binder();
    ES2PANDA_ASSERT(varbinder != nullptr);
    auto statementScope = varbinder::LexicalScope<varbinder::Scope>::Enter(varbinder, NearestScope(forOfStatement));

    // Termination is carried by done; a yielded element may itself be nullish.
    auto *const elementType = checker::GetForOfElementType(checker, sourceType, forOfStatement->Right());
    if (elementType->IsTypeError()) {
        return forOfStatement;
    }

    auto *source = forOfStatement->Right();
    auto *iterator = CreateIteratorCall(context, source, source->TsType(), elementType);
    auto *left = forOfStatement->Left();
    auto *binding = left->IsVariableDeclaration() ? left->AsVariableDeclaration()->Declarators()[0]->Id()->Variable()
                                                  : left->AsIdentifier()->Variable();
    ES2PANDA_ASSERT(binding != nullptr && binding->TsType() != nullptr);
    ir::Statement *loweringResult =
        GenerateLoweredStatement(context, forOfStatement, iterator, elementType, binding->TsType());

    ES2PANDA_ASSERT(loweringResult != nullptr);
    loweringResult->SetParent(forOfStatement->Parent());
    loweringResult->SetRange(forOfStatement->Range());

    auto loweredWhile = loweringResult->AsBlockStatement()->Statements()[WHILE_LOOP_POSITION]->AsWhileStatement();
    auto whileBody = loweredWhile->Body()->AsBlockStatement();
    ES2PANDA_ASSERT(checker != nullptr);
    CheckLoweredNode(varbinder, checker, loweringResult);
    auto *body = forOfStatement->Body();
    whileBody->AddStatement(body);
    RetargetLoopJumps(forOfStatement, loweredWhile, whileBody);
    BindTransferredLoopBody(varbinder, body, whileBody->Scope(), left->IsVariableDeclaration() ? binding : nullptr);

    return loweringResult;
}

bool ObjectIteratorLowering::PerformForProgram(parser::Program *program)
{
    auto *checker = Context()->GetChecker();
    program->Ast()->TransformChildrenRecursively([context = Context(), checker](ir::AstNode *node) -> ir::AstNode * {
        if (node->IsForOfStatement()) {
            auto *loop = node->AsForOfStatement();
            auto *type = checker->GetMemberLookupType(loop->Right()->TsType());
            auto hasIterator = [](checker::Type const *t) { return t->IsObjectType() || t->IsTupleType(); };
            if (hasIterator(type) || (type->IsUnionType() && type->AsUnionType()->AllOfConstituentTypes(hasIterator))) {
                return ProcessObjectIterator(context, loop, type);
            }
        }
        return node;
    });
    return true;
}
}  // namespace ark::es2panda::compiler
