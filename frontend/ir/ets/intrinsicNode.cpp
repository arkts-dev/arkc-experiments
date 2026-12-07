/**
 * Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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

#include "checker/checker.h"
#include "checker/declarations.h"
#include "checker/typeCreation.h"
#include "checker/typeErasure.h"
#include "checker/types/ets/methodType.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/typeRelation.h"
#include "compiler/core/codeGen.h"
#include "ir/astDump.h"
#include "ir/astNode.h"
#include "ir/base/classDefinition.h"
#include "ir/base/methodDefinition.h"
#include "ir/ets/intrinsicNode.h"
#include "ir/expression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/literals/stringLiteral.h"
#include "ir/intrinsicInfo.h"
#include "ir/srcDump.h"
#include "ir/ts/tsInterfaceBody.h"
#include "ir/ts/tsInterfaceDeclaration.h"
#include "ir/typeNode.h"
#include "public/public.h"

#include <algorithm>
#include <memory>

namespace ark::es2panda::ir {

void IntrinsicNode::Iterate(const NodeTraverser &cb) const
{
    for (auto *arg : arguments_) {
        cb(arg);
    }
}

void IntrinsicNode::Dump(ir::AstDumper *dumper) const
{
    dumper->Add({{"type", "IntrinsicNode"}, {"arguments", arguments_}});
}

void IntrinsicNode::Dump([[maybe_unused]] ir::SrcDumper *dumper) const
{
    dumper->Add("%%intrin%%");
    dumper->Add(Id().Mutf8());
    dumper->Add("(");
    for (auto arg : arguments_) {
        arg->Dump(dumper);
        if (arg != arguments_.back()) {
            dumper->Add(", ");
        }
    }
    dumper->Add(")");
}

IntrinsicInfo const *GetIntrinsicInfoFor(IntrinsicNode const *node)
{
    return node->info_;
}

IntrinsicNode::IntrinsicNode(IntrinsicNode const &other, ArenaAllocator *const allocator)
    : Expression(static_cast<Expression const &>(other)), info_(other.info_), arguments_(allocator->Adapter())
{
    for (auto *const arg : other.arguments_) {
        arguments_.emplace_back(arg->Clone(allocator, this)->AsExpression());
    }
}

IntrinsicNode::IntrinsicNode(util::StringView id, ArenaVector<ir::Expression *> &&arguments)
    : Expression(AstNodeType::INTRINSIC_NODE_TYPE), info_(IntrinsicInfo::For(id)), arguments_(std::move(arguments))
{
}

void IntrinsicNode::TransformChildren(const NodeTransformer &cb)
{
    for (auto *&args : arguments_) {
        if (auto *transformedNode = cb(args); args != transformedNode) {
            args->SetTransformedNode(transformedNode);
            args = transformedNode->AsExpression();
        }
    }
}

util::StringView IntrinsicNode::Id() const
{
    return info_ == nullptr ? "invalid" : info_->Name();
}

checker::Type *IntrinsicNode::ExpectedTypeAt(checker::Checker *checker, size_t idx) const
{
    if (auto info = GetIntrinsicInfoFor(this); LIKELY(info != nullptr)) {
        return info->ExpectedTypeAt(checker, idx);
    }
    return nullptr;
}

IntrinsicNode *IntrinsicNode::Clone(ArenaAllocator *const allocator, AstNode *const parent)
{
    IntrinsicNode *clone = allocator->New<ir::IntrinsicNode>(*this, allocator);
    if (parent != nullptr) {
        clone->SetParent(parent);
    }
    clone->SetRange(Range());
    return clone;
}

class IntrinsicTypeReference final : public IntrinsicInfo {
public:
    util::StringView Name() const override
    {
        return "typereference";
    }

    checker::Type *Check(checker::Checker *checker, IntrinsicNode *intrin) const override
    {
        CheckParams(checker, intrin);
        if (intrin->Arguments().size() != 1 ||
            (!intrin->Arguments()[0]->IsStringLiteral() && !intrin->Arguments()[0]->IsTypeNode())) {
            return InvalidateIntrinsic(checker, intrin);
        }
        return intrin->SetTsType(checker->GlobalBuiltinClassType());
    }

    void CompileImpl(compiler::CodeGen *etsg, IntrinsicNode const *intrin) const override
    {
        if (intrin->Arguments()[0]->IsStringLiteral()) {
            etsg->EmitLdaType(intrin, intrin->Arguments()[0]->AsStringLiteral()->Str());
            return;
        }

        auto *type = intrin->Arguments()[0]->TsType();
        etsg->EmitLdaType(intrin, checker::RuntimeTypeQuery(type->Domain()).GetForEmission(type).name);
    }
};

// An explicit reference to one published declaration of an applied owner. The
// surrounding ordinary CallExpression checks arguments, method type arguments,
// visibility and results. The reference itself has no standalone runtime value.
// "directmethod" bypasses virtual dispatch, including for interface defaults;
// "virtualmethod" selects the declaration but retains dynamic overriding.
class IntrinsicMethodReference final : public IntrinsicInfo {
public:
    explicit IntrinsicMethodReference(util::StringView name) : name_(name) {}

    util::StringView Name() const override
    {
        return name_;
    }

    checker::Type *Check(checker::Checker *checker, IntrinsicNode *intrin) const override
    {
        auto const &args = intrin->Arguments();
        if (args.size() != 3 || !args[0]->IsTypeNode() || !args[1]->IsTypeNode() || intrin->Parent() == nullptr ||
            !intrin->Parent()->IsCallExpression() || intrin->Parent()->AsCallExpression()->Callee() != intrin ||
            !CheckParams(checker, intrin)) {
            return InvalidateIntrinsic(checker, intrin);
        }
        auto *owner = args[0]->TsType();
        auto *reference = args[1]->TsType();
        auto *receiver = args[2]->TsType();
        if (!owner->IsObjectType() || !reference->IsMethodType() ||
            reference->AsMethodType()->CallSignatures().size() != 1 ||
            !checker->Relation()->IsSubtypeOf(receiver, owner)) {
            return InvalidateIntrinsic(checker, intrin);
        }
        auto *method = reference->AsMethodType()->CallSignatures().front();
        using Flags = checker::SignatureFlags;
        if (!method->HasFunction() || method->HasSignatureFlag(Flags::STATIC | Flags::CONSTRUCTOR) ||
            (name_ == "directmethod" && method->HasSignatureFlag(Flags::ABSTRACT) &&
             !checker::IsInterfaceDefaultMethod(method))) {
            return InvalidateIntrinsic(checker, intrin);
        }
        // Generated entries live outside source overload groups. Require an
        // actual normally checked member in the owner's AST, not a manufactured
        // signature or a node that merely claims that owner as its parent.
        if (method->HasSignatureFlag(Flags::BRIDGE)) {
            auto *functionParent = method->Function()->Parent();
            auto *declaration = functionParent != nullptr && functionParent->IsFunctionExpression()
                                    ? functionParent->Parent()
                                    : nullptr;
            auto *object = owner->AsObjectType();
            auto *node = object->GetDeclNode();
            if (declaration == nullptr || !declaration->IsMethodDefinition() ||
                declaration->AsMethodDefinition()->Bridge() == nullptr || method->Owner()->GetDeclNode() != node ||
                method->Function()->Signature() != method) {
                return InvalidateIntrinsic(checker, intrin);
            }
            auto *checked = declaration->AsMethodDefinition()->TsType();
            if (checked == nullptr || !checked->IsMethodType() ||
                checked->AsMethodType()->CallSignatures().size() != 1 ||
                checked->AsMethodType()->CallSignatures().front() != method) {
                return InvalidateIntrinsic(checker, intrin);
            }
            auto const &body = node->IsClassDefinition() ? node->AsClassDefinition()->Body()
                                                         : node->AsTSInterfaceDeclaration()->Body()->Body();
            if (std::find(body.begin(), body.end(), declaration) == body.end()) {
                return InvalidateIntrinsic(checker, intrin);
            }
            return intrin->SetTsType(reference);
        }
        auto const &members = owner->AsObjectType()->InstanceMethods(checker);
        auto found = members.find(method->Function()->Id()->Name());
        if (found == members.end() || !found->second->TsType()->IsMethodType()) {
            return InvalidateIntrinsic(checker, intrin);
        }
        // This is declaration/application membership, not pointer-based type
        // equality: an independently manufactured signature is not a reference
        // to a published member, even if its parameter types have the same text.
        auto const &signatures = found->second->TsType()->AsMethodType()->CallSignatures();
        if (std::find(signatures.begin(), signatures.end(), method) == signatures.end()) {
            return InvalidateIntrinsic(checker, intrin);
        }
        return intrin->SetTsType(reference);
    }

private:
    void CompileImpl([[maybe_unused]] compiler::CodeGen *etsg,
                     [[maybe_unused]] IntrinsicNode const *intrin) const override
    {
        // Only the enclosing call evaluates the receiver and emits the selected
        // invocation. Compiling a method reference as a value is invalid.
        ES2PANDA_UNREACHABLE();
    }

    util::StringView const name_;
};

class IntrinsicUnreachable final : public IntrinsicInfo {
public:
    util::StringView Name() const override
    {
        return "unreachable";
    }

    checker::Type *Check(checker::Checker *checker, IntrinsicNode *node) const override
    {
        return node->Arguments().empty() ? node->SetTsType(checker->GlobalNeverType())
                                         : InvalidateIntrinsic(checker, node);
    }

    void CompileImpl(compiler::CodeGen *etsg, IntrinsicNode const *node) const override
    {
        etsg->EmitNeverError(node);
    }
};

// A successful late-initialization guard excludes undefined, not null. The
// result type follows the checked operation; no source assertion is involved.
class IntrinsicCheckDefined final : public IntrinsicInfo {
public:
    util::StringView Name() const override
    {
        return "checkdefined";
    }

    checker::Type *Check(checker::Checker *checker, IntrinsicNode *intrin) const override
    {
        if (intrin->Arguments().size() != 1U || !CheckParams(checker, intrin) ||
            !intrin->Arguments()[0]->TsType()->IsReferenceType()) {
            return InvalidateIntrinsic(checker, intrin);
        }
        return intrin->SetTsType(checker->GetNormalizedType(checker::CreateDifferenceType(
            checker, intrin->Arguments()[0]->TsType(), checker->GlobalUndefinedType())));
    }

    void CompileImpl(compiler::CodeGen *etsg, IntrinsicNode const *intrin) const override
    {
        compiler::RegScope scope(etsg);
        etsg->Compile(intrin->Arguments()[0]);
        auto value = etsg->AllocReg();
        etsg->StoreAccumulator(intrin, value);
        auto *defined = etsg->AllocLabel();
        etsg->BranchIfNotUndefined(intrin, defined);
        etsg->EmitNullishException(intrin);
        etsg->SetLabel(intrin, defined);
        etsg->LoadAccumulator(intrin, value);
    }
};

class IntrinsicCreateRawFixedArray final : public IntrinsicInfo {
public:
    util::StringView Name() const override
    {
        return "createrawfixedarray";
    }

    checker::Type *ExpectedTypeAt(checker::Checker *checker, size_t idx) const override
    {
        if (idx == 0U) {
            return checker->GlobalIntType();
        }
        return nullptr;
    }
    checker::Type *Check(checker::Checker *checker, IntrinsicNode *intrin) const override
    {
        CheckParams(checker, intrin);
        if (intrin->Arguments().size() != 2U) {
            return InvalidateIntrinsic(checker, intrin);
        }
        return intrin->SetTsType(intrin->Arguments()[1U]->TsType());
    }

    void CompileImpl(compiler::CodeGen *etsg, IntrinsicNode const *intrin) const override
    {
        auto const [size, expr] = Args<2U>(intrin);
        auto *type = expr->TsType();
        etsg->Compile(size);

        auto const arr = etsg->AllocReg();
        auto const dim = etsg->AllocReg();
        etsg->ApplyConversionAndStoreAccumulator(intrin, dim, size->TsType());
        etsg->NewArray(intrin, arr, dim, type);

        etsg->SetVRegType(arr, type);
        etsg->LoadAccumulator(intrin, arr);
        ES2PANDA_ASSERT(etsg->Checker()->Relation()->IsIdenticalTo(etsg->GetAccumulatorType(), intrin->TsType()));
    }
};

class IntrinsicCreateRawResizableArray final : public IntrinsicInfo {
public:
    util::StringView Name() const override
    {
        return "createrawresizablearray";
    }

    checker::Type *ExpectedTypeAt(checker::Checker *checker, size_t idx) const override
    {
        if (idx == 0U) {
            return checker->GlobalIntType();
        }
        return nullptr;
    }
    checker::Type *Check(checker::Checker *checker, IntrinsicNode *intrin) const override
    {
        CheckParams(checker, intrin);
        if (intrin->Arguments().size() != 3U) {
            return InvalidateIntrinsic(checker, intrin);
        }

        return intrin->SetTsType(intrin->Arguments()[2U]->TsType());
    }

    void CompileImpl(compiler::CodeGen *etsg, IntrinsicNode const *intrin) const override
    {
        auto size = intrin->Arguments()[0U];
        auto initializer = intrin->Arguments()[1U];
        etsg->Compile(size);
        etsg->Compile(initializer);

        auto createVar = intrin->TsType()->AsObjectType()->StaticMethods(etsg->Context()->GetChecker()).at("create");
        ArenaVector<ir::Expression *> args(etsg->Context()->Allocator()->Adapter());
        args.emplace_back(size);
        args.emplace_back(initializer);
        auto signature = createVar->Declaration()->Node()->AsMethodDefinition()->Function()->Signature();
        etsg->CallExact(intrin, signature, args);
    }
};
// NOLINTNEXTLINE (cert-err58-cpp)
const IntrinsicInfo::InfosMap IntrinsicInfo::INFOS = IntrinsicInfo::InitIntrinsicInfos();

class IntrinsicAsyncDispatch final : public IntrinsicInfo {
public:
    util::StringView Name() const override
    {
        return "asyncdispatch";
    }

    checker::Type *Check(checker::Checker *checker, IntrinsicNode *intrin) const override
    {
        CheckParams(checker, intrin);

        if (intrin->Arguments().size() != 0U) {
            return InvalidateIntrinsic(checker, intrin);
        }

        return intrin->SetTsType(checker->GlobalUndefinedType());
    }

    void CompileImpl(compiler::CodeGen *etsg, IntrinsicNode const *intrin) const override
    {
        etsg->EmitEtsAsyncDispatch(intrin);
    }
};

class IntrinsicAsyncResolve final : public IntrinsicInfo {
public:
    util::StringView Name() const override
    {
        return "asyncresolve";
    }

    checker::Type *Check(checker::Checker *checker, IntrinsicNode *intrin) const override
    {
        CheckParams(checker, intrin);

        if (intrin->Arguments().size() != 1U) {
            return InvalidateIntrinsic(checker, intrin);
        }

        return intrin->SetTsType(checker->GlobalAnyType());
    }

    void CompileImpl(compiler::CodeGen *etsg, IntrinsicNode const *intrin) const override
    {
        compiler::RegScope rs(etsg);

        const auto [value] = Args<1U>(intrin);
        etsg->Compile(value);

        const auto resultReg = etsg->AllocReg();
        etsg->StoreAccumulator(intrin, resultReg);
        etsg->EmitEtsAsyncResolve(intrin, resultReg);
    }
};

class IntrinsicAsyncReject final : public IntrinsicInfo {
public:
    util::StringView Name() const override
    {
        return "asyncreject";
    }

    checker::Type *Check(checker::Checker *checker, IntrinsicNode *intrin) const override
    {
        CheckParams(checker, intrin);

        if (intrin->Arguments().size() != 1U) {
            return InvalidateIntrinsic(checker, intrin);
        }

        return intrin->SetTsType(checker->GlobalAnyType());
    }

    void CompileImpl(compiler::CodeGen *etsg, IntrinsicNode const *intrin) const override
    {
        compiler::RegScope rs(etsg);

        const auto [error] = Args<1U>(intrin);
        etsg->Compile(error);

        const auto resultReg = etsg->AllocReg();
        etsg->StoreAccumulator(intrin, resultReg);
        etsg->EmitEtsAsyncReject(intrin, resultReg);
    }
};

IntrinsicInfo::InfosMap IntrinsicInfo::InitIntrinsicInfos()
{
    IntrinsicInfo::InfosMap infos;
    auto const registerIntrin = [&infos](std::unique_ptr<IntrinsicInfo> &&data) {
        auto name = data->Name();
        [[maybe_unused]] auto res = infos.emplace(name, std::move(data));
        ES2PANDA_ASSERT(res.second);
    };

    registerIntrin(std::make_unique<IntrinsicTypeReference>());
    registerIntrin(std::make_unique<IntrinsicMethodReference>("directmethod"));
    registerIntrin(std::make_unique<IntrinsicMethodReference>("virtualmethod"));
    registerIntrin(std::make_unique<IntrinsicCheckDefined>());
    registerIntrin(std::make_unique<IntrinsicUnreachable>());
    registerIntrin(std::make_unique<IntrinsicCreateRawFixedArray>());
    registerIntrin(std::make_unique<IntrinsicCreateRawResizableArray>());
    registerIntrin(std::make_unique<IntrinsicAsyncDispatch>());
    registerIntrin(std::make_unique<IntrinsicAsyncResolve>());
    registerIntrin(std::make_unique<IntrinsicAsyncReject>());
    return infos;
}

}  // namespace ark::es2panda::ir
