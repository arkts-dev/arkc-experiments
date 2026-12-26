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
#include "compiler/lowering/ets/boxingForLocals.h"
#include "compiler/lowering/ets/fieldAccessorConstruction.h"
#include "compiler/lowering/scopesInit/scopesInitPhase.h"
#include "compiler/lowering/util.h"
#include "compiler/tir/build.h"
#include "compiler/tir/transform.h"
#include "compiler/tir/value.h"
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
#include "ir/base/spreadElement.h"
#include "ir/ets/module.h"
#include "ir/ets/parameterExpression.h"
#include "ir/expression.h"
#include "ir/expressions/arrowFunctionExpression.h"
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
#include <utility>
#include <variant>
#include <vector>

namespace ark::es2panda::compiler {

static constexpr std::string_view OBJECT_LITERAL_SUFFIX = "$ObjectLiteral";

using ReadonlyFields = std::vector<ir::ClassProperty *>;
using LiteralTypeParameters = std::vector<std::pair<ir::TSTypeParameter *, checker::Type *>>;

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
    }
    if (ifaceMethod->HasAnyModifier(ir::ModifierFlags::OPTIONAL)) {
        flags |= ir::ModifierFlags::OPTIONAL;
    }
    auto *id = ctx->AllocNode<ir::Identifier>(name, ctx->Allocator());
    auto *annotation = ctx->AllocNode<ir::OpaqueTypeNode>(fieldType, ctx->Allocator());
    auto *field = ctx->AllocNode<ir::ClassProperty>(id, nullptr, annotation, flags, ctx->Allocator(), false);
    classBody.emplace_back(field);
    if (field->HasAnyModifier(ir::ModifierFlags::READONLY)) {
        readonlyFields.push_back(field);
    }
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

// Only declarations enter class binding. The executable input stays attached to
// its checked arrow, including references to locals and selected call targets.
using LiteralMethods = std::vector<std::pair<ir::MethodDefinition *, ir::ScriptFunction *>>;

