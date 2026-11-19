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

#include "ir/astNodeFlags.h"
#include "ir/base/classProperty.h"
#include "ir/base/classStaticBlock.h"
#include "ir/ets/module.h"
#include "ir/ets/nullishTypes.h"
#include "ir/ets/parameterExpression.h"
#include "ir/ets/primitiveType.h"
#include "ir/ets/typeReference.h"
#include "ir/ets/typeReferencePart.h"
#include "ir/ets/unionType.h"
#include "ir/expression.h"
#include "ir/expressions/identifier.h"
#include "ir/statement.h"
#include "ir/ts/tsTypeParameter.h"
#include "ir/ts/tsTypeParameterDeclaration.h"
#include "ir/typeNode.h"
#include "deserialization.h"
#include "compiler/lowering/scopesInit/scopesInitPhase.h"
#include "ir/statements/classDeclaration.h"
#include "ir/base/classDefinition.h"
#include "ir/base/methodDefinition.h"
#include "schemaMetadataGenerated.h"
#include "generated/signatures.h"
#include "ir/ts/tsTypeParameterInstantiation.h"
#include "compiler/lowering/ets/topLevelStmts/globalClassHandler.h"
#include "flatbuffers/flatbuffers.h"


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
    const auto moduleInfo = program->ModuleInfo();
    const auto moduleId = ctx->AllocNode<ir::Identifier>(util::StringView {moduleInfo.moduleName}, allocator);
    const auto module = ctx->AllocNode<ir::Module>(allocator, ArenaVector<ir::Statement *> {allocator->Adapter()},
                                                   moduleId, ir::ModuleFlag::SCRIPT_CLASS_NAME, program);
    module->SetScope(ArenaAllocator::New<varbinder::ModuleScope>(allocator));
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

    GlobalClassHandler(ctx).SetupGlobalClass(program);
    program->GlobalClass()->SetScope(ArenaAllocator::New<varbinder::ClassScope>(allocator, program->Ast()->Scope()));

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
    definition->SetInternalName(className);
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
    const auto isStatic = (modifiers & ir::ModifierFlags::STATIC) != 0;

    const auto varDecl =
        ctx->AllocNode<ir::ClassProperty>(ctx->AllocNode<ir::Identifier>(fieldName, allocator), nullptr, &returnType,
                                          modifiers | ir::ModifierFlags::EXPORT, allocator, false);

    const auto binderDecl = allocator->New<varbinder::PropertyDecl>(varDecl->Id()->Name());
    binderDecl->BindNode(varDecl);
    const auto scopeToAdd = isStatic ? classScope->StaticFieldScope() : classScope->InstanceFieldScope();
    varDecl->Id()->SetVariable(scopeToAdd->AddDecl(allocator, binderDecl));

    return varDecl;
}

ValueParamsInfo MetadataDeserializationPhase::CreateValueParams(
    const Vector<Offset<Metadata::ValueParamDecl>> *fbValueParams, varbinder::Scope *parentScope) const
{
    const auto ctx = Context();
    const auto allocator = ctx->Allocator();
    const auto paramScope = allocator->New<varbinder::FunctionParamScope>(ctx->Allocator(), parentScope);

    if (fbValueParams->size() == 0) {
        return {{}, paramScope};
    }

    const auto checker = ctx->GetChecker();
    auto valueParams = ArenaVector<ir::Expression *>(allocator->Adapter());

    for (const auto &fbValueParam : *fbValueParams) {
        auto id = checker->AllocNode<ir::Identifier>(fbValueParam->name()->string_view(), allocator);
        auto valueParam = checker->AllocNode<ir::ParameterExpression>(id, false, allocator);
        valueParam->SetTypeAnnotation(CreateType(fbValueParam->type(), fbValueParam->type_type()));
        id->SetVariable(paramScope->CreateVar<varbinder::ParameterDecl, varbinder::LocalVariable>(
            allocator, id->Name(), varbinder::VariableFlags::NONE, valueParam));
        valueParams.emplace_back(valueParam);
    }

    return {valueParams, paramScope};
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
                               : CreateType(fbTypeParam->constraint(), fbTypeParam->constraint_type());
        auto *defaultType = fbTypeParam->default_type_type() == Metadata::Type_NONE
                                ? nullptr
                                : CreateType(fbTypeParam->default_type(), fbTypeParam->default_type_type());
        auto typeParam = Context()->AllocNode<ir::TSTypeParameter>(id, constraint, defaultType, modifiers, allocator);
        const auto binderTypeParamDecl = allocator->New<varbinder::TypeParameterDecl>(id->Name());
        binderTypeParamDecl->BindNode(typeParam);
        typeParams.emplace_back(typeParam);
        id->SetVariable(typeParamScope->AddDecl(allocator, binderTypeParamDecl));
    }

    auto count = typeParams.size();
    auto typeParamsDecl = Context()->AllocNode<ir::TSTypeParameterDeclaration>(std::move(typeParams), count);
    typeParamsDecl->SetScope(typeParamScope);

    return {typeParamsDecl, typeParamScope};
}

