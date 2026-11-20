/**
 * Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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

#include "checker/accessorResolution.h"
#include "checker/checker.h"
#include "checker/declarations.h"
#include "checker/ets/typeRelationContext.h"
#include "checker/scopeContext.h"
#include "checker/typeCreation.h"
#include "checker/typeResolver.h"
#include "checker/types/ets/methodType.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/ets/returnTypeUtilityType.h"
#include "compiler/lowering/ets/partialTypeConstruction.h"
#include "compiler/lowering/scopesInit/scopesInitPhase.h"
#include "compiler/lowering/util.h"
#include "generated/signatures.h"
#include "ir/astNode.h"
#include "ir/astNodeFlags.h"
#include "ir/astNodeHelpers.h"
#include "ir/base/classDefinition.h"
#include "ir/base/classProperty.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/scriptFunction.h"
#include "ir/base/scriptFunctionSignature.h"
#include "ir/ets/module.h"
#include "ir/ets/newClassInstanceExpression.h"
#include "ir/ets/nullishTypes.h"
#include "ir/ets/parameterExpression.h"
#include "ir/ets/unionType.h"
#include "ir/expression.h"
#include "ir/expressions/functionExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/literals/undefinedLiteral.h"
#include "ir/opaqueTypeNode.h"
#include "ir/statement.h"
#include "ir/statements/blockStatement.h"
#include "ir/statements/classDeclaration.h"
#include "ir/statements/returnStatement.h"
#include "ir/statements/throwStatement.h"
#include "ir/ts/tsClassImplements.h"
#include "ir/ts/tsInterfaceBody.h"
#include "ir/ts/tsInterfaceDeclaration.h"
#include "ir/ts/tsInterfaceHeritage.h"
#include "ir/ts/tsTypeParameter.h"
#include "ir/ts/tsTypeParameterDeclaration.h"
#include "ir/typeNode.h"
#include "util/nameMangler.h"
#include "varbinder/binder.h"

namespace ark::es2panda::compiler {
using checker::Checker;
using checker::ObjectType;
using checker::Type;

// A semantic input belongs to the supplied source view. Only these opaque
// annotations need explicit binder substitution; ordinary syntax is rebound in
// the fresh declaration's lexical environment.
struct PartialSemanticInput final {
    ir::OpaqueTypeNode *node;
    Type *type;
};

static ir::TypeNode *PartialOpaque(Checker *checker, Type *type, std::vector<PartialSemanticInput> &inputs)
{
    auto *node = checker->ProgramAllocNode<ir::OpaqueTypeNode>(type, checker->Allocator());
    inputs.push_back({node, type});
    return node;
}

static ir::TypeNode *ClonePartialAnnotation(Checker *checker, ir::TypeNode *annotation,
                                            std::vector<PartialSemanticInput> &inputs)
{
    if (annotation == nullptr) {
        return nullptr;
    }
    bool opaque = annotation->IsOpaqueTypeNode();
    annotation->IterateRecursively([&](ir::AstNode *node) { opaque |= node->IsOpaqueTypeNode(); });
    if (opaque) {
        return PartialOpaque(checker, checker::TypeResolver(checker).Resolve(annotation), inputs);
    }
    return annotation->Clone(checker->Allocator(), nullptr)->AsTypeNode();
}

static ir::TSTypeParameterDeclaration *CreatePartialParameters(Checker *checker, ir::TSTypeParameterDeclaration *source,
                                                               std::vector<PartialSemanticInput> &inputs)
{
    if (source == nullptr) {
        return nullptr;
    }
    ArenaVector<ir::TSTypeParameter *> parameters(checker->Allocator()->Adapter());
    for (auto *parameter : source->Params()) {
        auto *name = checker->ProgramAllocNode<ir::Identifier>(parameter->Name()->Name(), checker->Allocator());
        parameters.push_back(checker->ProgramAllocNode<ir::TSTypeParameter>(
            name, ClonePartialAnnotation(checker, parameter->Constraint(), inputs),
            ClonePartialAnnotation(checker, parameter->DefaultType(), inputs), parameter->Modifiers(),
            checker->Allocator()));
    }
    return checker->ProgramAllocNode<ir::TSTypeParameterDeclaration>(std::move(parameters), source->RequiredParams());
}

static ir::TypeNode *OptionalPartialAnnotation(Checker *checker, ir::TypeNode *type)
{
    return checker->ProgramAllocNode<ir::UnionType>(
        ArenaVector<ir::TypeNode *>({type, checker->ProgramAllocNode<ir::UndefinedType>(checker->Allocator())},
                                    checker->Allocator()->Adapter()),
        checker->Allocator());
}

static ir::ClassProperty *CreatePartialField(Checker *checker, ir::ClassProperty *source,
                                             std::vector<PartialSemanticInput> &inputs)
{
    auto *type = ClonePartialAnnotation(checker, source->TypeAnnotation(), inputs);
    if (type == nullptr) {
        type = PartialOpaque(checker, checker->GetTypeOfVariable(source->Key()->Variable()), inputs);
    }
    auto *key = checker->ProgramAllocNode<ir::Identifier>(source->Id()->Name(), checker->Allocator());
    auto *field = checker->ProgramAllocNode<ir::ClassProperty>(key, checker->ProgramAllocNode<ir::UndefinedLiteral>(),
                                                               OptionalPartialAnnotation(checker, type),
                                                               source->Modifiers(), checker->Allocator(), false);
    field->SetOriginalNode(source);
    return field;
}

static ir::MethodDefinition *CreatePartialConstructor(Checker *checker, ir::ClassDefinition *owner)
{
    auto *allocator = checker->Allocator();
    auto *id = checker->ProgramAllocNode<ir::Identifier>(Signatures::CONSTRUCTOR_NAME, allocator);
    auto flags = ir::ScriptFunctionFlags::CONSTRUCTOR | ir::ScriptFunctionFlags::EXPRESSION;
    auto modifiers = owner->HasAnyModifier(ir::ModifierFlags::DECLARE)
                         ? static_cast<ir::ModifierFlags>(ir::ModifierFlags::PUBLIC | ir::ModifierFlags::DECLARE)
                         : ir::ModifierFlags::PUBLIC;
    auto *body = owner->HasAnyModifier(ir::ModifierFlags::DECLARE)
                     ? nullptr
                     : checker->ProgramAllocNode<ir::BlockStatement>(
                           allocator, ArenaVector<ir::Statement *>(allocator->Adapter()));
    if (body == nullptr) {
        flags |= ir::ScriptFunctionFlags::EXTERNAL;
    }
    auto *function = checker->ProgramAllocNode<ir::ScriptFunction>(
        allocator,
        ir::ScriptFunction::ScriptFunctionData {
            body, ir::FunctionSignature(nullptr, ArenaVector<ir::Expression *>(allocator->Adapter()), nullptr), flags,
            modifiers});
    function->SetIdent(id);
    return checker->ProgramAllocNode<ir::MethodDefinition>(
        ir::MethodDefinitionKind::CONSTRUCTOR, checker->ProgramAllocNode<ir::Identifier>(id->Name(), allocator),
        checker->ProgramAllocNode<ir::FunctionExpression>(function), modifiers, allocator, false);
}

static ir::MethodDefinition *CreatePartialAccessor(Checker *checker, ir::MethodDefinition *source,
                                                   std::vector<PartialSemanticInput> &inputs)
{
    auto *allocator = checker->Allocator();
    auto *original = source->Function();
    ArenaVector<ir::Expression *> parameters(allocator->Adapter());
    for (auto *parameter : original->Params()) {
        auto *syntax = parameter->AsParameterExpression();
        auto *name = checker->ProgramAllocNode<ir::Identifier>(syntax->Ident()->Name(), allocator);
        auto *type = ClonePartialAnnotation(checker, syntax->TypeAnnotation(), inputs);
        ES2PANDA_ASSERT(type != nullptr || checker->IsAnyError());
        name->SetTypeAnnotation(type == nullptr ? PartialOpaque(checker, checker->GlobalTypeError(), inputs)
                                                : OptionalPartialAnnotation(checker, type));
        parameters.push_back(checker->ProgramAllocNode<ir::ParameterExpression>(name, false, allocator));
    }
    auto *result = ClonePartialAnnotation(checker, original->ReturnTypeAnnotation(), inputs);
    if (original->IsGetter()) {
        if (result == nullptr) {
            if (original->Signature() == nullptr) {
                auto *ownerNode = source->Parent()->AsTSInterfaceBody()->Parent()->AsTSInterfaceDeclaration();
                auto *owner = ownerNode->Id()->Variable()->TsType()->AsObjectType();
                checker::SavedCheckerContext sourceContext(checker, checker::CheckerStatus::IN_INTERFACE, owner);
                checker::ScopeContext sourceScope(checker, ownerNode->Scope());
                checker::BuildMethodSignature(checker, source);
            }
            auto *signature = checker::ResolveInferredReturnType(checker, original->Signature());
            result = PartialOpaque(checker, signature->ReturnType(), inputs);
        }
        result = OptionalPartialAnnotation(checker, result);
    }
    auto modifiers = static_cast<ir::ModifierFlags>(source->Modifiers() & ~ir::ModifierFlags::ABSTRACT);
    auto functionModifiers = static_cast<ir::ModifierFlags>(original->Modifiers() & ~ir::ModifierFlags::ABSTRACT);
    auto flags = static_cast<ir::ScriptFunctionFlags>(original->Flags() & ~ir::ScriptFunctionFlags::OVERLOAD);
    ir::AstNode *body = nullptr;
    if (!source->HasAnyModifier(ir::ModifierFlags::DECLARE)) {
        body = CreateInterfacePropertyBody(checker, original->IsSetter(), true);
    } else {
        modifiers |= ir::ModifierFlags::DEFAULT;
        functionModifiers |= ir::ModifierFlags::DEFAULT;
    }
    auto *function = checker->ProgramAllocNode<ir::ScriptFunction>(
        allocator, ir::ScriptFunction::ScriptFunctionData {
                       body, ir::FunctionSignature(nullptr, std::move(parameters), result, original->HasReceiver()),
                       flags, functionModifiers});
    function->SetIdent(checker->ProgramAllocNode<ir::Identifier>(source->Id()->Name(), allocator));
    function->SetOriginalNode(original);
    auto *method = checker->ProgramAllocNode<ir::MethodDefinition>(
        source->Kind(), checker->ProgramAllocNode<ir::Identifier>(source->Id()->Name(), allocator),
        checker->ProgramAllocNode<ir::FunctionExpression>(function),
        static_cast<ir::ModifierFlags>(modifiers | ir::ModifierFlags::OPTIONAL), allocator, false);
    method->SetOriginalNode(source);
    return method;
}

static void AddPartialInterfaceAccessors(Checker *checker, ir::TSInterfaceDeclaration *source,
                                         ir::TSInterfaceDeclaration *result, std::vector<PartialSemanticInput> &inputs)
{
    auto append = [&](ir::MethodDefinition *method) {
        if (method->Function()->IsGetter() || method->Function()->IsSetter()) {
            auto *accessor = CreatePartialAccessor(checker, method, inputs);
            accessor->SetParent(result->Body());
            result->Body()->Body().push_back(accessor);
        }
    };
    for (auto *node : source->Body()->Body()) {
        if (node->IsMethodDefinition()) {
            auto *method = node->AsMethodDefinition();
            append(method);
            for (auto *overload : method->Overloads()) {
                append(overload);
            }
        }
    }
}

static void AddPartialClassFields(Checker *checker, ir::ClassDefinition *source, ir::ClassDefinition *result,
                                  std::vector<PartialSemanticInput> &inputs)
{
    std::unordered_set<util::StringView> names;
    for (auto *node : source->Body()) {
        if (!node->IsClassProperty() || node->AsClassProperty()->Id() == nullptr ||
            node->HasAnyModifier(ir::ModifierFlags::GETTER_SETTER)) {
            continue;
        }
        auto *field = CreatePartialField(checker, node->AsClassProperty(), inputs);
        names.insert(field->Id()->Name());
        field->SetParent(result);
        result->EmplaceBody(field);
    }
    // Interface-backed class properties have a physical field in the carrier.
    // Resolve their read contract explicitly; the source overload order is not
    // a property type, and the generated field must not call the original owner.
    if (!source->Implements().empty()) {
        for (auto *node : source->Body()) {
            if (!node->IsMethodDefinition())
                continue;
            auto *method = node->AsMethodDefinition();
            auto *function = method->Function();
            if (function == nullptr || (!function->IsGetter() && !function->IsSetter()) ||
                names.count(method->Id()->Name()) != 0)
                continue;
            // Resolve through the ordinary variable query so an unchecked
            // declaration gets its own class/scope context. Its result may be a
            // property value; the binding retains the declaration MethodType.
            // Reading that shape works both before checking and in a separate
            // library export, without making signature ownership order-dependent.
            auto *binding = method->Id()->Variable();
            checker->GetTypeOfVariable(binding);
            auto *group = binding->TsType();
            if (group == nullptr || !group->IsMethodType())
                continue;
            auto *getter = group->AsMethodType()->HasGetter()
                               ? checker::ResolveOrdinaryGetter(checker, group->AsMethodType(), method->Start())
                               : nullptr;
            Type *type;
            if (getter != nullptr) {
                type = getter->ReturnType();
            } else {
                std::vector<Type *> domain;
                for (auto *signature : group->AsMethodType()->CallSignatures()) {
                    if (signature->HasSignatureFlag(checker::SignatureFlags::SETTER) &&
                        signature->Params().size() == 1U) {
                        domain.push_back(signature->Params()[0]->TsType());
                    }
                }
                if (domain.empty())
                    continue;
                type = checker::CreateUnionType(checker, std::move(domain));
            }
            auto *field = checker->ProgramAllocNode<ir::ClassProperty>(
                checker->ProgramAllocNode<ir::Identifier>(method->Id()->Name(), checker->Allocator()),
                checker->ProgramAllocNode<ir::UndefinedLiteral>(),
                OptionalPartialAnnotation(checker, PartialOpaque(checker, type, inputs)), ir::ModifierFlags::NONE,
                checker->Allocator(), false);
            field->SetOriginalNode(method);
            field->SetParent(result);
            result->EmplaceBody(field);
            names.insert(field->Id()->Name());
        }
    }
    auto *constructor = CreatePartialConstructor(checker, result);
    constructor->SetParent(result);
    result->EmplaceBody(constructor);
}

static void RemapPartialInputs(Checker *checker, ObjectType *source, ir::TSTypeParameterDeclaration *parameters,
                               ir::AstNode *declaration, std::vector<PartialSemanticInput> const &inputs)
{
    checker::Substitution substitution;
    if (parameters != nullptr) {
        ES2PANDA_ASSERT(source->TypeArguments().size() == parameters->Params().size());
        for (size_t index = 0; index < parameters->Params().size(); ++index) {
            substitution.emplace(source->TypeArguments()[index]->AsTypeParameter()->GetOriginal(),
                                 checker->SetUpParameterType(parameters->Params()[index]));
        }
    }
    std::unordered_map<ir::AstNode *, Type *> replacements;
    for (auto const &input : inputs) {
        replacements.emplace(input.node, input.type->Substitute(checker->Relation(), &substitution));
    }
    declaration->TransformChildrenRecursively([&](ir::AstNode *node) -> ir::AstNode * {
        auto found = replacements.find(node);
        if (found == replacements.end())
            return node;
        auto *result = checker->ProgramAllocNode<ir::OpaqueTypeNode>(found->second, checker->Allocator());
        result->SetParent(node->Parent());
        result->SetRange(node->Range());
        return result;
    });
}

Type *BuildPartialTypeDeclaration(Checker *checker, ObjectType *source, ir::AstNode *sourceDeclaration)
{
    auto &declarations = checker->Types().partialDeclarations_;
    if (auto found = declarations.find(source); found != declarations.end()) {
        auto *carrier = found->second;
        checker->Binder()->Program()->GlobalScope()->InsertBinding(carrier->Name(), carrier->Variable());
        return carrier;
    }
    auto *program = ir::TopStatement(sourceDeclaration)->AsModule()->Program();
    auto *allocator = checker->Allocator();
    auto classSource = sourceDeclaration->IsClassDefinition();
    if (classSource) {
        checker->GetSuperType(source);
    }
    checker->GetInterfaces(source);
    auto *sourceParameters = classSource ? sourceDeclaration->AsClassDefinition()->TypeParams()
                                         : sourceDeclaration->AsTSInterfaceDeclaration()->TypeParams();
    auto *sourceScope = classSource ? sourceDeclaration->AsClassDefinition()->Scope()
                                    : sourceDeclaration->AsTSInterfaceDeclaration()->Scope();
    auto *lexicalParent = sourceParameters == nullptr ? sourceScope->Parent() : sourceParameters->Scope()->Parent();
    auto lexicalScope = varbinder::LexicalScope<varbinder::Scope>::Enter(checker->Binder(), lexicalParent);
    varbinder::RecordTableContext recordContext(checker->Binder(), program);
    auto initialized = checker->Analyzer().HasStatus(checker::CheckerStatus::BUILTINS_INITIALIZED);
    checker::SavedCheckerContext checkingContext(checker, initialized ? checker::CheckerStatus::BUILTINS_INITIALIZED
                                                                      : checker::CheckerStatus::NO_OPTS);
    auto mangle = [&](util::StringView name) {
        return util::UString(util::NameMangler::CreateMangledNameByTypeAndName(util::NameMangler::PARTIAL, name),
                             allocator)
            .View();
    };
    auto name = mangle(source->Name());
    auto internal = mangle(classSource ? sourceDeclaration->AsClassDefinition()->InternalName()
                                       : sourceDeclaration->AsTSInterfaceDeclaration()->InternalName());
    std::vector<PartialSemanticInput> inputs;
    auto *parameters = CreatePartialParameters(checker, sourceParameters, inputs);
    ir::AstNode *declaration;
    ir::Statement *statement;
    if (classSource) {
        auto *definition = checker->ProgramAllocNode<ir::ClassDefinition>(
            allocator, checker->ProgramAllocNode<ir::Identifier>(name, allocator),
            static_cast<ir::ClassDefinitionModifiers>(ir::ClassDefinitionModifiers::DECLARATION |
                                                      ir::ClassDefinitionModifiers::CLASS_DECL),
            static_cast<ir::ModifierFlags>(
                sourceDeclaration->Modifiers() |
                static_cast<ir::ModifierFlags>(sourceDeclaration->Parent()->Modifiers() & ir::ModifierFlags::DECLARE)));
        definition->SetTypeParams(parameters);
        if (parameters != nullptr)
            parameters->SetParent(definition);
        definition->SetInternalName(internal);
        definition->SetPartialSource(sourceDeclaration);
        AddPartialClassFields(checker, sourceDeclaration->AsClassDefinition(), definition, inputs);
        if (source->SuperType() != nullptr) {
            auto *super = PartialOpaque(checker, checker->CreatePartialType(source->SuperType()), inputs);
            super->SetParent(definition);
            definition->SetSuper(super);
        }
        for (auto *interface : source->Interfaces()) {
            auto *implementation = checker->ProgramAllocNode<ir::TSClassImplements>(
                PartialOpaque(checker, checker->CreatePartialType(interface), inputs));
            implementation->SetParent(definition);
            definition->EmplaceImplements(implementation);
        }
        declaration = definition;
        statement = checker->ProgramAllocNode<ir::ClassDeclaration>(definition, allocator);
        statement->AddModifiers(
            static_cast<ir::ModifierFlags>(sourceDeclaration->Parent()->Modifiers() &
                                           (ir::ModifierFlags::EXPORT | ir::ModifierFlags::DEFAULT_EXPORT)));
    } else {
        ArenaVector<ir::TSInterfaceHeritage *> bases(allocator->Adapter());
        for (auto *base : source->Interfaces()) {
            bases.push_back(checker->ProgramAllocNode<ir::TSInterfaceHeritage>(
                PartialOpaque(checker, checker->CreatePartialType(base), inputs)));
        }
        auto *original = sourceDeclaration->AsTSInterfaceDeclaration();
        auto *interface = checker->ProgramAllocNode<ir::TSInterfaceDeclaration>(
            allocator, std::move(bases),
            ir::TSInterfaceDeclaration::ConstructorData {
                checker->ProgramAllocNode<ir::Identifier>(name, allocator), parameters,
                checker->ProgramAllocNode<ir::TSInterfaceBody>(ArenaVector<ir::AstNode *>(allocator->Adapter())),
                original->IsStatic(), original->IsFromExternal()});
        interface->AddModifiers(original->Modifiers());
        interface->SetInternalName(internal);
        interface->SetPartialSource(sourceDeclaration);
        AddPartialInterfaceAccessors(checker, original, interface, inputs);
        declaration = statement = interface;
    }
    program->Ast()->AddStatement(statement);
    statement->SetParent(program->Ast());
    SetSourceRangesRecursively(statement, sourceDeclaration->Range());
    auto boundContext =
        classSource ? varbinder::BoundContext(program->GetRecordTable(), declaration->AsClassDefinition())
                    : varbinder::BoundContext(program->GetRecordTable(), declaration->AsTSInterfaceDeclaration());
    ScopesInitPhase::RunExternalNode(statement, checker->Binder());
    checker->Binder()->ResolveReferencesForScopeWithContext(statement, lexicalParent);
    auto *variable = classSource ? declaration->AsClassDefinition()->Ident()->Variable()
                                 : declaration->AsTSInterfaceDeclaration()->Id()->Variable();
    program->GlobalScope()->InsertBinding(name, variable);
    if (program != checker->Binder()->Program()) {
        checker->Binder()->Program()->GlobalScope()->InsertBinding(name, variable);
    }
    // An inherited Partial<Base<T>> is specialized while these fresh binders
    // are being connected to the generated AST. Their bounds are published by
    // ordinary header checking below, so nested specialization must not drain
    // its constraint checks during remapping. Keep that construction dependency
    // here, then prove every queued bound after the header is complete; an
    // unpublished bound must never become an optimistic TypeRelation answer.
    checker::ConstraintCheckScope construction(checker);
    RemapPartialInputs(checker, source, parameters, declaration, inputs);
    // Reserve the ordinary declaration identity before its header resolves
    // recursive references. No member collection, signature or bound is faked.
    auto *carrier = checker::ReserveObjectDeclaration(checker, declaration);
    if (carrier == nullptr) {
        construction.TryCheckConstraints();
        return checker->GlobalTypeError();
    }
    declarations.emplace(source, carrier);
    checker::ScopeContext scope(checker, lexicalParent);
    Type *result = checker->Analyzer().CheckNode(declaration);
    construction.TryCheckConstraints();
    return result;
}

ir::AstNode *CreateInterfacePropertyBody(Checker *checker, bool isSetter, bool isOptional)
{
    if (!isOptional) {
        return nullptr;
    }

    ArenaVector<ir::Statement *> returnStatement(checker->Allocator()->Adapter());
    if (isSetter) {
        auto errorIdent =

            checker->ProgramAllocNode<ir::Identifier>(compiler::Signatures::INVALID_STOREACCESS_ERROR,
                                                      checker->Allocator());
        ArenaVector<ir::Expression *> arguments(checker->Allocator()->Adapter());

        auto newExpr = checker->ProgramAllocNode<ir::NewClassInstanceExpression>(errorIdent, std::move(arguments));

        auto throwStmt = checker->ProgramAllocNode<ir::ThrowStatement>(newExpr);
        returnStatement.emplace_back(throwStmt);
    } else {
        auto *undef = checker->ProgramAllocNode<ir::UndefinedLiteral>();

        auto *rtStmt = checker->ProgramAllocNode<ir::ReturnStatement>(undef);
        returnStatement.emplace_back(rtStmt);
    }

    return checker->ProgramAllocNode<ir::BlockStatement>(checker->Allocator(), std::move(returnStatement));
}

}  // namespace ark::es2panda::compiler
