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
#include <array>

#include "checker/ETSAnalyzer.h"
#include "checker/ETSchecker.h"
#include "compiler/core/compilerImpl.h"
#include "compiler/core/ETSCompiler.h"
#include "compiler/core/ETSemitter.h"
#include "compiler/core/ETSGen.h"
#include "compiler/core/regSpiller.h"
#include "compiler/lowering/phase.h"
#include "es2panda.h"
#include "util/eheap.h"
#include "public/public.h"
#include "util/arktsconfig.h"
#include "util/generateBin.h"
#include "varbinder/ETSBinder.h"
#include "test/utils/panda_executable_path_getter.h"
#include "checker/types/globalTypesHolder.h"
#include "checker/types/ets/etsArrayType.h"
#include "checker/types/ets/etsResizableArrayType.h"
#include "checker/types/ets/etsTypeParameter.h"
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

    auto *const baseType = FindClassType(program->VarBinder()->AsETSBinder(), "Base");
    ASSERT_NE(baseType, nullptr);
    auto *const derived1Type = FindClassType(program->VarBinder()->AsETSBinder(), "Derived1");
    ASSERT_NE(derived1Type, nullptr);
    auto *const derived2Type = FindClassType(program->VarBinder()->AsETSBinder(), "Derived2");
    ASSERT_NE(derived2Type, nullptr);

    auto checker = Checker();
    ASSERT(checker);

    // Test normalization: Derived1 | Base ==> Base
    std::vector<checker::Type *> unionConstituents1;
    unionConstituents1.emplace_back(derived1Type);
    unionConstituents1.emplace_back(baseType);

    // Create union type, which will be normalized inside creation function
    auto *const un1 = checker->CreateETSUnionType(std::move(unionConstituents1));
    ASSERT_TRUE(un1->IsETSUnionType());
    auto *const normalizedType1 = un1->AsETSUnionType()->NormalizedType();
    ASSERT_NE(normalizedType1, nullptr);
    ASSERT_TRUE(normalizedType1->IsETSObjectType());
    ASSERT_EQ(normalizedType1, baseType);

    // Test normalization: Base | Derived2 ==> Base
    std::vector<checker::Type *> unionConstituents2;
    unionConstituents2.emplace_back(baseType);
    unionConstituents2.emplace_back(derived2Type);

    // Create union type, which will be normalized inside creation function
    auto *const un2 = checker->CreateETSUnionType(std::move(unionConstituents2));
    ASSERT_TRUE(un2->IsETSUnionType());
    auto *const normalizedType2 = un2->AsETSUnionType()->NormalizedType();
    ASSERT_NE(normalizedType2, nullptr);
    ASSERT_TRUE(normalizedType2->IsETSObjectType());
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

    auto *const baseType = FindClassType(program->VarBinder()->AsETSBinder(), "Base");
    ASSERT_NE(baseType, nullptr);
    auto *const derived1Type = FindClassType(program->VarBinder()->AsETSBinder(), "Derived1");
    ASSERT_NE(derived1Type, nullptr);
    auto *const derived2Type = FindClassType(program->VarBinder()->AsETSBinder(), "Derived2");
    ASSERT_NE(derived2Type, nullptr);

    auto checker = Checker();
    ASSERT(checker);
    // Test normalization: Derived1 | Derived2 ==> Derived1 | Derived2
    std::vector<checker::Type *> unionConstituents3;
    unionConstituents3.emplace_back(derived1Type);
    unionConstituents3.emplace_back(derived2Type);
    // Create union type, which will be normalized inside creation function
    auto *const normalizedType3 = checker->CreateETSUnionType(std::move(unionConstituents3));
    ASSERT_NE(normalizedType3, nullptr);
    auto *const unionType = normalizedType3->AsETSUnionType();
    ASSERT_EQ(unionType->ConstituentTypes().size(), SIZE2);
    ASSERT_EQ(unionType->ConstituentTypes().at(IDX0), derived1Type);
    ASSERT_EQ(unionType->ConstituentTypes().at(IDX1), derived2Type);

    // Test normalization: Derived2 | Base | Derived1 ==> Base
    std::vector<checker::Type *> unionConstituents4;
    unionConstituents4.emplace_back(derived1Type);
    unionConstituents4.emplace_back(baseType);
    unionConstituents4.emplace_back(derived2Type);

    // Create union type, which will be normalized inside creation function
    auto *const un4 = checker->CreateETSUnionType(std::move(unionConstituents4));
    ASSERT_TRUE(un4->IsETSUnionType());
    auto *const normalizedType4 = un4->AsETSUnionType()->NormalizedType();
    ASSERT_NE(normalizedType4, nullptr);
    ASSERT_TRUE(normalizedType4->IsETSObjectType());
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

    auto *varbinder = program->VarBinder()->AsETSBinder();
    auto *const baseType = FindClassType(varbinder, "Base");
    ASSERT_NE(baseType, nullptr);
    auto *const derived1Type = FindClassType(program->VarBinder()->AsETSBinder(), "Derived1");
    ASSERT_NE(derived1Type, nullptr);
    auto *const derived2Type = FindClassType(program->VarBinder()->AsETSBinder(), "Derived2");
    ASSERT_NE(derived2Type, nullptr);

    auto checker = Checker();
    ASSERT(checker);

    // Test normalization: int | (int | string) | number ==> string | number
    auto *const ut1Type = FindTypeAlias(checker, "UT1");
    ASSERT_NE(ut1Type, nullptr);
    ASSERT_TRUE(ut1Type->IsETSUnionType());
    auto *ut1 = ut1Type->AsETSUnionType();
    ASSERT_EQ(ut1->ConstituentTypes().size(), SIZE2);
    ASSERT_EQ(ut1->ConstituentTypes().at(IDX0), checker->GlobalBuiltinETSStringType());
    ASSERT_EQ(ut1->ConstituentTypes().at(IDX1), checker->GetGlobalTypesHolder()->GlobalDoubleBuiltinType());

    // Test normalization: int | UT | number ==> string | number
    auto *const ut2Type = FindTypeAlias(checker, "UT2");
    ASSERT_NE(ut2Type, nullptr);
    ASSERT_TRUE(ut2Type->IsETSUnionType());
    auto *ut2 = ut2Type->AsETSUnionType();
    ASSERT_EQ(ut2->ConstituentTypes().size(), SIZE2);
    ASSERT_EQ(ut2->ConstituentTypes().at(IDX0), checker->GlobalBuiltinETSStringType());
    ASSERT_EQ(ut2->ConstituentTypes().at(IDX1), checker->GetGlobalTypesHolder()->GlobalDoubleBuiltinType());

    // Test normalization:
    // int | (Derived2 | Base) | Derived1 | (string | number | short) | (int | string) ==> Base | string | number
    auto *const ut3Type = FindTypeAlias(checker, "UT3");
    ASSERT_NE(ut3Type, nullptr);
    ASSERT_TRUE(ut3Type->IsETSUnionType());
    auto *ut3 = ut3Type->AsETSUnionType();
    ASSERT_EQ(ut3->ConstituentTypes().size(), SIZE3);
    ASSERT_EQ(ut3->ConstituentTypes().at(IDX0), baseType);
    ASSERT_EQ(ut3->ConstituentTypes().at(IDX1), checker->GlobalBuiltinETSStringType());
    ASSERT_EQ(ut3->ConstituentTypes().at(IDX2), checker->GetGlobalTypesHolder()->GlobalDoubleBuiltinType());
}

