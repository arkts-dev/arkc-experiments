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
#include "assembler/assembly-type.h"
#include "checker/checker.h"
#include "checker/declarations.h"
#include "checker/ets/typeRelationContext.h"
#include "checker/ets/warningAnalyzer.h"
#include "checker/objectMembers.h"
#include "checker/semanticAnalyzer.h"
#include "checker/semanticAnalyzerHelpers.h"
#include "checker/signatureRelations.h"
#include "checker/typeCreation.h"
#include "checker/typeErasure.h"
#include "checker/typePrinter.h"
#include "checker/typeResolver.h"
#include "checker/types/ets/arrayType.h"
#include "checker/types/ets/arrowType.h"
#include "checker/types/ets/extensionFuncHelperType.h"
#include "checker/types/ets/resizableArrayType.h"
#include "checker/types/ets/stringType.h"
#include "checker/types/ets/tupleType.h"
#include "checker/types/ets/typeAliasType.h"
#include "checker/types/ets/typeParameter.h"
#include "checker/types/globalTypesHolder.h"
#include "checker/types/typeRelation.h"
#include "compiler/core/astCompiler.h"
#include "compiler/core/codeGen.h"
#include "compiler/core/emitter.h"
#include "compiler/core/programElement.h"
#include "compiler/core/regSpiller.h"
#include "compiler/core/runtimeTypeEncoding.h"
#include "compiler/lowering/ets/destructuringPhase.h"
#include "compiler/lowering/ets/lambdaLowering.h"
#include "compiler/lowering/ets/methodBridgesLowering.h"
#include "compiler/lowering/ets/restArgsLowering.h"
#include "compiler/lowering/ets/spreadLowering.h"
#include "compiler/lowering/ets/unboxLowering.h"
#include "compiler/lowering/phase.h"
#include "compiler/lowering/util.h"
#include "es2panda.h"
#include "ir/base/classProperty.h"
#include "ir/base/methodDefinition.h"
#include "ir/ets/unionType.h"
#include "ir/expressions/assignmentExpression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/literals/booleanLiteral.h"
#include "ir/expressions/memberExpression.h"
#include "ir/opaqueTypeNode.h"
#include "ir/statements/breakStatement.h"
#include "ir/statements/continueStatement.h"
#include "ir/statements/forOfStatement.h"
#include "ir/statements/returnStatement.h"
#include "ir/statements/variableDeclarator.h"
#include "ir/ts/tsInterfaceDeclaration.h"
#include "public/es2panda_lib.h"
#include "public/public.h"
#include "test/utils/checker_test.h"
#include "test/utils/metadata_test.h"
#include "util/arktsconfig.h"
#include "util/eheap.h"
#include "util/generateBin.h"
#include "util/helpers.h"
#include "varbinder/binder.h"

#include <array>
#include <atomic>
#include <gtest/gtest.h>
#include <thread>
#include <vector>

using GlobalObjectTypeTest = test::utils::CheckerTest;

namespace ark::es2panda {
static void ExpectValidParents(ir::AstNode *root)
{
    root->IterateRecursively([](ir::AstNode *parent) {
        parent->Iterate([parent](ir::AstNode *child) { EXPECT_EQ(child->Parent(), parent); });
    });
}

TEST_F(GlobalObjectTypeTest, BridgeDeclarationsDoNotEnterSourceOverloadGroups)
{
    bool checked = false;
    InitializeChecker("_.ets", R"(
        interface Entry<T> { read(value: T): T }
        class Reader implements Entry<int> {
            read(value: int): int { return value; }
        }
    )", [&](public_lib::Context *context) {
        auto *checker = context->GetChecker();
        auto *type = FindClassType(checker->Binder(), "Reader")->AsObjectType();
        auto *definition = type->GetDeclNode()->AsClassDefinition();
        varbinder::LocalVariable *source = type->InstanceMethods(checker).at("read");
        auto *method = source->Declaration()->Node()->AsMethodDefinition();
        auto *group = source->TsType();
        auto *signature = method->Function()->Signature();
        auto overloads = method->Overloads().size();

        compiler::MethodBridgesPhase phase;
        ASSERT_TRUE(phase.Apply(context));
        ExpectValidParents(definition);
        EXPECT_EQ(type->InstanceMethods(checker).at("read"), source);
        EXPECT_EQ(source->TsType(), group);
        EXPECT_EQ(method->Function()->Signature(), signature);
        EXPECT_EQ(method->Overloads().size(), overloads);

        size_t adapters = 0;
        for (auto *member : definition->Body()) {
            if (!member->IsMethodDefinition() || member->AsMethodDefinition()->BridgeDeclaration() == nullptr) {
                continue;
            }
            auto *bridge = member->AsMethodDefinition();
            ASSERT_NE(bridge->TsType(), nullptr);
            ASSERT_NE(bridge->Function()->Signature(), nullptr);
            EXPECT_NE(bridge->Id()->Variable(), source);
            EXPECT_EQ(bridge->Id()->Variable()->Declaration()->Node(), bridge);
            EXPECT_EQ(bridge->Parent(), definition);
            EXPECT_TRUE(bridge->Function()->Signature()->HasSignatureFlag(checker::SignatureFlags::BRIDGE));
            EXPECT_TRUE(
                checker::RuntimeSignatureOverrides(bridge->BridgeDeclaration(), bridge->Function()->Signature()));
            EXPECT_FALSE(checker::RuntimeSignatureOverrides(bridge->BridgeDeclaration(), signature));
            ++adapters;
        }
        EXPECT_EQ(adapters, 1);
        checked = true;
    });
    EXPECT_TRUE(checked);
}

TEST_F(GlobalObjectTypeTest, DeclarationModulesDoNotGenerateBridges)
{
    bool checked = false;
    InitializeChecker("reader.d.ets", R"(
        interface Entry<T> { read(value: T): T }
        class AmbientReader implements Entry<int> { read(value: int): int; }
    )", [&](public_lib::Context *context) {
        ASSERT_TRUE(context->parserProgram->IsDeclarationModule());
        EXPECT_TRUE(context->parserProgram->Ast()->HasAnyModifier(ir::ModifierFlags::DECLARE));
        compiler::MethodBridgesPhase phase;
        ASSERT_TRUE(phase.Apply(context));
        auto *ambient = FindClassType(context->GetChecker()->Binder(), "AmbientReader")->AsObjectType()->GetDeclNode();
        EXPECT_FALSE(ambient->IsAnyChild([](ir::AstNode const *node) {
            return node->IsMethodDefinition() && node->AsMethodDefinition()->BridgeDeclaration() != nullptr;
        }));
        checked = true;
    });
    EXPECT_TRUE(checked);
}

TEST_F(GlobalObjectTypeTest, AbstractMethodImplementsInterfaceWithAbstractBridge)
{
    bool checked = false;
    InitializeChecker("_.ets", R"(
        interface Entry<T extends Object> { read(value: T): int { return 1; } }
        abstract class Reader implements Entry<int> {
            abstract read(value: int): int;
        }
    )", [&](public_lib::Context *context) {
        auto *definition = FindClassType(context->GetChecker()->Binder(), "Reader")->AsObjectType()->GetDeclNode();
        compiler::MethodBridgesPhase phase;
        ASSERT_TRUE(phase.Apply(context));
        ExpectValidParents(definition);
        size_t adapters = 0;
        for (auto *member : definition->AsClassDefinition()->Body()) {
            if (!member->IsMethodDefinition() || member->AsMethodDefinition()->BridgeDeclaration() == nullptr) {
                continue;
            }
            auto *method = member->AsMethodDefinition();
            EXPECT_FALSE(method->Function()->HasBody());
            EXPECT_TRUE(method->Function()->Signature()->HasSignatureFlag(checker::SignatureFlags::ABSTRACT));
            EXPECT_TRUE(method->Function()->Signature()->HasSignatureFlag(checker::SignatureFlags::BRIDGE));
            ++adapters;
        }
        EXPECT_EQ(adapters, 1);
        checked = true;
    });
    EXPECT_TRUE(checked);
}

