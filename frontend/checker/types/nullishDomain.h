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

#ifndef ES2PANDA_CHECKER_TYPES_NULLISH_DOMAIN_H
#define ES2PANDA_CHECKER_TYPES_NULLISH_DOMAIN_H

namespace ark::es2panda::checker {
class GlobalTypeContext;
class Type;

// A conservative source-value cover. A present bit is not an existence proof;
// an absent bit proves exclusion. Empty is distinct from wholly nullish.
struct NullishDomain final {
    bool nullValue;
    bool undefinedValue;
    bool other;
};
// A conservative certificate for explicit singleton members only: null is bit 0,
// undefined bit 1. Unknown operators and parameter bounds supply no membership
// evidence. Runtime erasure may use this to exclude explicit nil inputs without
// depending on a checker or reproducing the source relation's Boolean solver.
unsigned GetExplicitNullishMembers(GlobalTypeContext const &types, Type const *type);
}  // namespace ark::es2panda::checker
#endif
