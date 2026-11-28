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
#include "checker/checker.h"
#include "checker/typeErasure.h"
#include "checker/types/ets/arrayType.h"
#include "checker/types/ets/enumType.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/globalTypesHolder.h"
#include "checker/types/signature.h"
#include "checker/types/type.h"
#include "compiler/base/catchTable.h"
#include "compiler/core/codeGen.h"
#include "compiler/core/runtimeTypeEncoding.h"
#include "emitter.h"
#include "generated/signatures.h"
#include "ir/astNode.h"
#include "ir/astNodeFlags.h"
#include "ir/base/classDefinition.h"
#include "ir/base/classProperty.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/scriptFunction.h"
#include "ir/ets/module.h"
#include "ir/expression.h"
#include "ir/expressions/arrayExpression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/literal.h"
#include "ir/expressions/literals/booleanLiteral.h"
#include "ir/expressions/literals/charLiteral.h"
#include "ir/expressions/literals/numberLiteral.h"
#include "ir/expressions/memberExpression.h"
#include "ir/statements/annotationDeclaration.h"
#include "ir/statements/annotationUsage.h"
#include "ir/ts/tsEnumMember.h"
#include "ir/ts/tsInterfaceBody.h"
#include "ir/ts/tsInterfaceDeclaration.h"
#include "ir/ts/tsTypeParameter.h"
#include "ir/typeNode.h"
#include "parser/program/program.h"
#include "public/public.h"
#include "util/es2pandaMacros.h"
#include "util/helpers.h"
#include "util/nameMangler.h"
#include "varbinder/binder.h"

#include <algorithm>
#include <memory>
#include <mutex>
#include <set>
#include <string>
#include <unordered_set>
#include <utility>

