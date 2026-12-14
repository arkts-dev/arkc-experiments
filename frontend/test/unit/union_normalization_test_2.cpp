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
#include "checker/types/ets/arrayType.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/ets/resizableArrayType.h"
#include "checker/types/ets/stringType.h"
#include "checker/types/ets/typeParameter.h"
#include "checker/types/ets/unionType.h"
#include "checker/types/globalTypesHolder.h"
#include "checker/types/typeRelation.h"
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
#include <array>
#include <gtest/gtest.h>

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

    // Construct the immutable disjunction, then request its source normal form.
    auto *const un1 = checker::CreateUnionType(checker, std::move(unionConstituents1));
    ASSERT_TRUE(un1->IsUnionType());
    auto *const normalizedType1 = checker->GetNormalizedType(un1);
    ASSERT_NE(normalizedType1, nullptr);
    ASSERT_TRUE(normalizedType1->IsObjectType());
    ASSERT_EQ(normalizedType1, baseType);

    // Test normalization: Base | Derived2 ==> Base
    std::vector<checker::Type *> unionConstituents2;
    unionConstituents2.emplace_back(baseType);
    unionConstituents2.emplace_back(derived2Type);

    // Construct the immutable disjunction, then request its source normal form.
    auto *const un2 = checker::CreateUnionType(checker, std::move(unionConstituents2));
    ASSERT_TRUE(un2->IsUnionType());
    auto *const normalizedType2 = checker->GetNormalizedType(un2);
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
    // Construct the immutable disjunction, then request its source normal form.
    auto *const normalizedType3 = checker->GetNormalizedType(checker::CreateUnionType(checker, std::move(unionConstituents3)));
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

    // Construct the immutable disjunction, then request its source normal form.
    auto *const un4 = checker::CreateUnionType(checker, std::move(unionConstituents4));
    ASSERT_TRUE(un4->IsUnionType());
    auto *const normalizedType4 = checker->GetNormalizedType(un4);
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

    // Construct the immutable disjunction, then request its source normal form.
    auto *const normalizedType1 = checker->GetNormalizedType(checker::CreateUnionType(checker, std::move(unionConstituents1)));
    ASSERT_NE(normalizedType1, nullptr);
    ASSERT_TRUE(normalizedType1->IsObjectType());
    ASSERT_EQ(normalizedType1, checker->GlobalBuiltinStringType());

    // Test normalization: "abc" | string | string ==> string
    std::vector<checker::Type *> unionConstituents2;
    unionConstituents2.emplace_back(checker->CreateStringLiteralType("abc"));
    unionConstituents2.emplace_back(checker->GlobalBuiltinStringType());
    unionConstituents2.emplace_back(checker->GlobalBuiltinStringType());

    // Construct the immutable disjunction, then request its source normal form.
    auto *const normalizedType2 = checker->GetNormalizedType(checker::CreateUnionType(checker, std::move(unionConstituents2)));
    ASSERT_NE(normalizedType2, nullptr);
    ASSERT_TRUE(normalizedType2->IsObjectType());
    ASSERT_EQ(normalizedType2, checker->GlobalBuiltinStringType());

    // Test normalization: number | "abc" | string | "xy" ==> number | string
    std::vector<checker::Type *> unionConstituents3;
    unionConstituents3.emplace_back(checker->GlobalDoubleBuiltinType());
    unionConstituents3.emplace_back(checker->CreateStringLiteralType("abc"));
    unionConstituents3.emplace_back(checker->GlobalBuiltinStringType());
    unionConstituents3.emplace_back(checker->CreateStringLiteralType("xy"));

    // Construct the immutable disjunction, then request its source normal form.
    auto *const normalizedType3 = checker->GetNormalizedType(checker::CreateUnionType(checker, std::move(unionConstituents3)));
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

    // Construct the immutable disjunction, then request its source normal form.
    auto *const normalizedType4 = checker::CreateUnionType(checker, std::move(unionConstituents4));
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

    // Construct the immutable disjunction, then request its source normal form.
    auto *const normalizedType1 = checker->GetNormalizedType(checker::CreateUnionType(checker, std::move(unionConstituents1)));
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

    // Construct the immutable disjunction, then request its source normal form.
    auto *const normalizedType2 = checker->GetNormalizedType(checker::CreateUnionType(checker, std::move(unionConstituents2)));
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

    // Construct the immutable disjunction, then request its source normal form.
    auto *const normalizedType3 = checker->GetNormalizedType(checker::CreateUnionType(checker, std::move(unionConstituents3)));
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

    // Construct the immutable disjunction, then request its source normal form.
    auto *const normalizedType = checker::CreateUnionType(checker, std::move(unionConstituents));
    ASSERT_NE(normalizedType, nullptr);
    ASSERT_TRUE(normalizedType->IsObjectType());
    ASSERT_EQ(normalizedType, checker->GetGlobalTypesHolder()->GlobalDoubleBuiltinType());
}