TEST_F(UnionNormalizationTest, UnionStringLiterals1)
{
    InitializeChecker("_.ets", "");

    auto checker = Checker();
    ASSERT(checker);

    // Test normalization: string | "abc" ==> string
    std::vector<checker::Type *> unionConstituents1;
    unionConstituents1.emplace_back(checker->GlobalBuiltinETSStringType());
    unionConstituents1.emplace_back(checker->CreateETSStringLiteralType("abc"));

    // Create union type, which will be normalized inside creation function
    auto *const normalizedType1 = checker->CreateETSUnionType(std::move(unionConstituents1));
    ASSERT_NE(normalizedType1, nullptr);
    ASSERT_TRUE(normalizedType1->IsETSObjectType());
    ASSERT_EQ(normalizedType1, checker->GlobalBuiltinETSStringType());

    // Test normalization: "abc" | string | string ==> string
    std::vector<checker::Type *> unionConstituents2;
    unionConstituents2.emplace_back(checker->CreateETSStringLiteralType("abc"));
    unionConstituents2.emplace_back(checker->GlobalBuiltinETSStringType());
    unionConstituents2.emplace_back(checker->GlobalBuiltinETSStringType());

    // Create union type, which will be normalized inside creation function
    auto *const normalizedType2 = checker->CreateETSUnionType(std::move(unionConstituents2));
    ASSERT_NE(normalizedType2, nullptr);
    ASSERT_TRUE(normalizedType2->IsETSObjectType());
    ASSERT_EQ(normalizedType2, checker->GlobalBuiltinETSStringType());

    // Test normalization: number | "abc" | string | "xy" ==> number | string
    std::vector<checker::Type *> unionConstituents3;
    unionConstituents3.emplace_back(checker->GlobalDoubleBuiltinType());
    unionConstituents3.emplace_back(checker->CreateETSStringLiteralType("abc"));
    unionConstituents3.emplace_back(checker->GlobalBuiltinETSStringType());
    unionConstituents3.emplace_back(checker->CreateETSStringLiteralType("xy"));

    // Create union type, which will be normalized inside creation function
    auto *const normalizedType3 = checker->CreateETSUnionType(std::move(unionConstituents3));
    ASSERT_NE(normalizedType3, nullptr);
    ASSERT_TRUE(normalizedType3->IsETSUnionType());
    auto *const unionType = normalizedType3->AsETSUnionType();
    ASSERT_EQ(unionType->ConstituentTypes().size(), SIZE2);
    ASSERT_EQ(unionType->ConstituentTypes().at(IDX0), checker->GetGlobalTypesHolder()->GlobalDoubleBuiltinType());
    ASSERT_EQ(unionType->ConstituentTypes().at(IDX1), checker->GlobalBuiltinETSStringType());

    // Test normalization: "abcd" | "abcd" | "abcd" ==> "abcd"
    std::vector<checker::Type *> unionConstituents4;
    unionConstituents4.emplace_back(checker->CreateETSStringLiteralType("abcd"));
    unionConstituents4.emplace_back(checker->CreateETSStringLiteralType("abcd"));
    unionConstituents4.emplace_back(checker->CreateETSStringLiteralType("abcd"));

    // Create union type, which will be normalized inside creation function
    auto *const normalizedType4 = checker->CreateETSUnionType(std::move(unionConstituents4));
    ASSERT_NE(normalizedType4, nullptr);
    ASSERT_TRUE(normalizedType4->IsETSStringType());
    ASSERT_EQ(normalizedType4->AsETSStringType()->GetValue(), "abcd");
}

