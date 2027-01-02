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

#include "annotation.h"
#include "assembly-program.h"
#include "checker/constantValue.h"
#include "checker/typeErasure.h"
#include "checker/types/ets/arrayType.h"
#include "checker/types/ets/enumType.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/signature.h"
#include "checker/types/type.h"
#include "compiler/core/codeGen.h"
#include "compiler/core/runtimeTypeEncoding.h"
#include "compiler/tir/value.h"
#include "emitter.h"
#include "generated/signatures.h"
#include "ir/astNode.h"
#include "ir/astNodeFlags.h"
#include "ir/base/classDefinition.h"
#include "ir/base/classProperty.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/scriptFunction.h"
#include "ir/expression.h"
#include "ir/expressions/arrayExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/statements/annotationDeclaration.h"
#include "ir/statements/annotationUsage.h"
#include "ir/ts/tsInterfaceBody.h"
#include "ir/ts/tsInterfaceDeclaration.h"
#include "parser/program/program.h"
#include "util/es2pandaMacros.h"
#include "util/helpers.h"
#include "util/nameMangler.h"
#include "util/options.h"
#include "varbinder/scope.h"
#include "varbinder/variable.h"

#include <algorithm>
#include <memory>
#include <mutex>
#include <set>
#include <string>
#include <unordered_map>
#include <utility>
#include <vector>

#include "compiler/core/emissionBoundary.h"

