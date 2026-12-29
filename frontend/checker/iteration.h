/**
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

#ifndef ES2PANDA_CHECKER_ITERATION_H
#define ES2PANDA_CHECKER_ITERATION_H

#include "libarkbase/utils/span.h"

namespace ark::es2panda::ir {
class Expression;
}

namespace ark::es2panda::varbinder {
class LocalVariable;
}

namespace ark::es2panda::checker {

class Checker;
class Signature;
class Type;
struct UnionDispatchArm;

struct IteratorEntry {
    Type *receiver;
    Signature const *open;
};

// The selections used to check an iterator also determine the runtime calls.
struct IteratorProtocol {
    Type *element {};
    Signature const *open {};
    Signature const *next {};
    varbinder::LocalVariable const *done {};
    varbinder::LocalVariable const *value {};
    Type *receiverView {};
    Span<UnionDispatchArm const> dispatch {};  // Structural sources with no shared open operation.
};

// Use the common Iterable entry when its applied contract covers every
// receiver. This has the same virtual dispatch as reading through Iterable.
IteratorProtocol SelectCommonIterator(Checker *checker, Type *receiver, Type *element, ir::Expression const *use);
IteratorProtocol SelectUnionIterator(Checker *checker, Type *receiver, Type *element, Span<IteratorEntry const> entries,
                                     ir::Expression const *use);

struct SpreadInfo {
    Type *element;
    IteratorProtocol iterator {};
};

}  // namespace ark::es2panda::checker

#endif