TEST_F(UnionNormalizationTest, UnionStringLiterals2)
{
    InitializeChecker("_.ets", "");

    auto checker = Checker();
    ASSERT(checker);

    // Test absence of normalization: "ab1" | "bc2" | "cd3" ==> "ab1" | "bc2" | "cd3"
    std::vector<checker::Type *> unionConstituents1;
    unionConstituents1.emplace_back(checker->CreateETSStringLiteralType("ab1"));
    unionConstituents1.emplace_back(checker->CreateETSStringLiteralType("bc2"));
    unionConstituents1.emplace_back(checker->CreateETSStringLiteralType("cd3"));

    // Create union type, which will be normalized inside creation function
    auto *const normalizedType1 = checker->CreateETSUnionType(std::move(unionConstituents1));
    ASSERT_NE(normalizedType1, nullptr);
    ASSERT_TRUE(normalizedType1->IsETSUnionType());
    auto *const unionType1 = normalizedType1->AsETSUnionType();
    ASSERT_EQ(unionType1->ConstituentTypes().size(), SIZE3);
    ASSERT_TRUE(unionType1->ConstituentTypes().at(IDX0)->IsETSStringType());
    ASSERT_EQ(unionType1->ConstituentTypes().at(IDX0)->AsETSStringType()->GetValue(), "ab1");
    ASSERT_TRUE(unionType1->ConstituentTypes().at(IDX1)->IsETSStringType());
    ASSERT_EQ(unionType1->ConstituentTypes().at(IDX1)->AsETSStringType()->GetValue(), "bc2");
    ASSERT_TRUE(unionType1->ConstituentTypes().at(IDX2)->IsETSStringType());
    ASSERT_EQ(unionType1->ConstituentTypes().at(IDX2)->AsETSStringType()->GetValue(), "cd3");

    // Test normalization: "ab1" | "bc2" | "ab1" ==> "ab1" | "bc2"
    std::vector<checker::Type *> unionConstituents2;
    unionConstituents2.emplace_back(checker->CreateETSStringLiteralType("ab1"));
    unionConstituents2.emplace_back(checker->CreateETSStringLiteralType("bc2"));
    unionConstituents2.emplace_back(checker->CreateETSStringLiteralType("ab1"));

    // Create union type, which will be normalized inside creation function
    auto *const normalizedType2 = checker->CreateETSUnionType(std::move(unionConstituents2));
    ASSERT_NE(normalizedType2, nullptr);
    ASSERT_TRUE(normalizedType2->IsETSUnionType());
    auto *const unionType2 = normalizedType2->AsETSUnionType();
    ASSERT_EQ(unionType2->ConstituentTypes().size(), SIZE2);
    ASSERT_TRUE(unionType2->ConstituentTypes().at(IDX0)->IsETSStringType());
    ASSERT_EQ(unionType2->ConstituentTypes().at(IDX0)->AsETSStringType()->GetValue(), "ab1");
    ASSERT_TRUE(unionType2->ConstituentTypes().at(IDX1)->IsETSStringType());
    ASSERT_EQ(unionType2->ConstituentTypes().at(IDX1)->AsETSStringType()->GetValue(), "bc2");

    // Test absence of normalization: "ab1" | "bc2" | "cd3" | string | int ==> string | int
    std::vector<checker::Type *> unionConstituents3;
    unionConstituents3.emplace_back(checker->CreateETSStringLiteralType("ab1"));
    unionConstituents3.emplace_back(checker->CreateETSStringLiteralType("bc2"));
    unionConstituents3.emplace_back(checker->CreateETSStringLiteralType("cd3"));
    unionConstituents3.emplace_back(checker->GlobalBuiltinETSStringType());
    unionConstituents3.emplace_back(checker->GlobalIntBuiltinType());

    // Create union type, which will be normalized inside creation function
    auto *const normalizedType3 = checker->CreateETSUnionType(std::move(unionConstituents3));
    ASSERT_NE(normalizedType3, nullptr);
    ASSERT_TRUE(normalizedType3->IsETSUnionType());
    auto *const unionType3 = normalizedType3->AsETSUnionType();
    ASSERT_EQ(unionType3->ConstituentTypes().size(), SIZE2);
    ASSERT_EQ(unionType3->ConstituentTypes().at(IDX0), checker->GlobalBuiltinETSStringType());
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
    unionConstituents.emplace_back(checker->GetGlobalTypesHolder()->GlobalETSNeverType());
    unionConstituents.emplace_back(checker->GetGlobalTypesHolder()->GlobalDoubleBuiltinType());

    // Create union type, which will be normalized inside creation function
    auto *const normalizedType = checker->CreateETSUnionType(std::move(unionConstituents));
    ASSERT_NE(normalizedType, nullptr);
    ASSERT_TRUE(normalizedType->IsETSObjectType());
    ASSERT_EQ(normalizedType, checker->GetGlobalTypesHolder()->GlobalDoubleBuiltinType());
}

