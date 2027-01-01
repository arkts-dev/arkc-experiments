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

#include "metadata_test.h"

#include "assembler/assembly-program.h"
#include "schemaMetadataGenerated.h"
#include "test/utils/panda_executable_path_getter.h"
#include "util/generateBin.h"
#include "util/options.h"
#include "util/plugin.h"

#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <iterator>
#include <vector>

namespace test::utils {

using namespace ark;
using namespace ark::es2panda;

void ReadSingleModule(const std::string &path, std::string *text)
{
    std::ifstream input(path, std::ios::binary);
    ASSERT_TRUE(input.good()) << path;
    std::string bytes(std::istreambuf_iterator<char> {input}, {});
    flatbuffers::Verifier verifier(reinterpret_cast<uint8_t const *>(bytes.data()), bytes.size());
    ASSERT_TRUE(Metadata::VerifyDeclarationIndexBuffer(verifier)) << path;
    const auto *index = Metadata::GetDeclarationIndex(bytes.data());
    ASSERT_EQ(index->version(), Metadata::InterfaceVersion_CURRENT);
    ASSERT_EQ(index->modules()->size(), 1U);
    *text = index->modules()->Get(0)->text()->str();
}

void MetadataTest::SetUp()
{
    auto pattern = (std::filesystem::path(testing::TempDir()) / "arkts-interface-XXXXXX").string();
    ASSERT_NE(::mkdtemp(pattern.data()), nullptr);
    workingDir = pattern + "/";
    SetWorkingDir(workingDir);
    ConfigureLibrary({});
}

void MetadataTest::TearDown()
{
    if (!workingDir.empty()) {
        std::filesystem::remove_all(workingDir);
    }
}

void MetadataTest::ConfigureLibrary(const std::string &path)
{
    auto executable = std::filesystem::path(PandaExecutablePathGetter::Get()[0]);
    std::ofstream config(workingDir + "arktsconfig.json");
    config << R"({"extends":)" << executable.parent_path() / "arktsconfig.json" << R"(,"compilerOptions":{)";
    if (!path.empty()) {
        config << R"("dependencies":{"lib":{"path":)" << std::filesystem::path(path) << "}}";
    }
    config << "}}";
    ASSERT_TRUE(config.good());
}

void MetadataTest::Compile(const std::string &source, const std::string &abc, const std::string &interfacePath)
{
    std::ifstream input(source);
    ASSERT_TRUE(input.good()) << source;
    std::string code(std::istreambuf_iterator<char> {input}, {});
    util::DiagnosticEngine diagnostics;
    util::Options options(workingDir, diagnostics);
    const auto output = "--output=" + abc;
    const auto config = "--arktsconfig=" + workingDir + "arktsconfig.json";
    const auto declaration = "--declaration-output=" + interfacePath;
    std::vector<const char *> args {PandaExecutablePathGetter::Get()[0], output.c_str(), config.c_str()};
    if (!interfacePath.empty()) {
        args.push_back(declaration.c_str());
    }
    args.push_back(source.c_str());
    ASSERT_TRUE(options.Parse({args.data(), args.size()}));

    Compiler compiler(options.GetThread(), {});
    auto programs = compiler.Compile(SourceFile(source, code), options, diagnostics);
    ASSERT_NE(programs.find(abc), programs.end());
    auto *program = programs.at(abc).get();
    ASSERT_NE(program, nullptr);
    EXPECT_TRUE(program->metadata.empty());
    auto report = [&diagnostics](const diagnostic::DiagnosticKind &kind, const util::DiagnosticMessageParams &params) {
        diagnostics.LogDiagnostic(kind, params);
    };
    ASSERT_EQ(util::GenerateBinaryFile(program, abc, options, report), 0) << abc;
}

void MetadataTest::CompileLibToImport(const std::string &source, const std::string &abc)
{
    const auto api = abc + ".etsd";
    ASSERT_NO_FATAL_FAILURE(Compile(source, abc, api));
    ASSERT_TRUE(std::filesystem::remove(abc));
    ConfigureLibrary(api);
}

}  // namespace test::utils
