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

// This phase reconstructs declarations imported from binary module metadata.

#include "compiler/lowering/ets/topLevelStmts/globalClassHandler.h"
#include "compiler/lowering/scopesInit/scopesInitPhase.h"
#include "checker/types/signature.h"
#include "compiler/lowering/util.h"
#include "deserialization.h"
#include "flatbuffers/flatbuffers.h"
#include "generated/signatures.h"
#include "ir/astNodeFlags.h"
#include "ir/base/classDefinition.h"
#include "ir/base/classProperty.h"
#include "ir/base/classStaticBlock.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/spreadElement.h"
#include "ir/brokenTypeNode.h"
#include "ir/ets/functionType.h"
#include "ir/ets/module.h"
#include "ir/ets/nullishTypes.h"
#include "ir/ets/parameterExpression.h"
#include "ir/ets/primitiveType.h"
#include "ir/ets/tuple.h"
#include "ir/ets/typeReference.h"
#include "ir/ets/typeReferencePart.h"
#include "ir/ets/unionType.h"
#include "ir/expression.h"
#include "ir/expressions/identifier.h"
#include "ir/statement.h"
#include "ir/statements/classDeclaration.h"
#include "ir/ts/tsEnumDeclaration.h"
#include "ir/ts/tsEnumMember.h"
#include "ir/ts/tsTypeParameter.h"
#include "ir/ts/tsTypeParameterDeclaration.h"
#include "ir/ts/tsTypeParameterInstantiation.h"
#include "ir/typeNode.h"
#include "schemaMetadataGenerated.h"