static void AddTypedMembers(public_lib::Context *ctx, ArenaVector<ir::AstNode *> &members,
                            tir::ObjectLiteral::Methods const &inputs, ReadonlyFields &fields,
                            LiteralTypeParameters &typeParameters, LiteralMethods &methods)
{
    auto *allocator = ctx->Allocator();
    for (auto const &member : inputs.members) {
        auto *source = member.declaration;
        auto *signature = source->Signature();
        ArenaVector<ir::Expression *> params(allocator->Adapter());
        for (auto *slot : signature->Params()) {
            auto *id = Gensym(ctx);
            id->SetTypeAnnotation(ctx->AllocNode<ir::OpaqueTypeNode>(slot->TsType(), allocator));
            params.push_back(
                ctx->AllocNode<ir::ParameterExpression>(id, params.size() >= signature->MinArgCount(), allocator));
        }
        if (signature->HasRestParameter()) {
            auto *rest = ctx->AllocNode<ir::SpreadElement>(ir::AstNodeType::REST_ELEMENT, allocator, Gensym(ctx));
            rest->SetTypeAnnotation(ctx->AllocNode<ir::OpaqueTypeNode>(signature->RestVar()->TsType(), allocator));
            params.push_back(ctx->AllocNode<ir::ParameterExpression>(rest, false, allocator));
        }
        auto *types = source->TypeParams() == nullptr ? nullptr : source->TypeParams()->Clone(allocator, nullptr);
        if (types != nullptr) {
            ClearTypesVariablesAndScopes(types);
            ES2PANDA_ASSERT(types->Params().size() == signature->TypeParams().size());
            for (size_t i = 0; i < types->Params().size(); ++i) {
                typeParameters.emplace_back(types->Params()[i], signature->TypeParams()[i]);
            }
        }
        auto *result = ctx->AllocNode<ir::OpaqueTypeNode>(signature->ReturnType(), allocator);
        auto *block = ctx->AllocNode<ir::BlockStatement>(allocator, ArenaVector<ir::Statement *>(allocator->Adapter()));
        auto *function = ctx->AllocNode<ir::ScriptFunction>(
            allocator,
            ir::ScriptFunction::ScriptFunctionData {block, ir::FunctionSignature(types, std::move(params), result),
                                                    ir::ScriptFunctionFlags::METHOD, ir::ModifierFlags::PUBLIC});
        auto *id = ctx->AllocNode<ir::Identifier>(member.name, allocator);
        function->SetIdent(id);
        auto *method = ctx->AllocNode<ir::MethodDefinition>(
            ir::MethodDefinitionKind::METHOD, id->Clone(allocator, nullptr),
            ctx->AllocNode<ir::FunctionExpression>(function), ir::ModifierFlags::PUBLIC | ir::ModifierFlags::OVERRIDE,
            allocator, false);
        function->SetOriginalNode(source);
        if (signature->Kind() != nullptr) {
            ctx->declaredCallableKinds.emplace(function, signature->Kind());
        }
        SetSourceRangesRecursively(method, source->Range());
        members.push_back(method);
        methods.emplace_back(method, source);
    }
    for (auto const &capture : inputs.captures) {
        auto *name = ctx->AllocNode<ir::Identifier>(capture.name, allocator);
        auto *type = ctx->AllocNode<ir::OpaqueTypeNode>(capture.storage->TsType(), allocator);
        auto *field = ctx->AllocNode<ir::ClassProperty>(
            name, nullptr, type, ir::ModifierFlags::PUBLIC | ir::ModifierFlags::READONLY, allocator, false);
        SetSourceRangesRecursively(field, inputs.syntax->Range());
        fields.push_back(field);
        members.push_back(field);
    }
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

static bool BuildLiteralMethod(public_lib::Context *ctx, ir::MethodDefinition *method, ir::ScriptFunction *source,
                               tir::ObjectLiteral::Methods const &inputs)
{
    auto *function = method->Function();
    auto *allocator = ctx->Allocator();
    tir::Block code {function->Scope(), ArenaVector<tir::Statement>(allocator->Adapter())};
    auto const &slots = function->Scope()->ParamScope()->Params();
    auto *self = LexicalReceiver(function);
    if (self == nullptr || slots.empty()) {
        return false;
    }
    LiftedInputs lifted {{slots.data() + 1, slots.size() - 1}, self, {}};
    lifted.captures.emplace(self, LocalBinding {self});
    tir::ValueBuilder values(ctx, source);
    auto *receiver = values.CreateRead(self);
    auto *owner = function->Signature()->Owner();
    auto *transforms = ctx->bodyTransforms.get();
    bool const inherited = transforms != nullptr && transforms->capturesInputs.count(source) != 0;
    std::vector<varbinder::LocalVariable *> leading;
    for (auto const &capture : inputs.captures) {
        if (capture.source == nullptr && !inherited) {
            continue;
        }
        auto *field =
            owner->GetProperty(ctx->GetChecker(), capture.name, checker::PropertySearchFlags::SEARCH_INSTANCE_FIELD);
        if (field == nullptr) {
            return false;
        }
        auto *load = values.CreateFieldRead({receiver, field});
        auto *local = values.Bind(code, load);
        if (capture.source == nullptr) {
            leading.push_back(local);
        } else {
            lifted.captures.emplace(capture.source, LocalBinding {local, capture.getter, capture.setter});
        }
    }
    FunctionBody::Transform transform;
    if (transforms != nullptr) {
        if (auto it = transforms->bodies.find(source); it != transforms->bodies.end()) {
            transform = it->second;
        }
        if (function->Signature()->Kind() != nullptr) {
            auto *layout = CreateEntryLayout(ctx, function, *transforms);
            if (layout == nullptr || inherited) {
                return false;
            }
            ctx->entryLayouts.emplace(function, layout);
            leading.assign(layout->leading.begin(), layout->leading.end());
        }
    }
    PlannedCalls calls;
    calls.locals = AnalyzeLocals(source, transforms);
    if (!BuildAdaptedBody(ctx, source, code, calls, {leading.data(), leading.size()}, transform, &lifted) ||
        !calls.InstallClosures(ctx, ctx->entryLayouts)) {
        return false;
    }
    tir::InstallBody(ctx, function, std::move(code));
    return true;
}

static void BuildImplementationMember(public_lib::Context *ctx, ir::MethodDefinition *method,
                                      tir::ObjectLiteral const *inputs)
{
    auto *function = method->Function();
    if (!function->IsGetterOrSetter()) {
        if (inputs == nullptr) {
            BuildTypedBody(ctx, function);
        }
        return;
    }
    // Binding may group overloads. Each accessor still identifies its own field.
    auto *origin = method->OriginalNode();
    auto *field = origin != nullptr && origin->IsClassProperty() ? origin->AsClassProperty() : nullptr;
    if (field == nullptr || !BuildFieldAccessorBody(ctx, function, field)) {
        ctx->GetChecker()->LogError(diagnostic::POSTCOND_FAILED, {"object accessor body"}, method->Start());
    }
}

static ir::ClassDeclaration *GenerateImplementation(public_lib::Context *ctx, ir::AstNode *decl,
                                                    ir::ObjectExpression *literal = nullptr,
                                                    tir::ObjectLiteral const *inputs = nullptr)
{
    bool const isInterface = decl->IsTSInterfaceDeclaration();
    auto *origin = literal != nullptr ? static_cast<ir::AstNode *>(literal) : decl;
    auto *scope = inputs == nullptr ? NearestScope(origin) : inputs->methods->scope;
    auto *checker = ctx->GetChecker();
    checker::ScopeContext checking(checker, scope);
    auto lexical = varbinder::LexicalScope<varbinder::Scope>::Enter(checker->Binder(), scope);

    auto const &range = origin->Range();
    // An imported interface can have an applied literal view before its
    // declaration is materialized in this compilation.
    checker::ObjectType *source;
    if (!isInterface || literal == nullptr) {
        source = decl->AsTyped()->TsType()->AsObjectType();
    } else if (inputs != nullptr) {
        source = const_cast<checker::ObjectType *>(inputs->type);
    } else {
        source = literal->TsType()->AsObjectType();
    }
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
    LiteralTypeParameters typeParameters;
    LiteralMethods methods;
    if (inputs != nullptr) {
        AddTypedMembers(ctx, classBody, *inputs->methods, readonlyFields, typeParameters, methods);
    } else if (literal != nullptr) {
        AddMethodsFromLiteral(ctx, classBody, literal);
    }
    auto *constructor = CreateFieldConstructor(checker, readonlyFields);
    classBody.emplace_back(constructor);

    classDef->AddProperties(std::move(classBody));

    compiler::ScopesInitPhase::RunExternalNode(classDecl, varBinder);
    varBinder->ResolveReference(classDecl);

    // The physical method and the checked arrow are one declaration.
    // Its opaque signature and typed body both use the arrow's type parameters.
    for (auto [parameter, type] : typeParameters) {
        parameter->Name()->Variable()->SetTsType(type);
    }
    CheckImplementation(checker, classDecl, templateSource);
    RefineSourceRanges(classDecl);
    if (checker->IsAnyError() || !ctx->ShouldEmit(constructor->Function())) {
        return classDecl;
    }
    if (!BuildFieldConstructorBody(ctx, constructor->Function(), readonlyFields)) {
        checker->LogError(diagnostic::POSTCOND_FAILED, {"object constructor body"}, classDef->Start());
        return classDecl;
    }
    for (auto *node : classDef->Body()) {
        if (node == constructor || !node->IsMethodDefinition()) {
            continue;
        }
        auto *method = node->AsMethodDefinition();
        BuildImplementationMember(ctx, method, inputs);
        for (auto *overload : method->Overloads()) {
            BuildImplementationMember(ctx, overload, inputs);
        }
    }
    for (auto [method, sourceMethod] : methods) {
        if (!BuildLiteralMethod(ctx, method, sourceMethod, *inputs->methods)) {
            checker->LogError(diagnostic::POSTCOND_FAILED, {"object method body"}, method->Start());
        }
    }
    return classDecl;
}

static checker::Type *SharedImplementation(checker::Checker *checker, checker::ObjectType const *target,
                                           ir::AstNode const *origin)
{
    auto *declNode = target->GetDeclNode();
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
                              origin->Start());
            return checker->GlobalTypeError();
        }
        ES2PANDA_UNREACHABLE();
    }
    return classDef->GetAnonClass()->Definition()->TsType();
}

