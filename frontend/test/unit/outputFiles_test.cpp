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

#include "util/diagnosticEngine.h"
#include "util/outputFiles.h"

#include <gtest/gtest.h>
#include <chrono>
#include <filesystem>
#include <fstream>

namespace ark::es2panda::util::test {
namespace fs = std::filesystem;

TEST(OutputFilesTest, LateRenameFailureRestoresEarlierOutputs)
{
    auto id = std::chrono::steady_clock::now().time_since_epoch().count();
    auto root = fs::temp_directory_path() / ("arkc-outputs-" + std::to_string(id));
    ASSERT_TRUE(fs::create_directory(root));
    auto previous = root / "b";
    std::ofstream(previous) << "previous";
    bool cached = false;
    DiagnosticEngine diagnostics;
    {
        OutputFiles outputs(diagnostics);
        ASSERT_TRUE(outputs.Write((root / "a").string(), "new"));
        ASSERT_TRUE(outputs.Write(previous.string(), "replacement"));
        outputs.OnPublish([&cached]() { cached = true; });
        // Reserve the last target, then simulate an emitter that left no file.
        ASSERT_FALSE(outputs.Stage((root / "c").string()).empty());
        EXPECT_FALSE(outputs.Publish());
        EXPECT_TRUE(diagnostics.CompilationFailed());
    }
    EXPECT_FALSE(cached);
    std::string contents;
    std::ifstream(previous) >> contents;
    EXPECT_EQ(contents, "previous");
    EXPECT_TRUE(fs::remove(previous));
    EXPECT_TRUE(fs::is_empty(root));
    EXPECT_TRUE(fs::remove(root));
}

}  // namespace ark::es2panda::util::test
