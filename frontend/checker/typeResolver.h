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

#ifndef ES2PANDA_CHECKER_TYPE_RESOLVER_H
#define ES2PANDA_CHECKER_TYPE_RESOLVER_H

#include "ir/astNodeForwards.h"

namespace ark::es2panda::checker {
class Checker;
class Type;

// Resolves type syntax to semantic types. The Checker argument supplies the
// existing declaration environment and construction services; narrowing those
// dependencies is separate from moving semantic work out of syntax nodes.
// Existing metadata caches and the order of generic checks are preserved.
class TypeResolver final {
public:
    explicit TypeResolver(Checker *checker) : checker_(checker) {}

    Type *Resolve(ir::TypeNode *node);

private:
    Checker *checker_;
};
}  // namespace ark::es2panda::checker

#endif