static checker::Type *LiteralImplementation(checker::Checker *checker, checker::ObjectType const *target,
                                            ir::AstNode const *origin)
{
    auto *type = SharedImplementation(checker, target, origin);
    if (type->IsTypeError() || type->AsObjectType()->TypeArguments().empty()) {
        return type;
    }
    return checker::InstantiateType(checker, type->AsObjectType(),
                                    ArenaVector<checker::Type *>(target->TypeArguments()), origin->Start());
}

struct LiteralLayout {
    checker::ObjectType *type;
    checker::Signature const *constructor;
    std::unordered_map<util::StringView, size_t> parameters;

    LiteralLayout(checker::Checker *checker, checker::ObjectType *implementation) : type(implementation)
    {
        auto const &constructors = type->ConstructSignatures(checker);
        ES2PANDA_ASSERT(constructors.size() == 1U);
        constructor = constructors.front();
        for (auto *parameter : constructor->Params()) {
            parameters.emplace(parameter->Declaration()->Name(), parameters.size());
        }
    }

    varbinder::LocalVariable *Field(checker::Checker *checker, util::StringView name, ir::AstNode const *origin) const
    {
        auto *field = type->GetProperty(checker, name,
                                        checker::PropertySearchFlags::SEARCH_INSTANCE_FIELD |
                                            checker::PropertySearchFlags::SEARCH_IN_BASE);
        if (field == nullptr) {
            checker->LogError(diagnostic::UNDEFINED_PROPERTY, {type->Name(), name}, origin->Start());
        }
        return field;
    }
};

