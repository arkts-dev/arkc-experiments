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
#include "checker/typeResolver.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/signature.h"
#include "generated/signatures.h"
#include "ir/astNode.h"
#include "ir/base/classDefinition.h"
#include "ir/base/classProperty.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/scriptFunction.h"
#include "ir/ets/newClassInstanceExpression.h"
#include "ir/ets/typeReference.h"
#include "ir/ets/typeReferencePart.h"
#include "ir/expression.h"
#include "ir/expressions/arrayExpression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/literals/stringLiteral.h"
#include "ir/expressions/memberExpression.h"
#include "ir/statements/annotationDeclaration.h"
#include "ir/statements/annotationUsage.h"
#include "ir/statements/functionDeclaration.h"
#include "ir/statements/variableDeclaration.h"
#include "ir/statements/variableDeclarator.h"
#include "ir/ts/tsInterfaceDeclaration.h"
#include "parser/program/program.h"
#include "util/helpers.h"
#include "varbinder/binder.h"

namespace ark::es2panda::checker {
namespace {

constexpr std::string_view ACCESS_RESTRICTION_ANNOTATION = "arkruntime.annotation.AccessRestriction";
constexpr std::string_view ACCESS_RESTRICTION_MODULES = "modules";

struct RestrictionInfo final {
    std::string annotationName;
    std::vector<std::string> modules;
};

using RestrictionCache = std::unordered_map<ir::AnnotationDeclaration const *, std::optional<RestrictionInfo>>;

static bool NamespaceIsPrefixedWith(std::string_view internalName, std::string_view prefix)
{
    return internalName.rfind(prefix, 0) == 0 &&
           (internalName.length() == prefix.length() || internalName[prefix.length()] == '.');
}

static const ArenaVector<ir::AnnotationUsage *> *GetAnnotations(ir::AstNode const *declNode)
{
    if (declNode->IsClassDefinition()) {
        return &declNode->AsClassDefinition()->Annotations();
    }
    if (declNode->IsTSInterfaceDeclaration()) {
        return &declNode->AsTSInterfaceDeclaration()->Annotations();
    }
    if (declNode->IsAnnotationDeclaration()) {
        return &declNode->AsAnnotationDeclaration()->Annotations();
    }
    if (declNode->IsFunctionDeclaration()) {
        return &declNode->AsFunctionDeclaration()->Annotations();
    }
    if (declNode->IsVariableDeclaration()) {
        return &declNode->AsVariableDeclaration()->Annotations();
    }
    if (declNode->IsClassProperty()) {
        return &declNode->AsClassProperty()->Annotations();
    }
    if (declNode->IsScriptFunction()) {
        return &declNode->AsScriptFunction()->Annotations();
    }
    return nullptr;
}

static const ir::AnnotationDeclaration *ResolveAnnotationDeclaration(Checker *checker, ir::AnnotationUsage *annotation)
{
    auto *name = annotation->GetBaseName();
    // A dependency may have bound only the first component of a qualified
    // annotation name. Resolve it in the same way as other type references.
    if (name->Variable() == nullptr && annotation->Expr()->IsTypeReference()) {
        TypeResolver(checker).Resolve(annotation->Expr()->AsTypeReference());
    }
    auto *variable = name->Variable();
    if (variable == nullptr || variable->Declaration() == nullptr || !variable->Declaration()->IsAnnotationDecl()) {
        return nullptr;
    }
    return variable->Declaration()->Node()->AsAnnotationDeclaration();
}

static bool IsAccessRestrictionAnnotation(ir::AnnotationDeclaration const *annoDecl)
{
    return annoDecl != nullptr && annoDecl->InternalName().Is(ACCESS_RESTRICTION_ANNOTATION);
}

static void CollectModulesFromValue(ir::Expression const *value, std::vector<std::string> &modules)
{
    if (value == nullptr || !value->IsArrayExpression()) {
        return;
    }

    for (auto *element : value->AsArrayExpression()->Elements()) {
        if (element != nullptr && element->IsStringLiteral()) {
            modules.emplace_back(element->AsStringLiteral()->Str().Mutf8());
        }
    }
}

static std::optional<RestrictionInfo> ParseRestrictionInfo(Checker *checker, ir::AnnotationDeclaration const *declNode)
{
    auto const *annotations = GetAnnotations(declNode);
    if (annotations == nullptr) {
        return std::nullopt;
    }

    for (auto *anno : *annotations) {
        auto *restrictionDecl = ResolveAnnotationDeclaration(checker, anno);
        if (!IsAccessRestrictionAnnotation(restrictionDecl)) {
            continue;
        }

        RestrictionInfo info {declNode->GetBaseName()->Name().Mutf8(), {}};
        for (auto *propNode : anno->Properties()) {
            auto *prop = propNode->AsClassProperty();
            if (prop == nullptr || prop->Id() == nullptr) {
                continue;
            }

            auto const propName = prop->Id()->Name();
            if (!propName.Is(ACCESS_RESTRICTION_MODULES) && propName != compiler::Signatures::ANNOTATION_KEY_VALUE) {
                continue;
            }

            CollectModulesFromValue(prop->Value(), info.modules);
        }

        return info.modules.empty() ? std::nullopt : std::optional<RestrictionInfo> {std::move(info)};
    }

    return std::nullopt;
}

static bool IsAccessibleFromModule(RestrictionInfo const &info, std::string_view moduleName)
{
    return std::any_of(info.modules.begin(), info.modules.end(),
                       [moduleName](std::string const &prefix) { return NamespaceIsPrefixedWith(moduleName, prefix); });
}

static lexer::SourcePosition GetReportPosition(ir::AstNode const *useSite)
{
    if (useSite->IsCallExpression()) {
        useSite = useSite->AsCallExpression()->Callee();
    }
    if (useSite->IsMemberExpression()) {
        return useSite->AsMemberExpression()->Property()->Start();
    }
    if (useSite->IsNewClassInstanceExpression()) {
        auto *typeRef = useSite->AsNewClassInstanceExpression()->GetTypeRef();
        if (typeRef != nullptr) {
            return typeRef->Start();
        }
    }
    return useSite->Start();
}

static std::string GetRestrictedEntityName(ir::AstNode const *declNode)
{
    if (declNode->IsAnnotationDeclaration()) {
        return declNode->AsAnnotationDeclaration()->GetBaseName()->Name().Mutf8();
    }
    if (declNode->IsClassDefinition()) {
        return declNode->AsClassDefinition()->Ident()->Name().Mutf8();
    }
    if (declNode->IsTSInterfaceDeclaration()) {
        return declNode->AsTSInterfaceDeclaration()->Id()->Name().Mutf8();
    }
    if (declNode->IsClassProperty() && declNode->AsClassProperty()->Id() != nullptr) {
        return declNode->AsClassProperty()->Id()->Name().Mutf8();
    }
    if (declNode->IsVariableDeclaration()) {
        auto const &declarators = declNode->AsVariableDeclaration()->Declarators();
        if (!declarators.empty() && declarators[0]->Id() != nullptr && declarators[0]->Id()->IsIdentifier()) {
            return declarators[0]->Id()->AsIdentifier()->Name().Mutf8();
        }
    }
    if (declNode->IsScriptFunction()) {
        auto *scriptFunc = declNode->AsScriptFunction();
        if (scriptFunc->IsConstructor()) {
            return std::string {compiler::Signatures::CONSTRUCTOR_NAME};
        }
        if (scriptFunc->Id() != nullptr) {
            return scriptFunc->Id()->Name().Mutf8();
        }
        auto *method = scriptFunc->Parent() != nullptr && scriptFunc->Parent()->IsMethodDefinition()
                           ? scriptFunc->Parent()->AsMethodDefinition()
                           : nullptr;
        if (method != nullptr && method->Id() != nullptr && method->Id()->IsIdentifier()) {
            return method->Id()->AsIdentifier()->Name().Mutf8();
        }
    }
    return std::string {};
}

static bool IsDeclarationNameReference(ir::AstNode const *node)
{
    auto *parent = node->Parent();
    if (parent == nullptr) {
        return false;
    }

    if (parent->IsClassDefinition()) {
        return parent->AsClassDefinition()->Ident() == node;
    }
    if (parent->IsAnnotationDeclaration()) {
        return parent->AsAnnotationDeclaration()->GetBaseName() == node;
    }
    if (parent->IsFunctionDeclaration()) {
        return parent->AsFunctionDeclaration()->Function() != nullptr &&
               parent->AsFunctionDeclaration()->Function()->Id() == node;
    }
    if (parent->IsClassProperty()) {
        return parent->AsClassProperty()->Id() == node;
    }
    if (parent->IsVariableDeclarator()) {
        return parent->AsVariableDeclarator()->Id() == node;
    }
    if (parent->IsMethodDefinition()) {
        return parent->AsMethodDefinition()->Id() == node;
    }
    if (parent->IsTSInterfaceDeclaration()) {
        return parent->AsTSInterfaceDeclaration()->Id() == node;
    }
    if (parent->IsScriptFunction()) {
        return parent->AsScriptFunction()->Id() == node;
    }
    return false;
}

class AccessRestrictions final {
public:
    AccessRestrictions(Checker *checker, std::string_view module) : checker_(checker), module_(module) {}

