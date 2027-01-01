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
#include "checker/types/ets/objectType.h"
#include "checker/types/signature.h"
#include "ir/base/scriptFunction.h"
#include "ir/ets/module.h"
#include "ir/expressions/identifier.h"
#include "libarkfile/method_data_accessor.h"
#include "libarkfile/modifiers.h"
#include "parser/program/program.h"
#include "public/public.h"
#include "test/utils/asm_test.h"
#include "test/utils/metadata_test.h"

#include <array>
#include <cstddef>
#include <cstdint>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <gtest/gtest.h>
#include <map>
#include <memory>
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
    // The bridge and its target must both survive serialization.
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

    void CompileProducer(std::string_view producerSource)
    {
        auto binary = directory_ / "producer.abc";
        auto sourcePath = directory_ / "producer.ets";
        auto output = "--declaration-output=" + (directory_ / "producer.etsd").string();
        std::array producerArgs {ES2PANDA_BIN_PATH, "--thread=0", output.c_str()};
        {
            std::ofstream file(sourcePath);
            ASSERT_TRUE(file.good());
            file << producerSource;
        }
        auto producer = GetProgram({producerArgs.data(), producerArgs.size()}, sourcePath.string(), producerSource);
        ASSERT_NE(producer, nullptr);
        ASSERT_TRUE(pandasm::AsmEmitter::Emit(binary.string(), *producer)) << pandasm::AsmEmitter::GetLastError();
        ASSERT_TRUE(std::filesystem::remove(binary));
    }

    std::filesystem::path directory_;
};

TEST_F(MethodBridgeImportTest, CompiledDeclarationsExposeOnlySourceMethods)
{
    const auto sourcePath = (directory_ / "dummy.ets").string();
    const auto api = (directory_ / "dummy.etsd").string();
    const auto output = "--declaration-output=" + api;
    std::array args {ES2PANDA_BIN_PATH, output.c_str(), "--gen-stdlib=false"};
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
    auto record = program->recordTable.find("dummy");
    ASSERT_NE(record, program->recordTable.end());
    EXPECT_TRUE(record->second.metadata->GetAnnotations().empty());
    std::string text;
    ASSERT_NO_FATAL_FAILURE(::test::utils::ReadSingleModule(api, &text));
    EXPECT_EQ(text.find("'use static'"), 0U);
    EXPECT_NE(text.find("Specialized"), std::string::npos);
    EXPECT_NE(text.find("Reader"), std::string::npos);
    EXPECT_EQ(text.find("declare "), std::string::npos);
    EXPECT_EQ(text.find("arkts method bridge"), std::string::npos);
    EXPECT_EQ(text.find("bridge%%"), std::string::npos);
}

TEST_F(MethodBridgeImportTest, OnlyTheOwningModuleEmitsClassesAndBridges)
{
    auto baseConfig = std::filesystem::path(ES2PANDA_BIN_PATH).parent_path() / "arktsconfig.json";
    auto consumerDirectory = directory_ / "consumer";
    ASSERT_TRUE(std::filesystem::create_directory(consumerDirectory));
    auto configPath = consumerDirectory / "arktsconfig.json";
    constexpr std::string_view producerSource = R"(
        module bridge.api
        export class A {}
        export class B extends A {}
        export class Unused {}
        export interface Input<T extends A> { read(value: T): int; }
        export interface Specialized extends Input<B> { read(value: B): int { return 11; } }
        export class Plain implements Specialized {}
    )";
    ASSERT_NO_FATAL_FAILURE(CompileProducer(producerSource));
    auto configOption = "--arktsconfig=" + configPath.string();
    std::array consumerArgs {ES2PANDA_BIN_PATH, "--thread=0", configOption.c_str()};
    constexpr std::string_view consumerSource = R"(
        module bridge.client
        import { B, Input, Plain } from "@bridge";
        class Reader extends Plain { read(value: B): int { return 33; } }
        function call(value: Input<B>): int { return value.read(new B()); }
        function main(): int { return call(new Reader()); }
    )";
    for (bool fromInterface : {true, false}) {
        SCOPED_TRACE(fromInterface ? "ETSD import" : "source import");
        std::ofstream file(configPath);
        ASSERT_TRUE(file.good());
        file << R"({"extends":)" << baseConfig << R"(,"compilerOptions":{"baseUrl":".","cacheDir":"cache",)";
        if (fromInterface) {
            file << R"("dependencies":{"@bridge":{"path":"../producer.etsd"}})";
        } else {
            file << R"("paths":{"@bridge":["../producer.ets"]})";
        }
        file << "}}";
        file.close();
        ASSERT_TRUE(file.good());

        auto consumer = GetProgram({consumerArgs.data(), consumerArgs.size()},
                                   (consumerDirectory / "consumer.ets").string(), consumerSource);
        ASSERT_NE(consumer, nullptr);
        ASSERT_NE(GetRecord("bridge.api.Plain", consumer), nullptr);
        for (auto const &[name, record] : consumer->recordTable) {
            if (name.find("bridge.api.") == 0) {
                EXPECT_FALSE(record.HasImplementation()) << name;
            }
        }
        size_t importedMethods = 0;
        size_t localEntries = 0;
        for (auto const &[name, method] : consumer->functionInstanceTable) {
            if (name.find("bridge.api.") == 0) {
                EXPECT_FALSE(method.HasImplementation()) << name;
                EXPECT_TRUE(method.ins.empty()) << name;
                ++importedMethods;
            }
            if (name.find("bridge.client.Reader.read:") == 0) {
                EXPECT_TRUE(method.HasImplementation()) << name;
                ++localEntries;
            }
        }
        EXPECT_GT(importedMethods, 0U);
        EXPECT_EQ(localEntries, 1U);
    }
}