static void HandleInterfaceLowering(public_lib::Context *ctx, ir::ObjectExpression *objExpr)
{
    auto *checker = ctx->GetChecker();
    auto *target = objExpr->TsType()->AsObjectType();
    auto *resultType = objExpr->HasMethodDefinition()
                           ? GenerateImplementation(ctx, target->GetDeclNode(), objExpr)->Definition()->TsType()
                           : LiteralImplementation(checker, target, objExpr);
    objExpr->SetTsType(resultType);
    if (resultType->IsTypeError()) {
        return;
    }
    LiteralLayout layout(checker, resultType->AsObjectType());
    objExpr->SetConstructorSignature(layout.constructor);
    for (auto *element : objExpr->Properties()) {
        // An inherited class member already has a checked assignment target.
        // Only the generated implementation's own members need binding here.
        if (!std::holds_alternative<std::monostate>(element->AsProperty()->InitTarget())) {
            continue;
        }
        auto *key = element->AsProperty()->Key();
        auto name = key->IsIdentifier() ? key->AsIdentifier()->Name() : key->AsStringLiteral()->Str();
        if (auto it = layout.parameters.find(name); it != layout.parameters.end()) {
            element->AsProperty()->SetInitTarget(it->second);
            continue;
        }
        auto *field = layout.Field(checker, name, key);
        if (field == nullptr) {
            continue;
        }
        if (key->IsIdentifier() && key->Variable() == nullptr) {
            key->SetVariable(field);
            key->SetTsType(field->TsType());
            element->SetTsType(field->TsType());
        }
        element->AsProperty()->SetInitTarget(field);
    }
}