    void Check(ir::AstNode *node)
    {
        if (node->IsIdentifier()) {
            auto *id = node->AsIdentifier();
            if (!IsDeclarationNameReference(id) && !id->IsAnnotationUsage() &&
                !(id->Parent()->IsMemberExpression() && id->Parent()->AsMemberExpression()->Property() == id)) {
                CheckVariable(id, id->Variable());
            }
        } else if (node->IsAnnotationUsage()) {
            auto *annotation = node->AsAnnotationUsage();
            CheckUse(annotation->GetBaseName(), ResolveAnnotationDeclaration(checker_, annotation));
        } else if (node->IsMemberExpression()) {
            CheckVariable(node, node->AsMemberExpression()->PropVar());
        } else if (node->IsCallExpression()) {
            CheckSignature(node, node->AsCallExpression()->Signature());
        } else if (node->IsNewClassInstanceExpression()) {
            CheckSignature(node, node->AsNewClassInstanceExpression()->Signature());
        } else if (node->IsScriptFunction() && node->AsScriptFunction()->IsConstructor()) {
            auto *function = node->AsScriptFunction();
            auto *signature = checker_->ImplicitSuperConstructor(function);
            if (signature != nullptr) {
                auto *use = function->IsSynthetic() ? util::Helpers::GetContainingTypeDeclaration(function) : node;
                CheckSignature(use, signature);
            }
        } else if (node->IsTypeReference()) {
            // A type alias can name a restricted class without referring to it directly.
            auto *reference = node->AsTypeReference();
            auto *type = reference->TsType();
            if (!reference->Parent()->IsAnnotationUsage() && type != nullptr && type->IsObjectType()) {
                auto *name = reference->Part()->GetIdent();
                auto *decl = type->AsObjectType()->GetDeclNode();
                auto *binding = name->Variable();
                if (binding == nullptr || binding->Declaration()->Node() != decl) {
                    CheckUse(name, decl);
                }
            }
        }
    }

private:
    void CheckVariable(ir::AstNode const *use, varbinder::Variable const *variable)
    {
        if (variable != nullptr && variable->Declaration() != nullptr) {
            CheckUse(use, variable->Declaration()->Node());
        }
    }

