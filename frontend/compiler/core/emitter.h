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
#include "assembly-ins.h"
#include "assembly-literals.h"
#include "compiler/base/literals.h"
#include "compiler/core/runtimeTypeEncoding.h"
#include "ir/astNodeForwards.h"
#include "lexer/token/sourceLocation.h"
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
}  // namespace ark::pandasm

namespace ark::es2panda::varbinder {
class Scope;
class Variable;
}  // namespace ark::es2panda::varbinder

namespace ark::es2panda::public_lib {
struct Context;
}  // namespace ark::es2panda::public_lib

namespace ark::es2panda::parser {
class Program;
}  // namespace ark::es2panda::parser

namespace ark::es2panda::ir {
class ClassDefinition;
}  // namespace ark::es2panda::ir

namespace ark::es2panda::checker {
class ObjectType;
struct RuntimeType;
}  // namespace ark::es2panda::checker

namespace ark::pandasm {
struct Field;
struct Record;
class AnnotationData;
}  // namespace ark::pandasm

namespace ark::es2panda::tir {
struct FieldLayout;
}  // namespace ark::es2panda::tir

namespace ark::es2panda::compiler {
namespace detail {
class EmitterDependencies final {
public:
    TypeRecords types;
    // Static and instance fields can share a name.
    std::unordered_map<ir::ClassProperty const *, std::string> fields;

    bool HasDependence(std::string_view name) const;
    std::string const &AddDependence(std::string const &name);
    bool IsNotRequired(std::string const &name, bool external = true);
    void BeginExternalPass()
    {
        ++pass_;
    }

private:
    std::mutex mutex_;
    size_t pass_ {};
    std::unordered_map<std::string, size_t> reachable_;
};
}

class CodeGen;
class ProgramElement;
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

    void GenScopeVariableInfo(pandasm::Function *func, const varbinder::Scope *scope) const;
    void GenScopeVariableInfoEnd(pandasm::Function *func, const varbinder::Scope *scope, uint32_t count,
                                 uint32_t scopeStart, const VariablesStartsMap &starts) const;
    void GenFunctionCatchTables(ark::pandasm::Function *func);
    void GenVariablesDebugInfo(pandasm::Function *func);
    pandasm::Function *GenFunctionSignature();
    void GenSourceFileDebugInfo(pandasm::Function *func);

    const CodeGen *const cg_;
    ProgramElement *const programElement_;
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
    pandasm::Ins::IdTable instructionIds_;

public:
    explicit Emitter(const public_lib::Context *context);
    ~Emitter();
    void EmitRecords();
    std::unordered_map<std::string, std::unique_ptr<ark::pandasm::Program>> EmitRecordsSimultIncMode();
    void AddProgramElement(ProgramElement *programElement);

    std::string const &SourceFile(parser::Program const *program);
    lexer::LineIndex const &SourceLines(parser::Program const *program);
    // Handle a broken dependence between annotation handling and shared emitter code
    std::vector<pandasm::AnnotationData> GenCustomAnnotations(detail::EmitterDependencies *dependencies,
        const ArenaVector<ir::AnnotationUsage *> &annotationUsages, const std::string &baseName);
    pandasm::AnnotationData GenAnnotationAsync(detail::EmitterDependencies *dependencies,
                                               ir::ScriptFunction const *scriptFunc);
    util::StringView FieldReference(detail::EmitterDependencies *dependencies, tir::FieldLayout const &field);
    std::string const &AddDependence(detail::EmitterDependencies *dependencies, std::string const &str);
    detail::EmitterDependencies *DependenciesForProgram(const parser::Program *prg);
    void GenSyntheticRuntimeTypeRecord(detail::EmitterDependencies *dependencies, util::StringView assemblerType);

private:
    pandasm::Program *GetOrCreatePandasmProgram(const parser::Program *prg);
    void EmitRecordsImpl(parser::Program *owner);
    void EmitRecordTable(detail::EmitterDependencies *dependencies, const parser::Program *owner,
                         bool programIsExternal, bool traverseExternals);
    void GenGlobalArrayRecord(pandasm::Type type);
    void GenClassRecord(detail::EmitterDependencies *dependencies, const parser::Program *owner,
                        const ir::ClassDefinition *classDef, bool external);
    pandasm::AnnotationElement GenCustomAnnotationElement(const ir::ClassProperty *prop, std::string &baseName);
    pandasm::AnnotationData GenCustomAnnotation(detail::EmitterDependencies *dependencies, ir::AnnotationUsage *anno, std::string &baseName);
    std::string EmitAnnotationArray(const std::string &baseName, const ir::ClassProperty *prop, const ir::Expression *value);
    void GenCustomAnnotationProp(detail::EmitterDependencies *dependencies, const ir::ClassProperty *prop, std::string &baseName, pandasm::Record &record,
                                 bool external);
    void GenCustomAnnotationRecord(detail::EmitterDependencies *dependencies, const ir::AnnotationDeclaration *annoDecl, std::string &baseName, bool external);
    void GenEnumRecord(const ir::TSEnumDeclaration *enumDecl, bool external);
    void GenInterfaceRecord(detail::EmitterDependencies *dependencies, const parser::Program *owner,
                            const ir::TSInterfaceDeclaration *interfaceDecl, bool external);
    void EmitDefaultFieldValue(pandasm::Field &classField, ir::Expression const *init, checker::Type const *type);
    void GenClassField(detail::EmitterDependencies *dependencies, const ir::ClassProperty *prop, pandasm::Record &classRecord, bool external);

    void GenMethodDefinition(detail::EmitterDependencies *dependencies, ir::MethodDefinition const *method, bool external);
    void GenFunction(detail::EmitterDependencies *dependencies, ir::ScriptFunction const *scriptFunc, bool external);
    void GenClassInheritedFields(const checker::ObjectType *baseType, pandasm::Record &classRecord);
    pandasm::AnnotationData GenAnnotationFunctionalReference(detail::EmitterDependencies *dependencies, const ir::ClassDefinition *classDef);

    std::unordered_map<parser::Program const *, std::string> sourceFiles_;
    std::mutex linesMutex_;
    std::unordered_map<parser::Program const *, lexer::LineIndex> sourceLines_;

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
