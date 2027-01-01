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

#include <string>

namespace test::utils {

void ReadSingleModule(const std::string &path, std::string *text);

class MetadataTest : public CheckerTest {
public:
    void SetUp() override;
    void TearDown() override;

protected:
    void ConfigureLibrary(const std::string &path);
    void Compile(const std::string &source, const std::string &abc, const std::string &interfacePath = {});
    void CompileLibToImport(const std::string &source, const std::string &abc);

    std::string workingDir;
};

}  // namespace test::utils

#endif  // ES2PANDA_TEST_UTILS_METADATA_TEST_H