ir::MethodDefinition *MetadataDeserializationPhase::CreateMethod(const ir::ClassDefinition *classDef,
                                                                 const util::StringView methodName,
                                                                 ir::TypeNode &returnType, FbMethodParams fbParams,
                                                                 MethodOptions options) const
{
    const auto ctx = Context();
    const auto allocator = ctx->Allocator();
    const auto checker = ctx->GetChecker();
    const auto varBinder = ctx->GetChecker()->Binder();
    const auto currentScope = varBinder->GetScope();
    const auto classScope = classDef->Scope()->AsClassScope();
    const auto &[fbValueParams, fbTypeParams] = fbParams;
    const auto [flags, modifiers] = options;
    const auto isConstructor = (flags & ir::ScriptFunctionFlags::CONSTRUCTOR) != 0;
    const auto isStatic = (modifiers & ir::ModifierFlags::STATIC) != 0;
    const auto hasTypeParams = fbTypeParams->size() != 0;

    varBinder->ResetAllScopes(varBinder->TopScope(), varBinder->VarScope(), classScope);

    varbinder::Scope *parentScope = classScope;
    ir::TSTypeParameterDeclaration *typeParams = nullptr;

    if (hasTypeParams) {
        const auto [typeParams_, typeParamsScope] = CreateTypeParams(fbTypeParams, parentScope);
        parentScope = typeParamsScope;
        typeParams = typeParams_;
    }

    auto [valueParams, paramsScope] = CreateValueParams(fbValueParams, parentScope);

    const auto methodDef = checker->CreateMethod(methodName, modifiers | ir::ModifierFlags::EXPORT, flags,
                                                 std::move(valueParams), paramsScope, &returnType, nullptr);

    if (hasTypeParams) {
        methodDef->Function()->SetTypeParams(std::move(typeParams));
    }

    const auto binderDecl = allocator->New<varbinder::MethodDecl>(methodDef->Id()->Name());
    binderDecl->BindNode(methodDef);
    const auto scopeToAdd =
        isConstructor || isStatic ? classScope->StaticMethodScope() : classScope->InstanceMethodScope();
    const auto var = scopeToAdd->AddDecl(allocator, binderDecl);

    var->AddFlag(varbinder::VariableFlags::METHOD);
    methodDef->Id()->SetVariable(var);

    varBinder->ResetAllScopes(varBinder->TopScope(), varBinder->VarScope(), currentScope);

    return methodDef;
}

ir::TypeNode *MetadataDeserializationPhase::CreateBuiltinType(const Metadata::BuiltinTypeKind kind) const
{
    return Context()->AllocNode<ir::PrimitiveType>(BUILTIN_PRIMITIVE_TYPES.at(kind), Context()->Allocator());
}

