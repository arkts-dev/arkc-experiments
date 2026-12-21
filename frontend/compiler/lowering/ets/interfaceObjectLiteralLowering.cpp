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
#include "compiler/lowering/scopesInit/scopesInitPhase.h"
#include "compiler/lowering/util.h"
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

#include <functional>
#include <unordered_map>
#include <unordered_set>
#include <variant>
#include <vector>

namespace ark::es2panda::compiler {

using ClassBuilder = std::function<void(ArenaVector<ir::AstNode *> &)>;

static ir::ClassDeclaration *BuildClass(checker::Checker *checker, util::StringView name, const ClassBuilder &builder,
                                        checker::Type *interfaceType, checker::Type *superType,
                                        checker::ObjectType *templateSource, lexer::SourceRange const &range,
                                        ir::ObjectExpression *literal)
{
    auto *allocator = checker->Allocator();
    auto *classId = checker->ProgramAllocNode<ir::Identifier>(name, allocator);

    auto *classDef = checker->ProgramAllocNode<ir::ClassDefinition>(
        allocator, classId, ir::ClassDefinitionModifiers::CLASS_DECL, ir::ModifierFlags::NONE);

    classDef->SetAnonymousModifier();
    if (templateSource != nullptr && templateSource->GetTypeParams() != nullptr) {
        auto *parameters = templateSource->GetTypeParams()->Clone(allocator, classDef);
        ClearTypesVariablesAndScopes(parameters);
        classDef->SetTypeParams(parameters);
    }
    if (superType != nullptr) {
        classDef->SetSuper(checker->ProgramAllocNode<ir::OpaqueTypeNode>(superType, allocator));
    }
    if (interfaceType != nullptr) {
        auto *implements = checker->ProgramAllocNode<ir::TSClassImplements>(
            checker->ProgramAllocNode<ir::OpaqueTypeNode>(interfaceType, allocator));
        implements->SetParent(classDef);
        classDef->EmplaceImplements(implements);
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
    builder(classBody);

    classDef->AddProperties(std::move(classBody));

    compiler::ScopesInitPhase::RunExternalNode(classDecl, varBinder);
    varBinder->ResolveReference(classDecl);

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

    return classDecl;
}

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

static ir::MethodDefinition *CreateAnonClassFieldGetterSetter(public_lib::Context *ctx,
                                                              ir::MethodDefinition *ifaceMethod,
                                                              checker::Type *fieldType, bool isSetter,
                                                              util::StringView anonClassFieldName)
{
    auto *const parser = ctx->parser;
    // Field type annotation
    ES2PANDA_ASSERT(ifaceMethod->Function());
    ES2PANDA_ASSERT(fieldType != nullptr);

    std::stringstream sourceCode;

    if (isSetter) {
        // Setter body: this.<fieldName> = <callParam>;
        sourceCode << "public set @@I1 (anonParam:@@T2){" << std::endl;
        sourceCode << "this.@@I3 = anonParam" << std::endl;
        sourceCode << "}" << std::endl;
        ES2PANDA_ASSERT(ifaceMethod->Id());
        return parser
            ->CreateFormattedClassMethodDefinition(sourceCode.str(), ifaceMethod->Id()->Name(), fieldType,
                                                   anonClassFieldName)
            ->AsMethodDefinition();
    }

    // Getter body: return this.<fieldName>;
    sourceCode << "public get @@I1():@@T2{" << std::endl;
    sourceCode << "return this.@@I3" << std::endl;
    sourceCode << "}" << std::endl;

    return parser
        ->CreateFormattedClassMethodDefinition(sourceCode.str(), ifaceMethod->Id()->Name(), fieldType,
                                               anonClassFieldName)
        ->AsMethodDefinition();
}

static void AddAnonClassFieldAndAccessors(public_lib::Context *ctx, ArenaVector<ir::AstNode *> &classBody,
                                          ReadonlyFields &readonlyFields, ir::MethodDefinition *ifaceMethod,
                                          ir::MethodDefinition *copyIfaceMethod)
{
    bool isSetter = copyIfaceMethod->Function()->IsSetter();
    auto *fieldType = isSetter ? copyIfaceMethod->Function()->Signature()->Params()[0]->TsType()
                               : copyIfaceMethod->Function()->Signature()->ReturnType();

    auto name = ifaceMethod->Id()->Name();
    auto flags = ir::ModifierFlags::PUBLIC | ir::ModifierFlags::GETTER_SETTER;
    if (copyIfaceMethod->Overloads().empty() && !isSetter) {
        flags |= ir::ModifierFlags::READONLY;
        readonlyFields.emplace_back(name, fieldType);
    }
    if (copyIfaceMethod->HasAnyModifier(ir::ModifierFlags::OPTIONAL)) {
        flags |= ir::ModifierFlags::OPTIONAL;
    }
    auto *id = ctx->AllocNode<ir::Identifier>(name, ctx->Allocator());
    auto *annotation = ctx->AllocNode<ir::OpaqueTypeNode>(fieldType, ctx->Allocator());
    auto *field = ctx->AllocNode<ir::ClassProperty>(id, nullptr, annotation, flags, ctx->Allocator(), false);
    classBody.emplace_back(field);
    SetSourceRangesRecursively(field, ifaceMethod->Range());

    auto *accessor = CreateAnonClassFieldGetterSetter(ctx, copyIfaceMethod, fieldType, isSetter, name);
    accessor->SetOriginalNode(field);
    classBody.emplace_back(accessor);
    SetSourceRangesRecursively(accessor, ifaceMethod->Range());

    if (copyIfaceMethod->Overloads().size() == 1) {
        auto *anotherAccessor =
            CreateAnonClassFieldGetterSetter(ctx, copyIfaceMethod, fieldType, !isSetter, name);
        anotherAccessor->SetOriginalNode(field);
        classBody.emplace_back(anotherAccessor);
        SetSourceRangesRecursively(anotherAccessor, ifaceMethod->Range());
    }
}

static void FillClassBody(public_lib::Context *ctx, ArenaVector<ir::AstNode *> &classBody,
                          const ArenaVector<ir::AstNode *> &ifaceBody, ReadonlyFields &readonlyFields,
                          checker::ObjectType *currentType = nullptr)
{
    for (auto *it : ifaceBody) {

        ES2PANDA_ASSERT(it->IsMethodDefinition());
        auto *ifaceMethod = it->AsMethodDefinition();

        ES2PANDA_ASSERT(ifaceMethod->Function());
        if (!ifaceMethod->Function()->IsGetterOrSetter()) {
            continue;
        }

        auto iter = std::find_if(classBody.begin(), classBody.end(), [ifaceMethod](ir::AstNode *ast) -> bool {
            if (ast->IsClassProperty()) {
                return ast->AsClassProperty()->Id()->Name() == ifaceMethod->Id()->Name();
            }
            return ast->IsMethodDefinition() && ast->AsMethodDefinition()->Function()->IsGetterOrSetter() &&
                   ast->AsMethodDefinition()->Id()->Name() == ifaceMethod->Id()->Name();
        });
        if (iter != classBody.end()) {
            continue;
        }

        auto copyIfaceMethod = ifaceMethod->Clone(ctx->Allocator(), nullptr);
        copyIfaceMethod->SetRange(ifaceMethod->Range());
        copyIfaceMethod->Function()->SetSignature(ifaceMethod->Function()->Signature());

        if (currentType != nullptr) {
            auto prop = currentType->GetOwnProperty(
                ctx->GetChecker(), checker::PropertyType::INSTANCE_METHOD, ifaceMethod->Id()->Name());
            auto funcType = (prop != nullptr) ? prop->TsType() : nullptr;
            if (funcType != nullptr) {
                ES2PANDA_ASSERT(funcType->IsMethodType());
                checker::Signature const *sig = nullptr;
                for (auto *candidate : funcType->AsMethodType()->CallSignatures()) {
                    if (candidate->Function() == ifaceMethod->Function()) {
                        ES2PANDA_ASSERT(sig == nullptr);
                        sig = candidate;
                    }
                }
                ES2PANDA_ASSERT(sig != nullptr);
                copyIfaceMethod->Function()->SetSignature(sig);
            }
        }

        AddAnonClassFieldAndAccessors(ctx, classBody, readonlyFields, ifaceMethod, copyIfaceMethod);
    }
}

// CC-OFFNXT(G.FUN.01-CPP) solid logic
static void FillAnonClassBody(public_lib::Context *ctx, ArenaVector<ir::AstNode *> &classBody,
                              ir::TSInterfaceDeclaration *ifaceNode, ReadonlyFields &readonlyFields,
                              checker::ObjectType *interfaceType = nullptr)
{
    FillClassBody(ctx, classBody, ifaceNode->Body()->Body(), readonlyFields, interfaceType);
    auto *currentType = interfaceType != nullptr ? interfaceType : ifaceNode->TsType()->AsObjectType();
    for (auto *extendedIface : currentType->Interfaces()) {
        auto *const subInterfaceNode = extendedIface->GetDeclNode()->AsTSInterfaceDeclaration();
        ctx->GetChecker()->Analyzer().CheckNode(subInterfaceNode);
        FillAnonClassBody(ctx, classBody, subInterfaceNode, readonlyFields, extendedIface);
    }
}

static std::string GenerateAnonClassName(public_lib::Context *ctx, std::string_view const originalName, bool const addUniqueID = false)
{
    auto anonClassName = std::string {originalName};
    std::replace(anonClassName.begin(), anonClassName.end(), '.', '$');
    anonClassName.append(OBJECT_LITERAL_SUFFIX);
    if (addUniqueID) {
        anonClassName.append(GenNameString(ctx));
    }
    return anonClassName;
}

// Annotate synthetic class so we can determine it's origin in a runtime
// Now implemented for the anon class generated from an interface only
static void AnnotateGeneratedAnonClass(checker::Checker *checker, ir::ClassDefinition *classDef)
{
    auto *annoId = checker->ProgramAllocNode<ir::Identifier>(Signatures::INTERFACE_OBJ_LITERAL, checker->Allocator());
    annoId->SetAnnotationUsage();
    auto *annoUsage = checker->ProgramAllocNode<ir::AnnotationUsage>(annoId, checker->Allocator());
    ES2PANDA_ASSERT(annoUsage);
    annoUsage->AddModifiers(ir::ModifierFlags::ANNOTATION_USAGE);
    annoUsage->SetParent(classDef);
    annoId->SetParent(annoUsage);
    classDef->EmplaceAnnotation(annoUsage);
    RefineSourceRanges(annoUsage);
    CheckLoweredNode(checker->Binder(), checker, annoUsage);
}

static ir::ClassDeclaration *GenerateAnonClass(public_lib::Context *ctx, util::StringView const className,
                                               ir::AstNode const *const decl,
                                               const ClassBuilder &bodyBuilder,
                                               checker::Type *declTsType, varbinder::Scope *useSiteScope,
                                               ir::ObjectExpression *literal = nullptr)
{
    ES2PANDA_ASSERT(decl != nullptr && (decl->IsTSInterfaceDeclaration() || decl->IsClassDefinition()));
    auto *checker = ctx->GetChecker();

    auto scopeCtx = checker::ScopeContext(checker, useSiteScope);
    auto expressionCtx = varbinder::LexicalScope<varbinder::Scope>::Enter(checker->Binder(), useSiteScope);

    auto *source = declTsType->AsObjectType();
    auto *templateSource = source == source->GetOriginalBaseType() ? source : nullptr;
    auto *classDecl =
        BuildClass(checker, className, bodyBuilder, decl->IsTSInterfaceDeclaration() ? declTsType : nullptr,
                   decl->IsClassDefinition() ? declTsType : nullptr, templateSource,
                   literal == nullptr ? decl->Range() : literal->Range(), literal);
    RefineSourceRanges(classDecl);

    auto *classDef = classDecl->Definition();
    classDef->SetAnonymousModifier();

    if (decl->IsTSInterfaceDeclaration()) {
        AnnotateGeneratedAnonClass(checker, classDef);
    }

    return classDecl;
}

static checker::Type *GenerateAnonClassFromInterface(public_lib::Context *ctx, ir::TSInterfaceDeclaration *ifaceNode,
                                                     ir::AstNode *astNode)
{
    if (ifaceNode->GetAnonClass() != nullptr) {
        return ifaceNode->GetAnonClass()->Definition()->TsType();
    }

    auto const classBodyBuilder = [ctx, ifaceNode](ArenaVector<ir::AstNode *> &classBody) -> void {
        if (ifaceNode->TsType() == nullptr) {
            ctx->GetChecker()->Analyzer().CheckNode(ifaceNode);
        }
        ReadonlyFields readonlyFields {};
        FillAnonClassBody(ctx, classBody, ifaceNode, readonlyFields);
        classBody.emplace_back(CreateAnonClassImplCtor(ctx, readonlyFields));
    };

    auto anonClassName = util::UString(GenerateAnonClassName(ctx, ifaceNode->InternalName().Utf8()), ctx->Allocator());
    auto *classDecl =
        GenerateAnonClass(ctx, anonClassName.View(), ifaceNode, classBodyBuilder,
                          ifaceNode->AsTSInterfaceDeclaration()->TsType(), compiler::NearestScope(astNode));

    ifaceNode->SetAnonClass(classDecl);

    return classDecl->Definition()->TsType();
}

static void GenerateAnonClassFromAbstractClass(public_lib::Context *ctx, ir::ClassDefinition *abstractClassNode,
                                               ir::AstNode *astNode)
{
    if (abstractClassNode->GetAnonClass() != nullptr) {
        return;
    }

    auto classBodyBuilder = [ctx](ArenaVector<ir::AstNode *> &classBody) -> void {
        classBody.push_back(CreateAnonClassImplCtor(ctx, {}));
    };

    auto anonClassName =
        util::UString(GenerateAnonClassName(ctx, abstractClassNode->InternalName().Utf8()), ctx->Allocator());
    auto *classDecl =
        GenerateAnonClass(ctx, anonClassName.View(), abstractClassNode, classBodyBuilder,
                          abstractClassNode->AsClassDefinition()->TsType(), compiler::NearestScope(astNode));
    abstractClassNode->SetAnonClass(classDecl);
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

//==========[ Processing of object interface literals with re-defined methods => begin ]==========//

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

static checker::Type *GenerateAnonClassFromInterfaceWithMethods(public_lib::Context *ctx,
                                                                ir::TSInterfaceDeclaration *const interfaceDecl,
                                                                ir::ObjectExpression *const objectExpr)
{
    auto *checker = ctx->GetChecker();

    auto const classBodyBuilder = [=](ArenaVector<ir::AstNode *> &classBody) -> void {
        if (interfaceDecl->TsType() == nullptr) {
            checker->Analyzer().CheckNode(interfaceDecl);
        }
        ReadonlyFields readonlyFields {};
        FillAnonClassBody(ctx, classBody, interfaceDecl, readonlyFields, objectExpr->TsType()->AsObjectType());
        AddMethodsFromLiteral(ctx, classBody, objectExpr);
        classBody.emplace_back(CreateAnonClassImplCtor(ctx, readonlyFields));
    };

    auto anonClassName =
        util::UString(GenerateAnonClassName(ctx, interfaceDecl->InternalName().Utf8(), true), ctx->Allocator());
    auto *classDecl = GenerateAnonClass(ctx, anonClassName.View(), interfaceDecl, classBodyBuilder,
                                        objectExpr->AsObjectExpression()->TsType(), compiler::NearestScope(objectExpr), objectExpr);

    checker::Type *const classType = checker->Analyzer().CheckNode(classDecl->Definition());
    return classType->IsObjectType() ? classType : checker->GlobalTypeError();
}

static checker::Type *ProcessInterfaceWithMethods(public_lib::Context *ctx, ir::TSInterfaceDeclaration *interfaceDecl,
                                                  ir::ObjectExpression *objectExpr)
{
    auto *checker = ctx->GetChecker();
    auto *const helperClass = interfaceDecl->GetAnonClass();

    if (objectExpr->HasMethodDefinition()) {
        //  If object literal has method [re-]definition(s) create unique auxilary class for it.
        return GenerateAnonClassFromInterfaceWithMethods(ctx, interfaceDecl, objectExpr);
    } else {
        if (helperClass != nullptr) {
            return helperClass->Definition()->TsType();
        }
        // because of lazy checker auxilary classes can be no created here
        checker->Analyzer().CheckNode(interfaceDecl);
        if (CheckInterfaceShouldGenerateAnonClass(checker, interfaceDecl)) {
            return GenerateAnonClassFromInterface(ctx, interfaceDecl, objectExpr);
        }
    }

    checker->LogError(diagnostic::INTERFACE_WITH_METHOD, {}, interfaceDecl->Start());
    return checker->GlobalTypeError();
}

//==========[ Processing of object interface literals with re-defined methods =>  end  ]==========//

static checker::Type *GenerateAnonClassFromAbstractClassWithMethods(public_lib::Context *ctx,
                                                                    ir::ClassDefinition *abstractClassNode,
                                                                    ir::ObjectExpression *objectExpr)
{
    auto *checker = ctx->GetChecker();

    auto classBodyBuilder = [ctx, objectExpr](ArenaVector<ir::AstNode *> &classBody) -> void {
        AddMethodsFromLiteral(ctx, classBody, objectExpr);

        classBody.push_back(CreateAnonClassImplCtor(ctx, {}));
    };

    auto anonClassName =
        util::UString(GenerateAnonClassName(ctx, abstractClassNode->InternalName().Utf8(), true), ctx->Allocator());
    auto *classDecl =
        GenerateAnonClass(ctx, anonClassName.View(), abstractClassNode, classBodyBuilder,
                          abstractClassNode->AsClassDefinition()->TsType(), compiler::NearestScope(objectExpr), objectExpr);

    checker::Type *const classType = checker->Analyzer().CheckNode(classDecl->Definition());
    return classType->IsObjectType() ? classType : checker->GlobalTypeError();
}

static checker::Type *ProcessDeclNode(public_lib::Context *ctx, checker::ObjectType *targetType,
                                      ir::ObjectExpression *objExpr)
{
    auto *checker = ctx->GetChecker();
    auto *declNode = targetType->GetDeclNode();

    if (declNode->IsTSInterfaceDeclaration()) {
        return ProcessInterfaceWithMethods(ctx, declNode->AsTSInterfaceDeclaration(), objExpr);
    }

    auto *classDef = declNode->AsClassDefinition();
    ES2PANDA_ASSERT(classDef->HasAnyModifier(ir::ModifierFlags::ABSTRACT));

    if (objExpr->HasMethodDefinition()) {
        return GenerateAnonClassFromAbstractClassWithMethods(ctx, classDef, objExpr);
    }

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
        if (!root->IsModule() || node->AsTyped()->TsType() == nullptr) {
            continue;
        }
        auto *owner = root->AsModule()->Program();
        if (owner->IsASTLowered()) {
            continue;
        }
        varbinder::GlobalScopeContext global(binder, owner);
        if (node->IsTSInterfaceDeclaration() &&
            CheckInterfaceShouldGenerateAnonClass(checker, node->AsTSInterfaceDeclaration())) {
            GenerateAnonClassFromInterface(ctx, node->AsTSInterfaceDeclaration(), node);
        } else if (node->IsClassDefinition() &&
                   CheckAbstractClassShouldGenerateAnonClass(checker, node->AsClassDefinition())) {
            GenerateAnonClassFromAbstractClass(ctx, node->AsClassDefinition(), node);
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
