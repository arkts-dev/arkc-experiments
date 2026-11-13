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

#include "checker/types/type.h"
#include "varbinder/binder.h"
#include "checker/checker.h"
#include "checker/ets/castingContext.h"
#include "checker/ets/typeRelationContext.h"
#include "util/helpers.h"

#include <memory>
#include <optional>

namespace ark::es2panda::checker {
Type *CheckObjectExpression(Checker *checker, ir::ObjectExpression *expr);
PropertySearchFlags GetInitialSearchFlags(const ir::Expression *expr);
checker::Type *GetSetterType(varbinder::Variable *var, Checker *checker);
[[nodiscard]] checker::Type *ReturnTypeForStatement(const ir::Statement *st);
void CheckExtensionIsShadowedInCurrentClassOrInterface(checker::Checker *checker, checker::ObjectType *objType,
                                                       ir::ScriptFunction *extensionFunc,
                                                       checker::Signature *signature);
void CheckExtensionIsShadowedByMethod(checker::Checker *checker, checker::ObjectType *objType,
                                      ir::ScriptFunction *extensionFunc, checker::Signature *signature);
void CheckExtensionMethod(checker::Checker *checker, ir::ScriptFunction *extensionFunc, ir::AstNode *node);
void ApplyReturnType(Checker *checker, ir::ReturnStatement *statement, Type *type);
void DoBodyTypeChecking(Checker *checker, ir::MethodDefinition *node, ir::ScriptFunction *scriptFunc);
void CheckPredefinedMethodReturnType(Checker *checker, ir::ScriptFunction *scriptFunc);
void CheckIteratorMethodReturnType(Checker *checker, ir::ScriptFunction *scriptFunc,
                                   const lexer::SourcePosition &position, const std::string &methodName);
checker::Signature *ResolveCallExtensionFunction(checker::Type *functionType, checker::Checker *checker,
                                                 ir::CallExpression *expr,
                                                 TypeRelationFlag reportFlag = TypeRelationFlag::NONE);
checker::Signature *ResolveCallForClassMethod(checker::FunctionType *functionType, checker::Checker *checker,
                                              ir::CallExpression *expr,
                                              TypeRelationFlag reportFlag = TypeRelationFlag::NONE);
checker::Signature *GetMostSpecificSigFromExtensionFuncAndClassMethod(checker::ExtensionFuncHelperType *type,
                                                                      checker::Checker *checker,
                                                                      ir::CallExpression *expr);
checker::Signature *ResolveCallForExtensionFuncHelperType(checker::ExtensionFuncHelperType *type,
                                                          checker::Checker *checker, ir::CallExpression *expr);
ArenaVector<checker::Signature *> GetUnionTypeSignatures(Checker *checker, checker::UnionType *etsUnionType);
void ProcessExclamationMark(Checker *checker, ir::UnaryExpression *expr, checker::Type *operandType);
void SetTsTypeForUnaryExpression(Checker *checker, ir::UnaryExpression *expr, checker::Type *operandType);
checker::Type *GetIteratorType(Checker *checker, checker::Type *elemType, ir::AstNode *left);
void CheckMainFunctionReturnType(checker::Type *funcReturnType, Checker *checker, ir::ScriptFunction *containingFunc,
                                 ir::ReturnStatement *st);
bool CheckReturnType(Checker *checker, checker::Type *funcReturnType, checker::Type *argumentType,
                     ir::Expression *stArgument, ir::ScriptFunction *containingFunc);
bool HasSingleReturnStatement(const ir::AstNode *node);
checker::Type *InferReturnType(Checker *checker, ir::ScriptFunction *containingFunc, ir::Expression *stArgument);
bool IsArrayExpressionValidInitializerForType(Checker *checker, const Type *arrayExprPreferredType);
checker::Type *ProcessReturnStatements(Checker *checker, ir::ScriptFunction *containingFunc, ir::ReturnStatement *st,
                                       ir::Expression *stArgument);
bool CheckReturnTypeNecessity(ir::MethodDefinition *node);

void CheckAllConstPropertyInitialized(checker::Checker *checker, ir::Module *pkg);
bool IsBigIntZeroLiteral(const ir::Expression *expr);
std::tuple<bool, bool> IsConstantTestValue(ir::Expression const *expr);
std::optional<bool> TryResolveConditionalTestValue(const ir::Expression *test);
void UpdateDeclarationFromSignature(Checker *checker, ir::CallExpression *expr, checker::Signature *signature);
}  // namespace ark::es2panda::checker

#endif  // ES2PANDA_CHECKER_SEMANTIC_ANALYZER_HELPERS_H
