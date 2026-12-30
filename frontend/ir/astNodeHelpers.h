/**
 * Copyright (c) 2026 Huawei Device Co., Ltd.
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

#ifndef ES2PANDA_IR_AST_NODE_HELPERS_H
#define ES2PANDA_IR_AST_NODE_HELPERS_H

#include "ir/astNode.h"

namespace ark::es2panda::checker {
class ObjectType;
}

namespace ark::es2panda::ir {

class ClassElement;

inline bool IsInSubtree(AstNode const *node, AstNode const *root) noexcept
{
    for (; node != nullptr; node = node->Parent()) {
        if (node == root) {
            return true;
        }
    }
    return false;
}

// Returns the operation that writes this binding. Member receivers, computed
// keys and default initializers are reads.
AstNode const *BindingWrite(Identifier const *identifier) noexcept;

// A lowered default retains the parameter's scope and its single written type.
ParameterExpression *ParameterForDefaultInitializer(AstNode const *statement) noexcept;
varbinder::Scope *DefaultParameterScope(AstNode const *statement) noexcept;

Expression *GetExtensionReceiver(CallExpression *call);
Expression const *GetExtensionReceiver(CallExpression const *call);

inline const AstNode *ExportOwner(const AstNode *node) noexcept
{
    return node->IsClassDefinition() ? node->Parent() : node;
}

inline bool IsExported(const AstNode *node) noexcept
{
    return ExportOwner(node)->HasAnyModifier(ModifierFlags::EXPORT);
}

inline bool IsDefaultExported(const AstNode *node) noexcept
{
    return ExportOwner(node)->HasAnyModifier(ModifierFlags::DEFAULT_EXPORT);
}

inline bool HasExportAlias(const AstNode *node) noexcept
{
    return ExportOwner(node)->HasAnyModifier(ModifierFlags::EXPORT_WITH_ALIAS);
}

inline ClassElement *AsClassElement(AstNode *node)
{
    ES2PANDA_ASSERT(node->IsMethodDefinition() || node->IsClassProperty() || node->IsClassStaticBlock());
    return reinterpret_cast<ClassElement *>(node);
}

inline const ClassElement *AsClassElement(const AstNode *node)
{
    ES2PANDA_ASSERT(node->IsMethodDefinition() || node->IsClassProperty() || node->IsClassStaticBlock());
    return reinterpret_cast<const ClassElement *>(node);
}

template <typename T>
inline auto *TopStatement(T *node)
{
    using Node = std::conditional_t<std::is_const_v<T>, const AstNode, AstNode>;
    Node *current = node;
    while (current->Parent() != nullptr) {
        current = current->Parent();
    }
    return reinterpret_cast<std::conditional_t<std::is_const_v<T>, const BlockStatement *, BlockStatement *>>(current);
}

inline bool IsInAnnotation(const AstNode *node)
{
    while (node != nullptr && !node->IsClassDefinition() && !node->IsScriptFunction()) {
        if (node->IsAnnotationDeclaration() || node->IsAnnotationUsage()) {
            return true;
        }
        node = node->Parent();
    }
    return false;
}

inline varbinder::Scope *EnclosingScope(const AstNode *node) noexcept
{
    while (node != nullptr && !node->IsScopeBearer()) {
        if (node->IsVariableDeclaration() && node->OriginalNode() != nullptr) {
            if (auto *parameters = DefaultParameterScope(node)) {
                return parameters;
            }
        }
        node = node->Parent();
    }
    return node != nullptr ? node->Scope() : nullptr;
}

}  // namespace ark::es2panda::ir

#endif  // ES2PANDA_IR_AST_NODE_HELPERS_H
