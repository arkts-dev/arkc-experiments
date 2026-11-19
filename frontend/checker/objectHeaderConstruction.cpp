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

#include "checker/declarations.h"
#include <algorithm>
#include "checker/checker.h"
#include "checker/types/ets/objectType.h"

namespace ark::es2panda::checker {
// These identities may be reserved for recursive lookup before their source
// declaration has finished its header. The work belongs to construction, never
// to completed TypeRelation answers or a second mutable header in the type.
static void FinishObjectHeader(Checker *checker, ObjectType *source, ObjectType *result,
                               Substitution const &substitution)
{
    ES2PANDA_ASSERT(source->IsHeaderComplete() && !result->IsHeaderComplete());
    result->SetEnclosingType(source->EnclosingType());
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
    if (source->SuperType() != nullptr) {
        result->SetSuperType(project(source->SuperType()));
    }
    for (auto *base : source->Interfaces()) {
        result->AddInterface(project(base));
    }
    result->MarkHeaderResolved(ObjectFlags::RESOLVED_HEADER);
    CompleteObjectHeaderApplications(checker, result);
}

void ConstructObjectHeader(Checker *checker, ObjectType *source, ObjectType *result, Substitution const &substitution)
{
    if (source->IsHeaderComplete()) {
        FinishObjectHeader(checker, source, result, substitution);
    } else {
        checker->root_.pendingObjectHeaders_.push_back({source, result, substitution});
    }
}

void CompleteObjectHeaderApplications(Checker *checker, ObjectType *source)
{
    if (!source->IsHeaderComplete()) {
        return;
    }
    auto &pending = checker->root_.pendingObjectHeaders_;
    for (;;) {
        auto found = std::find_if(pending.begin(), pending.end(),
                                  [source](auto const &entry) { return entry.source == source; });
        if (found == pending.end()) {
            return;
        }
        auto entry = std::move(*found);
        pending.erase(found);
        FinishObjectHeader(checker, source, entry.result, entry.substitution);
    }
}
}  // namespace ark::es2panda::checker
