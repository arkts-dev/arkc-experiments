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

#include "checker/types/ets/arrayType.h"
#include "checker/types/ets/arrowType.h"
#include "checker/types/ets/enumType.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/ets/tupleType.h"
#include "checker/types/ets/typeParameter.h"
#include "checker/types/ets/unionType.h"
#include "checker/types/signature.h"
#include "ir/astNodeHelpers.h"
#include "ir/base/classDefinition.h"
#include "ir/base/classProperty.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/scriptFunction.h"
#include "ir/ets/primitiveType.h"
#include "ir/statement.h"
#include "ir/statements/annotationDeclaration.h"
#include "ir/ts/tsEnumDeclaration.h"
#include "ir/ts/tsEnumMember.h"
#include "ir/ts/tsInterfaceDeclaration.h"
#include "schemaMetadataGenerated.h"
#include "serialization.h"

#include <string>

namespace ark::es2panda::compiler {

using checker::ObjectFlags, checker::Type;
using ir::MethodDefinition, ir::ClassDefinition;

constexpr auto NOT_BUILTIN_TYPE_KIND = static_cast<Metadata::BuiltinTypeKind>(-1);

// NOLINTNEXTLINE(cert-err58-cpp,fuchsia-statically-constructed-objects)
const std::map<ObjectFlags, Metadata::BuiltinTypeKind> MetadataSerializationPhase::BUILTIN_PRIMITIVE_TYPES = {
    {ObjectFlags::BUILTIN_BOOLEAN, Metadata::BuiltinTypeKind::BuiltinTypeKind_boolean},
    {ObjectFlags::BUILTIN_BYTE, Metadata::BuiltinTypeKind::BuiltinTypeKind_byte_},
    {ObjectFlags::BUILTIN_SHORT, Metadata::BuiltinTypeKind::BuiltinTypeKind_short_},
    {ObjectFlags::BUILTIN_CHAR, Metadata::BuiltinTypeKind::BuiltinTypeKind_char_},
    {ObjectFlags::BUILTIN_INT, Metadata::BuiltinTypeKind::BuiltinTypeKind_int_},
    {ObjectFlags::BUILTIN_LONG, Metadata::BuiltinTypeKind::BuiltinTypeKind_long_},
    {ObjectFlags::BUILTIN_FLOAT, Metadata::BuiltinTypeKind::BuiltinTypeKind_float_},
    {ObjectFlags::BUILTIN_DOUBLE, Metadata::BuiltinTypeKind::BuiltinTypeKind_double_},
    {ObjectFlags::BUILTIN_ARRAY, Metadata::BuiltinTypeKind::BuiltinTypeKind_array},
};

Metadata::BuiltinTypeKind MetadataSerializationPhase::GetBuiltinTypeKind(const Type *etsType)
{
    if (etsType->IsNeverType()) {
        return Metadata::BuiltinTypeKind::BuiltinTypeKind_never;
    }
    if (etsType->IsVoidType()) {
        return Metadata::BuiltinTypeKind::BuiltinTypeKind_void_;
    }
    if (etsType->IsBigIntType()) {
        return Metadata::BuiltinTypeKind::BuiltinTypeKind_bigint;
    }
    if (etsType->IsStringType()) {
        return Metadata::BuiltinTypeKind::BuiltinTypeKind_string_;
    }
    if (etsType->IsUndefinedType()) {
        return Metadata::BuiltinTypeKind::BuiltinTypeKind_undefined;
    }
    if (etsType->IsNullType()) {
        return Metadata::BuiltinTypeKind::BuiltinTypeKind_null;
    }
    if (etsType->IsAnyType()) {
        return Metadata::BuiltinTypeKind::BuiltinTypeKind_any;
    }
    if (etsType->IsObjectType()) {
        if (const auto entry = BUILTIN_PRIMITIVE_TYPES.find(etsType->AsObjectType()->BuiltInKind());
            entry != BUILTIN_PRIMITIVE_TYPES.end()) {
            return entry->second;
        }
        return Metadata::BuiltinTypeKind::BuiltinTypeKind_object;
    }
    return NOT_BUILTIN_TYPE_KIND;
}

Offset<Vector<Offset<Metadata::ValueParamDecl>>> MetadataSerializationPhase::BuildValueParams(
    FlatBufferBuilder &builder, const checker::Signature *signature)
{
    std::vector<Offset<Metadata::ValueParamDecl>> valueParams;
    auto append = [&](const checker::SignatureParameter *param, bool optional, bool rest) {
        auto name = builder.CreateSharedString(std::string(param->Name()));
        auto [kind, type] = BuildType(builder, param->TsType());
        valueParams.push_back(Metadata::CreateValueParamDecl(builder, name, kind, type, false, optional, rest));
    };
    for (auto *param : signature->Params()) {
        append(param, valueParams.size() >= signature->MinArgCount(), false);
    }
    if (signature->RestVar() != nullptr) {
        append(signature->RestVar(), false, true);
    }
    return builder.CreateVector<Offset<Metadata::ValueParamDecl>>(valueParams);
}

Offset<Vector<Offset<Metadata::TypeParamDecl>>> MetadataSerializationPhase::BuildTypeParams(
    FlatBufferBuilder &builder, const ArenaVector<Type *> &astTypeParams)
{
    std::vector<Offset<Metadata::TypeParamDecl>> typeParams;
    for (const auto &type : astTypeParams) {
        typeParams.emplace_back(BuildTypeParamDecl(builder, type));
    }
    return builder.CreateVector<Offset<Metadata::TypeParamDecl>>(typeParams);
}

Offset<Metadata::TypeParamDecl> MetadataSerializationPhase::BuildTypeParamDecl(FlatBufferBuilder &builder,
                                                                               const Type *typeParam)
{
    auto const *parameter = typeParam->AsTypeParameter();
    auto variance = parameter->GetVariance() == checker::TypeParameter::Variance::OUT ? Metadata::TypeParamVariance_OUT
                    : parameter->GetVariance() == checker::TypeParameter::Variance::IN
                        ? Metadata::TypeParamVariance_IN
                        : Metadata::TypeParamVariance_INV;
    auto optionalType = [&](Type const *value) {
        return value == nullptr ? std::make_pair(Metadata::Type_NONE, Offset<> {}) : BuildType(builder, value);
    };
    auto [constraintKind, constraint] = optionalType(parameter->GetConstraintType());
    auto [defaultKind, defaultType] = optionalType(parameter->GetDefaultType());
    return Metadata::CreateTypeParamDecl(builder, builder.CreateSharedString(std::string(parameter->Name())), variance,
                                         constraintKind, constraint, defaultKind, defaultType);
}

Offset<Metadata::ClassDecl> MetadataSerializationPhase::BuildClassDecl(FlatBufferBuilder &builder,
                                                                       const ClassDefinition *astDecl)
{
    const auto className = builder.CreateSharedString(astDecl->Ident()->ToString());
    const auto methods = BuildClassMethods(builder, astDecl);
    const auto fields = BuildClassProperties(builder, astDecl);
    auto const *type = astDecl->TsType()->AsObjectType();
    auto parameters = BuildTypeParams(builder, type->TypeArguments());
    auto [baseKind, base] = astDecl->Super() == nullptr || type->SuperType() == nullptr
                                ? std::make_pair(Metadata::Type_NONE, Offset<> {})
                                : BuildType(builder, type->SuperType());
    auto internalName = builder.CreateSharedString(std::string(astDecl->InternalName()));
    return Metadata::CreateClassDecl(builder, className, methods, fields, 0, parameters, baseKind, base, 0, 0,
                                     internalName, astDecl->IsGlobal());
}

Offset<Metadata::AnnotationDecl> MetadataSerializationPhase::BuildAnnotationDecl(
    FlatBufferBuilder &builder, const ir::AnnotationDeclaration *astDecl)
{
    const auto annotationName = builder.CreateSharedString(astDecl->GetBaseName()->ToString());
    return Metadata::CreateAnnotationDecl(builder, annotationName);
}

Offset<Vector<Offset<Metadata::VarDecl>>> MetadataSerializationPhase::BuildClassProperties(
    FlatBufferBuilder &builder, const ClassDefinition *astDecl)
{
    std::vector<Offset<Metadata::VarDecl>> fields;

    for (const auto elem : astDecl->Body()) {
        if (elem->IsClassProperty()) {
            fields.emplace_back(BuildVarDecl(builder, elem->AsClassProperty()));
        }
    }

    return builder.CreateVector<Offset<Metadata::VarDecl>>(fields);
}

Offset<Vector<Offset<Metadata::FunctionDecl>>> MetadataSerializationPhase::BuildClassMethods(
    FlatBufferBuilder &builder, const ClassDefinition *astDecl)
{
    std::vector<Offset<Metadata::FunctionDecl>> methods;

    for (const auto elem : astDecl->Body()) {
        if (elem->IsMethodDefinition()) {
            methods.emplace_back(BuildFunctionDecl(builder, elem->AsMethodDefinition()));
        }
    }

    return builder.CreateVector<Offset<Metadata::FunctionDecl>>(methods);
}

Offset<> MetadataSerializationPhase::BuildCompoundType(FlatBufferBuilder &builder, const Type *type)
{
    std::vector<uint8_t> typeKinds;
    std::vector<Offset<>> types;
    auto const &components = type->IsTupleType() ? type->AsTupleType()->GetTupleTypesList()
                                                  : type->AsUnionType()->ConstituentTypes();
    for (auto *componentType : components) {
        const auto [componentTypeKind, componentTypeOff] = BuildType(builder, componentType);
        types.emplace_back(componentTypeOff);
        typeKinds.emplace_back(componentTypeKind);
    }
    auto kinds = builder.CreateVector(typeKinds);
    auto values = builder.CreateVector(types);
    if (type->IsTupleType()) {
        return Metadata::CreateTupleType(builder, kinds, values, type->HasTypeFlag(checker::TypeFlag::READONLY)).Union();
    }
    return Metadata::CreateUnionType(builder, kinds, values).Union();
}

Offset<> MetadataSerializationPhase::BuildRefType(FlatBufferBuilder &builder, const checker::ObjectType *type)
{
    auto *declaration = type->GetDeclNode();
    auto name = declaration->IsClassDefinition() ? declaration->AsClassDefinition()->InternalName()
                                                : declaration->AsTSInterfaceDeclaration()->InternalName();
    std::vector<uint8_t> argumentKinds;
    std::vector<Offset<>> arguments;
    for (auto *argument : type->TypeArguments()) {
        auto [kind, value] = BuildType(builder, argument);
        argumentKinds.push_back(kind);
        arguments.push_back(value);
    }
    return Metadata::CreateTypeRef(
               builder, builder.CreateSharedString(std::string(name)),
               builder.CreateVector(argumentKinds), builder.CreateVector(arguments),
               type->IsResizableArrayType() && type->HasTypeFlag(checker::TypeFlag::READONLY))
        .Union();
}

Offset<> MetadataSerializationPhase::BuildTypeParameterType(FlatBufferBuilder &builder,
                                                            const checker::TypeParameter *type)
{
    return Metadata::CreateTypeRef(builder, builder.CreateSharedString(std::string(type->Name()))).Union();
}

static Offset<flatbuffers::String> CallableKindName(FlatBufferBuilder &builder, checker::Signature const *signature)
{
    auto *kind = signature->Kind();
    return kind == nullptr ? 0 : builder.CreateSharedString(std::string(kind->name));
}

std::pair<Metadata::Type, Offset<>> MetadataSerializationPhase::BuildType(FlatBufferBuilder &builder, const Type *type)
{
    if (type->IsArrowType()) {
        auto *signature = type->AsArrowType()->ArrowSignature();
        auto params = BuildValueParams(builder, signature);
        auto [kind, result] = BuildType(builder, signature->ReturnType());
        return {Metadata::Type_Function,
                Metadata::CreateFunctionType(builder, params, kind, result, signature->IsExtensionFunction(),
                                             CallableKindName(builder, signature))
                    .Union()};
    }
    if (type->IsArrayType()) {
        auto *array = type->AsArrayType();
        auto [kind, element] = BuildType(builder, array->ElementType());
        auto name = builder.CreateSharedString(array->IsValueArray() ? "ValueArray" : "FixedArray");
        auto kinds = builder.CreateVector(std::vector<uint8_t> {kind});
        auto arguments = builder.CreateVector(std::vector<Offset<>> {element});
        return {Metadata::Type_Ref,
                Metadata::CreateTypeRef(builder, name, kinds, arguments, type->HasTypeFlag(checker::TypeFlag::READONLY))
                    .Union()};
    }
    if (type->IsUnionType()) {
        return {Metadata::Type::Type_Union, BuildCompoundType(builder, type)};
    }
    if (type->IsTupleType()) {
        return {Metadata::Type::Type_Tuple, BuildCompoundType(builder, type)};
    }
    if (type->IsObjectType()) {
        return {Metadata::Type::Type_Ref, BuildRefType(builder, type->AsObjectType())};
    }

    if (type->IsTypeParameter()) {
        return {Metadata::Type::Type_Ref, BuildTypeParameterType(builder, type->AsTypeParameter())};
    }

    const auto builtinTypeKind = GetBuiltinTypeKind(type);
    ES2PANDA_ASSERT(builtinTypeKind != NOT_BUILTIN_TYPE_KIND);
    return {Metadata::Type::Type_Builtin, Metadata::CreateBuiltinType(builder, builtinTypeKind).Union()};
}

Offset<Metadata::FunctionDecl> MetadataSerializationPhase::BuildFunctionDecl(FlatBufferBuilder &builder,
                                                                             const ir::MethodDefinition *method)
{
    auto const *func = method->Function();
    ES2PANDA_ASSERT(func->Signature() && func->Signature()->ReturnType());
    const auto methodName = builder.CreateSharedString(func->Id()->ToString());
    const auto valueParams = BuildValueParams(builder, func->Signature());
    const auto typeParams = BuildTypeParams(builder, func->Signature()->TypeParams());
    const auto isVoidReturnType =
        func->ReturnTypeAnnotation() && func->ReturnTypeAnnotation()->IsPrimitiveType() &&
        func->ReturnTypeAnnotation()->AsPrimitiveType()->GetPrimitiveType() == ir::PrimitiveKind::VOID;

    // A temporary fix for the void return type because at the current stage, undefined type set instead, as a return
    // type
    const auto [returnTypeKind, returnTypeOff] =
        isVoidReturnType ? std::make_pair(Metadata::Type::Type_Builtin,
                                          Metadata::CreateBuiltinType(builder, Metadata::BuiltinTypeKind_void_).Union())
                         : BuildType(builder, func->Signature()->ReturnType());

    std::vector<Offset<Metadata::FunctionDecl>> overloads;
    for (auto *overload : method->Overloads()) {
        overloads.emplace_back(BuildFunctionDecl(builder, overload));
    }
    const auto overloadList = overloads.empty() ? 0 : builder.CreateVector(overloads);
    return Metadata::CreateFunctionDecl(builder, methodName, returnTypeKind, returnTypeOff,
                                        func->HasAnyModifier(ir::ModifierFlags::STATIC), valueParams, typeParams,
                                        overloadList, CallableKindName(builder, func->Signature()));
}

Offset<Metadata::VarDecl> MetadataSerializationPhase::BuildVarDecl(FlatBufferBuilder &builder,
                                                                   const ir::ClassProperty *var)
{
    const auto returnType = var->TsType();
    const auto varName = builder.CreateSharedString(var->Id()->ToString());
    const auto [returnTypeKind, returnTypeOff] = BuildType(builder, returnType);
    return Metadata::CreateVarDecl(builder, varName, returnTypeKind, returnTypeOff, var->HasAnyModifier(ir::ModifierFlags::STATIC));
}

std::vector<uint8_t> MetadataSerializationPhase::GetMetadataBytes(
    FlatBufferBuilder &builder, const std::vector<Offset<Metadata::ClassDecl>> &classes,
    const std::vector<Offset<Metadata::AnnotationDecl>> &annotations,
    const std::vector<Offset<Metadata::EnumDecl>> &enums)
{
    const auto root = Metadata::CreateRoot(builder, builder.CreateVector<Offset<Metadata::ClassDecl>>(classes),
                                           0,  // interfaces
                                           builder.CreateVector<Offset<Metadata::EnumDecl>>(enums),
                                           builder.CreateVector<Offset<Metadata::AnnotationDecl>>(annotations),
                                           0,  // types
                                           0,  // functions
                                           0,  // properties
                                           0   // variables
    );
    Metadata::FinishRootBuffer(builder, root);
    const auto buf = builder.GetBufferSpan();
    return {buf.begin(), buf.end()};
}

void MetadataSerializationPhase::ProcessStatement(FlatBufferBuilder &builder, const ir::Statement &stmt,
                                                  std::vector<Offset<Metadata::ClassDecl>> &classes,
                                                  std::vector<Offset<Metadata::AnnotationDecl>> &annotations,
                                                  std::vector<Offset<Metadata::EnumDecl>> &enums)
{
    if (stmt.IsClassDeclaration() && stmt.AsClassDeclaration()->Definition()->IsGlobal()) {
        classes.emplace_back(BuildClassDecl(builder, stmt.AsClassDeclaration()->Definition()));
        return;
    }
    if (!ir::IsExported(&stmt) && !ir::IsDefaultExported(&stmt)) {
        return;
    }

    if (stmt.IsClassDeclaration() && stmt.AsClassDeclaration()->Definition()->IsEnumTransformed()) {
        const auto *definition = stmt.AsClassDeclaration()->Definition();
        const auto *enumDecl = definition->OrigEnumDecl();
        const auto kind = GetBuiltinTypeKind(definition->TsType()->AsEnumType()->Underlying());
        const auto payload = Metadata::CreateBuiltinType(builder, kind);
        const auto enumName = builder.CreateSharedString(enumDecl->Key()->ToString());
        std::vector<Offset<flatbuffers::String>> entries;
        for (const auto *member : enumDecl->Members()) {
            entries.emplace_back(builder.CreateSharedString(member->AsTSEnumMember()->Key()->ToString()));
        }
        enums.emplace_back(Metadata::CreateEnumDecl(builder, enumName, builder.CreateVector(entries), payload));
    } else if (stmt.IsAnnotationDeclaration()) {
        annotations.emplace_back(BuildAnnotationDecl(builder, stmt.AsAnnotationDeclaration()));
    } else if (stmt.IsClassDeclaration()) {
        classes.emplace_back(BuildClassDecl(builder, stmt.AsClassDeclaration()->Definition()));
    }
}

std::vector<uint8_t> MetadataSerializationPhase::SerializeModule(const parser::Program &program)
{
    FlatBufferBuilder builder;
    std::vector<Offset<Metadata::ClassDecl>> classes;
    std::vector<Offset<Metadata::AnnotationDecl>> annotations;
    std::vector<Offset<Metadata::EnumDecl>> enums;

    for (auto &stmt : program.Ast()->Statements()) {
        ProcessStatement(builder, *stmt, classes, annotations, enums);
    }
    return GetMetadataBytes(builder, classes, annotations, enums);
}

bool MetadataSerializationPhase::Perform()
{
    if (!Options()->IsEmitMetadata()) {
        return true;
    }
    std::vector<const parser::Program *> programs;
    ProgramsToBeEmittedSelector::Apply(Context(), [&programs](parser::Program *program) {
        if (program->Is<util::ModuleKind::MODULE>()) {
            programs.push_back(program);
        }
    });
    if (programs.size() == 1U) {
        Context()->metadata = SerializeModule(*programs.front());
        return true;
    }
    FlatBufferBuilder builder;
    std::vector<Offset<Metadata::Module>> modules;
    for (auto *program : programs) {
        auto name = builder.CreateString(std::string(program->ModuleName()));
        auto data = builder.CreateVector(SerializeModule(*program));
        modules.push_back(Metadata::CreateModule(builder, name, data));
    }
    auto index = builder.CreateVectorOfSortedTables(&modules);
    auto empty = builder.CreateVector(std::vector<Offset<Metadata::ClassDecl>> {});
    Metadata::RootBuilder root(builder);
    root.add_classes(empty);
    root.add_modules(index);
    Metadata::FinishRootBuffer(builder, root.Finish());
    const auto bytes = builder.GetBufferSpan();
    Context()->metadata.assign(bytes.begin(), bytes.end());
    return true;
}

}  // namespace ark::es2panda::compiler
