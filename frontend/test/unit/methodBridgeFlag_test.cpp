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

#include "assembler/assembly-emitter.h"
#include "assembler/assembly-program.h"
#include "compiler/lowering/ets/methodBridgesLowering.h"
#include "libarkfile/method_data_accessor.h"
#include "libarkfile/modifiers.h"
#include "test/utils/asm_test.h"

#include <array>
#include <cstddef>
#include <cstdint>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <gtest/gtest.h>
#include <map>
#include <regex>
#include <sstream>
#include <string>
#include <string_view>

using MethodBridgeFlagTest = test::utils::AsmTest;

namespace ark::es2panda::compiler::test {

TEST_F(MethodBridgeFlagTest, SerializedBridgesRetainTheirIdentity)
{
    SetCurrentProgram(R"(
        class A {}
        class B extends A {}
        interface Input<T extends A> { read(value: T): int; }
        class Reader implements Input<B> {
            read(value: B): int { return 1; }
        }
        abstract class Pending implements Input<B> {
            abstract read(value: B): int;
        }
    )");
    ASSERT_NE(program_, nullptr);
    std::map<std::string, uint32_t> const expected {
        {"dummy.Input.read:dummy.A;i32;", ACC_ABSTRACT},
        {"dummy.Reader.read:dummy.A;i32;", ACC_BRIDGE},
        {"dummy.Reader.read:dummy.B;i32;", 0},
        {"dummy.Pending.read:dummy.A;i32;", ACC_BRIDGE | ACC_ABSTRACT},
        {"dummy.Pending.read:dummy.B;i32;", ACC_ABSTRACT},
    };
    // Read the serialized method flags, not just the emitter's in-memory table.
    pandasm::AsmEmitter::PandaFileToPandaAsmMaps names;
    auto file = pandasm::AsmEmitter::Emit(*program_, &names);
    ASSERT_NE(file, nullptr) << pandasm::AsmEmitter::GetLastError();
    std::size_t checked = 0;
    for (auto const &[offset, name] : names.methods) {
        auto entry = expected.find(name);
        if (entry == expected.end()) {
            continue;
        }
        panda_file::MethodDataAccessor method(*file, panda_file::File::EntityId(offset));
        EXPECT_EQ(method.GetAccessFlags() & (ACC_BRIDGE | ACC_ABSTRACT), entry->second) << name;
        ++checked;
    }
    EXPECT_EQ(checked, expected.size());
}

TEST_F(MethodBridgeFlagTest, InterfaceGetterEntriesRetainBothReturnConventions)
{
    SetCurrentProgram(R"(
        interface Property<T> { get item(): T; }
        interface IntProperty extends Property<int> { get item(): int; }
        class Reader implements IntProperty { get item(): int { return 1; } }
    )");
    ASSERT_NE(program_, nullptr);
    std::map<std::string, uint32_t> const expected {
        {"dummy.Property.%%get-item:Y;", ACC_ABSTRACT},
        {"dummy.IntProperty.%%get-item:i32;", ACC_ABSTRACT},
        {"dummy.IntProperty.%%get-item:Y;", ACC_BRIDGE},
        {"dummy.Reader.%%get-item:i32;", 0},
    };
    // Return-only overloads are distinct bytecode entries. Inspect the complete
    // serialized method inventory; the text disassembler can omit one of them.
    pandasm::AsmEmitter::PandaFileToPandaAsmMaps names;
    auto file = pandasm::AsmEmitter::Emit(*program_, &names);
    ASSERT_NE(file, nullptr) << pandasm::AsmEmitter::GetLastError();
    std::size_t checked = 0;
    for (auto const &[offset, name] : names.methods) {
        auto entry = expected.find(name);
        if (entry == expected.end()) {
            continue;
        }
        panda_file::MethodDataAccessor method(*file, panda_file::File::EntityId(offset));
        EXPECT_EQ(method.GetAccessFlags() & (ACC_BRIDGE | ACC_ABSTRACT), entry->second) << name;
        ++checked;
    }
    EXPECT_EQ(checked, expected.size());
    EXPECT_EQ(program_->functionInstanceTable.count("dummy.Reader.%%get-item:Y;"), 0U);
}

class MethodBridgeImportTest : public ::test::utils::AsmTest {
protected:
    void SetUp() override
    {
        auto pattern = (std::filesystem::path(testing::TempDir()) / "method-bridge-import-XXXXXX").string();
        auto *directory = ::mkdtemp(pattern.data());
        ASSERT_NE(directory, nullptr);
        directory_ = directory;
    }

    void TearDown() override
    {
        std::filesystem::remove_all(directory_);
    }