TEST_F(MethodBridgeImportTest, CompiledInterfaceBindsMembersOnFirstLookup)
{
    ASSERT_NO_FATAL_FAILURE(CompileProducer(R"(
        module cold.provider
        export class Payload {}
        export interface Cold { fetch(value: Payload): int; }
    )"));
    ASSERT_TRUE(std::filesystem::remove(directory_ / "producer.ets"));

    auto configPath = directory_ / "arktsconfig.json";
    auto baseConfig = std::filesystem::path(ES2PANDA_BIN_PATH).parent_path() / "arktsconfig.json";
    std::ofstream(configPath) << R"({"extends":)" << baseConfig
                              << R"(,"compilerOptions":{"baseUrl":".",)"
                              << R"("dependencies":{"@provider":{"path":"producer.etsd"}}}})";
    auto consumerPath = (directory_ / "client.ets").string();
    std::ofstream(consumerPath) << R"(
        module cold.client
        import { Cold } from "@provider";
        export function accept(input: Cold): int { return 7; }
    )";

    auto configOption = "--arktsconfig=" + configPath.string();
    std::array args {ES2PANDA_BIN_PATH, "--simultaneous", "--thread=0", configOption.c_str(), consumerPath.c_str()};
    bool checked = false;
    std::vector<util::Plugin> plugins(1);
    plugins.front().afterCheck = [&](public_lib::Context *ctx) {
        checked = true;
        auto *program = ctx->parserProgram;
        const auto &sources = program->GetExternalDecls()->Direct();
        ASSERT_EQ(sources.size(), 1U);
        auto findFunction = [](ir::AstNode *unit, std::string_view name) {
            auto *node = unit->FindChild([name](auto *child) {
                return child->IsScriptFunction() && child->AsScriptFunction()->Id() != nullptr &&
                       child->AsScriptFunction()->Id()->Name().Is(name);
            });
            return node == nullptr ? nullptr : node->AsScriptFunction();
        };
        ir::ScriptFunction *fetch = nullptr;
        program->GetExternalDecls()->Visit<util::ModuleKind::CACHE_DECL>([&](auto *dependency) {
            if (dependency->ModuleName() != "cold.provider") {
                return;
            }
            auto *declarations = dependency->Declarations();
            ASSERT_NE(declarations, nullptr);
            for (auto *unit : declarations->units) {
                if (auto *method = findFunction(unit, "fetch")) {
                    EXPECT_EQ(fetch, nullptr);
                    fetch = method;
                }
            }
        });
        ASSERT_NE(fetch, nullptr);
        auto *accept = findFunction(sources.begin()->second->Ast(), "accept");
        ASSERT_NE(accept, nullptr);
        ASSERT_NE(accept->Signature(), nullptr);
        EXPECT_EQ(fetch->Scope(), nullptr);
        EXPECT_EQ(fetch->Signature(), nullptr);
        auto *input = accept->Signature()->Params().front()->TsType()->AsObjectType();
        ASSERT_NE(input->GetOwnProperty(ctx->GetChecker(), checker::PropertyType::INSTANCE_METHOD, "fetch"), nullptr);
        EXPECT_NE(fetch->Scope(), nullptr);
        EXPECT_NE(fetch->Signature(), nullptr);
    };
    ASSERT_NE(GetProgram({args.data(), args.size()}, consumerPath, {}, std::move(plugins)), nullptr);
    EXPECT_TRUE(checked);
}

}  // namespace ark::es2panda::compiler::test
