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
#include "checker/ets/aliveAnalyzer.h"
#include "checker/semanticAnalyzerHelpers.h"
#include "checker/types/ets/arrowType.h"
#include "checker/types/typeRelation.h"
#include "ir/astNode.h"
#include "ir/base/catchClause.h"
#include "ir/base/classDefinition.h"
#include "ir/base/classProperty.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/scriptFunction.h"
#include "ir/ets/newClassInstanceExpression.h"
#include "ir/ets/structDeclaration.h"
#include "ir/expressions/arrowFunctionExpression.h"
#include "ir/expressions/assignmentExpression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/statement.h"
#include "ir/statements/blockStatement.h"
#include "ir/statements/breakStatement.h"
#include "ir/statements/classDeclaration.h"
#include "ir/statements/continueStatement.h"
#include "ir/statements/doWhileStatement.h"
#include "ir/statements/expressionStatement.h"
#include "ir/statements/forOfStatement.h"
#include "ir/statements/forUpdateStatement.h"
#include "ir/statements/ifStatement.h"
#include "ir/statements/labelledStatement.h"
#include "ir/statements/returnStatement.h"
#include "ir/statements/switchCaseStatement.h"
#include "ir/statements/switchStatement.h"
#include "ir/statements/throwStatement.h"
#include "ir/statements/tryStatement.h"
#include "ir/statements/variableDeclaration.h"
#include "ir/statements/variableDeclarator.h"
#include "ir/statements/whileStatement.h"
#include "ir/ts/tsInterfaceBody.h"
#include "ir/ts/tsInterfaceDeclaration.h"

#include <cstddef>
#include <utility>
#include <vector>

