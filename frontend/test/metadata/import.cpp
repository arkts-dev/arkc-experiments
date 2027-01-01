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

#include "schemaMetadataGenerated.h"
#include "test/utils/metadata_test.h"
#include "varbinder/variableFlags.h"

#include <fstream>
#include <string>
#include <vector>

namespace ark::es2panda::compiler::test {

using MetadataTestImport = ::test::utils::MetadataTest;

TEST_F(MetadataTestImport, RejectBytecodeAsACompileTimeDependency)
{
    const auto abc = workingDir + "lib.abc";
    ASSERT_NO_FATAL_FAILURE(Compile(std::string(TEST_DATA_PATH) + "import/metadata_not_supported/lib.ets", abc));
    ASSERT_NO_FATAL_FAILURE(ConfigureLibrary(abc));
    EXPECT_FALSE(CheckSource("main.ets", R"(import { MyClass } from "lib")"));
    EXPECT_EQ(GetAnyError().GetId(), diagnostic::COMPILED_DEPENDENCY_REQUIRED.Id());
}

TEST_F(MetadataTestImport, FunctionReExportRequiresItsOriginalOverloads)
{
    flatbuffers::FlatBufferBuilder builder;
    auto name = builder.CreateString("read");
    auto provider = builder.CreateString("source");
    auto kind = static_cast<uint8_t>(varbinder::DeclType::FUNC);
    auto binding = Metadata::CreateReExport(builder, name, provider, name, kind, 0, 1);
    auto exports = builder.CreateVector(&binding, 1);
    auto members = builder.CreateVector(std::vector<flatbuffers::Offset<Metadata::Member>> {});
    const std::string text = "'use static'\n\nmodule lib\nexport { read } from source;\n";
    Metadata::BindingClause clause(text.find("export"), text.find("source"));
    auto clauses = builder.CreateVectorOfStructs(&clause, 1);
    auto module = Metadata::CreateModule(builder, builder.CreateString("lib"), builder.CreateString(text), exports,
                                         members, clauses);
    auto modules = builder.CreateVector(&module, 1);
    auto index = Metadata::CreateDeclarationIndex(builder, modules, Metadata::InterfaceVersion_CURRENT);
    Metadata::FinishDeclarationIndexBuffer(builder, index);
    const auto api = workingDir + "lib.etsd";
    std::ofstream(api, std::ios::binary).write(reinterpret_cast<const char *>(builder.GetBufferPointer()),
                                              builder.GetSize());
    ASSERT_NO_FATAL_FAILURE(ConfigureLibrary(api));
    EXPECT_FALSE(CheckSource("main.ets", R"(import { read } from "lib")"));
    EXPECT_EQ(GetAnyError().GetId(), diagnostic::INVALID_COMPILED_INTERFACE.Id());
}

TEST_F(MetadataTestImport, basic_calls)
{
    const auto dir = std::string(TEST_DATA_PATH) + "import/basic_calls/";
    ASSERT_NO_FATAL_FAILURE(CompileLibToImport(dir + "lib.ets", workingDir + "lib.abc"));
    Compile(dir + "main.ets", workingDir + "main.abc");
}

TEST_F(MetadataTestImport, complex_calls)
{
    const auto dir = std::string(TEST_DATA_PATH) + "import/complex_calls/";
    ASSERT_NO_FATAL_FAILURE(CompileLibToImport(dir + "lib.ets", workingDir + "lib.abc"));
    Compile(dir + "main.ets", workingDir + "main.abc");
}

}  // namespace ark::es2panda::compiler::test