static void LowerObjectLiteral(public_lib::Context *ctx, tir::Value const *value, checker::Type *type)
{
    auto const &literal = value->As<tir::ObjectLiteral>();
    if (type->IsTypeError()) {
        return;
    }
    auto *checker = ctx->GetChecker();
    LiteralLayout layout(checker, type->AsObjectType());
    auto *allocator = ctx->Allocator();
    tir::Value const *receiver = nullptr;
    ArenaVector<tir::Value const *> arguments(layout.constructor->ArgCount(), nullptr, allocator->Adapter());
    tir::Sequence sequence {allocator};
    auto &steps = sequence.code.statements;
    tir::ValueBuilder values(ctx, value->origin);
    if (literal.methods != nullptr) {
        for (auto const &capture : literal.methods->captures) {
            arguments[layout.parameters.at(capture.name)] = values.CreateRead(capture.storage);
        }
    }

    // Readonly inputs occupy ABI slots in declaration order. Mutable stores
    // follow the constructor. Save inputs once if that would reorder effects.
    auto position = [&](auto const &property) {
        auto it = layout.parameters.find(property.name);
        return it == layout.parameters.end() ? arguments.size() : it->second;
    };
    auto const &properties = literal.properties;
    bool const ordered = std::is_sorted(properties.begin(), properties.end(),
                                        [&](auto const &a, auto const &b) { return position(a) < position(b); });
    ArenaVector<tir::Value const *> saved(allocator->Adapter());
    if (!ordered) {
        for (auto const &property : properties) {
            saved.push_back(tir::ValueBuilder(ctx, property.origin).CreateTemporary(sequence.code, property.input));
        }
    }
    auto const construction = steps.size();
    for (size_t i = 0; i < properties.size(); ++i) {
        auto const &property = properties[i];
        auto *input = ordered ? property.input : saved[i];
        if (auto it = layout.parameters.find(property.name); it != layout.parameters.end()) {
            arguments[it->second] = input;
            continue;
        }
        if (receiver == nullptr) {
            auto *slot = tir::NewLocal(ctx, literal.scope, type);
            receiver = values.CreateRead(slot);
            steps.emplace_back(tir::Evaluate {nullptr, slot});
        }
        // An abstract base may supply a concrete field or an inherited setter.
        if (auto *setter = std::get_if<checker::Signature const *>(&property.target)) {
            auto *call = tir::ValueBuilder(ctx, property.origin).CreateVirtualCall(*setter, receiver, {&input, 1});
            if (call == nullptr) {
                checker->LogError(diagnostic::POSTCOND_FAILED, {"object initializer"}, property.origin->Start());
                return;
            }
            steps.emplace_back(tir::Evaluate {call});
            continue;
        }
        auto *binding = std::get_if<varbinder::LocalVariable const *>(&property.target);
        auto *field = binding == nullptr ? layout.Field(checker, property.name, property.origin) : *binding;
        if (field == nullptr) {
            return;
        }
        auto *view = binding == nullptr ? field->TsType() : property.view;
        steps.emplace_back(tir::Evaluate {input, tir::Field {receiver, field, view}});
    }
    for (auto &argument : arguments) {
        if (argument == nullptr) {
            argument = values.CreateUndefined();
        }
    }
    tir::CallSite site {tir::CallSite::Kind::CONSTRUCT, value->origin, type, layout.constructor};
    auto *call = values.CreateCall(site, std::move(arguments));
    if (steps.empty()) {
        tir::ResolveAllocation(ctx, *value, call);
        return;
    }
    if (receiver != nullptr) {
        std::get<tir::Evaluate>(steps[construction]).value = call;
    }
    sequence.result = receiver == nullptr ? call : receiver;
    tir::ResolveAllocation(ctx, *value, values.CreateSequence(std::move(sequence)));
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
            if (!ctx->config->options->IsStacklessCoros() && NeedsObjectLiteralClass(node)) {
                requireClass(node->AsObjectExpression()->TsType()->AsObjectType()->GetDeclNode());
            } else if (node->IsTSInterfaceDeclaration() ||
                       (node->IsClassDefinition() && node->HasAnyModifier(ir::ModifierFlags::ABSTRACT))) {
                if (ir::IsExported(node) || ir::IsDefaultExported(node)) {
                    requireClass(node);
                }
            }
        });
    });

    std::vector<tir::Value const *> literals;
    // A literal method may itself contain literals. Installing its typed body
    // appends a scope, so walk the growing list without retaining an iterator.
    auto const &scopes = ctx->parserProgram->Binder()->FunctionScopes();
    for (size_t i = 0; i < scopes.size(); ++i) {
        auto *scope = scopes[i];
        auto it = ctx->bodies.find(scope->Node()->AsScriptFunction());
        if (it == ctx->bodies.end()) {
            continue;
        }
        auto *head = it->second->code.objectLiterals;
        while (head != nullptr) {
            auto *value = head;
            auto const &literal = value->As<tir::ObjectLiteral>();
            head = literal.next;
            if (literal.methods == nullptr) {
                requireClass(literal.type->GetDeclNode());
                literals.push_back(value);
                continue;
            }
            varbinder::GlobalScopeContext global(ctx->GetChecker()->Binder(), scope->DeclaringProgram());
            auto *decl = GenerateImplementation(ctx, literal.type->GetDeclNode(),
                                                const_cast<ir::ObjectExpression *>(literal.methods->syntax), &literal);
            if (!ctx->GetChecker()->IsAnyError()) {
                LowerObjectLiteral(ctx, value, decl->Definition()->TsType());
            }
        }
    }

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
    for (auto *literal : literals) {
        auto *type = literal->As<tir::ObjectLiteral>().type;
        LowerObjectLiteral(ctx, literal, LiteralImplementation(checker, type, literal->origin));
    }
}

bool InterfaceObjectLiteralLowering::Perform()
{
    auto *ctx = Context();
    if (!methodOnly_) {
        PrepareObjectLiteralClasses(ctx);
        if (Options()->IsStacklessCoros()) {
            return !ctx->GetChecker()->IsAnyError();
        }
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
