/**
 * Copyright (c) 2021 - 2025 Huawei Device Co., Ltd.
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

#ifndef ES2PANDA_COMPILER_CORE_CODEGEN_H
#define ES2PANDA_COMPILER_CORE_CODEGEN_H

#include <cstdint>
#include "compiler/base/literals.h"
#include "compiler/core/astCompiler.h"
#include "compiler/core/regAllocator.h"
#include "compiler/core/regScope.h"

#include <cstddef>
#include <string_view>
#include <tuple>
#include <type_traits>

#include "compiler/core/emitter.h"
#include "ir/astNode.h"
#include "compiler/core/functionCompiler.h"
#include "compiler/core/targetTypeContext.h"
#include "checker/checker.h"
#include "ir/expressions/identifier.h"
#include "util/helpers.h"

namespace ark::es2panda::compiler {
class CatchTable;
class LabelPair;
class ControlFlowContext;

class DebugInfo final {
public:
    explicit DebugInfo(SArenaAllocator *allocator) : variableDebugInfo_(allocator->Adapter()) {};
    DEFAULT_COPY_SEMANTIC(DebugInfo);
    DEFAULT_MOVE_SEMANTIC(DebugInfo);
    ~DebugInfo() = default;

    SArenaVector<const varbinder::Scope *> &VariableDebugInfo()
    {
        return variableDebugInfo_;
    }

    const SArenaVector<const varbinder::Scope *> &VariableDebugInfo() const
    {
        return variableDebugInfo_;
    }

    const ir::Statement *FirstStatement() const
    {
        return firstStmt_;
    }

private:
    friend class CodeGen;

    SArenaVector<const varbinder::Scope *> variableDebugInfo_;
    const ir::Statement *firstStmt_ {};
};

class CodeGen final {
public:
    using TypeMap = SArenaUnorderedMap<VReg, const checker::Type *>;
    ~CodeGen() = default;
    NO_COPY_SEMANTIC(CodeGen);
    NO_MOVE_SEMANTIC(CodeGen);

    [[nodiscard]] SArenaAllocator *Allocator() const noexcept;
    [[nodiscard]] const SArenaVector<CatchTable *> &CatchList() const noexcept;
    [[nodiscard]] const varbinder::FunctionScope *TopScope() const noexcept;
    [[nodiscard]] const varbinder::Scope *Scope() const noexcept;
    [[nodiscard]] const ir::AstNode *RootNode() const noexcept;

    [[nodiscard]] SArenaList<IRNode *> &Insns() noexcept;
    [[nodiscard]] const SArenaList<IRNode *> &Insns() const noexcept;

    [[nodiscard]] VReg AllocReg();
    [[nodiscard]] VReg AllocRegWithType(const checker::Type *type);
    [[nodiscard]] VReg NextReg() const noexcept;

    [[nodiscard]] std::uint32_t TotalRegsNum() const noexcept;
    [[nodiscard]] std::size_t LabelCount() const noexcept;
    [[nodiscard]] const DebugInfo &Debuginfo() const noexcept;
    [[nodiscard]] constexpr std::uint32_t IcSize() const noexcept
    {
        return 0U;
    }

    [[nodiscard]] bool IsDebug() const noexcept;
    [[nodiscard]] std::uint32_t ParamCount() const noexcept;
    [[nodiscard]] std::uint32_t FormalParametersCount() const noexcept;
    [[nodiscard]] std::uint32_t InternalParamCount() const noexcept;
    [[nodiscard]] const util::StringView &InternalName() const noexcept;
    [[nodiscard]] const util::StringView &FunctionName() const noexcept;

    [[nodiscard]] Label *AllocLabel();
    [[nodiscard]] std::uint32_t AddLiteralBuffer(LiteralBuffer &&buf);



    void SetLabel(const ir::AstNode *node, Label *label);
    void Branch(const ir::AstNode *node, class Label *label);
    [[nodiscard]] bool CheckControlFlowChange() const;
    Label *ControlFlowChangeBreak(const ir::Identifier *label = nullptr);
    [[nodiscard]] Label *ControlFlowChangeContinue(const ir::Identifier *label);

    uint32_t TryDepth() const;
    [[nodiscard]] CatchTable *CreateCatchTable(util::StringView exceptionType = "");
    [[nodiscard]] CatchTable *CreateCatchTable(LabelPair tryLabelPair, util::StringView exceptionType = "");
    void SortCatchTables();

    void SetFirstStmt(const ir::Statement *stmt) noexcept;

    [[noreturn]] static void Unimplemented();

    void SetVRegType(VReg vreg, const checker::Type *type);

    [[nodiscard]] const checker::Type *GetVRegType(VReg vreg) const;

    [[nodiscard]] public_lib::Context *Context() const noexcept;

    [[nodiscard]] uint32_t GetSpillDebugOffset() const noexcept;

    compiler::AstCompiler *GetAstCompiler() const;
    void Compile(const ir::AstNode *node) const;

    const SArenaList<IRNode *> &GetInsns() const noexcept
    {
        return insns_;
    }

    void SetInsns(const SArenaList<IRNode *> &insns)
    {
        insns_ = insns;
    }

    void AddSpillRegsToUsedRegs(VReg::Index spillRegs)
    {
        ES2PANDA_ASSERT(totalRegs_ >= spillRegs);
        totalRegs_ -= spillRegs;
        ES2PANDA_ASSERT(usedRegs_ >= spillRegs);
        usedRegs_ -= spillRegs;
        spillDebugOffset_ += spillRegs;
    }

    uint32_t GetRegsNum() const
    {
        uint32_t min = std::min(totalRegs_, usedRegs_);
        ES2PANDA_ASSERT(min <= VReg::REG_START);
        return static_cast<uint32_t>(VReg::REG_START - min);
    }

    void FinalizeRegAllocation()
    {
        Ra().AdjustInsRegWhenHasSpill();
    }

    auto &ScopeInsnRange(varbinder::Scope const *scope)
    {
        return scopeInsnRanges_.insert({scope, {}}).first->second;
    }

    auto const &ScopeInsnRange(varbinder::Scope const *scope) const
    {
        auto it = scopeInsnRanges_.find(scope);
        ES2PANDA_ASSERT(it->first);
        return it->second;
    }

private:
    [[nodiscard]] SimpleAllocator &Sa() noexcept;
    [[nodiscard]] const SimpleAllocator &Sa() const noexcept;
    [[nodiscard]] RegAllocator &Ra() noexcept;
    [[nodiscard]] const RegAllocator &Ra() const noexcept;
    [[nodiscard]] RangeRegAllocator &Rra() noexcept;
    [[nodiscard]] const RangeRegAllocator &Rra() const noexcept;
    [[nodiscard]] ProgramElement *ProgElement() const noexcept;
    [[nodiscard]] TypeMap &GetTypeMap() noexcept;
    [[nodiscard]] const TypeMap &GetTypeMap() const noexcept;

private:
    AstCompiler *astCompiler_;
    SArenaAllocator *allocator_ {};
    public_lib::Context *context_ {};
    detail::EmitterDependencies *dependencies_ {};
    DebugInfo debugInfo_;
    varbinder::FunctionScope *topScope_ {};
    varbinder::Scope *scope_ {};
    const ir::AstNode *rootNode_ {};
    // NOTE(mbolshov): Refector to ArenaDeque
    SArenaList<IRNode *> insns_;
    SArenaVector<CatchTable *> catchList_;
    TypeMap typeMap_;
    SArenaUnorderedMap<const varbinder::LocalVariable *, VReg> localRegs_;
    ProgramElement *programElement_ {};
    ControlFlowContext *controlFlowContext_ {};
    SArenaUnorderedMap<varbinder::Scope const *, std::pair<const compiler::IRNode *, const compiler::IRNode *>>
        scopeInsnRanges_;

    SimpleAllocator sa_;
    RegAllocator ra_;
    RangeRegAllocator rra_;
    std::size_t labelId_ {0};
    std::uint32_t literalBufferIdx_ {0};

    std::uint32_t usedRegs_ {VReg::REG_START};
    std::uint32_t totalRegs_ {VReg::REG_START};
    std::uint32_t spillDebugOffset_ {0};
    friend class ScopeContext;
    friend class RegScope;
    friend class LocalRegScope;
    friend class ParamRegScope;
    friend class FunctionRegScope;
    friend class ControlFlowContext;

public:
    explicit CodeGen(SArenaAllocator *allocator, RegSpiller *spiller, public_lib::Context *context,
                     std::tuple<varbinder::FunctionScope *, ProgramElement *, AstCompiler *> toCompile) noexcept;

    [[nodiscard]] const checker::Checker *Checker() const noexcept;
    [[nodiscard]] const varbinder::Binder *Binder() const noexcept;
    [[nodiscard]] const checker::Type *ReturnType() const noexcept;
    [[nodiscard]] bool IsAsync() const noexcept;
    [[nodiscard]] const checker::ObjectType *ContainingObjectType() const noexcept;
    Emitter *Emitter() const;
    detail::EmitterDependencies *Dependencies() const
    {
        return dependencies_;
    }

    [[nodiscard]] VReg &Acc() noexcept;
    [[nodiscard]] VReg Acc() const noexcept;

    void SetAccumulatorType(const checker::Type *type);
    [[nodiscard]] const checker::Type *GetAccumulatorType() const;
    void CompileAndCheck(const ir::Expression *expr);

    [[nodiscard]] VReg StoreError(const ir::AstNode *node);
    void ApplyConversionAndStoreAccumulator(const ir::AstNode *node, VReg vreg, const checker::Type *targetType);
    void StoreAccumulator(const ir::AstNode *node, VReg vreg);
    void LoadAccumulator(const ir::AstNode *node, VReg vreg);
    [[nodiscard]] IRNode *AllocMov(const ir::AstNode *node, VReg vd, VReg vs);
    [[nodiscard]] IRNode *AllocMov(const ir::AstNode *node, OutVReg vd, VReg vs);
    [[nodiscard]] IRNode *AllocSpillMov(const ir::AstNode *node, VReg vd, VReg vs, OperandType type);
    void MoveVreg(const ir::AstNode *node, VReg vd, VReg vs);

    [[nodiscard]] VReg RegisterFor(const varbinder::LocalVariable *variable) const;

    [[nodiscard]] checker::Type const *TypeForVar(varbinder::Variable const *var) const noexcept;

    void LoadVar(const ir::Identifier *node, varbinder::Variable const *var);
    void StoreVar(const ir::Identifier *node, const varbinder::ConstScopeFindResult &result);

    void LoadStaticProperty(const ir::AstNode *node, const checker::Type *propType, const util::StringView &fullName);
    void StoreStaticProperty(const ir::AstNode *node, const checker::Type *propType, const util::StringView &fullName);

    [[nodiscard]] util::StringView FormClassPropReference(varbinder::Variable const *var);
    [[nodiscard]] util::StringView FormClassOwnPropReference(const checker::ObjectType *classType,
                                                             const util::StringView &name);

    void StoreProperty(const ir::AstNode *node, const checker::Type *propType, VReg objReg,
                       const util::StringView &name);
    void LoadProperty(const ir::AstNode *node, const checker::Type *propType, VReg objReg,
                      const util::StringView &fullName);

    void StorePropertyByName(const ir::AstNode *node, VReg objReg, checker::Checker::NamedAccessMeta const &fieldMeta);
    void LoadPropertyByName(const ir::AstNode *node, VReg objReg, checker::Checker::NamedAccessMeta const &fieldMeta);

    void LoadThis(const ir::AstNode *node);
    [[nodiscard]] VReg GetThisReg() const;

    const checker::Type *LoadDefaultValue(const ir::AstNode *node, const checker::Type *type);
    void EmitReturnVoid(const ir::AstNode *node);
    void ReturnAcc(const ir::AstNode *node);

    void BranchIfIsInstanceUnion(const ir::AstNode *node, VReg srcReg, const checker::Type *target, Label *ifTrue);
    void IsInstance(const ir::AstNode *node, VReg srcReg, checker::Type const *target);

    void EmitNullcheck([[maybe_unused]] const ir::AstNode *node)
    {
        Sa().Emit<EtsNullcheck>(node);
    }

    void BinaryLogic(const ir::AstNode *node, lexer::TokenType op, VReg lhs);
    void BinaryArithmLogic(const ir::AstNode *node, lexer::TokenType op, VReg lhs);
    void Binary(const ir::AstNode *node, lexer::TokenType op, VReg lhs);
    void Unary(const ir::AstNode *node, lexer::TokenType op);

    void Condition(const ir::AstNode *node, lexer::TokenType op, VReg lhs, Label *ifFalse);

    template <typename CondCompare, bool BEFORE_LOGICAL_NOT>
    void ResolveConditionalResultFloat(const ir::AstNode *node, Label *realEndLabel);

    template <typename CondCompare, bool BEFORE_LOGICAL_NOT, bool USE_FALSE_LABEL>
    void ResolveConditionalResultNumeric(const ir::AstNode *node, [[maybe_unused]] Label *ifFalse, Label **end);

    template <typename CondCompare, bool BEFORE_LOGICAL_NOT>
    void ResolveConditionalResultReference(const ir::AstNode *node);

    template <typename CondCompare, bool BEFORE_LOGICAL_NOT, bool USE_FALSE_LABEL>
    void ResolveConditionalResult(const ir::AstNode *node, [[maybe_unused]] Label *ifFalse);

    template <bool BEFORE_LOGICAL_NOT = false, bool FALSE_LABEL_EXISTED = true>
    void ResolveConditionalResultIfFalse(const ir::AstNode *node, Label *ifFalse = nullptr);

    template <bool BEFORE_LOGICAL_NOT = false, bool FALSE_LABEL_EXISTED = true>
    void ResolveConditionalResultIfTrue(const ir::AstNode *node, Label *ifFalse = nullptr);

    template <typename CondCompare, typename NegCondCompare>
    void BranchConditional(const ir::AstNode *node, Label *endLabel);

    void ConditionalFloat(const ir::AstNode *node);

    void BranchConditionalIfFalse(const ir::AstNode *node, Label *endLabel);

    void BranchConditionalIfTrue(const ir::AstNode *node, Label *endLabel);

    void BranchIfFalse(const ir::AstNode *node, Label *ifFalse)
    {
        Sa().Emit<Jeqz>(node, ifFalse);
    }

    void BranchIfTrue(const ir::AstNode *node, Label *ifTrue)
    {
        Sa().Emit<Jnez>(node, ifTrue);
    }

    void BranchIfUndefined(const ir::AstNode *node, Label *ifNull)
    {
        Sa().Emit<JeqzObj>(node, ifNull);
    }

    void BranchIfNotUndefined(const ir::AstNode *node, Label *ifNotNull)
    {
        Sa().Emit<JnezObj>(node, ifNotNull);
    }

    void BranchIfNull(const ir::AstNode *node, Label *ifTaken)
    {
        EmitIsNull(node);
        BranchIfTrue(node, ifTaken);
    }

    void BranchIfNotNull(const ir::AstNode *node, Label *ifTaken)
    {
        EmitIsNull(node);
        BranchIfFalse(node, ifTaken);
    }

    void BranchIfNullish(const ir::AstNode *node, Label *ifNullish);
    void BranchIfNotNullish(const ir::AstNode *node, Label *ifNotNullish);
    void AssumeNonNullish(const ir::AstNode *node, checker::Type const *targetType);

    void JumpTo(const ir::AstNode *node, Label *labelTo)
    {
        Sa().Emit<Jmp>(node, labelTo);
    }

    void EmitThrow(const ir::AstNode *node, VReg err)
    {
        Ra().Emit<Throw>(node, err);
    }

    void EmitNullishException(const ir::AstNode *node);
    void EmitClassCastException(const ir::AstNode *node, ark::es2panda::util::StringView err);
    void EmitNeverError(const ir::AstNode *node);
    void ThrowException(const ir::Expression *expr);
    bool ExtendWithFinalizer(ir::AstNode const *node, const ir::AstNode *originalNode, Label *prevFinnaly = nullptr);

    void LogicalNot(const ir::AstNode *node);

    void LoadAccumulatorByte(const ir::AstNode *node, int8_t number);

    void LoadAccumulatorShort(const ir::AstNode *node, int16_t number);

    void LoadAccumulatorInt(const ir::AstNode *node, int32_t number);

    void LoadAccumulatorWideInt(const ir::AstNode *node, int64_t number);

    void LoadAccumulatorFloat(const ir::AstNode *node, float number);

    void LoadAccumulatorDouble(const ir::AstNode *node, double number);

    void LoadAccumulatorBoolean(const ir::AstNode *node, bool value);

    void LoadAccumulatorString(const ir::AstNode *node, util::StringView str);

    void LoadAccumulatorBigInt(const ir::AstNode *node, util::StringView str);

    void LoadAccumulatorUndefined(const ir::AstNode *node);

    void LoadAccumulatorNull([[maybe_unused]] const ir::AstNode *node);

    void LoadAccumulatorPoison(const ir::AstNode *node, const checker::Type *type);

    void LoadAccumulatorChar(const ir::AstNode *node, char16_t value);

    void ApplyConversion(const ir::AstNode *node)
    {
        if (targetType_ != nullptr) {
            ApplyConversion(node, targetType_);
        }
    }
    void ApplyConversionCast(const ir::AstNode *node, const checker::Type *targetType);
    void ApplyConversion(const ir::AstNode *node, const checker::Type *targetType);
    void ApplyCast(const ir::AstNode *node, const checker::Type *targetType);
    void SwapBinaryOpArgs(const ir::AstNode *node, VReg lhs);
    VReg MoveAccToReg(const ir::AstNode *node);

    void LoadResizableArrayLength(const ir::AstNode *node);
    void LoadResizableArrayElement(const ir::AstNode *node, const VReg arrObj, const VReg arrIndex);
    void LoadArrayLength(const ir::AstNode *node, VReg arrayReg);
    void LoadArrayElement(const ir::AstNode *node, VReg objectReg);
    void StoreArrayElement(const ir::AstNode *node, VReg objectReg, VReg index, const checker::Type *elementType);

    template <typename T>
    void MoveImmediateToRegister(const ir::AstNode *node, VReg reg, const checker::TypeFlag valueType, T const value);

    template <typename IntCompare>
    void JumpCompareRegister(const ir::AstNode *node, VReg lhs, Label *ifFalse)
    {
        Ra().Emit<IntCompare>(node, lhs, ifFalse);
    }

    void LoadStringLength(const ir::AstNode *node);
    void LoadStringChar(const ir::AstNode *node, VReg stringObj, VReg charIndex, bool needBox = false);

    void FloatIsNaN(const ir::AstNode *node);
    void DoubleIsNaN(const ir::AstNode *node);

    void CompileStatements(const ArenaVector<ir::Statement *> &statements);

    // Cast
    void CastToBoolean(const ir::AstNode *node);
    void CastToByte(const ir::AstNode *node);
    void CastToChar(const ir::AstNode *node);
    void CastToShort(const ir::AstNode *node);
    void CastToDouble(const ir::AstNode *node);
    void CastToFloat(const ir::AstNode *node);
    void CastToLong(const ir::AstNode *node);
    void CastToInt(const ir::AstNode *node);
    void CastToReftype(const ir::AstNode *node, const checker::Type *targetType, bool unchecked);

    void CheckedReferenceNarrowing(const ir::AstNode *node, const checker::Type *target);
    void GuardUncheckedType(const ir::AstNode *node, const checker::Type *unchecked, const checker::Type *target);

    // Call, Construct
    void NewArray(const ir::AstNode *node, VReg arr, VReg dim, const checker::Type *arrType);
    void NewObject(const ir::AstNode *node, util::StringView name, VReg athis);
    void BuildString(const ir::BinaryExpression *node, VReg lhs);
    void ConcatStrings(const ir::BinaryExpression *node, VReg lhs);
    void ToString(const ir::Expression *node, VReg arg);
    void CallBigIntUnaryOperator(const ir::Expression *node, VReg arg, util::StringView signature);
    void CallBigIntBinaryOperator(const ir::Expression *node, VReg lhs, VReg rhs, util::StringView signature);
    void CallBigIntBinaryComparison(const ir::Expression *node, VReg lhs, VReg rhs, util::StringView signature);
    void BuildTemplateString(const ir::TemplateLiteral *node);
    void InitObject(const ir::AstNode *node, checker::Signature const *signature,
                    const ArenaVector<ir::Expression *> &arguments)
    {
        CallImpl<InitobjShort, Initobj, InitobjRange>(node, signature, arguments);
    }
    bool IsDevirtualizedSignature(checker::Signature const *signature)
    {
        ES2PANDA_ASSERT(signature != nullptr && !signature->HasSignatureFlag(checker::SignatureFlags::STATIC));
        return signature->HasSignatureFlag(checker::SignatureFlags::FINAL | checker::SignatureFlags::PRIVATE |
                                           checker::SignatureFlags::CONSTRUCTOR);
    }

    void EmitEtsTypeof([[maybe_unused]] const ir::AstNode *node, [[maybe_unused]] const VReg reg)
    {
        Ra().Emit<EtsTypeof>(node, reg);
    }

    void EmitEtsIstrue([[maybe_unused]] const ir::AstNode *node, [[maybe_unused]] const VReg reg)
    {
        Ra().Emit<EtsIstrue>(node, reg);
    }

    void CallExact(const ir::AstNode *node, checker::Signature const *signature,
                   const ArenaVector<ir::Expression *> &arguments)
    {
        CallImpl<CallShort, Call, CallRange>(node, signature, arguments);
    }

    void CallExact(const ir::AstNode *const node, checker::Signature const *signature, const VReg arg0,
                   const ArenaVector<ir::Expression *> &arguments)
    {
        CallArgStart<CallShort, Call, CallRange>(node, signature, arg0, arguments);
    }

    void CallExact(const ir::AstNode *const node, const util::StringView name)
    {
        Ra().Emit<CallShort, 0>(node, AssemblerSignatureReference(name), dummyReg_, dummyReg_);
    }

    void CallExact(const ir::AstNode *const node, const util::StringView name, const VReg arg0)
    {
        Ra().Emit<CallShort, 1>(node, AssemblerSignatureReference(name), arg0, dummyReg_);
    }

    void CallExactDevirtual(const ir::AstNode *const node, const util::StringView name, const VReg arg0)
    {
        Ra().EmitDevirtual<CallShort, 1>(node, AssemblerSignatureReference(name), arg0, dummyReg_);
    }

    void CallExact(const ir::AstNode *const node, const util::StringView name, const VReg arg0, const VReg arg1)
    {
        Ra().Emit<CallShort>(node, AssemblerSignatureReference(name), arg0, arg1);
    }

    void CallExactDevirtual(const ir::AstNode *const node, const util::StringView name, const VReg arg0,
                            const VReg arg1)
    {
        Ra().EmitDevirtual<CallShort>(node, AssemblerSignatureReference(name), arg0, arg1);
    }

    void CallExact(const ir::AstNode *const node, const util::StringView name, const VReg arg0, const VReg arg1,
                   const VReg arg2)
    {
        Ra().Emit<Call, 3U>(node, AssemblerSignatureReference(name), arg0, arg1, arg2, dummyReg_);
    }

    void CallByName(const ir::AstNode *const node, const ir::MemberExpression::ComponentTypeMemberAccessors &signatures,
                    const VReg arg0, const ArenaVector<ir::Expression *> &arguments);

    void CallVirtual(const ir::AstNode *const node, checker::Signature const *signature, const VReg athis,
                     const ArenaVector<ir::Expression *> &arguments)
    {
        ES2PANDA_ASSERT(!signature->HasSignatureFlag(checker::SignatureFlags::STATIC));
        ES2PANDA_ASSERT(!signature->Owner()->GetDeclNode()->HasAnyModifier(ir::ModifierFlags::FINAL) || signature->IsFinal());
        if (IsDevirtualizedSignature(signature)) {
            CallArgStartDevirtual<CallShort, Call, CallRange>(node, signature, athis, arguments);
        } else {
            CallArgStart<CallVirtShort, CallVirt, CallVirtRange>(node, signature, athis, arguments);
        }
    }

    void CallVirtual(const ir::AstNode *const node, checker::Signature const *signature, const VReg athis)
    {
        if (IsDevirtualizedSignature(signature)) {
            CallExactDevirtual(node, signature->InternalName(), athis);
        } else {
            CallVirtual(node, signature->InternalName(), athis);
        }
    }

    void CallVirtual(const ir::AstNode *const node, checker::Signature const *signature, const VReg athis,
                     const VReg arg0)
    {
        if (IsDevirtualizedSignature(signature)) {
            CallExactDevirtual(node, signature->InternalName(), athis, arg0);
        } else {
            CallVirtual(node, signature->InternalName(), athis, arg0);
        }
    }

    void CallVirtual(const ir::AstNode *const node, const util::StringView name, const VReg athis)
    {
        Ra().Emit<CallVirtShort, 1>(node, AssemblerSignatureReference(name), athis, dummyReg_);
    }

    void CallVirtual(const ir::AstNode *const node, const util::StringView name, const VReg athis, const VReg arg0)
    {
        Ra().Emit<CallVirtShort>(node, AssemblerSignatureReference(name), athis, arg0);
    }

    // until a lowering for implicit super is available
    void CallRangeFillUndefined(const ir::AstNode *const node, checker::Signature const *const signature, const VReg thisReg);

    void CreateBigIntObject(const ir::AstNode *node, VReg arg0,
                            std::string_view signature = Signatures::BUILTIN_BIGINT_CTOR);

    void EmitLdaType(const ir::AstNode *node, util::StringView sv)
    {
        Sa().Emit<LdaType>(node, AssemblerReference(sv));
    }

    void EmitCheckCast(const ir::AstNode *node, util::StringView target, bool isNonnull)
    {
        if (isNonnull) {
            Sa().Emit<CheckcastNonnull>(node, AssemblerReference(target));
        } else if (target != Signatures::ANY_ASSEMBLY_TYPE) {
            Sa().Emit<Checkcast>(node, AssemblerReference(target));
        }
    }

    void EmitEtsAsyncAwait(const ir::AstNode *node, const VReg promise);
    void EmitEtsAsyncDispatch(const ir::AstNode *node);
    void EmitEtsAsyncUnpack(const ir::AstNode *node, const VReg promise);
    void EmitEtsAsyncResolve(const ir::AstNode *node, const VReg value);
    void EmitEtsAsyncReject(const ir::AstNode *node, const VReg error);

private:
    const VReg dummyReg_ = VReg::RegStart();

    util::StringView AssemblerReference(util::StringView ref);

    util::StringView AssemblerSignatureReference(util::StringView ref);

    util::StringView AssemblerReference(checker::Signature const *sig);

    void LoadConstantObject(const ir::Expression *node, const checker::Type *type);
    void CreateStringBuilder(const ir::BinaryExpression *node, VReg lhs, VReg builder);
    void StringBuilderAppend(const ir::AstNode *node, VReg builder);
    void AppendString(const ir::Expression *binExpr, VReg builder);
    void StringBuilder(const ir::Expression *left, const ir::Expression *right, VReg builder);
    void AppendTemplateString(const ir::TemplateLiteral *node);
    void ConcatTemplateString(const ir::TemplateLiteral *node);
    void UnaryMinus(const ir::AstNode *node);
    void UnaryTilde(const ir::AstNode *node);

    util::StringView ToAssemblerType(const es2panda::checker::Type *type) const;

    template <bool IS_SRTICT = false>
    void HandleDefinitelyNullishEquality(const ir::AstNode *node, VReg lhs, VReg rhs, Label *ifFalse);
    template <bool IS_SRTICT = false>
    void HandlePossiblyNullishEquality(const ir::AstNode *node, VReg lhs, VReg rhs, Label *ifFalse, Label *ifTrue);

    void EmitIsNull([[maybe_unused]] const ir::AstNode *node)
    {
        Sa().Emit<EtsIsnullvalue>(node);
    }

    void EmitIsInstance(const ir::AstNode *node, util::StringView target)
    {
        if (target != Signatures::ANY_ASSEMBLY_TYPE) {
            Sa().Emit<Isinstance>(node, AssemblerReference(target));
        } else {
            LoadAccumulatorBoolean(node, true);
        }
    }

    template <bool IS_SRTICT = false>
    void EmitEtsEquals([[maybe_unused]] const ir::AstNode *node, [[maybe_unused]] const VReg lhs,
                       [[maybe_unused]] const VReg rhs)
    {
        if constexpr (IS_SRTICT) {
            Ra().Emit<EtsStrictequals>(node, lhs, rhs);
        } else {
            Ra().Emit<EtsEquals>(node, lhs, rhs);
        }
    }

    template <typename T>
    void StoreValueIntoArray(const ir::AstNode *const node, const VReg arr, const VReg index)
    {
        Ra().Emit<T>(node, arr, index);
    }

    template <typename Br>
    void InverseCondition(const ir::AstNode *node, Br const &br, Label *target, bool inverse = true)
    {
        if (!inverse) {
            br(target);
            return;
        }
        Label *loc = AllocLabel();
        br(loc);
        JumpTo(node, target);
        SetLabel(node, loc);
    }

    template <bool IS_SRTICT = false>
    void RefEqualityLoose(const ir::AstNode *node, VReg lhs, VReg rhs, Label *ifFalse);

    template <typename Compare, typename Cond>
    void BinaryNumberComparison(const ir::AstNode *node, VReg lhs, Label *ifFalse)
    {
        Ra().Emit<Compare>(node, lhs);
        Sa().Emit<Cond>(node, ifFalse);
    }

    template <typename IntCompare, typename CondCompare, typename DynCompare, bool IS_STRICT = false>
    void BinaryEquality(const ir::AstNode *node, VReg lhs, Label *ifFalse);

    template <typename IntCompare, typename CondCompare, bool IS_STRICT = false>
    void BinaryEqualityCondition(const ir::AstNode *node, VReg lhs, Label *ifFalse);

    template <typename IntCompare, typename CondCompare>
    void BinaryRelation(const ir::AstNode *node, VReg lhs, Label *ifFalse);

    template <typename IntCompare, typename CondCompare>
    void BinaryRelationCondition(const ir::AstNode *node, VReg lhs, Label *ifFalse);

    template <typename CompareGreater, typename CompareLess, typename CondCompare>
    void BinaryFloatingPointComparison(const ir::AstNode *node, VReg lhs, Label *ifFalse)
    {
        if constexpr (std::is_same_v<CondCompare, Jgez> || std::is_same_v<CondCompare, Jgtz>) {
            BinaryNumberComparison<CompareGreater, CondCompare>(node, lhs, ifFalse);
        } else {
            BinaryNumberComparison<CompareLess, CondCompare>(node, lhs, ifFalse);
        }
    }

    template <typename IntOp, typename LongOp, typename FloatOp, typename DoubleOp>
    void BinaryArithmetic(const ir::AstNode *node, VReg lhs);

    template <typename IntOp, typename LongOp>
    void BinaryBitwiseArithmetic(const ir::AstNode *node, VReg lhs);

// NOLINTBEGIN(cppcoreguidelines-macro-usage, readability-container-size-empty, modernize-loop-convert)
#define COMPILE_ARG(idx)                                                                                       \
    ES2PANDA_ASSERT((idx) < arguments.size());                                                                 \
    ES2PANDA_ASSERT((idx) < signature->Params().size() || signature->RestVar() != nullptr);                    \
    auto *param##idx = (idx) < signature->Params().size() ? signature->Params()[(idx)] : signature->RestVar(); \
    auto *paramType##idx = param##idx->TsType();                                                               \
    auto ttctx##idx = TargetTypeContext(this, paramType##idx);                                                 \
    Compile(arguments[idx]);                                                                                   \
    VReg arg##idx = AllocReg();                                                                                \
    ApplyConversion(arguments[idx], nullptr);                                                                  \
    ApplyConversionAndStoreAccumulator(arguments[idx], arg##idx, paramType##idx)

    template <typename Short, typename General, typename Range>
    void CallArgStart(const ir::AstNode *const node, checker::Signature const *signature, const VReg argStart,
                      const ArenaVector<ir::Expression *> &arguments)
    {
        RegScope rs(this);
        const auto name = AssemblerReference(signature);

        switch (arguments.size()) {
            case 0U: {
                Ra().Emit<Short, 1>(node, name, argStart, dummyReg_);
                break;
            }
            case 1U: {
                COMPILE_ARG(0);
                Ra().Emit<Short>(node, name, argStart, arg0);
                break;
            }
            case 2U: {
                COMPILE_ARG(0);
                COMPILE_ARG(1);
                Ra().Emit<General, 3U>(node, name, argStart, arg0, arg1, dummyReg_);
                break;
            }
            case 3U: {
                COMPILE_ARG(0);
                COMPILE_ARG(1);
                COMPILE_ARG(2);
                Ra().Emit<General>(node, name, argStart, arg0, arg1, arg2);
                break;
            }
            default: {
                for (size_t idx = 0; idx < arguments.size(); idx++) {
                    COMPILE_ARG(idx);
                }

                Rra().Emit<Range>(node, argStart, arguments.size() + 1, name, argStart);
                break;
            }
        }
    }

    template <typename Short, typename General, typename Range>
    void CallArgStartDevirtual(const ir::AstNode *const node, checker::Signature const *signature, const VReg argStart,
                               const ArenaVector<ir::Expression *> &arguments)
    {
        RegScope rs(this);
        const auto name = AssemblerReference(signature);
        switch (arguments.size()) {
            case 0U: {
                Ra().EmitDevirtual<Short, 1>(node, name, argStart, dummyReg_);
                break;
            }
            case 1U: {
                COMPILE_ARG(0);
                Ra().EmitDevirtual<Short>(node, name, argStart, arg0);
                break;
            }
            case 2U: {
                COMPILE_ARG(0);
                COMPILE_ARG(1);
                Ra().EmitDevirtual<General, 3U>(node, name, argStart, arg0, arg1, dummyReg_);
                break;
            }
            case 3U: {
                COMPILE_ARG(0);
                COMPILE_ARG(1);
                COMPILE_ARG(2);
                Ra().EmitDevirtual<General>(node, name, argStart, arg0, arg1, arg2);
                break;
            }
            default: {
                for (size_t idx = 0; idx < arguments.size(); idx++) {
                    COMPILE_ARG(idx);
                }

                Rra().EmitDevirtual<Range>(node, argStart, arguments.size() + 1, name, argStart);
                break;
            }
        }
    }

    template <typename Short, typename General, typename Range>
    void CallImpl(const ir::AstNode *node, checker::Signature const *signature,
                  const ArenaVector<ir::Expression *> &arguments)
    {
        ES2PANDA_ASSERT(signature != nullptr);
        RegScope rs(this);
        auto name = AssemblerReference(signature);

        switch (arguments.size()) {
            case 0U: {
                Ra().Emit<Short, 0U>(node, name, dummyReg_, dummyReg_);
                break;
            }
            case 1U: {
                COMPILE_ARG(0);
                Ra().Emit<Short, 1U>(node, name, arg0, dummyReg_);
                break;
            }
            case 2U: {
                COMPILE_ARG(0);
                COMPILE_ARG(1);
                Ra().Emit<Short, 2U>(node, name, arg0, arg1);
                break;
            }
            case 3U: {
                COMPILE_ARG(0);
                COMPILE_ARG(1);
                COMPILE_ARG(2);
                Ra().Emit<General, 3U>(node, name, arg0, arg1, arg2, dummyReg_);
                break;
            }
            case 4U: {
                COMPILE_ARG(0);
                COMPILE_ARG(1);
                COMPILE_ARG(2);
                COMPILE_ARG(3);
                Ra().Emit<General, 4U>(node, name, arg0, arg1, arg2, arg3);
                break;
            }
            default: {
                VReg argStart = NextReg();

                for (size_t idx = 0; idx < arguments.size(); idx++) {
                    COMPILE_ARG(idx);
                }

                Rra().Emit<Range>(node, argStart, arguments.size(), name, argStart);
                break;
            }
        }
    }
#undef COMPILE_ARG

    // NOLINTEND(cppcoreguidelines-macro-usage, readability-container-size-empty, modernize-loop-convert)

    void ToBinaryResult(const ir::AstNode *node, Label *ifFalse);

    template <typename T>
    void LoadAccumulatorNumber(const ir::AstNode *node, T number, checker::TypeFlag targetType);
    template <typename T>
    void SetAccumulatorTargetType(const ir::AstNode *node, checker::TypeFlag typeKind, T number);
    template <typename T>
    bool EmitFloatingAccumulatorTargetType(const ir::AstNode *node, checker::TypeFlag typeKind, T number);
    void InitializeContainingClass();

    friend class TargetTypeContext;

    VReg acc_ {};
    const checker::Type *targetType_ {};
    const checker::ObjectType *containingObjectType_ {};
};

}  // namespace ark::es2panda::compiler

#endif
