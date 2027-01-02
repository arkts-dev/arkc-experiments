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
#include "checker/types/globalTypesHolder.h"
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

namespace ark::es2panda::util {
class Options;
}

namespace ark::es2panda::checker::constant {
class Facts;
}

namespace ark::es2panda::parser {
class Program;
}  // namespace ark::es2panda::parser

namespace ark::es2panda::ir {
class ClassDefinition;
}  // namespace ark::es2panda::ir

namespace ark::pandasm {
struct Field;
struct Record;
class AnnotationData;
}  // namespace ark::pandasm

namespace ark::es2panda::tir {
struct FieldLayout;
}  // namespace ark::es2panda::tir

namespace ark::es2panda::compiler {
class CodeGen;
class ProgramElement;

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

// Each ABC has its own function table, descriptors and record dependencies.
class Emitter final {
public:
    Emitter(const util::Options &options, const checker::GlobalTypesHolder &globals,
            const checker::constant::Facts &constants);
    ~Emitter();
    NO_COPY_SEMANTIC(Emitter);
    NO_MOVE_SEMANTIC(Emitter);

    const util::Options &Options() const noexcept
    {
        return options_;
    }

    const checker::Type *Global(checker::GlobalTypeId id) const noexcept
    {
        const auto *type = globals_.Get(id);
        ES2PANDA_ASSERT(type != nullptr);
        return type;
    }

    TypeRecords &Types() noexcept
    {
        return types_;
    }

    struct RecordSource {
        const parser::Program *program;
        bool external;
    };

    void AddProgramElement(ProgramElement *element);
    std::unique_ptr<pandasm::Program> EmitRecords(const parser::Program *owner, const std::vector<RecordSource> &sources);
    static void DumpAsm(const pandasm::Program *prog);

    const lexer::LineIndex &SourceLines(const parser::Program *program);
    util::StringView FieldReference(const tir::FieldLayout &field);
    const std::string &AddDependence(const std::string &name);

private:
    friend class FunctionEmitter;
    const std::string &SourceFile(const parser::Program *program);
    bool HasDependence(std::string_view name) const;
    bool IsNotRequired(const std::string &name, bool external = true);
    pandasm::Type PandasmType(const checker::Type *type,
                              checker::RuntimeTypeUse use = checker::RuntimeTypeUse::VALUE);
    pandasm::Function GenScriptFunction(const ir::ScriptFunction *function, bool external, bool hasImplementation);
    void EmitGeneratedCalls();
    void EmitRecordTable(const parser::Program *owner, bool programIsExternal, bool traverseExternals);
    void GenSyntheticRuntimeTypeRecord(util::StringView assemblerType);
    void GenGlobalArrayRecord(pandasm::Type type);
    void GenClassRecord(const parser::Program *owner, const ir::ClassDefinition *classDef, bool external);
    void GenInterfaceRecord(const parser::Program *owner, const ir::TSInterfaceDeclaration *decl, bool external);
    void EmitDefaultFieldValue(pandasm::Field &field, const ir::Expression *init, const checker::Type *type);
    void GenClassField(const ir::ClassProperty *prop, pandasm::Record &record, bool external);
    void GenMethodDefinition(const ir::MethodDefinition *method, bool external);
    void GenFunction(const ir::ScriptFunction *function, bool external);

    std::vector<pandasm::AnnotationData> GenCustomAnnotations(const ArenaVector<ir::AnnotationUsage *> &annotations,
                                                              const std::string &baseName);
    pandasm::AnnotationElement GenCustomAnnotationElement(const ir::ClassProperty *prop, const std::string &baseName);
    pandasm::AnnotationData GenCustomAnnotation(const ir::AnnotationUsage *anno, const std::string &baseName);
    std::string EmitAnnotationArray(const std::string &baseName, const ir::ClassProperty *prop,
                                    const ir::Expression *value);
    void GenCustomAnnotationProp(const ir::ClassProperty *prop, const std::string &baseName, pandasm::Record &record,
                                 bool external);
    void GenCustomAnnotationRecord(const ir::AnnotationDeclaration *decl, const std::string &baseName, bool external);
    pandasm::AnnotationData GenAnnotationFunctionalReference(const ir::ClassDefinition *classDef);
    pandasm::AnnotationData GenAnnotationAsync(const ir::ScriptFunction *function);

    const util::Options &options_;
    const checker::GlobalTypesHolder &globals_;
    const checker::constant::Facts &constants_;
    std::unique_ptr<pandasm::Program> prog_;
    pandasm::Ins::IdTable instructionIds_;
    TypeRecords types_;
    std::mutex dependenciesMutex_;
    size_t pass_ {};
    std::unordered_map<std::string, size_t> reachable_;
    // Static and instance fields can share a name.
    std::unordered_map<const ir::ClassProperty *, std::string> fields_;
    std::unordered_map<const parser::Program *, std::string> sourceFiles_;
    std::mutex linesMutex_;
    std::unordered_map<const parser::Program *, lexer::LineIndex> sourceLines_;
};
}  // namespace ark::es2panda::compiler

#endif
