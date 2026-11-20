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

#include "assembler/assembly-program.h"
#include "libarkbase/os/thread.h"
#include "libarkbase/utils/span.h"
#include "metadata_test.h"
#include "test/utils/panda_executable_path_getter.h"
#include "util/generateBin.h"
#include "util/options.h"
#include "util/plugin.h"

#include <filesystem>
#include <fstream>
#include <iterator>
#include <regex>
#include <sstream>
#include <vector>

namespace test::utils {

using namespace ark::es2panda;

static std::string GetExecDir()
{
    const auto es2pandaPath = std::string(PandaExecutablePathGetter::Get()[0]);
    const size_t lastSlashIdx = es2pandaPath.rfind('/');
    ASSERT(lastSlashIdx != std::string::npos);
    return es2pandaPath.substr(0, lastSlashIdx + 1);
}

static void AddDependencyToConfig(const std::string &configPath, const std::string &name, const std::string &path)
{
    std::fstream configFile(configPath, std::ios::in | std::ios::out);
    std::ostringstream rawConfig;
    rawConfig << configFile.rdbuf();

    auto regex = std::regex(R"("dependencies": \{)");
    auto replacement = R"("dependencies": {")" + name + R"(": { "path": ")" + path + "\" },";
    auto config = std::regex_replace(rawConfig.str(), regex, replacement);
    configFile.seekp(0, std::ios::beg);
    configFile << config << std::endl;
    configFile.close();
}

const std::string MetadataTest::execDir = GetExecDir();
// Independent native executables run these fixtures concurrently. Their imports
// and rewritten configs must never share a filesystem workspace. Keep the same
// directory depth so the copied arktsconfig baseUrl retains its meaning.
const std::string MetadataTest::workingDir = execDir + "metadata_test-" + std::to_string(os::thread::GetPid()) + "/";
const std::string MetadataTest::configName = "arktsconfig.json";

void MetadataTest::SetUp()
{
    EnableMetadataEmitting();
    fs::create_directory(workingDir);
    SetWorkingDir(workingDir);

    auto newConfigPath = workingDir + configName;
    fs::copy_file(execDir + configName, newConfigPath, fs::copy_options::overwrite_existing);
    std::fstream configFile(newConfigPath, std::ios::in | std::ios::out);
    std::ostringstream rawConfig;
    rawConfig << configFile.rdbuf();

    auto config = std::regex_replace(rawConfig.str(), std::regex(R"("baseUrl":\s*"\.\.")"), R"("baseUrl": "../..")");
    configFile.seekp(0, std::ios::beg);
    configFile << config << std::endl;
    configFile.close();
}

template <bool METADATA_EMITTING_ENABLED, bool METADATA_READING_ENABLED>
void MetadataTest::Compile(const std::string &sourceFilePath, const std::string &abcPath)
{
    std::ifstream file(sourceFilePath);
    std::string sourceCode((std::istreambuf_iterator(file)), std::istreambuf_iterator<char>());

    auto diagnosticEngine = util::DiagnosticEngine();
    auto options = std::make_unique<util::Options>(workingDir, diagnosticEngine);
    const auto outputParam = "--output=" + abcPath;
    const auto configParam = "--arktsconfig=" + workingDir + configName;
    std::vector<char const *> args {"--extension=ets", outputParam.c_str(), configParam.c_str(),
                                    sourceFilePath.c_str()};
    if constexpr (METADATA_EMITTING_ENABLED) {
        args.emplace_back("--emit-metadata");
    }
    if constexpr (METADATA_READING_ENABLED) {
        args.emplace_back("--read-metadata");
    }
    ASSERT_EQ(options->Parse(Span(&(*args.cbegin()), args.size())), true) << "Compilation options are failed to parse";

    Compiler compiler(options->GetThread(), {});
    auto programs = compiler.Compile(SourceFile(sourceFilePath, sourceCode), *options.get(), diagnosticEngine);
    ASSERT_NE(programs.find(abcPath), programs.end());
    ASSERT_NE(programs.at(abcPath), nullptr);
    auto report = [&diagnosticEngine](const diagnostic::DiagnosticKind &kind,
                                      const util::DiagnosticMessageParams &params) {
        diagnosticEngine.LogDiagnostic(kind, params);
    };

    EXPECT_EQ(util::GenerateBinaryFile(programs[abcPath].get(), abcPath, *options, report), 0)
        << "Generating program " << abcPath << " failed";
}

void MetadataTest::CompileLibToImport(const std::string &sourceFilePath, const std::string &abcFilename)
{
    Compile(sourceFilePath, abcFilename);
    AddDependencyToConfig(workingDir + configName, "lib", abcFilename);
}

std::unique_ptr<pandasm::Program> MetadataTest::RunCheckerWithMetadata(const std::string &sourceFilePath)
{
    const auto fileIfStream = std::ifstream(sourceFilePath);
    EXPECT_EQ(fileIfStream.good(), true) << "Source file " << sourceFilePath << " not found.";
    std::ostringstream sourceFileStream;
    sourceFileStream << fileIfStream.rdbuf();
    auto program = RunCheckerWithCustomFunc(fs::path(sourceFilePath).filename().string(), sourceFileStream.str(),
                                            []([[maybe_unused]] ir::AstNode *ast) {});
    // Callers assert success or expected rejection before inspecting the program.
    return program;
}

template void MetadataTest::Compile<false, false>(const std::string &, const std::string &);
template void MetadataTest::Compile<false, true>(const std::string &, const std::string &);
template void MetadataTest::Compile<true, false>(const std::string &, const std::string &);
template void MetadataTest::Compile<true, true>(const std::string &, const std::string &);

}  // namespace test::utils
