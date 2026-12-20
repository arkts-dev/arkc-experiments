/**
 * Copyright (c) 2024 Huawei Device Co., Ltd.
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
#include "checker_test.h"
#include "ir/ts/tsTypeAliasDeclaration.h"
#include "ir/typeNode.h"

#include <algorithm>

namespace test::utils {

void CheckerTest::SetUpTestCase()
{
    // Several fixture suites can share one native executable and run in any
    // order. They borrow the process allocator; none owns a second initialization.
    if (!ark::es2panda::ScopedAllocatorsManager::IsInitialized()) {
        ark::es2panda::ScopedAllocatorsManager::Initialize();
    }
}

checker_alias::Type *CheckerTest::FindClassType(varbinder_alias::Binder *varbinder, std::string_view className)
{
    const auto &classDefs = varbinder->Program()->Records().ClassDefinitions();
    auto baseClass = std::find_if(classDefs.begin(), classDefs.end(), [className](ark::es2panda::ir::ClassDefinition *cdef) {
        return cdef->Ident()->Name().Is(className);
    });
    if (baseClass == classDefs.end()) {
        return nullptr;
    }
    return (*baseClass)->TsType();
}

checker_alias::Type *CheckerTest::FindTypeAlias(checker_alias::Checker *checker, std::string_view aliasName)
{
    auto *foundVar =
        checker->Scope()->FindLocal(aliasName, varbinder_alias::ResolveBindingOptions::TYPE_ALIASES)->AsLocalVariable();
    if (foundVar == nullptr) {
        return nullptr;
    }
    return foundVar->Declaration()->Node()->AsTSTypeAliasDeclaration()->TypeAnnotation()->TsType();
}

}  // namespace test::utils