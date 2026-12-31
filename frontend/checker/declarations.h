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

#include "checker/types/type.h"
#include "ir/astNodeFlags.h"
#include "ir/astNodeForwards.h"
#include "lexer/token/sourceLocation.h"
#include "libarkbase/utils/span.h"
#include "public/include/arkts/callable.h"
#include "util/eheap.h"

#include <optional>
#include <vector>

namespace ark::es2panda::varbinder {
class LocalVariable;
class Variable;
}

namespace ark::es2panda::checker {
class Checker;
class Type;
class ObjectType;
class MethodType;
class Signature;
class SignatureInfo;

// An active body cannot supply its own inferred result to a recursive use.
class FunctionBodyCheck final {
public:
    FunctionBodyCheck(Checker *checker, ir::ScriptFunction *function);
    ~FunctionBodyCheck();
    NO_COPY_SEMANTIC(FunctionBodyCheck);
    NO_MOVE_SEMANTIC(FunctionBodyCheck);

    bool HasTypeError() const noexcept
    {
        return !entered_;
    }
private:
    Checker *const checker_;
    ir::ScriptFunction *const function_;
    FunctionBodyCheck *const previous_;
    bool entered_ {false};
};

// Declaration interpretation borrows the current environment. Signature construction
// preserves the existing inference schedule and does not complete function bodies.
// Checker still supplies inference, diagnostics and storage; those lifetimes are
// not owned by this module.
Signature const *ComposeSignature(Checker *checker, ir::ScriptFunction *func, SignatureInfo *signatureInfo, Type *returnType,
                                  varbinder::Variable *nameVar, bool implicitReceiver = false);
Type *ComposeReturnType(Checker *checker, ir::TypeNode *typeAnnotation, bool isAsync);
const ir::AnnotationDeclaration *ResolveAnnotationDeclaration(Checker *checker, ir::AnnotationUsage *annotation);
bool MatchesAnnotation(ArenaVector<ir::AnnotationUsage *> const &annotations, plugin::AnnotationMatch match);
plugin::CallableKind const *DeclaredCallableKind(Checker *checker, ir::AstNode const *node);
SignatureInfo *ComposeSignatureInfo(Checker *checker, ir::AstNode const *node,
                                    ir::TSTypeParameterDeclaration *typeParams,
                                    ArenaVector<ir::Expression *> const &params);
std::vector<varbinder::LocalVariable *> LiteralParameters(Checker *checker, ObjectType *owner);
void BuildFunctionSignature(Checker *checker, ir::ScriptFunction *func,
                            Signature const *lambdaContext = nullptr);
MethodType *BuildMethodType(Checker *checker, ir::ScriptFunction *func);
Type *BuildMethodSignature(Checker *checker, ir::MethodDefinition *method);
[[nodiscard]] Signature const *ResolveInferredReturnType(Checker *checker, Signature const *signature);
void PublishDeclarationSignature(ir::ScriptFunction *function, Signature const *header);

// Derive an applied declaration mapping from its immutable base and arguments.
// Utility projections retain the carrier argument domain and require no remapping.
Substitution BuildApplicationSubstitution(ObjectType const *object);
void ConstructObjectHeader(Checker *checker, ObjectType *source, ObjectType *result, Substitution const &substitution);
void CompleteObjectHeaderApplications(Checker *checker, ObjectType *source);
void ResolveApplicationHeader(Checker *checker, ObjectType const *application);

// Compare method binders after renaming them into one scope.
bool SameTypeParameterBounds(Checker *checker, Signature const *first, Signature const *second);
bool MethodCanOverride(Checker *checker, Signature const *base, Signature const *derived);

struct MethodDeclaration final {
    ObjectType const *owner;
    Signature const *signature;
};

struct SignatureMatch;

std::optional<SignatureMatch> ProjectSelectedMethod(Checker *checker, ObjectType const *owner,
                                                    SignatureMatch const &match);
MethodDeclaration FindSelectedMethod(Checker *checker, ObjectType const *receiver, SignatureMatch const &match);

bool IsInterfaceDefaultMethod(Signature const *signature);

// Resolve interface declarations in the source hierarchy before erasure.
// Abstract declarations participate: a redeclaration can cancel an older default.
std::vector<MethodDeclaration> MostSpecificInterfaceMethods(Checker *checker, Span<ObjectType const *const> interfaces,
                                                            ObjectType const *declaringInterface,
                                                            Signature const *required);

// Traverse actual applied edges; do not snapshot an ancestor's unfinished graph.
std::vector<ObjectType const *> CollectSupertypes(ObjectType const *type);
bool IsDerivedFromDeclaration(ObjectType const *type, ir::AstNode const *declaration);

Type *InstantiateType(Checker *checker, ObjectType *type, ir::TSTypeParameterInstantiation *typeArgs,
                      const lexer::SourcePosition &pos);
Type *InstantiateType(Checker *checker, ObjectType *type, ArenaVector<Type *> &&typeArgs,
                      const lexer::SourcePosition &pos);
}  // namespace ark::es2panda::checker

#endif
