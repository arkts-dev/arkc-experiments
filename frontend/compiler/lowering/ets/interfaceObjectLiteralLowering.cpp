/**
 * Copyright (c) 2024-2026 Huawei Device Co., Ltd.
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
#include "checker/declarations.h"
#include "checker/ets/typeRelationContext.h"
#include "checker/scopeContext.h"
#include "checker/typeResolver.h"
#include "checker/types/ets/methodType.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/ets/objectTypeConstants.h"
#include "checker/types/ets/typeParameter.h"
#include "checker/types/typeRelation.h"
#include "compiler/lowering/ets/fieldAccessorConstruction.h"
#include "compiler/lowering/scopesInit/scopesInitPhase.h"
#include "compiler/lowering/util.h"
#include "compiler/tir/build.h"
#include "generated/signatures.h"
#include "interfaceObjectLiteralLowering.h"
#include "ir/astNode.h"
#include "ir/astNodeFlags.h"
#include "ir/astNodeHelpers.h"
#include "ir/base/classDefinition.h"
#include "ir/base/classProperty.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/property.h"
#include "ir/base/scriptFunction.h"
#include "ir/base/scriptFunctionSignature.h"
#include "ir/ets/module.h"
#include "ir/ets/parameterExpression.h"
#include "ir/expression.h"
#include "ir/expressions/arrowFunctionExpression.h"
#include "ir/expressions/assignmentExpression.h"
#include "ir/expressions/functionExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/literals/stringLiteral.h"
#include "ir/expressions/memberExpression.h"
#include "ir/expressions/objectExpression.h"
#include "ir/expressions/thisExpression.h"
#include "ir/opaqueTypeNode.h"
#include "ir/statement.h"
#include "ir/statements/annotationUsage.h"
#include "ir/statements/blockStatement.h"
#include "ir/statements/classDeclaration.h"
#include "ir/statements/expressionStatement.h"
#include "ir/ts/tsAsExpression.h"
#include "ir/ts/tsClassImplements.h"
#include "ir/ts/tsInterfaceBody.h"
#include "ir/ts/tsInterfaceDeclaration.h"
#include "ir/ts/tsTypeParameter.h"
#include "ir/ts/tsTypeParameterDeclaration.h"
#include "ir/typeNode.h"

#include <algorithm>
#include <string>
#include <string_view>
#include <unordered_map>
#include <unordered_set>
#include <variant>
#include <vector>

namespace ark::es2panda::compiler {

static constexpr std::string_view OBJECT_LITERAL_SUFFIX = "$ObjectLiteral";

using ReadonlyFields = std::vector<std::pair<util::StringView, checker::Type *>>;

using CapturedVariable = std::tuple<varbinder::Variable const *, util::StringView const, ir::Identifier *>;

static std::string_view LoweringName() noexcept
{
    return "InterfaceObjectLiteralLowering";
}

std::string_view InterfaceObjectLiteralLowering::Name() const
{
    return methodOnly_ ? "InterfaceMethodObjectLiteralLowering" : LoweringName();
}

static bool NeedsObjectLiteralClass(ir::AstNode *node)
{
    if (!node->IsObjectExpression()) {
        return false;
    }
    auto *type = node->AsObjectExpression()->TsType();
    return type != nullptr && type->IsObjectType() &&
           type->AsObjectType()->HasObjectFlag(checker::ObjectFlags::INTERFACE | checker::ObjectFlags::ABSTRACT);
}

static ir::MethodDefinition *CreateAnonClassImplCtor(public_lib::Context *ctx, ReadonlyFields const &fields)
{
    auto *allocator = ctx->Allocator();
    ArenaVector<ir::Statement *> statements(allocator->Adapter());
    ArenaVector<ir::Expression *> params(allocator->Adapter());
    for (auto [name, type] : fields) {
        auto *parameter = ctx->AllocNode<ir::Identifier>(name, allocator);
        parameter->SetTypeAnnotation(ctx->AllocNode<ir::OpaqueTypeNode>(type, allocator));
        params.push_back(ctx->AllocNode<ir::ParameterExpression>(parameter, false, allocator));

        auto *field = ctx->AllocNode<ir::MemberExpression>(
            ctx->AllocNode<ir::ThisExpression>(), ctx->AllocNode<ir::Identifier>(name, allocator),
            ir::MemberExpressionKind::PROPERTY_ACCESS, false, false);
        auto *write = ctx->AllocNode<ir::AssignmentExpression>(field, ctx->AllocNode<ir::Identifier>(name, allocator),
                                                              lexer::TokenType::PUNCTUATOR_SUBSTITUTION);
        statements.push_back(ctx->AllocNode<ir::ExpressionStatement>(write));
    }
    auto *body = ctx->AllocNode<ir::BlockStatement>(allocator, std::move(statements));
    auto *id = ctx->AllocNode<ir::Identifier>(Signatures::CTOR, allocator);
    auto signature = ir::FunctionSignature(nullptr, std::move(params), nullptr);
    auto flags = ir::ScriptFunctionFlags::CONSTRUCTOR | ir::ScriptFunctionFlags::EXPRESSION;
    auto *func = ctx->AllocNode<ir::ScriptFunction>(
        allocator, ir::ScriptFunction::ScriptFunctionData {body, std::move(signature), flags, ir::ModifierFlags::PUBLIC});
    func->SetIdent(id);
    return ctx->AllocNode<ir::MethodDefinition>(ir::MethodDefinitionKind::CONSTRUCTOR, id->Clone(allocator, nullptr),
                                                ctx->AllocNode<ir::FunctionExpression>(func), ir::ModifierFlags::NONE,
                                                allocator, false);
}

static void AddAnonClassFieldAndAccessors(public_lib::Context *ctx, ArenaVector<ir::AstNode *> &classBody,
                                          ReadonlyFields &readonlyFields, ir::MethodDefinition *ifaceMethod,
                                          checker::Signature const *signature)
{
    bool const isSetter = ifaceMethod->Function()->IsSetter();
    auto *fieldType = isSetter ? signature->Params()[0]->TsType() : signature->ReturnType();
    auto name = ifaceMethod->Id()->Name();
    auto flags = ir::ModifierFlags::PUBLIC | ir::ModifierFlags::GETTER_SETTER;
    if (ifaceMethod->Overloads().empty() && !isSetter) {
        flags |= ir::ModifierFlags::READONLY;
        readonlyFields.emplace_back(name, fieldType);
    }
    if (ifaceMethod->HasAnyModifier(ir::ModifierFlags::OPTIONAL)) {
        flags |= ir::ModifierFlags::OPTIONAL;
    }
    auto *id = ctx->AllocNode<ir::Identifier>(name, ctx->Allocator());
    auto *annotation = ctx->AllocNode<ir::OpaqueTypeNode>(fieldType, ctx->Allocator());
    auto *field = ctx->AllocNode<ir::ClassProperty>(id, nullptr, annotation, flags, ctx->Allocator(), false);
    classBody.emplace_back(field);
    SetSourceRangesRecursively(field, ifaceMethod->Range());

    classBody.emplace_back(CreateFieldAccessor(ctx->GetChecker(), field, fieldType, isSetter));
    // LEGACY a single field cannot implement overloaded setters. The
    // generated class check diagnoses missing implementations even for
    // exported interfaces that never appear in an object literal.
    if (ifaceMethod->Overloads().size() == 1U) {
        classBody.emplace_back(CreateFieldAccessor(ctx->GetChecker(), field, fieldType, !isSetter));
    }
}

static void FillAnonClassBody(public_lib::Context *ctx, ArenaVector<ir::AstNode *> &classBody,
                              checker::ObjectType *interfaceType, ReadonlyFields &readonlyFields)
{
    // Constructor arguments follow declaration order, with more specific
    // interfaces first. A diamond contributes its shared storage only once.
    std::unordered_set<util::StringView> fields;
    std::unordered_set<checker::ObjectType *> visited;
    auto visit = [&](auto &&self, checker::ObjectType *owner) -> void {
        if (!visited.insert(owner).second) {
            return;
        }
        auto *decl = owner->GetDeclNode()->AsTSInterfaceDeclaration();
        for (auto *node : decl->Body()->Body()) {
            auto *method = node->AsMethodDefinition();
            if (!method->Function()->IsGetterOrSetter() || !fields.insert(method->Id()->Name()).second) {
                continue;
            }

            // Select the applied signature in the inherited interface.
            auto *checker = ctx->GetChecker();
            auto *member = owner->GetOwnProperty(checker, checker::PropertyType::INSTANCE_METHOD, method->Id()->Name());
            auto const &signatures = member->TsType()->AsMethodType()->CallSignatures();
            auto match = std::find_if(signatures.begin(), signatures.end(), [method](auto *signature) {
                return signature->Function() == method->Function();
            });
            ES2PANDA_ASSERT(match != signatures.end());
            AddAnonClassFieldAndAccessors(ctx, classBody, readonlyFields, method, *match);
        }
        for (auto *base : owner->Interfaces()) {
            self(self, base);
        }
    };
    visit(visit, interfaceType);
}

static std::string GenerateAnonClassName(public_lib::Context *ctx, std::string_view const originalName, bool const addUniqueID)
{
    auto anonClassName = std::string {originalName};
    std::replace(anonClassName.begin(), anonClassName.end(), '.', '$');
    anonClassName.append(OBJECT_LITERAL_SUFFIX);
    if (addUniqueID) {
        anonClassName.append(GenNameString(ctx));
    }
    return anonClassName;
}

static bool CheckInterfaceShouldGenerateAnonClass(checker::Checker *checker, ir::TSInterfaceDeclaration *interfaceDecl)
{
    checker::Type *type = checker->Analyzer().CheckNode(interfaceDecl);
    if (type == nullptr || !type->IsObjectType()) {
        return false;
    }
    auto *interface = type->AsObjectType();
    auto interfaces = checker::CollectSupertypes(interface);
    interfaces.push_back(interface);
    // Exported interfaces are legal even when no field-only object can
    // implement them. Do not publish an unusable constructor merely because
    // every method has some default somewhere in its ancestry. Abstract
    // redeclarations and competing defaults must participate in resolution.
    for (auto *owner : interfaces) {
        if (!owner->IsInterface()) {
            continue;
        }
        for (auto const &[name, member] : owner->InstanceMethods(checker)) {
            (void)name;
            for (auto *required : member->TsType()->AsMethodType()->CallSignatures()) {
                // The generated storage fields implement property accessors.
                if (required->HasSignatureFlag(checker::SignatureFlags::GETTER_OR_SETTER |
                                               checker::SignatureFlags::PRIVATE | checker::SignatureFlags::STATIC |
                                               checker::SignatureFlags::BRIDGE |
                                               checker::SignatureFlags::CONSTRUCTOR)) {
                    continue;
                }
                auto methods = checker::MostSpecificInterfaceMethods(
                    checker, Span<checker::ObjectType const *const>(interfaces), owner, required);
                if (methods.size() != 1 || !checker::IsInterfaceDefaultMethod(methods.front().signature)) {
                    return false;
                }
            }
        }
    }
    return true;
}

static ir::AstNode *TransformThisExpression(public_lib::Context *ctx, ir::ThisExpression *thisExpression,
                                            checker::Type *const objectType)
{
    auto *const parent = thisExpression->Parent();

    auto *const typeNode = ctx->AllocNode<ir::OpaqueTypeNode>(objectType, ctx->Allocator());
    auto *const asExpression = ctx->AllocNode<ir::TSAsExpression>(thisExpression, typeNode, false);

    asExpression->SetParent(parent);
    asExpression->SetRange(thisExpression->Range());

    return static_cast<ir::AstNode *>(asExpression);
}

static bool IsVariableLocalToFunction(varbinder::Variable const *variable,
                                      varbinder::FunctionScope const *functionScope)
{
    if (functionScope->FindLocal(variable->Name(), varbinder::ResolveBindingOptions::BINDINGS) != nullptr) {
        return true;
    }

    auto const *scope = variable->GetScope();
    while (scope != nullptr && scope != functionScope) {
        scope = scope->Parent();
    }
    return scope == functionScope;
}

static ir::AstNode *TransformIdentifier(public_lib::Context *ctx, ir::Identifier *ident,
                                        varbinder::FunctionScope const *const functionScope,
                                        std::vector<CapturedVariable> &capturedVariables)
{
    auto const *const variable = ident->Variable();
    if (variable->IsLocalVariable() && variable->HasFlag(varbinder::VariableFlags::LOCAL) &&
        !variable->Name().StartsWith(compiler::GENSYM_CORE) && !IsVariableLocalToFunction(variable, functionScope)) {
        auto *const parent = ident->Parent();

        util::StringView newName;
        auto const it = std::find_if(capturedVariables.cbegin(), capturedVariables.cend(),
                                     [variable](auto const &item) { return std::get<0U>(item) == variable; });
        if (it == capturedVariables.cend()) {
            newName = compiler::GenName(ctx).View();
            capturedVariables.emplace_back(variable, newName, ident);
        } else {
            newName = std::get<1U>(*it);
        }

        auto *const memberExpression = ctx->AllocNode<ir::MemberExpression>(
            ctx->AllocNode<ir::ThisExpression>(), ctx->AllocNode<ir::Identifier>(newName, ctx->Allocator()),
            ir::MemberExpressionKind::PROPERTY_ACCESS, false, false);

        memberExpression->SetParent(parent);
        memberExpression->SetRange(ident->Range());

        return static_cast<ir::AstNode *>(memberExpression);
    }

    return ident;
}

static void AddCapturedVariables(public_lib::Context *ctx, ArenaVector<ir::AstNode *> &classBody,
                                 ir::ObjectExpression *literal, std::vector<CapturedVariable> const &capturedVariables)
{
    for (auto const &[variable, fieldName, ident] : capturedVariables) {
        auto *name = ctx->AllocNode<ir::Identifier>(fieldName, ctx->Allocator());
        auto *type = ctx->AllocNode<ir::OpaqueTypeNode>(variable->TsType(), ctx->Allocator());
        auto *field = ctx->AllocNode<ir::ClassProperty>(name, nullptr, type, ir::ModifierFlags::PUBLIC,
                                                       ctx->Allocator(), false);
        SetSourceRangesRecursively(field, ident->Range());
        classBody.push_back(field);

        auto *const property = ctx->AllocNode<ir::Property>(
            ir::PropertyKind::INIT, ctx->AllocNode<ir::Identifier>(fieldName, ctx->Allocator()), ident, false, false);
        property->SetRange(ident->Range());
        property->Key()->SetRange(ident->Range());
        property->SetParent(literal);
        literal->Properties().push_back(property);
    }
}

static void TransformMethodBody(public_lib::Context *ctx, ir::AstNode *const body, checker::Type *const objectType,
                                varbinder::FunctionScope const *const functionScope,
                                std::vector<CapturedVariable> &capturedVariables)
{
    ES2PANDA_ASSERT(body != nullptr && functionScope != nullptr);

    body->TransformChildrenRecursively(
        [=, &capturedVariables](ir::AstNode *node) {
            // Cast `this` expression to original literal type (otherwise it will refer to the newly generated class)
            if (node->IsThisExpression()) {
                return TransformThisExpression(ctx, node->AsThisExpression(), objectType);
            }

            // Process captured variables.
            if (node->IsIdentifier() && node->Variable() != nullptr && node->AsIdentifier()->IsReference()) {
                return TransformIdentifier(ctx, node->AsIdentifier(), functionScope, capturedVariables);
            }

            return node;
        });
}

static void AddMethodsFromLiteral(public_lib::Context *ctx, ArenaVector<ir::AstNode *> &classBody,
                                  ir::ObjectExpression *const objectExpr)
{
    auto *checker = ctx->GetChecker();
    auto *allocator = ctx->Allocator();

    std::vector<CapturedVariable> capturedVariables {};
    auto &properties = objectExpr->Properties();

    auto it = properties.begin();
    while (it != properties.end()) {
        ES2PANDA_ASSERT((*it)->IsProperty());
        auto *const property = (*it)->AsProperty();
        auto *const value = property->Value();
        if (!value->IsArrowFunctionExpression() || property->TsType() == nullptr ||
            !property->TsType()->IsMethodType()) {
            ++it;
        } else {
            auto *const key = property->Key();
            ES2PANDA_ASSERT(key->IsIdentifier());

            ir::ScriptFunction *function = value->AsArrowFunctionExpression()->Function();
            varbinder::FunctionScope const *const scope = function->Scope();

            function = function->Clone(allocator, nullptr);
            function->ClearFlag(ir::ScriptFunctionFlags::ARROW);
            function->AddModifiers(ir::ModifierFlags::PUBLIC);

            auto *const ident = key->AsIdentifier()->Clone(allocator, function);
            function->SetIdent(ident);

            TransformMethodBody(ctx, function->Body(), objectExpr->TsType(), scope, capturedVariables);

            auto *const funcExpr = checker->AllocNode<ir::FunctionExpression>(function);
            funcExpr->SetRange(function->Range());

            auto *const method = checker->AllocNode<ir::MethodDefinition>(
                ir::MethodDefinitionKind::METHOD, ident->Clone(allocator, nullptr), funcExpr,
                ir::ModifierFlags::PUBLIC | ir::ModifierFlags::OVERRIDE, allocator, false);
            method->SetRange((*it)->Range());

            compiler::ClearTypesVariablesAndScopes(method);

            classBody.emplace_back(method);

            it = properties.erase(it);
        }
    }

    // Add auxiliary class fields for captured variables and initialize them in literal object
    AddCapturedVariables(ctx, classBody, objectExpr, capturedVariables);
}

static void CheckImplementation(checker::Checker *checker, ir::ClassDeclaration *classDecl,
                                checker::ObjectType *templateSource)
{
    auto *classDef = classDecl->Definition();
    auto *allocator = checker->Allocator();
    // Remapping can instantiate inherited utility views of fresh parameters.
    // Validate those obligations only after normal header checking publishes
    // their bounds.
    checker::ConstraintCheckScope construction(checker);
    if (classDef->TypeParams() != nullptr) {
        // The carrier has its own ordinary generic declaration. Remap only the
        // semantic inputs supplied by its source; do not graft source binders
        // onto an already checked class or mutate its completed type arguments.
        checker::Substitution substitution;
        auto const &sourceArguments = templateSource->TypeArguments();
        auto const &parameters = classDef->TypeParams()->Params();
        ES2PANDA_ASSERT(sourceArguments.size() == parameters.size());
        for (size_t index = 0; index < parameters.size(); ++index) {
            substitution.emplace(sourceArguments[index]->AsTypeParameter()->GetOriginal(),
                                 checker->SetUpParameterType(parameters[index]));
        }
        classDef->TransformChildrenRecursively([&](ir::AstNode *node) -> ir::AstNode * {
            if (!node->IsOpaqueTypeNode()) {
                return node;
            }
            auto *input = checker::TypeResolver(checker).Resolve(node->AsOpaqueTypeNode());
            auto *replacement = checker->ProgramAllocNode<ir::OpaqueTypeNode>(
                input->Substitute(checker->Relation(), &substitution), allocator);
            replacement->SetParent(node->Parent());
            replacement->SetRange(node->Range());
            return replacement;
        });
    }
    checker->Analyzer().CheckNode(classDecl);
    construction.TryCheckConstraints();
}

static ir::ClassDeclaration *GenerateImplementation(public_lib::Context *ctx, ir::AstNode *decl,
                                                    ir::ObjectExpression *literal = nullptr)
{
    bool const isInterface = decl->IsTSInterfaceDeclaration();
    auto *origin = literal != nullptr ? static_cast<ir::AstNode *>(literal) : decl;
    auto *scope = NearestScope(origin);
    auto *checker = ctx->GetChecker();
    checker::ScopeContext checking(checker, scope);
    auto lexical = varbinder::LexicalScope<varbinder::Scope>::Enter(checker->Binder(), scope);

    auto const &range = origin->Range();
    auto *source = isInterface && literal != nullptr ? literal->TsType()->AsObjectType()
                                                      : decl->AsTyped()->TsType()->AsObjectType();
    auto *templateSource = source == source->GetOriginalBaseType() ? source : nullptr;
    auto *allocator = checker->Allocator();
    auto const original = isInterface ? decl->AsTSInterfaceDeclaration()->InternalName()
                                      : decl->AsClassDefinition()->InternalName();
    util::UString name(GenerateAnonClassName(ctx, original.Utf8(), literal != nullptr), allocator);
    auto *classId = checker->ProgramAllocNode<ir::Identifier>(name.View(), allocator);

    auto *classDef = checker->ProgramAllocNode<ir::ClassDefinition>(
        allocator, classId, ir::ClassDefinitionModifiers::CLASS_DECL, ir::ModifierFlags::NONE);

    classDef->SetAnonymousModifier();
    if (templateSource != nullptr && templateSource->GetTypeParams() != nullptr) {
        auto *parameters = templateSource->GetTypeParams()->Clone(allocator, classDef);
        ClearTypesVariablesAndScopes(parameters);
        classDef->SetTypeParams(parameters);
    }
    if (!isInterface) {
        classDef->SetSuper(checker->ProgramAllocNode<ir::OpaqueTypeNode>(source, allocator));
    } else {
        auto *implements = checker->ProgramAllocNode<ir::TSClassImplements>(
            checker->ProgramAllocNode<ir::OpaqueTypeNode>(source, allocator));
        implements->SetParent(classDef);
        classDef->EmplaceImplements(implements);

        auto *id = checker->ProgramAllocNode<ir::Identifier>(Signatures::INTERFACE_OBJ_LITERAL, allocator);
        id->SetAnnotationUsage();
        auto *annotation = checker->ProgramAllocNode<ir::AnnotationUsage>(id, allocator);
        annotation->AddModifiers(ir::ModifierFlags::ANNOTATION_USAGE);
        annotation->SetParent(classDef);
        id->SetParent(annotation);
        classDef->EmplaceAnnotation(annotation);
        SetSourceRangesRecursively(annotation, range);
    }
    auto *classDecl = checker->ProgramAllocNode<ir::ClassDeclaration>(classDef, allocator);
    classDecl->SetRange(range);
    classDef->SetRange(range);
    classDef->SetOriginalNode(literal);

    auto *const varBinder = checker->Binder();
    auto *const program = varBinder->Program();

    program->Ast()->AddStatement(classDecl);
    classDecl->SetParent(program->Ast());

    ArenaVector<ir::AstNode *> classBody(allocator->Adapter());
    ReadonlyFields readonlyFields;
    if (isInterface) {
        FillAnonClassBody(ctx, classBody, source, readonlyFields);
    }
    if (literal != nullptr) {
        AddMethodsFromLiteral(ctx, classBody, literal);
    }
    classBody.emplace_back(CreateAnonClassImplCtor(ctx, readonlyFields));

    classDef->AddProperties(std::move(classBody));

    compiler::ScopesInitPhase::RunExternalNode(classDecl, varBinder);
    varBinder->ResolveReference(classDecl);

    CheckImplementation(checker, classDecl, templateSource);
    RefineSourceRanges(classDecl);
    if (!checker->IsAnyError()) {
        // Generated members enter the same body builder after their own check.
        for (auto *node : classDecl->Definition()->Body()) {
            if (node->IsMethodDefinition()) {
                auto *method = node->AsMethodDefinition();
                BuildTypedBody(ctx, method->Function());
                for (auto *overload : method->Overloads()) {
                    BuildTypedBody(ctx, overload->Function());
                }
            }
        }
    }
    return classDecl;
}

static checker::Type *ProcessDeclNode(public_lib::Context *ctx, checker::ObjectType *targetType,
                                      ir::ObjectExpression *objExpr)
{
    auto *checker = ctx->GetChecker();
    auto *declNode = targetType->GetDeclNode();

    if (objExpr->HasMethodDefinition()) {
        auto *type = GenerateImplementation(ctx, declNode, objExpr)->Definition()->TsType();
        return type->IsObjectType() ? type : checker->GlobalTypeError();
    }
    if (declNode->IsTSInterfaceDeclaration()) {
        auto *interface = declNode->AsTSInterfaceDeclaration();
        // Only a literal with its own methods has a use-site implementation.
        // The shared field implementation belongs to the interface's module.
        if (auto *implementation = interface->GetAnonClass()) {
            return implementation->Definition()->TsType();
        }
        checker->LogError(diagnostic::INTERFACE_WITH_METHOD, {}, interface->Start());
        return checker->GlobalTypeError();
    }

    auto *classDef = declNode->AsClassDefinition();
    ES2PANDA_ASSERT(classDef->HasAnyModifier(ir::ModifierFlags::ABSTRACT));

    if (classDef->GetAnonClass() == nullptr) {
        for (auto it : classDef->Body()) {
            if (!it->IsMethodDefinition() || !it->AsMethodDefinition()->HasAnyModifier(ir::ModifierFlags::ABSTRACT)) {
                continue;
            }

            ES2PANDA_ASSERT(it->AsMethodDefinition()->Id());
            checker->LogError(diagnostic::ABSTRACT_METH_IN_ABSTRACT_CLASS, {it->AsMethodDefinition()->Id()->Name()},
                              objExpr->Start());
            return checker->GlobalTypeError();
        }
        ES2PANDA_UNREACHABLE();
    }
    return classDef->GetAnonClass()->Definition()->TsType();
}

static void HandleInterfaceLowering(public_lib::Context *ctx, ir::ObjectExpression *objExpr)
{
    auto *checker = ctx->GetChecker();
    auto *targetType = objExpr->TsType()->AsObjectType();

    checker::Type *resultType = ProcessDeclNode(ctx, targetType, objExpr);

    if (resultType->IsTypeError()) {
        objExpr->SetTsType(resultType);
        return;
    }

    if (!resultType->AsObjectType()->TypeArguments().empty()) {
        ArenaVector<checker::Type *> typeArgTypes(targetType->TypeArguments());
        resultType =
            checker::InstantiateType(checker, resultType->AsObjectType(), std::move(typeArgTypes), objExpr->Start());
    }

    auto *implementation = resultType->AsObjectType();
    auto const &constructors = implementation->ConstructSignatures(checker);
    ES2PANDA_ASSERT(constructors.size() == 1U);
    objExpr->SetConstructorSignature(constructors.front());
    // Each literal has its own selected target. In particular, different
    // elements of a union array can implement different interfaces.
    std::unordered_map<util::StringView, size_t> parameters;
    for (auto *parameter : constructors.front()->Params()) {
        parameters.emplace(parameter->Declaration()->Name(), parameters.size());
    }
    for (auto *element : objExpr->Properties()) {
        // An inherited class member already has a checked assignment target.
        // Only the generated implementation's own members need binding here.
        if (!std::holds_alternative<std::monostate>(element->AsProperty()->InitTarget())) {
            continue;
        }
        auto *key = element->AsProperty()->Key();
        auto name = key->IsIdentifier() ? key->AsIdentifier()->Name() : key->AsStringLiteral()->Str();
        if (auto it = parameters.find(name); it != parameters.end()) {
            element->AsProperty()->SetInitTarget(it->second);
            continue;
        }
        auto *field = implementation->GetProperty(checker, name, checker::PropertySearchFlags::SEARCH_INSTANCE_FIELD |
                                                                 checker::PropertySearchFlags::SEARCH_IN_BASE);
        if (field == nullptr) {
            checker->LogError(diagnostic::UNDEFINED_PROPERTY, {implementation->Name(), name}, key->Start());
            continue;
        }
        if (key->IsIdentifier() && key->Variable() == nullptr) {
            key->SetVariable(field);
            key->SetTsType(field->TsType());
            element->SetTsType(field->TsType());
        }
        element->AsProperty()->SetInitTarget(field);
    }
    objExpr->SetTsType(resultType);
}

static bool CheckAbstractClassShouldGenerateAnonClass(checker::Checker *checker, ir::ClassDefinition *classDef)
{
    auto constructorSigs = classDef->TsType()->AsObjectType()->ConstructSignatures(checker);
    if (auto res = std::find_if(constructorSigs.cbegin(), constructorSigs.cend(),
                                [](checker::Signature const *sig) -> bool { return sig->MinArgCount() == 0; });
        res == constructorSigs.cend()) {
        return false;
    }
    // This lowering runs after overriding validation. A declaration with no own
    // abstract methods may still inherit an unimplemented contract; the checked
    // worklist includes those contracts and removes methods already implemented.
    // Only a field-only carrier can be generated here. Object literals supplying
    // methods use the per-expression implementation path instead.
    // Retained opaque types may outlive a recheck cache. Request completed
    // validation, rather than assuming a parent worklist was already populated.
    return checker->ValidateOverriding(classDef->TsType()->AsObjectType(), classDef->Start()).empty();
}

static void PrepareObjectLiteralClasses(public_lib::Context *ctx)
{
    // Exports need a class for clients compiled separately. For imported types the
    // checked literal already identifies its declaration, including through aliases.
    std::unordered_set<ir::AstNode *> seen;
    std::vector<ir::AstNode *> declarations;
    auto requireClass = [&](ir::AstNode *declaration) {
        if (seen.insert(declaration).second) {
            declarations.push_back(declaration);
        }
    };
    ProgramsToBeEmittedSelector::Apply(ctx, [&](parser::Program *program) {
        program->Ast()->IterateRecursivelyPostorder([&](ir::AstNode *node) {
            if (NeedsObjectLiteralClass(node)) {
                requireClass(node->AsObjectExpression()->TsType()->AsObjectType()->GetDeclNode());
            } else if (node->IsTSInterfaceDeclaration() ||
                       (node->IsClassDefinition() && node->HasAnyModifier(ir::ModifierFlags::ABSTRACT))) {
                if (ir::IsExported(node) || ir::IsDefaultExported(node)) {
                    requireClass(node);
                }
            }
        });
    });

    auto *checker = ctx->GetChecker();
    auto *binder = checker->Binder();
    for (auto *node : declarations) {
        auto *root = ir::TopStatement(node);
        if (!root->IsModule()) {
            continue;
        }
        auto *owner = root->AsModule()->Program();
        if (owner->IsASTLowered()) {
            continue;
        }
        varbinder::GlobalScopeContext global(binder, owner);
        // The literal can retain an applied type while a lazy dependency's
        // declaration still needs checking. Complete it in its own scope.
        if (node->IsTSInterfaceDeclaration() &&
            CheckInterfaceShouldGenerateAnonClass(checker, node->AsTSInterfaceDeclaration())) {
            node->AsTSInterfaceDeclaration()->SetAnonClass(GenerateImplementation(ctx, node));
        } else if (node->IsClassDefinition() && node->AsTyped()->TsType() != nullptr &&
                   CheckAbstractClassShouldGenerateAnonClass(checker, node->AsClassDefinition())) {
            node->AsClassDefinition()->SetAnonClass(GenerateImplementation(ctx, node));
        }
    }
}

bool InterfaceObjectLiteralLowering::Perform()
{
    auto *ctx = Context();
    if (!methodOnly_) {
        PrepareObjectLiteralClasses(ctx);
    }

    return ProgramsToBeEmittedSelector::Apply(ctx, [ctx, this](parser::Program *program) {
        auto *binder = ctx->GetChecker()->Binder();
        varbinder::GlobalScopeContext global(binder, program);
        program->Ast()->IterateRecursivelyPostorder([ctx, this](ir::AstNode *node) {
            if (NeedsObjectLiteralClass(node) && (!methodOnly_ || node->AsObjectExpression()->HasMethodDefinition())) {
                HandleInterfaceLowering(ctx, node->AsObjectExpression());
            }
        });
    });
}

}  // namespace ark::es2panda::compiler
