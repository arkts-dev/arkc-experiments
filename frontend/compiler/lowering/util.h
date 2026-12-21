/**
 * Copyright (c) 2023-2026 Huawei Device Co., Ltd.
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

#ifndef ES2PANDA_COMPILER_LOWERING_UTIL_H
#define ES2PANDA_COMPILER_LOWERING_UTIL_H

#include "libarkbase/utils/span.h"
#include "varbinder/binder.h"

#include <string_view>

namespace ark::es2panda::ir {
class AnnotationUsage;
}  // namespace ark::es2panda::ir

namespace ark::es2panda::compiler {

class PhaseManager;

util::StringView ArkruntimeImportName(util::StringView name, ArenaAllocator *allocator);
ir::AnnotationUsage *CreateArkruntimeAnnotation(public_lib::Context *ctx, std::string_view name);

inline constexpr std::string_view const GENSYM_CORE = "gensym%%_";
inline constexpr std::string_view const DUMMY_ID = "_";
ir::AstNode *RefineSourceRanges(ir::AstNode *node);
bool HasGlobalClassParent(const ir::AstNode *node);
varbinder::Scope *NearestScope(const ir::AstNode *ast);
std::vector<varbinder::ClassScope *> DiffClassScopes(varbinder::Scope *base, varbinder::Scope *findFrom);
checker::ObjectType const *ContainingClass(const ir::AstNode *ast);
ir::Identifier *Gensym(public_lib::Context *context);
util::UString GenName(public_lib::Context *context);
[[nodiscard]] std::string GenNameString(public_lib::Context *context);
void ClearTypesVariablesAndScopes(ir::AstNode *node) noexcept;
void SetSourceRangesRecursively(ir::AstNode *node, const lexer::SourceRange &range);
[[nodiscard]] bool IsSyntheticIdentifier(const ir::AstNode *node) noexcept;

// Rerun varbinder and checker on the node; false means processing stopped before completion.
bool Recheck(PhaseManager *phaseManager, varbinder::Binder *varBinder, checker::Checker *checker,
             ir::AstNode *node);

// NOTE: used to get the declaration from identifier in Plugin API
ir::AstNode *DeclarationFromIdentifier(const ir::Identifier *node);
// NOTE: used to get the declaration name in Plugin API
// NOTE: used to get the license string from the input root node.

// Checked initializers are attached only after binding the generated declarations.
using CheckedInitializers = std::vector<std::pair<ir::VariableDeclarator *, ir::Expression *>>;

enum class MethodInvocation { DIRECT, VIRTUAL };

ir::Expression *CreateMethodReference(public_lib::Context *ctx, MethodInvocation invocation,
                                      checker::ObjectType const *owner, checker::Signature const *method,
                                      ir::Expression *receiver);

ir::CallExpression *CreateCallExpression(public_lib::Context *ctx, ir::Expression *callee,
                                         ArenaVector<ir::Expression *> arguments,
                                         Span<checker::Type *const> typeArguments);

// Build a replacement for a uniquely bound instance method. The provided
// receiver view can differ from the source expression's checked type.
ir::CallExpression *CreateBoundInstanceCall(public_lib::Context *ctx, ir::AstNode *source, ir::Expression *receiver,
                                            varbinder::LocalVariable *method, ArenaVector<ir::Expression *> arguments);

ir::Identifier *CaptureLoweredInput(public_lib::Context *ctx, ir::Expression *input,
                                     ArenaVector<ir::Statement *> &statements, CheckedInitializers &initializers);

// Note: run varbinder on the new node generated in lowering phases
void BindLoweredNode(varbinder::Binder *varBinder, ir::AstNode *node,
                     const CheckedInitializers &initializers = {});

// Note: run varbinder and checker on the new node generated in lowering phases
void CheckLoweredNode(varbinder::Binder *varBinder, checker::Checker *checker, ir::AstNode *node,
                      const CheckedInitializers &initializers = {});

ir::Expression *CreateUninitializedFixedArray(public_lib::Context *ctx, ir::Expression *arraySize,
                                              checker::Type *arrayType);

ir::Expression *CreateUninitializedResizableArray(public_lib::Context *ctx, ir::Expression *arraySize,
                                                  checker::Type *arrayType);
}  // namespace ark::es2panda::compiler

#endif  // ES2PANDA_COMPILER_LOWERING_UTIL_H