    std::filesystem::path directory_;
};

TEST_F(MethodBridgeImportTest, EmbeddedDeclarationsPublishTheForwardingConvention)
{
    const auto sourcePath = (directory_ / "dummy.ets").string();
    std::array args {ES2PANDA_BIN_PATH, "--emit-declaration=true", "--gen-stdlib=false"};
    std::ofstream(directory_ / "api.d.ets") << R"(
        export interface External<T> { read(value: T): int; }
        export class ExternalReader implements External<int> { read(value: int): int; }
    )";
    constexpr std::string_view source = R"(
        import { External, ExternalReader } from "./api";
        export function external(reader: ExternalReader): External<int> { return reader; }
        export interface Input<T> { read(value: T): int; }
        export interface Specialized extends Input<int> { read(value: int): int { return 1; } }
        export class Reader implements Specialized { read(value: int): int { return 2; } }
    )";
    std::ofstream(sourcePath) << source;
    auto program = GetProgram({args.data(), args.size()}, sourcePath, source);
    ASSERT_NE(program, nullptr);
    auto record = program->recordTable.find("dummy.ETSGLOBAL");
    ASSERT_NE(record, program->recordTable.end());
    bool found = false;
    for (auto const &annotation : record->second.metadata->GetAnnotations()) {
        if (annotation.GetName() != "arkruntime.annotation.ModuleDeclaration") {
            continue;
        }
        ASSERT_EQ(annotation.GetElements().size(), 1U);
        auto text = annotation.GetElements().front().GetValue()->GetAsScalar()->GetValue<std::string>();
        EXPECT_EQ(text.find(METHOD_BRIDGE_LAYOUT), 0U);
        EXPECT_NE(text.find("// arkts method bridge owner: 64756d6d792e5370656369616c697a6564\n"), std::string::npos);
        EXPECT_EQ(text.find("declare "), std::string::npos);
        EXPECT_NE(text.find("// arkts method bridge owner: 64756d6d792e526561646572\n"), std::string::npos);
        EXPECT_EQ(text.find("// arkts method bridge owner: 6170692e45787465726e616c\n"), std::string::npos);
        EXPECT_EQ(text.find("// arkts method bridge owner: 6170692e45787465726e616c526561646572\n"),
                  std::string::npos);
        EXPECT_EQ(text.find("bridge%%"), std::string::npos);
        found = true;
    }
    EXPECT_TRUE(found);
}

