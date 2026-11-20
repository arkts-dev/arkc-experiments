/**
 * Copyright (c) 2024-2026 Huawei Device Co., Ltd.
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

#ifndef ES2PANDA_TEST_UTILS_METADATA_TEST_H
#define ES2PANDA_TEST_UTILS_METADATA_TEST_H

#include "checker_test.h"

#include <memory>
#include <string>

namespace test::utils {

using namespace ark;
using namespace ark::es2panda;

class MetadataTest : public CheckerTest {
public:
    MetadataTest() = default;

    ~MetadataTest() override = default;

    static void SetUpTestCase();

    void SetUp() override;

protected:
    const static std::string execDir;
    const static std::string workingDir;
    const static std::string configName;

    template <bool METADATA_EMITTING_ENABLED = true, bool METADATA_READING_ENABLED = true>
    static void Compile(const std::string &sourceFilePath, const std::string &abcPath);

    static void CompileLibToImport(const std::string &sourceFilePath, const std::string &abcFilename);

    std::unique_ptr<pandasm::Program> RunCheckerWithMetadata(const std::string &sourceFilePath);

private:
    NO_COPY_SEMANTIC(MetadataTest);
    NO_MOVE_SEMANTIC(MetadataTest);
};

}  // namespace test::utils

#endif  // ES2PANDA_TEST_UTILS_METADATA_TEST_H