TEST_F(UnionNormalizationTest, ResizableArrayElementHasOneSourceOfTruth)
{
    InitializeChecker("array_element_truth.ets", "function main() {}");
    auto *checker = Checker();
    auto *array = Allocator()->New<checker::ETSResizableArrayType>(
        Allocator(), "", std::make_tuple(nullptr, checker::ETSObjectFlags::CLASS | checker::ETSObjectFlags::BUILTIN_ARRAY,
                                        checker->Relation()));
    auto *firstElement = checker->GlobalIntBuiltinType();
    auto *secondElement = checker->GlobalDoubleBuiltinType();
    array->SetTypeArguments(ArenaVector<checker::Type *>({firstElement}, Allocator()->Adapter()));
    auto const *constArray = array;
    EXPECT_EQ(array->ElementType(), firstElement);
    EXPECT_EQ(constArray->ElementType(), firstElement);

    array->SetTypeArguments(ArenaVector<checker::Type *>({secondElement}, Allocator()->Adapter()));
    EXPECT_EQ(array->ElementType(), secondElement);
    EXPECT_EQ(constArray->ElementType(), secondElement);
    checker::Type const *visited = nullptr;
    array->Iterate([&visited](checker::Type const *type) { visited = type; });
    EXPECT_EQ(visited, secondElement);

    auto *generic = checker->GlobalBuiltinETSResizableArrayType()->AsETSResizableArrayType();
    auto *parameter = generic->ElementType();
    auto *ints = checker->CreateETSResizableArrayType(firstElement);
    auto *doubles = checker->CreateETSResizableArrayType(secondElement);
    EXPECT_EQ(generic->ElementType(), parameter);
    EXPECT_EQ(ints->ElementType(), firstElement);
    EXPECT_EQ(doubles->ElementType(), secondElement);
    EXPECT_EQ(static_cast<checker::ETSResizableArrayType const *>(ints)->ElementType(), firstElement);
}

