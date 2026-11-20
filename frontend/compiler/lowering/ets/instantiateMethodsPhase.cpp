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

/*
  Before UnboxLowering modifies method signatures, we need to ensure that
  all classes have their methods instantiated; otherwise overriding checks
  may fail when comparing methods with modified signatures to original ones.
 */

#include "checker/typeResolver.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/type.h"
#include "compiler/lowering/ets/instantiateMethodsPhase.h"
#include "ir/astNode.h"
#include "ir/typeNode.h"

namespace ark::es2panda::compiler {

static void InstantiateTypeHierarchyMembers(checker::Checker *checker, std::unordered_set<const checker::ObjectType *> *alreadySeen, checker::ObjectType const *objTp)
{
    // Avoid cycles: if we've already normalized this type's hierarchy, skip it
    if (!alreadySeen->insert(objTp).second) {
        return;
    }

    // First, recursively instantiate superclass members
    if (auto const *superType = objTp->SuperType(); superType != nullptr) {
        InstantiateTypeHierarchyMembers(checker, alreadySeen, superType);
    }

    // Then instantiate interface members
    for (auto const *interface : objTp->Interfaces()) {
        InstantiateTypeHierarchyMembers(checker, alreadySeen, interface);
    }

    // This ensures that CheckAndInstantiateProperties is called
    (void)objTp->InstanceMethods(checker);
}

static void InstantiatePropertiesReferredFromChild(checker::Checker *checker, std::unordered_set<const checker::ObjectType *> *alreadySeen,
                                            ir::AstNode *child)
{
    if (child->IsExpression() && child->AsExpression()->IsTypeNode()) {
        // Avoid dealing with annotation usages.
        // TypeReferenceParts only appear within TypeReference, the only way to get one is
        // again through AnnotationUsage (since it wasn't replaced by OpaqueTypeNode).
        if (child->Parent()->IsAnnotationUsage() || child->IsTypeReferencePart()) {
            return;
        }

        auto typeNodeType = checker::TypeResolver(checker).Resolve(child->AsExpression()->AsTypeNode());
        ES2PANDA_ASSERT(typeNodeType != nullptr);
        if (typeNodeType == nullptr) {
            return;
        }

        typeNodeType->IterateRecursively([checker, alreadySeen](checker::Type const *tp) {
            if (tp->IsObjectType()) {
                InstantiateTypeHierarchyMembers(checker, alreadySeen, tp->AsObjectType());
            }
        });
    } else if (child->IsTyped()) {
        auto const *type = child->AsTyped()->TsType();
        if (type == nullptr) {
            return;
        }
        type->IterateRecursively([checker, alreadySeen](checker::Type const *tp) {
            if (tp->IsObjectType()) {
                InstantiateTypeHierarchyMembers(checker, alreadySeen, tp->AsObjectType());
            }
        });
    }
}

// Make sure that all properties of all mentioned types are instantiated, across the whole type hierarchy.
// This ensures that we don't run afoul of the overriding checks.
static void InstantiateAllProperties(checker::Checker *checker, ir::AstNode *ast)
{
    std::unordered_set<const checker::ObjectType *> alreadySeen;
    ast->IterateRecursively([checker, &alreadySeen](ir::AstNode *child) {
        InstantiatePropertiesReferredFromChild(checker, &alreadySeen, child);
    });
}

bool InstantiateMethodsPhase::PerformForProgram(parser::Program *program)
{
    InstantiateAllProperties(Context()->GetChecker(), program->Ast());
    return true;
}

}  // namespace ark::es2panda::compiler
