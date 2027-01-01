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

#ifndef ES2PANDA_COMPILER_RUNTIME_TYPE_ENCODING_H
#define ES2PANDA_COMPILER_RUNTIME_TYPE_ENCODING_H
#include "assembly-type.h"
#include "checker/typeErasure.h"

#include <optional>
#include <unordered_set>
#include <vector>

namespace ark::es2panda::compiler {
// One output owns its descriptors and their dependency order. A type query
// alone (e.g. comparing two carriers) does not request an ABC record.
class TypeRecords final {
public:
    checker::RuntimeType const &Get(checker::Type const *type);
    checker::RuntimeType const &Use(checker::Type const *type,
                                    checker::RuntimeTypeUse use = checker::RuntimeTypeUse::VALUE);

    auto const &Records() const
    {
        return records_;
    }

private:
    checker::RuntimeTypeQuery Query(checker::Type const *type);
    void Register(checker::RuntimeType const &view);

    std::optional<checker::RuntimeTypeStorage> storage_;
    std::unordered_set<checker::RuntimeType const *> registered_;
    std::vector<checker::RuntimeType const *> records_;
};

// The backend boundary consumes a structured runtime projection. Descriptor
// grammar belongs to the assembler; never reproduce it on semantic types.
pandasm::Type EncodeRuntimeType(checker::RuntimeType const &type);

}  // namespace ark::es2panda::compiler
#endif
