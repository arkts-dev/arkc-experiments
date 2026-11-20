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

#include "checker/checker.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/type.h"
#include "compiler/lowering/ets/partialTypeConstruction.h"
#include "compiler/lowering/scopesInit/scopesInitPhase.h"
#include "compiler/lowering/util.h"
#include "interfacePropertyDeclarations.h"
#include "ir/astNode.h"
#include "ir/astNodeFlags.h"
#include "ir/base/classDefinition.h"
#include "ir/base/classProperty.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/scriptFunction.h"
#include "ir/base/scriptFunctionSignature.h"
#include "ir/ets/nullishTypes.h"
#include "ir/ets/parameterExpression.h"
#include "ir/ets/typeReference.h"
#include "ir/ets/typeReferencePart.h"
#include "ir/ets/unionType.h"
#include "ir/expression.h"
#include "ir/expressions/functionExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/statements/annotationUsage.h"
#include "ir/statements/blockStatement.h"
#include "ir/ts/tsClassImplements.h"
#include "ir/ts/tsInterfaceBody.h"
#include "ir/ts/tsInterfaceDeclaration.h"
#include "ir/ts/tsInterfaceHeritage.h"
#include "ir/typeNode.h"

namespace ark::es2panda::compiler {

void InterfacePropertyDeclarationsPhase::TransformOptionalFieldTypeAnnotation(ir::ClassProperty *const field,
                                                                              bool isInterface)
{
    if (!field->HasAnyModifier(ir::ModifierFlags::OPTIONAL)) {
        return;
    }

    if (field->IsUnionType()) {
        bool alreadyHasUndefined = false;
        auto unionTypes = field->AsUnionType()->Types();
        for (const auto &type : unionTypes) {
            if (type->IsUndefinedType()) {
                alreadyHasUndefined = true;
                break;
            }
        }
        if (!alreadyHasUndefined) {
            ArenaVector<ir::TypeNode *> types(field->AsUnionType()->Types(), Context()->Allocator()->Adapter());
            types.push_back(Context()->AllocNode<ir::UndefinedType>(Context()->Allocator()));
            auto *const unionType = Context()->AllocNode<ir::UnionType>(std::move(types), Context()->Allocator());
            field->SetTypeAnnotation(unionType);
        }
    } else {
        ArenaVector<ir::TypeNode *> types(Context()->Allocator()->Adapter());
        types.push_back(field->TypeAnnotation());
        types.push_back(Context()->AllocNode<ir::UndefinedType>(Context()->Allocator()));
        auto *const unionType = Context()->AllocNode<ir::UnionType>(std::move(types), Context()->Allocator());
        field->SetTypeAnnotation(unionType);
        unionType->SetParent(field);
    }
    field->ClearModifiers(ir::ModifierFlags::OPTIONAL);

    if (isInterface) {
        GetPropCollector().InsertInterfaceProperty(field->Key()->ToString());
    }
}

static ir::ModifierFlags GetFlags(bool isOptional, bool isDeclare)
{
    auto flags = ir::ModifierFlags::PUBLIC;

    if (!isOptional || isDeclare) {
        flags |= ir::ModifierFlags::ABSTRACT;
    }
    if (isOptional) {
        flags |= ir::ModifierFlags::OPTIONAL;
    }
    if (isDeclare && isOptional) {
        flags |= ir::ModifierFlags::DEFAULT;
    }
    return flags;
}

ir::MethodDefinition *InterfacePropertyDeclarationsPhase::GenerateGetterOrSetter(ir::ClassProperty *field,
                                                                                 bool isSetter, bool isOptional,
                                                                                 bool isDeclare)
{
    auto *allocator = Context()->Allocator();
    auto flags = GetFlags(isOptional, isDeclare);
    auto functionFlags = ir::ScriptFunctionFlags::INTERFACE_PROPERTY | ir::ScriptFunctionFlags::METHOD |
                         (isSetter ? ir::ScriptFunctionFlags::SETTER : ir::ScriptFunctionFlags::GETTER);
    ArenaVector<ir::Expression *> parameters(allocator->Adapter());
    auto *annotation = field->TypeAnnotation()->Clone(allocator, nullptr);
    ClearTypesVariablesAndScopes(annotation);
    ir::TypeNode *resultType = annotation;
    if (isSetter) {
        auto *identifier = Context()->AllocNode<ir::Identifier>(field->Id()->Name(), allocator);
        identifier->SetTypeAnnotation(annotation);
        parameters.push_back(Context()->AllocNode<ir::ParameterExpression>(identifier, false, allocator));
        resultType = nullptr;
    }
    auto *function = Context()->AllocNode<ir::ScriptFunction>(
        allocator, ir::ScriptFunction::ScriptFunctionData {
                       CreateInterfacePropertyBody(Context()->GetChecker(), isSetter, isOptional && !isDeclare),
                       ir::FunctionSignature(nullptr, std::move(parameters), resultType), functionFlags, flags});
    auto *method = Context()->AllocNode<ir::MethodDefinition>(
        isSetter ? ir::MethodDefinitionKind::SET : ir::MethodDefinitionKind::GET,
        Context()->AllocNode<ir::Identifier>(field->Id()->Name(), allocator),
        Context()->AllocNode<ir::FunctionExpression>(function), flags, allocator, false);
    method->Id()->SetMutator();
    function->SetIdent(Context()->AllocNode<ir::Identifier>(field->Id()->Name(), allocator));
    method->SetParent(field->Parent());
    if (field->HasAnnotations()) {
        ArenaVector<ir::AnnotationUsage *> annotations(allocator->Adapter());
        for (auto *annotationUsage : field->Annotations()) {
            auto *copy = annotationUsage->Clone(allocator, function)->AsAnnotationUsage();
            ClearTypesVariablesAndScopes(copy);
            annotations.push_back(copy);
        }
        function->SetAnnotations(std::move(annotations));
    }
    auto range = field->Range();
    for (auto *annotationUsage : field->Annotations()) {
        if (annotationUsage->Start().index < range.start.index)
            range.start = annotationUsage->Start();
    }
    method->SetRange(range);
    function->SetRange(range);
    method->Id()->SetRange(field->Id()->Range());
    function->Id()->SetRange(field->Id()->Range());
    RefineSourceRanges(method);
    return method;
}

void InterfacePropertyDeclarationsPhase::CollectPropertiesAndSuperInterfaces(ir::TSInterfaceBody *const interface)
{
    ES2PANDA_ASSERT(interface->Parent()->IsTSInterfaceDeclaration());
    auto *interfaceDecl = interface->Parent()->AsTSInterfaceDeclaration();
    GetPropCollector().SetInterfaceId(interfaceDecl->Id()->ToString());
    GetPropCollector().InitInterfacePropertyMap();
    for (const auto &superInterface : interfaceDecl->Extends()) {
        std::string superId = superInterface->Expr()->AsTypeReference()->Part()->Name()->ToString();
        if (!GetPropCollector().IsParentExists(GetPropCollector().GetInterfaceId())) {
            GetPropCollector().InitInterfaceParentMap();
        }
        GetPropCollector().InsertInterfaceParent(superId);
    }
}

void InterfacePropertyDeclarationsPhase::HandleInternalGetterOrSetterMethod(ir::AstNode *const ast)
{
    if (!ast->IsMethodDefinition()) {
        return;
    }
    auto *method = ast->AsMethodDefinition();
    if (method->Kind() == ir::MethodDefinitionKind::GET || method->Kind() == ir::MethodDefinitionKind::SET) {
        GetPropCollector().InsertInterfaceProperty(method->Key()->ToString());
    }
}

static void UpdateNewInterface(ir::TSInterfaceBody *newInterface, ir::TSInterfaceBody *const interface)
{
    ES2PANDA_ASSERT(newInterface != nullptr);
    newInterface->SetRange(interface->Range());
    newInterface->SetParent(interface->Parent());
    for (const auto &child : newInterface->Body()) {
        child->SetParent(newInterface);
    }
}

ir::Expression *InterfacePropertyDeclarationsPhase::UpdateInterfaceProperties(ir::TSInterfaceBody *const interface)
{
    if (interface->Body().empty()) {
        return interface;
    }

    CollectPropertiesAndSuperInterfaces(interface);

    ArenaVector<ir::AstNode *> newPropertyList(Context()->Allocator()->Adapter());

    auto scope = NearestScope(interface);
    ES2PANDA_ASSERT(scope->IsClassScope());

    for (const auto &prop : interface->Body()) {
        if (!prop->IsClassProperty()) {
            newPropertyList.emplace_back(prop);
            HandleInternalGetterOrSetterMethod(prop);
            continue;
        }
        auto *field = prop->AsClassProperty();
        auto *origin = field->Clone(Context()->Allocator(), nullptr);
        bool optional = field->HasAnyModifier(ir::ModifierFlags::OPTIONAL);
        bool ambient = interface->Parent()->HasAnyModifier(ir::ModifierFlags::DECLARE);
        TransformOptionalFieldTypeAnnotation(field, true);
        auto *binder = Context()->parserProgram->Binder();
        auto lexical = varbinder::LexicalScope<varbinder::ClassScope>::Enter(binder, scope->AsClassScope());
        // The property syntax is replaced by ordinary methods. Let the normal
        // binder choose one declaration identity for both operations and their
        // function identifiers; a second hand-built local binding is incorrect.
        scope->AsClassScope()->InstanceFieldScope()->EraseBinding(field->Id()->Name());
        for (bool setter : {false, true}) {
            if (setter && field->HasAnyModifier(ir::ModifierFlags::READONLY))
                continue;
            auto *method = GenerateGetterOrSetter(field, setter, optional, ambient);
            method->SetOriginalNode(origin);
            method->Function()->SetOriginalNode(origin);
            ScopesInitPhase::RunExternalNode(method, binder);
            if (method->Parent() == interface)
                newPropertyList.push_back(method);
        }
    }

    auto newInterface = Context()->AllocNode<ir::TSInterfaceBody>(std::move(newPropertyList));
    UpdateNewInterface(newInterface, interface);
    return newInterface;
}

void InterfacePropertyDeclarationsPhase::CollectSuperInterfaceProperties(InterfacePropertyType &implInterfaceProperties,
                                                                         const std::string &interId)
{
    if (GetPropCollector().IsVisitedInterface(interId)) {
        return;
    }

    if (GetPropCollector().IsInterfaceHasProperty(interId)) {
        InterfacePropertyType &properties = GetPropCollector().GetInterfaceProperty(interId);
        implInterfaceProperties.insert(properties.begin(), properties.end());
    }
    if (GetPropCollector().IsParentExists(interId)) {
        for (auto &superId : GetPropCollector().GetInterfaceParent(interId)) {
            CollectSuperInterfaceProperties(implInterfaceProperties, superId);
        }
    }
}

void InterfacePropertyDeclarationsPhase::UpdateClassProperties(ir::ClassDefinition *const klass)
{
    if (klass->Body().empty()) {
        return;
    }

    InterfacePropertyType implInterfaceProperties = {};

    GetPropCollector().InitVisitedInterfaces();
    for (const auto &implement : klass->Implements()) {
        std::string interId = implement->Expr()->IsOpaqueTypeNode()
                                  ? implement->Expr()->TsType()->AsObjectType()->Name().Mutf8()
                                  : implement->Expr()->AsTypeReference()->Part()->Name()->ToString();
        CollectSuperInterfaceProperties(implInterfaceProperties, interId);
    }

    for (auto *elem : klass->Body()) {
        if (elem->IsClassProperty() &&
            (implInterfaceProperties.count(elem->AsClassProperty()->Key()->ToString()) != 0U)) {
            TransformOptionalFieldTypeAnnotation(elem->AsClassProperty());
        }
    }
}

bool InterfacePropertyDeclarationsPhase::PerformForProgram(parser::Program *program)
{
    ir::NodeTransformer handleInterfacePropertyDecl = [this](ir::AstNode *const ast) {
        return ast->IsTSInterfaceBody() ? UpdateInterfaceProperties(ast->AsTSInterfaceBody()) : ast;
    };

    ir::NodeTransformer handleClassPropertyDecl = [this](ir::AstNode *const ast) {
        if (ast->IsClassDefinition() && !ast->AsClassDefinition()->Implements().empty()) {
            UpdateClassProperties(ast->AsClassDefinition());
        }
        return ast;
    };

    program->Ast()->TransformChildrenRecursively(
        [handleClassPropertyDecl, handleInterfacePropertyDecl](ir::AstNode *const ast) {
            return handleClassPropertyDecl(handleInterfacePropertyDecl(ast));
        });

    return true;
}

}  // namespace ark::es2panda::compiler
