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

#ifndef ES2PANDA_CHECKER_DECLARATION_TYPE_CONTEXT_H
#define ES2PANDA_CHECKER_DECLARATION_TYPE_CONTEXT_H

#include "checker/types/type.h"
#include "checker/types/ets/objectTypeConstants.h"

namespace ark::es2panda::checker {
class Checker;
class TypeRelation;
class ObjectType;

// A temporary declaration query. It borrows an explicit checking operation and
// the nominal representation being completed; neither retains this context.
class DeclarationTypeContext final {
public:
    DeclarationTypeContext(TypeRelation *relation, ObjectType const *object);
    NO_COPY_SEMANTIC(DeclarationTypeContext);
    NO_MOVE_SEMANTIC(DeclarationTypeContext);

    void ResolveMembers();

private:
    void ResolveMembersImpl();
    void InstantiateMembers();
    template <typename MapFn>
    void CopyPropertyGroup(PropertyType type, MapFn &&mapFn, const Substitution &substitution);

    TypeRelation *const relation_;
    Checker *const checker_;
    ObjectType const *const object_;
};
}  // namespace ark::es2panda::checker

#endif
