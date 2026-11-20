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

#ifndef ES2PANDA_COMPILER_CORE_EMITTER_H
#define ES2PANDA_COMPILER_CORE_EMITTER_H

#include "annotation.h"
#include "assembly-literals.h"
#include "compiler/base/literals.h"
#include "ir/astNodeForwards.h"
#include "util/ustring.h"

#include <memory>
#include <mutex>
#include <string>
#include <string_view>
#include <unordered_map>
#include <utility>
#include <vector>

namespace ark::pandasm {
struct Program;
class Function;
class Ins;
namespace debuginfo {
struct LocalVariable;
}  // namespace debuginfo
}  // namespace ark::pandasm

namespace ark::es2panda::varbinder {
class Scope;
class LocalVariable;
class Variable;
}  // namespace ark::es2panda::varbinder

namespace ark::es2panda::public_lib {
struct Context;
}  // namespace ark::es2panda::public_lib



namespace ark::es2panda::parser {
class Program;
}  // namespace ark::es2panda::parser

namespace ark::es2panda::varbinder {
class RecordTable;
}  // namespace ark::es2panda::varbinder

namespace ark::es2panda::ir {
class ClassDefinition;
}  // namespace ark::es2panda::ir

namespace ark::es2panda::checker {
class ObjectType;
class ArrayType;
struct RuntimeType;
struct RuntimeArrayConstructor;
class Signature;
}  // namespace ark::es2panda::checker

namespace ark::pandasm {
struct Field;
struct Record;
class ItemMetadata;
class AnnotationData;
}  // namespace ark::pandasm

namespace ark::es2panda::compiler {

using LiteralArrayPair = std::pair<std::string, std::vector<pandasm::LiteralArray::Literal>>;
using LiteralArrayVector = std::vector<LiteralArrayPair>;

namespace detail {
class EmitterDependencies;
}

class CodeGen;
class DebugInfo;
class Label;
class IRNode;
class ProgramElement;
class RegSpiller;
class Emitter;

class FunctionEmitter final {
public:
    explicit FunctionEmitter(const CodeGen *cg, ProgramElement *programElement)
        : cg_(cg), programElement_(programElement)
    {
    }

    ~FunctionEmitter() = default;
    NO_COPY_SEMANTIC(FunctionEmitter);
    NO_MOVE_SEMANTIC(FunctionEmitter);

    void Generate();

private:
    using VariablesStartsMap = std::unordered_map<const varbinder::Variable *, uint32_t>;

private:
    void GenInstructionDebugInfo(const IRNode *ins, ark::pandasm::Ins *pandaIns);
    void GenFunctionInstructions(pandasm::Function *func);
    void GenScopeVariableInfo(pandasm::Function *func, const varbinder::Scope *scope) const;
    void GenScopeVariableInfoEnd(pandasm::Function *func, const varbinder::Scope *scope, uint32_t count,
                                 uint32_t scopeStart, const VariablesStartsMap &starts) const;
    void GenFunctionCatchTables(ark::pandasm::Function *func);
    void GenVariablesDebugInfo(pandasm::Function *func);
    util::StringView SourceCode() const;

    const CodeGen *Cg() const
    {
        return cg_;
    }

    ProgramElement *GetProgramElement() const
    {
        return programElement_;
    }

private:
    const CodeGen *cg_;
    ProgramElement *programElement_;

public:
    static bool IsEmissionRequired(ir::ScriptFunction *func, parser::Program *globalProgram);

private:
    pandasm::Function *GenFunctionSignature();

    void GenFunctionAnnotations(pandasm::Function *func);
    void GenVariableSignature(pandasm::debuginfo::LocalVariable &variableDebug,
                              varbinder::LocalVariable *variable) const;
    void GenSourceFileDebugInfo(pandasm::Function *func);
};

class Emitter final {
public:
    NO_COPY_SEMANTIC(Emitter);
    NO_MOVE_SEMANTIC(Emitter);

public:
    void AddLiteralBuffer(const LiteralBuffer &literals, uint32_t index);
    void AddProgramElementImpl(ProgramElement *programElement);
    static void DumpAsm(const pandasm::Program *prog);
    pandasm::Program *DumpDebugInfo();

    uint32_t &LiteralBufferIndex()
    {
        return literalBufferIndex_;
    }

private:
    pandasm::Program *Program() const
    {
        return prog_;
    }

    pandasm::Program *SetProgram(pandasm::Program *prog)
    {
        return prog_ = prog;
    }

    const public_lib::Context *Context() const
    {
        return context_;
    }

private:
    pandasm::Program *prog_ = nullptr;
    const public_lib::Context *context_ = nullptr;
    uint32_t literalBufferIndex_ {};

public:
    explicit Emitter(const public_lib::Context *context);
    ~Emitter();
    void EmitRecords();
    std::unordered_map<std::string, std::unique_ptr<ark::pandasm::Program>> EmitRecordsSimultIncMode();
    void AddProgramElement(ProgramElement *programElement);

