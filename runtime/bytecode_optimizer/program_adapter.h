/*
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

#ifndef PANDA_BYTECODE_OPTIMIZER_PROGRAM_ADAPTER_H
#define PANDA_BYTECODE_OPTIMIZER_PROGRAM_ADAPTER_H

#include "bytecode_optimizer/ir_interface.h"
#include "bytecode_optimizer/runtime_adapter.h"
#include "compiler/optimizer/ir_builder/ir_builder.h"

namespace ark::bytecodeopt {

// One immutable index per program. Each worker owns its encoding buffers,
// exception regions and names introduced while optimizing method bodies.
class ProgramAdapter final : public BytecodeRuntimeAdapter, public BytecodeOptIrInterface {
private:
    struct MethodEntry {
        const pandasm::Function *function;
        const std::string *name;
        uint32_t owner;
        uint32_t registers;
    };
    struct FieldEntry {
        const pandasm::Field *field;
        const std::string *name;
        uint32_t owner;
    };

    class Names {
    public:
        // Owner IDs are shared. Each worker extends that prefix privately.
        Names() : values_ {nullptr} {}
        explicit Names(const Names *owners) : owners_(owners), first_(owners->values_.size()) {}

        uint32_t Intern(const std::string &name)
        {
            if (owners_ != nullptr) {
                auto owner = owners_->ids_.find(name);
                if (owner != owners_->ids_.end()) {
                    return owner->second;
                }
            }
            auto [it, inserted] = ids_.try_emplace(name, first_ + values_.size());
            if (inserted) {
                values_.push_back(&it->first);
            }
            return it->second;
        }

        const std::string &operator[](size_t id) const
        {
            return id < first_ ? *owners_->values_[id] : *values_[id - first_];
        }

    private:
        const Names *owners_ {nullptr};
        size_t first_ {0};
        std::unordered_map<std::string, uint32_t> ids_;
        std::vector<const std::string *> values_;
    };

public:
    class Index final {
    public:
        explicit Index(const pandasm::Program &program);
        NO_COPY_SEMANTIC(Index);
        NO_MOVE_SEMANTIC(Index);

    private:
        friend class ProgramAdapter;
        const pandasm::Program &program_;
        Names names_;
        std::vector<MethodEntry> methods_ {{}};
        std::vector<FieldEntry> fields_ {{}};
        std::unordered_map<std::string_view, MethodId> staticMethods_;
        std::unordered_map<std::string_view, MethodId> instanceMethods_;
        std::unordered_map<std::string, FieldId> staticFields_;
        std::unordered_map<std::string, FieldId> instanceFields_;
    };

    explicit ProgramAdapter(const Index &index)
        : BytecodeOptIrInterface(nullptr), program_(index.program_), index_(index), names_(&index.names_)
    {
    }

    bool Encode(const pandasm::Function &function);
    const compiler::IrBuilder::ExceptionTable &Exceptions() const
    {
        return exceptions_;
    }

    MethodPtr Method(const pandasm::Function &function, const std::string &name) const
    {
        auto id = (function.IsStatic() ? index_.staticMethods_ : index_.instanceMethods_).at(name);
        return GetMethodById(nullptr, id);
    }

    MethodId ResolveMethodIndex(MethodPtr, MethodIndex index) const override
    {
        return indices_[index];
    }

    FieldId ResolveFieldIndex(MethodPtr, FieldIndex index) const override
    {
        return indices_[index];
    }

    IdType ResolveTypeIndex(MethodPtr, TypeIndex index) const override
    {
        return indices_[index];
    }

    const uint8_t *GetMethodCode(MethodPtr) const override
    {
        return code_.data();
    }

    size_t GetMethodCodeSize(MethodPtr) const override
    {
        return code_.size();
    }

    size_t GetMethodRegistersCount(MethodPtr method) const override
    {
        // Another worker may already have published the optimized frame.
        return index_.methods_[GetMethodId(method)].registers;
    }

    size_t GetMethodTotalArgumentsCount(MethodPtr method) const override
    {
        return Function(method).params.size();
    }

    size_t GetMethodArgumentsCount(MethodPtr, MethodId id) const override
    {
        const auto &function = *index_.methods_[id].function;
        return function.params.size() - (function.IsStatic() ? 0U : 1U);
    }

    compiler::DataType::Type GetMethodTotalArgumentType(MethodPtr method, size_t index) const override
    {
        return DataType(Function(method).params[index].type);
    }

    compiler::DataType::Type GetMethodArgumentType(MethodPtr, MethodId id, size_t index) const override
    {
        const auto &function = *index_.methods_[id].function;
        return DataType(function.params[index + (function.IsStatic() ? 0U : 1U)].type);
    }

    compiler::DataType::Type GetMethodReturnType(MethodPtr method) const override
    {
        return DataType(Function(method).returnType);
    }

    compiler::DataType::Type GetMethodReturnType(MethodPtr, MethodId id) const override
    {
        return DataType(index_.methods_[id].function->returnType);
    }

    IdType GetMethodReturnTypeId(MethodPtr method) const override
    {
        return names_.Intern(Function(method).returnType.GetName());
    }

    bool IsMethodStatic(MethodPtr method) const override
    {
        return Function(method).IsStatic();
    }

    bool IsMethodStatic(MethodPtr, MethodId id) const override
    {
        return IsMethodStatic(id);
    }

    bool IsMethodStatic(uint32_t id) const override
    {
        return index_.methods_[id].function->IsStatic();
    }

    SourceLanguage GetMethodSourceLanguage(MethodPtr method) const override
    {
        return Function(method).language;
    }

    bool IsMethodExternal(MethodPtr, MethodPtr callee) const override
    {
        return Function(callee).metadata->IsForeign();
    }

    uint32_t GetClassIdForMethod(MethodPtr method) const override
    {
        return index_.methods_[GetMethodId(method)].owner;
    }

    uint32_t GetClassIdForMethod(MethodPtr, size_t id) const override
    {
        return index_.methods_[id].owner;
    }

    ClassPtr GetClass(MethodPtr method) const override
    {
        return ResolveType(method, GetClassIdForMethod(method));
    }

    std::string GetClassName(ClassPtr cls) const override
    {
        return names_[reinterpret_cast<uintptr_t>(cls)];
    }

    std::string GetClassNameFromMethod(MethodPtr method) const override
    {
        return names_[GetClassIdForMethod(method)];
    }

    bool IsArrayClass(MethodPtr, IdType id) const override
    {
        return pandasm::Type::FromName(names_[id]).GetRank() != 0;
    }

    size_t GetClassIdForField(MethodPtr, size_t id) const override
    {
        return index_.fields_[id].owner;
    }

    ClassPtr GetClassForField(FieldPtr field) const override
    {
        return ResolveType(nullptr, index_.fields_[GetFieldId(field)].owner);
    }

    FieldId GetFieldId(FieldPtr field) const override
    {
        return static_cast<FieldId>(reinterpret_cast<uintptr_t>(field));
    }

    compiler::DataType::Type GetFieldType(FieldPtr field) const override
    {
        return GetFieldTypeById(nullptr, GetFieldId(field));
    }

    compiler::DataType::Type GetFieldTypeById(MethodPtr, IdType id) const override
    {
        return DataType(index_.fields_[id].field->type);
    }

    IdType GetFieldValueTypeId(MethodPtr, IdType id) const override
    {
        return names_.Intern(index_.fields_[id].field->type.GetName());
    }

    std::string GetFieldName(FieldPtr field) const override;
    bool IsFieldVolatile(FieldPtr field) const override;
    std::string GetMethodName(MethodPtr method) const override;
    IntrinsicId GetIntrinsicId(MethodPtr method) const override;
    IntrinsicId GetCompilerNullcheckIntrinsicId() const override;
    bool HasAsyncAnnotation(MethodPtr method) const override;

    std::string GetMethodIdByOffset(uint32_t id) const override
    {
        return *index_.methods_[id].name;
    }

    std::string GetFieldIdByOffset(uint32_t id) const override
    {
        return *index_.fields_[id].name;
    }

    std::string GetTypeIdByOffset(uint32_t id) const override
    {
        return names_[id];
    }

    std::string GetStringIdByOffset(uint32_t id) const override
    {
        return names_[id];
    }

    std::optional<std::string> GetLiteralArrayIdByOffset(uint32_t id) const override
    {
        return names_[id];
    }

private:
    const pandasm::Function &Function(MethodPtr method) const
    {
        return *index_.methods_[GetMethodId(method)].function;
    }

    static compiler::DataType::Type DataType(const pandasm::Type &type)
    {
        return ToCompilerType(panda_file::Type(type.GetId()));
    }

    std::optional<uint32_t> Resolve(pandasm::InstFlags kind, const std::string &name);
    std::optional<uint32_t> LocalIndex(uint32_t id);
    void ReadExceptions(const pandasm::Function &function);

    const pandasm::Program &program_;
    const Index &index_;
    mutable Names names_;
    std::vector<uint32_t> indices_;
    std::vector<uint32_t> local_;
    std::vector<uint8_t> code_;
    compiler::IrBuilder::ExceptionTable exceptions_;
};
}  // namespace ark::bytecodeopt

#endif  // PANDA_BYTECODE_OPTIMIZER_PROGRAM_ADAPTER_H