ir::TypeNode *MetadataDeserializationPhase::CreateType(const void *type, const Metadata::Type kind) const
{
    const auto ctx = Context();
    const auto allocator = ctx->Allocator();

    switch (kind) {
        case Metadata::Type_Builtin: {
            const auto builtinTypeKind = static_cast<const Metadata::BuiltinType *>(type)->kind();
            if (builtinTypeKind == Metadata::BuiltinTypeKind::BuiltinTypeKind_undefined) {
                return ctx->AllocNode<ir::UndefinedType>(allocator);
            }

            if (builtinTypeKind == Metadata::BuiltinTypeKind::BuiltinTypeKind_void_) {
                return CreateBuiltinType(Metadata::BuiltinTypeKind::BuiltinTypeKind_void_);
            }

            if (builtinTypeKind == Metadata::BuiltinTypeKind::BuiltinTypeKind_string_) {
                auto id = ctx->AllocNode<ir::Identifier>("string", allocator);
                return ctx->AllocNode<ir::TypeReference>(ctx->AllocNode<ir::TypeReferencePart>(id, allocator),
                                                         allocator);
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
            ArenaVector<ir::TypeNode *> arguments(allocator->Adapter());
            if (reference->arguments() != nullptr) {
                ES2PANDA_ASSERT(reference->arguments_type() != nullptr &&
                                reference->arguments()->size() == reference->arguments_type()->size());
                for (size_t index = 0; index < reference->arguments()->size(); ++index) {
                    arguments.push_back(
                        CreateType(reference->arguments()->Get(index),
                                   static_cast<Metadata::Type>(reference->arguments_type()->Get(index))));
                }
            }
            auto *parameters =
                arguments.empty() ? nullptr : ctx->AllocNode<ir::TSTypeParameterInstantiation>(std::move(arguments));
            ir::TypeNode *result = ctx->AllocNode<ir::TypeReference>(
                ctx->AllocNode<ir::TypeReferencePart>(ctx->AllocNode<ir::Identifier>(name, allocator), parameters,
                                                      nullptr, allocator),
                allocator);
            if (reference->utilities() != nullptr) {
                for (auto utility : *reference->utilities()) {
                    util::StringView utilityName;
                    switch (utility) {
                        case Metadata::UtilityKind_Partial:
                            utilityName = Signatures::PARTIAL_TYPE_NAME;
                            break;
                        case Metadata::UtilityKind_Required:
                            utilityName = Signatures::REQUIRED_TYPE_NAME;
                            break;
                        case Metadata::UtilityKind_Readonly:
                            utilityName = Signatures::READONLY_TYPE_NAME;
                            break;
                        default:
                            ES2PANDA_UNREACHABLE();
                    }
                    auto *argument = ctx->AllocNode<ir::TSTypeParameterInstantiation>(
                        ArenaVector<ir::TypeNode *>({result}, allocator->Adapter()));
                    result = ctx->AllocNode<ir::TypeReference>(
                        ctx->AllocNode<ir::TypeReferencePart>(ctx->AllocNode<ir::Identifier>(utilityName, allocator),
                                                              argument, nullptr, allocator),
                        allocator);
                }
            }
            return result;
        }
        case Metadata::Type_Union: {
            const auto unionType = static_cast<const Metadata::UnionType *>(type);
            ES2PANDA_ASSERT(unionType->components()->size() == unionType->components_type()->size());

            ArenaVector<ir::TypeNode *> constituentTypes;
            auto fbConstituentTypes = unionType->components();
            auto fbConstituentTypeKinds = unionType->components_type();
            for (size_t i = 0; i < fbConstituentTypes->size(); i++) {
                constituentTypes.emplace_back(CreateType(fbConstituentTypes->Get(i),
                                                         static_cast<Metadata::Type>(fbConstituentTypeKinds->Get(i))));
            }

            return ctx->AllocNode<ir::UnionType>(std::move(constituentTypes), allocator);
        }
        case Metadata::Type_NONE:
        case Metadata::Type_Function:
        case Metadata::Type_Tuple:
        case Metadata::Type_StringLiteral:
            ES2PANDA_ASSERT(false);  // Deserialization of types above is not supported yet
            break;
    }
    return nullptr;
}

bool MetadataDeserializationPhase::PerformForProgram(parser::Program *program)
{
    const auto metadata = program->GetImportInfo().DataFor<parser::CacheType::METADATA>();
    const auto root = Metadata::GetRoot(metadata->data());

    Context()->GetChecker()->Initialize(Context()->parserProgram->Binder());
    program->SetAst(CreateModule(program));
    SetupGlobalClass(program);

    for (const auto classDecl : *root->classes()) {
        const auto isGlobalClass = classDecl->name()->string_view() == "ETSGLOBAL";
        const auto classDef =
            isGlobalClass ? program->GlobalClass() : CreateClass(program, classDecl->name()->string_view());

        if (classDecl->type_params() != nullptr && classDecl->type_params()->size() != 0U) {
            auto [parameters, scope] = CreateTypeParams(classDecl->type_params(), classDef->Scope()->Parent());
            classDef->SetTypeParams(parameters);
            parameters->SetParent(classDef);
            classDef->Scope()->SetParent(scope);
        }
        if (classDecl->extended_class_type() != Metadata::Type_NONE) {
            auto *base = CreateType(classDecl->extended_class(), classDecl->extended_class_type());
            base->SetParent(classDef);
            classDef->SetSuper(base);
        }

        for (const auto methodDecl : *classDecl->methods()) {
            const auto methodName = methodDecl->name()->string_view();
            const auto returnType = CreateType(methodDecl->return_type(), methodDecl->return_type_type());
            const auto modifiers = ir::ModifierFlags::PUBLIC | ir::ModifierFlags::DECLARE |
                                   (methodDecl->is_static() ? ir::ModifierFlags::STATIC : ir::ModifierFlags::NONE);
            const auto isConstructor = methodName == "constructor";
            const auto flags = isConstructor ? ir::ScriptFunctionFlags::CONSTRUCTOR : ir::ScriptFunctionFlags::NONE;

            const auto methodDef =
                CreateMethod(classDef, methodName, *returnType, {methodDecl->value_params(), methodDecl->type_params()},
                             {flags, modifiers});

            classDef->EmplaceBody(methodDef);
            methodDef->SetParent(classDef);
        }

        for (const auto fieldDecl : *classDecl->fields()) {
            const auto fieldName = fieldDecl->name()->string_view();
            const auto type = CreateType(fieldDecl->return_type(), fieldDecl->return_type_type());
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