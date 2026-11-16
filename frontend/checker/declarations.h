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

#ifndef ES2PANDA_CHECKER_DECLARATIONS_H
#define ES2PANDA_CHECKER_DECLARATIONS_H

#include "ir/astNodeForwards.h"
#include "ir/astNodeFlags.h"
#include "util/eheap.h"
#include "lexer/token/sourceLocation.h"

namespace ark::es2panda::varbinder {
class Variable;
}

namespace ark::es2panda::checker {
class Checker;
class Type;
class ObjectType;
class FunctionType;
class Signature;
class SignatureInfo;

// Declaration interpretation borrows the current environment. Signature construction
// preserves the existing inference schedule and does not complete function bodies.
// Checker still supplies inference, diagnostics and storage; those lifetimes are
// not owned by this module.
Signature *ComposeSignature(Checker *checker, ir::ScriptFunction *func, SignatureInfo *signatureInfo, Type *returnType,
                            varbinder::Variable *nameVar);
Type *ComposeReturnType(Checker *checker, ir::TypeNode *typeAnnotation, bool isAsync);
SignatureInfo *ComposeSignatureInfo(Checker *checker, ir::TSTypeParameterDeclaration *typeParams,
                                    ArenaVector<ir::Expression *> const &params);
void BuildFunctionSignature(Checker *checker, ir::ScriptFunction *func, bool isConstructSig = false);
FunctionType *BuildMethodType(Checker *checker, ir::ScriptFunction *func);
Type *BuildMethodSignature(Checker *checker, ir::MethodDefinition *method);
void ResolveInferredReturnType(Checker *checker, Signature *signature);
void ResolveDeclaredMembers(Checker *checker, const Type *type);
void CheckAmbientInitializer(Checker *checker, ir::Identifier *ident, ir::Expression *init, ir::ModifierFlags flags);

void ResolveMembers(Checker *checker, ObjectType const *object);

Type *InstantiateType(Checker *checker, ObjectType *type, ir::TSTypeParameterInstantiation *typeArgs,
                      const lexer::SourcePosition &pos);
Type *InstantiateType(Checker *checker, ObjectType *type, ArenaVector<Type *> &&typeArgs,
                      const lexer::SourcePosition &pos);
}  // namespace ark::es2panda::checker

#endif
