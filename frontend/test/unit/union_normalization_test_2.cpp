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

#include "ir/ts/tsTypeAliasDeclaration.h"
#include <gtest/gtest.h>
#include <algorithm>

#include "checker/SemanticAnalyzer.h"
#include "checker/checker.h"
#include "compiler/core/compilerImpl.h"
#include "compiler/core/astCompiler.h"
#include "compiler/core/emitter.h"
#include "compiler/core/codeGen.h"
#include "compiler/core/regSpiller.h"
#include "compiler/lowering/phase.h"
#include "es2panda.h"
#include "util/eheap.h"
#include "public/public.h"
#include "util/arktsconfig.h"
#include "util/generateBin.h"
#include "varbinder/binder.h"
#include "test/utils/panda_executable_path_getter.h"
#include "checker/types/globalTypesHolder.h"
#include "test/unit/union_normalisation_test.h"

using ark::es2panda::gtests::UnionNormalizationTest;

namespace ark::es2panda {

TEST_F(UnionNormalizationTest, UnionWithSubTypes1)
{
    // Test 4 cases of normalization
    static constexpr std::string_view SRC =
        "\
        class Base {}\
        class Derived1 extends Base {}\
        class Derived2 extends Base {}\
        ";
    InitializeChecker("_.ets", SRC);

    auto program = Program();
    ASSERT(program);

    auto *const baseType = FindClassType(program->Binder(), "Base");
    ASSERT_NE(baseType, nullptr);
    auto *const derived1Type = FindClassType(program->Binder(), "Derived1");
    ASSERT_NE(derived1Type, nullptr);
    auto *const derived2Type = FindClassType(program->Binder(), "Derived2");
    ASSERT_NE(derived2Type, nullptr);

    auto checker = Checker();
    ASSERT(checker);

    // Test normalization: Derived1 | Base ==> Base
    std::vector<checker::Type *> unionConstituents1;
    unionConstituents1.emplace_back(derived1Type);
    unionConstituents1.emplace_back(baseType);

    // Create union type, which will be normalized inside creation function
    auto *const un1 = checker->CreateUnionType(std::move(unionConstituents1));
    ASSERT_TRUE(un1->IsUnionType());
    auto *const normalizedType1 = un1->AsUnionType()->NormalizedType();
    ASSERT_NE(normalizedType1, nullptr);
    ASSERT_TRUE(normalizedType1->IsObjectType());
    ASSERT_EQ(normalizedType1, baseType);

    // Test normalization: Base | Derived2 ==> Base
    std::vector<checker::Type *> unionConstituents2;
    unionConstituents2.emplace_back(baseType);
    unionConstituents2.emplace_back(derived2Type);

    // Create union type, which will be normalized inside creation function
    auto *const un2 = checker->CreateUnionType(std::move(unionConstituents2));
    ASSERT_TRUE(un2->IsUnionType());
    auto *const normalizedType2 = un2->AsUnionType()->NormalizedType();
    ASSERT_NE(normalizedType2, nullptr);
    ASSERT_TRUE(normalizedType2->IsObjectType());
    ASSERT_EQ(normalizedType2, baseType);
}

TEST_F(UnionNormalizationTest, UnionWithSubTypes2)
{
    static constexpr std::string_view SRC =
        "\
        class Base {}\
        class Derived1 extends Base {}\
        class Derived2 extends Base {}\
        ";
    InitializeChecker("_.ets", SRC);

    auto program = Program();
    ASSERT(program);

    auto *const baseType = FindClassType(program->Binder(), "Base");
    ASSERT_NE(baseType, nullptr);
    auto *const derived1Type = FindClassType(program->Binder(), "Derived1");
    ASSERT_NE(derived1Type, nullptr);
    auto *const derived2Type = FindClassType(program->Binder(), "Derived2");
    ASSERT_NE(derived2Type, nullptr);

    auto checker = Checker();
    ASSERT(checker);
    // Test normalization: Derived1 | Derived2 ==> Derived1 | Derived2
    std::vector<checker::Type *> unionConstituents3;
    unionConstituents3.emplace_back(derived1Type);
    unionConstituents3.emplace_back(derived2Type);
    // Create union type, which will be normalized inside creation function
    auto *const normalizedType3 = checker->CreateUnionType(std::move(unionConstituents3));
    ASSERT_NE(normalizedType3, nullptr);
    auto *const unionType = normalizedType3->AsUnionType();
    ASSERT_EQ(unionType->ConstituentTypes().size(), SIZE2);
    ASSERT_EQ(unionType->ConstituentTypes().at(IDX0), derived1Type);
    ASSERT_EQ(unionType->ConstituentTypes().at(IDX1), derived2Type);

    // Test normalization: Derived2 | Base | Derived1 ==> Base
    std::vector<checker::Type *> unionConstituents4;
    unionConstituents4.emplace_back(derived1Type);
    unionConstituents4.emplace_back(baseType);
    unionConstituents4.emplace_back(derived2Type);

    // Create union type, which will be normalized inside creation function
    auto *const un4 = checker->CreateUnionType(std::move(unionConstituents4));
    ASSERT_TRUE(un4->IsUnionType());
    auto *const normalizedType4 = un4->AsUnionType()->NormalizedType();
    ASSERT_NE(normalizedType4, nullptr);
    ASSERT_TRUE(normalizedType4->IsObjectType());
    ASSERT_EQ(normalizedType4, baseType);
}

TEST_F(UnionNormalizationTest, DISABLED_UnionLinearization)
{
    // Test 3 cases of normalization
    static constexpr std::string_view SRC =
        "\
        class Base {}\
        class Derived1 extends Base {}\
        class Derived2 extends Base {}\
        type UT = int | string\
        \
        type UT1 = int | (int | string) | number\
        type UT2 = int | UT | number\
        type UT3 = int | (Derived2 | Base) | Derived1 | (string | number | short) | (int | string)\
        ";
    InitializeChecker("_.ets", SRC);

    auto program = Program();
    ASSERT(program);

    auto *varbinder = program->Binder();
    auto *const baseType = FindClassType(varbinder, "Base");
    ASSERT_NE(baseType, nullptr);
    auto *const derived1Type = FindClassType(program->Binder(), "Derived1");
    ASSERT_NE(derived1Type, nullptr);
    auto *const derived2Type = FindClassType(program->Binder(), "Derived2");
    ASSERT_NE(derived2Type, nullptr);

    auto checker = Checker();
    ASSERT(checker);

    // Test normalization: int | (int | string) | number ==> string | number
    auto *const ut1Type = FindTypeAlias(checker, "UT1");
    ASSERT_NE(ut1Type, nullptr);
    ASSERT_TRUE(ut1Type->IsUnionType());
    auto *ut1 = ut1Type->AsUnionType();
    ASSERT_EQ(ut1->ConstituentTypes().size(), SIZE2);
    ASSERT_EQ(ut1->ConstituentTypes().at(IDX0), checker->GlobalBuiltinStringType());
    ASSERT_EQ(ut1->ConstituentTypes().at(IDX1), checker->GetGlobalTypesHolder()->GlobalDoubleBuiltinType());

    // Test normalization: int | UT | number ==> string | number
    auto *const ut2Type = FindTypeAlias(checker, "UT2");
    ASSERT_NE(ut2Type, nullptr);
    ASSERT_TRUE(ut2Type->IsUnionType());
    auto *ut2 = ut2Type->AsUnionType();
    ASSERT_EQ(ut2->ConstituentTypes().size(), SIZE2);
    ASSERT_EQ(ut2->ConstituentTypes().at(IDX0), checker->GlobalBuiltinStringType());
    ASSERT_EQ(ut2->ConstituentTypes().at(IDX1), checker->GetGlobalTypesHolder()->GlobalDoubleBuiltinType());

    // Test normalization:
    // int | (Derived2 | Base) | Derived1 | (string | number | short) | (int | string) ==> Base | string | number
    auto *const ut3Type = FindTypeAlias(checker, "UT3");
    ASSERT_NE(ut3Type, nullptr);
    ASSERT_TRUE(ut3Type->IsUnionType());
    auto *ut3 = ut3Type->AsUnionType();
    ASSERT_EQ(ut3->ConstituentTypes().size(), SIZE3);
    ASSERT_EQ(ut3->ConstituentTypes().at(IDX0), baseType);
    ASSERT_EQ(ut3->ConstituentTypes().at(IDX1), checker->GlobalBuiltinStringType());
    ASSERT_EQ(ut3->ConstituentTypes().at(IDX2), checker->GetGlobalTypesHolder()->GlobalDoubleBuiltinType());
}

TEST_F(UnionNormalizationTest, UnionStringLiterals1)
{
    InitializeChecker("_.ets", "");

    auto checker = Checker();
    ASSERT(checker);

    // Test normalization: string | "abc" ==> string
    std::vector<checker::Type *> unionConstituents1;
    unionConstituents1.emplace_back(checker->GlobalBuiltinStringType());
    unionConstituents1.emplace_back(checker->CreateStringLiteralType("abc"));

    // Create union type, which will be normalized inside creation function
    auto *const normalizedType1 = checker->CreateUnionType(std::move(unionConstituents1));
    ASSERT_NE(normalizedType1, nullptr);
    ASSERT_TRUE(normalizedType1->IsObjectType());
    ASSERT_EQ(normalizedType1, checker->GlobalBuiltinStringType());

    // Test normalization: "abc" | string | string ==> string
    std::vector<checker::Type *> unionConstituents2;
    unionConstituents2.emplace_back(checker->CreateStringLiteralType("abc"));
    unionConstituents2.emplace_back(checker->GlobalBuiltinStringType());
    unionConstituents2.emplace_back(checker->GlobalBuiltinStringType());

    // Create union type, which will be normalized inside creation function
    auto *const normalizedType2 = checker->CreateUnionType(std::move(unionConstituents2));
    ASSERT_NE(normalizedType2, nullptr);
    ASSERT_TRUE(normalizedType2->IsObjectType());
    ASSERT_EQ(normalizedType2, checker->GlobalBuiltinStringType());

    // Test normalization: number | "abc" | string | "xy" ==> number | string
    std::vector<checker::Type *> unionConstituents3;
    unionConstituents3.emplace_back(checker->GlobalDoubleBuiltinType());
    unionConstituents3.emplace_back(checker->CreateStringLiteralType("abc"));
    unionConstituents3.emplace_back(checker->GlobalBuiltinStringType());
    unionConstituents3.emplace_back(checker->CreateStringLiteralType("xy"));

    // Create union type, which will be normalized inside creation function
    auto *const normalizedType3 = checker->CreateUnionType(std::move(unionConstituents3));
    ASSERT_NE(normalizedType3, nullptr);
    ASSERT_TRUE(normalizedType3->IsUnionType());
    auto *const unionType = normalizedType3->AsUnionType();
    ASSERT_EQ(unionType->ConstituentTypes().size(), SIZE2);
    ASSERT_EQ(unionType->ConstituentTypes().at(IDX0), checker->GetGlobalTypesHolder()->GlobalDoubleBuiltinType());
    ASSERT_EQ(unionType->ConstituentTypes().at(IDX1), checker->GlobalBuiltinStringType());

    // Test normalization: "abcd" | "abcd" | "abcd" ==> "abcd"
    std::vector<checker::Type *> unionConstituents4;
    unionConstituents4.emplace_back(checker->CreateStringLiteralType("abcd"));
    unionConstituents4.emplace_back(checker->CreateStringLiteralType("abcd"));
    unionConstituents4.emplace_back(checker->CreateStringLiteralType("abcd"));

    // Create union type, which will be normalized inside creation function
    auto *const normalizedType4 = checker->CreateUnionType(std::move(unionConstituents4));
    ASSERT_NE(normalizedType4, nullptr);
    ASSERT_TRUE(normalizedType4->IsStringType());
    ASSERT_EQ(normalizedType4->AsStringType()->GetValue(), "abcd");
}

TEST_F(UnionNormalizationTest, UnionStringLiterals2)
{
    InitializeChecker("_.ets", "");

    auto checker = Checker();
    ASSERT(checker);

    // Test absence of normalization: "ab1" | "bc2" | "cd3" ==> "ab1" | "bc2" | "cd3"
    std::vector<checker::Type *> unionConstituents1;
    unionConstituents1.emplace_back(checker->CreateStringLiteralType("ab1"));
    unionConstituents1.emplace_back(checker->CreateStringLiteralType("bc2"));
    unionConstituents1.emplace_back(checker->CreateStringLiteralType("cd3"));

    // Create union type, which will be normalized inside creation function
    auto *const normalizedType1 = checker->CreateUnionType(std::move(unionConstituents1));
    ASSERT_NE(normalizedType1, nullptr);
    ASSERT_TRUE(normalizedType1->IsUnionType());
    auto *const unionType1 = normalizedType1->AsUnionType();
    ASSERT_EQ(unionType1->ConstituentTypes().size(), SIZE3);
    ASSERT_TRUE(unionType1->ConstituentTypes().at(IDX0)->IsStringType());
    ASSERT_EQ(unionType1->ConstituentTypes().at(IDX0)->AsStringType()->GetValue(), "ab1");
    ASSERT_TRUE(unionType1->ConstituentTypes().at(IDX1)->IsStringType());
    ASSERT_EQ(unionType1->ConstituentTypes().at(IDX1)->AsStringType()->GetValue(), "bc2");
    ASSERT_TRUE(unionType1->ConstituentTypes().at(IDX2)->IsStringType());
    ASSERT_EQ(unionType1->ConstituentTypes().at(IDX2)->AsStringType()->GetValue(), "cd3");

    // Test normalization: "ab1" | "bc2" | "ab1" ==> "ab1" | "bc2"
    std::vector<checker::Type *> unionConstituents2;
    unionConstituents2.emplace_back(checker->CreateStringLiteralType("ab1"));
    unionConstituents2.emplace_back(checker->CreateStringLiteralType("bc2"));
    unionConstituents2.emplace_back(checker->CreateStringLiteralType("ab1"));

    // Create union type, which will be normalized inside creation function
    auto *const normalizedType2 = checker->CreateUnionType(std::move(unionConstituents2));
    ASSERT_NE(normalizedType2, nullptr);
    ASSERT_TRUE(normalizedType2->IsUnionType());
    auto *const unionType2 = normalizedType2->AsUnionType();
    ASSERT_EQ(unionType2->ConstituentTypes().size(), SIZE2);
    ASSERT_TRUE(unionType2->ConstituentTypes().at(IDX0)->IsStringType());
    ASSERT_EQ(unionType2->ConstituentTypes().at(IDX0)->AsStringType()->GetValue(), "ab1");
    ASSERT_TRUE(unionType2->ConstituentTypes().at(IDX1)->IsStringType());
    ASSERT_EQ(unionType2->ConstituentTypes().at(IDX1)->AsStringType()->GetValue(), "bc2");

    // Test absence of normalization: "ab1" | "bc2" | "cd3" | string | int ==> string | int
    std::vector<checker::Type *> unionConstituents3;
    unionConstituents3.emplace_back(checker->CreateStringLiteralType("ab1"));
    unionConstituents3.emplace_back(checker->CreateStringLiteralType("bc2"));
    unionConstituents3.emplace_back(checker->CreateStringLiteralType("cd3"));
    unionConstituents3.emplace_back(checker->GlobalBuiltinStringType());
    unionConstituents3.emplace_back(checker->GlobalIntBuiltinType());

    // Create union type, which will be normalized inside creation function
    auto *const normalizedType3 = checker->CreateUnionType(std::move(unionConstituents3));
    ASSERT_NE(normalizedType3, nullptr);
    ASSERT_TRUE(normalizedType3->IsUnionType());
    auto *const unionType3 = normalizedType3->AsUnionType();
    ASSERT_EQ(unionType3->ConstituentTypes().size(), SIZE2);
    ASSERT_EQ(unionType3->ConstituentTypes().at(IDX0), checker->GlobalBuiltinStringType());
    ASSERT_EQ(unionType3->ConstituentTypes().at(IDX1), checker->GetGlobalTypesHolder()->GlobalIntegerBuiltinType());
}

TEST_F(UnionNormalizationTest, DISABLED_UnionWithNever)
{
    // Test normalization: int | never | number ==> number
    InitializeChecker("_.ets", "");

    auto checker = Checker();
    ASSERT(checker);

    std::vector<checker::Type *> unionConstituents;
    unionConstituents.emplace_back(checker->GlobalIntType());
    unionConstituents.emplace_back(checker->GetGlobalTypesHolder()->GlobalNeverType());
    unionConstituents.emplace_back(checker->GetGlobalTypesHolder()->GlobalDoubleBuiltinType());

    // Create union type, which will be normalized inside creation function
    auto *const normalizedType = checker->CreateUnionType(std::move(unionConstituents));
    ASSERT_NE(normalizedType, nullptr);
    ASSERT_TRUE(normalizedType->IsObjectType());
    ASSERT_EQ(normalizedType, checker->GetGlobalTypesHolder()->GlobalDoubleBuiltinType());
}

}  // namespace ark::es2panda