    void CheckSignature(ir::AstNode const *use, Signature const *signature)
    {
        if (signature != nullptr && signature->HasFunction()) {
            CheckUse(use, signature->Function());
        }
    }

    void CheckUse(ir::AstNode const *use, ir::AstNode const *declaration)
    {
        if (declaration == nullptr || use == nullptr) {
            return;
        }
        auto *annotations = GetAnnotations(declaration);
        if (annotations == nullptr || annotations->empty()) {
            return;
        }
        const auto *owner = declaration->Program();
        const auto *caller = use->Program();
        if (owner == caller || (owner != nullptr && caller != nullptr && owner->ModuleRoot() == caller->ModuleRoot())) {
            return;
        }
        for (auto *annotation : *annotations) {
            auto *definition = ResolveAnnotationDeclaration(checker_, annotation);
            if (definition == nullptr) {
                continue;
            }
            auto [entry, added] = restrictions_.try_emplace(definition);
            if (added) {
                entry->second = ParseRestrictionInfo(checker_, definition);
            }
            auto const &restriction = entry->second;
            if (restriction && !IsAccessibleFromModule(*restriction, module_)) {
                checker_->LogError(diagnostic::RESTRICTED_RUNTIME_API,
                                   {GetRestrictedEntityName(declaration), restriction->annotationName},
                                   GetReportPosition(use));
                return;
            }
        }
    }

    Checker *checker_;
    std::string_view module_;
    RestrictionCache restrictions_;
};

}  // namespace

void Checker::CheckAccessRestrictions(parser::Program *program)
{
    auto module = std::string {program->ModuleName()};
    if (module.empty()) {
        module = program->RelativeFilePath(Binder()->GetContext());
    }

    AccessRestrictions restrictions(this, module);
    program->Ast()->IterateRecursively([&restrictions](ir::AstNode *node) { restrictions.Check(node); });
}

}  // namespace ark::es2panda::checker