namespace ark::es2panda::compiler {

using namespace flatbuffers;

// NOLINTNEXTLINE(cert-err58-cpp,fuchsia-statically-constructed-objects)
const std::map<Metadata::BuiltinTypeKind, ir::PrimitiveKind> MetadataDeserializationPhase::BUILTIN_PRIMITIVE_TYPES = {
    {Metadata::BuiltinTypeKind::BuiltinTypeKind_boolean, ir::PrimitiveKind::BOOLEAN},
    {Metadata::BuiltinTypeKind::BuiltinTypeKind_byte_, ir::PrimitiveKind::BYTE},
    {Metadata::BuiltinTypeKind::BuiltinTypeKind_short_, ir::PrimitiveKind::SHORT},
    {Metadata::BuiltinTypeKind::BuiltinTypeKind_char_, ir::PrimitiveKind::CHAR},
    {Metadata::BuiltinTypeKind::BuiltinTypeKind_int_, ir::PrimitiveKind::INT},
    {Metadata::BuiltinTypeKind::BuiltinTypeKind_long_, ir::PrimitiveKind::LONG},
    {Metadata::BuiltinTypeKind::BuiltinTypeKind_float_, ir::PrimitiveKind::FLOAT},
    {Metadata::BuiltinTypeKind::BuiltinTypeKind_double_, ir::PrimitiveKind::DOUBLE},
    {Metadata::BuiltinTypeKind::BuiltinTypeKind_void_, ir::PrimitiveKind::VOID}};

ir::Module *MetadataDeserializationPhase::CreateModule(parser::Program *program) const
{
    const auto ctx = Context();
    const auto allocator = ctx->Allocator();
    const auto moduleId = ctx->AllocNode<ir::Identifier>(util::StringView {program->ModuleName()}, allocator);
    const auto module = ctx->AllocNode<ir::Module>(allocator, ArenaVector<ir::Statement *> {allocator->Adapter()},
                                                   moduleId, ir::ModuleFlag::SCRIPT_CLASS_NAME, program);
    module->SetScope(ArenaAllocator::New<varbinder::ModuleScope>(allocator));
    module->Scope()->BindNode(module);
    return module;
}

void MetadataDeserializationPhase::SetupGlobalClassStaticBlock(ir::ClassStaticBlock *staticBlock) const
{
    const auto ctx = Context();
    auto allocator = ctx->Allocator();

    const auto paramScope =
        ArenaAllocator::New<varbinder::FunctionParamScope>(allocator, staticBlock->Parent()->Scope());
    const auto functionScope = ArenaAllocator::New<varbinder::FunctionScope>(allocator, paramScope);
    functionScope->BindParamScope(paramScope);
    paramScope->BindFunctionScope(functionScope);
    staticBlock->Function()->SetScope(functionScope);
}

void MetadataDeserializationPhase::SetupGlobalClass(parser::Program *program) const
{
    const auto ctx = Context();
    const auto allocator = ctx->Allocator();

    GlobalClassHandler(ctx, program).SetupGlobalClass();
    program->GlobalClass()->SetScope(ArenaAllocator::New<varbinder::ClassScope>(allocator, program->Ast()->Scope()));
    program->GlobalClass()->Scope()->BindNode(program->GlobalClass());

    for (const auto &member : program->GlobalClass()->Body()) {
        if (member->IsClassStaticBlock()) {
            SetupGlobalClassStaticBlock(member->AsClassStaticBlock());
        }
    }

    const auto binderDecl = allocator->New<varbinder::ClassDecl>(program->GlobalClass()->Ident()->Name());
    binderDecl->BindNode(program->GlobalClass());
    program->GlobalClass()->Ident()->SetVariable(program->GlobalScope()->AddDecl(allocator, binderDecl));
}

ir::ClassDefinition *MetadataDeserializationPhase::CreateClass(parser::Program *program,
                                                               util::StringView className) const
{
    auto *context = Context();
    auto *allocator = context->Allocator();
    auto *definition = context->AllocNode<ir::ClassDefinition>(
        allocator, context->AllocNode<ir::Identifier>(className, allocator),
        static_cast<ir::ClassDefinitionModifiers>(ir::ClassDefinitionModifiers::DECLARATION |
                                                  ir::ClassDefinitionModifiers::CLASS_DECL),
        ir::ModifierFlags::DECLARE);
    auto *declaration = context->AllocNode<ir::ClassDeclaration>(definition, allocator);
    declaration->AddModifiers(ir::ModifierFlags::EXPORT | ir::ModifierFlags::DECLARE);
    declaration->SetParent(program->Ast());
    program->Ast()->AddStatement(declaration);
    // Imported classes have the same lexical declaration owner as parsed
    // top-level classes. A second hand-built global scope leaves identifiers
    // unbound when utility construction later runs the ordinary binder.
    auto lexical = varbinder::LexicalScope<varbinder::ClassScope>::Enter(
        context->GetChecker()->Binder(), program->GlobalClass()->Scope()->AsClassScope());
    ScopesInitPhase::RunExternalNode(declaration, program);
    program->GlobalScope()->InsertBinding(className, definition->Ident()->Variable());
    return definition;
}

ir::ClassProperty *MetadataDeserializationPhase::CreateField(const ir::ClassDefinition *classDef,
                                                             util::StringView fieldName, ir::TypeNode &returnType,
                                                             const ir::ModifierFlags modifiers) const
{
    const auto ctx = Context();
    const auto allocator = ctx->Allocator();
    const auto classScope = classDef->Scope()->AsClassScope();
    const auto varDecl =
        ctx->AllocNode<ir::ClassProperty>(ctx->AllocNode<ir::Identifier>(fieldName, allocator), nullptr, &returnType,
                                          modifiers | ir::ModifierFlags::EXPORT, allocator, false);

    classScope->AddDecl(allocator, allocator->New<varbinder::LetDecl>(fieldName, varDecl));
    return varDecl;
}

ValueParamsInfo MetadataDeserializationPhase::CreateValueParams(
    const Vector<Offset<Metadata::ValueParamDecl>> *fbValueParams, varbinder::Scope *parentScope) const
{
    const auto ctx = Context();
    const auto allocator = ctx->Allocator();
    const auto paramScope = allocator->New<varbinder::FunctionParamScope>(ctx->Allocator(), parentScope);

    if (fbValueParams == nullptr || fbValueParams->size() == 0) {
        return {{}, paramScope};
    }

    const auto checker = ctx->GetChecker();
    auto valueParams = ArenaVector<ir::Expression *>(allocator->Adapter());
    valueParams.reserve(fbValueParams->size());
    for (const auto &fbValueParam : *fbValueParams) {
        auto id = ctx->AllocNode<ir::Identifier>(fbValueParam->name()->string_view(), allocator);
        ir::AnnotatedExpression *parameter = id;
        if (fbValueParam->rest()) {
            parameter = ctx->AllocNode<ir::SpreadElement>(ir::AstNodeType::REST_ELEMENT, allocator, id);
        }
        auto *valueParam = ctx->AllocNode<ir::ParameterExpression>(parameter, fbValueParam->optional(), allocator);
        valueParam->SetTypeAnnotation(CreateType(fbValueParam->type(), fbValueParam->type_type(), paramScope));
        auto [variable, unused] = paramScope->AddParamDecl(allocator, checker->Binder(), valueParam);
        valueParam->SetVariable(variable);
        valueParams.emplace_back(valueParam);
    }

    return {std::move(valueParams), paramScope};
}

TypeParamsInfo MetadataDeserializationPhase::CreateTypeParams(
    const Vector<Offset<Metadata::TypeParamDecl>> *fbTypeParams, varbinder::Scope *parentScope) const
{
    ES2PANDA_ASSERT(fbTypeParams->size() != 0);

    const auto ctx = Context();
    const auto allocator = ctx->Allocator();
    const auto typeParamScope = ArenaAllocator::New<varbinder::LocalScope>(ctx->Allocator(), parentScope);
    auto typeParams = ArenaVector<ir::TSTypeParameter *>(allocator->Adapter());

    for (const auto &fbTypeParam : *fbTypeParams) {
        auto id = Context()->AllocNode<ir::Identifier>(fbTypeParam->name()->string_view(), Context()->Allocator());
        auto modifiers = fbTypeParam->variance() == Metadata::TypeParamVariance_OUT  ? ir::ModifierFlags::OUT
                         : fbTypeParam->variance() == Metadata::TypeParamVariance_IN ? ir::ModifierFlags::IN
                                                                                     : ir::ModifierFlags::NONE;
        auto *constraint = fbTypeParam->constraint_type() == Metadata::Type_NONE
                               ? nullptr
                               : CreateType(fbTypeParam->constraint(), fbTypeParam->constraint_type(), typeParamScope);
        auto *defaultType =
            fbTypeParam->default_type_type() == Metadata::Type_NONE
                ? nullptr
                : CreateType(fbTypeParam->default_type(), fbTypeParam->default_type_type(), typeParamScope);
        auto typeParam = Context()->AllocNode<ir::TSTypeParameter>(id, constraint, defaultType, modifiers, allocator);
        const auto binderTypeParamDecl = allocator->New<varbinder::TypeParameterDecl>(id->Name());
        binderTypeParamDecl->BindNode(typeParam);
        typeParams.emplace_back(typeParam);
        auto *variable = typeParamScope->AddDecl(allocator, binderTypeParamDecl);
        variable->SetScope(typeParamScope);
        id->SetVariable(variable);
    }

    auto count = typeParams.size();
    auto typeParamsDecl = Context()->AllocNode<ir::TSTypeParameterDeclaration>(std::move(typeParams), count);
    typeParamsDecl->SetScope(typeParamScope);
    typeParamScope->BindNode(typeParamsDecl);

    return {typeParamsDecl, typeParamScope};
}

static void ReadCallableKind(public_lib::Context *ctx, ir::AstNode const *node, flatbuffers::String const *name)
{
    if (name == nullptr) {
        return;
    }
    for (auto *kind : ctx->callableKinds) {
        if (kind->annotation.Utf8() == name->string_view()) {
            ctx->declaredCallableKinds.emplace(node, kind);
            return;
        }
    }
    ctx->GetChecker()->LogTypeError("Unknown callable kind in binary metadata: " + name->str(), node->Start());
}

ir::MethodDefinition *MetadataDeserializationPhase::CreateMethod(ir::ClassDefinition *classDef,
                                                                 const Metadata::FunctionDecl &method,
                                                                 ir::MethodDefinition *primary) const
{
    const auto ctx = Context();
    const auto allocator = ctx->Allocator();
    const auto varBinder = ctx->GetChecker()->Binder();
    const auto classScope = classDef->Scope()->AsClassScope();
    const auto methodName = method.name()->string_view();
    const auto isStatic = method.is_static();
    const auto modifiers = ir::ModifierFlags::PUBLIC | ir::ModifierFlags::DECLARE |
                           (isStatic ? ir::ModifierFlags::STATIC : ir::ModifierFlags::NONE);
    const auto isConstructor = methodName == "constructor";
    const auto flags = isConstructor ? ir::ScriptFunctionFlags::CONSTRUCTOR : ir::ScriptFunctionFlags::NONE;
    const auto fbTypeParams = method.type_params();
    const auto hasTypeParams = fbTypeParams != nullptr && fbTypeParams->size() != 0;

    auto lexical = varbinder::LexicalScope<varbinder::ClassScope>::Enter(varBinder, classScope);

    varbinder::Scope *parentScope = classScope;
    ir::TSTypeParameterDeclaration *typeParams = nullptr;

    if (hasTypeParams) {
        const auto [typeParams_, typeParamsScope] = CreateTypeParams(fbTypeParams, parentScope);
        parentScope = typeParamsScope;
        typeParams = typeParams_;
    }

    auto [valueParams, paramsScope] = CreateValueParams(method.value_params(), parentScope);
    auto *returnType = CreateType(method.return_type(), method.return_type_type(), paramsScope);

    auto *methodDef = CreateBoundMethod(ctx, methodName, modifiers | ir::ModifierFlags::EXPORT, flags,
                                        std::move(valueParams), paramsScope, returnType, nullptr);

    ReadCallableKind(ctx, methodDef->Function(), method.callable_kind());
    if (hasTypeParams) {
        methodDef->Function()->SetTypeParams(std::move(typeParams));
    }

    if (primary != nullptr) {
        primary->AddOverload(methodDef);
        methodDef->Id()->SetVariable(primary->Id()->Variable());
        return methodDef;
    }

    const auto binderDecl = allocator->New<varbinder::FunctionDecl>(methodDef->Id()->Name(), methodDef);
    const auto scopeToAdd =
        isConstructor || isStatic ? classScope->StaticMethodScope() : classScope->InstanceMethodScope();
    const auto var = scopeToAdd->AddDecl(allocator, binderDecl);
    var->SetScope(classScope);
    var->AddFlag(varbinder::VariableFlags::METHOD);
    methodDef->Id()->SetVariable(var);
    classDef->EmplaceBody(methodDef);
    methodDef->SetParent(classDef);
    return methodDef;
}

ir::TypeNode *MetadataDeserializationPhase::CreateBuiltinType(const Metadata::BuiltinTypeKind kind) const
{
    auto *allocator = Context()->Allocator();
    if (kind == Metadata::BuiltinTypeKind_string_) {
        auto *id = Context()->AllocNode<ir::Identifier>("string", allocator);
        return Context()->AllocNode<ir::TypeReference>(Context()->AllocNode<ir::TypeReferencePart>(id, allocator),
                                                       allocator);
    }
    auto it = BUILTIN_PRIMITIVE_TYPES.find(kind);
    if (it == BUILTIN_PRIMITIVE_TYPES.end()) {
        auto *program = Context()->parserProgram->Binder()->Program();
        Context()->GetChecker()->LogError(diagnostic::INVALID_BINARY_METADATA, {program->SourceFilePath()},
                                          lexer::SourcePosition {program});
        return Context()->AllocNode<ir::BrokenTypeNode>(allocator);
    }
    return Context()->AllocNode<ir::PrimitiveType>(it->second, allocator);
}

ir::TypeNode *MetadataDeserializationPhase::CreateType(const void *type, Metadata::Type kind,
                                                       varbinder::Scope *scope) const
{
    const auto ctx = Context();
    const auto allocator = ctx->Allocator();

    switch (kind) {
        case Metadata::Type_Builtin: {
            const auto builtinTypeKind = static_cast<const Metadata::BuiltinType *>(type)->kind();
            if (builtinTypeKind == Metadata::BuiltinTypeKind::BuiltinTypeKind_undefined) {
                return ctx->AllocNode<ir::UndefinedType>(allocator);
            }

            util::StringView name;
            switch (builtinTypeKind) {
                case Metadata::BuiltinTypeKind_any:
                    name = Signatures::ANY_TYPE_NAME;
                    break;
                case Metadata::BuiltinTypeKind_never:
                    name = Signatures::NEVER_TYPE_NAME;
                    break;
                case Metadata::BuiltinTypeKind_null:
                    name = Signatures::NULL_LITERAL;
                    break;
                default:
                    return CreateBuiltinType(builtinTypeKind);
            }
            return ctx->AllocNode<ir::TypeReference>(
                ctx->AllocNode<ir::TypeReferencePart>(ctx->AllocNode<ir::Identifier>(name, allocator), allocator),
                allocator);
        }
        case Metadata::Type_Ref: {
            auto *reference = static_cast<const Metadata::TypeRef *>(type);
            auto fqname = reference->fqname()->string_view();
            auto name = fqname.substr(fqname.find_last_of(".") + 1);
            ir::TypeArgumentBuilder arguments;
            if (reference->arguments() != nullptr) {
                ES2PANDA_ASSERT(reference->arguments_type() != nullptr &&
                                reference->arguments()->size() == reference->arguments_type()->size());
                arguments.reserve(reference->arguments()->size());
                for (size_t index = 0; index < reference->arguments()->size(); ++index) {
                    arguments.push_back(CreateType(reference->arguments()->Get(index),
                                                   static_cast<Metadata::Type>(reference->arguments_type()->Get(index)),
                                                   scope));
                }
            }
            auto *parameters =
                arguments.empty() ? nullptr : ctx->AllocNode<ir::TSTypeParameterInstantiation>(ir::TypeArgumentView(arguments));
            ir::TypeNode *result = ctx->AllocNode<ir::TypeReference>(
                ctx->AllocNode<ir::TypeReferencePart>(ctx->AllocNode<ir::Identifier>(name, allocator), parameters,
                                                      nullptr, allocator),
                allocator);
            if (reference->readonly_array()) {
                result->AddModifiers(ir::ModifierFlags::READONLY_PARAMETER);
            }
            return result;
        }
        case Metadata::Type_Tuple:
        case Metadata::Type_Union: {
            auto *tuple = kind == Metadata::Type_Tuple ? static_cast<const Metadata::TupleType *>(type) : nullptr;
            auto *sum = static_cast<const Metadata::UnionType *>(type);
            auto *fbConstituentTypes = tuple != nullptr ? tuple->elements() : sum->components();
            auto *fbConstituentTypeKinds = tuple != nullptr ? tuple->elements_type() : sum->components_type();
            if (fbConstituentTypes == nullptr || fbConstituentTypeKinds == nullptr ||
                fbConstituentTypes->size() != fbConstituentTypeKinds->size()) {
                break;
            }
            ArenaVector<ir::TypeNode *> constituentTypes(allocator->Adapter());
            for (size_t i = 0; i < fbConstituentTypes->size(); i++) {
                constituentTypes.emplace_back(CreateType(
                    fbConstituentTypes->Get(i), static_cast<Metadata::Type>(fbConstituentTypeKinds->Get(i)), scope));
            }

            if (tuple != nullptr) {
                auto *result = ctx->AllocNode<ir::Tuple>(allocator);
                for (auto *element : constituentTypes) {
                    element->SetParent(result);
                }
                result->SetTypeAnnotationsList(std::move(constituentTypes));
                if (tuple->readonly_tuple()) {
                    result->AddModifiers(ir::ModifierFlags::READONLY_PARAMETER);
                }
                return result;
            }
            return ctx->AllocNode<ir::UnionType>(std::move(constituentTypes), allocator);
        }
        case Metadata::Type_Function: {
            auto *function = static_cast<const Metadata::FunctionType *>(type);
            auto [parameters, parameterScope] = CreateValueParams(function->params(), scope);
            auto *result = CreateType(function->return_type(), function->return_type_type(), parameterScope);
            auto *node = ctx->AllocNode<ir::FunctionType>(
                ir::FunctionSignature(nullptr, std::move(parameters), result, function->receiver()),
                ir::ScriptFunctionFlags::NONE, allocator);
            ReadCallableKind(ctx, node, function->callable_kind());
            node->SetScope(parameterScope);
            parameterScope->BindNode(node);
            return node;
        }
        case Metadata::Type_NONE:
            break;
    }
    auto *program = ctx->parserProgram->Binder()->Program();
    ctx->GetChecker()->LogError(diagnostic::INVALID_BINARY_METADATA, {program->SourceFilePath()},
                                lexer::SourcePosition {program});
    return ctx->AllocNode<ir::BrokenTypeNode>(allocator);
}

void MetadataDeserializationPhase::CreateEnum(parser::Program *program, const Metadata::EnumDecl &decl) const
{
    auto *ctx = Context();
    auto *allocator = ctx->Allocator();
    auto identifier = [ctx, allocator](const flatbuffers::String *name) {
        return ctx->AllocNode<ir::Identifier>(name->string_view(), allocator);
    };
    // Only the defining module evaluates initializers. The ordinary enum lowering
    // needs the declared type and member order to produce the imported API.
    ArenaVector<ir::AstNode *> members(allocator->Adapter());
    for (const auto *name : *decl.entries()) {
        auto *key = identifier(name);
        auto *member = ctx->AllocNode<ir::TSEnumMember>(key, nullptr, false);
        key->SetParent(member);
        members.push_back(member);
    }
    auto *type = CreateBuiltinType(decl.payload()->kind());
    auto *node = ctx->AllocNode<ir::TSEnumDeclaration>(allocator, identifier(decl.name()), std::move(members),
                                                      ir::TSEnumDeclaration::ConstructorFlags {false, false, true}, type);
    node->Iterate([node](auto *child) { child->SetParent(node); });
    node->AddModifiers(ir::ModifierFlags::EXPORT);
    node->SetParent(program->Ast());
    program->Ast()->AddStatement(node);
}

bool MetadataDeserializationPhase::PerformForProgram(parser::Program *program)
{
    const auto metadata = program->GetImportInfo().DataFor<parser::CacheType::METADATA>();
    flatbuffers::Verifier verifier(metadata->data(), metadata->size());
    if (!Metadata::VerifyRootBuffer(verifier)) {
        Context()->GetChecker()->LogError(diagnostic::INVALID_BINARY_METADATA, {program->SourceFilePath()},
                                          lexer::SourcePosition {});
        return false;
    }
    const auto root = Metadata::GetRoot(metadata->data());

    Context()->GetChecker()->Initialize(Context()->parserProgram->Binder());
    program->SetAst(CreateModule(program));
    SetupGlobalClass(program);

    if (root->enums() != nullptr) {
        for (const auto *decl : *root->enums()) {
            CreateEnum(program, *decl);
        }
    }
    for (const auto classDecl : *root->classes()) {
        const auto isGlobalClass = classDecl->is_module();
        const auto classDef =
            isGlobalClass ? program->GlobalClass() : CreateClass(program, classDecl->name()->string_view());

        classDef->SetInternalName(classDecl->internal_name()->string_view());
        if (classDecl->type_params() != nullptr && classDecl->type_params()->size() != 0U) {
            auto [parameters, scope] = CreateTypeParams(classDecl->type_params(), classDef->Scope()->Parent());
            classDef->SetTypeParams(parameters);
            parameters->SetParent(classDef);
            classDef->Scope()->SetParent(scope);
        }
        if (classDecl->extended_class_type() != Metadata::Type_NONE) {
            auto *base = CreateType(classDecl->extended_class(), classDecl->extended_class_type(), classDef->Scope());
            base->SetParent(classDef);
            classDef->SetSuper(base);
        }

        for (const auto methodDecl : *classDecl->methods()) {
            auto *primary = CreateMethod(classDef, *methodDecl);
            if (const auto *overloads = methodDecl->overloads(); overloads != nullptr) {
                for (const auto *overload : *overloads) {
                    CreateMethod(classDef, *overload, primary);
                }
            }
        }

        for (const auto fieldDecl : *classDecl->fields()) {
            const auto fieldName = fieldDecl->name()->string_view();
            const auto type = CreateType(fieldDecl->return_type(), fieldDecl->return_type_type(), classDef->Scope());
            const auto modifiers = ir::ModifierFlags::PUBLIC | ir::ModifierFlags::DECLARE |
                                   (fieldDecl->is_static() ? ir::ModifierFlags::STATIC : ir::ModifierFlags::NONE);

            const auto classPropDecl = CreateField(classDef, fieldName, *type, modifiers);

            classDef->EmplaceBody(classPropDecl);
            classPropDecl->SetParent(classDef);
        }
    }

    return true;
}

}  // namespace ark::es2panda::compiler