    static std::string NormalizePathSeparators(std::string_view path);
    static std::string GetNormalizedSourceFilePath(const public_lib::Context *context);
    static std::string GetNormalizedSourceFilePath(const CodeGen *cg);
    // Handle a broken dependence between annotation handling and shared emitter code
    std::vector<pandasm::AnnotationData> GenCustomAnnotations(detail::EmitterDependencies *dependencies,
        const ArenaVector<ir::AnnotationUsage *> &annotationUsages, const std::string &baseName);
    pandasm::AnnotationData GenAnnotationAsync(detail::EmitterDependencies *dependencies, ir::ScriptFunction *scriptFunc);
    std::string const &AddDependence(detail::EmitterDependencies *dependencies, std::string const &str);
    detail::EmitterDependencies *DependenciesForProgram(const parser::Program *prg);
    void GenSyntheticRuntimeTypeRecord(detail::EmitterDependencies *dependencies, util::StringView assemblerType);

private:
    pandasm::Program *GetOrCreatePandasmProgram(const parser::Program *prg);
    void EmitRecordsImpl(detail::EmitterDependencies *dependencies, bool isIncrementalBuild = false);
    void EmitRecordTable(detail::EmitterDependencies *dependencies, varbinder::RecordTable *table, bool programIsExternal, bool traverseExternals);
    void GenGlobalArrayConstructor(detail::EmitterDependencies *dependencies,
                                   checker::RuntimeArrayConstructor const &constructor);
    void GenGlobalArrayRecord(detail::EmitterDependencies *dependencies, checker::RuntimeType const &view);
    std::vector<pandasm::AnnotationData> GenAnnotations(detail::EmitterDependencies *dependencies, const ir::ClassDefinition *classDef);
    void GenClassRecord(detail::EmitterDependencies *dependencies, const ir::ClassDefinition *classDef, bool external);
    pandasm::AnnotationElement ProcessArrayType(const ir::ClassProperty *prop, std::string &baseName,
                                                const ir::Expression *init);
    pandasm::AnnotationElement GenCustomAnnotationElement(const ir::ClassProperty *prop, std::string &baseName);
    pandasm::AnnotationData GenCustomAnnotation(detail::EmitterDependencies *dependencies, ir::AnnotationUsage *anno, std::string &baseName);
    void ProcessArrayElement(const ir::Expression *elem, std::vector<pandasm::LiteralArray::Literal> &literals,
                             std::string &baseName, LiteralArrayVector &result);
    LiteralArrayVector CreateLiteralArray(std::string &baseName, const ir::Expression *array);
    void CreateLiteralArrayProp(detail::EmitterDependencies *dependencies, const ir::ClassProperty *prop, std::string &baseName, pandasm::Field &field);
    void GenCustomAnnotationProp(detail::EmitterDependencies *dependencies, const ir::ClassProperty *prop, std::string &baseName, pandasm::Record &record,
                                 bool external);
    void GenCustomAnnotationRecord(detail::EmitterDependencies *dependencies, const ir::AnnotationDeclaration *annoDecl, std::string &baseName, bool external);
    void GenEnumRecord(const ir::TSEnumDeclaration *enumDecl, bool external);
    void GenInterfaceRecord(detail::EmitterDependencies *dependencies, const ir::TSInterfaceDeclaration *interfaceDecl, bool external);
    void EmitDefaultFieldValue(pandasm::Field &classField, const ir::Expression *init);
    void GenClassField(detail::EmitterDependencies *dependencies, const ir::ClassProperty *prop, pandasm::Record &classRecord, bool external);

    void GenMethodDefinition(detail::EmitterDependencies *dependencies, ir::MethodDefinition const *method, bool external);
    void GenFunction(detail::EmitterDependencies *dependencies, ir::ScriptFunction const *scriptFunc, bool external);
    void GenClassInheritedFields(const checker::ObjectType *baseType, pandasm::Record &classRecord);
    pandasm::AnnotationData GenAnnotationModule(detail::EmitterDependencies *dependencies, const ir::ClassDefinition *classDef);
    pandasm::AnnotationData GenAnnotationFunctionalReference(detail::EmitterDependencies *dependencies, const ir::ClassDefinition *classDef);
    ir::MethodDefinition *FindAsyncImpl(ir::ScriptFunction *asyncFunc);
    void ProcessArrayExpression(std::string &baseName, LiteralArrayVector &result,
                                std::vector<pandasm::LiteralArray::Literal> &literals, const ir::Expression *elem);

    // NOTE(mshimenkov): Is used in simultaneous mode after code gen stage to add functions functions from different
    // modules to the corresponding pandasm::Programs
    // The created pandasm::Programs are then passed outside and the caller is responsible for the memory free
    std::unordered_map<std::string_view, pandasm::Program *> prgMaps_;

    // NOTE(mshimenkov): Is used in simultaneous mode during code gen stage to collect info which records should be
    // emitted for the current pandasm::Program (external and non-external records)
    std::mutex dependenciesMutex_;
    std::unordered_map<std::string_view, std::unique_ptr<detail::EmitterDependencies>> depMaps_;
};
}  // namespace ark::es2panda::compiler

#endif
