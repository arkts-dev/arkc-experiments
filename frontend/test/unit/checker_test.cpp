/**
 * Copyright (c) 2021-2025 Huawei Device Co., Ltd.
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

#include <gtest/gtest.h>
#include <string>
#include "ir/base/scriptFunction.h"
#include "ir/expressions/arrowFunctionExpression.h"
#include "libarkbase/macros.h"
#include "test/utils/ast_verifier_test.h"

using CheckerTest = test::utils::AstVerifierTest;

TEST_F(CheckerTest, LambdaReturnCollectionDoesNotGrowWithRejectedOverloads)
{
    for (size_t rejected : {0U, 1U, 8U, 32U}) {
        std::string source;
        for (size_t i = 0; i < rejected; ++i) {
            auto tag = "Tag" + std::to_string(i);
            source += "class " + tag + " {}\n";
            source += "function choose(cb: (x: int) => int, tag: " + tag +
                      "): int { return cb(1); }\n";
        }
        source += R"(
function choose(cb: (x: int) => int, tag: string): int { return cb(2); }
function main(): void { choose((x: int) => { return x + 1; }, "ok"); }
)";
        CONTEXT(ES2PANDA_STATE_CHECKED, source.c_str())
        {
            size_t lambdas = 0;
            GetAst()->IterateRecursively([&lambdas](ir_alias::AstNode *node) {
                if (node->IsArrowFunctionExpression()) {
                    ++lambdas;
                    EXPECT_EQ(node->AsArrowFunctionExpression()->Function()->ReturnStatements().size(), 1U);
                }
            });
            EXPECT_EQ(lambdas, 1U) << "rejected candidates: " << rejected;
        }
    }
}
