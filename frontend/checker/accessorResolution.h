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

#ifndef ES2PANDA_CHECKER_ACCESSOR_RESOLUTION_H
#define ES2PANDA_CHECKER_ACCESSOR_RESOLUTION_H

#include "util/eheap.h"

#include <variant>

namespace ark::es2panda::ir {
class Expression;
}

namespace ark::es2panda::lexer {
class SourcePosition;
}

namespace ark::es2panda::checker {
class Checker;
class Signature;
class MethodType;
class Type;

enum class AccessorKind { GETTER, SETTER };

using StoreOperand = std::variant<ir::Expression *, Type *>;
StoreOperand GetStoreOperand(ir::Expression *target, Type *extracted = nullptr);

// A checked access records both operations independently. A compound access can
// read through one declaration and write through another, including a mix of
// ordinary and extension accessors. A single computed access records the
// selected index method in the corresponding slot.
class AccessorResolution final {
public:
    AccessorResolution(Signature const *getter, Signature const *setter);

    Signature const *Getter() const noexcept
    {
        return getter_;
    }

    Signature const *Setter() const noexcept
    {
        return setter_;
    }

private:
    EPtr<Signature const> const getter_;
    EPtr<Signature const> const setter_;
};

bool HasOrdinaryAccessor(MethodType const *method, AccessorKind kind);
Signature const *ResolveOrdinaryGetter(Checker *checker, MethodType const *method,
                                       lexer::SourcePosition const &position);
Signature const *ResolveOrdinarySetter(Checker *checker, MethodType const *method, StoreOperand value,
                                       ir::Expression *use);
}  // namespace ark::es2panda::checker

#endif
