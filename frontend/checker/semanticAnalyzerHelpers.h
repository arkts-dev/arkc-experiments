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

#ifndef ES2PANDA_CHECKER_SEMANTIC_ANALYZER_HELPERS_H
#define ES2PANDA_CHECKER_SEMANTIC_ANALYZER_HELPERS_H

#include "checker/checker.h"
#include "checker/ets/typeRelationContext.h"
#include "checker/types/type.h"
#include "util/helpers.h"
#include "varbinder/binder.h"

#include <array>
#include <memory>
#include <optional>
#include <utility>

namespace ark::es2panda::checker {
struct FunctionExits;
bool MayLosePrecision(const Type *source, const Type *target);
Type *PrimitiveComparisonType(const Checker *checker, const Type *left, const Type *right);
std::optional<lexer::Number> ConvertNumber(const Checker *checker, const lexer::Number &value, const Type *target);
Type *PreferredNumberType(Checker *checker, const lexer::Number &number, Type *expected, lexer::SourcePosition pos);
varbinder::Variable *FindLexicalBinding(const ir::Identifier *use);
Type *NumberLiteralType(Checker *checker, ir::NumberLiteral const *literal, Type *expected);
Signature const *BindMethodResult(Signature const *signature, Type *receiver);
Type *CheckObjectExpression(Checker *checker, ir::ObjectExpression *expr);
bool CanImplementWithFields(Checker *checker, ObjectType *type);
Type *CheckConstructorInvocation(Checker *checker, ir::NewClassInstanceExpression *expr, ObjectType *calleeObj);
bool CheckRestArrayClass(Checker *checker, Signature const *signature, ir::Expression const *expr);
PropertySearchFlags GetInitialSearchFlags(const ir::Expression *expr);
ir::ScriptFunction const *FindExtensionReceiverFunction(ir::AstNode const *use);
bool IsInstanceThis(ir::AstNode const *use);
varbinder::Variable const *ReadBinding(ir::AstNode const *use);
void CheckExtensionMethod(checker::Checker *checker, ir::ScriptFunction *extensionFunc, ir::AstNode *node);
Type *GetReturnOperandType(Checker *checker, ir::ScriptFunction const *function, Type *returnType);
void ApplyReturnType(Checker *checker, ir::ReturnStatement *statement, Type *type);
void DiscardExpressionTrial(Checker *checker, ir::Expression *expression);
void DiscardIncompleteTypes(Checker *checker, ir::AstNode *node);

Type *InferReturnTypeFromBody(Checker *checker, ir::ScriptFunction *function, FunctionExits const &exits);
void DoBodyTypeChecking(Checker *checker, ir::MethodDefinition *node, ir::ScriptFunction *scriptFunc);
void CheckPredefinedMethodReturnType(Checker *checker, ir::ScriptFunction *scriptFunc);
Signature const *CheckUnionArguments(Checker *checker, ir::MemberExpression *member, ir::Expression *source,
                                     ArenaVector<ir::Expression *> const &operands,
                                     Span<std::pair<Type *, MethodType *> const> methods);
std::optional<SignatureMatch> ResolveCallExtensionFunction(checker::MethodType *functionType, checker::Checker *checker,
                                                           ir::CallExpression *expr);
std::optional<SignatureMatch> ResolveCallForExtensionFuncHelperType(checker::ExtensionFuncHelperType *type,
                                                                    checker::Checker *checker,
                                                                    ir::CallExpression *expr);
void SetTsTypeForUnaryExpression(Checker *checker, ir::UnaryExpression *expr, checker::Type *operandType);
checker::Type *GetIteratorType(Checker *checker, checker::Type *elemType, ir::AstNode *left);
// Shared by ordinary for-of checking and its generated iterator protocol.
void CheckMainFunctionReturnType(Type *type, Checker *checker, ir::ScriptFunction *function,
                                 lexer::SourcePosition const &position);
bool CheckReturnType(Checker *checker, checker::Type *funcReturnType, checker::Type *argumentType,
                     ir::Expression *stArgument, ir::ScriptFunction *containingFunc);
bool IsArrayExpressionValidInitializerForType(Checker *checker, const Type *arrayExprPreferredType);
bool CheckReturnTypeNecessity(ir::MethodDefinition *node);

std::optional<bool> TryResolveConditionalTestValue(Checker *checker, const ir::Expression *test);
// The legacy known-condition computer selects the same value arms as ordinary
// checking. A null entry supplies no value; it does not stand for an AST type.
std::array<ir::Expression *, 2> GetConditionalValueOperands(Checker *checker, ir::ConditionalExpression *expression);
}  // namespace ark::es2panda::checker

#endif  // ES2PANDA_CHECKER_SEMANTIC_ANALYZER_HELPERS_H