TEST_F(GlobalObjectTypeTest, DestructuringKeepsCheckedInitializer)
{
    bool lowered = false;
    InitializeChecker("_.ets", R"(
        function main() {
            let [callback] = [() => 42];
            callback();
        }
    )", [&](public_lib::Context *context) {
        auto *node = context->parserProgram->Ast()->FindChild([](ir::AstNode *candidate) {
            return candidate->IsVariableDeclarator() && candidate->AsVariableDeclarator()->Id()->IsDestructuring();
        });
        ASSERT_NE(node, nullptr);
        auto *initializer = node->AsVariableDeclarator()->Init();
        auto *type = initializer->TsType();
        auto *functionNode = initializer->FindChild([](ir::AstNode *candidate) {
            return candidate->IsScriptFunction();
        });
        ASSERT_NE(functionNode, nullptr);
        auto *function = functionNode->AsScriptFunction();
        auto *scope = function->Scope();
        auto *signature = function->Signature();
        ASSERT_NE(scope, nullptr);
        ASSERT_NE(signature, nullptr);
        compiler::DestructuringPhase phase;
        ASSERT_TRUE(phase.Apply(context));
        ExpectValidParents(context->parserProgram->Ast());
        EXPECT_EQ(initializer->TsType(), type);
        EXPECT_EQ(function->Scope(), scope);
        EXPECT_EQ(function->Signature(), signature);
        auto *temporary = initializer->Parent()->AsVariableDeclarator();
        EXPECT_EQ(temporary->Init(), initializer);
        EXPECT_EQ(temporary->TsType(), type);
        EXPECT_EQ(temporary->Id()->AsIdentifier()->Variable()->TsType(), type);
        lowered = true;
    });
    EXPECT_TRUE(lowered);
    EXPECT_FALSE(Checker()->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, DestructuringAssignmentKeepsCheckedInitializer)
{
    bool lowered = false;
    InitializeChecker("_.ets", R"(
        function main() {
            let callback = () => 0;
            [callback] = [() => 42];
            callback();
        }
    )", [&](public_lib::Context *context) {
        auto *node = context->parserProgram->Ast()->FindChild([](ir::AstNode *candidate) {
            return candidate->IsAssignmentExpression() && candidate->AsAssignmentExpression()->Left()->IsDestructuring();
        });
        ASSERT_NE(node, nullptr);
        auto *initializer = node->AsAssignmentExpression()->Right();
        auto *type = initializer->TsType();
        auto *functionNode = initializer->FindChild([](ir::AstNode *candidate) {
            return candidate->IsScriptFunction();
        });
        ASSERT_NE(functionNode, nullptr);
        auto *function = functionNode->AsScriptFunction();
        auto *scope = function->Scope();
        auto *signature = function->Signature();
        ASSERT_NE(scope, nullptr);
        ASSERT_NE(signature, nullptr);
        compiler::DestructuringPhase phase;
        ASSERT_TRUE(phase.Apply(context));
        ExpectValidParents(context->parserProgram->Ast());
        EXPECT_EQ(initializer->TsType(), type);
        EXPECT_EQ(function->Scope(), scope);
        EXPECT_EQ(function->Signature(), signature);
        auto *temporary = initializer->Parent()->AsVariableDeclarator();
        EXPECT_EQ(temporary->Init(), initializer);
        EXPECT_EQ(temporary->TsType(), type);
        EXPECT_EQ(temporary->Id()->AsIdentifier()->Variable()->TsType(), type);
        lowered = true;
    });
    EXPECT_TRUE(lowered);
    EXPECT_FALSE(Checker()->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, TupleSpreadKeepsCheckedInitializer)
{
    bool lowered = false;
    InitializeChecker("_.ets", R"(
        function main() {
            let tail: [int] = [1];
            let tuple: [() => int, int] = [() => 42, ...tail];
            tuple[0]();
        }
    )", [&](public_lib::Context *context) {
        auto *root = context->parserProgram->Ast();
        auto *node = root->FindChild([](ir::AstNode *candidate) {
            return candidate->IsArrowFunctionExpression();
        });
        ASSERT_NE(node, nullptr);
        auto *initializer = node->AsArrowFunctionExpression();
        auto *function = initializer->Function();
        auto *scope = function->Scope();
        auto *signature = function->Signature();
        auto *type = initializer->TsType();
        ASSERT_NE(scope, nullptr);
        ASSERT_NE(signature, nullptr);
        compiler::SpreadConstructionPhase phase;
        ASSERT_TRUE(phase.Apply(context));
        ExpectValidParents(context->parserProgram->Ast());
        EXPECT_EQ(root->FindChild([&](ir::AstNode *candidate) { return candidate == initializer; }), initializer);
        EXPECT_EQ(initializer->TsType(), type);
        EXPECT_EQ(function->Scope(), scope);
        EXPECT_EQ(function->Signature(), signature);
        EXPECT_TRUE(initializer->Parent()->IsVariableDeclarator());
        lowered = true;
    });
    EXPECT_TRUE(lowered);
    EXPECT_FALSE(Checker()->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, ArraySpreadKeepsCheckedInitializer)
{
    bool lowered = false;
    InitializeChecker("_.ets", R"(
        function main() {
            let tail = new Array<() => int>();
            let tuple: Array<() => int> = [() => 42, ...tail];
            tuple[0]();
        }
    )", [&](public_lib::Context *context) {
        auto *root = context->parserProgram->Ast();
        auto *node = root->FindChild([](ir::AstNode *candidate) {
            return candidate->IsArrowFunctionExpression();
        });
        ASSERT_NE(node, nullptr);
        auto *initializer = node->AsArrowFunctionExpression();
        auto *function = initializer->Function();
        auto *scope = function->Scope();
        auto *signature = function->Signature();
        auto *type = initializer->TsType();
        ASSERT_NE(scope, nullptr);
        ASSERT_NE(signature, nullptr);
        compiler::SpreadConstructionPhase phase;
        ASSERT_TRUE(phase.Apply(context));
        ExpectValidParents(context->parserProgram->Ast());
        EXPECT_EQ(root->FindChild([&](ir::AstNode *candidate) { return candidate == initializer; }), initializer);
        EXPECT_EQ(initializer->TsType(), type);
        EXPECT_EQ(function->Scope(), scope);
        EXPECT_EQ(function->Signature(), signature);
        EXPECT_TRUE(initializer->Parent()->IsVariableDeclarator());
        lowered = true;
    });
    EXPECT_TRUE(lowered);
    EXPECT_FALSE(Checker()->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, IterableSpreadKeepsCheckedInitializer)
{
    bool lowered = false;
    InitializeChecker("_.ets", R"(
        function tail(): Iterable<() => int> { return new Array<() => int>(); }
        function main() {
            let tuple: Array<() => int> = [() => 42, ...tail()];
            tuple[0]();
        }
    )", [&](public_lib::Context *context) {
        auto *root = context->parserProgram->Ast();
        auto *node = root->FindChild([](ir::AstNode *candidate) {
            return candidate->IsArrowFunctionExpression();
        });
        ASSERT_NE(node, nullptr);
        auto *initializer = node->AsArrowFunctionExpression();
        auto *function = initializer->Function();
        auto *scope = function->Scope();
        auto *signature = function->Signature();
        auto *type = initializer->TsType();
        ASSERT_NE(scope, nullptr);
        ASSERT_NE(signature, nullptr);
        compiler::SpreadConstructionPhase phase;
        ASSERT_TRUE(phase.Apply(context));
        ExpectValidParents(context->parserProgram->Ast());
        EXPECT_EQ(root->FindChild([&](ir::AstNode *candidate) { return candidate == initializer; }), initializer);
        EXPECT_EQ(initializer->TsType(), type);
        EXPECT_EQ(function->Scope(), scope);
        EXPECT_EQ(function->Signature(), signature);
        EXPECT_TRUE(initializer->Parent()->IsVariableDeclarator());
        lowered = true;
    });
    EXPECT_TRUE(lowered);
    EXPECT_FALSE(Checker()->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, RestArgumentsKeepCheckedInitializer)
{
    bool lowered = false;
    InitializeChecker("_.ets", R"(
        function tail(): Iterable<() => int> { return new Array<() => int>(); }
        function accept(...items: Array<() => int>): void {}
        function main() { accept(() => 42, ...tail()); }
    )", [&](public_lib::Context *context) {
        auto *root = context->parserProgram->Ast();
        auto *node = root->FindChild([](ir::AstNode *candidate) {
            return candidate->IsArrowFunctionExpression();
        });
        ASSERT_NE(node, nullptr);
        auto *initializer = node->AsArrowFunctionExpression();
        auto *function = initializer->Function();
        auto *scope = function->Scope();
        auto *signature = function->Signature();
        auto *type = initializer->TsType();
        ASSERT_NE(scope, nullptr);
        ASSERT_NE(signature, nullptr);
        compiler::RestArgsLowering phase;
        ASSERT_TRUE(phase.Apply(context));
        ExpectValidParents(context->parserProgram->Ast());
        EXPECT_EQ(root->FindChild([&](ir::AstNode *candidate) { return candidate == initializer; }), initializer);
        EXPECT_EQ(initializer->TsType(), type);
        EXPECT_EQ(function->Scope(), scope);
        EXPECT_EQ(function->Signature(), signature);
        EXPECT_TRUE(initializer->Parent()->IsVariableDeclarator());
        lowered = true;
    });
    EXPECT_TRUE(lowered);
    EXPECT_FALSE(Checker()->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, ConstructorRestArgumentsKeepCheckedInitializer)
{
    bool lowered = false;
    InitializeChecker("_.ets", R"(
        function tail(): Iterable<() => int> { return new Array<() => int>(); }
        class Receiver { constructor(...items: Array<() => int>) {} }
        function main() { new Receiver(() => 42, ...tail()); }
    )", [&](public_lib::Context *context) {
        auto *root = context->parserProgram->Ast();
        auto *node = root->FindChild([](ir::AstNode *candidate) {
            return candidate->IsArrowFunctionExpression();
        });
        ASSERT_NE(node, nullptr);
        auto *initializer = node->AsArrowFunctionExpression();
        auto *function = initializer->Function();
        auto *scope = function->Scope();
        auto *signature = function->Signature();
        auto *type = initializer->TsType();
        ASSERT_NE(scope, nullptr);
        ASSERT_NE(signature, nullptr);
        compiler::RestArgsLowering phase;
        ASSERT_TRUE(phase.Apply(context));
        ExpectValidParents(context->parserProgram->Ast());
        EXPECT_EQ(root->FindChild([&](ir::AstNode *candidate) { return candidate == initializer; }), initializer);
        EXPECT_EQ(initializer->TsType(), type);
        EXPECT_EQ(function->Scope(), scope);
        EXPECT_EQ(function->Signature(), signature);
        EXPECT_TRUE(initializer->Parent()->IsVariableDeclarator());
        lowered = true;
    });
    EXPECT_TRUE(lowered);
    EXPECT_FALSE(Checker()->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, SpreadGeneratedLoopUsesBindingType)
{
    bool lowered = false;
    InitializeChecker("_.ets", R"(
        function source(flag: boolean): FixedArray<string | undefined> | FixedArray<number | undefined> {
            let words: FixedArray<string | undefined> = ["a"];
            let numbers: FixedArray<number | undefined> = [1.0];
            return flag ? words : numbers;
        }
        function main() { let values: (string | number | undefined)[] = [...source(true)]; }
    )", [&](public_lib::Context *context) {
        compiler::SpreadConstructionPhase phase;
        ASSERT_TRUE(phase.Apply(context));
        ExpectValidParents(context->parserProgram->Ast());
        lowered = true;
    });
    EXPECT_TRUE(lowered);
    EXPECT_FALSE(Checker()->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, RuntimeTupleErasureDoesNotChangeSourceVariance)
{
    InitializeChecker("tuple_erasure.ets", "");
    auto *checker = Checker();
    auto *relation = checker->Relation();
    auto *base = checker->CreateTupleType({checker->GlobalObjectType()}, false);
    auto *derived = checker->CreateTupleType({checker->GlobalBuiltinStringType()}, false);
    for (int attempt = 0; attempt < 2; ++attempt) {
        EXPECT_FALSE(relation->IsSubtypeOf(derived, base));
        EXPECT_FALSE(relation->IsIdenticalTo(base, derived));
        EXPECT_TRUE(relation->IsRuntimeIdenticalTo(base, derived));
        EXPECT_TRUE(relation->IsRuntimeSubtypeOf(derived, base));
        EXPECT_TRUE(relation->IsRuntimeSubtypeOf(base, derived));
        EXPECT_FALSE(relation->IsRuntimeSubtypeOf(checker->GlobalIntType(), checker->GlobalLongType()));
    }
    EXPECT_FALSE(checker->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, RuntimeUtilityTypeKeepsItsOwnDeclaration)
{
    InitializeChecker("utility_erasure.ets", R"(
        interface Value<T> { value: T }
        type Source = Value<int>;
        type Projection = Partial<Value<int>>;
    )");
    auto *checker = Checker();
    auto *source = FindTypeAlias(checker, "Source");
    auto *partial = FindTypeAlias(checker, "Projection");
    ASSERT_NE(source, nullptr);
    ASSERT_NE(partial, nullptr);
    EXPECT_NE(checker::RuntimeTypeQuery(source->Domain()).Get(source).name.Mutf8(),
              checker::RuntimeTypeQuery(partial->Domain()).Get(partial).name.Mutf8());
    EXPECT_FALSE(checker->Relation()->IsRuntimeIdenticalTo(source, partial));
    EXPECT_FALSE(checker->Relation()->IsRuntimeSubtypeOf(partial, source));
    EXPECT_FALSE(checker->Relation()->IsRuntimeSubtypeOf(source, partial));
    EXPECT_FALSE(checker->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, PartialInstantiationPreservesNominalInheritance)
{
    InitializeChecker("partial_inheritance.ets", R"(
        interface Item<T> { value: T }
        class Base<T> {}
        class Derived<T> extends Base<T> implements Item<T> {
            value: T;
            constructor(value: T) { super(); this.value = value; }
        }
        type DerivedPartial = Partial<Derived<string>>;
        type InterfacePartial = Partial<Item<string>>;
        type BasePartial = Partial<Base<string>>;
        type OtherPartial = Partial<Base<int>>;
    )");
    auto *checker = Checker();
    auto *derived = FindTypeAlias(checker, "DerivedPartial")->AsObjectType();
    auto *interface = FindTypeAlias(checker, "InterfacePartial");
    auto *base = FindTypeAlias(checker, "BasePartial");
    auto *other = FindTypeAlias(checker, "OtherPartial");
    auto *origin = derived->GetBaseType();
    for (int attempt = 0; attempt < 2; ++attempt) {
        EXPECT_TRUE(checker->Relation()->IsSubtypeOf(derived, interface));
        EXPECT_TRUE(checker->Relation()->IsSubtypeOf(derived, base));
        EXPECT_FALSE(checker->Relation()->IsSubtypeOf(derived, other));
        EXPECT_FALSE(checker->Relation()->IsIdenticalTo(base, other));
        EXPECT_EQ(derived->GetBaseType(), origin);
    }
    EXPECT_FALSE(checker->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, RuntimeCompatibilityUsesEmittedUnionAndArrayTypes)
{
    InitializeChecker("runtime_shapes.ets", "");
    auto *checker = Checker();
    auto *relation = checker->Relation();
    auto *object = checker->GlobalObjectType();
    checker::Type *members[] {object, checker->GlobalBuiltinStringType()};
    auto *collapsed = checker::CreateUnionType(checker, Span<checker::Type *const>(members));
    ASSERT_TRUE(collapsed->IsUnionType());
    EXPECT_TRUE(relation->IsRuntimeIdenticalTo(object, collapsed));
    EXPECT_TRUE(relation->IsRuntimeSubtypeOf(collapsed, object));
    EXPECT_FALSE(relation->IsRuntimeSubtypeOf(collapsed, checker->GlobalBooleanBuiltinType()));
    auto *referenceArray = checker->CreateArrayType(checker->GlobalIntBuiltinType(), false);
    auto *valueArray = checker->CreateArrayType(checker->GlobalIntBuiltinType(), true);
    EXPECT_FALSE(relation->IsRuntimeIdenticalTo(referenceArray, valueArray));
    EXPECT_FALSE(relation->IsRuntimeSubtypeOf(valueArray, referenceArray));
    EXPECT_FALSE(relation->IsRuntimeSubtypeOf(referenceArray, valueArray));
    EXPECT_TRUE(relation->IsRuntimeIdenticalTo(checker->GlobalUndefinedType(), checker->GlobalNeverType()));
    EXPECT_TRUE(relation->IsRuntimeSubtypeOf(checker->GlobalUndefinedType(), object));
    EXPECT_FALSE(relation->IsRuntimeSubtypeOf(object, checker->GlobalUndefinedType()));
    EXPECT_FALSE(checker->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, ErasedUnionAndRecursiveAliasPreserveArrayRank)
{
    InitializeChecker("erased_arrays.ets", "");
    auto *checker = Checker();
    auto *relation = checker->Relation();
    auto *base = checker->CreateArrayType(checker->GlobalObjectType(), false);
    auto *derived = checker->CreateArrayType(checker->GlobalBuiltinStringType(), false);
    checker::Type *members[] {base, derived};
    auto *unionType = checker::CreateUnionType(checker, Span<checker::Type *const>(members));
    ASSERT_TRUE(unionType->IsUnionType());
    EXPECT_EQ(checker::RuntimeTypeQuery(unionType->Domain()).Get(unionType).name.Mutf8(),
              checker::RuntimeTypeQuery(base->Domain()).Get(base).name.Mutf8());
    EXPECT_TRUE(relation->IsRuntimeIdenticalTo(unionType, base));
    auto *alias = checker->CreateTypeAliasType("RecursiveArray", nullptr, true);
    alias->SetTargetType(checker->CreateArrayType(alias, false));
    auto *erased = checker->CreateArrayType(checker->GlobalObjectType(), false);
    EXPECT_EQ(checker::RuntimeTypeQuery(alias->Domain()).Get(alias).name.Mutf8(),
              checker::RuntimeTypeQuery(erased->Domain()).Get(erased).name.Mutf8());
    EXPECT_TRUE(relation->IsRuntimeIdenticalTo(alias, erased));
    EXPECT_TRUE(relation->IsRuntimeSubtypeOf(alias, erased));
    EXPECT_FALSE(checker->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, IdentitySubtypeAndAssignmentImplications)
{
    InitializeChecker("relation_laws.ets", "class Base {} class Derived extends Base {} class Generic<T> {}");
    auto *checker = Checker();
    auto *relation = checker->Relation();
    auto *parameter = FindClassType(checker->Binder(), "Generic")->AsObjectType()->TypeArguments()[0];
    auto *readonly = checker->GetReadonlyType(parameter);
    std::vector<checker::Type *> types {checker->GlobalBooleanType(), checker->GlobalIntType(),
        checker->GlobalLongType(), checker->GlobalBooleanBuiltinType(), checker->GlobalIntBuiltinType(),
        checker->GlobalLongBuiltinType(), checker->GlobalObjectType(), checker->GlobalBuiltinStringType(),
        checker->GlobalNeverType(), checker->GlobalNullType(), checker->GlobalUndefinedType(),
        FindClassType(checker->Binder(), "Base"), FindClassType(checker->Binder(), "Derived"), parameter, readonly,
        checker->GetReadonlyType(FindClassType(checker->Binder(), "Derived"))};
    for (auto *source : types) {
        for (auto *target : types) {
            SCOPED_TRACE(::testing::Message()
                         << checker::TypePrinter::ToString(source) << " -> " << checker::TypePrinter::ToString(target));
            if (relation->IsIdenticalTo(source, target)) {
                EXPECT_TRUE(relation->IsSubtypeOf(source, target));
                EXPECT_TRUE(relation->IsSubtypeOf(target, source));
            }
            if (relation->IsSubtypeOf(source, target)) {
                EXPECT_EQ(relation->GetAssignmentResult(source, target), checker::AssignmentResult::ACCEPTED);
            }
        }
    }
    EXPECT_FALSE(relation->IsIdenticalTo(types.back(), FindClassType(checker->Binder(), "Derived")));
    EXPECT_FALSE(relation->IsAssignableTo(types.back(), FindClassType(checker->Binder(), "Base")));
    EXPECT_TRUE(relation->IsRuntimeIdenticalTo(types.back(), FindClassType(checker->Binder(), "Derived")));
    EXPECT_TRUE(relation->IsSubtypeOf(parameter, readonly));
    EXPECT_FALSE(relation->IsSubtypeOf(readonly, parameter));
    EXPECT_FALSE(relation->IsSubtypeOf(checker->GlobalIntType(), checker->GlobalLongType()));
    EXPECT_TRUE(relation->IsAssignableTo(checker->GlobalIntType(), checker->GlobalLongType()));
    EXPECT_FALSE(checker->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, ReadonlyViewsKeepDeclaredInterfacesAndCovariance)
{
    InitializeChecker("readonly_inheritance.ets", R"(
        class Parent {} class Child extends Parent {}
        interface Covariant<out T> { get(): T; }
        type ReadChild = Readonly<Covariant<Child>>;
        type ReadParent = Readonly<Covariant<Parent>>;
        type WriteParent = Covariant<Parent>;
        type ReadNestedArray = Readonly<Array<Array<string>>>;
        type NestedView = ReadonlyArray<ReadonlyArray<string>>;
        type WriteNestedArray = Array<Array<string>>;
    )");
    auto *checker = Checker();
    auto *relation = checker->Relation();
    auto *child = FindTypeAlias(checker, "ReadChild");
    auto *array = FindTypeAlias(checker, "ReadNestedArray");
    EXPECT_TRUE(relation->IsSubtypeOf(child, FindTypeAlias(checker, "ReadParent")));
    EXPECT_FALSE(relation->IsAssignableTo(child, FindTypeAlias(checker, "WriteParent")));
    EXPECT_TRUE(relation->IsSubtypeOf(array, FindTypeAlias(checker, "NestedView")));
    EXPECT_FALSE(relation->IsAssignableTo(array, FindTypeAlias(checker, "WriteNestedArray")));
    EXPECT_FALSE(checker->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, ReferenceAssertionsDoNotPredictPossibleSuccess)
{
    InitializeChecker("nullish_casts.ets", "");
    auto *checker = Checker();
    auto *relation = checker->Relation();
    for (auto *absent : {checker->GlobalNullType(), checker->GlobalUndefinedType()}) {
        EXPECT_EQ(relation->GetCastResult(checker->GlobalIntBuiltinType(), absent),
                  checker::TypeRelation::CastResult::ACCEPTED);
        EXPECT_EQ(relation->GetCastResult(checker->GlobalAnyType(), absent),
                  checker::TypeRelation::CastResult::ACCEPTED);
    }
    EXPECT_FALSE(checker->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, LambdaConversionKeepsSourceArrowShapeConsistent)
{
    bool checked = false;
    InitializeChecker("arrow_annotation_projection.ets", R"(
        function keep(callback: (value: int) => int): (value: int) => int {
            return callback;
        }
    )", [&](public_lib::Context *context) {
        auto *node = context->parserProgram->Ast()->FindChild([](ir::AstNode *candidate) {
            return candidate->IsScriptFunction() && candidate->AsScriptFunction()->Id() != nullptr &&
                   candidate->AsScriptFunction()->Id()->Name().Is("keep");
        });
        ASSERT_NE(node, nullptr);
        auto *function = node->AsScriptFunction();
        auto *signature = function->Signature();
        ASSERT_TRUE(signature->Params()[0]->TsType()->IsArrowType());
        ASSERT_TRUE(signature->ReturnType()->IsArrowType());
        compiler::LambdaConversionPhase phase;
        ASSERT_TRUE(phase.Apply(context));
        ExpectValidParents(context->parserProgram->Ast());
        EXPECT_EQ(function->Signature(), signature);
        EXPECT_EQ(function->Params()[0]->AsParameterExpression()->Ident()->TypeAnnotation()->TsType(),
                  signature->Params()[0]->TsType());
        EXPECT_EQ(function->Params()[0]->AsParameterExpression()->Ident()->Variable()->TsType(),
                  signature->Params()[0]->TsType());
        EXPECT_EQ(function->ReturnTypeAnnotation()->TsType(), signature->ReturnType());
        checked = true;
    });
    EXPECT_TRUE(checked);
    EXPECT_FALSE(Checker()->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, ScalarLiteralsShareCanonicalSemanticTypes)
{
    InitializeChecker("scalar_literal_types.ets", R"(
        function main(): void {
            let first: int = 1;
            let second: int = 2;
            let yes = true;
            let no = false;
            let a = c'a';
            let b = c'b';
            let bigFirst = 1n;
            let bigSecond = 2n;
        }
    )", [&](public_lib::Context *context) {
        auto *checker = context->GetChecker();
        std::array<checker::Type *, 4U> canonical {
            checker->GlobalIntBuiltinType(), checker->GlobalBooleanBuiltinType(),
            checker->GlobalCharBuiltinType(), checker->GlobalBigIntType()};
        std::array<size_t, 4U> counts {};
        context->parserProgram->Ast()->IterateRecursivelyPreorder([&](ir::AstNode *node) {
            size_t index;
            switch (node->Type()) {
                case ir::AstNodeType::NUMBER_LITERAL:
                    index = 0U;
                    break;
                case ir::AstNodeType::BOOLEAN_LITERAL:
                    index = 1U;
                    break;
                case ir::AstNodeType::CHAR_LITERAL:
                    index = 2U;
                    break;
                case ir::AstNodeType::BIGINT_LITERAL:
                    index = 3U;
                    break;
                default: return;
            }
            auto *type = node->AsExpression()->TsType();
            ASSERT_NE(type, nullptr);
            EXPECT_EQ(type, canonical[index]);
            EXPECT_FALSE(type->IsStringLiteralType());
            ++counts[index];
        });
        for (auto count : counts) {
            EXPECT_EQ(count, 2U);
        }
    });
    EXPECT_FALSE(Checker()->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, BigIntLiteralsShareTheBuiltinValueType)
{
    checker::Type *literal = nullptr;
    InitializeChecker("bigint_identity.ets", "function main() { let value = 1n; }", [&](public_lib::Context *context) {
        auto *node = context->parserProgram->Ast()->FindChild([](ir::AstNode *candidate) {
            return candidate->IsBigIntLiteral();
        });
        ASSERT_NE(node, nullptr);
        literal = node->AsExpression()->TsType();
    });
    auto *checker = Checker();
    ASSERT_NE(literal, nullptr);
    EXPECT_EQ(literal, checker->GlobalBigIntType());
    auto *builtin = checker->GlobalBuiltinBigIntType();
    auto *relation = checker->Relation();
    EXPECT_TRUE(relation->IsIdenticalTo(literal, builtin));
    EXPECT_TRUE(relation->IsIdenticalTo(builtin, literal));
    EXPECT_TRUE(relation->IsSubtypeOf(builtin, literal));
    EXPECT_TRUE(relation->IsSubtypeOf(literal, builtin));
    EXPECT_TRUE(relation->IsAssignableTo(literal, builtin));
    EXPECT_TRUE(relation->IsAssignableTo(builtin, literal));
    EXPECT_TRUE(relation->IsRuntimeIdenticalTo(literal, builtin));
    EXPECT_FALSE(checker->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, RecursiveAliasRetainsAUnionValueAlternative)
{
    InitializeChecker("recursive_union_value.ets", R"(
        type X<T> = FixedArray<Y<T> | T>;
        type Y<T> = Array<X<T> | T | string>;
        class AliasUse { accept(value: X<number>): void {} }
    )");
    auto *checker = Checker();
    auto *owner = FindClassType(checker->Binder(), "AliasUse")->AsObjectType();
    auto *method = owner->InstanceMethods(checker).at("accept")->TsType()->AsMethodType();
    auto *array = checker->GetMemberLookupType(method->CallSignatures()[0]->Params()[0]->TsType());
    ASSERT_TRUE(array->IsArrayType());
    auto *element = checker->GetElementTypeOfArray(array);
    ASSERT_NE(element, nullptr);
    SCOPED_TRACE(checker::TypePrinter::ToString(element));
    EXPECT_TRUE(checker->Relation()->IsAssignableTo(checker->GlobalDoubleBuiltinType(), element));
    EXPECT_FALSE(checker->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, PendingUnionErasureIsNotPublishedAsACompletedFact)
{
    InitializeChecker("late_alias_erasure.ets", "");
    auto *checker = Checker();
    auto *object = checker->GlobalObjectType();
    auto *pending = checker->CreateTypeAliasType("Pending", nullptr, true);
    auto *type = checker::CreateUnionType(checker, {object, pending});
    ASSERT_TRUE(type->IsUnionType());
    checker::RuntimeTypeQuery query(type->Domain());
    auto const &provisional = query.Get(type);
    EXPECT_EQ(provisional.kind, checker::RuntimeType::Kind::ANY);
    EXPECT_FALSE(checker->Relation()->IsRuntimeSubtypeOf(type, object));
    pending->SetTargetType(checker->GlobalBuiltinStringType());
    EXPECT_TRUE(query.Get(type) == query.Get(object));
    EXPECT_TRUE(checker->Relation()->IsRuntimeSubtypeOf(type, object));
    EXPECT_EQ(provisional.kind, checker::RuntimeType::Kind::ANY);
    EXPECT_FALSE(checker->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, ErasedDispatchDoesNotProveValueMembership)
{
    InitializeChecker("value_membership.ets", "");
    auto *checker = Checker();
    auto *string = checker->GlobalBuiltinStringType();
    auto *undefined = checker->GlobalUndefinedType();
    EXPECT_TRUE(checker->Relation()->IsRuntimeSubtypeOf(undefined, string));
    EXPECT_FALSE(checker->Relation()->IsSubtypeOf(undefined, string));
    auto *optional = checker::CreateUnionType(checker, {string, undefined});
    EXPECT_FALSE(checker->Relation()->IsSubtypeOf(optional, string));
    EXPECT_TRUE(checker->Relation()->IsSubtypeOf(string, optional));
    EXPECT_FALSE(checker->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, UnionAssignmentPreservesAReferenceRepresentation)
{
    InitializeChecker("union_conversion.ets", "");
    auto *checker = Checker();
    auto *relation = checker->Relation();
    auto *floating = checker->GlobalFloatBuiltinType();
    auto *doubleType = checker->GlobalDoubleBuiltinType();
    auto *either = checker::CreateUnionType(checker, {floating, doubleType});
    EXPECT_TRUE(relation->IsAssignableTo(floating, doubleType));
    EXPECT_TRUE(relation->IsAssignableTo(either, checker->GlobalObjectType()));
    EXPECT_FALSE(relation->IsAssignableTo(either, doubleType));
    EXPECT_FALSE(relation->IsAssignableTo(either, checker->GlobalDoubleType()));
    EXPECT_FALSE(relation->IsRuntimeIdenticalTo(checker->GlobalTypeError(), checker->GlobalTypeError()));
    EXPECT_FALSE(relation->IsRuntimeSubtypeOf(checker->GlobalTypeError(), checker->GlobalObjectType()));
    EXPECT_FALSE(checker->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, VarianceValidationKeepsCallerContext)
{
    bool validated = false;
    InitializeChecker(
        "_.ets", R"(
        class VarianceOwner<out T> { value(): T { throw new Error(); } }
        interface VarianceInterface<out T> { value(): T; }
    )",
        [&](public_lib::Context *context) {
            auto *checker = context->GetChecker();
            auto *owner = context->parserProgram->Ast()->FindChild([](ir::AstNode *node) {
                return node->IsClassDefinition() && node->AsClassDefinition()->Ident()->Name() == "VarianceOwner";
            });
            auto *iface = context->parserProgram->Ast()->FindChild([](ir::AstNode *node) {
                return node->IsTSInterfaceDeclaration() &&
                       node->AsTSInterfaceDeclaration()->Id()->Name() == "VarianceInterface";
            });
            ASSERT_NE(owner, nullptr);
            ASSERT_NE(iface, nullptr);
            auto *scope = checker->Scope();

            checker->CheckTypeParameterVariance(owner->AsClassDefinition());
            checker->CheckTypeParameterVariance(iface->AsTSInterfaceDeclaration());
            EXPECT_EQ(checker->Scope(), scope);
            validated = true;
        });
    EXPECT_TRUE(validated);
    EXPECT_FALSE(Checker()->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, StructuralQueriesPreserveTypeAnswers)
{
    InitializeChecker("conversion_context.ets", "");
    auto *checker = Checker();

    {
        ArenaVector<ir::TypeNode *> members(Allocator()->Adapter());
        members.push_back(Allocator()->New<ir::OpaqueTypeNode>(checker->GlobalBuiltinStringType(), Allocator()));
        members.push_back(Allocator()->New<ir::OpaqueTypeNode>(checker->GlobalBooleanBuiltinType(), Allocator()));
        auto *typeNode = Allocator()->New<ir::UnionType>(std::move(members), Allocator());
        ASSERT_TRUE(checker::TypeResolver(checker).Resolve(typeNode)->IsUnionType());
        EXPECT_FALSE(checker->IsAnyError());
    }
    {
        auto *argument = Allocator()->New<ir::BooleanLiteral>(false);
        argument->SetTsType(checker->GlobalBooleanType());
        auto *statement = Allocator()->New<ir::ReturnStatement>(argument);
        argument->SetParent(statement);
        checker::ApplyReturnType(checker, statement, checker->GlobalBooleanBuiltinType());
        EXPECT_EQ(statement->ReturnType(), checker->GlobalBooleanBuiltinType());
        EXPECT_FALSE(checker->IsAnyError());
    }
    EXPECT_FALSE(checker->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, ReturnInferenceReturnsUnionType)
{
    InitializeChecker("return_flags.ets", "function choose(value: boolean) { if (value) return 'a'; return true; }",
        [&](public_lib::Context *context) {
            auto *checker = context->GetChecker();
            auto *node = context->parserProgram->Ast()->FindChild([](ir::AstNode *candidate) {
                return candidate->IsReturnStatement();
            });
            ASSERT_NE(node, nullptr);
            auto *function = util::Helpers::GetContainingFunction(node);
            ASSERT_NE(function, nullptr);
            auto *result = function->Signature()->ReturnType();
            auto *expected = checker::CreateUnionType(
                checker, {checker->GlobalBuiltinStringType(), checker->GlobalBooleanBuiltinType()});
            EXPECT_TRUE(checker->Relation()->IsIdenticalTo(result, expected));
            EXPECT_FALSE(checker->IsAnyError());
        });
    EXPECT_FALSE(Checker()->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, ImplicitConversionsReturnTheirOwnAnswer)
{
    InitializeChecker("conversion_answers.ets", "");
    auto *checker = Checker();
    auto *relation = checker->Relation();
    auto *object = checker->GlobalObjectType();
    auto *integer = checker->GlobalIntType();
    auto *boolean = checker->GlobalBooleanType();

    for (int attempt = 0; attempt < 2; ++attempt) {
        EXPECT_EQ(relation->GetAssignmentResult(object, integer), checker::AssignmentResult::REJECTED);
        EXPECT_EQ(relation->GetAssignmentResult(object, checker->GlobalLongType()),
                  checker::AssignmentResult::REJECTED);
        EXPECT_EQ(relation->GetAssignmentResult(object, checker->GlobalBooleanBuiltinType()),
                  checker::AssignmentResult::REJECTED);
        EXPECT_FALSE(relation->IsAssignableTo(boolean, integer));
        EXPECT_TRUE(relation->IsAssignableTo(integer, checker->GlobalLongType()));
        auto *target =
            checker::CreateUnionType(checker, {checker->GlobalLongBuiltinType(), checker->GlobalDoubleBuiltinType()});
        EXPECT_EQ(relation->GetAssignmentResult(checker->GlobalIntBuiltinType(), target),
                  checker::AssignmentResult::AMBIGUOUS);
        EXPECT_EQ(relation->GetAssignmentResult(checker->GlobalIntType(), target),
                  checker::AssignmentResult::AMBIGUOUS);
        EXPECT_EQ(relation->GetAssignmentResult(checker->GlobalIntBuiltinType(), integer),
                  checker::AssignmentResult::ACCEPTED);
    }
    EXPECT_FALSE(checker->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, BoxingLookupsPreserveRelationAnswers)
{
    InitializeChecker("boxing_lookups.ets", "");
    auto *checker = Checker();
    auto *boolean = checker->GlobalBooleanType();
    auto *boxed = checker->GlobalBooleanBuiltinType();

    EXPECT_FALSE(checker->Relation()->IsAssignableTo(boxed, checker->GlobalIntBuiltinType()));
    for (int attempt = 0; attempt < 2; ++attempt) {
        EXPECT_EQ(checker->MaybeBoxInRelation(boolean), boxed);
        EXPECT_EQ(checker->MaybeUnboxInRelation(boxed), boolean);
        EXPECT_EQ(checker->MaybeBoxInRelation(boxed), boxed);
        EXPECT_EQ(checker->MaybeUnboxInRelation(boolean), boolean);
        EXPECT_EQ(checker->MaybeBoxInRelation(checker->GlobalObjectType()), nullptr);
        EXPECT_EQ(checker->MaybeUnboxInRelation(checker->GlobalObjectType()), nullptr);
        EXPECT_EQ(checker->MaybeBoxInRelation(nullptr), nullptr);
        EXPECT_EQ(checker->MaybeUnboxInRelation(nullptr), nullptr);
        EXPECT_FALSE(checker->IsAnyError());
        EXPECT_FALSE(checker->Relation()->IsAssignableTo(boxed, checker->GlobalIntBuiltinType()));
    }
    EXPECT_FALSE(checker->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, PrimitiveWideningAndBoxedCasts)
{
    InitializeChecker("primitive_conversions.ets", "");
    auto *checker = Checker();
    auto *relation = checker->Relation();
    std::array<checker::Type *, 8> types {checker->GlobalByteType(), checker->GlobalShortType(),
                                        checker->GlobalIntType(), checker->GlobalLongType(),
                                        checker->GlobalFloatType(), checker->GlobalDoubleType(),
                                        checker->GlobalCharType(), checker->GlobalBooleanType()};
    for (size_t source = 0; source < types.size(); ++source) {
        auto *boxed = checker->MaybeBoxType(types[source]);
        for (size_t target = 0; target < types.size(); ++target) {
            SCOPED_TRACE(::testing::Message() << "source " << source << ", target " << target);
            const bool widens = source < target && target < 6;
            // Numeric assertions do not request widening or character conversion.
            // Boolean/numeric reference assertions still have a runtime class check.
            const bool casts = source == target || source == 7 || target == 7;
            for (int attempt = 0; attempt < 2; ++attempt) {
                EXPECT_EQ(relation->IsSubtypeOf(types[source], types[target]), source == target);
                EXPECT_EQ(relation->IsAssignableTo(boxed, checker->MaybeBoxType(types[target])), source == target || widens);
                EXPECT_EQ(relation->GetCastResult(boxed, types[target]),
                          casts ? checker::TypeRelation::CastResult::ACCEPTED
                                : checker::TypeRelation::CastResult::REJECTED);
                for (int repeat = 0; repeat < 2; ++repeat) {

                    EXPECT_EQ(relation->IsAssignableTo(types[source], types[target]), source == target || widens);
                }
            }
        }
    }
    EXPECT_FALSE(checker->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, SubtypeJudgmentReturnsCompleteAnswers)
{
    InitializeChecker("subtype_judgment.ets", "class Parent {} class Child extends Parent {} class Other {}");
    auto *checker = Checker();
    auto *relation = checker->Relation();
    auto *parent = FindClassType(checker->Binder(), "Parent");
    auto *child = FindClassType(checker->Binder(), "Child");
    auto *other = FindClassType(checker->Binder(), "Other");
    auto *source = checker::CreateUnionType(checker, {child, other});
    auto *target = checker::CreateUnionType(checker, {parent, other});
    auto *parameter = Allocator()->New<checker::TypeParameter>(checker->Types());
    parameter->SetConstraintType(source);
    auto *optional = checker::CreateUnionType(checker, {parameter, checker->GlobalUndefinedType()});
    for (int attempt = 0; attempt < 2; ++attempt) {
        EXPECT_TRUE(relation->IsSubtypeOf(source, target));
        EXPECT_TRUE(relation->IsSubtypeOf(parameter, target));
        EXPECT_TRUE(relation->IsSubtypeOf(parameter, optional));
        EXPECT_FALSE(relation->IsSubtypeOf(parameter, parent));
        EXPECT_FALSE(relation->IsSubtypeOf(target, source));
        EXPECT_FALSE(relation->IsSubtypeOf(source, parent));
        EXPECT_TRUE(relation->IsSubtypeOf(child, parent));
        EXPECT_FALSE(relation->IsSubtypeOf(other, parent));
        EXPECT_FALSE(relation->IsSubtypeOf(nullptr, parent));
        EXPECT_FALSE(
            relation->IsSubtypeOf(static_cast<checker::Type *>(nullptr), static_cast<checker::Type *>(nullptr)));
    }
    EXPECT_FALSE(checker->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, CastErasureIsIndependentOfPossibleSuccess)
{
    InitializeChecker("cast_erasure.ets", R"(
        class ErasedBox<T> {}
        type PlainString = string;
        type LiteralString = "yes";
        type LiteralAlternatives = "yes" | "ok";
        type ErasedArgument = ErasedBox<string>;
        type ErasedArrow = (value: int) => string;
        type CheckedArray = FixedArray<string | undefined>;
        type ErasedArray = FixedArray<"yes">;
    )");
    auto *checker = Checker();
    auto *relation = checker->Relation();
    for (auto name : {"PlainString", "CheckedArray"}) {
        auto *target = FindTypeAlias(checker, name);
        EXPECT_TRUE(relation->IsSubtypeOf(checker::EffectiveTypeQuery(checker).GetInstanceofUpperBound(target),
                                          checker::CreateUnionType(checker, {target, checker->GlobalUndefinedType()})));
        EXPECT_EQ(relation->GetCastResult(checker->GlobalObjectType(), target),
                  checker::TypeRelation::CastResult::ACCEPTED);
    }
    for (auto name : {"LiteralString", "LiteralAlternatives", "ErasedArgument", "ErasedArrow", "ErasedArray"}) {
        auto *target = FindTypeAlias(checker, name);
        auto *erased = checker::EffectiveTypeQuery(checker).GetInstanceofUpperBound(target);
        EXPECT_TRUE(relation->IsSubtypeOf(target, erased));
        EXPECT_FALSE(relation->IsSubtypeOf(erased,
                                          checker::CreateUnionType(checker, {target, checker->GlobalUndefinedType()})));
        EXPECT_EQ(relation->GetCastResult(checker->GlobalObjectType(), target),
                  checker::TypeRelation::CastResult::ACCEPTED);
    }
    EXPECT_EQ(relation->GetCastResult(checker->GlobalBuiltinStringType(), checker->GlobalBigIntType()),
              checker::TypeRelation::CastResult::ACCEPTED);
    EXPECT_FALSE(checker->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, EffectiveTypesBroadenAndAreIdempotent)
{
    InitializeChecker("effective_types.ets", R"(
        class EffectiveInvariant<T> {}
        class EffectiveOut<out T> {}
        class EffectiveIn<in T> {}
        class EffectiveBound<out T extends Comparable<T>> {}
        class EffectiveSelf<out T extends EffectiveSelf<T>> {}
        class EffectiveChild extends EffectiveSelf<EffectiveChild> {}
        class EffectiveDependent<A, B extends A> {}
        class EffectiveReadonlyPayload { value: int = 0; }
        type InvariantCase = EffectiveInvariant<string>;
        type OutCase = EffectiveOut<string>;
        type InCase = EffectiveIn<string>;
        type BoundCase = EffectiveBound<Int>;
        type SelfCase = EffectiveSelf<EffectiveChild>;
        type DependentCase = EffectiveDependent<string, string>;
        type ValueArrayCase = ValueArray<int>;
        type PartialCase = Partial<EffectiveInvariant<string>>;
        type AwaitedCase = Awaited<Promise<string>>;
        type ArrowCase = (value: string) => string;
        type RestCase = (...values: FixedArray<string>) => string;
        type TupleRestCase = (...values: [string, int]) => string;
        type EmptyRestCase = (value?: string, ...values: []) => string;
        type LargeArrowCase = (p0: string, p1: string, p2: string, p3: string, p4: string, p5: string, p6: string, p7: string, p8: string, p9: string, p10: string, p11: string, p12: string, p13: string, p14: string, p15: string, p16: string) => string;
        type TupleCase = [string, int];
        type ArrayCase = FixedArray<"yes">;
        type NestedArrayCase = FixedArray<FixedArray<"yes">>;
        type ReadonlyCase = Readonly<EffectiveInvariant<string>>;
        type RequiredCase = Required<EffectiveInvariant<string>>;
        type RecursiveCase = FixedArray<RecursiveCase> | string;
        type RecursiveValueCase = FixedArray<RecursiveValueCase> | ValueArray<int>;
        type RecursiveReadonlyCase = FixedArray<RecursiveReadonlyCase> | Readonly<EffectiveReadonlyPayload>;
    )");
    auto *checker = Checker();
    auto *relation = checker->Relation();
    checker::EffectiveTypeQuery query(checker);
    for (auto name : {"InvariantCase", "OutCase", "InCase", "BoundCase", "ArrowCase", "RestCase", "TupleCase",
                      "ArrayCase", "NestedArrayCase", "ReadonlyCase", "RequiredCase", "RecursiveCase", "SelfCase",
                      "DependentCase", "ValueArrayCase", "PartialCase", "AwaitedCase",
                      "RecursiveValueCase", "RecursiveReadonlyCase", "TupleRestCase", "EmptyRestCase", "LargeArrowCase"}) {
        auto *source = FindTypeAlias(checker, name);
        auto *erased = query.GetInstanceofUpperBound(source);
        EXPECT_TRUE(relation->IsSubtypeOf(source, erased)) << name << ": " << checker::TypePrinter::ToString(source)
                                                          << " -> " << checker::TypePrinter::ToString(erased);
        EXPECT_TRUE(relation->IsSubtypeOf(query.GetInstanceofUpperBound(erased), erased)) << name;
        EXPECT_TRUE(relation->IsSubtypeOf(erased, query.GetInstanceofUpperBound(erased))) << name;
        EXPECT_EQ(query.GetInstanceofUpperBound(source), erased) << name;
    }
    EXPECT_FALSE(checker->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, ErasureDoesNotPublishAnUnfinishedDeclarationHeader)
{
    InitializeChecker("erasure_header.ets", "class ErasureHeader<T> {}");
    auto *checker = Checker();
    auto *source = FindClassType(checker->Binder(), "ErasureHeader")->AsObjectType();
    auto *pending = checker->CreateObjectType(source->GetDeclNode(), checker::ObjectFlags::CLASS);
    pending->SetVariable(source->Variable());
    checker::EffectiveTypeQuery query(checker);
    EXPECT_TRUE(query.GetInstanceofUpperBound(pending)->IsTypeError());
    ArenaVector<checker::Type *> parameters(Allocator()->Adapter());
    parameters.push_back(source->TypeArguments()[0]);
    pending->SetTypeArguments(std::move(parameters));
    pending->SetSuperType(checker->GlobalObjectType());
    pending->MarkHeaderResolved(checker::ObjectFlags::RESOLVED_HEADER);
    checker::CompleteObjectHeaderApplications(checker, pending);
    auto *erased = query.GetInstanceofUpperBound(pending);
    EXPECT_FALSE(erased->IsTypeError());
    EXPECT_TRUE(checker->Relation()->IsSubtypeOf(pending, erased));
    EXPECT_FALSE(checker->Relation()->IsSubtypeOf(erased,
                 checker::CreateUnionType(checker, {pending, checker->GlobalUndefinedType()})));
    EXPECT_FALSE(checker->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, CastJudgmentKeepsOutputsLocal)
{
    InitializeChecker("cast_outputs.ets", "");
    auto *checker = Checker();
    auto *relation = checker->Relation();
    auto *object = checker->GlobalObjectType();
    auto *integer = checker->GlobalIntBuiltinType();
    for (int repeat = 0; repeat < 2; ++repeat) {
        for (int attempt = 0; attempt < 2; ++attempt) {
            EXPECT_EQ(relation->GetCastResult(object, integer), checker::TypeRelation::CastResult::ACCEPTED);
            EXPECT_EQ(relation->GetCastResult(checker->GlobalBooleanType(), checker->GlobalIntType()),
                      checker::TypeRelation::CastResult::REJECTED);
            EXPECT_FALSE(checker->IsAnyError());
            EXPECT_EQ(relation->GetCastResult(checker->GlobalAnyType(), integer),
                      checker::TypeRelation::CastResult::ACCEPTED);
            EXPECT_FALSE(checker->IsAnyError());
        }
    }
    EXPECT_FALSE(checker->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, EnumAssertionsAdmitRuntimeChecksWithoutDiagnostics)
{
    InitializeChecker("enum_cast_probe.ets", R"(
        enum NumericCastProbe { A, B }
        enum StringCastProbe { A = "a", B = "b" }
    )");
    auto *checker = Checker();
    auto *relation = checker->Relation();
    auto *numeric = FindClassType(checker->Binder(), "NumericCastProbe");
    auto *string = FindClassType(checker->Binder(), "StringCastProbe");
    ASSERT_TRUE(numeric->IsNumericEnumType());
    ASSERT_TRUE(string->IsStringEnumType());

    for (int attempt = 0; attempt < 2; ++attempt) {
        EXPECT_EQ(relation->GetCastResult(numeric, numeric), checker::TypeRelation::CastResult::ACCEPTED);
        EXPECT_EQ(relation->GetCastResult(string, string), checker::TypeRelation::CastResult::ACCEPTED);
        EXPECT_EQ(relation->GetCastResult(numeric, checker->GlobalIntType()),
                  checker::TypeRelation::CastResult::ACCEPTED);
        EXPECT_EQ(relation->GetCastResult(checker->GlobalIntType(), numeric),
                  checker::TypeRelation::CastResult::ACCEPTED);
        EXPECT_EQ(relation->GetCastResult(numeric, checker->GlobalIntBuiltinType()),
                  checker::TypeRelation::CastResult::ACCEPTED);
        EXPECT_EQ(relation->GetCastResult(checker->GlobalIntBuiltinType(), numeric),
                  checker::TypeRelation::CastResult::ACCEPTED);
        EXPECT_EQ(relation->GetCastResult(string, checker->GlobalBuiltinStringType()),
                  checker::TypeRelation::CastResult::ACCEPTED);
        EXPECT_EQ(relation->GetCastResult(checker->GlobalBuiltinStringType(), string),
                  checker::TypeRelation::CastResult::ACCEPTED);
        EXPECT_FALSE(checker->IsAnyError());
    }
}

TEST_F(GlobalObjectTypeTest, EnumAssignmentRejectsUnsupportedUnionValueConversion)
{
    InitializeChecker("enum_assignment_plan.ets", "enum PlannedEnum { A }");
    auto *checker = Checker();
    auto *relation = checker->Relation();
    auto *source = FindClassType(checker->Binder(), "PlannedEnum");
    auto *target = checker->GlobalIntBuiltinType();
    auto *mixed = checker::CreateUnionType(checker, {source, checker->GlobalBooleanBuiltinType()});
    for (int attempt = 0; attempt < 2; ++attempt) {
        auto accepted = relation->GetAssignmentResult(source, target);
        EXPECT_EQ(accepted, checker::AssignmentResult::ACCEPTED);
        auto rejected = relation->GetAssignmentResult(mixed, target);
        EXPECT_EQ(rejected, checker::AssignmentResult::REJECTED);
        EXPECT_EQ(relation->GetAssignmentResult(source, checker->GlobalObjectType()),
                  checker::AssignmentResult::ACCEPTED);
        EXPECT_FALSE(checker->IsAnyError());
    }
}

TEST_F(GlobalObjectTypeTest, AmbiguousAssignmentHasNoDiagnosticSideEffects)
{
    InitializeChecker("ambiguous_assignment.ets", "");
    auto *checker = Checker();
    auto *relation = checker->Relation();
    auto *target =
        checker::CreateUnionType(checker, {checker->GlobalIntBuiltinType(), checker->GlobalLongBuiltinType()});
    for (int repeat = 0; repeat < 2; ++repeat) {

        for (int attempt = 0; attempt < 2; ++attempt) {
            EXPECT_EQ(relation->GetAssignmentResult(checker->GlobalShortType(), target),
                      checker::AssignmentResult::AMBIGUOUS);
            EXPECT_FALSE(relation->IsAssignableTo(checker->GlobalShortType(), target));
            EXPECT_EQ(relation->GetAssignmentResult(checker->GlobalIntType(), target),
                      checker::AssignmentResult::ACCEPTED);
            EXPECT_FALSE(checker->IsAnyError());
        }
    }
}

TEST_F(GlobalObjectTypeTest, AssignmentJudgmentHandlesUnionAndReadonlyInputs)
{
    InitializeChecker("assignment_judgment.ets", "");
    auto *checker = Checker();
    auto *relation = checker->Relation();
    auto *object = checker->GlobalObjectType();
    auto *integer = checker->GlobalIntBuiltinType();
    auto *mixed = checker::CreateUnionType(checker, {integer, checker->GlobalBooleanBuiltinType()});
    auto *parameter = Allocator()->New<checker::TypeParameter>(checker->Types());
    parameter->SetConstraintType(object);
    auto *readonly = checker->GetReadonlyType(parameter);
    for (int attempt = 0; attempt < 2; ++attempt) {
        EXPECT_TRUE(relation->IsAssignableTo(mixed, object));
        EXPECT_FALSE(relation->IsAssignableTo(mixed, integer));
        EXPECT_FALSE(relation->IsAssignableTo(mixed, checker->GlobalIntType()));
        EXPECT_TRUE(relation->IsAssignableTo(parameter, readonly));
        EXPECT_TRUE(relation->IsAssignableTo(readonly, object));
        EXPECT_FALSE(relation->IsAssignableTo(readonly, parameter));
    }
    EXPECT_FALSE(checker->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, TypeDeclNodeTest)
{
    // The DeclNode of GlobalObjectType will be modified accidentally
    // when we don't use explicit type declaration in for-statments (issue20054)
    // Test case added to check the DeclNode of GlobalObjectType
    std::stringstream src;
    src << "class A {\n"
        << "    testObj: Object = {};\n"
        << "    testBool: boolean = false;\n"
        << "    prop: int = 1;\n}\n"
        << "function main() {" << "     let arr = new A[10](new A)\n;" << "     for (let a of arr) {\n"
        << "         if (a.testBool) {\n"
        << "}\n}\n}" << std::endl;

    InitializeChecker("_.ets", src.str());
    auto *checker = Checker();
    auto *globalObjectType = checker->GlobalObjectType();
    [[maybe_unused]] auto *declNode = globalObjectType->Variable()->Declaration()->Node();
    ASSERT(declNode->IsClassDefinition());
}

TEST_F(GlobalObjectTypeTest, ObjectPartialGenTest)
{
    std::stringstream src;
    src << "class A<T> {\n"
        << "    constructor(obj: Object) {this.testObj = obj;}" << "    testObj: Object;\n}\n"
        << "let a = new A<int>({})\n;" << std::endl;

    InitializeChecker("_.ets", src.str());
    auto checker = Checker();
    ASSERT(checker);
    auto *globalObjectType = checker->GlobalObjectType();
    [[maybe_unused]] auto *declNode = globalObjectType->Variable()->Declaration()->Node();
    ASSERT(declNode->IsClassDefinition());
}

TEST_F(GlobalObjectTypeTest, ArrayContainGlobalObject)
{
    // The Array which contains GlobalObject, its type is cached in the checker's ArrayTypes map
    // We should ensure that it is not polluted by certain modifiers, such as "TypeFlag::READONLY"
    std::stringstream src;
    src << "class A<K> {\n"
        << "    private readonly prop: number;\n"
        << "    constructor() {\n"
        << "        this.prop = 0.0;}\n"
        << "    constructor(a: FixedArray<K>) {\n"
        << "        this.prop = 1.0;}\n}" << "class B<K> {\n"
        << "    private readonly prop: number;\n"
        << "    constructor() {\n"
        << "        this.prop = 0.0;}\n"
        << "    constructor(a: readonly FixedArray<K>) {\n"
        << "        this.prop = 1.0;}\n}" << "let a = new A<Object>();\n let b = new B<Object>();";

    InitializeChecker("_.ets", src.str());
    auto checker = Checker();
    ASSERT(checker);
    auto *globalObjectType = checker->GlobalObjectType();
    [[maybe_unused]] auto arrayType = checker->CreateArrayType(globalObjectType, false);
}

TEST_F(GlobalObjectTypeTest, InstalledCheckerDoesNotDependOnPhase)
{
    util::DiagnosticEngine diagnostics;
    checker::Checker laterChecker(Allocator(), diagnostics);
    checker::Checker otherChecker(Allocator(), diagnostics);
    public_lib::Context first;
    public_lib::Context second;
    compiler::PhaseManager firstPhases(&first);
    compiler::PhaseManager secondPhases(&second);
    first.phaseManager = &firstPhases;
    second.phaseManager = &secondPhases;
    first.SetChecker(Checker());
    first.SetChecker(&laterChecker);
    second.SetChecker(&otherChecker);
    EXPECT_EQ(first.GetChecker(), &laterChecker);
    EXPECT_EQ(second.GetChecker(), &otherChecker);

    ASSERT_NE(firstPhases.NextPhase(), nullptr);
    firstPhases.Reset();
    EXPECT_EQ(firstPhases.CurrentPhase(), nullptr);
    EXPECT_EQ(secondPhases.CurrentPhase(), nullptr);
    EXPECT_EQ(first.GetChecker(), &laterChecker);
    EXPECT_EQ(second.GetChecker(), &otherChecker);
}

TEST_F(GlobalObjectTypeTest, ProgramDependenciesSurviveSchedulerReset)
{
    InitializeChecker("_.ets", "class A {}\n");
    auto *program = Program();
    auto *binder = program->Binder();
    auto *phases = binder->GetContext()->phaseManager;
    phases->Reset();
    EXPECT_EQ(program->Binder(), binder);
    EXPECT_EQ(std::as_const(*program).Binder(), binder);
}

TEST_F(GlobalObjectTypeTest, ArrayAssemblyWithoutActivePhase)
{
    auto *element = Checker()->GlobalIntType();
    checker::ArrayType array(Checker()->Types(), element, true);
    std::stringstream assembly;
    assembly << checker::RuntimeTypeQuery(array.Domain()).Get(&array).name;
    EXPECT_EQ(assembly.str(), "i32[]");
}

TEST_F(GlobalObjectTypeTest, TypeStorageOutlivesCheckingOperation)
{
    checker::GlobalTypeContext types(Allocator());
    checker::ArrayType *array = nullptr;
    {
        util::DiagnosticEngine diagnostics;
        checker::Checker operation(types, diagnostics);
        auto *element = operation.GlobalIntType();
        auto [created, inserted] = types.InternArray(element, true);
        ASSERT_TRUE(inserted);
        array = created;
    }
    auto *element = types.GlobalTypes()->GlobalIntType();
    auto [reused, inserted] = types.InternArray(element, true);
    EXPECT_FALSE(inserted);
    EXPECT_EQ(reused, array);
    std::stringstream assembly;
    assembly << checker::RuntimeTypeQuery(array->Domain()).Get(array).name;
    EXPECT_EQ(assembly.str(), "i32[]");
}

TEST_F(GlobalObjectTypeTest, PreparedTypesNeedOnlySemanticValues)
{
    auto *allocator = Allocator();
    checker::GlobalTypeContext types(allocator);
    auto *element = types.GlobalTypes()->GlobalIntType();
    auto *info = allocator->New<checker::SignatureInfo>(types);
    auto *source = allocator->New<checker::Signature>(info, element, nullptr,
                                                       checker::SignatureFlags::NEED_RETURN_TYPE);

    checker::ObjectType functionClass(types, allocator, "Function0", "prepared.Function", nullptr,
                                      checker::ObjectFlags::NO_OPTS);
    types.GlobalTypes()->SetIfAbsent(checker::GlobalTypeId::FUNCTION0_CLASS, &functionClass);
    checker::ArrowType function(types, source);
    EXPECT_EQ(function.ArrowSignature()->ReturnType(), element);
    EXPECT_FALSE(function.ArrowSignature()->HasSignatureFlag(checker::SignatureFlags::NEED_RETURN_TYPE));
    EXPECT_TRUE(source->HasSignatureFlag(checker::SignatureFlags::NEED_RETURN_TYPE));
    std::stringstream functionAssembly;
    functionAssembly << checker::RuntimeTypeQuery(types).Get(&function).name;
    EXPECT_EQ(functionAssembly.str(), "prepared.Function");

    checker::ObjectType wrapper(types, allocator, util::StringView("Tuple"), util::StringView("prepared.Tuple"),
                                nullptr, checker::ObjectFlags::NO_OPTS);
    ArenaVector<checker::Type *> elements(allocator->Adapter());
    elements.push_back(element);
    checker::TupleType tuple(types, std::move(elements), &wrapper);
    EXPECT_EQ(tuple.GetTypeAtIndex(0), element);
    EXPECT_EQ(tuple.GetWrapperType(), &wrapper);
    std::stringstream tupleAssembly;
    tupleAssembly << checker::RuntimeTypeQuery(types).Get(&tuple).name;
    EXPECT_EQ(tupleAssembly.str(), "prepared.Tuple");

    checker::TypeAliasType alias(types, allocator, util::StringView("Alias"), nullptr);
    alias.SetTargetType(element);
    EXPECT_EQ(alias.GetTargetType(), element);
}

TEST_F(GlobalObjectTypeTest, TypeViewsKeepIndependentInterners)
{
    checker::GlobalTypeContext first(Allocator());
    checker::GlobalTypeContext second(Allocator());
    auto *element = first.GlobalTypes()->GlobalIntType();
    auto [firstArray, firstInserted] = first.InternArray(element, true);
    auto *secondElement = second.GlobalTypes()->GlobalIntType();
    auto [secondArray, secondInserted] = second.InternArray(secondElement, true);
    EXPECT_TRUE(firstInserted);
    EXPECT_TRUE(secondInserted);
    EXPECT_NE(firstArray, secondArray);
    first.ClearArrayInterning();
    auto [stillSecond, inserted] = second.InternArray(secondElement, true);
    EXPECT_FALSE(inserted);
    EXPECT_EQ(stillSecond, secondArray);
}

TEST_F(GlobalObjectTypeTest, QueryStorageBelongsToInputView)
{
    InitializeChecker("_.ets", "class A {}\n");
    checker::GlobalTypeContext first(Allocator());
    checker::GlobalTypeContext second(Allocator());
    auto *object = Allocator()->New<checker::ObjectType>(
        first, Allocator(), "A", "A", nullptr, checker::ObjectFlags::CLASS);
    util::DiagnosticEngine diagnostics;
    {
        checker::Checker producer(first, diagnostics);
        producer.Types().CacheObjectInstantiation(object, "retained", object);
    }
    checker::Checker consumer(first, diagnostics);
    checker::Checker otherView(second, diagnostics);
    auto *other =
        Allocator()->New<checker::ObjectType>(second, Allocator(), "A", "A", nullptr, checker::ObjectFlags::CLASS);
    EXPECT_EQ(consumer.Types().FindObjectInstantiation(object, "retained"), object);
    EXPECT_EQ(otherView.Types().FindObjectInstantiation(other, "retained"), nullptr);
    EXPECT_DEATH(otherView.Types().FindObjectInstantiation(object, "retained"), "different storage domains");
    EXPECT_DEATH(consumer.Types().CacheObjectInstantiation(object, "foreign", other), "different storage domains");
}

TEST_F(GlobalObjectTypeTest, SharedTypeViewHasIndependentCheckingRoots)
{
    static_assert(!std::is_move_constructible_v<checker::TypeCheckRootContext>);
    static_assert(!std::is_copy_constructible_v<checker::TypeCheckRootContext>);
    checker::GlobalTypeContext types(Allocator());
    util::DiagnosticEngine diagnostics;
    checker::Checker first(types, diagnostics);
    checker::Checker second(types, diagnostics);
    EXPECT_EQ(first.GlobalIntType(), second.GlobalIntType());
    EXPECT_NE(first.Relation(), second.Relation());
    first.Analyzer().State().EndPath();
    EXPECT_TRUE(second.Analyzer().State().HasNormalContinuation());
    {
        checker::FlowScope nested(first.Analyzer());
        EXPECT_TRUE(first.Analyzer().State().HasNormalContinuation());
        first.Analyzer().State().EndPath();
        EXPECT_TRUE(second.Analyzer().State().HasNormalContinuation());
    }
    EXPECT_FALSE(first.Analyzer().State().HasNormalContinuation());
    checker::TypeStackElement firstEntry(&first, &first, std::nullopt, lexer::SourcePosition {}, true);
    ASSERT_FALSE(firstEntry.HasTypeError());
    firstEntry.SetElementType(first.GlobalIntType());
    checker::TypeStackElement secondEntry(&second, &first, std::nullopt, lexer::SourcePosition {}, true);
    ASSERT_FALSE(secondEntry.HasTypeError());
    EXPECT_EQ(secondEntry.GetElementType(), nullptr);
    EXPECT_EQ(firstEntry.GetElementType(), first.GlobalIntType());
    first.ConstraintCheckScopesCount() = 1;
    EXPECT_EQ(second.ConstraintCheckScopesCount(), 0U);
}

TEST_F(GlobalObjectTypeTest, ContextReleasesOwnedCheckingRoots)
{
    util::DiagnosticEngine diagnostics;
    public_lib::Context compilation;
    compilation.allocator = Allocator();
    compilation.diagnosticEngine = &diagnostics;
    auto *operation = compilation.CreateChecker();
    compilation.SetChecker(operation);
    EXPECT_FALSE(operation->Relation()->IsIdenticalTo(operation->GlobalIntType(), operation->GlobalBooleanType()));
    auto freedBefore = EHeap::FreedSize();
    compilation.ClearChecker();
    // The root's arena-backed cache must run its destructor before heap release.
    EXPECT_GT(EHeap::FreedSize(), freedBefore);
    compilation.ClearChecker();
    auto *nextOperation = compilation.CreateChecker();
    EXPECT_FALSE(nextOperation->Relation()->IsIdenticalTo(nextOperation->GlobalIntType(), nextOperation->GlobalBooleanType()));
}

TEST_F(GlobalObjectTypeTest, ExplicitDeclarationQueryNeedsNoRetainedRelation)
{
    InitializeChecker("_.ets", "class A { value: int = 1; }\n");
    auto *source = FindClassType(Checker()->Binder(), "A")->AsObjectType();
    checker::ObjectType representation(Checker()->Types(), Allocator(), source->Name(),
                                       checker::RuntimeTypeQuery(source->Domain()).Get(source).name,
                                       source->GetDeclNode(), source->GetObjectFlags());
    ASSERT_FALSE(checker::ObjectMemberQuery(Checker()).IsComplete(&representation));
    checker::ResolveMembers(Checker(), &representation);
    ASSERT_TRUE(checker::ObjectMemberQuery(Checker()).IsComplete(&representation));
    auto *field = representation.GetOwnProperty<checker::PropertyType::INSTANCE_FIELD>(Checker(), util::StringView("value"));
    ASSERT_NE(field, nullptr);
    EXPECT_TRUE(field->TsType()->IsIntType());
}

TEST_F(GlobalObjectTypeTest, LazyObjectConstructionNeedsOnlyStorage)
{
    InitializeChecker("_.ets", "class A { value: int = 1; }\n");
    auto *source = FindClassType(Checker()->Binder(), "A")->AsObjectType();
    auto &types = Checker()->Types();
    util::DiagnosticEngine diagnostics;
    auto *representation = Allocator()->New<checker::ObjectType>(
        Checker()->Types(), Allocator(), source->Name(), checker::RuntimeTypeQuery(source->Domain()).Get(source).name,
        source->GetDeclNode(), source->GetObjectFlags());
    checker::Checker consumer(types, diagnostics);
    consumer.Initialize(Checker()->Binder());
    ASSERT_FALSE(checker::ObjectMemberQuery(&consumer).IsComplete(representation));
    auto *field = representation->GetOwnProperty<checker::PropertyType::INSTANCE_FIELD>(
        &consumer, util::StringView("value"));
    ASSERT_NE(field, nullptr);
    EXPECT_TRUE(field->TsType()->IsIntType());
    EXPECT_TRUE(checker::ObjectMemberQuery(&consumer).IsComplete(representation));
}

TEST_F(GlobalObjectTypeTest, ArrowConstructionUsesExplicitCheckingOperation)
{
    InitializeChecker("_.ets", "class A {}\n");
    checker::GlobalTypeContext types(Allocator());
    util::DiagnosticEngine diagnostics;
    checker::Checker operation(types, diagnostics);
    // Binding may come from a driver with a different phase-selected checker.
    // A semantic operation must use its explicit storage, not that selection.
    operation.Initialize(Checker()->Binder());
    auto *info = Allocator()->New<checker::SignatureInfo>(types);
    auto *signature = Allocator()->New<checker::Signature>(info, operation.GlobalIntType());
    auto *arrow = operation.CreateArrowType(signature);
    ASSERT_NE(arrow, nullptr);
    EXPECT_EQ(arrow->ArrowSignature()->ReturnType(), operation.GlobalIntType());
    EXPECT_EQ(&arrow->Domain(), &types);
    EXPECT_DEATH(Checker()->CreateArrowType(signature), "different storage domains");
}

TEST_F(GlobalObjectTypeTest, SelectedOverloadDoesNotReplaceBinding)
{
    bool checked = false;
    InitializeChecker("_.ets", R"(
        class OverloadBindingProbe {
            f(value: int): int { return value; }
            f(value: string): string { return value; }
        }
        function main() { new OverloadBindingProbe().f("selected"); }
    )", [&](public_lib::Context *context) {
        context->parserProgram->Ast()->IterateRecursively([&](ir::AstNode *node) {
            if (!node->IsCallExpression() || !node->AsCallExpression()->Callee()->IsMemberExpression()) {
                return;
            }
            auto *call = node->AsCallExpression();
            auto *id = call->Callee()->AsMemberExpression()->Property()->AsIdentifier();
            if (!id->Name().Is("f")) {
                return;
            }
            EXPECT_EQ(id->Variable()->TsType(), call->Callee()->TsType());
            EXPECT_EQ(compiler::DeclarationFromIdentifier(id), call->Signature()->Function()->Parent()->Parent());
            checked = true;
        });
    });
    EXPECT_TRUE(checked);
}

TEST_F(GlobalObjectTypeTest, RecheckRetainsOverridesForUnchangedPrograms)
{
    InitializeChecker("override_lifetime.ets", R"(
        interface Consumer<T> { consume(value: T): string; }
        class StringConsumer implements Consumer<string> {
            consume(value: string): string { return value; }
        }
    )");
    auto *checker = Checker();
    auto *owner = FindClassType(checker->Binder(), "StringConsumer")->AsObjectType();
    auto *derived = owner->InstanceMethods(checker).at("consume")->TsType()->AsMethodType()->CallSignatures()[0];
    auto *base = owner->Interfaces()[0]->InstanceMethods(checker).at("consume")
                     ->TsType()->AsMethodType()->CallSignatures()[0];
    auto *program = checker->Binder()->Program();
    ASSERT_NE(program, nullptr);
    ASSERT_EQ(derived->Function()->Program(), program);
    EXPECT_TRUE(checker->Overrides(derived->Function(), base->Function()));
    program->SetProgramModified(false);
    checker->ResetForRecheck();
    EXPECT_TRUE(checker->Overrides(derived->Function(), base->Function()));
    program->SetProgramModified(true);
    checker->ResetForRecheck();
    EXPECT_FALSE(checker->Overrides(derived->Function(), base->Function()));
    EXPECT_FALSE(checker->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, ProgramRecheckKeepsOneCheckingOwner)
{
    InitializeChecker("_.ets", "class A { value: int = 1; }\n", [](public_lib::Context *context) {
        auto *checker = context->GetChecker();
        auto *integer = checker->GlobalIntType();
        auto *program = context->parserProgram;
        for (size_t i = 0; i < 3U; ++i) {
            program->SetProgramModified(true);
            ASSERT_TRUE(compiler::Recheck(context->phaseManager, program->Binder(), checker, program->Ast()));
            EXPECT_EQ(context->GetChecker(), checker);
            EXPECT_EQ(checker->GlobalIntType(), integer);
            EXPECT_FALSE(checker->IsAnyError());
        }
    });
}

TEST_F(GlobalObjectTypeTest, ProgramRecheckResolvesMovedLoopJumps)
{
    InitializeChecker("jump_recheck.ets", R"(
        function run(values: int[]): void {
            for (const value of values) {
                if (value == 0) { continue; }
                break;
            }
            for (const value of values) {}
        }
    )", [](public_lib::Context *context) {
        auto *program = context->parserProgram;
        std::vector<ir::ForOfStatement *> loops;
        program->Ast()->IterateRecursively([&](ir::AstNode *node) {
            if (node->IsForOfStatement()) {
                loops.push_back(node->AsForOfStatement());
            }
        });
        ASSERT_EQ(loops.size(), 2U);
        auto *movedBody = loops[0]->Body();
        auto *continued = movedBody->FindChild([](ir::AstNode *node) { return node->IsContinueStatement(); });
        auto *broken = movedBody->FindChild([](ir::AstNode *node) { return node->IsBreakStatement(); });
        ASSERT_NE(continued, nullptr);
        ASSERT_NE(broken, nullptr);
        EXPECT_EQ(continued->AsContinueStatement()->Target(), loops[0]);
        EXPECT_EQ(broken->AsBreakStatement()->Target(), loops[0]);

        loops[0]->SetBody(loops[1]->Body());
        loops[1]->SetBody(movedBody);
        EXPECT_EQ(continued->AsContinueStatement()->Target(), loops[1]);
        EXPECT_EQ(broken->AsBreakStatement()->Target(), loops[1]);
        program->SetProgramModified(true);
        auto *checker = context->GetChecker();
        ASSERT_TRUE(compiler::Recheck(context->phaseManager, program->Binder(), checker, program->Ast()));
        EXPECT_EQ(continued->AsContinueStatement()->Target(), loops[1]);
        EXPECT_EQ(broken->AsBreakStatement()->Target(), loops[1]);
        EXPECT_FALSE(checker->IsAnyError());
    });
}

TEST_F(GlobalObjectTypeTest, RecheckResolvesOpaqueNominalInput)
{
    bool checked = false;
    InitializeChecker("_.ets", R"(
        class OpaqueItem { value: int = 1; }
        function makeOpaqueItem(): OpaqueItem { return { value: 1 }; }
    )",
                      [&](public_lib::Context *context) {
                          auto *checker = context->GetChecker();
                          auto *program = context->parserProgram;
                          auto *before = FindClassType(program->Binder(), "OpaqueItem")->AsObjectType();
                          auto *input = before;
                          auto *oldBinding = input->Variable();
                          auto *annotation = checker->Allocator()->New<ir::OpaqueTypeNode>(input, checker->Allocator());
                          ir::ScriptFunction *function = nullptr;
                          program->Ast()->IterateRecursively([&](ir::AstNode *node) {
                              if (node->IsScriptFunction() && node->AsScriptFunction()->Id() != nullptr &&
                                  node->AsScriptFunction()->Id()->Name().Is("makeOpaqueItem")) {
                                  function = node->AsScriptFunction();
                              }
                          });
                          ASSERT_NE(function, nullptr);
                          function->SetReturnTypeAnnotation(annotation);
                          annotation->SetParent(function);
                          for (size_t i = 0; i < 3U; ++i) {
                              program->SetProgramModified(true);
                              ASSERT_TRUE(
                                  compiler::Recheck(context->phaseManager, program->Binder(), checker, program->Ast()));
                              auto *current = FindClassType(program->Binder(), "OpaqueItem");
                              EXPECT_EQ(annotation->TsType(), current);
                              EXPECT_EQ(function->Signature()->ReturnType(), current);
                              EXPECT_NE(current, input);
                              EXPECT_EQ(input->Variable(), oldBinding);
                              EXPECT_FALSE(checker->IsAnyError());
                          }
                          checked = true;
                      });
    EXPECT_TRUE(checked);
}

TEST_F(GlobalObjectTypeTest, RecheckResolvesCompoundOpaqueInputs)
{
    bool checked = false;
    InitializeChecker(
        "_.ets", R"(
        class OpaqueValue { value: int = 1; }
        class OpaqueBox<T> { value: T | undefined = undefined; }
        interface OpaqueRecord { value: OpaqueValue }
        function opaqueInputArray(x: OpaqueValue[]): OpaqueValue[] { return x; }
        function opaqueInputUnion(x: OpaqueValue | undefined): OpaqueValue | undefined { return x; }
        function opaqueInputTuple(x: [OpaqueValue, OpaqueValue]): [OpaqueValue, OpaqueValue] { return x; }
        function opaqueInputBox(x: OpaqueBox<OpaqueValue>): OpaqueBox<OpaqueValue> { return x; }
        function opaqueInputGeneric<T>(x: T): T { return x; }
        function opaqueInputReadonly(x: Readonly<OpaqueBox<OpaqueValue>>): Readonly<OpaqueBox<OpaqueValue>> { return x; }
        function opaqueInputRequired(x: Required<OpaqueBox<OpaqueValue>>): Required<OpaqueBox<OpaqueValue>> { return x; }
        function opaqueInputArrow(x: (p: OpaqueValue) => OpaqueValue): (p: OpaqueValue) => OpaqueValue { return x; }
        function opaqueInputPartial(x: Partial<OpaqueRecord>): Partial<OpaqueRecord> { return x; }
        function opaqueInputGenericPartial(x: Partial<OpaqueBox<OpaqueValue>>): Partial<OpaqueBox<OpaqueValue>> { return x; }
    )",
        [&](public_lib::Context *context) {
            auto *checker = context->GetChecker();
            auto *program = context->parserProgram;
            std::vector<ir::ScriptFunction *> functions;
            program->Ast()->IterateRecursively([&](ir::AstNode *node) {
                if (node->IsScriptFunction() && node->AsScriptFunction()->Id() != nullptr &&
                    node->AsScriptFunction()->Id()->Name().StartsWith("opaqueInput")) {
                    functions.push_back(node->AsScriptFunction());
                }
            });
            ASSERT_EQ(functions.size(), 10U);
            for (auto *function : functions) {
                auto *input = function->Signature()->ReturnType();
                auto *annotation = checker->Allocator()->New<ir::OpaqueTypeNode>(input, checker->Allocator());
                function->SetReturnTypeAnnotation(annotation);
                annotation->SetParent(function);
            }
            for (size_t i = 0; i < 3U; ++i) {
                program->SetProgramModified(true);
                ASSERT_TRUE(compiler::Recheck(context->phaseManager, program->Binder(), checker, program->Ast()));
                for (auto *function : functions) {
                    auto *signature = function->Signature();
                    EXPECT_TRUE(
                        checker->Relation()->IsIdenticalTo(signature->ReturnType(), signature->Params()[0]->TsType()))
                        << function->Id()->Name().Utf8();
                }
                EXPECT_FALSE(checker->IsAnyError());
            }
            checked = true;
        });
    EXPECT_TRUE(checked);
}

TEST_F(GlobalObjectTypeTest, RecheckDoesNotRetypeDetachedOrNestedReturns)
{
    bool checked = false;
    InitializeChecker(
        "_.ets", R"(
        function inferenceSource() { return 1; }
        function inferenceReplacement() {
            const nested = () => false;
            return "updated";
        }
    )",
        [&](public_lib::Context *context) {
            auto *checker = context->GetChecker();
            auto *program = context->parserProgram;
            ir::ScriptFunction *source = nullptr;
            ir::ScriptFunction *replacement = nullptr;
            program->Ast()->IterateRecursively([&](ir::AstNode *node) {
                if (!node->IsScriptFunction() || node->AsScriptFunction()->Id() == nullptr) {
                    return;
                }
                auto *function = node->AsScriptFunction();
                if (function->Id()->Name().Is("inferenceSource")) {
                    source = function;
                } else if (function->Id()->Name().Is("inferenceReplacement")) {
                    replacement = function;
                }
            });
            ASSERT_NE(source, nullptr);
            ASSERT_NE(replacement, nullptr);
            ir::ReturnStatement *detached = nullptr;
            source->Body()->IterateRecursively([&](ir::AstNode *node) {
                if (node->IsReturnStatement()) {
                    detached = node->AsReturnStatement();
                }
            });
            ASSERT_NE(detached, nullptr);
            auto *oldType = detached->ReturnType();
            ASSERT_NE(oldType, nullptr);
            source->SetBody(replacement->Body()->Clone(checker->Allocator(), source));
            for (size_t i = 0; i < 3U; ++i) {
                program->SetProgramModified(true);
                ASSERT_TRUE(compiler::Recheck(context->phaseManager, program->Binder(), checker, program->Ast()));
                EXPECT_EQ(detached->ReturnType(), oldType);
                EXPECT_TRUE(source->Signature()->ReturnType()->IsStringType());
                size_t nestedReturns = 0;
                source->Body()->IterateRecursively([&](ir::AstNode *node) {
                    if (node->IsReturnStatement() && util::Helpers::GetContainingFunction(node) != source) {
                        EXPECT_EQ(node->AsReturnStatement()->ReturnType(),
                                  util::Helpers::GetContainingFunction(node)->Signature()->ReturnType());
                        ++nestedReturns;
                    }
                });
                EXPECT_EQ(nestedReturns, 1U);
                EXPECT_FALSE(checker->IsAnyError());
            }
            checked = true;
        });
    EXPECT_TRUE(checked);
}

TEST_F(GlobalObjectTypeTest, PropertySpecializationDoesNotRebindSharedTypes)
{
    bool checked = false;
    InitializeChecker("_.ets", R"(
        class PropertySpecializationProbe<T> {
            value: int | string = 1;
            getValue(): int | string { return this.value; }
            echo(x: T): T { return x; }
        }
    )",
                      [&](public_lib::Context *context) {
                          auto *checker = context->GetChecker();
                          auto *base = FindClassType(checker->Binder(), "PropertySpecializationProbe")->AsObjectType();
                          varbinder::LocalVariable *field = base->InstanceFields(checker).at("value");
                          varbinder::LocalVariable *method = base->InstanceMethods(checker).at("getValue");
                          varbinder::LocalVariable *genericMethod = base->InstanceMethods(checker).at("echo");
                          auto *fieldType = field->TsType();
                          auto *methodType = method->TsType();
                          auto *fieldBinding = fieldType->Variable();
                          auto *methodBinding = methodType->Variable();
                          auto *genericBinding = genericMethod->TsType()->Variable();
                          ArenaVector<checker::Type *> arguments {Allocator()->Adapter()};
                          arguments.push_back(checker->GlobalBuiltinStringType());
                          auto *specialized = base->SubstituteArguments(checker->Relation(), arguments);
                          varbinder::LocalVariable *specializedField = specialized->InstanceFields(checker).at("value");
                          varbinder::LocalVariable *specializedMethod = specialized->InstanceMethods(checker).at("getValue");
                          varbinder::LocalVariable *specializedGeneric = specialized->InstanceMethods(checker).at("echo");

                          EXPECT_NE(specializedField, field);
                          EXPECT_NE(specializedMethod, method);
                          EXPECT_EQ(fieldType->Variable(), fieldBinding);
                          EXPECT_EQ(methodType->Variable(), methodBinding);
                          EXPECT_EQ(specializedGeneric->TsType()->Variable(), genericBinding);
                          auto *signature = specializedGeneric->TsType()->AsMethodType()->CallSignatures()[0];
                          EXPECT_EQ(signature->Params()[0]->TsType(), checker->GlobalBuiltinStringType());
                          EXPECT_EQ(signature->ReturnType(), checker->GlobalBuiltinStringType());
                          checked = true;
                      });
    EXPECT_TRUE(checked);
}

TEST_F(GlobalObjectTypeTest, OrdinaryPreludeClassesDoNotOccupyGlobalSlots)
{
    bool checked = false;
    InitializeChecker("ordinary_prelude.ets", R"(
        function makeDate(): Date { return new Date(0 as long); }
        function readArray(values: ReadonlyArray<int>): int { return values[0]; }
    )",
                      [&](public_lib::Context *context) {
                          auto *checker = context->GetChecker();
                          auto *globals = checker->GetGlobalTypesHolder();
                          EXPECT_FALSE(globals->NameToId("std.core.Date").has_value());
                          auto *date = checker->Binder()->TopScope()->Bindings().at("Date");
                          EXPECT_FALSE(date->HasFlag(varbinder::VariableFlags::BUILTIN_TYPE));
                          ASSERT_NE(date->TsType(), nullptr);
                          EXPECT_TRUE(date->TsType()->IsObjectType());
                          auto *readonlyArray = checker->Binder()->TopScope()->Bindings().at("ReadonlyArray");
                          ASSERT_NE(readonlyArray->TsType(), nullptr);
                          EXPECT_TRUE(readonlyArray->TsType()->IsReadonlyArrayType());
                          checked = true;
                      });
    EXPECT_TRUE(checked);
}

TEST_F(GlobalObjectTypeTest, DeclarationQueryRejectsAmbientInitializerWithoutCheckingIt)
{
    bool queried = false;
    InitializeChecker("_.d.ets", "class AmbientQuery { field: int = 1; }", {}, [&](public_lib::Context *context) {
        auto *checker = context->GetChecker();
        checker->Initialize(context->parserProgram->Binder());
        checker->InitializeBuiltins(checker->Binder());
        auto *declaration = context->parserProgram->Ast()->FindChild([](ir::AstNode *node) {
                              return node->IsClassDefinition() &&
                                     node->AsClassDefinition()->Ident()->Name().Is("AmbientQuery");
                          });
                          ASSERT_NE(declaration, nullptr);
                          auto *type = checker->BuildBasicClassProperties(declaration->AsClassDefinition())->AsObjectType();
        auto *field = type->InstanceFields(checker).at("field")->Declaration()->Node()->AsClassProperty();
        EXPECT_FALSE(type->GetDeclNode()->AsClassDefinition()->IsClassDefinitionChecked());
        EXPECT_EQ(field->TsType(), nullptr);
        EXPECT_EQ(field->Value()->TsType(), nullptr);
        ASSERT_TRUE(checker->IsAnyError());
        EXPECT_EQ(GetAnyError().GetId(), 125125U);
        queried = true;
    });
    EXPECT_TRUE(queried);
}

TEST_F(GlobalObjectTypeTest, MemberSpecializationLeavesBodiesUnchecked)
{
    ir::ClassDefinition *declaration = nullptr;
    ir::ScriptFunction *method = nullptr;
    ir::ClassProperty *label = nullptr;
    bool queried = false;
    bool checked = false;
    InitializeChecker(
        "_.ets", R"(
        class MemberQueryProbe<T> {
            value: T;
            label: string = "label";
            constructor(value: T) { this.value = value; }
            echo(value: T): T { return value; }
            inferred() { return this.value; }
        }
    )",
        [&](public_lib::Context *) {
            ASSERT_TRUE(queried);
            EXPECT_TRUE(declaration->IsClassDefinitionChecked());
            EXPECT_TRUE(method->WasChecked());
            ASSERT_NE(label, nullptr);
            EXPECT_NE(label->TsType(), nullptr);
            EXPECT_NE(label->Value()->TsType(), nullptr);
            checked = true;
        },
        [&](public_lib::Context *context) {
            auto *checker = context->GetChecker();
            checker->Initialize(context->parserProgram->Binder());
            checker->InitializeBuiltins(checker->Binder());
            auto *node = context->parserProgram->Ast()->FindChild([](ir::AstNode *candidate) {
                return candidate->IsClassDefinition() &&
                       candidate->AsClassDefinition()->Ident()->Name() == "MemberQueryProbe";
            });
            ASSERT_NE(node, nullptr);
            declaration = node->AsClassDefinition();
            auto *function = declaration->FindChild([](ir::AstNode *candidate) {
                return candidate->IsScriptFunction() && candidate->AsScriptFunction()->Id()->Name() == "echo";
            });
            ASSERT_NE(function, nullptr);
            method = function->AsScriptFunction();
            ASSERT_FALSE(declaration->IsClassDefinitionChecked());
            ASSERT_FALSE(method->WasChecked());
            auto *base = checker->BuildBasicClassProperties(declaration)->AsObjectType();
            ArenaVector<checker::Type *> arguments {Allocator()->Adapter()};
            arguments.push_back(checker->GlobalBuiltinStringType());
            auto *specialized = base->SubstituteArguments(checker->Relation(), arguments);
            varbinder::LocalVariable *field = specialized->InstanceFields(checker).at("value");
            label = base->InstanceFields(checker).at("label")->Declaration()->Node()->AsClassProperty();
            EXPECT_EQ(label->TsType(), nullptr);
            EXPECT_EQ(label->Value()->TsType(), nullptr);
            varbinder::LocalVariable *echo = specialized->InstanceMethods(checker).at("echo");
            auto *signature = echo->TsType()->AsMethodType()->CallSignatures()[0];
            EXPECT_EQ(field->TsType(), checker->GlobalBuiltinStringType());
            EXPECT_EQ(signature->Params()[0]->TsType(), checker->GlobalBuiltinStringType());
            EXPECT_EQ(signature->ReturnType(), checker->GlobalBuiltinStringType());
            auto *inferred = specialized->InstanceMethods(checker).at("inferred")->TsType()->AsMethodType();
            auto *header = inferred->CallSignatures()[0];
            EXPECT_TRUE(header->HasSignatureFlag(checker::SignatureFlags::NEED_RETURN_TYPE));
            EXPECT_FALSE(header->Function()->WasChecked());
            auto *completed = checker::ResolveInferredReturnType(checker, header);
            EXPECT_EQ(completed->ReturnType(), checker->GlobalBuiltinStringType());
            EXPECT_TRUE(header->Function()->WasChecked());
            EXPECT_FALSE(specialized->ConstructSignatures(checker).empty());
            EXPECT_FALSE(declaration->IsClassDefinitionChecked());
            EXPECT_FALSE(method->WasChecked());
            queried = true;
        });
    EXPECT_TRUE(queried);
    EXPECT_TRUE(checked);
}

TEST_F(GlobalObjectTypeTest, ReadonlyKeepsSpecializedFieldTypes)
{
    bool checked = false;
    InitializeChecker("_.ets", R"(
        class ReadonlyMemberProbe<T> {
            first: T;
            second: T;
            constructor(value: T) { this.first = value; this.second = value; }
        }
    )",
                      [&](public_lib::Context *context) {
                          auto *checker = context->GetChecker();
                          auto *base = FindClassType(checker->Binder(), "ReadonlyMemberProbe")->AsObjectType();
                          ArenaVector<checker::Type *> arguments {Allocator()->Adapter()};
                          arguments.push_back(checker->GlobalBuiltinStringType());
                          auto *specialized = base->SubstituteArguments(checker->Relation(), arguments);
                          auto *readonly = checker->GetReadonlyType(specialized)->AsObjectType();
                          for (auto name : {"first", "second"}) {
                              varbinder::LocalVariable *original = base->InstanceFields(checker).at(name);
                              varbinder::LocalVariable *field = specialized->InstanceFields(checker).at(name);
                              varbinder::LocalVariable *readonlyField = readonly->InstanceFields(checker).at(name);
                              EXPECT_NE(readonlyField, field);
                              EXPECT_EQ(readonlyField->TsType(), checker->GlobalBuiltinStringType());
                              EXPECT_EQ(field->TsType(), checker->GlobalBuiltinStringType());
                              EXPECT_EQ(original->TsType(), base->TypeArguments()[0]);
                              EXPECT_TRUE(readonlyField->HasFlag(varbinder::VariableFlags::READONLY));
                              EXPECT_FALSE(field->HasFlag(varbinder::VariableFlags::READONLY));
                              EXPECT_FALSE(original->HasFlag(varbinder::VariableFlags::READONLY));
                          }
                          checked = true;
                      });
    EXPECT_TRUE(checked);
}

TEST_F(GlobalObjectTypeTest, RecheckDoesNotRetargetExistingTypeParameters)
{
    bool checked = false;
    InitializeChecker(
        "_.ets", "class ParameterIdentityProbe<T> { value: T | undefined = undefined; }\n", [&](public_lib::Context *context) {
            auto *checker = context->GetChecker();
            auto *program = context->parserProgram;
            auto *before = FindClassType(program->Binder(), "ParameterIdentityProbe")->AsObjectType();
            ASSERT_EQ(before->TypeArguments().size(), 1U);
            auto *original = before->TypeArguments()[0]->AsTypeParameter();
            auto *copy = checker->Allocator()->New<checker::TypeParameter>(checker->Types(), original, true);
            EXPECT_EQ(copy->GetOriginal(), original);

            program->SetProgramModified(true);
            ASSERT_TRUE(compiler::Recheck(context->phaseManager, program->Binder(), checker, program->Ast()));
            auto *after = FindClassType(program->Binder(), "ParameterIdentityProbe")->AsObjectType();
            ASSERT_EQ(after->TypeArguments().size(), 1U);
            auto *replacement = after->TypeArguments()[0]->AsTypeParameter();
            EXPECT_NE(replacement, original);
            EXPECT_EQ(original->GetOriginal(), original);
            EXPECT_EQ(copy->GetOriginal(), original);
            EXPECT_EQ(replacement->GetOriginal(), replacement);

            checker::Substitution substitution {{original, checker->GlobalBuiltinStringType()}};
            EXPECT_EQ(copy->Substitute(checker->Relation(), &substitution), checker->GlobalBuiltinStringType());
            EXPECT_EQ(replacement->Substitute(checker->Relation(), &substitution), replacement);
            checked = true;
        });
    EXPECT_TRUE(checked);
}

TEST_F(GlobalObjectTypeTest, ExtensionCallCandidatesStaySeparateFromArrowValues)
{
    bool checked = false;
    InitializeChecker("_.ets", R"(
class ConstRelationReceiver {
    pick(value: int): int { return value + 1; }
}
function pick(this: ConstRelationReceiver, value: string): string { return value + "!"; }
function probe(receiver: ConstRelationReceiver): void {
    receiver.pick(1);
    receiver.pick("yes");
    const arrow = (value: int): int => receiver.pick(value);
    arrow(2);
}
    )", [&](public_lib::Context *context) {
        auto *root = context->parserProgram->Ast();
        auto *candidateNode = root->FindChild([](ir::AstNode *node) {
            return node->IsMemberExpression() && node->AsMemberExpression()->TsType() != nullptr &&
                   node->AsMemberExpression()->TsType()->IsExtensionFuncHelperType();
        });
        auto *arrowNode = root->FindChild([](ir::AstNode *node) {
            return node->IsVariableDeclarator() && node->AsVariableDeclarator()->Id()->IsIdentifier() &&
                   node->AsVariableDeclarator()->Id()->AsIdentifier()->Name().Is("arrow");
        });
        ASSERT_NE(candidateNode, nullptr);
        ASSERT_NE(arrowNode, nullptr);
        auto *helper = candidateNode->AsMemberExpression()->TsType()->AsExtensionFuncHelperType();
        checker::Type const *arrow = arrowNode->AsVariableDeclarator()->Init()->TsType();
        ASSERT_TRUE(arrow->IsArrowType());
        ASSERT_NE(helper->ClassMethodType(), nullptr);
        ASSERT_NE(helper->ExtensionMethodType(), nullptr);
        EXPECT_NE(helper->ClassMethodType(), helper->ExtensionMethodType());
        EXPECT_FALSE(helper->ClassMethodType()->IsExtensionFunctionType());
        EXPECT_TRUE(helper->ExtensionMethodType()->IsExtensionFunctionType());
        ASSERT_TRUE(candidateNode->Parent()->IsCallExpression());
        auto const *call = candidateNode->Parent()->AsCallExpression();
        EXPECT_EQ(call->Callee(), candidateNode);
        ASSERT_NE(call->Signature(), nullptr);
        EXPECT_FALSE(call->Signature()->HasSignatureFlag(checker::SignatureFlags::EXTENSION_FUNCTION));
        auto *checker = context->GetChecker();
        EXPECT_TRUE(checker->Relation()->IsSubtypeOf(arrow, checker->GlobalBuiltinFunctionType()));
        EXPECT_TRUE(checker->Relation()->IsAssignableTo(arrow, checker->GlobalBuiltinFunctionType()));
        checked = true;
    });
    EXPECT_TRUE(checked);
}

TEST_F(GlobalObjectTypeTest, LineWarningSuppressionsPreserveErrorsAndSourceLifetime)
{
    std::string const source =
        "function first(x: Object): \"yes\" {\r\n"
        "// @SuppressWarnings(\"W369037\")\r\n"
        "return x as \"yes\";\r\n}\r\n"
        "function second(x: Object): \"yes\" {\u2028"
        "return x as \"yes\";\u2028}\n";
    bool checked = false;
    InitializeChecker("_.ets", source, [&](public_lib::Context *context) {
        auto *program = context->parserProgram;
        auto *engine = context->diagnosticEngine;
        auto const first = source.find("x as");
        auto const second = source.find("x as", first + 1);
        auto const id = diagnostic::UNCHECKED_CAST.Id();
        ASSERT_TRUE(program->IsWarningSuppressed(first, id));
        ASSERT_FALSE(program->IsWarningSuppressed(second, id));
        EXPECT_EQ(engine->GetDiagnosticStorage(util::DiagnosticType::WARNING).size(), 1U);
        engine->ClearDiagnostics();
        engine->SetWError(true);
        util::DiagnosticMessageParams params {"Object", "yes"};
        // Byte offsets are authoritative even if an AST line field was compressed.
        lexer::SourcePosition firstPosition(first, 0, program);
        lexer::SourcePosition secondPosition(second, 0, program);
        EXPECT_EQ(engine->LogDiagnostic(diagnostic::UNCHECKED_CAST, params, firstPosition), nullptr);
        EXPECT_FALSE(engine->IsAnyError());
        auto const checkpoint = engine->Save();
        EXPECT_NE(engine->LogDiagnostic(diagnostic::UNCHECKED_CAST, params, secondPosition), nullptr);
        EXPECT_TRUE(engine->IsAnyError());
        engine->Rollback(checkpoint);
        EXPECT_FALSE(engine->IsAnyError());
        engine->LogDiagnostic(diagnostic::INVALID_CAST_CONVERSION, params, firstPosition);
        EXPECT_TRUE(engine->IsAnyError());
        engine->ClearDiagnostics();

        std::vector<ir::Expression *> args;
        std::string const fragment = "// @SuppressWarnings(\"W369037\")\n1";
        EXPECT_NE(context->parser->CreateFormattedExpression(fragment, args), nullptr);
        EXPECT_FALSE(program->IsWarningSuppressed(fragment.find('1'), id));
        EXPECT_TRUE(program->IsWarningSuppressed(first, id));

        // Replacing source must discard directives before the replacement is parsed.
        SourceFile replacement("_.ets", source);
        program->SetSource(replacement);
        EXPECT_FALSE(program->IsWarningSuppressed(first, id));
        EXPECT_NE(engine->LogDiagnostic(diagnostic::UNCHECKED_CAST, params, firstPosition), nullptr);
        EXPECT_TRUE(engine->IsAnyError());
        checked = true;
    });
    EXPECT_TRUE(checked);
}

TEST_F(GlobalObjectTypeTest, RolledBackWarningDoesNotUseSuppression)
{
    const std::string source =
        "function copy(value: string): string {\n"
        "// @SuppressWarnings(\"unchecked-cast\")\n"
        "return value;\n}\n";
    InitializeChecker("_.ets", source, [&](public_lib::Context *context) {
        auto *program = context->parserProgram;
        auto *engine = context->diagnosticEngine;
        const auto checkpoint = engine->Save();
        const lexer::SourcePosition pos(source.rfind("value"), 2, program);
        const util::DiagnosticMessageParams params {"Object", "yes"};
        EXPECT_EQ(engine->LogDiagnostic(diagnostic::UNCHECKED_CAST, params, pos), nullptr);
        {
            public_lib::Context unrelated;
            engine->FinishCompilation(unrelated);
        }
        engine->FinalizeProgramDiagnostics(*program);
        EXPECT_TRUE(engine->GetDiagnosticStorage(util::DiagnosticType::WARNING).empty());
        engine->Rollback(checkpoint);
        engine->FinalizeProgramDiagnostics(*program);
        const auto &warnings = engine->GetDiagnosticStorage(util::DiagnosticType::WARNING);
        ASSERT_EQ(warnings.size(), 1U);
        EXPECT_EQ(warnings.front()->GetId(), diagnostic::UNUSED_WARNING_SUPPRESSION.Id());
        EXPECT_FALSE(engine->IsAnyError());
    });
}

TEST_F(GlobalObjectTypeTest, RecheckCastWarningsDoNotDependOnScheduler)
{
    InitializeChecker("_.ets", "function f(x: Object): \"yes\" { return x as \"yes\"; }\n",
                      [](public_lib::Context *context) {
        auto *checker = context->GetChecker();
        auto *program = context->parserProgram;
        auto warningCount = [&]() {
            const auto &warnings = context->diagnosticEngine->GetDiagnosticStorage(util::DiagnosticType::WARNING);
            return std::count_if(warnings.begin(), warnings.end(), [](const auto &warning) {
                return warning->GetId() == diagnostic::UNCHECKED_CAST.Id();
            });
        };
        ASSERT_EQ(warningCount(), 1);
        EXPECT_FALSE(checker->IsCheckingSource());
        context->diagnosticEngine->ClearDiagnostics();
        auto *scheduled = context->phaseManager->CurrentPhase();
        context->phaseManager->Reset();
        program->SetProgramModified(true);
        bool checked = compiler::Recheck(context->phaseManager, program->Binder(), checker, program->Ast());
        // Restore the driver's position after checking independently of its scheduler.
        while (auto *phase = context->phaseManager->NextPhase()) {
            if (phase == scheduled) {
                break;
            }
        }
        EXPECT_TRUE(checked);
        EXPECT_EQ(warningCount(), 1);
        EXPECT_FALSE(checker->IsCheckingSource());
    });
}

TEST_F(GlobalObjectTypeTest, RecheckDiscardsExecutionButPreservesStorage)
{
    auto *checker = Checker();
    auto *element = checker->GlobalIntType();
    auto *array = checker->Types().InternArray(element, true).first;
    auto *signature = checker->CreateBuiltinArraySignature(array, 1U);
    auto *object = Allocator()->New<checker::ObjectType>(checker->Types(), Allocator(), "A", "A", nullptr,
                                                         checker::ObjectFlags::CLASS);
    checker->Types().CacheObjectInstantiation(object, "stale", object);
    checker::TypeStackElement entry(checker, element, std::nullopt, lexer::SourcePosition {}, true);
    ASSERT_FALSE(entry.HasTypeError());
    entry.SetElementType(element);
    checker->Analyzer().State().EndPath();

    checker->ResetForRecheck();

    EXPECT_EQ(checker->GlobalIntType(), element);
    EXPECT_EQ(checker->CreateBuiltinArraySignature(array, 1U), signature);
    EXPECT_EQ(checker->Types().FindObjectInstantiation(object, "stale"), nullptr);
    EXPECT_EQ(entry.GetElementType(), nullptr);
    EXPECT_TRUE(checker->Analyzer().State().HasNormalContinuation());
    std::stringstream assembly;
    assembly << checker::RuntimeTypeQuery(array->Domain()).Get(array).name;
    EXPECT_EQ(assembly.str(), "i32[]");
}

TEST_F(GlobalObjectTypeTest, BackendRegistersBelongToEachJob)
{
    bool exercised = false;
    auto output = RunCheckerWithCustomFunc("_.ets", "function f(x: int): int { return x + 1; }\n",
                                           [&](ir::AstNode *node) {
        if (!node->IsScriptFunction() || node->AsScriptFunction()->Id() == nullptr ||
            node->AsScriptFunction()->Id()->Name() != "f") {
            return;
        }
        auto *scope = node->AsScriptFunction()->Scope();
        auto *context = Program()->Binder()->GetContext();
        auto firstArena = ScopedAllocatorsManager::CreateAllocator();
        auto secondArena = ScopedAllocatorsManager::CreateAllocator();
        compiler::RegSpiller firstSpiller;
        compiler::RegSpiller secondSpiller;
        compiler::AstCompiler firstCompiler;
        compiler::AstCompiler secondCompiler;
        compiler::ProgramElement firstElement;
        compiler::ProgramElement secondElement;
        compiler::CodeGen first(&firstArena, &firstSpiller, context,
                                std::make_tuple(scope, &firstElement, &firstCompiler));
        compiler::CodeGen second(&secondArena, &secondSpiller, context,
                                 std::make_tuple(scope, &secondElement, &secondCompiler));
        ASSERT_FALSE(scope->ParamScope()->Params().empty());
        auto *parameter = scope->ParamScope()->Params().front();
        auto original = second.RegisterFor(parameter);
        compiler::LocalRegScope newRegisters(&first, scope->ParamScope());
        EXPECT_NE(first.RegisterFor(parameter).GetIndex(), original.GetIndex());
        EXPECT_EQ(second.RegisterFor(parameter).GetIndex(), original.GetIndex());
        exercised = true;
    });
    EXPECT_TRUE(exercised);
    ASSERT_NE(output, nullptr);
}

TEST_F(GlobalObjectTypeTest, ConcurrentEmissionRetainsGenericAndFinalizerProtocols)
{
    bool exercised = false;
    auto output = RunCheckerWithCustomFunc("concurrent_result.ets", R"(
        function evaluate<T extends int | undefined>(value: T): T {
            try { return value; } finally { let counter = 0; counter += 1; }
        }
        function main() { evaluate<int>(1); evaluate<undefined>(undefined); }
    )", [&](ir::AstNode *node) {
        if (!node->IsScriptFunction() || node->AsScriptFunction()->Id() == nullptr ||
            node->AsScriptFunction()->Id()->Name() != "evaluate") {
            return;
        }
        auto *context = Program()->Binder()->GetContext();
        auto *scope = node->AsScriptFunction()->Scope();
        std::array<std::size_t, 4> instructionCounts {};
        std::array<std::thread, 4> workers;
        std::atomic<std::size_t> ready {0};
        for (std::size_t i = 0; i < workers.size(); ++i) {
            workers[i] = std::thread([&, i] {
                auto arena = ScopedAllocatorsManager::CreateAllocator();
                compiler::RegSpiller spiller;
                compiler::AstCompiler compiler;
                compiler::ProgramElement element;
                ready.fetch_add(1);
                while (ready.load() != workers.size()) {
                    std::this_thread::yield();
                }
                compiler::CodeGen generator(&arena, &spiller, context, std::make_tuple(scope, &element, &compiler));
                instructionCounts[i] = generator.Insns().size();
            });
        }
        for (auto &worker : workers) {
            worker.join();
        }
        EXPECT_GT(instructionCounts.front(), 0U);
        for (auto count : instructionCounts) {
            EXPECT_EQ(count, instructionCounts.front());
        }
        exercised = true;
    });
    EXPECT_TRUE(exercised);
    ASSERT_NE(output, nullptr);
}

TEST_F(GlobalObjectTypeTest, CaptureWritesUseResolvedShadowedBindings)
{
    bool checked = false;
    InitializeChecker("_.ets", R"(
        function f(): void {
            let x: int | undefined = undefined;
            let outer = (): void => {
                let x: int | undefined = undefined;
                let inner = (): void => { x = 1; };
                inner();
            };
            outer();
        }
    )", [&](public_lib::Context *context) {
        std::vector<varbinder::Variable *> locals;
        context->parserProgram->Ast()->IterateRecursively([&](ir::AstNode *node) {
            if (node->IsVariableDeclarator() && node->AsVariableDeclarator()->Id()->IsIdentifier()) {
                auto *id = node->AsVariableDeclarator()->Id()->AsIdentifier();
                if (id->Name() == "x") {
                    locals.push_back(id->Variable());
                }
            }
        });
        ASSERT_EQ(locals.size(), 2U);
        ASSERT_NE(locals[0], nullptr);
        ASSERT_NE(locals[1], nullptr);
        EXPECT_FALSE(locals[0]->HasFlag(varbinder::VariableFlags::CAPTURED_MODIFIED));
        EXPECT_TRUE(locals[1]->HasFlag(varbinder::VariableFlags::CAPTURED_MODIFIED));
        checked = true;
    });
    EXPECT_TRUE(checked);
}

TEST_F(GlobalObjectTypeTest, LoopConditionNarrowsBeforeBodyAssignment)
{
    bool checked = false;
    InitializeChecker("_.ets", R"(
        class Link { next: Link | undefined = undefined; }
        function f(head: Link | undefined): void {
            while (head != undefined) {
                let current = head;
                head = head.next;
                current.next = undefined;
            }
        }
    )", [&](public_lib::Context *) { checked = true; });
    EXPECT_TRUE(checked);
    EXPECT_FALSE(Checker()->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, LoopAssignmentInvalidatesConditionNarrowing)
{
    InitializeChecker("_.ets", R"(
        class Link { next: Link | undefined = undefined; }
        function f(head: Link | undefined): void {
            while (head != undefined) {
                head = undefined;
                head.next = undefined;
            }
        }
    )");
    EXPECT_TRUE(Checker()->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, LoweringReplacesSignaturesWithoutEditingSharedRecords)
{
    bool lowered = false;
    InitializeChecker("signature_views.ets", R"(
        class Bounded<T extends int> { identity(value: T): T { return value; } }
        function numeric(value: int): int { return value + 1; }
        function reference(value: string): string { return value; }
        function main(): void { numeric(1); reference("value"); }
    )", [&](public_lib::Context *context) {
        auto *root = context->parserProgram->Ast();
        auto findFunction = [root](std::string_view name) {
            auto *node = root->FindChild([name](ir::AstNode *candidate) {
                return candidate->IsScriptFunction() && candidate->AsScriptFunction()->Id() != nullptr &&
                       candidate->AsScriptFunction()->Id()->Name().Utf8() == name;
            });
            return node == nullptr ? nullptr : node->AsScriptFunction();
        };
        auto *numeric = findFunction("numeric");
        auto *reference = findFunction("reference");
        auto *identity = findFunction("identity");
        ASSERT_NE(numeric, nullptr);
        ASSERT_NE(reference, nullptr);
        ASSERT_NE(identity, nullptr);
        auto *source = numeric->Signature();
        auto *parameter = source->Params()[0];
        auto *sourceParameterType = parameter->TsType();
        auto *sourceResultType = source->ReturnType();
        auto *referenceSource = reference->Signature();
        auto *typeParameter = identity->Signature()->Params()[0]->TsType()->AsTypeParameter();
        auto *bound = typeParameter->GetConstraintType();
        compiler::UnboxPhase phase;
        ASSERT_TRUE(phase.Apply(context));
        EXPECT_NE(numeric->Signature(), source);
        EXPECT_EQ(source->Params()[0], parameter);
        EXPECT_EQ(parameter->TsType(), sourceParameterType);
        EXPECT_EQ(source->ReturnType(), sourceResultType);
        EXPECT_TRUE(sourceParameterType->IsObjectType());
        EXPECT_TRUE(sourceResultType->IsObjectType());
        EXPECT_TRUE(numeric->Signature()->Params()[0]->TsType()->IsIntType());
        EXPECT_TRUE(numeric->Signature()->ReturnType()->IsIntType());
        EXPECT_EQ(context->GetChecker()->GuaranteedTypeForUncheckedCallReturn(source), nullptr);
        EXPECT_EQ(reference->Signature(), referenceSource);
        EXPECT_EQ(typeParameter->GetConstraintType(), bound);
        EXPECT_TRUE(bound->IsObjectType());
        lowered = true;
    });
    EXPECT_TRUE(lowered);
    EXPECT_FALSE(Checker()->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, LegacyCloneProducesCheckedArrowAnnotations)
{
    bool checked = false;
    InitializeChecker("legacy_arrow_annotation.ets", R"(
        function consume(callback: (value: int) => int): int { return callback(1); }
    )", [&](public_lib::Context *context) {
        auto *declaration = context->parserProgram->Ast()->FindChild([](ir::AstNode *node) {
            return node->IsScriptFunction() && node->AsScriptFunction()->Id() != nullptr &&
                   node->AsScriptFunction()->Id()->Name().Is("consume");
        });
        ASSERT_NE(declaration, nullptr);
        auto *function = declaration->AsScriptFunction();
        auto *arrow = function->Signature()->Params()[0]->TsType();
        ASSERT_TRUE(arrow->IsArrowType());
        auto const *api = es2panda_GetImpl(ES2PANDA_LIB_VERSION);
        ASSERT_NE(api, nullptr);
        auto *apiContext = reinterpret_cast<es2panda_Context *>(context);
        auto *copy = api->TypeClone(apiContext, reinterpret_cast<es2panda_Type *>(arrow));
        ASSERT_NE(copy, nullptr);
        auto *node = reinterpret_cast<ir::AstNode *>(api->CreateOpaqueTypeNode(apiContext, copy));
        ASSERT_NE(node, nullptr);
        auto *resolved = checker::TypeResolver(context->GetChecker()).Resolve(node->AsOpaqueTypeNode());
        EXPECT_TRUE(context->GetChecker()->Relation()->IsIdenticalTo(arrow, resolved));

        auto *method = function->Id()->Variable()->TsType()->AsMethodType();
        auto *methodCopy = reinterpret_cast<checker::Type *>(
            api->TypeClone(apiContext, reinterpret_cast<es2panda_Type *>(method)));
        ASSERT_NE(methodCopy, nullptr);
        ASSERT_TRUE(methodCopy->IsMethodType());
        EXPECT_EQ(methodCopy->AsMethodType()->CallSignatures(), method->CallSignatures());
        checked = true;
    });
    EXPECT_TRUE(checked);
    EXPECT_FALSE(Checker()->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, PublishedSignaturesIgnoreLaterBindingEdits)
{
    InitializeChecker("_.ets", "");
    auto *checker = Checker();
    auto *info = Allocator()->New<checker::SignatureInfo>(checker->Types());
    auto *decl = Allocator()->New<varbinder::ParameterDecl>("p");
    auto *binding = Allocator()->New<varbinder::LocalVariable>(decl, varbinder::VariableFlags::LOCAL);
    binding->SetTsType(checker->GlobalIntType());
    info->params.push_back(Allocator()->New<checker::SignatureParameter>(binding));
    info->minArgCount = 1;
    auto *source = Allocator()->New<checker::Signature>(info, checker->GlobalIntType());
    auto *first = checker->CreateArrowType(source);
    auto *second = checker->CreateArrowType(source);
    auto *relation = checker->Relation();
    EXPECT_TRUE(relation->IsIdenticalTo(first, second));
    EXPECT_EQ(first->ArrowSignature()->Params()[0], source->Params()[0]);

    // Both binder state and the consumed construction builder can change without
    // retargeting a published signature or invalidating a cached relation answer.
    binding->SetTsType(checker->GlobalBooleanType());
    info->params.clear();
    info->minArgCount = 0;
    EXPECT_EQ(source->Params().size(), 1U);
    EXPECT_EQ(source->MinArgCount(), 1U);
    EXPECT_EQ(source->Params()[0]->TsType(), checker->GlobalIntType());
    EXPECT_EQ(first->ArrowSignature()->Params()[0]->TsType(), checker->GlobalIntType());
    EXPECT_TRUE(relation->IsIdenticalTo(first, second));
    EXPECT_EQ(source->WithReturnType(source->ReturnType()), source);

    auto *specialized = source->MapTypes(
        [&](auto *, size_t) { return checker->GlobalBooleanType(); },
        [&](auto *) { return checker->GlobalBooleanType(); });
    auto *different = checker->CreateArrowType(specialized);
    EXPECT_FALSE(relation->IsIdenticalTo(first, different));
    EXPECT_EQ(source->ReturnType(), checker->GlobalIntType());
    EXPECT_EQ(second->ArrowSignature()->ReturnType(), checker->GlobalIntType());
}

TEST_F(GlobalObjectTypeTest, MethodGroupsShareStableSignaturesWithoutSharingAnEditableArray)
{
    InitializeChecker("_.ets", "");
    auto *checker = Checker();
    auto *info = Allocator()->New<checker::SignatureInfo>(checker->Types());
    auto *first = Allocator()->New<checker::Signature>(info, checker->GlobalIntType());
    auto *second = first->WithReturnType(checker->GlobalBooleanType());
    checker::MethodType group(checker->Types(), "method",
                              ArenaVector<checker::Signature const *> {{first}, Allocator()->Adapter()});
    auto *extended = group.WithAddedSignature(second);
    ASSERT_EQ(group.CallSignatures().size(), 1U);
    ASSERT_EQ(extended->CallSignatures().size(), 2U);
    EXPECT_EQ(group.CallSignatures()[0], first);
    EXPECT_EQ(extended->CallSignatures()[0], first);
    EXPECT_EQ(extended->CallSignatures()[1], second);
    EXPECT_FALSE(group.IsArrowType());
    EXPECT_FALSE(checker->CreateArrowType(first)->IsMethodType());
}

TEST_F(GlobalObjectTypeTest, TypeDomainsRejectForeignValuesEvenWithSharedArena)
{
    InitializeChecker("_.ets", "function main() {}");
    checker::GlobalTypeContext foreign(Allocator());
    auto *local = Checker()->GlobalIntType();
    auto *other = foreign.GlobalTypes()->GlobalIntType();
    EXPECT_NE(&local->Domain(), &other->Domain());
    EXPECT_DEATH(Checker()->Types().InternArray(other, false), "different storage domains");
    EXPECT_DEATH(checker::RuntimeTypeQuery(Checker()->Types()).Get(other), "different storage domains");
    EXPECT_DEATH((void)Allocator()->New<checker::ArrayType>(Checker()->Types(), other, false),
                 "different storage domains");
    EXPECT_DEATH(Checker()->Relation()->IsIdenticalTo(other, other), "different storage domains");
    EXPECT_DEATH(Checker()->Relation()->IsAssignableTo(local, other), "different storage domains");
    EXPECT_DEATH(checker::CreateUnionType(Checker(), {other}), "different storage domains");
    auto *parameter = Allocator()->New<checker::TypeParameter>(Checker()->Types());
    EXPECT_DEATH(parameter->SetConstraintType(other), "different storage domains");
    EXPECT_NO_THROW(parameter->SetConstraintType(local));
    EXPECT_NO_THROW(Checker()->Types().InternArray(local, false));
}

TEST_F(GlobalObjectTypeTest, SignaturesAndBuiltinSlotsRejectForeignDomains)
{
    InitializeChecker("_.ets", "function main() {}");
    auto &types = Checker()->Types();
    checker::GlobalTypeContext foreign(Allocator());
    auto *local = Checker()->GlobalIntType();
    auto *other = foreign.GlobalTypes()->GlobalIntType();
    auto *info = Allocator()->New<checker::SignatureInfo>(types);
    auto *decl = Allocator()->New<varbinder::ParameterDecl>("p");
    auto *binding = Allocator()->New<varbinder::LocalVariable>(decl, varbinder::VariableFlags::LOCAL);
    binding->SetTsType(local);
    info->params.push_back(Allocator()->New<checker::SignatureParameter>(binding));
    auto *signature = Allocator()->New<checker::Signature>(info, local);
    EXPECT_DEATH((void)signature->WithReturnType(other), "different storage domains");
    EXPECT_DEATH((void)Allocator()->New<checker::Signature>(info, other), "different storage domains");
    auto *foreignInfo = Allocator()->New<checker::SignatureInfo>(foreign);
    auto *foreignSignature = Allocator()->New<checker::Signature>(foreignInfo, other);
    EXPECT_DEATH((void)Allocator()->New<checker::ArrowType>(types, foreignSignature),
                 "different storage domains");
    binding->SetTsType(other);
    // Semantic shape no longer follows later edits to the parameter binding.
    EXPECT_NO_FATAL_FAILURE(signature->CheckDomain(types));
    EXPECT_EQ(signature->Params()[0]->TsType(), local);
    info->params.push_back(Allocator()->New<checker::SignatureParameter>(binding));
    EXPECT_DEATH((void)Allocator()->New<checker::Signature>(info, local), "different storage domains");
    EXPECT_DEATH(types.GlobalTypes()->SetIfAbsent(checker::GlobalTypeId::INT, other), "different storage domains");
    EXPECT_EQ(types.GlobalTypes()->GlobalIntType(), local);
}

TEST_F(GlobalObjectTypeTest, CompilationNamesAreIsolated)
{
    static_assert(!std::is_move_constructible_v<public_lib::Context>);
    static_assert(!std::is_copy_constructible_v<public_lib::Context>);
    public_lib::Context first;
    public_lib::Context second;
    first.allocator = Allocator();
    second.allocator = Allocator();
    auto firstName = compiler::GenNameString(&first);
    EXPECT_NE(compiler::GenNameString(&first), firstName);
    EXPECT_EQ(compiler::GenNameString(&second), firstName);
    EXPECT_EQ(first.Names().NextLambda(), second.Names().NextLambda());
    first.Names().ResetLambda();
    EXPECT_EQ(first.Names().NextLambda(), 0U);
    EXPECT_EQ(second.Names().NextLambda(), 1U);
    auto *firstIdent = compiler::Gensym(&first);
    auto *secondIdent = compiler::Gensym(&second);
    EXPECT_NE(firstIdent->Name(), secondIdent->Name());
}

TEST_F(GlobalObjectTypeTest, EmitterDependenciesBelongToCompilationAndProgram)
{
    InitializeChecker("_.ets", "class A {}\n");
    util::DiagnosticEngine diagnostics;
    util::Options options("es2panda", diagnostics);
    public_lib::ConfigImpl config;
    config.options = &options;
    public_lib::Context first;
    public_lib::Context second;
    first.config = &config;
    second.config = &config;
    compiler::Emitter firstEmitter(&first);
    compiler::Emitter secondEmitter(&second);
    auto *program = Checker()->Binder()->Program();
    auto *firstDependencies = firstEmitter.DependenciesForProgram(program);
    auto *secondDependencies = secondEmitter.DependenciesForProgram(program);
    EXPECT_NE(firstDependencies, secondDependencies);
    std::array<compiler::detail::EmitterDependencies *, 4> observed {};
    std::array<std::thread, 4> jobs;
    for (std::size_t i = 0; i < jobs.size(); ++i) {
        jobs[i] = std::thread([&, i]() {
            observed[i] = firstEmitter.DependenciesForProgram(program);
            for (std::size_t j = 0; j < 32; ++j) {
                firstEmitter.AddDependence(observed[i], std::to_string(i) + ":" + std::to_string(j));
            }
        });
    }
    for (auto &job : jobs) {
        job.join();
    }
    for (auto *dependencies : observed) {
        EXPECT_EQ(dependencies, firstDependencies);
    }
    EXPECT_EQ(secondEmitter.DependenciesForProgram(program), secondDependencies);
}

TEST_F(GlobalObjectTypeTest, ImportCachesAreIsolatedAndRetainBorrowedBuffers)
{
    struct ImportKey : parser::CacheReference<> {
        explicit ImportKey(std::string_view key) { SetKey(key); }
    };
    public_lib::Context first;
    public_lib::Context second;
    ImportKey key("module");
    auto &sources = first.Imports().Get<parser::CacheType::SOURCES>();
    auto original = sources.StoreContents<util::ModuleKind::MODULE, true>(key, "module.ets", "original");
    second.Imports().Get<parser::CacheType::SOURCES>().StoreContents<util::ModuleKind::MODULE, true>(
        key, "module.ets", "independent");
    ImportKey lookup("module");
    sources.GetFromCache(&lookup);
    EXPECT_EQ(lookup.DataFor<parser::CacheType::SOURCES>(), "original");
    ImportKey otherLookup("module");
    second.Imports().Get<parser::CacheType::SOURCES>().GetFromCache(&otherLookup);
    EXPECT_EQ(otherLookup.DataFor<parser::CacheType::SOURCES>(), "independent");
    auto promoted = sources.PromoteExistingEntryToLowdeclaration(key, "declaration");
    EXPECT_EQ(promoted, "declaration");
    sources.Clear();
    ImportKey cleared("module");
    sources.GetFromCache(&cleared);
    EXPECT_EQ(cleared.Kind(), util::ModuleKind::UNKNOWN);
    EXPECT_EQ(original.Data(), "original");
    EXPECT_EQ(promoted, "declaration");
    auto metadata = first.Imports().Get<parser::CacheType::METADATA>()
        .StoreContents<util::ModuleKind::METADATA_DECL, true>(key, "module.abc", {1, 2, 3});
    first.Imports().Get<parser::CacheType::METADATA>().Clear();
    EXPECT_EQ(*metadata.Data(), (std::vector<uint8_t> {1, 2, 3}));
}

TEST_F(GlobalObjectTypeTest, ImportBuffersOutliveSessionOwnerWhileContextRetainsThem)
{
    public_lib::Context consumer;
    std::weak_ptr<parser::ImportCaches> lifetime;
    std::string_view borrowed;
    {
        public_lib::ConfigImpl session;
        consumer.importCaches = session.importCaches;
        lifetime = session.importCaches;
        struct ImportKey : parser::CacheReference<> {
            ImportKey() { SetKey("module"); }
        } key;
        borrowed = session.importCaches->Get<parser::CacheType::SOURCES>()
            .StoreContents<util::ModuleKind::MODULE, true>(key, "module.ets", "source").Data();
    }
    EXPECT_FALSE(lifetime.expired());
    EXPECT_EQ(borrowed, "source");
    consumer.importCaches.reset();
    EXPECT_TRUE(lifetime.expired());
}

TEST_F(GlobalObjectTypeTest, WarningQueriesDoNotRetainPreviousClassPair)
{
    InitializeChecker("_.ets", R"(
        class A { f(): void {} }
        class B extends A { override f(): void {} }
        class E { f(): void {} }
    )");
    auto *program = Checker()->Binder()->Program();
    auto findClass = [&](std::string_view name) -> ir::ClassDeclaration * {
        for (auto *statement : program->Ast()->Statements()) {
            if (statement->IsClassDeclaration() &&
                statement->AsClassDeclaration()->Definition()->Ident()->Name().Utf8() == name) {
                return statement->AsClassDeclaration();
            }
        }
        return nullptr;
    };
    auto *base = findClass("A");
    auto *unrelated = findClass("E");
    ASSERT_NE(base, nullptr);
    ASSERT_NE(unrelated, nullptr);
    util::DiagnosticEngine diagnostics;
    checker::WarningAnalyzer(base, program, Warnings::SUGGEST_FINAL, diagnostics);
    auto methodWarnings = [&]() {
        const auto &warnings = diagnostics.GetDiagnosticStorage(util::DiagnosticType::WARNING);
        return std::count_if(warnings.begin(), warnings.end(), [](const auto &warning) {
            return warning->GetId() == diagnostic::SUGGEST_FINAL_MODIFIER_FOR_METHOD.Id();
        });
    };
    EXPECT_EQ(methodWarnings(), 0);
    diagnostics.ClearDiagnostics();
    checker::WarningAnalyzer(unrelated, program, Warnings::SUGGEST_FINAL, diagnostics);
    // B.f overrides A.f, not E.f: the second query must use its own class pair.
    EXPECT_EQ(methodWarnings(), 1);
}

TEST_F(GlobalObjectTypeTest, AnalyzerSurvivesDriverStackAndKeepsRootState)
{
    InitializeChecker("_.ets", "");
    auto *checker = Checker();
    auto &analyzer = checker->Analyzer();
    auto entry = analyzer.State().Facts();
    analyzer.State().EndPath();
    auto *literal = Allocator()->New<ir::BooleanLiteral>(true);
    auto type = analyzer.CheckNode(literal);
    ASSERT_NE(*type, nullptr);
    EXPECT_TRUE(checker->Relation()->IsAssignableTo(*type, checker->GlobalBooleanBuiltinType()));
    EXPECT_EQ(literal->TsType(), *type);
    EXPECT_FALSE(analyzer.State().HasNormalContinuation());
    analyzer.State().RestoreFlowFacts(entry);
}

TEST_F(GlobalObjectTypeTest, CompletedAliasRelationsIgnoreConstructionDepth)
{
    InitializeChecker("_.ets", "");
    auto *checker = Checker();
    auto *source = checker->GlobalBuiltinStringType();
    auto *alias = checker->CreateTypeAliasType("ExpansionProbe", nullptr, true);
    alias->SetTargetType(checker::CreateUnionType(checker, {source, checker->GlobalUndefinedType()}));
    auto *expansion = checker->ExpansionContext();
    {
        checker::TypeExpansionContext::Scope first {*expansion, alias};
        checker::TypeExpansionContext::Scope second {*expansion, alias};
        EXPECT_TRUE(checker->Relation()->IsAssignableTo(source, alias));
    }
    EXPECT_TRUE(checker->Relation()->IsAssignableTo(source, alias));
    // Repeating the query must agree after the complete result is cached.
    EXPECT_TRUE(checker->Relation()->IsAssignableTo(source, alias));
}

TEST_F(GlobalObjectTypeTest, UnresolvedAliasIdentityDoesNotReuseAnotherJudgment)
{
    InitializeChecker("alias_identity.ets", "");
    auto *checker = Checker();
    auto *relation = checker->Relation();
    auto *string = checker->GlobalBuiltinStringType();
    auto *alias = checker->CreateTypeAliasType("Unresolved", nullptr, true);
    EXPECT_TRUE(relation->IsIdenticalTo(string, string));
    EXPECT_FALSE(relation->IsIdenticalTo(alias, string));
    EXPECT_FALSE(relation->IsIdenticalTo(string, alias));
    alias->SetTargetType(string);
    EXPECT_TRUE(relation->IsIdenticalTo(string, alias));
    EXPECT_FALSE(checker->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, ExpansionDepthBelongsToCheckingRoot)
{
    checker::GlobalTypeContext types(Allocator());
    util::DiagnosticEngine diagnostics;
    checker::Checker first(types, diagnostics);
    checker::Checker second(types, diagnostics);
    auto *type = first.GlobalIntType();
    {
        checker::TypeExpansionContext::Scope outer {*first.ExpansionContext(), type};
        checker::TypeExpansionContext::Scope inner {*first.ExpansionContext(), type};
        EXPECT_FALSE(first.ExpansionContext()->CanExpand(type));
        EXPECT_TRUE(second.ExpansionContext()->CanExpand(type));
    }
    EXPECT_TRUE(first.ExpansionContext()->CanExpand(type));
}

TEST_F(GlobalObjectTypeTest, PrimitiveIdentityReturnsItsJudgment)
{
    InitializeChecker("identity_result.ets", "");
    auto *checker = Checker();
    auto *relation = checker->Relation();
    auto *integer = checker->GlobalIntType();
    auto *boolean = checker->GlobalBooleanType();

    EXPECT_TRUE(relation->IsIdenticalTo(integer, integer));
    EXPECT_FALSE(relation->IsIdenticalTo(integer, boolean));

    // The public query agrees with the primitive identity judgment.
    EXPECT_FALSE(relation->IsIdenticalTo(integer, boolean));
}

TEST_F(GlobalObjectTypeTest, NestedIdentityReturnsItsJudgment)
{
    InitializeChecker("nested_identity_result.ets", "");
    auto *checker = Checker();
    auto *integer = checker->GlobalIntType();
    auto *boolean = checker->GlobalBooleanType();
    auto *left = Allocator()->New<checker::ArrayType>(Checker()->Types(), integer, false);
    auto *same = Allocator()->New<checker::ArrayType>(Checker()->Types(), integer, false);
    auto *different = Allocator()->New<checker::ArrayType>(Checker()->Types(), boolean, false);
    auto *relation = checker->Relation();

    for (int attempt = 0; attempt < 2; ++attempt) {
        EXPECT_TRUE(relation->IsIdenticalTo(left, same));
        EXPECT_FALSE(relation->IsIdenticalTo(left, different));
    }
}

TEST_F(GlobalObjectTypeTest, DistinctStringSingletonsNormalizeIntersectionsAndDifferences)
{
    InitializeChecker("string_singleton_facts.ets", "");
    auto *checker = Checker();
    auto *relation = checker->Relation();
    auto *first = checker->CreateStringLiteralType("a");
    auto *second = checker->CreateStringLiteralType("b");
    auto *parameter = Allocator()->New<checker::TypeParameter>(checker->Types());
    parameter->SetConstraintType(first);
    for (auto *source : {static_cast<checker::Type *>(first), static_cast<checker::Type *>(parameter)}) {
        auto *excluded = checker::CreateDifferenceType(checker, source, second);
        auto *intersection = checker::CreateIntersectionType(checker, {source, second});
        auto *joined = checker::CreateUnionType(checker, {source, excluded});
        EXPECT_TRUE(relation->IsIdenticalTo(excluded, source));
        EXPECT_TRUE(relation->IsIdenticalTo(intersection, checker->GlobalNeverType()));
        EXPECT_TRUE(relation->IsIdenticalTo(joined, source));
        EXPECT_EQ(checker->GetNormalizedType(excluded), source);
        EXPECT_EQ(checker->GetNormalizedType(joined), source);
        EXPECT_EQ(checker->GetNormalizedType(intersection), checker->GlobalNeverType());
        EXPECT_FALSE(relation->IsSubtypeOf(source, second));
    }
}

TEST_F(GlobalObjectTypeTest, ParameterIdentityDoesNotDependOnArgumentInference)
{
    InitializeChecker("parameter_identity.ets", "class Bound {} class Unrelated {}");
    auto *checker = Checker();
    auto *relation = checker->Relation();
    auto *bound = FindClassType(checker->Binder(), "Bound");
    auto *unrelated = FindClassType(checker->Binder(), "Unrelated");
    auto *parameter = Allocator()->New<checker::TypeParameter>(checker->Types());
    parameter->SetConstraintType(bound);
    auto *copy = checker->Allocator()->New<checker::TypeParameter>(checker->Types(), parameter, true);
    ArenaVector<checker::Type *> parameters {Allocator()->Adapter()};
    parameters.push_back(parameter);
    for (int attempt = 0; attempt < 3; ++attempt) {
        checker::ArgumentInferenceScope inference {checker->Analyzer(), parameters};
        EXPECT_TRUE(checker->Analyzer().ContainsInferenceParameter(copy));
        EXPECT_TRUE(relation->IsIdenticalTo(parameter, copy));
        EXPECT_TRUE(relation->IsIdenticalTo(copy, parameter));
        EXPECT_FALSE(relation->IsIdenticalTo(parameter, bound));
        EXPECT_FALSE(relation->IsIdenticalTo(bound, parameter));
        EXPECT_TRUE(relation->IsSubtypeOf(parameter, bound));
        EXPECT_FALSE(relation->IsSubtypeOf(bound, parameter));
        EXPECT_FALSE(relation->IsSubtypeOf(parameter, unrelated));
    }
    EXPECT_FALSE(checker->Analyzer().ContainsInferenceParameter(parameter));
}

TEST_F(GlobalObjectTypeTest, NominalIdentityIgnoresResolutionFlags)
{
    InitializeChecker("nominal_identity.ets", "class Cell<T> {}");
    auto *checker = Checker();
    auto *declaration = FindClassType(checker->Binder(), "Cell")->AsObjectType();
    auto *copy = checker->CreateObjectType(
        declaration->GetDeclNode(),
        static_cast<checker::ObjectFlags>(declaration->GetObjectFlags() & ~checker::ObjectFlags::RESOLVED_HEADER),
        nullptr, false, declaration);
    copy->SetVariable(declaration->Variable());
    copy->SetTypeArguments(ArenaVector<checker::Type *>(declaration->TypeArguments()));
    auto *relation = checker->Relation();
    for (int attempt = 0; attempt < 2; ++attempt) {
        EXPECT_TRUE(relation->IsIdenticalTo(declaration, copy));
        EXPECT_TRUE(relation->IsIdenticalTo(copy, declaration));
        EXPECT_TRUE(relation->IsSubtypeOf(copy, declaration));
        EXPECT_TRUE(relation->IsAssignableTo(copy, declaration));
    }
    copy->MarkHeaderResolved(checker::ObjectFlags::RESOLVED_HEADER);
    EXPECT_TRUE(relation->IsIdenticalTo(declaration, copy));
}

TEST_F(GlobalObjectTypeTest, FunctionIdentityDistinguishesOptionalParameters)
{
    InitializeChecker("function_identity.ets", "");
    auto *checker = Checker();
    auto signature = [&](size_t minimum) {
        auto *info = Allocator()->New<checker::SignatureInfo>(checker->Types());
        auto *decl = Allocator()->New<varbinder::ParameterDecl>("p");
        auto *param = Allocator()->New<varbinder::LocalVariable>(decl, varbinder::VariableFlags::LOCAL);
        param->SetTsType(checker->GlobalIntBuiltinType());
        info->params.push_back(Allocator()->New<checker::SignatureParameter>(param));
        info->minArgCount = minimum;
        return checker->CreateArrowType(Allocator()->New<checker::Signature>(info, checker->GlobalIntBuiltinType()));
    };
    auto *required = signature(1);
    auto *optional = signature(0);
    auto *same = signature(1);
    auto *relation = checker->Relation();
    EXPECT_TRUE(relation->IsIdenticalTo(required, same));
    EXPECT_FALSE(relation->IsIdenticalTo(required, optional));
    EXPECT_FALSE(relation->IsIdenticalTo(optional, required));
    EXPECT_TRUE(relation->IsSubtypeOf(optional, required));
    EXPECT_FALSE(relation->IsSubtypeOf(required, optional));
}

TEST_F(GlobalObjectTypeTest, DeferredArgumentChecksRejectIncompatibleSubstitution)
{
    InitializeChecker("deferred_argument.ets", "");
    auto *checker = Checker();
    auto *parameter = Allocator()->New<checker::TypeParameter>(checker->Types());
    parameter->SetConstraintType(checker->GlobalAnyType());
    ArenaVector<checker::Type *> parameters {Allocator()->Adapter()};
    parameters.push_back(parameter);
    auto *expression = Allocator()->New<ir::BooleanLiteral>(true);
    expression->SetTsType(checker->GlobalBooleanBuiltinType());
    checker::ArgumentInferenceScope inference {checker->Analyzer(), parameters};
    checker::AssignmentContext provisional {checker->Relation(), expression,          expression->TsType(),
                                            parameter,           expression->Start(), std::nullopt};
    EXPECT_TRUE(provisional.IsAssignable());
    checker::Substitution substitution {{parameter, checker->GlobalIntBuiltinType()}};
    EXPECT_FALSE(inference.Check(substitution));
    substitution[parameter] = checker->GlobalBooleanBuiltinType();
    EXPECT_TRUE(inference.Check(substitution));
    EXPECT_FALSE(checker->Relation()->IsIdenticalTo(parameter, expression->TsType()));
}

TEST_F(GlobalObjectTypeTest, ReadonlySmartArrayDoesNotQualifyInternedMutableArray)
{
    bool checked = false;
    InitializeChecker("readonly_smart_array.ets", R"(
        function store(value: Object[]): void {
            let target: readonly Object[] = value;
        }
    )", [&](public_lib::Context *context) {
        auto *checker = context->GetChecker();
        auto *declaration = context->parserProgram->Ast()->FindChild([](ir::AstNode *node) {
            return node->IsVariableDeclarator() && node->AsVariableDeclarator()->Id()->IsIdentifier() &&
                   node->AsVariableDeclarator()->Id()->AsIdentifier()->Name().Is("target");
        });
        ASSERT_NE(declaration, nullptr);
        auto *mutableArray = checker->CreateArrayType(checker->GlobalObjectType());
        auto *readonlyArray = checker->GetReadonlyType(mutableArray);
        auto *relation = checker->Relation();
        EXPECT_FALSE(relation->IsIdenticalTo(mutableArray, readonlyArray));
        auto *smart = declaration->AsVariableDeclarator()->TsType();
        ASSERT_NE(smart, nullptr);
        EXPECT_TRUE(smart->HasTypeFlag(checker::TypeFlag::READONLY));
        EXPECT_FALSE(mutableArray->HasTypeFlag(checker::TypeFlag::READONLY));
        EXPECT_EQ(checker->CreateArrayType(checker->GlobalObjectType()), mutableArray);
        EXPECT_FALSE(relation->IsIdenticalTo(mutableArray, readonlyArray));
        EXPECT_TRUE(relation->IsSubtypeOf(mutableArray, readonlyArray));
        EXPECT_FALSE(relation->IsSubtypeOf(readonlyArray, mutableArray));
        checked = true;
    });
    EXPECT_TRUE(checked);
    EXPECT_FALSE(Checker()->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, EnumRelationQueriesDoNotChangeExpressionMetadata)
{
    InitializeChecker("enum_assignment_judgment.ets", R"(
        enum Text { A = 'a', B = 'b' }
        function extract(value: Text): string { return value; }
    )");
    auto *function = Checker()->Binder()->Program()->Ast()->FindChild([](ir::AstNode *node) {
        return node->IsScriptFunction() && node->AsScriptFunction()->Id() != nullptr &&
               node->AsScriptFunction()->Id()->Name().Is("extract");
    });
    ASSERT_NE(function, nullptr);
    auto *statement = function->FindChild([](ir::AstNode *node) { return node->IsReturnStatement(); });
    ASSERT_NE(statement, nullptr);
    // The fixture runs post-check lowering, so inspect the enum receiver kept
    // inside the generated valueOf call.
    auto *value = statement->FindChild(
        [](ir::AstNode *node) { return node->IsIdentifier() && node->AsIdentifier()->Name().Is("value"); });
    ASSERT_NE(value, nullptr);
    auto *expression = value->AsExpression();
    ASSERT_TRUE(expression->TsType()->IsEnumType());
    auto *expressionType = expression->TsType();
    for (int attempt = 0; attempt < 2; ++attempt) {
        EXPECT_EQ(
            Checker()->Relation()->GetAssignmentResult(expression->TsType(), Checker()->GlobalBuiltinStringType()),
            checker::AssignmentResult::ACCEPTED);
        EXPECT_EQ(expression->TsType(), expressionType);
    }
    EXPECT_FALSE(Checker()->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, ReadonlyObjectDoesNotQualifyPublishedTypeAtExpansionLimit)
{
    InitializeChecker("readonly_expansion.ets",
                      "class Cell<T> { value: T; constructor(value: T) { this.value = value; } }");
    auto *checker = Checker();
    auto *base = FindClassType(checker->Binder(), "Cell")->AsObjectType();
    checker::Substitution substitution {
        {base->TypeArguments()[0]->AsTypeParameter(), checker->GlobalBuiltinStringType()}};
    auto *source = base->Substitute(checker->Relation(), &substitution);
    varbinder::LocalVariable *originalField = source->InstanceFields(checker).at("value");
    auto *plainCopy = base->Substitute(checker->Relation(), &substitution);
    auto *relation = checker->Relation();
    EXPECT_TRUE(relation->IsIdenticalTo(source, plainCopy));
    checker::Type *readonly = nullptr;
    {
        checker::TypeExpansionContext::Scope outer {*checker->ExpansionContext(), base};
        checker::TypeExpansionContext::Scope inner {*checker->ExpansionContext(), base};
        readonly = checker->GetReadonlyType(source);
        EXPECT_NE(readonly, source);
        EXPECT_TRUE(readonly->HasTypeFlag(checker::TypeFlag::READONLY));
        EXPECT_FALSE(source->HasTypeFlag(checker::TypeFlag::READONLY));
    }
    EXPECT_EQ(source->InstanceFields(checker).at("value"), originalField);
    EXPECT_FALSE(originalField->HasFlag(varbinder::VariableFlags::READONLY));
    EXPECT_TRUE(relation->IsIdenticalTo(source, plainCopy));
    EXPECT_FALSE(relation->IsIdenticalTo(source, readonly));
    EXPECT_TRUE(relation->IsSubtypeOf(source, readonly));
    EXPECT_FALSE(relation->IsSubtypeOf(readonly, source));
}

TEST_F(GlobalObjectTypeTest, UnpublishedAliasDoesNotPoisonAssignmentCache)
{
    InitializeChecker("unpublished_alias.ets", "");
    auto *checker = Checker();
    auto *source = checker->GlobalBuiltinStringType();
    auto *alias = checker->CreateTypeAliasType("Unpublished", nullptr, true);
    EXPECT_FALSE(checker->Relation()->IsAssignableTo(source, alias));
    alias->SetTargetType(checker::CreateUnionType(checker, {source, checker->GlobalUndefinedType()}));
    EXPECT_TRUE(checker->Relation()->IsAssignableTo(source, alias));
    EXPECT_TRUE(checker->Relation()->IsAssignableTo(source, alias));
}

TEST_F(GlobalObjectTypeTest, SyntheticNominalIdentityUsesDeclarationIdentity)
{
    InitializeChecker("synthetic_nominal.ets", "");
    auto *checker = Checker();
    auto create = [&](checker::ObjectType *base = nullptr) {
        return Allocator()->New<checker::ObjectType>(checker->Types(), Allocator(), "Synthetic", "Synthetic", nullptr,
                                                     checker::ObjectFlags::CLASS, nullptr, false,
                                                     checker::TypeFlag::NONE, base);
    };
    auto *first = create();
    auto *second = create();
    auto *view = create(first);
    auto *relation = checker->Relation();
    for (int attempt = 0; attempt < 2; ++attempt) {
        EXPECT_FALSE(relation->IsIdenticalTo(first, second));
        EXPECT_FALSE(relation->IsIdenticalTo(second, first));
        EXPECT_FALSE(relation->IsSubtypeOf(first, second));
        EXPECT_FALSE(relation->IsSubtypeOf(second, first));
        EXPECT_TRUE(relation->IsIdenticalTo(first, view));
        EXPECT_TRUE(relation->IsIdenticalTo(view, first));
    }
}

TEST_F(GlobalObjectTypeTest, FunctionSubtypingPreservesArityAndTupleParameters)
{
    bool checked = false;
    InitializeChecker("function_domains.ets", R"(
        type TupleCallback = (...values: [string]) => int;
        type EmptyCallback = () => int;
        type IntegerCallback = (value: int) => int;
    )",
                      [&](public_lib::Context *context) {
                          auto *checker = context->GetChecker();
                          auto *tuple = FindTypeAlias(checker, "TupleCallback");
                          auto *empty = FindTypeAlias(checker, "EmptyCallback");
                          auto *integer = FindTypeAlias(checker, "IntegerCallback");
                          ASSERT_TRUE(tuple->IsArrowType());
                          ASSERT_TRUE(empty->IsArrowType());
                          ASSERT_TRUE(integer->IsArrowType());
                          auto *relation = checker->Relation();
                          for (int attempt = 0; attempt < 2; ++attempt) {
                              EXPECT_FALSE(relation->IsSubtypeOf(tuple, empty));
                              EXPECT_TRUE(relation->IsSubtypeOf(empty, integer));
                              EXPECT_FALSE(relation->IsSubtypeOf(tuple, integer));
                          }
                          checked = true;
                      });
    EXPECT_TRUE(checked);
}

TEST_F(GlobalObjectTypeTest, RuntimeArrayProjectionUsesResolvedElementsAndFullDimensions)
{
    checker::GlobalTypeContext types(Allocator());
    checker::RuntimeTypeQuery query(types);
    auto *integer = types.GlobalTypes()->GlobalIntType();
    auto *inner = types.InternArray(integer, true).first;
    checker::TypeAliasType alias(types, Allocator(), "Row", nullptr);
    alias.SetTargetType(inner);
    auto *matrix = types.InternArray(&alias, false).first;
    auto const &view = query.Get(matrix);
    EXPECT_EQ(view.rank, 2U);
    EXPECT_EQ(view.name.Mutf8(), "i32[][]");
    EXPECT_EQ(compiler::EncodeRuntimeType(view).GetDescriptor(), "[[I");
    ASSERT_EQ(view.members.size(), 1U);
    EXPECT_EQ(view.members[0], &query.Get(integer));
    EXPECT_EQ(&view, &query.Get(matrix));
    EXPECT_EQ(&query.Get(&alias), &query.Get(inner));
    checker::TypeParameter parameter(types, nullptr, matrix);
    EXPECT_EQ(&query.Get(&parameter), &view);
    EXPECT_EQ(checker::TypePrinter::ToString(matrix), "FixedArray<ValueArray<int>>");
}

TEST_F(GlobalObjectTypeTest, RuntimeNominalIdentityDoesNotConflateSyntheticDeclarations)
{
    checker::GlobalTypeContext types(Allocator());
    checker::ObjectType first(types, Allocator(), "A", "first.A", nullptr, checker::ObjectFlags::CLASS);
    checker::ObjectType second(types, Allocator(), "A", "second.A", nullptr, checker::ObjectFlags::CLASS);
    checker::ObjectType sameRecord(types, Allocator(), "A", "first.A", nullptr, checker::ObjectFlags::CLASS);
    checker::RuntimeTypeQuery query(types);
    EXPECT_FALSE(query.Get(&first) == query.Get(&second));
    EXPECT_TRUE(query.Get(&first) == query.Get(&sameRecord));
    EXPECT_EQ(compiler::EncodeRuntimeType(query.Get(&first)).GetDescriptor(), "Lfirst/A;");
}

TEST_F(GlobalObjectTypeTest, RuntimeProjectionInvalidationKeepsPublishedValuesAlive)
{
    checker::GlobalTypeContext types(Allocator());
    checker::RuntimeTypeQuery query(types);
    checker::TypeAliasType pending(types, Allocator(), "Pending", nullptr);
    auto const &opaque = query.Get(&pending);
    EXPECT_EQ(opaque.kind, checker::RuntimeType::Kind::ANY);
    pending.SetTargetType(types.GlobalTypes()->GlobalIntType());
    EXPECT_EQ(query.Get(&pending).primitive, checker::TypeFlag::INT);
    checker::TypeParameter parameter(types, nullptr, types.GlobalTypes()->GlobalIntType());
    auto const &before = query.Get(&parameter);
    checker::TypeParameter replacement(types, nullptr, types.GlobalTypes()->GlobalLongType());
    query.Invalidate();
    EXPECT_EQ(query.Get(&replacement).primitive, checker::TypeFlag::LONG);
    EXPECT_EQ(query.Get(&parameter).primitive, checker::TypeFlag::INT);
    EXPECT_EQ(before.primitive, checker::TypeFlag::INT);
    EXPECT_EQ(opaque.kind, checker::RuntimeType::Kind::ANY);
}

TEST_F(GlobalObjectTypeTest, RuntimeReturnProjectionDistinguishesReachableAndNonreturningResults)
{
    auto *checker = Checker();
    checker::RuntimeTypeQuery query(checker->Types());
    auto use = checker::RuntimeTypeUse::RETURN;
    EXPECT_EQ(query.Get(checker->GlobalVoidType(), use).name.Mutf8(), "void");
    EXPECT_EQ(query.Get(checker->GlobalUndefinedType(), use).name.Mutf8(), "N");
    EXPECT_EQ(query.Get(checker->GlobalNeverType(), use).name.Mutf8(), "novalue");
    EXPECT_EQ(query.Get(checker->GlobalNeverType()).name.Mutf8(), "N");
    checker::TypeAliasType stop(checker->Types(), Allocator(), "Stop", nullptr);
    stop.SetTargetType(checker->GlobalNeverType());
    EXPECT_EQ(query.Get(&stop, use).name.Mutf8(), "novalue");
    EXPECT_EQ(query.Get(checker->GlobalUndefinedType()).kind, checker::RuntimeType::Kind::UNDEFINED);
    EXPECT_EQ(query.Get(checker->GlobalNeverType()).kind, checker::RuntimeType::Kind::UNDEFINED);
    EXPECT_EQ(query.Get(&stop, use).kind, checker::RuntimeType::Kind::NON_RETURNING);
    EXPECT_FALSE(checker->Relation()->IsSubtypeOf(checker->GlobalUndefinedType(), checker->GlobalNeverType()));
    checker::TypeParameter parameter(checker->Types(), nullptr, checker->GlobalNeverType());
    // A source-empty generic result still uses its declaration's reference slot.
    EXPECT_TRUE(checker->Relation()->IsSubtypeOf(&parameter, checker->GlobalNeverType()));
    EXPECT_EQ(query.Get(&parameter, use).kind, checker::RuntimeType::Kind::UNDEFINED);
    EXPECT_EQ(query.Get(&parameter, use).name.Mutf8(), "N");
}

TEST_F(GlobalObjectTypeTest, RuntimeDeclarationProjectionPreservesGenericReferenceSlots)
{
    InitializeChecker("_.ets", "function main() {}\n");
    auto *checker = Checker();
    checker::RuntimeTypeQuery query(checker->Types());
    auto parameterUse = checker::RuntimeTypeUse::DECLARATION_PARAMETER;
    auto returnUse = checker::RuntimeTypeUse::DECLARATION_RETURN;
    auto *boxed = checker->GlobalIntBuiltinType();
    checker::TypeParameter parameter(checker->Types(), nullptr, boxed);
    EXPECT_EQ(query.Get(boxed, parameterUse).name.Mutf8(), "i32");
    EXPECT_EQ(query.Get(boxed, returnUse).name.Mutf8(), "i32");
    EXPECT_EQ(&query.Get(&parameter, parameterUse), &query.Get(boxed));
    EXPECT_EQ(&query.Get(&parameter, returnUse), &query.Get(boxed));
    EXPECT_EQ(query.Get(checker->GlobalUndefinedType(), returnUse).name.Mutf8(), "void");
    EXPECT_EQ(query.Get(checker->GlobalNeverType(), returnUse).name.Mutf8(), "novalue");
    EXPECT_EQ(query.Get(checker->GlobalUndefinedType(), parameterUse).name.Mutf8(), "N");
}

TEST_F(GlobalObjectTypeTest, RuntimeNullIsRetainedUnlessTheErasedBoundIncludesIt)
{
    InitializeChecker("_.ets", "function main() {}\n");
    auto *checker = Checker();
    auto *any = checker->GlobalAnyType();
    auto *nullType = checker->GlobalNullType();
    checker::TypeParameter parameter(checker->Types(), nullptr, any);
    checker::RuntimeTypeQuery query(checker->Types());
    auto *erased = checker::CreateUnionType(checker, {&parameter, nullType});
    EXPECT_EQ(&query.Get(erased), &query.Get(any));
    // Explicit nullable signatures retain Null. Collapsing it into Object would
    // change runtime signature identity.
    auto *nullableObject = checker::CreateUnionType(checker, {checker->GlobalObjectType(), nullType});
    EXPECT_EQ(query.Get(nullableObject).kind, checker::RuntimeType::Kind::UNION);
    EXPECT_EQ(query.Get(nullableObject).members.size(), 2U);
    auto *specific = checker::CreateUnionType(checker, {checker->GlobalIntBuiltinType(), nullType});
    EXPECT_EQ(query.Get(specific).kind, checker::RuntimeType::Kind::UNION);
    EXPECT_EQ(query.Get(specific).members.size(), 2U);
}

TEST_F(GlobalObjectTypeTest, RuntimeArraySubtypeDistributesOverUnionAndIncludesObject)
{
    InitializeChecker("_.ets", "class A {} class B {} function main() {}\n");
    auto *checker = Checker();
    auto *strings = checker->CreateArrayType(checker->GlobalBuiltinStringType());
    auto *integers = checker->CreateArrayType(checker->GlobalIntBuiltinType());
    auto *objects = checker->CreateArrayType(checker->GlobalObjectType());
    auto *both = checker::CreateUnionType(checker, {strings, integers});
    EXPECT_TRUE(checker->Relation()->IsRuntimeSubtypeOf(both, objects));
    EXPECT_TRUE(checker->Relation()->IsRuntimeSubtypeOf(both, checker->GlobalObjectType()));
    EXPECT_FALSE(checker->Relation()->IsRuntimeSubtypeOf(objects, strings));
    auto *values = checker->CreateArrayType(checker->GlobalIntType(), true);
    EXPECT_FALSE(checker->Relation()->IsRuntimeSubtypeOf(values, objects));
    checker::ObjectType marker(checker->Types(), Allocator(), "Marker", "Marker", nullptr,
                               checker::ObjectFlags::INTERFACE);
    EXPECT_FALSE(checker->Relation()->IsRuntimeSubtypeOf(strings, &marker));
}

TEST_F(GlobalObjectTypeTest, RuntimeDescriptorsAgreeWithAssemblerIncludingNestedArraysAndUnions)
{
    InitializeChecker("_.ets", "function main() {}\n");
    auto *checker = Checker();
    checker::RuntimeTypeQuery query(checker->Types());
    auto verify = [&](checker::Type const *type) {
        auto const &view = query.Get(type);
        auto encoded = pandasm::Type::FromName(view.name.Mutf8());
        EXPECT_EQ(compiler::EncodeRuntimeType(view).GetDescriptor(), encoded.GetDescriptor());
    };
    verify(checker->GlobalIntType());
    verify(checker->GlobalBooleanType());
    verify(checker->GlobalVoidType());
    verify(checker->GlobalBuiltinStringType());
    verify(checker->GlobalAnyType());
    verify(checker->GlobalNeverType());
    auto *strings = checker->CreateArrayType(checker->GlobalBuiltinStringType());
    verify(checker->CreateArrayType(strings));
    verify(checker::CreateUnionType(checker, {strings, checker->GlobalBooleanBuiltinType()}));
}

TEST_F(GlobalObjectTypeTest, RecursiveArrayProjectionIsFiniteAndIndependentOfQueryRoot)
{
    checker::GlobalTypeContext types(Allocator());
    checker::RuntimeTypeQuery query(types);
    checker::TypeAliasType recursive(types, Allocator(), "Recursive", nullptr, true);
    auto *array = types.InternArray(&recursive, false).first;
    recursive.SetTargetType(array);
    auto const &aliasView = query.Get(&recursive);
    auto const &arrayView = query.Get(array);
    EXPECT_EQ(aliasView.name.Mutf8(), "Y[]");
    EXPECT_EQ(&aliasView, &arrayView);
    EXPECT_EQ(compiler::EncodeRuntimeType(query.Get(&recursive)).GetDescriptor(), "[LY;");
    EXPECT_EQ(recursive.GetTargetType(), array);
    EXPECT_EQ(array->ElementType(), &recursive);
}

TEST_F(GlobalObjectTypeTest, ArrayConstructorArityIsIndependentOfRepresentationRank)
{
    auto *checker = Checker();
    auto *row = checker->Types().InternArray(checker->GlobalIntType(), true).first;
    auto *matrix = checker->Types().InternArray(row, false).first;
    auto *outerOnly = checker->CreateBuiltinArraySignature(matrix, 1U);
    auto *allDimensions = checker->CreateBuiltinArraySignature(matrix, 2U);
    EXPECT_NE(outerOnly, allDimensions);
    EXPECT_EQ(outerOnly->Params().size(), 1U);
    EXPECT_EQ(allDimensions->Params().size(), 2U);
    EXPECT_NE(outerOnly->InternalName(), allDimensions->InternalName());
    EXPECT_EQ(checker->CreateBuiltinArraySignature(matrix, 1U), outerOnly);
    checker::RuntimeTypeQuery query(checker->Types());
    EXPECT_EQ(query.Get(matrix).rank, 2U);
    EXPECT_EQ(query.GetArrayConstructor(matrix, 1U).type, &query.Get(matrix));
    EXPECT_EQ(query.GetArrayConstructor(matrix, 2U).type, &query.Get(matrix));
}

TEST_F(GlobalObjectTypeTest, RuntimeProjectionDoesNotReuseAnEarlierDeclarationHierarchy)
{
    InitializeChecker("_.ets", "function main() {}\n");
    auto *checker = Checker();
    auto &types = checker->Types();
    auto flags = checker::ObjectFlags::CLASS;
    auto *parent = Allocator()->New<checker::ObjectType>(types, Allocator(), "P", "P", nullptr, flags);
    auto *replacementParent = Allocator()->New<checker::ObjectType>(types, Allocator(), "Q", "Q", nullptr, flags);
    auto *before = Allocator()->New<checker::ObjectType>(types, Allocator(), "A", "A", nullptr, flags);
    auto *after = Allocator()->New<checker::ObjectType>(types, Allocator(), "A", "A", nullptr, flags);
    parent->SetSuperType(checker->GlobalObjectType());
    replacementParent->SetSuperType(checker->GlobalObjectType());
    before->SetSuperType(parent);
    after->SetSuperType(replacementParent);
    checker::RuntimeTypeQuery query(types);
    auto const &published = query.Get(before);
    EXPECT_TRUE(checker->Relation()->IsRuntimeSubtypeOf(before, parent));
    query.Invalidate();
    auto const &replacement = query.Get(after);
    EXPECT_NE(&published, &replacement);
    EXPECT_TRUE(published == replacement);
    EXPECT_TRUE(checker->Relation()->IsRuntimeSubtypeOf(after, replacementParent));
    EXPECT_FALSE(checker->Relation()->IsRuntimeSubtypeOf(after, parent));
    EXPECT_EQ(published.nominal, before);
}

TEST_F(GlobalObjectTypeTest, BuiltinAndLiteralRuntimeViewsDoNotBecomeRecursionCuts)
{
    InitializeChecker("_.ets", "function main() {}\n");
    auto *checker = Checker();
    checker::RuntimeTypeQuery query(checker->Types());
    auto const &string = query.Get(checker->GlobalBuiltinStringType());
    auto const &bigint = query.Get(checker->GlobalBuiltinBigIntType());
    EXPECT_EQ(string.kind, checker::RuntimeType::Kind::NOMINAL);
    EXPECT_EQ(bigint.kind, checker::RuntimeType::Kind::NOMINAL);
    EXPECT_FALSE(string == bigint);
    EXPECT_EQ(&query.Get(checker->CreateStringLiteralType("literal")), &string);
    EXPECT_EQ(&query.Get(checker->GlobalBigIntType()), &bigint);
}

TEST_F(GlobalObjectTypeTest, RuntimeUnionOfUndefinedBoundsRetainsUndefinedRepresentation)
{
    InitializeChecker("_.ets", "function main() {}\n");
    auto *checker = Checker();
    auto *left = Allocator()->New<checker::TypeParameter>(checker->Types());
    auto *right = Allocator()->New<checker::TypeParameter>(checker->Types());
    left->SetConstraintType(checker->GlobalUndefinedType());
    right->SetConstraintType(checker->GlobalUndefinedType());
    auto *source = checker::CreateUnionType(checker, {left, right});
    ASSERT_TRUE(source->IsUnionType());
    checker::RuntimeTypeQuery query(checker->Types());
    EXPECT_EQ(query.Get(source).name.Mutf8(), "N");
    EXPECT_EQ(compiler::EncodeRuntimeType(query.Get(checker->GlobalNeverType(), checker::RuntimeTypeUse::RETURN))
                  .GetDescriptor(),
              "X");
}

TEST_F(GlobalObjectTypeTest, RuntimeQueryNamesDoNotAllocateInFrontendHeap)
{
    checker::GlobalTypeContext types(Allocator());
    std::array<checker::Type *, 16> arrays {};
    checker::Type *element = types.GlobalTypes()->GlobalIntType();
    for (auto &array : arrays) {
        array = types.InternArray(element, false).first;
        element = array;
    }
    auto const allocated = EHeap::AllocatedSize();
    checker::RuntimeTypeQuery query(types);
    auto const &first = query.Get(arrays.front());
    for (auto *array : arrays) {
        query.Get(array);
        query.GetArrayConstructor(array, 1U);
    }
    // Code-generation queries run under their own lock while other workers
    // can allocate checker metadata. Their cache must own its names without
    // allocating in that separately synchronized frontend heap, even on a miss.
    EXPECT_EQ(EHeap::AllocatedSize(), allocated);
    EXPECT_EQ(first.name.Mutf8(), "i32[]");
}

TEST_F(GlobalObjectTypeTest, RuntimeQueriesPublishOnceDuringParallelCodeGeneration)
{
    checker::GlobalTypeContext types(Allocator());
    auto *row = types.InternArray(types.GlobalTypes()->GlobalIntType(), true).first;
    auto *matrix = types.InternArray(row, false).first;
    std::array<checker::RuntimeType const *, 8> views {};
    std::array<checker::RuntimeArrayConstructor const *, 8> constructors {};
    std::vector<std::thread> workers;
    for (size_t i = 0; i < views.size(); ++i) {
        workers.emplace_back([&, i]() {
            checker::RuntimeTypeQuery query(types);
            for (size_t repeat = 0; repeat < 100; ++repeat) {
                views[i] = &query.Get(matrix);
                constructors[i] = &query.GetArrayConstructor(matrix, 1U);
            }
        });
    }
    for (auto &worker : workers)
        worker.join();
    for (size_t i = 0; i < views.size(); ++i) {
        EXPECT_EQ(views[i], views[0]);
        EXPECT_EQ(constructors[i], constructors[0]);
    }
    EXPECT_EQ(views[0]->name.Mutf8(), "i32[][]");
    EXPECT_EQ(constructors[0]->dimensions, 1U);
}

TEST_F(GlobalObjectTypeTest, RuntimeHierarchyQueriesTerminateOnUnpublishedInheritanceCycles)
{
    InitializeChecker("_.ets", "function main() {}\n");
    auto *checker = Checker();
    auto &types = checker->Types();
    auto flags = checker::ObjectFlags::CLASS;
    auto *first = Allocator()->New<checker::ObjectType>(types, Allocator(), "A", "A", nullptr, flags);
    auto *second = Allocator()->New<checker::ObjectType>(types, Allocator(), "B", "B", nullptr, flags);
    auto *other = Allocator()->New<checker::ObjectType>(types, Allocator(), "C", "C", nullptr, flags);
    first->SetSuperType(second);
    second->SetSuperType(first);
    EXPECT_FALSE(checker->Relation()->IsRuntimeSubtypeOf(first, other));
}

TEST_F(GlobalObjectTypeTest, TypePrinterDistinguishesLiteralRepresentationsFromNominalBuiltins)
{
    InitializeChecker("_.ets", "function main() {}\n");
    auto *checker = Checker();
    auto *string = checker->GlobalBuiltinStringType();
    auto *bigint = checker->GlobalBuiltinBigIntType();
    EXPECT_EQ(checker::TypePrinter::ToString(string), string->Name().Utf8());
    EXPECT_EQ(checker::TypePrinter::ToString(bigint), bigint->Name().Utf8());
    EXPECT_EQ(checker::TypePrinter::ToString(checker->GetGlobalTypesHolder()->GlobalStringBuiltinType()), "String");
    EXPECT_EQ(checker::TypePrinter::ToString(checker->GetGlobalTypesHolder()->GlobalBigIntBuiltinType()), "BigInt");
    EXPECT_EQ(checker::TypePrinter::ToString(checker->CreateStringLiteralType("literal")), "\"literal\"");
}

TEST_F(GlobalObjectTypeTest, HierarchyConstructionDoesNotSnapshotUnfinishedAncestors)
{
    InitializeChecker("_.ets", "class GraphRoot {} class GraphMiddle {} class GraphLeaf {}");
    auto *checker = Checker();
    auto create = [&](char const *name) {
        auto *declaration = FindClassType(checker->Binder(), name)->AsObjectType()->GetDeclNode();
        return checker->CreateObjectType(declaration, checker::ObjectFlags::CLASS);
    };
    auto *root = create("GraphRoot");
    auto *middle = create("GraphMiddle");
    auto *leaf = create("GraphLeaf");
    root->SetSuperType(checker->GlobalObjectType());
    // All edges are construction inputs. No relation judgment is made until the
    // whole graph is complete, but a child may be linked before its parent.
    leaf->SetSuperType(middle);
    middle->SetSuperType(root);
    EXPECT_TRUE(checker->Relation()->IsSubtypeOf(leaf, root));
    EXPECT_TRUE(checker->Relation()->IsSubtypeOf(leaf, root));
    EXPECT_FALSE(checker->Relation()->IsSubtypeOf(root, leaf));
}

TEST_F(GlobalObjectTypeTest, SyntheticOverloadGroupRetainsItsExplicitDeclaration)
{
    InitializeChecker("_.ets", R"(
        class OwnOverload {
            readInt(value: int): int { return value; }
            readString(value: string): string { return value; }
            overload read { readInt, readString }
        }
    )");
    auto *checker = Checker();
    auto *owner = FindClassType(checker->Binder(), "OwnOverload")->AsObjectType();
    auto *declaration = owner->GetOwnProperty<checker::PropertyType::INSTANCE_DECL>(checker, "read");
    ASSERT_NE(declaration, nullptr);
    auto *group = owner->CreateSyntheticVarFromEverySignature(checker, "read",
                                                              checker::PropertySearchFlags::SEARCH_INSTANCE_METHOD);
    ASSERT_NE(group, nullptr);
    EXPECT_EQ(group->Declaration(), declaration->Declaration());
    EXPECT_TRUE(group->HasFlag(varbinder::VariableFlags::SYNTHETIC | varbinder::VariableFlags::OVERLOAD));
    ASSERT_TRUE(group->TsType()->IsMethodType());
    EXPECT_EQ(group->TsType()->AsMethodType()->CallSignatures().size(), 2U);
}

// These adapter symbols retain the SDK wire encoding, not core enum bits.
extern "C" checker::ObjectFlags E2pToIrObjectFlags(uint64_t flags);
extern "C" uint64_t IrToE2pObjectFlags(checker::ObjectFlags flags);

TEST_F(GlobalObjectTypeTest, PluginObjectFlagsDoNotDependOnCoreEnumSizeOrOrder)
{
    constexpr uint64_t LEGACY_REQUIRED = 1ULL << 14U;
    constexpr uint64_t LEGACY_ARRAY = 1ULL << 26U;
    constexpr uint64_t LEGACY_INCOMPLETE = 1ULL << 11U;
    constexpr uint64_t LEGACY_READONLY = 1ULL << 15U;
    EXPECT_EQ(E2pToIrObjectFlags(LEGACY_ARRAY), checker::ObjectFlags::BUILTIN_ARRAY);
    EXPECT_EQ(IrToE2pObjectFlags(checker::ObjectFlags::BUILTIN_ARRAY), LEGACY_ARRAY);
    EXPECT_EQ(E2pToIrObjectFlags(LEGACY_REQUIRED | LEGACY_INCOMPLETE | LEGACY_READONLY), checker::ObjectFlags::NO_OPTS);
}

TEST_F(GlobalObjectTypeTest, ParameterViewsShareOnePublishedBoundWithoutCachingConstructionFallbacks)
{
    InitializeChecker("_.ets", "");
    auto *checker = Checker();
    auto *parameter = Allocator()->New<checker::TypeParameter>(checker->Types());
    auto *view = Allocator()->New<checker::TypeParameter>(checker->Types(), parameter, true);
    auto *bound = checker->GlobalBuiltinStringType();
    ASSERT_EQ(parameter->GetConstraintType(), nullptr);
    EXPECT_EQ(view->GetOriginal(), parameter);
    EXPECT_TRUE(view->AllowsUnsafeVariance());
    EXPECT_FALSE(parameter->AllowsUnsafeVariance());
    EXPECT_TRUE(checker->Relation()->IsIdenticalTo(parameter, view));
    EXPECT_FALSE(checker->Relation()->IsSubtypeOf(view, bound));
    EXPECT_EQ(checker->GetMemberLookupType(view), checker->GlobalTypeError());
    auto *optional = checker::CreateUnionType(checker, {view, checker->GlobalUndefinedType()});
    checker::RuntimeTypeQuery query(checker->Types());
    auto const &provisional = query.Get(optional);
    EXPECT_EQ(provisional.kind, checker::RuntimeType::Kind::ANY);
    EXPECT_FALSE(checker->Relation()->IsSubtypeOf(checker->GetMemberLookupType(optional), bound));

    parameter->SetConstraintType(bound);
    parameter->SetDefaultType(bound);
    EXPECT_EQ(view->GetConstraintType(), bound);
    EXPECT_EQ(view->GetDefaultType(), bound);
    EXPECT_TRUE(checker->Relation()->IsSubtypeOf(view, bound));
    EXPECT_TRUE(checker->Relation()->IsSubtypeOf(parameter, bound));
    EXPECT_EQ(checker->GetMemberLookupType(view), bound);
    auto *expected = checker::CreateUnionType(checker, {bound, checker->GlobalUndefinedType()});
    EXPECT_TRUE(checker->Relation()->IsIdenticalTo(checker->GetMemberLookupType(optional), expected));
    EXPECT_TRUE(query.Get(optional) == query.Get(expected));
    EXPECT_EQ(provisional.kind, checker::RuntimeType::Kind::ANY);
    EXPECT_TRUE(checker->Relation()->IsIdenticalTo(parameter, view));
    EXPECT_FALSE(checker->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, RecursiveUnionArrayProjectionDoesNotDependOnQueryRoot)
{
    InitializeChecker("_.ets", "");
    auto *checker = Checker();
    auto *alias = checker->CreateTypeAliasType("RecursiveValue", nullptr, true);
    auto *array = checker->CreateArrayType(alias, false);
    auto *body = checker::CreateUnionType(checker, {checker->GlobalBuiltinStringType(), array});
    alias->SetTargetType(body);
    checker::RuntimeTypeQuery query(checker->Types());
    auto aliasName = query.Get(alias).name.Mutf8();
    auto arrayName = query.Get(array).name.Mutf8();
    EXPECT_TRUE(query.GetArrayElement(array) == query.Get(checker->GlobalObjectType()));
    ASSERT_EQ(query.Get(alias).kind, checker::RuntimeType::Kind::UNION);
    EXPECT_TRUE(std::any_of(query.Get(alias).members.begin(), query.Get(alias).members.end(),
                            [&](auto *member) { return *member == query.Get(array); }));
    auto *matrix = checker->CreateArrayType(array, false);
    EXPECT_EQ(query.Get(matrix).rank, 2U);
    query.Invalidate();
    EXPECT_EQ(query.Get(array).name.Mutf8(), arrayName);
    EXPECT_EQ(query.Get(alias).name.Mutf8(), aliasName);
    EXPECT_EQ(query.Get(matrix).rank, 2U);
    EXPECT_TRUE(query.GetArrayElement(array) == query.Get(checker->GlobalObjectType()));
    EXPECT_FALSE(checker->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, UtilityProjectionPreservesCompositionAndSubstitution)
{
    InitializeChecker(
        "utility_views.ets", "class Cell<T> { value: T | null | undefined = undefined; }",
        [&](public_lib::Context *context) {
            auto *checker = context->GetChecker();
            auto *declaration = FindClassType(checker->Binder(), "Cell")->AsObjectType();
            auto *string = checker->GlobalBuiltinStringType();
            checker::Substitution substitution {{declaration->TypeArguments()[0]->AsTypeParameter(), string}};
            auto *applied = declaration->Substitute(checker->Relation(), &substitution);
            auto *openRequired = checker->HandleRequiredType(declaration)->AsObjectType();
            auto *specialized = openRequired->Substitute(checker->Relation(), &substitution);
            auto *required = checker->HandleRequiredType(applied)->AsObjectType();
            EXPECT_EQ(specialized, required);
            EXPECT_TRUE(
                checker->Relation()->IsIdenticalTo(required->InstanceFields(checker).at("value")->TsType(), string));

            auto *partialRoot = checker->CreatePartialType(checker->GlobalObjectType())->AsObjectType();
            EXPECT_NE(partialRoot->SuperType(), partialRoot);
            EXPECT_EQ(partialRoot->SuperType(), checker->GlobalObjectType());
            auto *partial = checker->CreatePartialType(applied);
            EXPECT_EQ(checker->CreatePartialType(partial), partial);
            ExpectValidParents(partial->AsObjectType()->GetDeclNode());
            auto *readonlyPartial = checker->GetReadonlyType(partial)->AsObjectType();
            auto *partialReadonly = checker->CreatePartialType(checker->GetReadonlyType(applied))->AsObjectType();
            EXPECT_EQ(readonlyPartial, partialReadonly);
            EXPECT_TRUE(
                partialReadonly->InstanceFields(checker).at("value")->HasFlag(varbinder::VariableFlags::READONLY));
            EXPECT_FALSE(applied->InstanceFields(checker).at("value")->HasFlag(varbinder::VariableFlags::READONLY));

            auto *optionalRequired = checker->CreatePartialType(required)->AsObjectType();
            auto *optionalField = optionalRequired->InstanceFields(checker).at("value")->TsType();
            EXPECT_FALSE(!Checker()->Relation()->IsDisjointFromNull(optionalField));
            EXPECT_TRUE(!Checker()->Relation()->IsDisjointFromUndefined(optionalField));
            auto *requiredPartial = checker->HandleRequiredType(partial)->AsObjectType();
            EXPECT_FALSE(!Checker()->Relation()->IsDisjointFromNullish(
                requiredPartial->InstanceFields(checker).at("value")->TsType()));
            EXPECT_FALSE(checker->Relation()->IsIdenticalTo(optionalRequired, partial));
            EXPECT_FALSE(checker->Relation()->IsSubtypeOf(partial, optionalRequired));
            EXPECT_FALSE(checker->IsAnyError());
        });
}

TEST_F(GlobalObjectTypeTest, InsertingOneMemberDoesNotCompleteTheObject)
{
    InitializeChecker("member_completion.ets", "class Pair { left: int = 1; right: int = 2; }");
    auto *checker = Checker();
    auto *declaration = FindClassType(checker->Binder(), "Pair")->AsObjectType();
    auto *pending = checker->CreateObjectType(declaration->GetDeclNode(), declaration->GetObjectFlags());
    pending->SetVariable(declaration->Variable());
    varbinder::LocalVariable *left = declaration->InstanceFields(checker).at("left");
    checker::ObjectMemberQuery(checker).Insert(pending, checker::PropertyType::INSTANCE_FIELD, left);
    EXPECT_FALSE(checker::ObjectMemberQuery(checker).IsComplete(pending));
    EXPECT_NE(pending->InstanceFields(checker).find("right"), pending->InstanceFields(checker).end());
    EXPECT_TRUE(checker::ObjectMemberQuery(checker).IsComplete(pending));
}

TEST_F(GlobalObjectTypeTest, MemberSnapshotsAndWarmApplicationsFollowDeclarationReplacement)
{
    InitializeChecker("member_versions.ets", "class Slot<T> { value: T | undefined; }");
    auto *checker = Checker();
    auto *source = FindClassType(checker->Binder(), "Slot")->AsObjectType();
    auto *warm =
        checker::InstantiateType(
            checker, source, ArenaVector<checker::Type *>({checker->GlobalBuiltinStringType()}, Allocator()->Adapter()),
            source->GetDeclNode()->Start())
            ->AsObjectType();
    auto const &before = warm->InstanceFields(checker);
    ASSERT_NE(before.find("value"), before.end());
    auto const &sourceBefore = source->InstanceFields(checker);
    varbinder::LocalVariable *original = sourceBefore.at("value");
    auto *replacement = original->Copy(Allocator(), original->Declaration());
    replacement->SetTsType(checker->GlobalIntType());
    checker::ObjectMemberQuery(checker).Insert(source, checker::PropertyType::INSTANCE_FIELD, replacement);
    EXPECT_NE(before.find("value"), before.end());
    EXPECT_NE(sourceBefore.find("value"), sourceBefore.end());
    EXPECT_EQ(warm->InstanceFields(checker).at("value")->TsType(), checker->GlobalIntType());
    EXPECT_NE(before.at("value")->TsType(), checker->GlobalIntType());
    EXPECT_EQ(sourceBefore.at("value"), original);
    auto *cold =
        checker::InstantiateType(
            checker, source, ArenaVector<checker::Type *>({checker->GlobalIntBuiltinType()}, Allocator()->Adapter()),
            source->GetDeclNode()->Start())
            ->AsObjectType();
    EXPECT_EQ(cold->InstanceFields(checker).at("value")->TsType(), checker->GlobalIntType());
    EXPECT_EQ(warm->ConstructSignatures(checker).size(), cold->ConstructSignatures(checker).size());
    EXPECT_FALSE(checker->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, LexicalOwnershipDoesNotDependOnTheRequestingClass)
{
    InitializeChecker("lexical_owner.ets", "class Requester {} class Independent {}");
    auto *checker = Checker();
    auto *requester = FindClassType(checker->Binder(), "Requester")->AsObjectType();
    auto *independent = FindClassType(checker->Binder(), "Independent")->AsObjectType();
    auto *owner = independent->EnclosingType();
    ASSERT_NE(owner, requester);
    checker::ScopeContext caller(checker, requester->GetDeclNode()->AsClassDefinition()->Scope());
    EXPECT_EQ(checker->BuildBasicClassProperties(independent->GetDeclNode()->AsClassDefinition()), independent);
    EXPECT_EQ(independent->EnclosingType(), owner);
    EXPECT_FALSE(checker->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, PublishedVarianceDoesNotReadMutableDeclarationSyntax)
{
    InitializeChecker("variance_record.ets", "interface Producer<out T> {} type Applied = Producer<string>;");
    auto *checker = Checker();
    auto *source = FindTypeAlias(checker, "Applied")->AsObjectType()->GetOriginalBaseType();
    auto *narrow = checker::InstantiateType(
        checker, source, ArenaVector<checker::Type *>({checker->GlobalBuiltinStringType()}, Allocator()->Adapter()),
        source->GetDeclNode()->Start());
    auto *wide = checker::InstantiateType(
        checker, source, ArenaVector<checker::Type *>({checker->GlobalObjectType()}, Allocator()->Adapter()),
        source->GetDeclNode()->Start());
    ASSERT_TRUE(checker->Relation()->IsSubtypeOf(narrow, wide));
    auto *parameterSyntax = source->GetTypeParams()->Params()[0];
    parameterSyntax->ClearModifiers(ir::ModifierFlags::OUT);
    parameterSyntax->AddModifiers(ir::ModifierFlags::IN);
    checker::TypeRelation freshRelation(checker);
    EXPECT_TRUE(freshRelation.IsSubtypeOf(narrow, wide));
    EXPECT_FALSE(freshRelation.IsSubtypeOf(wide, narrow));
    EXPECT_FALSE(checker->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, UtilityQualificationPreservesLiteralPayloadAndEnumFamily)
{
    InitializeChecker("qualified_values.ets",
                      "enum QualifiedNumber { A = 1, B = 2 } enum QualifiedText { A = 'a', B = 'b' }");
    auto *checker = Checker();
    auto *literal = checker->CreateStringLiteralType("literal");
    EXPECT_EQ(checker->HandleRequiredType(literal), literal);
    auto *readonlyLiteral = checker->GetReadonlyType(literal);
    ASSERT_TRUE(readonlyLiteral->IsStringLiteralType());
    EXPECT_EQ(readonlyLiteral->AsStringType()->GetValue(), literal->AsStringType()->GetValue());
    EXPECT_TRUE(readonlyLiteral->HasTypeFlag(checker::TypeFlag::READONLY));
    EXPECT_TRUE(checker->GetMemberLookupType(readonlyLiteral)->HasTypeFlag(checker::TypeFlag::READONLY));
    for (auto name : {"QualifiedNumber", "QualifiedText"}) {
        auto *source = FindClassType(checker->Binder(), name);
        auto *view = checker->GetReadonlyType(source);
        EXPECT_EQ(view->IsNumericEnumType(), source->IsNumericEnumType());
        EXPECT_EQ(view->IsStringEnumType(), source->IsStringEnumType());
        EXPECT_TRUE(checker->Relation()->IsRuntimeIdenticalTo(source, view));
    }
    EXPECT_FALSE(checker->IsAnyError());
}

TEST_F(GlobalObjectTypeTest, PendingReadonlyTargetDoesNotAcquireTheRootObjectRule)
{
    InitializeChecker("pending_readonly.ets", "class PendingOwner {}");
    auto *checker = Checker();
    auto *source = FindClassType(checker->Binder(), "PendingOwner")->AsObjectType();
    auto *pending = checker->CreateObjectType(source->GetDeclNode(), checker::ObjectFlags::CLASS);
    pending->SetVariable(source->Variable());
    auto *view = checker->GetReadonlyType(pending);
    EXPECT_FALSE(checker->Relation()->IsSubtypeOf(view, pending));
    pending->SetSuperType(checker->GlobalObjectType());
    pending->MarkHeaderResolved(checker::ObjectFlags::RESOLVED_HEADER);
    checker::CompleteObjectHeaderApplications(checker, pending);
    EXPECT_FALSE(checker->Relation()->IsSubtypeOf(view, pending));
    checker::TypeRelation freshRelation(checker);
    EXPECT_FALSE(freshRelation.IsSubtypeOf(view, pending));
}

TEST_F(GlobalObjectTypeTest, RecheckKeepsCompletedMemberRecordsForEarlierTypeIdentities)
{
    bool checked = false;
    InitializeChecker(
        "member_recheck.ets", R"(
        class MutableShape { value: int = 1; }
        type Projection = Partial<MutableShape>;
        function read(value: MutableShape): int { return value.value; }
    )",
        [&](public_lib::Context *context) {
            auto *checker = context->GetChecker();
            auto *program = context->parserProgram;
            auto *previous = FindClassType(checker->Binder(), "MutableShape")->AsObjectType();
            auto const &members = previous->InstanceFields(checker);
            auto *originalType = members.at("value")->TsType();
            auto *field = members.at("value")->Declaration()->Node()->AsClassProperty();
            auto *annotation =
                checker->ProgramAllocNode<ir::OpaqueTypeNode>(checker->GlobalBuiltinStringType(), Allocator());
            annotation->SetParent(field);
            annotation->SetRange(field->Range());
            field->SetTypeAnnotation(annotation);
            auto *value = checker->ProgramAllocNode<ir::StringLiteral>("changed");
            value->SetParent(field);
            value->SetRange(field->Range());
            field->SetValue(value);
            auto *reader = program->Ast()
                               ->FindChild([](ir::AstNode *node) {
                                   return node->IsScriptFunction() && node->AsScriptFunction()->Id() != nullptr &&
                                          node->AsScriptFunction()->Id()->Name() == "read";
                               })
                               ->AsScriptFunction();
            auto *result =
                checker->ProgramAllocNode<ir::OpaqueTypeNode>(checker->GlobalBuiltinStringType(), Allocator());
            result->SetParent(reader);
            result->SetRange(reader->Range());
            reader->SetReturnTypeAnnotation(result);
            program->SetProgramModified(true);
            ASSERT_TRUE(compiler::Recheck(context->phaseManager, program->Binder(), checker, program->Ast()));
            auto *current = FindClassType(checker->Binder(), "MutableShape")->AsObjectType();
            ASSERT_NE(current, previous);
            EXPECT_FALSE(checker->Relation()->IsIdenticalTo(previous, current));
            EXPECT_FALSE(checker->Relation()->IsIdenticalTo(current, previous));
            EXPECT_EQ(previous->InstanceFields(checker).at("value")->TsType(), originalType);
            EXPECT_EQ(members.at("value")->TsType(), originalType);
            EXPECT_TRUE(checker->Relation()->IsSubtypeOf(current->InstanceFields(checker).at("value")->TsType(),
                                                         checker->GlobalBuiltinStringType()));
            EXPECT_FALSE(checker->IsAnyError());
            checked = true;
        });
    EXPECT_TRUE(checked);
}

TEST_F(GlobalObjectTypeTest, UnrelatedSubstitutionSharesTheFunctionalInterface)
{
    InitializeChecker("functional_sharing.ets", "class SharingParameter<T> {}");
    auto *checker = Checker();
    auto *declaration = FindClassType(checker->Binder(), "SharingParameter")->AsObjectType();
    checker::Substitution substitution;
    substitution.emplace(declaration->TypeArguments()[0]->AsTypeParameter(), checker->GlobalBuiltinStringType());
    auto *function = checker->GlobalBuiltinFunctionType(1, false)->AsObjectType();
    EXPECT_EQ(function->Substitute(checker->Relation(), &substitution), function);
}

TEST_F(GlobalObjectTypeTest, MissingParameterBoundsRemainConservativeForPossibilityQueries)
{
    InitializeChecker("pending_possibilities.ets", "");
    auto *parameter = Allocator()->New<checker::TypeParameter>(Checker()->Types());
    EXPECT_TRUE(!Checker()->Relation()->IsDisjointFromNullish(parameter));
    EXPECT_EQ(parameter->GetConstraintType(), nullptr);
    parameter->SetConstraintType(Checker()->GlobalBuiltinStringType());
    EXPECT_FALSE(!Checker()->Relation()->IsDisjointFromNullish(parameter));
}

TEST_F(GlobalObjectTypeTest, InterfaceAccessorsUseOneDeclarationBinding)
{
    bool checked = false;
    InitializeChecker("interface_binding.ets", "interface BoundAccessors { value?: string; }",
                      [&](public_lib::Context *context) {
                          auto *declaration = context->parserProgram->Ast()->FindChild([](ir::AstNode *node) {
                              return node->IsTSInterfaceDeclaration() &&
                                     node->AsTSInterfaceDeclaration()->Id()->Name() == "BoundAccessors";
                          });
                          ASSERT_NE(declaration, nullptr);
                          auto *owner = declaration->AsTSInterfaceDeclaration()->TsType()->AsObjectType();
                          varbinder::LocalVariable *binding = owner->InstanceMethods(Checker()).at("value");
                          ASSERT_TRUE(binding->TsType()->IsMethodType());
                          EXPECT_EQ(binding->TsType()->AsMethodType()->Variable(), binding);
                          auto *root = binding->Declaration()->Node()->AsMethodDefinition();
                          EXPECT_EQ(root->Id()->Variable(), binding);
                          EXPECT_EQ(root->Function()->Id()->Variable(), binding);
                          ASSERT_EQ(root->Overloads().size(), 1U);
                          auto *setter = root->Overloads().front();
                          EXPECT_EQ(setter->Id()->Variable(), binding);
                          EXPECT_EQ(setter->Function()->Id()->Variable(), binding);
                          EXPECT_EQ(root->Function()->Signature()->OwnerVar(), binding);
                          EXPECT_EQ(setter->Function()->Signature()->OwnerVar(), binding);
                          checked = true;
                      });
    EXPECT_TRUE(checked);
}

TEST_F(GlobalObjectTypeTest, SubstitutionPreservesTheVarianceExemptionOnAParameterUse)
{
    InitializeChecker("variance_use_substitution.ets", "class VarianceUse<T> {}");
    auto *checker = Checker();
    auto *owner = FindClassType(checker->Binder(), "VarianceUse")->AsObjectType();
    auto *parameter = owner->TypeArguments().front()->AsTypeParameter();
    auto *view = Allocator()->New<checker::TypeParameter>(checker->Types(), parameter, true);
    checker::Substitution identity {{parameter, parameter}};
    EXPECT_EQ(view->Substitute(checker->Relation(), &identity), view);
    auto *fresh = Allocator()->New<checker::TypeParameter>(checker->Types());
    fresh->SetConstraintType(checker->GlobalBuiltinStringType());
    checker::Substitution rename {{parameter, fresh}};
    auto *result = view->Substitute(checker->Relation(), &rename)->AsTypeParameter();
    EXPECT_EQ(result->GetOriginal(), fresh);
    EXPECT_TRUE(result->AllowsUnsafeVariance());
    EXPECT_EQ(result->GetConstraintType(), fresh->GetConstraintType());
    EXPECT_FALSE(fresh->AllowsUnsafeVariance());
}

TEST_F(GlobalObjectTypeTest, AbstractValidationOwnsParentQueriesAfterRecheck)
{
    bool checked = false;
    InitializeChecker("abstract_query_recheck.ets", R"(
abstract class AbstractQueryParent { abstract read(): int; }
abstract class AbstractQueryChild extends AbstractQueryParent { read(): int { return 7; } }
)", [&](public_lib::Context *) {
        auto *checker = Checker();
        auto *child = FindClassType(checker->Binder(), "AbstractQueryChild")->AsObjectType();
        // This is a source judgment, queried before primitive/runtime lowering.
        checker->ResetForRecheck();
        EXPECT_TRUE(checker->ValidateOverriding(child, child->GetDeclNode()->Start()).empty());
        EXPECT_TRUE(checker->ValidateOverriding(child, child->GetDeclNode()->Start()).empty());
        checked = true;
    });
    EXPECT_TRUE(checked);
}

class UtilityMetadataTest : public test::utils::MetadataTest {};

TEST_F(UtilityMetadataTest, GenericUtilityProjectionSurvivesBinaryImport)
{
    auto const library = workingDir + "utility_library.ets";
    auto const binary = workingDir + "utility_library.abc";
    auto const consumer = workingDir + "utility_consumer.ets";
    {
        std::ofstream source(library);
        ASSERT_TRUE(source.good());
        source << R"(
export class MetadataCell<T extends Object = string> { value: T | undefined; }
export class MetadataApi {
    static echo(value: Required<MetadataCell<string>>): Required<MetadataCell<string>> { return value; }
    static optional(value: Partial<MetadataCell<string>>): Partial<MetadataCell<string>> { return value; }
}
)";
    }
    CompileLibToImport(library, binary);
    ASSERT_FALSE(HasFatalFailure());
    {
        std::ofstream source(consumer);
        ASSERT_TRUE(source.good());
        source << R"(
import { MetadataCell, MetadataApi } from 'lib';
function read(value: Required<MetadataCell<string>>): string { return MetadataApi.echo(value).value; }
function construct(): MetadataCell<string> { return new MetadataCell<string>(); }
function optional(value: Partial<MetadataCell<string>>): string | undefined {
    return MetadataApi.optional(value).value;
}
function main(): void {}
)";
    }
    Compile<false, true>(consumer, workingDir + "utility_consumer.abc");
}

}  // namespace ark::es2panda