TEST_F(MethodBridgeImportTest, OnlyTheOwningModuleEmitsClassesAndBridges)
{
    auto baseConfig = (std::filesystem::path(ES2PANDA_BIN_PATH).parent_path() / "arktsconfig.json").string();
    auto producerConfig = directory_ / "producer.json";
    auto consumerDirectory = directory_ / "consumer";
    ASSERT_TRUE(std::filesystem::create_directory(consumerDirectory));
    auto consumerConfig = consumerDirectory / "arktsconfig.json";
    auto binary = directory_ / "producer.abc";
    std::ifstream baseFile(baseConfig);
    ASSERT_TRUE(baseFile.good());
    std::ostringstream baseText;
    baseText << baseFile.rdbuf();
    // Config inheritance does not carry dependency mappings. Copy the generated
    // mappings and resolve their relative library paths before moving the config.
    auto build = std::filesystem::path(ES2PANDA_BIN_PATH).parent_path().parent_path().string();
    auto config = std::regex_replace(baseText.str(), std::regex(R"("baseUrl":\s*"[^"]*")"),
                                     "\"baseUrl\": \"" + directory_.string() + "\"");
    config = std::regex_replace(config, std::regex(R"(\./plugins/ets/etsstdlib\.abc)"),
                                build + "/plugins/ets/etsstdlib.abc");
    config.insert(config.find('{') + 1U, R"("include": ["./*.ets"],)");
    config = std::regex_replace(config, std::regex(R"("cacheDir":\s*"[^"]*")"),
                                "\"cacheDir\": \"" + (directory_ / "cache").string() + "\"");
    config = std::regex_replace(config, std::regex(R"("compilerOptions":\s*\{)"),
                                R"("compilerOptions": {"package": "@bridge",)");
    {
        std::ofstream file(producerConfig);
        ASSERT_TRUE(file.good());
        file << config;
    }
    auto configOption = "--arktsconfig=" + producerConfig.string();
    std::array producerArgs {ES2PANDA_BIN_PATH, "--thread=0", "--gen-stdlib=false", "--emit-declaration=true",
                             configOption.c_str()};
    constexpr std::string_view producerSource = R"(
        export class A {}
        export class B extends A {}
        export class Unused {}
        export interface Input<T extends A> { read(value: T): int; }
        export interface Specialized extends Input<B> { read(value: B): int { return 11; } }
        export class Plain implements Specialized {}
    )";
    auto sourcePath = directory_ / "producer.ets";
    {
        std::ofstream file(sourcePath);
        ASSERT_TRUE(file.good());
        file << producerSource;
    }
    auto producer = GetProgram({producerArgs.data(), producerArgs.size()}, sourcePath.string(), producerSource);
    ASSERT_NE(producer, nullptr);
    ASSERT_TRUE(pandasm::AsmEmitter::Emit(binary.string(), *producer)) << pandasm::AsmEmitter::GetLastError();
    {
        std::ofstream file(consumerConfig);
        ASSERT_TRUE(file.good());
        config = std::regex_replace(config, std::regex(R"("package": "@bridge")"), R"("package": "@consumer")");
        config = std::regex_replace(config, std::regex(R"("baseUrl":\s*"[^"]*")"),
                                    "\"baseUrl\": \"" + consumerDirectory.string() + "\"");
        auto dependency =
            R"("dependencies": {"@bridge": {"path": ")" + binary.string() + R"(", "mainFile": "producer"},)";
        file << std::regex_replace(config, std::regex(R"("dependencies":\s*\{)"), dependency);
    }
    configOption = "--arktsconfig=" + consumerConfig.string();
    std::array consumerArgs {ES2PANDA_BIN_PATH, "--thread=0", "--gen-stdlib=false", "--emit-declaration=true",
                             configOption.c_str()};
    constexpr std::string_view consumerSource = R"(
        import { B, Input, Plain } from "@bridge";
        class Reader extends Plain { read(value: B): int { return 33; } }
        function call(value: Input<B>): int { return value.read(new B()); }
        function main(): int { return call(new Reader()); }
    )";
    auto consumer = GetProgram({consumerArgs.data(), consumerArgs.size()},
                               (consumerDirectory / "consumer.ets").string(), consumerSource);
    ASSERT_NE(consumer, nullptr);
    size_t importedRecords = 0;
    for (auto const &[name, record] : consumer->recordTable) {
        if (name.find("@bridge.") == 0) {
            EXPECT_FALSE(record.HasImplementation()) << name;
            ++importedRecords;
        }
    }
    EXPECT_GT(importedRecords, 0U);
    size_t importedMethods = 0;
    size_t localForwarders = 0;
    for (auto const &[name, method] : consumer->functionInstanceTable) {
        if (name.find("@bridge.") == 0) {
            EXPECT_FALSE(method.HasImplementation()) << name;
            EXPECT_TRUE(method.ins.empty()) << name;
            ++importedMethods;
        }
        if (name.find("@consumer.consumer.Reader.bridge%%") == 0) {
            EXPECT_TRUE(method.HasImplementation()) << name;
            ++localForwarders;
        }
    }
    EXPECT_GT(importedMethods, 0U);
    EXPECT_EQ(localForwarders, 1U);

    // Import the same declarations from source, including an unused class.
    // Only the producer checks and publishes every declaration in that module.
    {
        std::ofstream file(consumerConfig);
        ASSERT_TRUE(file.good());
        auto path = R"("paths": {"@bridge/producer": [")" + (directory_ / "producer").string() + R"("],)";
        file << std::regex_replace(config, std::regex(R"("paths":\s*\{)"), path);
    }
    auto sourceText = std::string(consumerSource);
    sourceText.replace(sourceText.find("@bridge"), std::string_view("@bridge").size(), "@bridge/producer");
    auto sourceConsumer = GetProgram({consumerArgs.data(), consumerArgs.size()},
                                     (consumerDirectory / "source_consumer.ets").string(), sourceText);
    ASSERT_NE(sourceConsumer, nullptr);
    importedRecords = 0;
    for (auto const &[name, record] : sourceConsumer->recordTable) {
        if (name.find("@bridge") == 0) {
            EXPECT_FALSE(record.HasImplementation()) << name;
            ++importedRecords;
        }
    }
    EXPECT_GT(importedRecords, 0U);
    importedMethods = 0;
    localForwarders = 0;
    for (auto const &[name, method] : sourceConsumer->functionInstanceTable) {
        if (name.find("@bridge") == 0) {
            EXPECT_FALSE(method.HasImplementation()) << name;
            EXPECT_TRUE(method.ins.empty()) << name;
            ++importedMethods;
        }
        if (name.find("@consumer.source_consumer.Reader.bridge%%") == 0) {
            EXPECT_TRUE(method.HasImplementation()) << name;
            ++localForwarders;
        }
    }
    EXPECT_GT(importedMethods, 0U);
    EXPECT_EQ(localForwarders, 1U);
}

}  // namespace ark::es2panda::compiler::test