TEST_F(UnionNormalizationTest, FixedAndValueArrayQualifierLaws)
{
    InitializeChecker("array_qualifier_laws.ets", "class Base {} class Middle extends Base {} class Leaf extends Middle {}");
    auto *relation = Checker()->Relation();
    auto *binder = Program()->VarBinder()->AsETSBinder();
    std::array<checker::Type *, 3> elements {FindClassType(binder, "Leaf"), FindClassType(binder, "Middle"),
                                           FindClassType(binder, "Base")};
    for (auto *element : elements) {
        ASSERT_NE(element, nullptr);
    }

    auto checkPair = [relation](checker::ETSArrayType *source, checker::ETSArrayType *target, bool expected) {
        EXPECT_EQ(relation->IsSupertypeOf(target, source), expected);
        EXPECT_EQ(relation->IsAssignableTo(source, target), expected);
        relation->Result(false);
        target->IsSupertypeOf(relation, source);
        EXPECT_EQ(relation->IsTrue(), expected);
        relation->Result(false);
        target->AssignmentTarget(relation, source);
        EXPECT_EQ(relation->IsTrue(), expected);
    };

    std::array<checker::ETSArrayType *, 6> fixed {};
    std::array<checker::ETSArrayType *, 6> value {};
    for (std::size_t i = 0; i < fixed.size(); ++i) {
        fixed[i] = Allocator()->New<checker::ETSArrayType>(elements[i / 2U]);
        value[i] = Allocator()->New<checker::ETSArrayType>(elements[i / 2U], true);
        if (i % 2U != 0U) {
            fixed[i]->AddTypeFlag(checker::TypeFlag::READONLY);
            value[i]->AddTypeFlag(checker::TypeFlag::READONLY);
        }
    }
    for (std::size_t source = 0; source < fixed.size(); ++source) {
        for (std::size_t target = 0; target < fixed.size(); ++target) {
            bool const qualifierAllows = source % 2U == 0U || target % 2U != 0U;
            checkPair(fixed[source], fixed[target], source / 2U <= target / 2U && qualifierAllows);
            checkPair(value[source], value[target], source / 2U == target / 2U && qualifierAllows);
            checkPair(fixed[source], value[target], false);
            checkPair(value[source], fixed[target], false);
            EXPECT_EQ(relation->IsIdenticalTo(fixed[source], fixed[target]), source == target);
            EXPECT_EQ(relation->IsIdenticalTo(value[source], value[target]), source == target);
        }
    }
    // A mutable leaf array flows through readonly middle to readonly base without losing transitivity.
    EXPECT_TRUE(relation->IsSupertypeOf(fixed[3], fixed[0]));
    EXPECT_TRUE(relation->IsSupertypeOf(fixed[5], fixed[3]));
    EXPECT_TRUE(relation->IsSupertypeOf(fixed[5], fixed[0]));
    auto *sameLeaf = Allocator()->New<checker::ETSArrayType>(elements[0]);
    EXPECT_TRUE(relation->IsIdenticalTo(fixed[0], sameLeaf));
    checkPair(sameLeaf, fixed[0], true);
}

TEST_F(UnionNormalizationTest, ArrayCopiesDoNotQualifyInternedTypes)
{
    InitializeChecker("array_copy_qualifiers.ets", "function main() {}");
    auto *checker = Checker();
    auto *relation = checker->Relation();
    auto *parameter = checker->GlobalBuiltinETSResizableArrayType()->TypeArguments().front()->AsETSTypeParameter();
    auto *element = checker->GlobalIntBuiltinType();
    checker::Substitution substitution {{parameter->GetOriginal(), element}};
    for (bool value : {false, true}) {
        auto *canonical = checker->CreateETSArrayType(element, value);
        auto *generic = Allocator()->New<checker::ETSArrayType>(parameter, value);
        generic->AddTypeFlag(checker::TypeFlag::READONLY);
        auto *substituted = generic->Substitute(relation, &substitution)->AsETSArrayType();
        EXPECT_EQ(substituted->ElementType(), element);
        EXPECT_TRUE(substituted->HasTypeFlag(checker::TypeFlag::READONLY));
        EXPECT_FALSE(canonical->HasTypeFlag(checker::TypeFlag::READONLY));
        EXPECT_NE(substituted, canonical);

        auto *copy = substituted->Instantiate(Allocator(), relation, checker->GetGlobalTypesHolder())->AsETSArrayType();
        EXPECT_TRUE(copy->HasTypeFlag(checker::TypeFlag::READONLY));
        auto *canonicalCopy = checker->CreateETSArrayType(copy->ElementType(), value);
        EXPECT_FALSE(canonicalCopy->HasTypeFlag(checker::TypeFlag::READONLY));
        EXPECT_NE(copy, canonicalCopy);
    }
}

}  // namespace ark::es2panda