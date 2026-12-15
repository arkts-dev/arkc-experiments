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

#include "arrayLiteralLowering.h"
#include "checker/checker.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/ets/resizableArrayType.h"
#include "checker/types/signature.h"
#include "compiler/lowering/util.h"
#include "ir/astNodeHelpers.h"
#include "ir/astNode.h"
#include "ir/ets/newArrayInstanceExpression.h"
#include "ir/ets/newMultiDimArrayInstanceExpression.h"
#include "ir/expression.h"
#include "ir/expressions/arrayExpression.h"
#include "ir/expressions/blockExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/memberExpression.h"
#include "ir/opaqueTypeNode.h"
#include "ir/statement.h"
#include "ir/statements/forUpdateStatement.h"

namespace ark::es2panda::compiler {

using AstNodePtr = ir::AstNode *;

std::string_view ArrayLiteralLowering::Name() const
{
    return "ArrayLiteralLowering";
}

ArenaVector<ir::Statement *> ArrayLiteralLowering::GenerateDefaultCallToConstructor(ir::Identifier *arraySymbol,
                                                                                    checker::Type *eleType,
                                                                                    checker::Signature const *sig)
{
    std::stringstream ss;
    std::vector<ir::AstNode *> newStmts;
    if (!eleType->IsUnionType() && !eleType->IsAnyType()) {
        auto *indexSymbol = Gensym(Context());
        auto *lengthSymbol = Gensym(Context());
        auto *typeNode = checker_->AllocNode<ir::OpaqueTypeNode>(eleType, Allocator());
        ES2PANDA_ASSERT(typeNode != nullptr);

        ss << "let @@I1 : int = @@I2.length.toInt();";
        newStmts.emplace_back(lengthSymbol);
        newStmts.emplace_back(arraySymbol->Clone(Allocator(), nullptr));
        ss << "for (let @@I3 = 0; @@I4 < @@E5;  @@I6 = @@I7 + 1) {";
        newStmts.emplace_back(indexSymbol);
        newStmts.emplace_back(indexSymbol->Clone(Allocator(), nullptr));
        newStmts.emplace_back(lengthSymbol->Clone(Allocator(), nullptr));
        newStmts.emplace_back(indexSymbol->Clone(Allocator(), nullptr));
        newStmts.emplace_back(indexSymbol->Clone(Allocator(), nullptr));

        if (!sig->HasRestParameter()) {
            ss << "@@I8[@@I9] = new @@T10();";
        } else {
            ss << "let restArgs = new Array<Any>();";
            ss << "@@I8[@@I9] = new @@T10(restArgs);";
        }
        newStmts.emplace_back(arraySymbol->Clone(Allocator(), nullptr));
        newStmts.emplace_back(indexSymbol->Clone(Allocator(), nullptr));
        ES2PANDA_ASSERT(typeNode != nullptr);
        newStmts.emplace_back(typeNode->Clone(Allocator(), nullptr));
        ss << "}";
    } else {
        ArenaVector<ir::Statement *> emptyStatement(Allocator()->Adapter());
        return emptyStatement;
    }

    return parser_->CreateFormattedStatements(ss.str(), newStmts);
}

ir::AstNode *ArrayLiteralLowering::TryTransformLiteralArrayToRefArray(ir::ArrayExpression *literalArray)
{
    if (ir::IsInAnnotation(literalArray)) {
        return literalArray;
    }

    auto literalArrayType = literalArray->TsType() != nullptr ? literalArray->TsType() : literalArray->PreferredType();
    if (!literalArrayType->IsResizableArrayType()) {
        return literalArray;
    }

    auto *parent = literalArray->Parent();
    auto *loweringResult = CreateInitializedArray(Context(), literalArray->Elements(), literalArrayType, literalArray->Range());
    ES2PANDA_ASSERT(loweringResult != nullptr);
    loweringResult->SetRange(literalArray->Range());
    loweringResult->SetParent(parent);

    auto bscope = varbinder::LexicalScope<varbinder::Scope>::Enter(varbinder_, NearestScope(parent));
    CheckLoweredNode(varbinder_, checker_, loweringResult);
    return loweringResult;
}

ir::AstNode *ArrayLiteralLowering::TryTransformNewArrayExprToRefArray(ir::NewArrayInstanceExpression *newExpr)
{
    if (newExpr->TsType()->IsArrayType()) {
        return newExpr;
    }
    ES2PANDA_ASSERT(newExpr->TsType()->IsResizableArrayType());

    auto *arrayType = newExpr->TsType()->AsResizableArrayType()->ElementType();
    std::vector<ir::AstNode *> newStmts;
    auto *genSymIdent = Gensym(Context());

    std::stringstream ss;
    ss << "let @@I1: Array<@@T2> = @@E3;";
    auto *type = checker_->AllocNode<ir::OpaqueTypeNode>(arrayType, Allocator());
    newStmts.emplace_back(genSymIdent);
    newStmts.emplace_back(type);
    newStmts.emplace_back(CreateUninitializedResizableArray(Context(), newExpr->Dimension(), newExpr->TsType()));

    ArenaVector<ir::Statement *> statements(Allocator()->Adapter());
    auto *newArrStatement = parser_->CreateFormattedStatement(ss.str(), newStmts);
    statements.emplace_back(newArrStatement);
    auto newArrElementStatements = GenerateDefaultCallToConstructor(genSymIdent, arrayType, newExpr->Signature());
    statements.insert(statements.end(), newArrElementStatements.begin(), newArrElementStatements.end());
    auto returnStmt = parser_->CreateFormattedStatement("@@I1", genSymIdent->Clone(Allocator(), nullptr));
    statements.emplace_back(returnStmt);
    auto *loweringResult = checker_->AllocNode<ir::BlockExpression>(std::move(statements));
    loweringResult->SetRange(newExpr->Range());
    loweringResult->SetParent(newExpr->Parent());
    auto *scope = NearestScope(loweringResult->Parent());
    auto bscope = varbinder::LexicalScope<varbinder::Scope>::Enter(varbinder_, scope);
    CheckLoweredNode(varbinder_, checker_, loweringResult);
    return loweringResult;
}

ir::Statement *ArrayLiteralLowering::CreateNestedArrayCreationStatement(ArenaVector<ir::Identifier *> &identDims,
                                                                        size_t currentDim, checker::Type *type,
                                                                        ir::Expression *expr, checker::Signature const *sig)
{
    auto *genSymIdent = Gensym(Context());
    auto *arraySymbol = Gensym(Context());
    auto *lastDimIdent = identDims[currentDim - 1];
    auto *currentDimIdent = identDims[currentDim];
    auto *arrayType = type->AsResizableArrayType()->ElementType();
    auto arrayAccessExpr = checker_->AllocNode<ir::MemberExpression>(
        expr->Clone(Allocator(), nullptr)->AsExpression(), genSymIdent->Clone(Allocator(), nullptr),
        ir::MemberExpressionKind::ELEMENT_ACCESS, true, false);

    std::string creationTemplate =
        "for (let @@I1 = 0; @@I2 < @@I3; @@I4 = @@I5 + 1) { let @@I6 : Array<@@T7> = @@E8; "
        "@@E9 = @@I10}";
    ir::Statement *forUpdateStmt = parser_->CreateFormattedStatement(
        creationTemplate, genSymIdent, genSymIdent->Clone(Allocator(), nullptr),
        lastDimIdent->Clone(Allocator(), nullptr), genSymIdent->Clone(Allocator(), nullptr),
        genSymIdent->Clone(Allocator(), nullptr), arraySymbol, arrayType,
        CreateUninitializedResizableArray(Context(), currentDimIdent, type), arrayAccessExpr,
        arraySymbol->Clone(Allocator(), nullptr));
    if (identDims.size() > currentDim + 1) {
        auto consequentStmt =
            CreateNestedArrayCreationStatement(identDims, currentDim + 1, arrayType, arrayAccessExpr, sig);
        forUpdateStmt->AsForUpdateStatement()->Body()->AsBlockStatement()->AddStatement(consequentStmt);
    } else if (identDims.size() == currentDim + 1) {
        // For last dim, initialize the array elements.
        auto newArrElementStatements = GenerateDefaultCallToConstructor(arraySymbol, arrayType, sig);
        forUpdateStmt->AsForUpdateStatement()->Body()->AsBlockStatement()->AddStatements(newArrElementStatements);
    }

    return forUpdateStmt;
}

ArenaVector<ir::Identifier *> ArrayLiteralLowering::TransformDimVectorToIdentVector(
    ArenaVector<ir::Expression *> &dimVector, ArenaVector<ir::Statement *> &stmts)
{
    std::vector<ir::AstNode *> statements;
    ArenaVector<ir::Identifier *> idents(Allocator()->Adapter());
    auto addNode = [&statements](ir::AstNode *node) -> size_t {
        statements.emplace_back(node);
        return statements.size();
    };

    std::stringstream ss;
    for (size_t i = 0; i < dimVector.size(); ++i) {
        idents.emplace_back(Gensym(Context()));
        ss << "let @@I" << addNode(idents[i]) << " = @@E" << addNode(dimVector[i]->Clone(Allocator(), nullptr)) << ";";
    }
    auto parsedStatement = parser_->CreateFormattedStatements(ss.str(), statements);
    stmts.insert(stmts.end(), parsedStatement.begin(), parsedStatement.end());
    return idents;
}

ir::AstNode *ArrayLiteralLowering::TryTransformNewMultiDimArrayToRefArray(
    ir::NewMultiDimArrayInstanceExpression *newExpr)
{
    if (newExpr->TsType()->IsArrayType()) {
        return newExpr;
    }
    ES2PANDA_ASSERT(newExpr->TsType()->IsResizableArrayType());
    ArenaVector<ir::Statement *> statements(Allocator()->Adapter());
    // Create outer forloop
    auto arrayType = newExpr->TsType()->AsResizableArrayType()->ElementType();
    auto *genSymIdent = Gensym(Context());
    std::string newArray = "let @@I1 : Array<@@T2> = @@E3;";
    auto idents = TransformDimVectorToIdentVector(newExpr->Dimensions(), statements);
    auto newArraystatement = parser_->CreateFormattedStatements(
        newArray, genSymIdent, arrayType,
        CreateUninitializedResizableArray(Context(), idents[0]->Clone(Allocator(), nullptr), newExpr->TsType()));
    auto nestedArrayCreationStmt =
        CreateNestedArrayCreationStatement(idents, 1, arrayType, genSymIdent, newExpr->Signature());
    auto returnStmt = parser_->CreateFormattedStatement("@@I1", genSymIdent->Clone(Allocator(), nullptr));
    statements.insert(statements.end(), newArraystatement.begin(), newArraystatement.end());
    statements.push_back(nestedArrayCreationStmt);
    statements.push_back(returnStmt);
    auto loweringResult = checker_->AllocNode<ir::BlockExpression>(std::move(statements));
    loweringResult->SetRange(newExpr->Range());
    loweringResult->SetParent(newExpr->Parent());
    auto *scope = NearestScope(loweringResult->Parent());
    auto bscope = varbinder::LexicalScope<varbinder::Scope>::Enter(varbinder_, scope);
    CheckLoweredNode(varbinder_, checker_, loweringResult);
    return loweringResult;
}

void ArrayLiteralLowering::Setup()
{
    parser_ = Context()->parser;
    varbinder_ = Context()->parserProgram->Binder();
    checker_ = Context()->GetChecker();
}

bool ArrayLiteralLowering::PerformForProgram(parser::Program *program)
{
    program->Ast()->TransformChildrenRecursively(
        [this](ir::AstNode *ast) -> AstNodePtr {
            if (ast->IsArrayExpression()) {
                return TryTransformLiteralArrayToRefArray(ast->AsArrayExpression());
            }
            if (ast->IsNewArrayInstanceExpression()) {
                return TryTransformNewArrayExprToRefArray(ast->AsNewArrayInstanceExpression());
            }
            if (ast->IsNewMultiDimArrayInstanceExpression()) {
                return TryTransformNewMultiDimArrayToRefArray(ast->AsNewMultiDimArrayInstanceExpression());
            }
            return ast;
        });

    return true;
}

ArenaAllocator *ArrayLiteralLowering::Allocator()
{
    return checker_->Allocator();
}

}  // namespace ark::es2panda::compiler
