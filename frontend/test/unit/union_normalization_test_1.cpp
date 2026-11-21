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

#include "checker/checker.h"
#include "checker/semanticAnalyzer.h"
#include "checker/typeCreation.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/ets/unionType.h"
#include "checker/types/globalTypesHolder.h"
#include "compiler/core/astCompiler.h"
#include "compiler/core/codeGen.h"
#include "compiler/core/compilerImpl.h"
#include "compiler/core/emitter.h"
#include "compiler/core/regSpiller.h"
#include "compiler/lowering/phase.h"
#include "es2panda.h"
#include "ir/ts/tsTypeAliasDeclaration.h"
#include "public/public.h"
#include "test/unit/union_normalisation_test.h"
#include "test/utils/panda_executable_path_getter.h"
#include "util/arktsconfig.h"
#include "util/eheap.h"
#include "util/generateBin.h"
#include "varbinder/binder.h"

#include <algorithm>
#include <gtest/gtest.h>

using ark::es2panda::gtests::UnionNormalizationTest;

namespace ark::es2panda {
TEST_F(UnionNormalizationTest, UnionWithObject)
{
    // Test normalization: int | Object | string ==> Object
    InitializeChecker("_.ets", "");

    auto checker = Checker();
    ASSERT(checker);

    std::vector<checker::Type *> unionConstituents;
    unionConstituents.emplace_back(checker->GlobalIntBuiltinType());
    unionConstituents.emplace_back(checker->GetGlobalTypesHolder()->GlobalObjectType());
    unionConstituents.emplace_back(checker->GetGlobalTypesHolder()->GlobalStringBuiltinType());

    // Construct the immutable disjunction; normalization is a separate query.
    auto *const un = checker::CreateUnionType(checker, std::move(unionConstituents));
    ASSERT_TRUE(un->IsUnionType());
    auto *const normalizedType = checker->GetNormalizedType(un);
    ASSERT_NE(normalizedType, nullptr);
    ASSERT_TRUE(normalizedType->IsObjectType());
    ASSERT_EQ(normalizedType, checker->GlobalObjectType());
}

TEST_F(UnionNormalizationTest, UnionWithIdenticalTypes1)
{
    // Test normalization: number | Base | string | number ==> number | Base | string
    InitializeChecker("_.ets", "class Base {}");

    auto program = Program();
    ASSERT(program);

    auto *const baseType = FindClassType(program->Binder(), "Base");
    ASSERT_NE(baseType, nullptr);

    auto checker = Checker();
    ASSERT(checker);

    std::vector<checker::Type *> unionConstituents;
    unionConstituents.emplace_back(checker->GlobalDoubleBuiltinType());
    unionConstituents.emplace_back(baseType);
    unionConstituents.emplace_back(checker->GlobalBuiltinStringType());
    unionConstituents.emplace_back(checker->GlobalDoubleBuiltinType());

    // Construct the immutable disjunction; normalization is a separate query.
    auto *const normalizedType = checker::CreateUnionType(checker, std::move(unionConstituents));
    ASSERT_NE(normalizedType, nullptr);
    ASSERT_TRUE(normalizedType->IsUnionType());
    auto *const unionType = normalizedType->AsUnionType();
    ASSERT_EQ(unionType->ConstituentTypes().size(), SIZE3);
    ASSERT_EQ(unionType->ConstituentTypes().at(IDX0), checker->GetGlobalTypesHolder()->GlobalDoubleBuiltinType());
    ASSERT_EQ(unionType->ConstituentTypes().at(IDX1), baseType);
    ASSERT_EQ(unionType->ConstituentTypes().at(IDX2), checker->GlobalBuiltinStringType());
}

TEST_F(UnionNormalizationTest, DISABLED_UnionWithIdenticalTypes2)
{
    // Test normalization: Base | int | Base | double | short | number ==> Base | number
    InitializeChecker("_.ets", "class Base {}");

    auto program = Program();
    ASSERT(program);

    auto *const baseType = FindClassType(program->Binder(), "Base");
    ASSERT_NE(baseType, nullptr);

    auto checker = Checker();
    ASSERT(checker);

    std::vector<checker::Type *> unionConstituents;
    unionConstituents.emplace_back(baseType);
    unionConstituents.emplace_back(checker->GlobalIntType());
    unionConstituents.emplace_back(baseType);
    unionConstituents.emplace_back(checker->GlobalDoubleType());
    unionConstituents.emplace_back(checker->GlobalShortType());
    unionConstituents.emplace_back(checker->GlobalDoubleType());

    // Construct the immutable disjunction; normalization is a separate query.
    auto *const normalizedType = checker::CreateUnionType(checker, std::move(unionConstituents));
    ASSERT_NE(normalizedType, nullptr);
    ASSERT_TRUE(normalizedType->IsUnionType());
    auto *const unionType = normalizedType->AsUnionType();
    ASSERT_EQ(unionType->ConstituentTypes().size(), SIZE2);
    ASSERT_EQ(unionType->ConstituentTypes().at(IDX0), baseType);
    ASSERT_EQ(unionType->ConstituentTypes().at(IDX1), checker->GetGlobalTypesHolder()->GlobalDoubleBuiltinType());
}

TEST_F(UnionNormalizationTest, DISABLED_UnionWithNumeric1)
{
    // Test normalization: boolean | int | double | short ==> boolean | double
    InitializeChecker("_.ets", "");

    auto checker = Checker();
    ASSERT(checker);

    std::vector<checker::Type *> unionConstituents;
    unionConstituents.emplace_back(checker->GlobalBooleanType());
    unionConstituents.emplace_back(checker->GlobalIntType());
    unionConstituents.emplace_back(checker->GlobalDoubleType());
    unionConstituents.emplace_back(checker->GlobalShortType());

    // Construct the immutable disjunction; normalization is a separate query.
    auto *const normalizedType = checker::CreateUnionType(checker, std::move(unionConstituents));
    ASSERT_NE(normalizedType, nullptr);
    ASSERT_TRUE(normalizedType->IsUnionType());
    auto *const unionType = normalizedType->AsUnionType();
    ASSERT_EQ(unionType->ConstituentTypes().size(), SIZE2);
    ASSERT_EQ(unionType->ConstituentTypes().at(IDX0), checker->GetGlobalTypesHolder()->GlobalBooleanBuiltinType());
    ASSERT_EQ(unionType->ConstituentTypes().at(IDX1), checker->GetGlobalTypesHolder()->GlobalDoubleBuiltinType());
}

TEST_F(UnionNormalizationTest, DISABLED_UnionWithNumeric2)
{
    // Test normalization: string | int | Base | double | short ==> string | Base | double
    InitializeChecker("_.ets", "class Base {}");

    auto program = Program();
    ASSERT(program);

    auto *const baseType = FindClassType(program->Binder(), "Base");
    ASSERT_NE(baseType, nullptr);

    auto checker = Checker();
    ASSERT(checker);

    std::vector<checker::Type *> unionConstituents;
    unionConstituents.emplace_back(checker->GlobalBuiltinStringType());
    unionConstituents.emplace_back(checker->GlobalIntType());
    unionConstituents.emplace_back(baseType);
    unionConstituents.emplace_back(checker->GlobalDoubleType());
    unionConstituents.emplace_back(checker->GlobalShortType());

    // Construct the immutable disjunction; normalization is a separate query.
    auto *const normalizedType = checker::CreateUnionType(checker, std::move(unionConstituents));
    ASSERT_NE(normalizedType, nullptr);
    ASSERT_TRUE(normalizedType->IsUnionType());
    auto *const unionType = normalizedType->AsUnionType();
    ASSERT_EQ(unionType->ConstituentTypes().size(), SIZE3);
    ASSERT_EQ(unionType->ConstituentTypes().at(IDX0), checker->GlobalBuiltinStringType());
    ASSERT_EQ(unionType->ConstituentTypes().at(IDX1), baseType);
    ASSERT_EQ(unionType->ConstituentTypes().at(IDX2), checker->GetGlobalTypesHolder()->GlobalDoubleBuiltinType());
}
}  // namespace ark::es2panda