namespace ark::es2panda::checker {

void AliveAnalyzer::AnalyzeNodes(const ir::AstNode *node)
{
    node->Iterate([this](auto *childNode) { AnalyzeNode(childNode); });
}

void AliveAnalyzer::AnalyzeNode(const ir::AstNode *node)
{
    if (node == nullptr) {
        return;
    }

    switch (node->Type()) {
        case ir::AstNodeType::EXPRESSION_STATEMENT: {
            AnalyzeNode(node->AsExpressionStatement()->GetExpression());
            break;
        }
        case ir::AstNodeType::STRUCT_DECLARATION: {
            AnalyzeStructDecl(node->AsStructDeclaration());
            break;
        }
        case ir::AstNodeType::CLASS_DECLARATION: {
            AnalyzeClassDecl(node->AsClassDeclaration());
            break;
        }
        case ir::AstNodeType::TS_INTERFACE_DECLARATION: {
            AnalyzeInterfaceDecl(node->AsTSInterfaceDeclaration());
            break;
        }
        case ir::AstNodeType::METHOD_DEFINITION: {
            AnalyzeMethodDef(node->AsMethodDefinition());
            break;
        }
        case ir::AstNodeType::ARROW_FUNCTION_EXPRESSION: {
            AnalyzeArrFuncExp(node->AsArrowFunctionExpression());
            break;
        }
        case ir::AstNodeType::VARIABLE_DECLARATION: {
            AnalyzeVarDef(node->AsVariableDeclaration());
            break;
        }
        case ir::AstNodeType::ASSIGNMENT_EXPRESSION: {
            AnalyzeAssignExp(node->AsAssignmentExpression());
            break;
        }
        case ir::AstNodeType::CLASS_PROPERTY: {
            AnalyzeClassProp(node->AsClassProperty());
            break;
        }
        case ir::AstNodeType::BLOCK_STATEMENT: {
            AnalyzeStats(node->AsBlockStatement()->Statements());
            break;
        }
        case ir::AstNodeType::DO_WHILE_STATEMENT: {
            AnalyzeDoLoop(node->AsDoWhileStatement());
            break;
        }
        default: {
            break;
        }
    }

    // Helpers to reduce function size and pass code checker
    AnalyzeNodeHelper1(node);
    AnalyzeNodeHelper2(node);
}

// Helper function to reduce AnalyzeNode size and pass code checker
void AliveAnalyzer::AnalyzeNodeHelper1(const ir::AstNode *node)
{
    switch (node->Type()) {
        case ir::AstNodeType::WHILE_STATEMENT: {
            AnalyzeWhileLoop(node->AsWhileStatement());
            break;
        }
        case ir::AstNodeType::FOR_UPDATE_STATEMENT: {
            AnalyzeForLoop(node->AsForUpdateStatement());
            break;
        }
        case ir::AstNodeType::FOR_OF_STATEMENT: {
            AnalyzeForOfLoop(node->AsForOfStatement());
            break;
        }
        case ir::AstNodeType::IF_STATEMENT: {
            AnalyzeIf(node->AsIfStatement());
            break;
        }
        case ir::AstNodeType::LABELLED_STATEMENT: {
            AnalyzeLabelled(node->AsLabelledStatement());
            break;
        }
        case ir::AstNodeType::NEW_CLASS_INSTANCE_EXPRESSION: {
            AnalyzeNewClass(node->AsNewClassInstanceExpression());
            break;
        }
        case ir::AstNodeType::CALL_EXPRESSION: {
            AnalyzeCall(node->AsCallExpression());
            break;
        }
        case ir::AstNodeType::THROW_STATEMENT: {
            AnalyzeThrow(node->AsThrowStatement());
            break;
        }
        case ir::AstNodeType::SWITCH_STATEMENT: {
            AnalyzeSwitch(node->AsSwitchStatement());
            break;
        }
        default: {
            break;
        }
    }
}

// Helper function to reduce AnalyzeNode size and pass code checker
void AliveAnalyzer::AnalyzeNodeHelper2(const ir::AstNode *node)
{
    switch (node->Type()) {
        case ir::AstNodeType::TRY_STATEMENT: {
            AnalyzeTry(node->AsTryStatement());
            break;
        }
        case ir::AstNodeType::BREAK_STATEMENT: {
            AnalyzeBreak(node->AsBreakStatement());
            break;
        }
        case ir::AstNodeType::CONTINUE_STATEMENT: {
            AnalyzeContinue(node->AsContinueStatement());
            break;
        }
        case ir::AstNodeType::RETURN_STATEMENT: {
            AnalyzeReturn(node->AsReturnStatement());
            break;
        }
        default: {
            break;
        }
    }
}

void AliveAnalyzer::AnalyzeDef(const ir::AstNode *node)
{
    AnalyzeStat(node);
    if (node != nullptr && node->IsClassStaticBlock() && status_ == LivenessStatus::DEAD) {
        checker_->LogError(diagnostic::INIT_DOESNT_COMPLETE, {}, node->Start());
    }
}

void AliveAnalyzer::AnalyzeStat(const ir::AstNode *node)
{
    if (node == nullptr) {
        return;
    }

    if (status_ == LivenessStatus::DEAD) {
        checker_->LogDiagnostic(diagnostic::UNREACHABLE_STMT, node->Start());
        // The surrounding statement cannot execute, but each nested function
        // still has an independent entry and must satisfy its result contract.
        // Do not simulate the dead statement's own execution or publish its
        // jumps. Function visits preserve the enclosing state themselves.
        auto visitBodies = [&](auto &&self, ir::AstNode const *child) -> void {
            if (child->IsMethodDefinition() || child->IsArrowFunctionExpression()) {
                AnalyzeNode(child);
                return;
            }
            child->Iterate([&](ir::AstNode *nested) { self(self, nested); });
        };
        visitBodies(visitBodies, node);
        return;
    }

    if (node->IsClassStaticBlock()) {
        AnalyzeNodes(node);
        return;
    }

    AnalyzeNode(node);
}

void AliveAnalyzer::AnalyzeStats(const ArenaVector<ir::Statement *> &stats)
{
    for (const auto *it : stats) {
        AnalyzeStat(it);
    }
}

void AliveAnalyzer::AnalyzeStructDecl(const ir::StructDeclaration *structDecl)
{
    for (const auto *it : structDecl->Definition()->Body()) {
        AnalyzeNode(it);
    }
}

void AliveAnalyzer::AnalyzeClassDecl(const ir::ClassDeclaration *classDecl)
{
    LivenessStatus prevStatus = status_;

    for (const auto *it : classDecl->Definition()->Body()) {
        AnalyzeNode(it);
    }

    status_ = prevStatus;
}

void AliveAnalyzer::AnalyzeInterfaceDecl(const ir::TSInterfaceDeclaration *ifaceDecl)
{
    LivenessStatus prevStatus = status_;

    for (const auto *it : ifaceDecl->Body()->Body()) {
        AnalyzeNode(it);
    }

    status_ = prevStatus;
}

void AliveAnalyzer::AnalyzeFuncDef(const ir::ScriptFunction *func, Type *returnType,
                                   const lexer::SourcePosition &errorPos, bool isArrow)
{
    ES2PANDA_ASSERT(func != nullptr);
    if (func->Body() == nullptr || func->IsProxy()) {
        return;
    }

    // A nested function has its own entry and pending exits. An arrow after a
    // non-returning argument cannot revive its caller, and analyzing its body
    // must not erase a break already collected in the enclosing function.
    auto const enclosingStatus = status_;
    auto pending = std::move(PendingExits());
    auto oldPending = std::move(OldPendingExits());
    ClearPendingExits();
    status_ = LivenessStatus::ALIVE;
    AnalyzeStat(func->Body());

    const auto isSupertypeOfUndefined = checker_->Relation()->IsSubtypeOf(checker_->GlobalUndefinedType(), returnType);

    auto isSupertypeOfPromiseUndefined = false;

    if (checker_->IsPromiseType(returnType)) {
        auto unWrapReturnType = checker_->UnwrapPromiseType(returnType);
        isSupertypeOfPromiseUndefined =
            checker_->Relation()->IsSubtypeOf(checker_->GlobalUndefinedType(), unWrapReturnType);
    }

    bool checkReturn = !isSupertypeOfUndefined && !(func->IsAsyncFunc() && isSupertypeOfPromiseUndefined);
    if (status_ == LivenessStatus::ALIVE && checkReturn) {
        if (!func->HasReturnStatement()) {
            if (isArrow) {
                checker_->LogError(diagnostic::LAMBDA_MISSING_RETURN_STMT, {}, errorPos);
            } else {
                checker_->LogError(diagnostic::MISSING_RETURN_STMT, {}, errorPos);
            }
        } else {
            checker_->LogError(diagnostic::NONRETURNING_PATHS, {}, errorPos);
        }
    }

    // Static initialization executes at the declaration. Ordinary function and
    // arrow bodies do not execute when their declarations/values are visited.
    status_ = func->IsStaticBlock() ? And(enclosingStatus, status_) : enclosingStatus;
    PendingExits() = std::move(pending);
    OldPendingExits() = std::move(oldPending);
}

void AliveAnalyzer::AnalyzeMethodDef(const ir::MethodDefinition *methodDef)
{
    for (ir::MethodDefinition *overload : methodDef->Overloads()) {
        AnalyzeNode(overload);
    }

    auto *func = methodDef->Function();
    ES2PANDA_ASSERT(func != nullptr);

    if (func->Body() == nullptr || func->IsProxy()) {
        return;
    }

    ES2PANDA_ASSERT(methodDef->TsType() && methodDef->TsType()->IsMethodType());
    auto *signature = func->Signature();
    ES2PANDA_ASSERT(signature != nullptr);
    auto *returnType = signature->ReturnType();

    AnalyzeFuncDef(func, returnType, func->Start());
}

void AliveAnalyzer::AnalyzeArrFuncExp(const ir::ArrowFunctionExpression *arrFuncExp)
{
    auto *func = arrFuncExp->Function();

    if (func->Body() == nullptr || func->IsProxy() || arrFuncExp->TsType() == nullptr) {
        return;
    }

    ES2PANDA_ASSERT(arrFuncExp->TsType()->IsArrowType());
    auto *returnType = arrFuncExp->TsType()->AsArrowType()->ArrowSignature()->ReturnType();

    AnalyzeFuncDef(func, returnType, arrFuncExp->Start(), true);
}

void AliveAnalyzer::AnalyzeVarDef(const ir::VariableDeclaration *varDef)
{
    for (auto *it : varDef->Declarators()) {
        if (it->Init() == nullptr) {
            continue;
        }

        AnalyzeNode(it->Init());
    }
}

void AliveAnalyzer::AnalyzeAssignExp(const ir::AssignmentExpression *assignExp)
{
    if (assignExp->Left() != nullptr) {
        AnalyzeNode(assignExp->Left());
    }
    if (assignExp->Right() != nullptr) {
        AnalyzeNode(assignExp->Right());
    }
}

void AliveAnalyzer::AnalyzeClassProp(const ir::ClassProperty *prop)
{
    if (!prop->NeedInitInStaticBlock()) {
        if (prop->Value() != nullptr) {
            AnalyzeNode(prop->Value());
        }
    }
}

void AliveAnalyzer::AnalyzeDoLoop(const ir::DoWhileStatement *doWhile)
{
    SetOldPendingExits(PendingExits());
    AnalyzeStat(doWhile->Body());
    status_ = Or(status_, ResolveContinues(doWhile));
    AnalyzeNode(doWhile->Test());
    ES2PANDA_ASSERT(doWhile->Test()->TsType());
    auto const truth = TryResolveConditionalTestValue(checker_, doWhile->Test());
    status_ = And(status_, From(!truth.value_or(false)));
    status_ = Or(status_, ResolveBreaks(doWhile));
}

void AliveAnalyzer::AnalyzeWhileLoop(const ir::WhileStatement *whileStmt)
{
    SetOldPendingExits(PendingExits());
    AnalyzeNode(whileStmt->Test());
    ES2PANDA_ASSERT(whileStmt->Test()->TsType());
    auto const testCompletes = status_;
    auto const truth = TryResolveConditionalTestValue(checker_, whileStmt->Test());
    status_ = And(status_, From(truth.value_or(true)));
    AnalyzeStat(whileStmt->Body());
    status_ = Or(status_, ResolveContinues(whileStmt));
    status_ = Or(ResolveBreaks(whileStmt), And(testCompletes, From(!truth.value_or(false))));
}

void AliveAnalyzer::AnalyzeForLoop(const ir::ForUpdateStatement *forStmt)
{
    AnalyzeNode(forStmt->Init());
    SetOldPendingExits(PendingExits());
    auto normalExit = LivenessStatus::DEAD;

    if (forStmt->Test() != nullptr) {
        AnalyzeNode(forStmt->Test());
        ES2PANDA_ASSERT(forStmt->Test()->TsType());
        auto const truth = TryResolveConditionalTestValue(checker_, forStmt->Test());
        normalExit = And(status_, From(!truth.value_or(false)));
        status_ = And(status_, From(truth.value_or(true)));
    }

    AnalyzeStat(forStmt->Body());
    status_ = Or(status_, ResolveContinues(forStmt));
    AnalyzeNode(forStmt->Update());
    status_ = Or(ResolveBreaks(forStmt), normalExit);
}

void AliveAnalyzer::AnalyzeForOfLoop(const ir::ForOfStatement *forOfStmt)
{
    //  Note: iterator definition can be a reference to variable defined in outer scope!
    if (forOfStmt->Left()->IsVariableDeclaration()) {
        AnalyzeVarDef(forOfStmt->Left()->AsVariableDeclaration());
    } else {
        AnalyzeNode(forOfStmt->Left());
    }
    AnalyzeNode(forOfStmt->Right());
    SetOldPendingExits(PendingExits());

    AnalyzeStat(forOfStmt->Body());
    status_ = Or(status_, ResolveContinues(forOfStmt));
    ResolveBreaks(forOfStmt);
    status_ = LivenessStatus::ALIVE;
}

void AliveAnalyzer::AnalyzeIf(const ir::IfStatement *ifStmt)
{
    // LEGACY: liveness still reconstructs its own edges. Use the same known
    // condition proof as semantic checking until both consume one graph.
    AnalyzeNode(ifStmt->Test());
    auto const entry = status_;
    auto const truth = TryResolveConditionalTestValue(checker_, ifStmt->Test());
    auto visit = [&](ir::Statement const *arm, bool whenTrue) {
        bool const executable = entry == LivenessStatus::ALIVE && (!truth.has_value() || *truth == whenTrue);
        if (arm == nullptr) {
            return executable ? entry : LivenessStatus::DEAD;
        }
        if (executable) {
            status_ = entry;
            AnalyzeStat(arm);
            return status_;
        }
        // Preserve ordinary checks, including nested function result contracts,
        // without adding an optional always-unselected-arm warning or publishing
        // the arm's pending jumps as real predecessors.
        auto pending = std::move(PendingExits());
        auto oldPending = std::move(OldPendingExits());
        ClearPendingExits();
        status_ = LivenessStatus::ALIVE;
        AnalyzeStat(arm);
        PendingExits() = std::move(pending);
        OldPendingExits() = std::move(oldPending);
        return LivenessStatus::DEAD;
    };
    auto const consequent = visit(ifStmt->Consequent(), true);
    auto const alternate = visit(ifStmt->Alternate(), false);
    status_ = Or(consequent, alternate);
}

void AliveAnalyzer::AnalyzeLabelled(const ir::LabelledStatement *labelledStmt)
{
    SetOldPendingExits(PendingExits());
    AnalyzeStat(labelledStmt->Body());
    status_ = Or(status_, ResolveBreaks(labelledStmt));
}

void AliveAnalyzer::AnalyzeNewClass(const ir::NewClassInstanceExpression *newClass)
{
    for (const auto *it : newClass->GetArguments()) {
        AnalyzeNode(it);
    }
}

void AliveAnalyzer::AnalyzeCall(const ir::CallExpression *callExpr)
{
    AnalyzeNode(callExpr->Callee());
    for (const auto *it : callExpr->Arguments()) {
        AnalyzeNode(it);
    }
    // A bound/alias can prove an empty result without spelling Never directly.
    // This remains a legacy call walk, not a complete expression-effect engine.
    auto *result = callExpr->TsType();
    if (result != nullptr && checker_->Relation()->IsSubtypeOf(result, checker_->GlobalNeverType()) &&
        !ContainsTypeError(result)) {
        MarkDead();
    }
}

void AliveAnalyzer::AnalyzeThrow(const ir::ThrowStatement *throwStmt)
{
    AnalyzeNode(throwStmt->Argument());
    MarkDead();
}

void AliveAnalyzer::AnalyzeSwitch(const ir::SwitchStatement *switchStmt)
{
    SetOldPendingExits(PendingExits());
    AnalyzeNode(switchStmt->Discriminant());
    std::vector<LivenessStatus> matches(switchStmt->Cases().size(), LivenessStatus::DEAD);
    bool hasDefault = false;
    // Search precedes body execution. A nonreturning later test cannot kill
    // fallthrough from an earlier match, which skips that test entirely.
    for (size_t i = 0; i < switchStmt->Cases().size(); ++i) {
        auto *clause = switchStmt->Cases()[i];
        if (clause->Test() == nullptr) {
            hasDefault = true;
        } else {
            AnalyzeNode(clause->Test());
            matches[i] = status_;
        }
    }
    auto search = status_;
    auto fallthrough = LivenessStatus::DEAD;
    for (size_t i = 0; i < switchStmt->Cases().size(); ++i) {
        auto *clause = switchStmt->Cases()[i];
        status_ = Or(fallthrough, clause->Test() == nullptr ? search : matches[i]);
        AnalyzeStats(clause->Consequent());
        fallthrough = status_;
        if (status_ == LivenessStatus::ALIVE && !clause->Consequent().empty() && i + 1 < switchStmt->Cases().size()) {
            checker_->LogDiagnostic(diagnostic::MAYBE_FALLTHROUGH, clause->Start());
        }
    }
    status_ = Or(fallthrough, hasDefault ? LivenessStatus::DEAD : search);
    status_ = Or(status_, ResolveBreaks(switchStmt));
}

void AliveAnalyzer::AnalyzeBreak(const ir::BreakStatement *breakStmt)
{
    RecordExit(PendingExit(breakStmt));
}

void AliveAnalyzer::AnalyzeContinue(const ir::ContinueStatement *contStmt)
{
    RecordExit(PendingExit(contStmt));
}

void AliveAnalyzer::AnalyzeReturn(const ir::ReturnStatement *retStmt)
{
    AnalyzeNode(retStmt->Argument());
    RecordExit(PendingExit(retStmt));
}

void AliveAnalyzer::AnalyzeTry(const ir::TryStatement *tryStmt)
{
    status_ = LivenessStatus::ALIVE;
    bool isAlive = false;
    AnalyzeStats(tryStmt->Block()->Statements());

    if (status_ != LivenessStatus::DEAD) {
        isAlive = true;
    }

    for (const auto &it : tryStmt->CatchClauses()) {
        status_ = LivenessStatus::ALIVE;
        AnalyzeStats(it->Body()->Statements());
        if (status_ == LivenessStatus::ALIVE) {
            isAlive = true;
        }
    }

    if (tryStmt->FinallyBlock() != nullptr) {
        status_ = LivenessStatus::ALIVE;
        AnalyzeStats(tryStmt->FinallyBlock()->Statements());
        const_cast<ir::TryStatement *>(tryStmt)->SetFinallyCanCompleteNormally(status_ == LivenessStatus::ALIVE);
        if (status_ == LivenessStatus::DEAD) {
            isAlive = false;
            // LEGACY: pending exits are collected separately from normal status.
            // An abrupt finalizer replaces protected exits, but keeps unrelated
            // outer exits and the new jumps made by the finalizer itself.
            auto &pending = PendingExits();
            for (auto it = pending.begin(); it != pending.end();) {
                auto *child = it->Node();
                while (child != nullptr && child->Parent() != tryStmt) {
                    child = child->Parent();
                }
                if (child != nullptr && child != tryStmt->FinallyBlock()) {
                    it = pending.erase(it);
                } else {
                    ++it;
                }
            }
            // NOTE(user) Add lint categories and option to enable/disable compiler warnings
            checker_->LogDiagnostic(diagnostic::FINALLY_CANT_COMPLETE, tryStmt->FinallyBlock()->Start());
        }
    }

    status_ = isAlive ? LivenessStatus::ALIVE : LivenessStatus::DEAD;
}
}  // namespace ark::es2panda::checker
