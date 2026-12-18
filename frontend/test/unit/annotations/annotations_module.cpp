/*
 * Copyright (c) 2025 Huawei Device Co., Ltd.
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

#include "assembly-program.h"
#include "libarkfile/modifiers.h"
#include "test/unit/annotations/annotations_emit_test.h"

#include <gtest/gtest.h>

namespace ark::es2panda::compiler::test {

TEST_F(AnnotationEmitTest, ModuleAndNamespaceRecords)
{
    auto program = GetCurrentProgram(R"(
        export class Item {}
        export namespace Outer {
            export class Item {}
            export namespace Inner { export class Item {} }
        }
    )");
    ASSERT_NE(program, nullptr);

    auto *module = GetRecord("dummy", program);
    ASSERT_NE(module, nullptr);
    EXPECT_NE(module->metadata->GetAccessFlags() & ACC_MODULE, 0U);
    EXPECT_TRUE(module->metadata->GetAnnotations().empty());

    for (auto name : {"dummy.Outer", "dummy.Outer.Inner"}) {
        auto *ns = GetRecord(name, program);
        ASSERT_NE(ns, nullptr);
        EXPECT_EQ(ns->metadata->GetAccessFlags() & ACC_MODULE, 0U);
        const auto &annotations = ns->metadata->GetAnnotations();
        ASSERT_EQ(annotations.size(), 1U);
        EXPECT_EQ(annotations.front().GetName(), "arkruntime.annotation.Module");
        EXPECT_TRUE(annotations.front().GetElements().empty());
    }

    for (auto name : {"dummy.Item", "dummy.Outer.Item", "dummy.Outer.Inner.Item"}) {
        auto *cls = GetRecord(name, program);
        ASSERT_NE(cls, nullptr);
        EXPECT_EQ(cls->metadata->GetAccessFlags() & ACC_MODULE, 0U);
        EXPECT_TRUE(cls->metadata->GetAnnotations().empty());
    }
}

}  // namespace ark::es2panda::compiler::test