namespace ark::es2panda::compiler {
static constexpr auto EXTENSION = panda_file::SourceLang::ETS;

std::string const &Emitter::SourceFile(parser::Program const *program)
{
    auto [it, inserted] = sourceFiles_.try_emplace(program);
    if (inserted) {
        const auto &config = options_.ArkTSConfig();
        auto alias = program->TryRelativeFilePathViaArkTsPaths(config);
        auto &path = it->second;
        path = alias ? std::move(*alias) : program->RelativeFilePath(config);
        std::replace(path.begin(), path.end(), '\\', '/');
    }
    return it->second;
}

lexer::LineIndex const &Emitter::SourceLines(parser::Program const *program)
{
    if (auto *lines = program->CachedLineIndex()) {
        return *lines;
    }
    // Only encoders need to share indexes that diagnostics haven't already built.
    std::lock_guard lock(linesMutex_);
    return sourceLines_.try_emplace(program, util::StringView(program->SourceCode())).first->second;
}

static uint32_t TranslateModifierFlags(ir::ModifierFlags modifierFlags)
{
    uint32_t accessFlags = 0;

    if ((modifierFlags & ir::ModifierFlags::PRIVATE) != 0) {
        accessFlags = ACC_PRIVATE;
    } else if ((modifierFlags & ir::ModifierFlags::PROTECTED) != 0) {
        accessFlags = ACC_PROTECTED;
    } else {
        accessFlags = ACC_PUBLIC;
    }

    if ((modifierFlags & ir::ModifierFlags::STATIC) != 0) {
        accessFlags |= ACC_STATIC;
    }
    if ((modifierFlags & ir::ModifierFlags::FINAL) != 0) {
        accessFlags |= ACC_FINAL;
    }
    // NOTE: should be ModifierFlags::READONLY
    if ((modifierFlags & ir::ModifierFlags::READONLY) != 0) {
        accessFlags |= ACC_READONLY;
    }
    if ((modifierFlags & ir::ModifierFlags::ABSTRACT) != 0) {
        accessFlags |= ACC_ABSTRACT;
    }
    if ((modifierFlags & ir::ModifierFlags::NATIVE) != 0) {
        accessFlags |= ACC_NATIVE;
    }

    return accessFlags;
}

// NOTE(aantipina): Issue #32028
// The Null class has no methods or constructors.
// NOLINTNEXTLINE (fuchsia-statically-constructed-objects, cert-err58-cpp)
static const std::set<std::string> RUNTIME_EMIT_IGNORELIST = {"std.core.Null.<ctor>:void;"};

bool Emitter::HasDependence(std::string_view name) const
{
    return reachable_.count(std::string(name)) != 0;
}

std::string const &Emitter::AddDependence(std::string const &name)
{
    std::lock_guard lock(dependenciesMutex_);
    // A name first discovered in this pass is eligible in the next one.
    return reachable_.try_emplace(name, pass_ + 1U).first->first;
}

bool Emitter::IsNotRequired(std::string const &name, bool external)
{
    if (external) {
        auto it = reachable_.find(name);
        return it == reachable_.end() || it->second != pass_;
    }
    if (RUNTIME_EMIT_IGNORELIST.count(name) != 0) {
        return true;
    }
    AddDependence(name);
    return false;
}

pandasm::Type Emitter::PandasmType(const checker::Type *type, checker::RuntimeTypeUse use)
{
    auto const &view = types_.Use(type, use);
    auto const &base = view.kind == checker::RuntimeType::Kind::ARRAY ? *view.members[0] : view;
    auto name = base.name.Mutf8();
    auto result = EncodeRuntimeType(view);
    if (result.IsObject() && !(result.IsArray() || result.IsUnion()))
        AddDependence(name);
    return result;
}

static std::string ToAssemblerSignature(ir::ScriptFunction const *func)
{
    ES2PANDA_ASSERT(func->Scope() != nullptr && !func->Scope()->InternalName().Empty());
    return func->Scope()->InternalName().Mutf8();
}

static std::string ToAssemblerType(ir::AstNode const *node)
{
    if (node->IsClassDefinition()) {
        return node->AsClassDefinition()->InternalName().Mutf8();
    }
    if (node->IsTSInterfaceDeclaration()) {
        return node->AsTSInterfaceDeclaration()->InternalName().Mutf8();
    }
    if (node->IsAnnotationDeclaration()) {
        return node->AsAnnotationDeclaration()->InternalName().Mutf8();
    }
    ES2PANDA_UNREACHABLE();
}

static uint32_t ComputeAccessFlags(const ir::ScriptFunction *scriptFunc, bool hasImplementation)
{
    uint32_t accessFlags = 0;
    if (!scriptFunc->IsStaticBlock()) {
        const auto *methodDef = util::Helpers::GetContainingClassMethodDefinition(scriptFunc);
        ES2PANDA_ASSERT(methodDef != nullptr);
        accessFlags |= TranslateModifierFlags(methodDef->Modifiers());
    }
    if (scriptFunc->Signature()->HasRestParameter()) {
        accessFlags |= ACC_VARARGS;
    }
    if (scriptFunc->BridgeDeclaration() != nullptr) {
        accessFlags |= ACC_BRIDGE;
    }
    if (!hasImplementation && scriptFunc->Signature()->Owner()->HasObjectFlag(checker::ObjectFlags::INTERFACE)) {
        accessFlags |= ACC_ABSTRACT;
    }
    return accessFlags;
}

pandasm::Function Emitter::GenScriptFunction(const ir::ScriptFunction *scriptFunc, bool external, bool hasImplementation)
{
    auto *paramScope = scriptFunc->Scope()->ParamScope();
    auto func = pandasm::Function(ToAssemblerSignature(scriptFunc), EXTENSION);
    func.params.reserve(paramScope->Params().size());

    for (const auto *var : paramScope->Params()) {
        func.params.emplace_back(PandasmType(var->TsType()), EXTENSION);
        if (!external && var->Declaration()->Node() != nullptr && var->Declaration()->Node()->IsParameterExpression() &&
            var->Declaration()->Node()->AsParameterExpression()->HasAnnotations()) {
            func.params.back().GetOrCreateMetadata()->SetAnnotations(GenCustomAnnotations(
                var->Declaration()->Node()->AsParameterExpression()->Annotations(), var->Name().Mutf8()));
        }
    }

    if (scriptFunc->IsConstructor() || scriptFunc->IsStaticBlock()) {
        func.returnType = pandasm::Type(Signatures::PRIMITIVE_VOID, 0);
    } else {
        func.returnType = PandasmType(scriptFunc->Signature()->ReturnType(), checker::RuntimeTypeUse::RETURN);
    }

    func.metadata->SetAccessFlags(ComputeAccessFlags(scriptFunc, hasImplementation));

    if (scriptFunc->IsConstructor()) {
        func.metadata->SetAttribute(Signatures::CONSTRUCTOR);
    }

    if (external) {
        func.metadata->SetAttribute(Signatures::EXTERNAL);
    } else {
        if (scriptFunc->HasAnnotations()) {
            auto annotations = GenCustomAnnotations(scriptFunc->Annotations(), func.name);
            func.metadata->SetAnnotations(std::move(annotations));
        }
        if (scriptFunc->IsAsyncFunc()) {
            func.metadata->AddAnnotations({GenAnnotationAsync(scriptFunc)});
        }
    }
    return func;
}

Emitter::Emitter(const util::Options &options, const checker::GlobalTypesHolder &globals,
                 const checker::constant::Facts &constants)
    : options_(options), globals_(globals), constants_(constants), prog_(std::make_unique<pandasm::Program>())
{
    prog_->lang = EXTENSION;
}

Emitter::~Emitter() = default;

util::StringView Emitter::FieldReference(const tir::FieldLayout &field)
{
    auto [it, inserted] = fields_.try_emplace(field.declaration);
    if (inserted) {
        auto const &owner = types_.Use(field.owner);
        AddDependence(owner.name.Mutf8());
        it->second.assign(owner.name.Utf8()).append(Signatures::METHOD_SEPARATOR).append(field.name.Utf8());
    }
    return util::StringView(it->second);
}

pandasm::Function *FunctionEmitter::GenFunctionSignature()
{
    auto *function = cg_->RootNode()->AsScriptFunction();
    auto *output = programElement_->SetFunction(cg_->Output().GenScriptFunction(function, false, true));
    output->regsNum = VReg::REG_START - cg_->TotalRegsNum();
    return output;
}
void FunctionEmitter::GenSourceFileDebugInfo(pandasm::Function *func)
{
    const auto *program = cg_->TopScope()->DeclaringProgram();
    func->sourceFile = cg_->Output().SourceFile(program);

    if (!cg_->IsDebug()) {
        return;
    }

    ES2PANDA_ASSERT(cg_->RootNode()->IsScriptFunction());
    auto *fn = cg_->RootNode()->AsScriptFunction();
    bool isInitMethod = fn->Id()->Name().Is(compiler::Signatures::INIT_METHOD);
    // Write source code of whole file into debug-info of init method
    if (isInitMethod) {
        func->sourceCode = util::StringView(program->SourceCode()).Utf8();
    }
}

void Emitter::GenFunction(const ir::ScriptFunction *scriptFunc, bool external)
{
    auto *signature = scriptFunc->Signature();
    if (external && signature == nullptr) {
        return;
    }
    auto name = ToAssemblerSignature(scriptFunc);
    const bool isStatic = signature->HasSignatureFlag(checker::SignatureFlags::STATIC);
    const auto &table = isStatic ? prog_->functionStaticTable : prog_->functionInstanceTable;
    // The compile queue has already installed every local function with a body.
    if (table.count(name) != 0 || IsNotRequired(name, external)) {
        return;
    }
    // An imported default member has an implementation in its producer even without a local body.
    const bool hasImplementation = external && (scriptFunc->HasBody() ||
                                                signature->HasSignatureFlag(checker::SignatureFlags::DEFAULT));
    prog_->AddToFunctionTable(GenScriptFunction(
        scriptFunc, external || scriptFunc->HasAnyModifier(ir::ModifierFlags::DECLARE), hasImplementation));
}
void Emitter::EmitGeneratedCalls()
{
    const auto encodeType = [this](std::string_view name) {
        auto type = pandasm::Type::FromName(name);
        if (type.IsObject() && !type.IsArray() && !type.IsUnion()) {
            AddDependence(type.GetName());
        }
        return type;
    };
    for (const auto &abi : Signatures::BUILTIN_SIGNATURES) {
        const bool isStatic = abi.kind == Signatures::CallKind::STATIC;
        auto const &table = isStatic ? prog_->functionStaticTable : prog_->functionInstanceTable;
        const std::string name(abi.name);
        if (IsNotRequired(name) || table.count(name) != 0) {
            continue;
        }
        auto function = pandasm::Function(name, EXTENSION);
        for (auto param : abi.params) {
            function.params.emplace_back(encodeType(param), EXTENSION);
        }
        function.returnType = encodeType(abi.returnType);
        auto flags = isStatic ? ACC_PUBLIC | ACC_STATIC : ACC_PUBLIC;
        if (abi.isNative) {
            flags |= ACC_NATIVE;
        }
        function.metadata->SetAccessFlags(flags);
        if (abi.kind == Signatures::CallKind::CONSTRUCTOR) {
            function.metadata->SetAttribute(Signatures::CONSTRUCTOR);
        }
        function.metadata->SetAttribute(Signatures::EXTERNAL);
        prog_->AddToFunctionTable(std::move(function));
    }
}

std::unique_ptr<pandasm::Program> Emitter::EmitRecords(const parser::Program *owner,
                                                       const std::vector<RecordSource> &sources)
{
    instructionIds_ = {};
    // Encoded instructions own their names. GenClassField still needs the keys.
    for (auto &[field, name] : fields_) {
        std::string {}.swap(name);
    }
    const auto traverseRecords = [&](bool external) {
        EmitRecordTable(owner, false, external);
        for (const auto &source : sources) {
            if (source.program != owner) {
                EmitRecordTable(source.program, source.external, external);
            }
        }
    };
    traverseRecords(false);
    const auto optLevel = options_.GetOptLevel();
    const bool usesBuilderToString = HasDependence(Signatures::BUILTIN_STRING_BUILDER_TO_STRING);
    if (optLevel != 0) {
        // Runtime inlining can introduce concatenation or builders from another ABC.
        AddDependence(std::string(Signatures::BUILTIN_STRING_BUILDER));
        GenGlobalArrayRecord(pandasm::Type(Signatures::BUILTIN_OBJECT, 1U));
    }
    if (optLevel == 2 && usesBuilderToString) {
        // BCO can turn the builder's constructor argument into an append call.
        AddDependence(std::string(Signatures::BUILTIN_STRING_BUILDER_STRING_LENGTH));
        if (HasDependence(Signatures::BUILTIN_STRING_BUILDER_CTOR_STRING)) {
            AddDependence(std::string(Signatures::BUILTIN_STRING_BUILDER_APPEND_BUILTIN_STRING));
        }
    }
    // The second pass emits only dependencies introduced by the first.
    for (pass_ = 1; pass_ <= 2; ++pass_) {
        traverseRecords(true);
        EmitGeneratedCalls();
        for (const auto *view : types_.Records()) {
            if (view->kind != checker::RuntimeType::Kind::ARRAY) {
                GenSyntheticRuntimeTypeRecord(view->name);
            } else if (!IsNotRequired(view->name.Mutf8())) {
                GenGlobalArrayRecord(EncodeRuntimeType(*view));
            }
        }
        GenSyntheticRuntimeTypeRecord(Signatures::ANY_ASSEMBLY_TYPE);
        GenSyntheticRuntimeTypeRecord(Signatures::UNDEFINED_ASSEMBLY_TYPE);
        // Direct calls and runtime inlining can need a class ID without a source reference.
        for (auto record : Signatures::STDLIB_RECORDS) {
            GenSyntheticRuntimeTypeRecord(util::StringView(record));
        }
    }
    return std::move(prog_);
}

void Emitter::EmitRecordTable(const parser::Program *owner, bool programIsExternal, bool traverseExternals)
{
    // #28197: We should just bailout if programIsExternal is not equal to traverseExternals, but there are
    // some sources which have declare* entities inside non-declare programs
    // Also, HasAnyModifier(ir::ModifierFlags::DECLARE) for entity implies the program is external!
    // after it is fixed, the parameter traverseExternals to be removed
    if (!traverseExternals && programIsExternal) {  // #28197
        return;
    }

    const auto &records = owner->Records();
    for (const auto *annoDecl : records.AnnotationDeclarations()) {
        auto external = programIsExternal || annoDecl->HasAnyModifier(ir::ModifierFlags::DECLARE);
        if (external != traverseExternals) {  // #28197
            continue;
        }
        std::string newBaseName = util::NameMangler::CreateMangledNameForAnnotation(
            util::StringView(owner->ModuleName()).Mutf8(), annoDecl->GetBaseName()->Name().Mutf8());
        GenCustomAnnotationRecord(annoDecl, newBaseName, external);
    }

    for (const auto *classDecl : records.ClassDefinitions()) {
        if (classDecl->IsGlobal() && !classDecl->IsGlobalInitialized()) {
            continue;
        }
        auto external = programIsExternal || classDecl->HasAnyModifier(ir::ModifierFlags::DECLARE);
        if (external != traverseExternals) {  // #28197
            continue;
        }
        GenClassRecord(owner, classDecl, external);
    }

    for (const auto *interfaceDecl : records.InterfaceDeclarations()) {
        auto external = programIsExternal || interfaceDecl->HasAnyModifier(ir::ModifierFlags::DECLARE);
        if (external != traverseExternals) {  // #28197
            continue;
        }
        GenInterfaceRecord(owner, interfaceDecl, external);
    }
}

static checker::TypeFlag ScalarType(const checker::Type *type)
{
    auto *payload = type->IsEnumType() ? type->AsEnumType()->Underlying() : type;
    return payload->Unboxed()->Kind();
}

template <pandasm::Value::Type KIND>
static pandasm::ScalarValue NumericScalar(const checker::constant::Value &value)
{
    auto const &number = std::get<lexer::Number>(value);
    return pandasm::ScalarValue::Create<KIND>(number.GetValueAndCastTo<pandasm::ValueTypeHelperT<KIND>>());
}

static pandasm::ScalarValue CreateScalarValue(const checker::constant::Value &value, checker::TypeFlag type)
{
    using Kind = pandasm::Value::Type;
    switch (type) {
        case checker::TypeFlag::BOOLEAN:
            return pandasm::ScalarValue::Create<Kind::U1>(static_cast<uint8_t>(std::get<bool>(value)));
        case checker::TypeFlag::BYTE:
            return NumericScalar<Kind::I8>(value);
        case checker::TypeFlag::SHORT:
            return NumericScalar<Kind::I16>(value);
        case checker::TypeFlag::INT:
            return NumericScalar<Kind::I32>(value);
        case checker::TypeFlag::LONG:
            return NumericScalar<Kind::I64>(value);
        case checker::TypeFlag::FLOAT:
            return NumericScalar<Kind::F32>(value);
        case checker::TypeFlag::DOUBLE:
            return NumericScalar<Kind::F64>(value);
        case checker::TypeFlag::CHAR:
            return pandasm::ScalarValue::Create<Kind::U16>(std::get<char16_t>(value));
        case checker::TypeFlag::OBJECT:
            return pandasm::ScalarValue::Create<Kind::STRING>(std::get<util::StringView>(value).Mutf8());
        default:
            ES2PANDA_UNREACHABLE();
    }
}

void Emitter::EmitDefaultFieldValue(pandasm::Field &field, const ir::Expression *init, const checker::Type *type)
{
    if (init == nullptr) {
        return;
    }
    auto value = type->IsEnumType() ? constants_.Annotation(init) : constants_.Get(init);
    if (value) {
        field.metadata->SetFieldType(field.type);
        field.metadata->SetValue(CreateScalarValue(*value, ScalarType(type)));
    }
}

void Emitter::GenClassField(const ir::ClassProperty *prop, pandasm::Record &classRecord, bool external)
{
    if ((external && fields_.count(prop) == 0) || prop->BasePropertyVar() != nullptr) {
        return;
    }

    auto field = pandasm::Field(prog_->lang);
    ES2PANDA_ASSERT(prop->Id() != nullptr);
    auto *type = prop->TsType();
    ES2PANDA_ASSERT(type != nullptr);
    field.name = prop->Id()->Name().Mutf8();
    field.type = PandasmType(type);
    field.metadata->SetAccessFlags(TranslateModifierFlags(prop->Modifiers()));

    if (!external && prop->HasAnnotations()) {
        field.metadata->SetAnnotations(GenCustomAnnotations(prop->Annotations(), field.name));
    }

    if (external || prop->HasAnyModifier(ir::ModifierFlags::DECLARE)) {  // #28197
        field.metadata->SetAttribute(Signatures::EXTERNAL);
    } else if (type->IsPrimitiveType() || type->IsStringType()) {
        EmitDefaultFieldValue(field, prop->Value(), type);
    }

    classRecord.fieldList.emplace_back(std::move(field));
}

void Emitter::GenGlobalArrayRecord(pandasm::Type type)
{
    auto const &name = type.GetName();
    if (prog_->recordTable.count(name) != 0) {
        return;
    }
    auto record = pandasm::Record(name, prog_->lang);
    record.metadata->SetAttribute(Signatures::EXTERNAL);
    prog_->AddToRecordTable(std::move(record));
    prog_->arrayTypes.emplace(std::move(type));
}

void Emitter::GenSyntheticRuntimeTypeRecord(util::StringView assemblerType)
{
    std::string name = assemblerType.Mutf8();
    if (IsNotRequired(name)) {
        return;
    }
    if (prog_->recordTable.count(name) != 0) {
        return;
    }
    auto unionRecord = pandasm::Record(name, prog_->lang);
    unionRecord.metadata->SetAttribute(Signatures::EXTERNAL);
    prog_->AddToRecordTable(std::move(unionRecord));
}

void Emitter::GenMethodDefinition(const ir::MethodDefinition *method, bool external)
{
    if (method->BaseOverloadMethod() != nullptr) {
        return;  // A linked declaration is still in the body and is emitted with its group.
    }
    GenFunction(method->Function(), external);
    for (const auto *overload : method->Overloads()) {
        GenFunction(overload->Function(), external);
    }
}

void Emitter::GenInterfaceRecord(const parser::Program *owner, const ir::TSInterfaceDeclaration *interfaceDecl,
                                 bool external)
{
    if (IsNotRequired(ToAssemblerType(interfaceDecl), external)) {
        return;
    }
    auto interfaceRecord = pandasm::Record(ToAssemblerType(interfaceDecl), prog_->lang);

    interfaceRecord.metadata->SetAccessFlags(ACC_PUBLIC | ACC_ABSTRACT | ACC_INTERFACE);
    interfaceRecord.sourceFile = SourceFile(owner);

    // A runtime descriptor can require an external record without any member lookup.
    ES2PANDA_ASSERT(external || interfaceDecl->Scope() != nullptr);
    if (interfaceDecl->Scope() != nullptr) {
        for (const auto *prop : interfaceDecl->Body()->Body()) {
            if (prop->IsMethodDefinition()) {
                GenMethodDefinition(prop->AsMethodDefinition(), external);
            }
        }
    }

    if (external) {
        interfaceRecord.metadata->SetAttribute(Signatures::EXTERNAL);
        prog_->AddToRecordTable(std::move(interfaceRecord));
        return;
    }

    const auto *object = Global(checker::GlobalTypeId::OBJECT_BUILTIN)->AsObjectType();
    interfaceRecord.metadata->SetAttributeValue(Signatures::EXTENDS_ATTRIBUTE,
                                                AddDependence(ToAssemblerType(object->GetDeclNode())));

    for (auto *it : interfaceDecl->TsType()->AsObjectType()->Interfaces()) {
        const auto *declNode = it->GetDeclNode();
        ES2PANDA_ASSERT(declNode->IsTSInterfaceDeclaration());
        interfaceRecord.metadata->SetAttributeValue(
            Signatures::IMPLEMENTS_ATTRIBUTE, AddDependence(ToAssemblerType(declNode->AsTSInterfaceDeclaration())));
    }

    if (interfaceDecl->HasAnnotations()) {
        interfaceRecord.metadata->SetAnnotations(
            GenCustomAnnotations(interfaceDecl->Annotations(), interfaceRecord.name));
    }

    prog_->AddToRecordTable(std::move(interfaceRecord));
}

static uint32_t GetAccessFlags(const ir::ClassDefinition *classDef)
{
    uint32_t accessFlags = ACC_PUBLIC;
    if (classDef->HasAnyModifier(ir::ModifierFlags::ABSTRACT)) {
        accessFlags |= ACC_ABSTRACT;
    } else if (classDef->HasAnyModifier(ir::ModifierFlags::FINAL)) {
        accessFlags |= ACC_FINAL;
    }

    if (classDef->HasAnyModifier(ir::ModifierFlags::STATIC)) {
        accessFlags |= ACC_STATIC;
    }

    return accessFlags;
}

void Emitter::GenClassRecord(const parser::Program *owner, const ir::ClassDefinition *classDef, bool external)
{
    auto name = ToAssemblerType(classDef);
    if (IsNotRequired(name, external)) {
        return;
    }
    // NOTE(vpukhov): #28197: some records are emitted twice, remove the workaround
    if (prog_->recordTable.count(name) != 0) {
        return;
    }
    auto classRecord = pandasm::Record(std::move(name), prog_->lang);
    uint32_t accessFlags = GetAccessFlags(classDef);
    if (classDef->IsGlobal()) {
        accessFlags |= ACC_MODULE;
    }
    if (classDef->IsEnumTransformed()) {
        accessFlags |= ACC_ENUM;
    }
    classRecord.metadata->SetAccessFlags(accessFlags);
    classRecord.sourceFile = SourceFile(owner);
    ES2PANDA_ASSERT(external || classDef->Scope() != nullptr);
    if (classDef->IsModule() && owner->Declarations() != nullptr && classDef->Scope() != nullptr) {
        // Loaded declaration units share a scope, but each has its own syntax tree.
        const auto *scope = classDef->Scope()->AsClassScope();
        std::vector<const ir::ClassProperty *> fields;
        for (auto const &[_, binding] : scope->StaticFieldScope()->Bindings()) {
            const auto *field = binding->Declaration()->Node()->AsClassProperty();
            if (fields_.count(field) != 0) {
                fields.push_back(field);
            }
        }
        // The scope's insertion order reflects client demand. Keep field
        // references in the same order as in the producer's declaration.
        std::sort(fields.begin(), fields.end(), [](auto *left, auto *right) {
            return left->Start().index < right->Start().index;
        });
        for (auto *field : fields) {
            GenClassField(field, classRecord, external);
        }
        for (auto const &[_, method] : scope->StaticMethodScope()->Bindings()) {
            const auto *node = method->Declaration()->Node();
            if (node->IsMethodDefinition()) {
                GenMethodDefinition(node->AsMethodDefinition(), external);
            }
        }
    } else if (classDef->Scope() != nullptr) {
        for (const auto *prop : classDef->Body()) {
            if (prop->IsClassProperty()) {
                GenClassField(prop->AsClassProperty(), classRecord, external);
            } else if (prop->IsMethodDefinition()) {
                GenMethodDefinition(prop->AsMethodDefinition(), external);
            }
        }
    }

    if (external) {
        classRecord.metadata->SetAttribute(Signatures::EXTERNAL);
        prog_->AddToRecordTable(std::move(classRecord));
        return;
    }

    auto const type = classDef->TsType()->AsObjectType();
    if (type->SuperType() != nullptr) {
        classRecord.metadata->SetAttributeValue(Signatures::EXTENDS_ATTRIBUTE,
                                                AddDependence(ToAssemblerType(type->SuperType()->GetDeclNode())));
    }

    for (auto *it : type->Interfaces()) {
        classRecord.metadata->SetAttributeValue(
            Signatures::IMPLEMENTS_ATTRIBUTE,
            AddDependence(ToAssemblerType(it->GetDeclNode()->AsTSInterfaceDeclaration())));
    }

    std::vector<pandasm::AnnotationData> annotations;
    if (classDef->HasAnnotations()) {
        annotations = GenCustomAnnotations(classDef->Annotations(), classRecord.name);
    }
    if (classDef->ReferencedMethod().method != nullptr) {
        annotations.emplace_back(GenAnnotationFunctionalReference(classDef));
    }
    if (classDef->IsNamespaceTransformed()) {
        // Only top-level modules belong in the ABC export index. Namespaces use a marker instead of ACC_MODULE.
        annotations.emplace_back(AddDependence(std::string {Signatures::ARKRUNTIME_ANNOTATION_MODULE}));
    }
    classRecord.metadata->SetAnnotations(std::move(annotations));
    prog_->AddToRecordTable(std::move(classRecord));
}

static void EmitAnnotationArrayElement(const checker::constant::Facts &constants, const checker::Type *elementType,
                                       const ir::Expression *elem, std::vector<pandasm::LiteralArray::Literal> &literals)
{
    auto value = constants.Annotation(elem);
    ES2PANDA_ASSERT(value.has_value());
    using Tag = panda_file::LiteralTag;
    auto emit = [&literals](Tag tag, auto data) {
        literals.emplace_back(pandasm::LiteralArray::Literal {Tag::TAGVALUE, static_cast<uint8_t>(tag)});
        literals.emplace_back(pandasm::LiteralArray::Literal {tag, data});
    };
    if (auto *text = std::get_if<util::StringView>(&*value)) {
        return emit(Tag::STRING, text->Mutf8());
    }
    auto *type = elem->TsType()->IsEnumType() ? elem->TsType() : elementType;
    switch (ScalarType(type)) {
        case checker::TypeFlag::BOOLEAN:
            return emit(Tag::BOOL, std::get<bool>(*value));
        case checker::TypeFlag::CHAR:
            return emit(Tag::INTEGER, static_cast<uint32_t>(std::get<char16_t>(*value)));
        case checker::TypeFlag::BYTE:
        case checker::TypeFlag::SHORT:
        case checker::TypeFlag::INT:
            return emit(Tag::INTEGER, std::get<lexer::Number>(*value).GetValueAndCastTo<uint32_t>());
        case checker::TypeFlag::LONG:
            return emit(Tag::BIGINT, std::get<lexer::Number>(*value).GetValueAndCastTo<uint64_t>());
        case checker::TypeFlag::FLOAT:
            return emit(Tag::FLOAT, std::get<lexer::Number>(*value).GetValueAndCastTo<float>());
        case checker::TypeFlag::DOUBLE:
            return emit(Tag::DOUBLE, std::get<lexer::Number>(*value).GetDouble());
        default:
            ES2PANDA_UNREACHABLE();
    }
}

std::string Emitter::EmitAnnotationArray(const std::string &baseName, const ir::ClassProperty *prop,
                                         const ir::Expression *value)
{
    auto const &elements = value->AsArrayExpression()->Elements();
    std::vector<pandasm::LiteralArray::Literal> literals;
    literals.reserve(elements.size() * 2U);
    auto *elementType = prop->TsType()->AsArrayType()->ElementType();
    for (const auto *element : elements) {
        EmitAnnotationArrayElement(constants_, elementType, element, literals);
    }
    auto fieldName = util::NameMangler::AppendToAnnotationName(baseName, prop->Id()->Name().Mutf8());
    auto name = util::NameMangler::AppendToAnnotationName(fieldName, std::to_string(prog_->literalarrayTable.size()));
    prog_->AddToLiteralArrayTable(std::move(literals), name);
    return name;
}

void Emitter::GenCustomAnnotationProp(const ir::ClassProperty *prop, const std::string &baseName,
                                      pandasm::Record &record, bool external)
{
    auto field = pandasm::Field(prog_->lang);
    auto *type = prop->TsType();
    ES2PANDA_ASSERT(prop->Id() != nullptr);
    field.name = prop->Id()->Name().Mutf8();
    field.type = PandasmType(type);
    field.metadata->SetAccessFlags(TranslateModifierFlags(prop->Modifiers()));

    if (external) {
        field.metadata->SetAttribute(Signatures::EXTERNAL);
    } else if (type->IsPrimitiveType() || type->IsStringType() || type->IsEnumType()) {
        EmitDefaultFieldValue(field, prop->Value(), type);
    } else if (type->IsArrayType()) {
        AddDependence(field.type.GetName());
        if (prop->Value() != nullptr) {
            auto name = EmitAnnotationArray(baseName, prop, prop->Value());
            field.metadata->SetValue(pandasm::ScalarValue::Create<pandasm::Value::Type::LITERALARRAY>(name));
        }
    } else {
        ES2PANDA_UNREACHABLE();
    }
    record.fieldList.emplace_back(std::move(field));
}

void Emitter::GenCustomAnnotationRecord(const ir::AnnotationDeclaration *annoDecl, const std::string &baseName,
                                        bool external)
{
    if (IsNotRequired(ToAssemblerType(annoDecl), external)) {
        return;
    }
    auto annoRecord = pandasm::Record(ToAssemblerType(annoDecl), prog_->lang);

    if (external) {
        annoRecord.metadata->SetAttribute(Signatures::EXTERNAL);
    }

    uint32_t accessFlags = ACC_PUBLIC | ACC_ABSTRACT | ACC_ANNOTATION;
    annoRecord.metadata->SetAccessFlags(accessFlags);
    annoRecord.sourceFile = SourceFile(annoDecl->Scope()->DeclaringProgram());
    for (auto *it : annoDecl->Properties()) {
        auto *field = it->AsClassProperty();
        // An external annotation reference needs its record identity. Its
        // producer owns the fields, which may never be checked in this input.
        if (!external || field->TsType() != nullptr) {
            GenCustomAnnotationProp(field, baseName, annoRecord, external);
        }
    }

    prog_->AddToRecordTable(std::move(annoRecord));
}

pandasm::AnnotationElement Emitter::GenCustomAnnotationElement(const ir::ClassProperty *prop, const std::string &baseName)
{
    const auto *init = prop->Value();
    const auto *type = init->TsType();
    if (type->IsArrayType()) {
        auto name = EmitAnnotationArray(baseName, prop, init);
        return {prop->Id()->Name().Mutf8(), std::make_unique<pandasm::ScalarValue>(
                                               pandasm::ScalarValue::Create<pandasm::Value::Type::STRING>(name))};
    }
    auto value = constants_.Annotation(init);
    ES2PANDA_ASSERT(value && prop->Id() != nullptr);
    auto *slot = prop->TsType();
    if (slot == nullptr && prop->Id()->Variable() != nullptr) {
        slot = prop->Id()->Variable()->TsType();
    }
    auto kind = ScalarType(slot == nullptr || type->IsEnumType() ? type : slot);
    return {prop->Id()->Name().Mutf8(), std::make_unique<pandasm::ScalarValue>(CreateScalarValue(*value, kind))};
}

pandasm::AnnotationData Emitter::GenCustomAnnotation(const ir::AnnotationUsage *anno, const std::string &baseName)
{
    auto *annoDecl = anno->Declaration();
    ES2PANDA_ASSERT(annoDecl != nullptr);
    pandasm::AnnotationData annotation(AddDependence(ToAssemblerType(annoDecl)));
    if (annoDecl->IsImportDeclaration()) {
        auto annoRecord = pandasm::Record(ToAssemblerType(annoDecl), prog_->lang);
        annoRecord.metadata->SetAttribute(Signatures::EXTERNAL);
        uint32_t accessFlags = ACC_PUBLIC | ACC_ABSTRACT | ACC_ANNOTATION;
        annoRecord.metadata->SetAccessFlags(accessFlags);
        prog_->AddToRecordTable(std::move(annoRecord));
    }

    auto const &arguments = anno->Properties();
    for (auto *prop : arguments) {
        annotation.AddElement(GenCustomAnnotationElement(prop->AsClassProperty(), baseName));
    }
    if (arguments.size() == 1 &&
        arguments.front()->AsClassProperty()->Id()->Name() == Signatures::ANNOTATION_KEY_VALUE) {
        return annotation;
    }

    for (auto *property : annoDecl->Properties()) {
        auto *field = property->AsClassProperty();
        auto name = field->Id()->Name();
        if (field->Value() != nullptr && std::none_of(arguments.begin(), arguments.end(), [name](auto *argument) {
                return argument->AsClassProperty()->Id()->Name() == name;
            })) {
            annotation.AddElement(GenCustomAnnotationElement(field, baseName));
        }
    }
    return annotation;
}

std::vector<pandasm::AnnotationData> Emitter::GenCustomAnnotations(
    const ArenaVector<ir::AnnotationUsage *> &annotationUsages, const std::string &baseName)
{
    std::vector<pandasm::AnnotationData> annotations;
    for (const auto *anno : annotationUsages) {
        auto *annoDecl = anno->Declaration();
        ES2PANDA_ASSERT(annoDecl != nullptr);
        if (!annoDecl->IsSourceRetention()) {
            std::string newBaseName = util::NameMangler::CreateMangledNameForAnnotation(
                baseName, anno->GetBaseName()->Name().Mutf8());
            annotations.emplace_back(GenCustomAnnotation(anno, newBaseName));
        }
    }
    return annotations;
}

pandasm::AnnotationData Emitter::GenAnnotationFunctionalReference(const ir::ClassDefinition *classDef)
{
    AddDependence(std::string(Signatures::ARKRUNTIME_ANNOTATION_FUNCTIONAL_REFERENCE));
    pandasm::AnnotationData functionalReference(Signatures::ARKRUNTIME_ANNOTATION_FUNCTIONAL_REFERENCE);
    auto const &reference = classDef->ReferencedMethod();
    const ir::MethodDefinition *method = reference.method;
    auto name = ToAssemblerSignature(method->Function());
    AddDependence(ToAssemblerType(method->Function()->Signature()->Owner()->GetDeclNode()));
    AddDependence(name);
    functionalReference.AddElement(pandasm::AnnotationElement(
        Signatures::ANNOTATION_KEY_VALUE,
        std::make_unique<pandasm::ScalarValue>(pandasm::ScalarValue::Create<pandasm::Value::Type::METHOD>(
            name, method->HasAnyModifier(ir::ModifierFlags::STATIC)))));
    if (reference.isSuper) {
        functionalReference.AddElement(pandasm::AnnotationElement(
            "direct",
            std::make_unique<pandasm::ScalarValue>(pandasm::ScalarValue::Create<pandasm::Value::Type::U1>(true))));
    }
    return functionalReference;
}

pandasm::AnnotationData Emitter::GenAnnotationAsync(const ir::ScriptFunction *scriptFunc)
{
    AddDependence(std::string(Signatures::ARKRUNTIME_ANNOTATION_ASYNC));
    const auto *asyncFunc = options_.IsStacklessCoros() ? scriptFunc : scriptFunc->AsyncPairMethod();
    ES2PANDA_ASSERT(asyncFunc);
    pandasm::AnnotationData ann(Signatures::ARKRUNTIME_ANNOTATION_ASYNC);
    pandasm::AnnotationElement value(
        Signatures::ANNOTATION_KEY_VALUE,
        std::make_unique<pandasm::ScalarValue>(
            pandasm::ScalarValue::Create<pandasm::Value::Type::METHOD>(ToAssemblerSignature(asyncFunc))));
    ann.AddElement(std::move(value));
    return ann;
}

}  // namespace ark::es2panda::compiler
