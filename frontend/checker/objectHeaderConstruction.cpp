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

#include "checker/checker.h"
#include "checker/declarations.h"
#include "checker/queryCacheScope.h"
#include "checker/types/ets/objectType.h"

#include <algorithm>
#include <vector>

namespace ark::es2panda::checker {
// These identities may be reserved for recursive lookup before their source
// declaration has finished its header. The work belongs to construction, never
// to completed TypeRelation answers or a second mutable header in the type.
static bool TryFinishObjectHeader(Checker *checker, ObjectType *source, ObjectType *result,
                                  Substitution const &substitution)
{
    ES2PANDA_ASSERT(!result->IsHeaderComplete());
    auto &context = *checker->ExpansionContext();
    auto *declaration = source->GetOriginalBaseType();
    if (!source->IsHeaderComplete() || !context.CanExpand(declaration)) {
        return false;
    }
    // Node<T> may extend Wrapper<Node<Array<T>>>. The component Node<Array<T>>
    // already has exact arguments. Expanding its ancestors eagerly would visit
    // Node<Array<Array<T>>> and continue indefinitely.
    TypeExpansionContext::Scope expansion(context, declaration);
    QueryCacheScope publication;
    auto *projection = result->GetUtilityProjection();
    auto project = [&](ObjectType *base) {
        if (projection == nullptr) {
            return base->Substitute(checker->Relation(), &substitution);
        }
        Type *view = base;
        if (projection->removeNullish) {
            view = checker->HandleRequiredType(view);
        }
        // A Partial carrier already has Partial bases. Its physical Object
        // boundary must stay Object, rather than introducing a self-supertype.
        if (projection->optional && base->IsPartial()) {
            view = checker->CreatePartialType(view);
        }
        if (result->HasTypeFlag(TypeFlag::READONLY)) {
            view = checker->GetReadonlyType(view);
        }
        return view->AsObjectType();
    };
    auto *super = source->SuperType() == nullptr ? nullptr : project(source->SuperType());
    std::vector<ObjectType *> interfaces;
    interfaces.reserve(source->Interfaces().size());
    for (auto *base : source->Interfaces()) {
        interfaces.push_back(project(base));
    }
    if (!publication.IsComplete()) {
        return false;
    }
    result->SetEnclosingType(source->EnclosingType());
    if (super != nullptr) {
        result->SetSuperType(super);
    }
    for (auto *base : interfaces) {
        result->AddInterface(base);
    }
    result->MarkHeaderResolved(ObjectFlags::RESOLVED_HEADER);
    CompleteObjectHeaderApplications(checker, result);
    return true;
}

void ConstructObjectHeader(Checker *checker, ObjectType *source, ObjectType *result, Substitution const &substitution)
{
    if (!TryFinishObjectHeader(checker, source, result, substitution)) {
        checker->Types().pendingObjectHeaders_.push_back({source, result, substitution});
    }
}

static void RetryObjectHeader(Checker *checker, std::vector<PendingObjectHeader> &pending, ObjectType const *result)
{
    auto found = std::find_if(pending.begin(), pending.end(),
                              [result](auto const &entry) { return entry.result == result; });
    if (found == pending.end()) {
        return;
    }
    // A recursive lookup can reuse the reserved type while this call constructs its bases.
    auto entry = std::move(*found);
    pending.erase(found);
    if (!TryFinishObjectHeader(checker, entry.source, entry.result, entry.substitution)) {
        pending.push_back(std::move(entry));
    }
}

void ResolveApplicationHeader(Checker *checker, ObjectType const *application)
{
    if (!application->IsHeaderComplete()) {
        RetryObjectHeader(checker, checker->Types().pendingObjectHeaders_, application);
        if (!application->IsHeaderComplete()) {
            QueryCacheScope::MarkIncomplete();
        }
    }
}

void CompleteObjectHeaderApplications(Checker *checker, ObjectType *source)
{
    if (!source->IsHeaderComplete()) {
        return;
    }
    auto &pending = checker->Types().pendingObjectHeaders_;
    std::vector<ObjectType *> applications;
    for (auto const &entry : pending) {
        if (entry.source == source) {
            applications.push_back(entry.result);
        }
    }
    for (auto *application : applications) {
        RetryObjectHeader(checker, pending, application);
    }
}
}  // namespace ark::es2panda::checker