namespace ark::es2panda::compiler {
static constexpr auto EXTENSION = panda_file::SourceLang::ETS;

// Normalize path separators: convert backslashes to forward slashes
std::string Emitter::NormalizePathSeparators(std::string_view path)
{
    std::string normalized(path);
    std::replace(normalized.begin(), normalized.end(), '\\', '/');
    return normalized;
}

std::string Emitter::GetNormalizedSourceFilePath(const public_lib::Context *context)
{
    std::string relativePath = std::string {context->parserProgram->Binder()->Program()->RelativeFilePath(context)};
    return NormalizePathSeparators(relativePath);
}

std::string Emitter::GetNormalizedSourceFilePath(const CodeGen *cg)
{
    return GetNormalizedSourceFilePath(cg->Context());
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

namespace detail {

// #29438
// NOLINTNEXTLINE (fuchsia-statically-constructed-objects, cert-err58-cpp)
static const std::unordered_set<std::string> ALWAYS_EMIT_RECORDS_LIST {
    // Necessary for SimplifyStringBuilder optimization in BCO mode only.
    // In JIT/AOT we use stringLength field instead of get-stringLength method
    // We need to emit std.core.StringBuilder too because
    // without it we can't emit methods of this object
    "std.core.StringBuilder", "std.core.StringBuilder.%%get-stringLength:i32;"};

// NOTE(aantipina): Issue #32028
// The Null class has no methods or constructors.
// NOLINTNEXTLINE (fuchsia-statically-constructed-objects, cert-err58-cpp)
static const std::set<std::string> RUNTIME_EMIT_IGNORELIST = {"std.core.Null.<ctor>:void;"};

class EmitterDependencies final {
public:
    explicit EmitterDependencies(int optLevel)
    {
        if (optLevel != 0) {
            reachable_ = ALWAYS_EMIT_RECORDS_LIST;
        }
    }
    NO_COPY_SEMANTIC(EmitterDependencies);
    NO_MOVE_SEMANTIC(EmitterDependencies);

    inline const std::string &AddDependence(std::string const &str)
    {
        std::lock_guard lock(mutex_);
        reachable_.insert(str);
        return str;
    }

    bool IsNotRequired(std::string const &str, bool isExternal = true)
    {
        if (isExternal) {
            return toEmit_.find(str) == toEmit_.end();
        }
        if (RUNTIME_EMIT_IGNORELIST.find(str) != RUNTIME_EMIT_IGNORELIST.end()) {
            return true;
        }
        AddDependence(str);
        return false;
    }

    void ProcessToEmitExternal()
    {
        toEmit_ = reachable_;
    }

    void ProceedToEmitExternalDelta()
    {
        if (reachable_.size() == toEmit_.size()) {
            toEmit_.clear();
            return;
        }

        std::unordered_set<std::string> diff;

        for (auto &e : reachable_) {
            if (toEmit_.find(e) == toEmit_.end()) {
                diff.insert(e);
            }
        }
        std::swap(toEmit_, diff);
    }
    ~EmitterDependencies() = default;

private:
    std::mutex mutex_;
    std::unordered_set<std::string> reachable_ {};
    std::unordered_set<std::string> toEmit_ {};
};

}  // namespace detail

static pandasm::Type PandasmType(detail::EmitterDependencies *dependencies, Emitter *emitter, checker::Type const *type,
                                 checker::RuntimeTypeUse use = checker::RuntimeTypeUse::VALUE)
{
    auto const &view = checker::RuntimeTypeQuery(type->Domain()).GetForEmission(type, use);
    auto const &base = view.kind == checker::RuntimeType::Kind::ARRAY ? *view.members[0] : view;
    auto name = base.name.Mutf8();
    auto result = EncodeRuntimeType(view);
    if (result.IsObject() && !(result.IsArray() || result.IsUnion()))
        emitter->AddDependence(dependencies, name);
    return result;
}

static std::string ToAssemblerSignature(ir::ScriptFunction const *func)
{
    auto name = func->Scope()->InternalName().Mutf8();
    // NOTE(vpukhov): lazy property checks may result in synthethic functions with no signature set
    return !name.empty() ? name : "##### poison #####";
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

static uint32_t ComputeAccessFlags(const ir::ScriptFunction *scriptFunc)
{
    uint32_t accessFlags = 0;
    if (!scriptFunc->IsStaticBlock()) {
        const auto *methodDef = util::Helpers::GetContainingClassMethodDefinition(scriptFunc);
        ES2PANDA_ASSERT(methodDef != nullptr);
        accessFlags |= TranslateModifierFlags(methodDef->Modifiers());
    }
    if (scriptFunc->HasRestParameter()) {
        accessFlags |= ACC_VARARGS;
    }
    if (scriptFunc->BridgeDeclaration() != nullptr) {
        accessFlags |= ACC_BRIDGE;
    }
    if (!scriptFunc->HasBody() && scriptFunc->Signature()->Owner()->HasObjectFlag(checker::ObjectFlags::INTERFACE)) {
        accessFlags |= ACC_ABSTRACT;
    }
    return accessFlags;
}

static pandasm::Function GenScriptFunction(detail::EmitterDependencies *dependencies, const ir::ScriptFunction *scriptFunc, Emitter *emitter, bool external)
{
    auto *paramScope = scriptFunc->Scope()->ParamScope();
    auto func = pandasm::Function(ToAssemblerSignature(scriptFunc), EXTENSION);
    func.params.reserve(paramScope->Params().size());

    for (const auto *var : paramScope->Params()) {
        func.params.emplace_back(PandasmType(dependencies, emitter, var->TsType()), EXTENSION);
        if (!external && var->Declaration()->Node() != nullptr && var->Declaration()->Node()->IsParameterExpression() &&
            var->Declaration()->Node()->AsParameterExpression()->HasAnnotations()) {
            func.params.back().GetOrCreateMetadata()->SetAnnotations(emitter->GenCustomAnnotations(dependencies,
                var->Declaration()->Node()->AsParameterExpression()->Annotations(), var->Name().Mutf8()));
        }
    }

    if (scriptFunc->IsConstructor() || scriptFunc->IsStaticBlock()) {
        func.returnType = pandasm::Type(Signatures::PRIMITIVE_VOID, 0);
    } else {
        func.returnType =
            PandasmType(dependencies, emitter, scriptFunc->Signature()->ReturnType(), checker::RuntimeTypeUse::RETURN);
    }

    func.metadata->SetAccessFlags(ComputeAccessFlags(scriptFunc));

    if (scriptFunc->IsConstructor()) {
        func.metadata->SetAttribute(Signatures::CONSTRUCTOR);
    }

    if (external) {
        func.metadata->SetAttribute(Signatures::EXTERNAL);
    } else {
        if (scriptFunc->HasAnnotations()) {
            auto annotations = emitter->GenCustomAnnotations(dependencies, scriptFunc->Annotations(), func.name);
            func.metadata->SetAnnotations(std::move(annotations));
        }
        if (scriptFunc->IsAsyncFunc()) {
            // callee does not tolerate constness
            func.metadata->AddAnnotations({
                emitter->GenAnnotationAsync(dependencies, const_cast<ir::ScriptFunction *>(scriptFunc)),
            });
        }
    }
    return func;
}

Emitter::Emitter(const public_lib::Context *context) : context_(context)
{
    prog_ = new pandasm::Program();
}

Emitter::~Emitter()
{
    delete prog_;
}

std::string const &Emitter::AddDependence(detail::EmitterDependencies *dependencies, std::string const &str)
{
    ES2PANDA_ASSERT(dependencies != nullptr);
    return dependencies->AddDependence(str);
}

static parser::Program *GetProgram(ir::AstNode *node)
{
    while (node->Parent() != nullptr) {
        node = node->Parent();
    }
    return node->AsModule()->Program();
}

bool FunctionEmitter::IsEmissionRequired(ir::ScriptFunction *func, parser::Program *globalProgram)
{
    auto *scriptFunc = func;
    if (scriptFunc->IsExternal() || scriptFunc->Signature()->Owner()->GetDeclNode()->HasAnyModifier(ir::ModifierFlags::DECLARE)) {
        return false;
    }

    auto varbinder = globalProgram->Binder();

    // NOTE(vpukhov): #28197: remove emitter-related things from the Varbinder and Program
    // CompileQueue::Schedule enqueues external functions for compilation, so we have to filter them out
    auto program = GetProgram(scriptFunc->Signature()->Owner()->GetDeclNode());
    bool programIsExternal =
        !(varbinder->IsGenStdLib() || program->IsBuiltSimultaneously() || program == globalProgram ||
          varbinder->GetExternalRecordTable().at(program) == varbinder->GetGlobalRecordTable());
    return !programIsExternal;
}

pandasm::Function *FunctionEmitter::GenFunctionSignature()
{
    auto *emitter = Cg()->Context()->emitter;
    auto *dependencies = Cg()->Dependencies();
    auto func = GenScriptFunction(dependencies, Cg()->RootNode()->AsScriptFunction(), emitter, false);

    auto *funcElement = new pandasm::Function(func.name, func.language);
    *funcElement = std::move(func);
    GetProgramElement()->SetSrcFunction(const_cast<ir::ScriptFunction *>(Cg()->RootNode()->AsScriptFunction()));
    GetProgramElement()->SetFunction(funcElement);
    funcElement->regsNum = VReg::REG_START - Cg()->TotalRegsNum();

    return funcElement;
}

void FunctionEmitter::GenVariableSignature(pandasm::debuginfo::LocalVariable &variableDebug,
                                           [[maybe_unused]] varbinder::LocalVariable *variable) const
{
    variableDebug.signature = Signatures::ANY;
    variableDebug.signatureType = Signatures::ANY;
}

void FunctionEmitter::GenSourceFileDebugInfo(pandasm::Function *func)
{
    auto *program = GetProgram(const_cast<ir::AstNode *>(Cg()->RootNode()));
    {
        // LEGACY: the lazy path cache allocates in the program's shared arena.
        // Record encoding runs outside instruction selection's checker lock;
        // concurrent cache misses can corrupt that arena or read a partially
        // constructed string. Use the same lock as other checking-arena users,
        // including for the cache read. The rest of record encoding stays local.
        std::lock_guard<std::recursive_mutex> lock(*Cg()->Context()->GetChecker()->Mutex());
        func->sourceFile = Emitter::NormalizePathSeparators(program->GetCachedRelativeFilePath(Cg()->Context()));
    }

    if (!Cg()->IsDebug()) {
        return;
    }

    ES2PANDA_ASSERT(Cg()->RootNode()->IsScriptFunction());
    auto *fn = Cg()->RootNode()->AsScriptFunction();
    bool isInitMethod = fn->Id()->Name().Is(compiler::Signatures::INIT_METHOD);
    // Write source code of whole file into debug-info of init method
    if (isInitMethod) {
        func->sourceCode = SourceCode().Utf8();
    }
}

void FunctionEmitter::GenFunctionAnnotations([[maybe_unused]] pandasm::Function *func)
{
    auto emitter = static_cast<const CodeGen *>(Cg())->Emitter();
    auto *dependencies = Cg()->Dependencies();
    for (const auto *catchBlock : Cg()->CatchList()) {
        emitter->AddDependence(dependencies, catchBlock->Exception());
    }
}

void Emitter::GenFunction(detail::EmitterDependencies *dependencies, ir::ScriptFunction const *scriptFunc, bool external)
{
    if (!external && scriptFunc->Body() != nullptr) {
        return;  // was already produced by codegen
    }
    auto name = ToAssemblerSignature(scriptFunc);
    if (dependencies->IsNotRequired(name, external)) {
        return;
    }

    auto func = GenScriptFunction(dependencies, scriptFunc, this, external || scriptFunc->HasAnyModifier(ir::ModifierFlags::DECLARE));  // #28197
    if (scriptFunc->Signature()->HasSignatureFlag(checker::SignatureFlags::STATIC) &&
        Program()->functionStaticTable.find(name) != Program()->functionStaticTable.cend()) {
        return;
    }
    if (!scriptFunc->Signature()->HasSignatureFlag(checker::SignatureFlags::STATIC) &&
        Program()->functionInstanceTable.find(name) != Program()->functionInstanceTable.cend()) {
        return;
    }

    Program()->AddToFunctionTable(std::move(func));
}

std::unordered_map<std::string, std::unique_ptr<ark::pandasm::Program>> Emitter::EmitRecordsSimultIncMode()
{
    ES2PANDA_ASSERT(Context()->config->options->GetCompilationMode() == CompilationMode::SIMULTANEOUS_INCREMENTAL);

    auto *varbinder = Context()->parserProgram->Binder();
    ES2PANDA_ASSERT(varbinder->Program() == Context()->parserProgram);
    ES2PANDA_ASSERT(varbinder->Program()->Is<util::ModuleKind::SIMULT_MAIN>());

    // NOTE(mshimenkov): Treat every 'direct' external source as the main module and emit records for it.
    // In simultaneous mode every 'direct' external source is a separate program
    const auto &programsHolder = Context()->parserProgram->GetExternalDecls()->Direct();
    std::unordered_map<std::string, std::unique_ptr<pandasm::Program>> outProgsHolder = {};
    outProgsHolder.reserve(programsHolder.size());

    for (const auto &[path, prog] : programsHolder) {
        ES2PANDA_ASSERT(prog->IsBuiltSimultaneously());

        auto pandasmProg = std::unique_ptr<pandasm::Program>(GetOrCreatePandasmProgram(prog));

        SetProgram(pandasmProg.get());
        varbinder->SetProgram(prog);
        varbinder->SetGlobalRecordTable(prog->GetRecordTable());
        auto *dependencies = DependenciesForProgram(prog);

        EmitRecordsImpl(dependencies, true);
        DumpDebugInfo();

        auto abcPath = Context()->parser->GetImportPathManager()->FormAbcFilePath(prog->GetImportInfo());
        outProgsHolder.emplace(abcPath, std::move(pandasmProg));
    }

    return outProgsHolder;
}

void Emitter::EmitRecordsImpl(detail::EmitterDependencies *dependencies, bool isIncrementalBuild)
{
    auto *varbinder = Context()->parserProgram->Binder();

    Program()->lang = EXTENSION;
    if (Context()->config->options->GetOptLevel() != 0) {
        // StringBuilder buffer optimization can introduce Object[] even when
        // no source expression uses arrays. Register its runtime descriptor
        // explicitly; incidental queries while checking or adapting imported
        // signatures must not determine which optimizer dependencies are emitted.
        auto *checker = Context()->GetChecker();
        auto *buffer = checker->CreateArrayType(checker->GlobalObjectType());
        auto const &view = checker::RuntimeTypeQuery(checker->Types()).GetForEmission(buffer);
        dependencies->AddDependence(view.name.Mutf8());
    }
    auto const traverseRecords = [this, dependencies, varbinder, isIncrementalBuild](bool traverseExternals) {
        EmitRecordTable(dependencies, varbinder->GetGlobalRecordTable(), false, traverseExternals);

        auto *saveProgram = varbinder->Program();
        auto *saveRecordTable = varbinder->GetRecordTable();

        for (auto [extProg, recordTable] : varbinder->GetExternalRecordTable()) {
            if (recordTable == varbinder->GetGlobalRecordTable()) {
                continue;
            }
            bool programIsExternal = !(varbinder->IsGenStdLib());
            if (!isIncrementalBuild) {
                // Emit records from other programs built simultaneously as well
                programIsExternal &= !extProg->IsBuiltSimultaneously();
            }
            varbinder->SetProgram(extProg);
            varbinder->SetRecordTable(recordTable);
            EmitRecordTable(dependencies, recordTable, programIsExternal, traverseExternals);
        }

        varbinder->SetProgram(saveProgram);
        varbinder->SetRecordTable(saveRecordTable);

        if (traverseExternals) {
            const auto *checker = Context()->GetChecker();
            checker::RuntimeTypeQuery query(checker->Types());
            for (auto *view : query.Records()) {
                if (view->kind == checker::RuntimeType::Kind::ARRAY)
                    GenGlobalArrayRecord(dependencies, *view);
                else
                    GenSyntheticRuntimeTypeRecord(dependencies, view->name);
            }
            for (auto *constructor : query.ArrayConstructors())
                GenGlobalArrayConstructor(dependencies, *constructor);
            GenSyntheticRuntimeTypeRecord(dependencies, Signatures::ANY_ASSEMBLY_TYPE);
            GenSyntheticRuntimeTypeRecord(dependencies, Signatures::UNDEFINED_ASSEMBLY_TYPE);
        }
    };

    // compile non-external dependencies
    traverseRecords(false);
    dependencies->ProcessToEmitExternal();
    // compile external dependencies
    traverseRecords(true);                        // initial pass, which contributes to the difference
    dependencies->ProceedToEmitExternalDelta();  // compute the difference
    traverseRecords(true);                        // re-run the pass
}

void Emitter::EmitRecords()
{
    ES2PANDA_ASSERT(Context()->parserProgram->Binder()->CheckRecordTablesConsistency());
    return EmitRecordsImpl(DependenciesForProgram(Context()->parserProgram));
}

void Emitter::EmitRecordTable(detail::EmitterDependencies *dependencies, varbinder::RecordTable *table, bool programIsExternal, bool traverseExternals)
{
    // #28197: We should just bailout if programIsExternal is not equal to traverseExternals, but there are
    // some sources which have declare* entities inside non-declare programs
    // Also, HasAnyModifier(ir::ModifierFlags::DECLARE) for entity implies the program is external!
    // after it is fixed, the parameter traverseExternals to be removed
    if (!traverseExternals && programIsExternal) {  // #28197
        return;
    }

    const auto *varbinder = Context()->parserProgram->Binder();

    auto baseName = varbinder->GetRecordTable()->RecordName().Mutf8();
    for (auto *annoDecl : table->AnnotationDeclarations()) {
        auto external = programIsExternal || annoDecl->HasAnyModifier(ir::ModifierFlags::DECLARE);
        if (external != traverseExternals) {  // #28197
            continue;
        }
        std::string newBaseName = util::NameMangler::CreateMangledNameForAnnotation(
            baseName, annoDecl->GetBaseName()->Name().Mutf8());
        GenCustomAnnotationRecord(dependencies, annoDecl, newBaseName, external);
    }

    for (auto *classDecl : table->ClassDefinitions()) {
        auto external = programIsExternal || classDecl->HasAnyModifier(ir::ModifierFlags::DECLARE);
        if (external != traverseExternals) {  // #28197
            continue;
        }
        GenClassRecord(dependencies, classDecl, external);
    }

    for (auto *interfaceDecl : table->InterfaceDeclarations()) {
        auto external = programIsExternal || interfaceDecl->HasAnyModifier(ir::ModifierFlags::DECLARE);
        if (external != traverseExternals) {  // #28197
            continue;
        }
        GenInterfaceRecord(dependencies, interfaceDecl, external);
    }
}

// Helper function to reduce EmitDefaultFieldValue size and pass code check
// We assume that all the checks have been passes successfully and the value in number literal is valid.
// CC-OFFNXT(huge_method[C++], G.FUN.01-CPP, G.FUD.05) solid logic, big switch case
static pandasm::ScalarValue CreateScalarValue(ir::Literal const *literal, checker::TypeFlag typeKind)
{
    switch (typeKind) {
        case checker::TypeFlag::BOOLEAN: {
            ES2PANDA_ASSERT(literal->IsBooleanLiteral());
            return pandasm::ScalarValue::Create<pandasm::Value::Type::U1>(
                static_cast<uint8_t>(literal->AsBooleanLiteral()->Value()));
        }
        case checker::TypeFlag::BYTE: {
            ES2PANDA_ASSERT(literal->IsNumberLiteral());
            return pandasm::ScalarValue::Create<pandasm::Value::Type::I8>(
                literal->AsNumberLiteral()
                    ->Number()
                    .GetValueAndCastTo<pandasm::ValueTypeHelperT<pandasm::Value::Type::I8>>());
        }
        case checker::TypeFlag::SHORT: {
            ES2PANDA_ASSERT(literal->IsNumberLiteral());
            return pandasm::ScalarValue::Create<pandasm::Value::Type::I16>(
                literal->AsNumberLiteral()
                    ->Number()
                    .GetValueAndCastTo<pandasm::ValueTypeHelperT<pandasm::Value::Type::I16>>());
        }
        case checker::TypeFlag::INT: {
            ES2PANDA_ASSERT(literal->IsNumberLiteral());
            return pandasm::ScalarValue::Create<pandasm::Value::Type::I32>(
                literal->AsNumberLiteral()
                    ->Number()
                    .GetValueAndCastTo<pandasm::ValueTypeHelperT<pandasm::Value::Type::I32>>());
        }
        case checker::TypeFlag::LONG: {
            ES2PANDA_ASSERT(literal->IsNumberLiteral());
            return pandasm::ScalarValue::Create<pandasm::Value::Type::I64>(
                literal->AsNumberLiteral()
                    ->Number()
                    .GetValueAndCastTo<pandasm::ValueTypeHelperT<pandasm::Value::Type::I64>>());
        }
        case checker::TypeFlag::FLOAT: {
            ES2PANDA_ASSERT(literal->IsNumberLiteral());
            return pandasm::ScalarValue::Create<pandasm::Value::Type::F32>(
                literal->AsNumberLiteral()
                    ->Number()
                    .GetValueAndCastTo<pandasm::ValueTypeHelperT<pandasm::Value::Type::F32>>());
        }
        case checker::TypeFlag::DOUBLE: {
            ES2PANDA_ASSERT(literal->IsNumberLiteral());
            return pandasm::ScalarValue::Create<pandasm::Value::Type::F64>(
                literal->AsNumberLiteral()->Number().GetDouble());
        }
        case checker::TypeFlag::CHAR: {
            ES2PANDA_ASSERT(literal->IsCharLiteral());
            return pandasm::ScalarValue::Create<pandasm::Value::Type::U16>(literal->AsCharLiteral()->Char());
        }
        case checker::TypeFlag::OBJECT: {
            ES2PANDA_ASSERT(literal->IsStringLiteral());
            return pandasm::ScalarValue::Create<pandasm::Value::Type::STRING>(
                literal->AsStringLiteral()->Str().Mutf8());
        }
        default: {
            ES2PANDA_UNREACHABLE();
        }
    }
}

void Emitter::EmitDefaultFieldValue(pandasm::Field &classField, const ir::Expression *init)
{
    if (init == nullptr || !init->IsLiteral()) {
        return;
    }

    const auto *type = init->TsType();
    auto typeKind = checker::Checker::TypeKind(type);
    classField.metadata->SetFieldType(classField.type);
    classField.metadata->SetValue(CreateScalarValue(init->AsLiteral(), typeKind));
}

// NOTE(vpukhov): #31392
static checker::Type const *GetPropTypeWorkaround(public_lib::Context const *ctx, const ir::ClassProperty *prop,
                                                  pandasm::Record &classRecord)
{
    auto type = prop->TsType();
    if (type != nullptr) {
        return type;
    }
    (void)classRecord;
    ES2PANDA_ASSERT(classRecord.name.find("std.core.Tuple") != std::string::npos);
    return ctx->GetChecker()->GetGlobalTypesHolder()->GlobalAnyType();
}

void Emitter::GenClassField(detail::EmitterDependencies *dependencies, const ir::ClassProperty *prop, pandasm::Record &classRecord, bool external)
{
    if (dependencies->IsNotRequired(classRecord.name + '.' + prop->Id()->Name().Mutf8(), external) ||
        prop->HasAnyModifier(ir::ModifierFlags::OVERRIDE)) {
        return;
    }

    auto field = pandasm::Field(Program()->lang);
    ES2PANDA_ASSERT(prop->Id() != nullptr);
    auto type = GetPropTypeWorkaround(Context(), prop, classRecord);
    field.name = prop->Id()->Name().Mutf8();
    field.type = PandasmType(dependencies, this, type);
    field.metadata->SetAccessFlags(TranslateModifierFlags(prop->Modifiers()));

    if (!external && prop->HasAnnotations()) {
        field.metadata->SetAnnotations(GenCustomAnnotations(dependencies, prop->Annotations(), field.name));
    }

    if (external || prop->HasAnyModifier(ir::ModifierFlags::DECLARE)) {  // #28197
        field.metadata->SetAttribute(Signatures::EXTERNAL);
    } else if (type->IsPrimitiveType() || type->IsStringType()) {
        EmitDefaultFieldValue(field, prop->Value());
    }

    classRecord.fieldList.emplace_back(std::move(field));
}

void Emitter::GenGlobalArrayRecord(detail::EmitterDependencies *dependencies, checker::RuntimeType const &view)
{
    auto name = view.name.Mutf8();
    if (dependencies->IsNotRequired(name) || Program()->recordTable.find(name) != Program()->recordTable.end())
        return;
    auto record = pandasm::Record(name, Program()->lang);
    record.metadata->SetAttribute(Signatures::EXTERNAL);
    Program()->AddToRecordTable(std::move(record));
    Program()->arrayTypes.emplace(EncodeRuntimeType(view));
}

void Emitter::GenGlobalArrayConstructor(detail::EmitterDependencies *dependencies,
                                        checker::RuntimeArrayConstructor const &constructor)
{
    auto name = constructor.name.Mutf8();
    if (dependencies->IsNotRequired(constructor.type->name.Mutf8()) ||
        Program()->functionInstanceTable.find(name) != Program()->functionInstanceTable.end())
        return;
    auto ctor = pandasm::Function(name, EXTENSION);
    auto const &view = *constructor.type;
    ctor.params.emplace_back(EncodeRuntimeType(view), EXTENSION);
    for (uint32_t i = 0; i < constructor.dimensions; ++i)
        ctor.params.emplace_back(pandasm::Type(std::string(Signatures::PRIMITIVE_INT), 0), EXTENSION);
    ctor.returnType = pandasm::Type(std::string(Signatures::PRIMITIVE_VOID), 0);
    ctor.metadata->SetAttribute(Signatures::CONSTRUCTOR);
    ctor.metadata->SetAttribute(Signatures::EXTERNAL);
    Program()->AddToFunctionTable(std::move(ctor));
}

void Emitter::GenSyntheticRuntimeTypeRecord(detail::EmitterDependencies *dependencies, util::StringView assemblerType)
{
    std::string name = assemblerType.Mutf8();
    if (dependencies->IsNotRequired(name)) {
        return;
    }
    if (Program()->recordTable.find(name) != Program()->recordTable.end()) {
        return;
    }
    auto unionRecord = pandasm::Record(name, Program()->lang);
    unionRecord.metadata->SetAttribute(Signatures::EXTERNAL);
    Program()->AddToRecordTable(std::move(unionRecord));
}

void Emitter::GenMethodDefinition(detail::EmitterDependencies *dependencies, ir::MethodDefinition const *method, bool external)
{
    GenFunction(dependencies, method->Function(), external);
    for (auto *overload : method->Overloads()) {
        GenFunction(dependencies, overload->Function(), external);
    }
}

void Emitter::GenInterfaceRecord(detail::EmitterDependencies *dependencies, const ir::TSInterfaceDeclaration *interfaceDecl, bool external)
{
    if (dependencies->IsNotRequired(ToAssemblerType(interfaceDecl), external)) {
        return;
    }
    auto interfaceRecord = pandasm::Record(ToAssemblerType(interfaceDecl), Program()->lang);

    interfaceRecord.metadata->SetAccessFlags(ACC_PUBLIC | ACC_ABSTRACT | ACC_INTERFACE);
    interfaceRecord.sourceFile = GetNormalizedSourceFilePath(Context());

    for (const auto *prop : interfaceDecl->Body()->Body()) {
        if (prop->IsMethodDefinition()) {
            GenMethodDefinition(dependencies, prop->AsMethodDefinition(), external);
        }
    }

    if (external) {
        interfaceRecord.metadata->SetAttribute(Signatures::EXTERNAL);
        Program()->AddToRecordTable(std::move(interfaceRecord));
        return;
    }

    interfaceRecord.metadata->SetAttributeValue(Signatures::EXTENDS_ATTRIBUTE, Signatures::BUILTIN_OBJECT);

    for (auto *it : interfaceDecl->TsType()->AsObjectType()->Interfaces()) {
        auto *declNode = it->GetDeclNode();
        ES2PANDA_ASSERT(declNode->IsTSInterfaceDeclaration());
        interfaceRecord.metadata->SetAttributeValue(
            Signatures::IMPLEMENTS_ATTRIBUTE, AddDependence(dependencies, ToAssemblerType(declNode->AsTSInterfaceDeclaration())));
    }

    if (interfaceDecl->HasAnnotations()) {
        interfaceRecord.metadata->SetAnnotations(
            GenCustomAnnotations(dependencies, interfaceDecl->Annotations(), interfaceRecord.name));
    }

    Program()->AddToRecordTable(std::move(interfaceRecord));
}

std::vector<pandasm::AnnotationData> Emitter::GenAnnotations(detail::EmitterDependencies *dependencies, const ir::ClassDefinition *classDef)
{
    std::vector<pandasm::AnnotationData> annotations;
    if ((classDef->Modifiers() & ir::ClassDefinitionModifiers::FUNCTIONAL_REFERENCE) != 0U) {
        annotations.emplace_back(GenAnnotationFunctionalReference(dependencies, classDef));
    }
    return annotations;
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

void Emitter::GenClassRecord(detail::EmitterDependencies *dependencies, const ir::ClassDefinition *classDef, bool external)
{
    if (dependencies->IsNotRequired(ToAssemblerType(classDef), external)) {
        return;
    }
    // NOTE(vpukhov): #28197: some records are emitted twice, remove the workaround
    if (Program()->recordTable.find(ToAssemblerType(classDef)) != Program()->recordTable.end()) {
        return;
    }
    auto classRecord = pandasm::Record(ToAssemblerType(classDef), Program()->lang);
    uint32_t accessFlags = GetAccessFlags(classDef);
    classRecord.metadata->SetAccessFlags(accessFlags);
    classRecord.sourceFile = GetNormalizedSourceFilePath(Context());
    for (const auto *prop : classDef->Body()) {
        if (prop->IsClassProperty()) {
            GenClassField(dependencies, prop->AsClassProperty(), classRecord, external);
        } else if (prop->IsMethodDefinition()) {
            GenMethodDefinition(dependencies, prop->AsMethodDefinition(), external);
        }
    }

    if (external) {
        classRecord.metadata->SetAttribute(Signatures::EXTERNAL);
        Program()->AddToRecordTable(std::move(classRecord));
        return;
    }

    auto const type = classDef->TsType()->AsObjectType();
    if (type->SuperType() != nullptr) {
        classRecord.metadata->SetAttributeValue(Signatures::EXTENDS_ATTRIBUTE,
                                                AddDependence(dependencies, ToAssemblerType(type->SuperType()->GetDeclNode())));
    }

    for (auto *it : type->Interfaces()) {
        classRecord.metadata->SetAttributeValue(
            Signatures::IMPLEMENTS_ATTRIBUTE,
            AddDependence(dependencies, ToAssemblerType(it->GetDeclNode()->AsTSInterfaceDeclaration())));
    }

    if (classDef->HasAnnotations()) {
        classRecord.metadata->SetAnnotations(GenCustomAnnotations(dependencies, classDef->Annotations(), classRecord.name));
    }

    std::vector<pandasm::AnnotationData> annotations = GenAnnotations(dependencies, classDef);
    if (classDef->IsNamespaceTransformed() || classDef->IsGlobalInitialized()) {
        annotations.push_back(GenAnnotationModule(dependencies, classDef));
    }

    if (!annotations.empty()) {
        classRecord.metadata->AddAnnotations(annotations);
    }

    Program()->AddToRecordTable(std::move(classRecord));
}

void Emitter::ProcessArrayExpression(
    std::string &baseName, std::vector<std::pair<std::string, std::vector<pandasm::LiteralArray::Literal>>> &result,
    std::vector<pandasm::LiteralArray::Literal> &literals, const ir::Expression *elem)
{
    auto litArrays = CreateLiteralArray(baseName, elem);
    auto emplaceLiteral = [&literals](panda_file::LiteralTag tag, const auto &value) {
        literals.emplace_back(pandasm::LiteralArray::Literal {tag, value});
    };

    emplaceLiteral(panda_file::LiteralTag::TAGVALUE, static_cast<uint8_t>(panda_file::LiteralTag::LITERALARRAY));
    emplaceLiteral(panda_file::LiteralTag::LITERALARRAY, litArrays.back().first);
    for (const auto &item : litArrays) {
        result.push_back(item);
    }
}

static void CreateEnumProp(const ir::ClassProperty *prop, pandasm::Field &field)
{
    if (prop->Value() == nullptr) {
        return;
    }
    field.metadata->SetFieldType(field.type);
    ES2PANDA_ASSERT(prop->Value()->AsMemberExpression()->PropVar() != nullptr);
    auto declNode = prop->Value()->AsMemberExpression()->PropVar()->Declaration()->Node();
    auto *init = declNode->AsClassProperty()->OriginEnumMember()->Init();
    if (init->IsNumberLiteral()) {
        auto value = init->AsNumberLiteral()->Number().GetInt();
        field.metadata->SetValue(pandasm::ScalarValue::Create<pandasm::Value::Type::I32>(value));
    } else if (init->IsStringLiteral()) {
        auto value = init->AsStringLiteral()->Str().Mutf8();
        field.metadata->SetValue(pandasm::ScalarValue::Create<pandasm::Value::Type::STRING>(value));
    } else {
        ES2PANDA_UNREACHABLE();
    }
}

static void ProcessEnumExpression(std::vector<pandasm::LiteralArray::Literal> &literals, const ir::Expression *elem)
{
    auto *memberExpr = elem->IsCallExpression() ? elem->AsCallExpression()->Arguments()[0]->AsMemberExpression()
                                                : elem->AsMemberExpression();
    ES2PANDA_ASSERT(memberExpr->PropVar() != nullptr);
    auto *init = memberExpr->PropVar()->Declaration()->Node()->AsClassProperty()->OriginEnumMember()->Init();
    if (init->IsNumberLiteral()) {
        auto enumValue = static_cast<uint32_t>(init->AsNumberLiteral()->Number().GetInt());
        literals.emplace_back(pandasm::LiteralArray::Literal {panda_file::LiteralTag::TAGVALUE,
                                                              static_cast<uint8_t>(panda_file::LiteralTag::INTEGER)});
        literals.emplace_back(pandasm::LiteralArray::Literal {panda_file::LiteralTag::INTEGER, enumValue});
    } else {
        auto enumValue = init->AsStringLiteral()->Str().Mutf8();
        literals.emplace_back(pandasm::LiteralArray::Literal {panda_file::LiteralTag::TAGVALUE,
                                                              static_cast<uint8_t>(panda_file::LiteralTag::STRING)});
        literals.emplace_back(pandasm::LiteralArray::Literal {panda_file::LiteralTag::STRING, enumValue});
    }
}

void Emitter::ProcessArrayElement(const ir::Expression *elem, std::vector<pandasm::LiteralArray::Literal> &literals,
                                  std::string &baseName, LiteralArrayVector &result)
{
    ES2PANDA_ASSERT(elem->IsLiteral() || elem->IsArrayExpression() || elem->IsMemberExpression());
    if (elem->IsMemberExpression()) {
        ProcessEnumExpression(literals, elem);
        return;
    }
    auto emplaceLiteral = [&literals](panda_file::LiteralTag tag, auto value) {
        literals.emplace_back(
            pandasm::LiteralArray::Literal {panda_file::LiteralTag::TAGVALUE, static_cast<uint8_t>(tag)});
        literals.emplace_back(pandasm::LiteralArray::Literal {tag, value});
    };
    // NOTE(dkofanov): Why 'LiteralTag::ARRAY_*'-types isn't used?
    switch (checker::Checker::TypeKind(elem->TsType())) {
        case checker::TypeFlag::BOOLEAN: {
            emplaceLiteral(panda_file::LiteralTag::BOOL, elem->AsBooleanLiteral()->Value());
            break;
        }
        case checker::TypeFlag::CHAR:
        case checker::TypeFlag::BYTE:
        case checker::TypeFlag::SHORT:
        case checker::TypeFlag::INT: {
            emplaceLiteral(panda_file::LiteralTag::INTEGER,
                           static_cast<uint32_t>(elem->AsNumberLiteral()->Number().GetInt()));
            break;
        }
        case checker::TypeFlag::LONG: {
            emplaceLiteral(panda_file::LiteralTag::BIGINT,
                           static_cast<uint64_t>(elem->AsNumberLiteral()->Number().GetInt()));
            break;
        }
        case checker::TypeFlag::FLOAT: {
            emplaceLiteral(panda_file::LiteralTag::FLOAT, elem->AsNumberLiteral()->Number().GetFloat());
            break;
        }
        case checker::TypeFlag::DOUBLE: {
            emplaceLiteral(panda_file::LiteralTag::DOUBLE, elem->AsNumberLiteral()->Number().GetDouble());
            break;
        }
        case checker::TypeFlag::OBJECT: {
            emplaceLiteral(panda_file::LiteralTag::STRING, elem->AsStringLiteral()->ToString());
            break;
        }
        case checker::TypeFlag::ARRAY: {
            ProcessArrayExpression(baseName, result, literals, elem);
            break;
        }
        default: {
            ES2PANDA_UNREACHABLE();
        }
    }
}

LiteralArrayVector Emitter::CreateLiteralArray(std::string &baseName, [[maybe_unused]] const ir::Expression *array)
{
    LiteralArrayVector result;
    std::vector<pandasm::LiteralArray::Literal> literals;
    ArenaVector<ir::Expression *> elements {array->AsArrayExpression()->Elements()};

    for (const auto *elem : elements) {
        ProcessArrayElement(elem, literals, baseName, result);
    }

    static uint32_t litArrayValueCount = 0;
    std::string litArrayName =
        util::NameMangler::AppendToAnnotationName(baseName, std::to_string(litArrayValueCount++));
    result.emplace_back(litArrayName, literals);
    return result;
}

void Emitter::CreateLiteralArrayProp(detail::EmitterDependencies *dependencies, const ir::ClassProperty *prop, std::string &baseName, pandasm::Field &field)
{
    auto const &view =
        checker::RuntimeTypeQuery(prop->TsType()->Domain())
            .GetForEmission(prop->TsType(), checker::RuntimeTypeUse::ANNOTATION);
    ES2PANDA_ASSERT(view.kind == checker::RuntimeType::Kind::ARRAY);
    AddDependence(dependencies, view.members[0]->name.Mutf8());
    field.type = EncodeRuntimeType(view);

    auto value = prop->Value();
    if (value != nullptr) {
        std::string newBaseName = util::NameMangler::AppendToAnnotationName(baseName, field.name);
        auto litArray = CreateLiteralArray(newBaseName, value);
        auto const metaValue = litArray.back().first;

        for (auto &item : litArray) {
            Program()->AddToLiteralArrayTable(std::move(item.second), item.first);
        }
        field.metadata->SetValue(pandasm::ScalarValue::Create<pandasm::Value::Type::LITERALARRAY>(metaValue));
    }
}

void Emitter::GenCustomAnnotationProp(detail::EmitterDependencies *dependencies, const ir::ClassProperty *prop, std::string &baseName, pandasm::Record &record,
                                      bool external)
{
    auto field = pandasm::Field(Program()->lang);
    auto *type = prop->TsType();
    ES2PANDA_ASSERT(prop->Id() != nullptr);
    field.name = prop->Id()->Name().Mutf8();
    field.type = PandasmType(dependencies, this, type);
    field.metadata->SetAccessFlags(TranslateModifierFlags(prop->Modifiers()));

    if (external) {
        field.metadata->SetAttribute(Signatures::EXTERNAL);
    } else if (type->IsEnumType()) {
        CreateEnumProp(prop, field);
    } else if (type->IsPrimitiveType() || type->IsStringType()) {
        EmitDefaultFieldValue(field, prop->Value());
    } else if (type->IsArrayType() || type->IsResizableArrayType()) {
        CreateLiteralArrayProp(dependencies, prop, baseName, field);
    } else {
        ES2PANDA_UNREACHABLE();
    }
    record.fieldList.emplace_back(std::move(field));
}

void Emitter::GenCustomAnnotationRecord(detail::EmitterDependencies *dependencies, const ir::AnnotationDeclaration *annoDecl, std::string &baseName, bool external)
{
    if (dependencies->IsNotRequired(ToAssemblerType(annoDecl), external)) {
        return;
    }
    auto annoRecord = pandasm::Record(ToAssemblerType(annoDecl), Program()->lang);

    if (external) {
        annoRecord.metadata->SetAttribute(Signatures::EXTERNAL);
    }

    uint32_t accessFlags = ACC_PUBLIC | ACC_ABSTRACT | ACC_ANNOTATION;
    annoRecord.metadata->SetAccessFlags(accessFlags);
    annoRecord.sourceFile = GetNormalizedSourceFilePath(Context());
    for (auto *it : annoDecl->Properties()) {
        GenCustomAnnotationProp(dependencies, it->AsClassProperty(), baseName, annoRecord, external);
    }

    Program()->AddToRecordTable(std::move(annoRecord));
}

pandasm::AnnotationElement Emitter::ProcessArrayType(const ir::ClassProperty *prop, std::string &baseName,
                                                     const ir::Expression *init)
{
    ES2PANDA_ASSERT(prop->Id() != nullptr);
    auto propName = prop->Id()->Name().Mutf8();
    std::string newBaseName = util::NameMangler::AppendToAnnotationName(baseName, propName);
    auto litArrays = CreateLiteralArray(newBaseName, init);
    auto const value = litArrays.back().first;

    for (auto &item : litArrays) {
        Program()->AddToLiteralArrayTable(std::move(item.second), item.first);
    }

    return pandasm::AnnotationElement {
        propName,
        std::make_unique<pandasm::ScalarValue>(pandasm::ScalarValue::Create<pandasm::Value::Type::STRING>(value))};
}

static pandasm::AnnotationElement ChooseEnumType(const ir::Expression *initValue, const checker::Type *type,
                                                 const std::string &propName)
{
    auto *enumRef = type->AsNumericEnumType();
    auto *checker = public_lib::Context().GetChecker();
    std::unique_ptr<pandasm::ScalarValue> numericEnumValue;
    if (enumRef->CheckBuiltInType(checker, checker::ObjectFlags::BUILTIN_BYTE)) {
        auto enumValue = static_cast<uint8_t>(initValue->AsNumberLiteral()->Number().GetByte());
        numericEnumValue =
            std::make_unique<pandasm::ScalarValue>(pandasm::ScalarValue::Create<pandasm::Value::Type::I8>(enumValue));
    } else if (enumRef->CheckBuiltInType(checker, checker::ObjectFlags::BUILTIN_SHORT)) {
        auto enumValue = static_cast<uint16_t>(initValue->AsNumberLiteral()->Number().GetShort());
        numericEnumValue =
            std::make_unique<pandasm::ScalarValue>(pandasm::ScalarValue::Create<pandasm::Value::Type::I16>(enumValue));
    } else if (enumRef->CheckBuiltInType(checker, checker::ObjectFlags::BUILTIN_INT)) {
        auto enumValue = static_cast<uint32_t>(initValue->AsNumberLiteral()->Number().GetInt());
        numericEnumValue =
            std::make_unique<pandasm::ScalarValue>(pandasm::ScalarValue::Create<pandasm::Value::Type::I32>(enumValue));
    } else if (enumRef->CheckBuiltInType(checker, checker::ObjectFlags::BUILTIN_FLOAT)) {
        auto enumValue = initValue->AsNumberLiteral()->Number().GetFloat();
        numericEnumValue =
            std::make_unique<pandasm::ScalarValue>(pandasm::ScalarValue::Create<pandasm::Value::Type::F32>(enumValue));
    } else if (enumRef->CheckBuiltInType(checker, checker::ObjectFlags::BUILTIN_LONG)) {
        auto enumValue = static_cast<uint64_t>(initValue->AsNumberLiteral()->Number().GetLong());
        numericEnumValue =
            std::make_unique<pandasm::ScalarValue>(pandasm::ScalarValue::Create<pandasm::Value::Type::I64>(enumValue));
    } else if (enumRef->CheckBuiltInType(checker, checker::ObjectFlags::BUILTIN_DOUBLE)) {
        auto enumValue = initValue->AsNumberLiteral()->Number().GetDouble();
        numericEnumValue =
            std::make_unique<pandasm::ScalarValue>(pandasm::ScalarValue::Create<pandasm::Value::Type::F64>(enumValue));
    }

    return pandasm::AnnotationElement {propName, std::move(numericEnumValue)};
}

static pandasm::AnnotationElement ProcessEnumType(public_lib::Context const *ctx, const ir::ClassProperty *prop,
                                                  const ir::Expression *init, const checker::Type *type)
{
    ES2PANDA_ASSERT(init->AsMemberExpression()->PropVar() != nullptr);
    auto *checker = ctx->GetChecker();
    auto propName = prop->Id()->Name().Mutf8();
    auto declNode = init->AsMemberExpression()->PropVar()->Declaration()->Node();
    auto *initValue = declNode->AsClassProperty()->OriginEnumMember()->Init();
    if (type->IsNumericEnumType()) {
        if (type->AsNumericEnumType()->EnumAnnotedType() != nullptr) {
            return ChooseEnumType(initValue, type, propName);
        }
        if (type->AsNumericEnumType()->NonAnnotedHasDouble(checker)) {
            auto enumValue = initValue->AsNumberLiteral()->Number().GetDouble();
            auto doubleEnumValue = pandasm::ScalarValue::Create<pandasm::Value::Type::F64>(enumValue);
            return pandasm::AnnotationElement {propName, std::make_unique<pandasm::ScalarValue>(doubleEnumValue)};
        }
        auto enumValue = static_cast<uint32_t>(initValue->AsNumberLiteral()->Number().GetInt());
        auto intEnumValue = pandasm::ScalarValue::Create<pandasm::Value::Type::I32>(enumValue);
        return pandasm::AnnotationElement {propName, std::make_unique<pandasm::ScalarValue>(intEnumValue)};
    }
    ES2PANDA_ASSERT(type->IsStringEnumType());
    auto enumValue = initValue->AsStringLiteral()->Str().Mutf8();
    auto stringValue = pandasm::ScalarValue::Create<pandasm::Value::Type::STRING>(enumValue);
    return pandasm::AnnotationElement {propName, std::make_unique<pandasm::ScalarValue>(stringValue)};
}

pandasm::AnnotationElement Emitter::GenCustomAnnotationElement(const ir::ClassProperty *prop, std::string &baseName)
{
    const auto *init = prop->Value();
    const auto *type = init->TsType();
    if (type->IsArrayType() || type->IsResizableArrayType()) {
        return ProcessArrayType(prop, baseName, init);
    }
    if (type->IsEnumType()) {
        return ProcessEnumType(Context(), prop, init, type);
    }
    if (init->IsLiteral()) {
        auto typeKind = checker::Checker::TypeKind(type);
        ES2PANDA_ASSERT(prop->Id() != nullptr);
        auto propName = prop->Id()->Name().Mutf8();
        return pandasm::AnnotationElement {
            propName, std::make_unique<pandasm::ScalarValue>(CreateScalarValue(init->AsLiteral(), typeKind))};
    }
    ES2PANDA_UNREACHABLE();
}

pandasm::AnnotationData Emitter::GenCustomAnnotation(detail::EmitterDependencies *dependencies, ir::AnnotationUsage *anno, std::string &baseName)
{
    auto *annoDecl = anno->GetBaseName()->Variable()->Declaration()->Node()->AsAnnotationDeclaration();
    pandasm::AnnotationData annotation(AddDependence(dependencies, ToAssemblerType(annoDecl)));
    if (annoDecl->IsImportDeclaration()) {
        auto annoRecord = pandasm::Record(ToAssemblerType(annoDecl), Program()->lang);
        annoRecord.metadata->SetAttribute(Signatures::EXTERNAL);
        uint32_t accessFlags = ACC_PUBLIC | ACC_ABSTRACT | ACC_ANNOTATION;
        annoRecord.metadata->SetAccessFlags(accessFlags);
        Program()->AddToRecordTable(std::move(annoRecord));
    }

    for (auto *prop : anno->Properties()) {
        annotation.AddElement(GenCustomAnnotationElement(prop->AsClassProperty(), baseName));
    }
    return annotation;
}

std::vector<pandasm::AnnotationData> Emitter::GenCustomAnnotations(detail::EmitterDependencies *dependencies,
    const ArenaVector<ir::AnnotationUsage *> &annotationUsages, const std::string &baseName)
{
    std::vector<pandasm::AnnotationData> annotations;
    for (auto *anno : annotationUsages) {
        auto *annoDecl = anno->GetBaseName()->Variable()->Declaration()->Node()->AsAnnotationDeclaration();
        if (!annoDecl->IsSourceRetention()) {
            std::string newBaseName = util::NameMangler::CreateMangledNameForAnnotation(
                baseName, anno->GetBaseName()->Name().Mutf8());
            annotations.emplace_back(GenCustomAnnotation(dependencies, anno, newBaseName));
        }
    }
    return annotations;
}

pandasm::AnnotationData Emitter::GenAnnotationModule(detail::EmitterDependencies *dependencies, const ir::ClassDefinition *classDef)
{
    std::vector<pandasm::ScalarValue> exportedClasses {};

    for (auto cls : classDef->ExportedClasses()) {
        if (cls->HasAnyModifier(ir::ModifierFlags::DECLARE)) {  // #28197
            continue;            // AST inconsistency!
        }
        exportedClasses.emplace_back(pandasm::ScalarValue::Create<pandasm::Value::Type::RECORD>(
            pandasm::Type::FromName(AddDependence(dependencies, ToAssemblerType(cls->Definition())), true)));
    }

    AddDependence(dependencies, std::string(Signatures::ARKRUNTIME_ANNOTATION_MODULE));
    pandasm::AnnotationData moduleAnno(Signatures::ARKRUNTIME_ANNOTATION_MODULE);
    pandasm::AnnotationElement value(
        Signatures::ANNOTATION_KEY_EXPORTED,
        std::make_unique<pandasm::ArrayValue>(pandasm::Value::Type::RECORD, std::move(exportedClasses)));
    moduleAnno.AddElement(std::move(value));
    return moduleAnno;
}

pandasm::AnnotationData Emitter::GenAnnotationFunctionalReference(detail::EmitterDependencies *dependencies, const ir::ClassDefinition *classDef)
{
    AddDependence(dependencies, std::string(Signatures::ARKRUNTIME_ANNOTATION_FUNCTIONAL_REFERENCE));
    pandasm::AnnotationData functionalReference(Signatures::ARKRUNTIME_ANNOTATION_FUNCTIONAL_REFERENCE);
    bool isStatic = classDef->FunctionalReferenceReferencedMethod()->HasAnyModifier(ir::ModifierFlags::STATIC);
    ES2PANDA_ASSERT(const_cast<ir::ClassDefinition *>(classDef) != nullptr);
    pandasm::AnnotationElement value(
        Signatures::ANNOTATION_KEY_VALUE,
        std::make_unique<pandasm::ScalarValue>(
            pandasm::ScalarValue::Create<pandasm::Value::Type::METHOD>(const_cast<ir::ClassDefinition *>(classDef)
                                                                           ->FunctionalReferenceReferencedMethod()
                                                                           ->Function()
                                                                           ->Scope()
                                                                           ->InternalName()
                                                                           .Mutf8(),
                                                                       isStatic)));
    functionalReference.AddElement(std::move(value));
    return functionalReference;
}

ir::MethodDefinition *Emitter::FindAsyncImpl(ir::ScriptFunction *asyncFunc)
{
    std::string implName = checker::Checker::GetAsyncImplName(asyncFunc->Id()->Name());
    ir::AstNode *ownerNode = asyncFunc->Signature()->Owner()->GetDeclNode();
    ES2PANDA_ASSERT(ownerNode);
    ES2PANDA_ASSERT(ownerNode->IsClassDefinition());
    const ir::ClassDefinition *classDef = ownerNode->AsClassDefinition();
    ES2PANDA_ASSERT(classDef);

    ir::MethodDefinition *method = nullptr;
    for (auto node : classDef->Body()) {
        if (!node->IsMethodDefinition()) {
            continue;
        }
        bool isSameName = node->AsMethodDefinition()->Id()->Name().Utf8() == implName;
        bool isBothStaticOrInstance =
            (node->Modifiers() & ir::ModifierFlags::STATIC) == (asyncFunc->Modifiers() & ir::ModifierFlags::STATIC);
        if (isSameName && isBothStaticOrInstance) {
            method = node->AsMethodDefinition();
            break;
        }
    }
    if (method == nullptr) {
        return nullptr;
    }

    if (asyncFunc->AsyncPairMethod() == method->Function()) {
        return method;
    }

    for (auto overload : method->Overloads()) {
        if (asyncFunc->AsyncPairMethod() == overload->Function()) {
            return overload;
        }
    }

    return nullptr;
}

pandasm::AnnotationData Emitter::GenAnnotationAsync(detail::EmitterDependencies *dependencies, ir::ScriptFunction *scriptFunc)
{
    AddDependence(dependencies, std::string(Signatures::ARKRUNTIME_ANNOTATION_ASYNC));
    const ir::ScriptFunction *asyncFunc = nullptr;
    if (Context()->config->options->IsStacklessCoros()) {
        asyncFunc = scriptFunc;
    } else {
        const ir::MethodDefinition *impl = FindAsyncImpl(scriptFunc);
        ES2PANDA_ASSERT(impl);
        asyncFunc = impl->Function();
    }
    ES2PANDA_ASSERT(asyncFunc);
    pandasm::AnnotationData ann(Signatures::ARKRUNTIME_ANNOTATION_ASYNC);
    pandasm::AnnotationElement value(
        Signatures::ANNOTATION_KEY_VALUE,
        std::make_unique<pandasm::ScalarValue>(
            pandasm::ScalarValue::Create<pandasm::Value::Type::METHOD>(ToAssemblerSignature(asyncFunc))));
    ann.AddElement(std::move(value));
    return ann;
}

void Emitter::AddProgramElement(ProgramElement *programElement)
{
    // Function was filtered out (external functions are not emitted)
    if (programElement->Function() == nullptr) {
        return;
    }

    if (Context()->config->options->GetCompilationMode() != CompilationMode::SIMULTANEOUS_INCREMENTAL) {
        return Emitter::AddProgramElementImpl(programElement);
    }

    auto *m = util::Helpers::FindAncestorGivenByType(programElement->SrcFunction(), ir::AstNodeType::MODULE);
    ES2PANDA_ASSERT(m != nullptr);
    auto *parserProg = m->AsModule()->Program();
    auto *savedProg = Program();
    auto *newProg = GetOrCreatePandasmProgram(parserProg);
    SetProgram(newProg);
    Emitter::AddProgramElementImpl(programElement);
    SetProgram(savedProg);
}

detail::EmitterDependencies *Emitter::DependenciesForProgram(const parser::Program *prg)
{
    std::lock_guard lock(dependenciesMutex_);
    ES2PANDA_ASSERT(prg != nullptr);
    auto k = prg->GetImportInfo().Key();
    if (auto it = depMaps_.find(k); it != depMaps_.end()) {
        return it->second.get();
    }

    return depMaps_.emplace(k, std::make_unique<detail::EmitterDependencies>(Context()->config->options->GetOptLevel()))
        .first->second.get();
}

pandasm::Program *Emitter::GetOrCreatePandasmProgram(const parser::Program *prg)
{
    ES2PANDA_ASSERT(prg != nullptr);
    auto k = prg->GetImportInfo().Key();
    if (auto it = prgMaps_.find(k); it != prgMaps_.end()) {
        return it->second;
    }

    // NOTE(mshimenkov): Newly created pandasm::Program are freed by the caller
    return prgMaps_.emplace(k, new pandasm::Program {}).first->second;
}

}  // namespace ark::es2panda::compiler
