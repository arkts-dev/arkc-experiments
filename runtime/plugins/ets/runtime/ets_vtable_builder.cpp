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

#include "plugins/ets/runtime/ets_vtable_builder.h"

#include "runtime/include/vtable_builder_base-inl.h"

namespace ark::ets {

bool EtsVTableOverridePred::IsInSamePackage(const MethodInfo &info1, const MethodInfo &info2)
{
    if (info1.GetLoadContext() != info2.GetLoadContext()) {
        return false;
    }

    auto *desc1 = info1.GetClassName();
    auto *desc2 = info2.GetClassName();

    while (ClassHelper::IsArrayDescriptor(desc1)) {
        desc1 = ClassHelper::GetComponentDescriptor(desc1);
    }

    while (ClassHelper::IsArrayDescriptor(desc2)) {
        desc2 = ClassHelper::GetComponentDescriptor(desc2);
    }

    Span sp1(desc1, 1);
    Span sp2(desc2, 1);
    while (sp1[0] == sp2[0] && sp1[0] != 0 && sp2[0] != 0) {
        sp1 = Span(sp1.cend(), 1);
        sp2 = Span(sp2.cend(), 1);
    }

    bool isSamePackage = true;
    while (sp1[0] != 0 && isSamePackage) {
        isSamePackage = sp1[0] != '/';
        sp1 = Span(sp1.cend(), 1);
    }

    while (sp2[0] != 0 && isSamePackage) {
        isSamePackage = sp2[0] != '/';
        sp2 = Span(sp2.cend(), 1);
    }

    return isSamePackage;
}

bool EtsVTableBuilder::ProcessProxyClassMethod(const MethodInfo *info)
{
    for (auto it = SameNameMethodInfoIterator(vtable_.Methods(), info); !it.IsEmpty(); it.Next()) {
        auto *other = it.Value().first;
        if (other->GetProtoId() == info->GetProtoId()) {
            vtable_.ReplaceEntryWith(other, info);
            return true;
        }
    }
    vtable_.AddEntry(info);
    return true;
}

std::optional<size_t> EtsVTableBuilder::FindClassMethod(const MethodInfo *info)
{
    for (auto it = SameNameMethodInfoIterator(vtable_.Methods(), info); !it.IsEmpty(); it.Next()) {
        auto &[base, entry] = it.Value();
        auto *method = entry.CandidateOr(base);
        if (method->IsPublic() && method->GetProtoId() == info->GetProtoId() && !method->IsInterfaceMethod()) {
            return entry.GetIndex();
        }
    }
    return std::nullopt;
}

bool EtsVTableBuilder::ProcessDefaultMethod(ITable, size_t, MethodInfo *info)
{
    if (!FindClassMethod(info).has_value()) {
        vtable_.AddCopiedEntry(info);
    }
    return true;
}

void EtsVTableBuilder::ResolveInterfaceMethodsHook(ITable itable, size_t superItableSize)
{
    if (itable.Size() == superItableSize && numVmethods_ == 0) {
        return;
    }
    for (size_t i = 0; i < itable.Size(); ++i) {
        auto methods = itable[i].GetInterface()->GetVirtualMethods();
        for (size_t j = 0; j < methods.size(); ++j) {
            auto *method = &methods[j];
            MethodInfo info(method);
            if (auto slot = FindClassMethod(&info)) {
                dispatches_.push_back({IfaceMethodDispatch::Kind::CLASS_METHOD, method, *slot, i, j});
            } else if (itable.Size() != superItableSize) {
                if (auto dispatch = ResolveDefault(itable, superItableSize, method)) {
                    dispatch->itableIndex = i;
                    dispatch->methodIndex = j;
                    dispatches_.push_back(*dispatch);
                }
            }
        }
    }
}

std::optional<IfaceMethodDispatch> EtsVTableBuilder::ResolveDefault(ITable itable, size_t superItableSize,
                                                                    Method *method)
{
    // LinearizeITable places each interface after its parents. In reverse order
    // every more specific declaration, including an abstract one, is seen first.
    if (interfaceMethods_.empty()) {
        for (size_t i = itable.Size(); i > 0; --i) {
            for (auto &candidate : itable[i - 1].GetInterface()->GetVirtualMethods()) {
                auto &bucket = interfaceMethods_[GetHash32String(candidate.GetName().data)];
                if (bucket == nullptr) {
                    bucket = allocator_.New<Declarations>(allocator_);
                }
                bucket->emplace_back(&candidate, i <= superItableSize);
            }
        }
    }
    candidates_.clear();
    Method *implementation = nullptr;
    for (auto [candidate, inherited] : *interfaceMethods_.at(GetHash32String(method->GetName().data))) {
        auto *owner = candidate->GetClass();
        if (candidate->GetName() != method->GetName() || candidate->GetProtoId() != method->GetProtoId() ||
            (owner != method->GetClass() && !owner->Implements(method->GetClass()))) {
            continue;
        }
        // New interfaces precede the inherited ones in this traversal.
        // If none refines this entry, retain the superclass's resolved slot.
        if (inherited && candidates_.empty()) {
            return std::nullopt;
        }
        if (std::any_of(candidates_.begin(), candidates_.end(),
                        [owner](Method *other) { return other->GetClass()->Implements(owner); })) {
            continue;
        }
        candidates_.push_back(candidate);
        if (!candidate->IsAbstract()) {
            implementation = candidate;
        }
    }

    using Kind = IfaceMethodDispatch::Kind;
    if (implementation == nullptr) {
        return IfaceMethodDispatch {Kind::AME, candidates_.front()};
    }
    if (candidates_.size() > 1) {
        auto &entry = vtable_.AddCopiedEntry(allocator_.New<MethodInfo>(method));
        entry.SetStatus(CopiedMethod::Status::CONFLICT);
        return IfaceMethodDispatch {Kind::COPIED_CONFLICT, method, entry.GetIndex()};
    }
    MethodInfo info(implementation);
    for (auto it = SameNameMethodInfoIterator(vtable_.CopiedMethods(), &info); !it.IsEmpty(); it.Next()) {
        auto &[copy, entry] = it.Value();
        if (copy->GetMethod() == implementation && entry.GetStatus() == CopiedMethod::Status::ORDINARY) {
            return IfaceMethodDispatch {Kind::COPIED_ORDINARY, implementation, entry.GetIndex()};
        }
    }
    UNREACHABLE();
}

}  // namespace ark::ets
