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
#include "checker/typeCreation.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/ets/tupleType.h"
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

// Tuples expose their checked wrapper protocol only at this lowering boundary.
static checker::Type const *IteratorObjectView(checker::Checker *checker, checker::Type const *type)
{
    type = checker->GetApparentType(type);
    return type->IsTupleType() ? type->AsTupleType()->GetWrapperType() : type;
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
                                               ir::AstNode *typeNode, checker::Type *receiverType, checker::Type *bindingType)
{
    auto *const parser = context->parser;
    ES2PANDA_ASSERT(parser != nullptr);
    auto *const allocator = context->Allocator();
    auto *iterIdent = Gensym(context);
    auto *nextIdent = Gensym(context);
    auto *loopVariableIdent = GetLoopVariable(context, forOfStatement);
    loopVariableIdent->SetVariable(nullptr);
    loopVariableIdent->SetTsType(nullptr);
    loopVariableIdent->SetTypeAnnotation(nullptr);
    std::string declPrefix = GetDeclarationPrefix(forOfStatement);
    auto *source = forOfStatement->Right();
    if (receiverType != nullptr) {
        source = parser->CreateFormattedExpression("@@E1 as @@T2", source, receiverType);
    }

    std::string const stdWhile = "let @@I1 = (@@E2)." + std::string {compiler::Signatures::ITERATOR_METHOD} +
                                 "(); "
                                 "while (true) { "
                                 "let @@I3 = @@I4.next(); "
                                 "if (@@I5.done) break; " +
                                 declPrefix + "@@I6" + (declPrefix.empty() ? "" : ": @@T9") + " = (@@I7.value as @@T8); }";

    return parser->CreateFormattedStatement(stdWhile, iterIdent, source, nextIdent,
                                            iterIdent->Clone(allocator, nullptr), nextIdent->Clone(allocator, nullptr),
                                            loopVariableIdent, nextIdent->Clone(allocator, nullptr), typeNode, bindingType);
}

static checker::Type *CommonIterableReceiver(checker::Checker *checker, checker::Type *source)
{
    auto *view = checker->GetApparentType(source);
    if (!view->IsUnionType()) {
        return nullptr;
    }
    auto const &members = view->AsUnionType()->ConstituentTypes();
    auto *receiver = checker::CreateCommonNominalSupertype(
        checker, Span<checker::Type *const>(members.data(), members.size()), checker->GlobalBuiltinIterableType());
    // A nominal covariant Iterable view avoids dispatching independently over
    // IteratorResult<T> fields. The source must prove this upcast: structural
    // iterables without that interface retain their ordinary checked calls.
    return receiver != nullptr && checker->Relation()->IsSubtypeOf(source, receiver) ? receiver : nullptr;
}

static ir::Statement *ProcessObjectIterator(public_lib::Context *context, ir::ForOfStatement *forOfStatement)
{
    auto *const allocator = context->Allocator();
    auto *const checker = context->GetChecker();

    auto *const varbinder = context->GetChecker()->Binder();
    ES2PANDA_ASSERT(varbinder != nullptr);
    auto statementScope = varbinder::LexicalScope<varbinder::Scope>::Enter(varbinder, NearestScope(forOfStatement));

    // Protocol lookup checks source visibility. Binder scope alone does not
    // establish the class that owns this loop: private/protected iterators can
    // be accessible here even though lookup from the lowering's outer context
    // would reject them. Generated calls still undergo ordinary checking below.
    checker::SavedCheckerContext checkerContext(checker, checker::CheckerStatus::NO_OPTS,
                                                ContainingClass(forOfStatement));

    // Termination is carried by done; a yielded element may itself be nullish.
    auto *const elementType =
        checker::GetForOfElementType(checker, forOfStatement->Right()->TsType(), forOfStatement->Right());
    if (elementType->IsTypeError()) {
        return forOfStatement;
    }
    auto *typeNode = allocator->New<ir::OpaqueTypeNode>(elementType, allocator);

    auto *left = forOfStatement->Left();
    auto *binding = left->IsVariableDeclaration()
                        ? left->AsVariableDeclaration()->Declarators()[0]->Id()->Variable()
                        : left->AsIdentifier()->Variable();
    ES2PANDA_ASSERT(binding != nullptr && binding->TsType() != nullptr);
    auto *receiverType = CommonIterableReceiver(checker, forOfStatement->Right()->TsType());
    ir::Statement *loweringResult =
        GenerateLoweredStatement(context, forOfStatement, typeNode, receiverType, binding->TsType());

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
    auto hasIterator = [checker](checker::Type const *exprType) -> bool {
        return IteratorObjectView(checker, exprType)->IsObjectType();
    };

    program->Ast()->TransformChildrenRecursively(
        // clang-format off
        [context = Context(), checker, &hasIterator](ir::AstNode *ast) -> ir::AstNode* {
            // clang-format on
            if (ast->IsForOfStatement()) {
                if (auto const *const exprType = checker->GetApparentType(ast->AsForOfStatement()->Right()->TsType());
                    hasIterator(exprType) || (exprType != nullptr && exprType->IsUnionType() &&
                                              exprType->AsUnionType()->AllOfConstituentTypes(hasIterator))) {
                    return ProcessObjectIterator(context, ast->AsForOfStatement());
                }
            }
            return ast;
        });

    return true;
}
}  // namespace ark::es2panda::compiler