TEST_F(UnionNormalizationTest, ResizableArrayElementHasOneSourceOfTruth)
{
    InitializeChecker("array_element_truth.ets", "function main() {}");
    auto *checker = Checker();
    auto *generic = checker->GlobalBuiltinResizableArrayType()->AsResizableArrayType();
    auto *decl = generic->GetDeclNode();
    ASSERT_NE(decl, nullptr);
    auto *array = Allocator()->New<checker::ResizableArrayType>(checker->Types(), Allocator(), generic->Name(), decl,
                                                                checker::ObjectFlags::CLASS |
                                                                    checker::ObjectFlags::BUILTIN_ARRAY);
    auto *firstElement = checker->GlobalIntBuiltinType();
    auto *secondElement = checker->GlobalDoubleBuiltinType();
    array->SetTypeArguments(ArenaVector<checker::Type *>({firstElement}, Allocator()->Adapter()));
    auto const *constArray = array;
    EXPECT_EQ(array->ElementType(), firstElement);
    EXPECT_EQ(constArray->ElementType(), firstElement);

    auto *other = Allocator()->New<checker::ResizableArrayType>(checker->Types(), Allocator(), generic->Name(), decl,
                                                                checker::ObjectFlags::CLASS |
                                                                    checker::ObjectFlags::BUILTIN_ARRAY);
    other->SetTypeArguments(ArenaVector<checker::Type *>({secondElement}, Allocator()->Adapter()));
    EXPECT_EQ(array->ElementType(), firstElement);
    EXPECT_EQ(constArray->ElementType(), firstElement);
    EXPECT_EQ(other->ElementType(), secondElement);
    checker::Type const *visited = nullptr;
    other->Iterate([&visited](checker::Type const *type) { visited = type; });
    EXPECT_EQ(visited, secondElement);

    auto *parameter = generic->ElementType();
    auto *ints = checker->CreateResizableArrayType(firstElement);
    auto *doubles = checker->CreateResizableArrayType(secondElement);
    EXPECT_EQ(generic->ElementType(), parameter);
    EXPECT_EQ(ints->ElementType(), firstElement);
    EXPECT_EQ(doubles->ElementType(), secondElement);
    EXPECT_EQ(static_cast<checker::ResizableArrayType const *>(ints)->ElementType(), firstElement);
}

TEST_F(UnionNormalizationTest, FixedAndValueArrayQualifierLaws)
{
    InitializeChecker("array_qualifier_laws.ets", "class Base {} class Middle extends Base {} class Leaf extends Middle {}");
    auto *relation = Checker()->Relation();
    auto *binder = Program()->Binder();
    std::array<checker::Type *, 3> elements {FindClassType(binder, "Leaf"), FindClassType(binder, "Middle"),
                                           FindClassType(binder, "Base")};
    for (auto *element : elements) {
        ASSERT_NE(element, nullptr);
    }

    auto checkPair = [relation](checker::ArrayType *source, checker::ArrayType *target, bool expected) {
        EXPECT_EQ(relation->IsSubtypeOf(source, target), expected);
        EXPECT_EQ(relation->IsAssignableTo(source, target), expected);
    };

    std::array<checker::ArrayType *, 6> fixed {};
    std::array<checker::ArrayType *, 6> value {};
    for (std::size_t i = 0; i < fixed.size(); ++i) {
        fixed[i] = Allocator()->New<checker::ArrayType>(Checker()->Types(), elements[i / 2U], false, i % 2U != 0U);
        value[i] = Allocator()->New<checker::ArrayType>(Checker()->Types(), elements[i / 2U], true, i % 2U != 0U);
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
    EXPECT_TRUE(relation->IsSubtypeOf(fixed[0], fixed[3]));
    EXPECT_TRUE(relation->IsSubtypeOf(fixed[3], fixed[5]));
    EXPECT_TRUE(relation->IsSubtypeOf(fixed[0], fixed[5]));
    auto *sameLeaf = Allocator()->New<checker::ArrayType>(Checker()->Types(), elements[0], false);
    EXPECT_TRUE(relation->IsIdenticalTo(fixed[0], sameLeaf));
    checkPair(sameLeaf, fixed[0], true);
}

TEST_F(UnionNormalizationTest, ArrayConstructionDoesNotQualifyInternedTypes)
{
    InitializeChecker("array_copy_qualifiers.ets", "function main() {}");
    auto *checker = Checker();
    auto *relation = checker->Relation();
    auto *parameter = checker->GlobalBuiltinResizableArrayType()->TypeArguments().front()->AsTypeParameter();
    auto *element = checker->GlobalIntBuiltinType();
    checker::Substitution substitution {{parameter->GetOriginal(), element}};
    for (bool value : {false, true}) {
        auto *canonical = checker->CreateArrayType(element, value);
        auto *generic = Allocator()->New<checker::ArrayType>(Checker()->Types(), parameter, value, true);
        auto *substituted = generic->Substitute(relation, &substitution)->AsArrayType();
        EXPECT_EQ(substituted->ElementType(), element);
        EXPECT_TRUE(substituted->HasTypeFlag(checker::TypeFlag::READONLY));
        EXPECT_FALSE(canonical->HasTypeFlag(checker::TypeFlag::READONLY));
        EXPECT_NE(substituted, canonical);

        auto *copy = checker->GetReadonlyCollectionType(canonical)->AsArrayType();
        EXPECT_TRUE(copy->HasTypeFlag(checker::TypeFlag::READONLY));
        auto *canonicalCopy = checker->CreateArrayType(copy->ElementType(), value);
        EXPECT_FALSE(canonicalCopy->HasTypeFlag(checker::TypeFlag::READONLY));
        EXPECT_NE(copy, canonicalCopy);
    }
}

}  // namespace ark::es2panda