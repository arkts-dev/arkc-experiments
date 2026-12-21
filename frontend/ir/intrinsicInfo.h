#ifndef ES2PANDA_IR_INTRINSIC_INFO_H
#define ES2PANDA_IR_INTRINSIC_INFO_H
#include "ir/ets/intrinsicNode.h"
#include "checker/checker.h"
#include "compiler/core/codeGen.h"
#include <functional>
#include <memory>

namespace ark::es2panda::tir {
struct Value;
}

namespace ark::es2panda::ir {
class IntrinsicInfo {
public:
    static IntrinsicInfo const *For(util::StringView id)
    {
        if (auto it = INFOS.find(id); it != INFOS.end()) {
            return it->second.get();
        }
        return nullptr;
    }

    static IntrinsicInfo const *For(IntrinsicNode const *intrin)
    {
        return GetIntrinsicInfoFor(intrin);
    }

    virtual util::StringView Name() const = 0;

    virtual checker::Type *Check(checker::Checker *checker, IntrinsicNode *intrin) const = 0;

    virtual checker::Type *ExpectedTypeAt([[maybe_unused]] checker::Checker *checker, [[maybe_unused]] size_t idx) const
    {
        return nullptr;
    }

    using BuildOperand = std::function<tir::Value const *(ir::Expression const *, checker::Type const *)>;

    virtual tir::Value const *Lower([[maybe_unused]] public_lib::Context *ctx,
                                    [[maybe_unused]] IntrinsicNode const *intrin,
                                    [[maybe_unused]] BuildOperand const &operand) const
    {
        return nullptr;
    }

    void Compile(compiler::CodeGen *etsg, IntrinsicNode const *intrin) const
    {
        CompileImpl(etsg, intrin);
        etsg->SetAccumulatorType(intrin->TsType());
    }

    IntrinsicInfo() = default;
    virtual ~IntrinsicInfo() = default;
    NO_COPY_SEMANTIC(IntrinsicInfo);
    NO_MOVE_SEMANTIC(IntrinsicInfo);

protected:
    virtual void CompileImpl(compiler::CodeGen *etsg, IntrinsicNode const *intrin) const = 0;

    bool CheckParams(checker::Checker *checker, IntrinsicNode *intrin) const
    {
        bool hasError = false;
        for (size_t idx = 0; idx < intrin->Arguments().size(); ++idx) {
            auto &arg = intrin->Arguments()[idx];
            auto expectedType = ExpectedTypeAt(checker, idx);
            if (expectedType != nullptr) {
                expectedType = checker->MaybeBoxType(expectedType);
            }
            arg->SetPreferredType(expectedType);
            hasError |= checker->Analyzer().CheckNode(arg)->IsTypeError();
        }
        return !hasError;
    }

    checker::Type *InvalidateIntrinsic(checker::Checker *checker, IntrinsicNode *intrin) const
    {
        checker->LogError(diagnostic::INVALID_INTRINSIC, {}, intrin->Start());
        return intrin->SetTsType(checker->GlobalTypeError());
    }

    template <uint8_t ARGS>
    std::array<ir::Expression const *, ARGS> const &Args(IntrinsicNode const *intrin) const
    {
        ES2PANDA_ASSERT(intrin->Arguments().size() >= ARGS);
        return *reinterpret_cast<std::array<ir::Expression const *, ARGS> const *>(intrin->Arguments().data());
    }

private:
    using InfosMap = std::unordered_map<util::StringView, std::unique_ptr<IntrinsicInfo>>;

    static InfosMap InitIntrinsicInfos();
    static const InfosMap INFOS;
};
}  // namespace ark::es2panda::ir
#endif
