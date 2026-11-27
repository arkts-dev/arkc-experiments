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

#include "include/class_linker_extension.h"
#include "libarkbase/utils/utf.h"
#include "verification/jobs/service.h"
#include "verification/public_internal.h"
#include "verification/type/type_system.h"
#include "verification/type/type_type.h"
#include "verification/util/tests/verifier_test.h"

#include <gtest/gtest.h>
#include <memory>

namespace ark::verifier::test {

TEST(VerifierTypeTest, FromTypeIdReturnsBot)
{
    Type t = Type::FromTypeId(panda_file::Type::TypeId::NOVALUE);
    ASSERT_TRUE(t.IsBuiltin());
    ASSERT_EQ(t.GetBuiltin(), Type::Builtin::BOT);
    ASSERT_EQ(t, Type::Bot());
}

TEST(VerifierTypeTest, VoidIsTop)
{
    Type t = Type::FromTypeId(panda_file::Type::TypeId::VOID);
    ASSERT_TRUE(t.IsBuiltin());
    ASSERT_EQ(t.GetBuiltin(), Type::Builtin::TOP);
    ASSERT_EQ(t, Type::Top());
}

TEST(VerifierTypeTest, BotIsSubtypeOfTop)
{
    ASSERT_TRUE(IsSubtype(Type::Bot(), Type::Top(), nullptr));
}

TEST(VerifierTypeTest, BotIsSubtypeOfAllPrimitiveBuiltins)
{
    using B = Type::Builtin;
    for (auto builtin : {B::U1, B::I8, B::U8, B::I16, B::U16, B::I32, B::U32, B::F32, B::F64, B::I64, B::U64}) {
        ASSERT_TRUE(IsSubtype(Type::Bot(), Type(builtin), nullptr))
            << "BOT should be subtype of builtin " << static_cast<int>(builtin);
    }
}

TEST(VerifierTypeTest, BotIsSubtypeOfReference)
{
    ASSERT_TRUE(IsSubtype(Type::Bot(), Type::Reference(), nullptr));
}

TEST(VerifierTypeTest, TopIsNotSubtypeOfBot)
{
    ASSERT_FALSE(IsSubtype(Type::Top(), Type::Bot(), nullptr));
}

TEST(VerifierTypeTest, BotIsSubtypeOfItself)
{
    ASSERT_TRUE(IsSubtype(Type::Bot(), Type::Bot(), nullptr));
}

TEST(VerifierTypeTest, BotIsConsistent)
{
    ASSERT_TRUE(Type::Bot().IsConsistent());
}

TEST_F(VerifierTest, UnrelatedReferenceClassesRetainNullIntersection)
{
    auto config = std::unique_ptr<Config, decltype(&DestroyConfig)>(NewConfig(), DestroyConfig);
    auto destroyService = [](Service *service) { DestroyService(service, false); };
    auto service = std::unique_ptr<Service, decltype(destroyService)>(
        CreateService(config.get(), Runtime::GetCurrent()->GetInternalAllocator(),
                      Runtime::GetCurrent()->GetClassLinker(), ""),
        destroyService);
    TypeSystem types(service->verifierService);
    auto *extension = Runtime::GetCurrent()->GetClassLinker()->GetExtension(panda_file::SourceLang::PANDA_ASSEMBLY);
    auto size = Class::ComputeClassSize(0, 0, 0, 0, 0, 0, 0, 0);
    auto *first = extension->CreateClass(utf::CStringAsMutf8("LReferenceA;"), 0, 0, size);
    auto *second = extension->CreateClass(utf::CStringAsMutf8("LReferenceB;"), 0, 0, size);
    auto *interface = extension->CreateClass(utf::CStringAsMutf8("LReferenceI;"), 0, 0, size);
    interface->SetAccessFlags(ACC_PUBLIC | ACC_INTERFACE | ACC_ABSTRACT);
    Type a(first);
    Type b(second);
    Type i(interface);
    Type nullReference(Type::Builtin::NULL_REFERENCE);
    ASSERT_TRUE(IsSubtype(nullReference, a, &types));
    ASSERT_TRUE(IsSubtype(nullReference, b, &types));
    ASSERT_FALSE(IsSubtype(a, b, &types));
    ASSERT_FALSE(IsSubtype(b, a, &types));
    EXPECT_EQ(TpIntersection(a, b, &types), nullReference);
    EXPECT_EQ(TpIntersection(b, a, &types), nullReference);
    auto constrained = TpIntersection(a, i, &types);
    ASSERT_TRUE(constrained.IsIntersection());
    EXPECT_EQ(TpIntersection(constrained, b, &types), nullReference);
    EXPECT_EQ(TpIntersection(b, constrained, &types), nullReference);
    EXPECT_EQ(TpIntersection(Type(Type::Builtin::I32), Type::Reference(), &types), Type::Bot());
    EXPECT_EQ(TpIntersection(Type(Type::Builtin::I32), a, &types), Type::Bot());
    EXPECT_EQ(TpIntersection(a, Type(Type::Builtin::I32), &types), Type::Bot());
    EXPECT_EQ(TpIntersection(Type(Type::Builtin::I32), constrained, &types), Type::Bot());
    EXPECT_EQ(TpIntersection(constrained, Type(Type::Builtin::I32), &types), Type::Bot());

    auto left = TpUnion(a, b, &types);
    auto right = TpUnion(a, i, &types);
    auto intersection = TpIntersection(left, right, &types);
    auto expected = TpUnion(a, TpIntersection(b, i, &types), &types);
    EXPECT_TRUE(IsSubtype(intersection, expected, &types));
    EXPECT_TRUE(IsSubtype(expected, intersection, &types));
    ASSERT_TRUE(intersection.IsUnion());
    for (auto member : intersection.GetUnionMembers(&types)) {
        EXPECT_NE(member, nullReference);
        EXPECT_NE(member, constrained);
    }
}

}  // namespace ark::verifier::test
