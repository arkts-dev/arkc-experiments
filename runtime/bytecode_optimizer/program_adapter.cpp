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

#include "bytecode_optimizer/program_adapter.h"
#include "assembler/mangling.h"

namespace ark::bytecodeopt {

ProgramAdapter::ProgramAdapter(pandasm::Program &program) : BytecodeOptIrInterface(nullptr, &program), program_(program)
{
    pandasm::AsmEmitter::ClassifyMethods(program);
    methods_.reserve(1 + program.functionStaticTable.size() + program.functionInstanceTable.size());
    auto addMethods = [this](const auto &table, auto &ids) {
        ids.reserve(table.size());
        for (const auto &[name, function] : table) {
            ids.emplace(name, methods_.size());
            methods_.push_back({&function, &name, names_.Intern(pandasm::GetOwnerName(name))});
        }
    };
    addMethods(program.functionStaticTable, staticMethods_);
    addMethods(program.functionInstanceTable, instanceMethods_);

    for (const auto &[name, record] : program.recordTable) {
        const auto owner = names_.Intern(name);
        for (const auto &field : record.fieldList) {
            auto &ids = field.IsStatic() ? staticFields_ : instanceFields_;
            auto [it, inserted] = ids.emplace(name + '.' + field.name, fields_.size());
            if (inserted) {
                fields_.push_back({&field, &it->first, owner});
            }
        }
    }
}

std::optional<uint32_t> ProgramAdapter::Resolve(pandasm::InstFlags kind, const std::string &name)
{
    using Flag = pandasm::InstFlags;
    auto reference = [&](const auto &table) -> std::optional<uint32_t> {
        auto it = table.find(name);
        if (it == table.end()) {
            return std::nullopt;
        }
        return LocalIndex(it->second);
    };
    switch (kind) {
        case Flag::METHOD_ID:
            return reference(instanceMethods_);
        case Flag::STATIC_METHOD_ID:
            return reference(staticMethods_);
        case Flag::FIELD_ID:
            return reference(instanceFields_);
        case Flag::STATIC_FIELD_ID:
            return reference(staticFields_);
        case Flag::TYPE_ID:
            return LocalIndex(names_.Intern(name));
        case Flag::STRING_ID:
        case Flag::LITERALARRAY_ID:
            return names_.Intern(name);
        default:
            UNREACHABLE();
    }
}

std::optional<uint32_t> ProgramAdapter::LocalIndex(uint32_t id)
{
    // Method, field and type operands have a 16-bit index. Repeated references
    // must not exhaust the index space, even in a very large compilation.
    if (id >= local_.size()) {
        local_.resize(id + 1U);
    }
    const auto index = local_[id];
    if (index < indices_.size() && indices_[index] == id) {
        return index;
    }
    if (indices_.size() >= panda_file::INVALID_INDEX) {
        return std::nullopt;
    }
    local_[id] = indices_.size();
    indices_.push_back(id);
    return local_[id];
}

bool ProgramAdapter::Encode(const pandasm::Function &function)
{
    indices_.clear();
    code_.clear();
    exceptions_.handlers.clear();
    exceptions_.tryCount = 0;
    BytecodeEmitter emitter;
    if (!function.Emit(emitter, [this](auto kind, const auto &name) { return Resolve(kind, name); }) ||
        emitter.Build(&code_) != BytecodeEmitter::ErrorCode::SUCCESS) {
        return false;
    }
    if (!function.catchBlocks.empty()) {
        ReadExceptions(function);
    }
    return true;
}

void ProgramAdapter::ReadExceptions(const pandasm::Function &function)
{
    const auto regions = function.MakeOrderAndOffsets(code_);
    exceptions_.tryCount = regions.tryCatchOrder.size();
    exceptions_.objectClassId = names_.Intern("std.core.Object");
    auto pc = [&](const auto &label) { return static_cast<uint32_t>(regions.tryCatchLabels.at(label)); };
    for (const auto &key : regions.tryCatchOrder) {
        for (const auto *handler : regions.tryCatchMap.at(key)) {
            auto type = handler->exceptionRecord.empty() ? 0U : names_.Intern(handler->exceptionRecord);
            exceptions_.handlers.push_back({pc(handler->tryBeginLabel), pc(handler->tryEndLabel),
                                            pc(handler->catchBeginLabel), type});
        }
    }
}

std::string ProgramAdapter::GetFieldName(FieldPtr field) const
{
    return pandasm::DeMangleName(fields_[GetFieldId(field)].field->name);
}

bool ProgramAdapter::IsFieldVolatile(FieldPtr field) const
{
    const auto &entry = fields_[GetFieldId(field)];
    auto *member = entry.field;
    auto owner = program_.recordTable.find(names_[entry.owner]);
    // An external reference can name an inherited field. If its definition is
    // outside this compilation the same conservative rule as the file reader applies.
    for (size_t depth = 0; owner != program_.recordTable.end() && depth < program_.recordTable.size(); ++depth) {
        if (owner->second.metadata->IsForeign()) {
            break;
        }
        if (member != nullptr && !member->metadata->IsForeign()) {
            return (member->metadata->GetAccessFlags() & ACC_VOLATILE) != 0;
        }
        owner = program_.recordTable.find(owner->second.metadata->GetBase());
        if (owner == program_.recordTable.end()) {
            break;
        }
        const auto &table = entry.field->IsStatic() ? staticFields_ : instanceFields_;
        auto it = table.find(owner->first + '.' + entry.field->name);
        member = it != table.end() ? fields_[it->second].field : nullptr;
        if (member != nullptr && !(member->type == entry.field->type)) {
            member = nullptr;
        }
    }
    return true;
}

std::string ProgramAdapter::GetMethodName(MethodPtr method) const
{
    const auto &function = Function(method);
    if (function.metadata->IsCtor()) {
        return panda_file::GetCtorName(function.language);
    }
    if (function.metadata->IsCctor()) {
        return panda_file::GetCctorName(function.language);
    }
    return pandasm::GetItemName(*methods_[GetMethodId(method)].name);
}

RuntimeInterface::IntrinsicId ProgramAdapter::GetIntrinsicId(MethodPtr method) const
{
    return LookupIntrinsic(names_[GetClassIdForMethod(method)], GetMethodName(method), Function(method));
}

RuntimeInterface::IntrinsicId ProgramAdapter::GetCompilerNullcheckIntrinsicId() const
{
#ifdef PANDA_WITH_ETS
    if (program_.lang == SourceLanguage::ETS) {
        return IntrinsicId::INTRINSIC_COMPILER_ETS_NULLCHECK;
    }
#endif
    return IntrinsicId::INVALID;
}

bool ProgramAdapter::HasAsyncAnnotation(MethodPtr method) const
{
    for (const auto &annotation : Function(method).metadata->GetAnnotations()) {
        if (annotation.GetName() == "arkruntime.annotation.Async") {
            return true;
        }
    }
    return false;
}
}  // namespace ark::bytecodeopt
