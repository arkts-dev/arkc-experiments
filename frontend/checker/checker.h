/**
 * Copyright (c) 2021-2026 Huawei Device Co., Ltd.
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

#ifndef ES2PANDA_CHECKER_CHECKER_H
#define ES2PANDA_CHECKER_CHECKER_H

#include "checker/verifiedType.h"
#include "checker/checkerContext.h"

#include "checker/types/globalTypesHolder.h"
#include "util/diagnosticEngine.h"

namespace ark::es2panda::util {
class Options;
}  // namespace ark::es2panda::util

namespace ark::es2panda::parser {
class Program;
}  // namespace ark::es2panda::parser

namespace ark::es2panda::ir {
class AstNode;
class Expression;
class BlockStatement;
enum class AstNodeType : uint8_t;
}  // namespace ark::es2panda::ir

namespace ark::es2panda::varbinder {
class Binder;
class Decl;
class EnumVariable;
class FunctionDecl;
class LocalVariable;
class Scope;
class Variable;
}  // namespace ark::es2panda::varbinder

#include <cstddef>
#include <mutex>

#include "checker/types/ets/resizableArrayType.h"
#include "checker/types/ets/types.h"
#include "checker/resolveResult.h"
#include "ir/statements/annotationDeclaration.h"
#include "ir/expressions/callExpression.h"
#include "ir/visitor/AstVisitor.h"
#include "types/type.h"
#include "util/helpers.h"
#include "util/ustring.h"

namespace ark::es2panda::varbinder {
class RecordTable;
class FunctionParamScope;
}  // namespace ark::es2panda::varbinder

namespace ark::es2panda::checker {
class Checker;
class GlobalTypesHolder;
class SemanticAnalyzer;
class SavedCheckerContext;

using StringLiteralPool = std::unordered_map<util::StringView, Type *>;
using NumberLiteralPool = std::unordered_map<double, Type *>;
using FunctionParamsResolveResult = std::variant<std::vector<varbinder::LocalVariable *> &, bool>;
using TypeOrNode = std::variant<Type *, ir::AstNode *>;
using IndexInfoTypePair = std::pair<Type *, Type *>;
using PropertyMap = std::unordered_map<util::StringView, varbinder::LocalVariable *>;
using ArgRange = std::pair<uint32_t, uint32_t>;

struct Accessor final {
    bool isGetter {false};
    bool isSetter {false};
    bool isExternal {false};
};

struct PairHash final {
    size_t operator()(const std::pair<Type *, bool> &p) const
    {
        size_t hash1 = std::hash<Type *> {}(p.first);
        size_t hash2 = std::hash<bool> {}(p.second);
        return hash1 ^ (hash2 << 1ULL);
    }
};

template <typename T>
std::vector<T> ArenaVectorToStdVector(ArenaVector<T> const &av)
{
    std::vector<T> res;
    res.assign(av.begin(), av.end());
    return res;
}

template <typename T>
ArenaVector<T> StdVectorToArenaVector(std::vector<T> const &av, ArenaAllocator *allocator)
{
    ArenaVector<T> res {allocator->Adapter()};
    res.assign(av.begin(), av.end());
    return res;
}

using ComputedAbstracts =
    std::unordered_map<ObjectType *, std::pair<std::vector<FunctionType *>, std::unordered_set<ObjectType *>>>;
using ArrayMap = std::unordered_map<std::pair<Type *, bool>, ArrayType *, PairHash>;
using ObjectInstantiationMap = std::unordered_map<ObjectType *, std::unordered_map<std::string, ObjectType *>>;
template <typename T>
using TypeInstantiationCacheMap = std::unordered_map<std::string, T *>;
using GlobalArraySignatureMap = std::unordered_map<const ArrayType *, Signature *>;
using FunctionSignatureMap = std::unordered_map<FunctionType *, FunctionType *>;
using FunctionInterfaceMap = std::unordered_map<FunctionType *, ObjectType *>;
using FunctionalInterfaceMap = std::unordered_map<util::StringView, ObjectType *>;
using TypeMapping = std::unordered_map<Type const *, Type *>;
using ConstraintCheckRecord = std::tuple<const ArenaVector<Type *> *, const Substitution, lexer::SourcePosition>;
// can't use util::DiagnosticWithParams because std::optional can't contain references
using MaybeDiagnosticInfo =
    std::optional<std::pair<const diagnostic::DiagnosticKind, const util::DiagnosticMessageParams>>;
using AstNodePtr = ir::AstNode *;
using TypePtr = Type *;

bool IsSignatureAccessible(Signature *sig, ObjectType *containingClass, TypeRelation *relation);

class Checker final {
public:
    explicit Checker(ArenaAllocator *allocator, util::DiagnosticEngine &diagnosticEngine);
    ~Checker() = default;

    NO_COPY_SEMANTIC(Checker);
    NO_MOVE_SEMANTIC(Checker);

    [[nodiscard]] ArenaAllocator *Allocator() noexcept
    {
        return allocator_;
    }

    [[nodiscard]] varbinder::Scope *Scope() const noexcept
    {
        return scope_;
    }

    [[nodiscard]] CheckerContext &Context() noexcept
    {
        return context_;
    }

    [[nodiscard]] bool HasStatus(CheckerStatus status) noexcept
    {
        return (context_.Status() & status) != 0;
    }

    void RemoveStatus(CheckerStatus status) noexcept
    {
        context_.Status() &= ~status;
    }

    void AddStatus(CheckerStatus status) noexcept
    {
        context_.Status() |= status;
    }

    [[nodiscard]] TypeRelation *Relation() const noexcept
    {
        return relation_;
    }

    void InitGlobalTypes()
    {
        globalTypes_ = Allocator()->New<GlobalTypesHolder>(Allocator());
    }

    [[nodiscard]] GlobalTypesHolder *GetGlobalTypesHolder() const noexcept
    {
        return globalTypes_;
    }

    void SetGlobalTypesHolder(GlobalTypesHolder *globalTypes)
    {
        globalTypes_ = globalTypes;
    }

    [[nodiscard]] RelationHolder &IdenticalResults() noexcept
    {
        return identicalResults_;
    }

    [[nodiscard]] RelationHolder &AssignableResults() noexcept
    {
        return assignableResults_;
    }

    [[nodiscard]] RelationHolder &ComparableResults() noexcept
    {
        return comparableResults_;
    }

    [[nodiscard]] RelationHolder &UncheckedCastableResult() noexcept
    {
        return uncheckedCastableResults_;
    }

    [[nodiscard]] RelationHolder &SupertypeResults() noexcept
    {
        return supertypeResults_;
    }

    [[nodiscard]] std::unordered_map<const void *, Type *> &TypeStack() noexcept
    {
        return typeStack_;
    }

    void LogError(const diagnostic::DiagnosticKind &diagnostic,
                  const util::DiagnosticMessageParams &diagnosticParams = {});
    void LogError(const diagnostic::DiagnosticKind &diagnostic, const util::DiagnosticMessageParams &diagnosticParams,
                  const lexer::SourcePosition &pos);
    void LogError(const diagnostic::DiagnosticKind &diagnostic, const lexer::SourcePosition &pos);
    void LogTypeError(std::string_view message, const lexer::SourcePosition &pos);
    void LogTypeError(const util::DiagnosticMessageParams &list, const lexer::SourcePosition &pos);
    void LogDiagnostic(const diagnostic::DiagnosticKind &kind, const util::DiagnosticMessageParams &list,
                       const lexer::SourcePosition &pos);
    void LogDiagnostic(const diagnostic::DiagnosticKind &kind, const lexer::SourcePosition &pos)
    {
        LogDiagnostic(kind, {}, pos);
    }

    bool IsTypeIdenticalTo(Type *source, Type *target);
    bool IsTypeIdenticalTo(Type *source, Type *target, const diagnostic::DiagnosticKind &diagKind,
                           const util::DiagnosticMessageParams &diagParams, const lexer::SourcePosition &errPos);
    bool IsTypeIdenticalTo(Type *source, Type *target, const diagnostic::DiagnosticKind &diagKind,
                           const lexer::SourcePosition &errPos);
    bool IsTypeAssignableTo(Type *source, Type *target);
    bool IsTypeAssignableTo(Type *source, Type *target, const diagnostic::DiagnosticKind &diagKind,
                            const util::DiagnosticMessageParams &list, const lexer::SourcePosition &errPos);
    bool IsTypeComparableTo(Type *source, Type *target);
    bool IsTypeComparableTo(Type *source, Type *target, const diagnostic::DiagnosticKind &diagKind,
                            const util::DiagnosticMessageParams &list, const lexer::SourcePosition &errPos);
    bool AreTypesComparable(Type *source, Type *target);
    bool IsTypeEqualityComparableTo(Type *source, Type *target);
    void SetAnalyzer(SemanticAnalyzer *analyzer);
    checker::SemanticAnalyzer *GetAnalyzer() const;

    friend class ScopeContext;
    friend class TypeStackElement;
    friend class SavedCheckerContext;

    varbinder::Binder *Binder() const;

    Checker *CurrentChecker();
    bool IsCheckingPhase() const;

    util::DiagnosticEngine &DiagnosticEngine()
    {
        return diagnosticEngine_;
    }

    lexer::SourcePosition GetPositionForDiagnostic() const
    {
        return lexer::SourcePosition {Program()};
    }

    // NOTE: required only for evaluate.
    void Initialize(varbinder::Binder *varbinder);

    [[nodiscard]] bool IsAnyError();

private:
    parser::Program *Program() const;
    void SetProgram(parser::Program *program);

    enum UtilityType : std::uint_fast8_t { PARTIAL = 0U, READONLY, REQUIRED, AWAITED, RETURN_TYPE, TOTAL };

    template <std::size_t N>
    [[nodiscard]] std::unordered_map<Type *, Type *> &CachedUtilityTypes() noexcept
    {
        static_assert(N < static_cast<std::size_t>(UtilityType::TOTAL), "Invalid array index.");
        return cachedUtilityTypes_[N];
    }

private:
    ArenaAllocator *allocator_;
    CheckerContext context_;
    GlobalTypesHolder *globalTypes_ {nullptr};
    TypeRelation *relation_;
    SemanticAnalyzer *analyzer_ {};
    varbinder::Binder *varbinder_ {};
    parser::Program *program_ {};
    varbinder::Scope *scope_ {};
    util::DiagnosticEngine &diagnosticEngine_;

    RelationHolder identicalResults_ {Allocator()};
    RelationHolder assignableResults_ {Allocator()};
    RelationHolder comparableResults_ {Allocator()};
    RelationHolder uncheckedCastableResults_ {Allocator()};
    RelationHolder supertypeResults_ {Allocator()};

    std::unordered_map<const void *, Type *> typeStack_;
    std::array<std::unordered_map<Type *, Type *>, static_cast<std::size_t>(UtilityType::TOTAL)> cachedUtilityTypes_ {};

public:
    [[nodiscard]] static TypeFlag TypeKind(const Type *const type) noexcept;

    Type *GlobalByteType() const;
    Type *GlobalShortType() const;
    Type *GlobalIntType() const;
    Type *GlobalLongType() const;
    Type *GlobalFloatType() const;
    Type *GlobalDoubleType() const;
    Type *GlobalCharType() const;
    Type *GlobalBooleanType() const;
    Type *GlobalVoidType() const;
    Type *GlobalNullType() const;
    Type *GlobalUndefinedType() const;
    Type *GlobalAnyType() const;
    Type *GlobalNeverType() const;
    Type *GlobalStringLiteralType() const;
    Type *GlobalBigIntType() const;

    Type *GlobalByteBuiltinType() const;
    Type *GlobalShortBuiltinType() const;
    Type *GlobalIntBuiltinType() const;
    Type *GlobalLongBuiltinType() const;
    Type *GlobalFloatBuiltinType() const;
    Type *GlobalDoubleBuiltinType() const;
    Type *GlobalCharBuiltinType() const;
    Type *GlobalBooleanBuiltinType() const;

    ObjectType *GlobalObjectType() const;
    UnionType *GlobalUnionUndefinedNull() const;
    UnionType *GlobalUnionUndefinedNullObject() const;
    ObjectType *GlobalBuiltinClassType() const;
    ObjectType *GlobalBuiltinResizableArrayType() const;
    ObjectType *GlobalBuiltinStringType() const;
    ObjectType *GlobalBuiltinBigIntType() const;
    ObjectType *GlobalBuiltinTypeType() const;
    ObjectType *GlobalBuiltinErrorType() const;
    ObjectType *GlobalStringBuilderBuiltinType() const;
    ObjectType *GlobalBuiltinPromiseType() const;
    ObjectType *GlobalBuiltinFunctionType() const;
    ObjectType *GlobalBuiltinIterableType() const;
    ObjectType *GlobalBuiltinIteratorType() const;
    ObjectType *GlobalBuiltinIteratorResultType() const;
    ObjectType *GlobalBuiltinBoxType(Type *contents);

    ObjectType *GlobalBuiltinFunctionType(size_t nargs, bool hasRest) const;
    ObjectType *GlobalBuiltinLambdaType(size_t nargs, bool hasRest) const;
    size_t GlobalBuiltinFunctionTypeVariadicThreshold() const;

    [[nodiscard]] ObjectType *GlobalBuiltinTupleType(size_t nargs) const;

    GlobalArraySignatureMap &GlobalArrayTypes();
    const GlobalArraySignatureMap &GlobalArrayTypes() const;

    const auto &UnionAssemblerTypes() const
    {
        return unionAssemblerTypes_;
    }

    auto &UnionAssemblerTypes()
    {
        return unionAssemblerTypes_;
    }

    Type *GlobalTypeError() const;
    [[nodiscard]] Type *InvalidateType(ir::Typed<ir::AstNode> *node);
    [[nodiscard]] Type *TypeError(ir::Typed<ir::AstNode> *node, const diagnostic::DiagnosticKind &diagKind,
                                  const lexer::SourcePosition &at);
    [[nodiscard]] Type *TypeError(ir::Typed<ir::AstNode> *node, const diagnostic::DiagnosticKind &diagKind,
                                  const util::DiagnosticMessageParams &list, const lexer::SourcePosition &at);
    [[nodiscard]] Type *TypeError(varbinder::Variable *var, const diagnostic::DiagnosticKind &diagKind,
                                  const lexer::SourcePosition &at);
    [[nodiscard]] Type *TypeError(varbinder::Variable *var, const diagnostic::DiagnosticKind &diagKind,
                                  const util::DiagnosticMessageParams &list, const lexer::SourcePosition &at);

    void InitializeBuiltins(varbinder::Binder *varbinder);
    void InitializeBuiltin(varbinder::Variable *var, const util::StringView &name);
    bool StartChecker([[maybe_unused]] varbinder::Binder *varbinder, const util::Options &options);
    Type *CheckTypeCached(ir::Expression *expr);
    Type *GetTypeFromVariableDeclaration(varbinder::Variable *const var);
    Type *GetTypeOfVariable([[maybe_unused]] varbinder::Variable *var);
    Type *GuaranteedTypeForUncheckedCast(Type *base, Type *substituted);
    Type *GuaranteedTypeForUncheckedCallReturn(Signature *sig);
    Type *GuaranteedTypeForUncheckedPropertyAccess(varbinder::Variable *prop);
    Type *GuaranteedTypeForUnionFieldAccess(ir::MemberExpression *memberExpression, UnionType *etsUnionType);
    void ReputCheckerData();

    // Object
    void CheckObjectLiteralKeys(const ArenaVector<ir::Expression *> &properties);
    Type *BuildBasicClassProperties(ir::ClassDefinition *classDef);
    Type *BuildBasicInterfaceProperties(ir::TSInterfaceDeclaration *interfaceDecl);
    ObjectType *GetSuperType(ObjectType *type);
    ArenaVector<ObjectType *> const &GetInterfaces(ObjectType *type);
    void GetInterfacesOfClass(ObjectType *type);
    void GetInterfacesOfInterface(ObjectType *type);
    void ValidateImplementedInterface(ObjectType *type, Type *interface, std::unordered_set<Type *> *extendsSet,
                                      const lexer::SourcePosition &pos, bool isImplementsClause);
    void ResolveDeclaredMembersOfObject(const Type *type);
    std::optional<std::size_t> GetTupleElementAccessValue(const ir::Expression *expr);
    bool ValidateArrayIndex(ir::Expression *expr, bool relaxed = false);
    bool ValidateResizableArrayDimension(ir::Expression *expr, size_t dimensionIndex = 1U);
    bool ValidateTupleIndex(const TupleType *tuple, ir::MemberExpression *expr, bool reportError = true);
    Type *CheckThisOrSuperAccess(ir::Expression *node, ObjectType *classType, std::string_view msg);
    void CreateTypeForClassOrInterfaceTypeParameters(ObjectType *type);
    TypeParameter *SetUpParameterType(ir::TSTypeParameter *param);
    void GetInterfacesOfClass(ObjectType *type, ArenaVector<ObjectType *> &interfaces);
    void CheckIfOverrideIsValidInInterface(ObjectType *classType, Signature *sig, Signature *sigFunc);
    void CheckFunctionRedeclarationInInterface(ObjectType *classType, ArenaVector<Signature *> &similarSignatures,
                                               Signature *sigFunc);
    void ValidateAbstractMethodsToBeImplemented(std::vector<FunctionType *> &abstractsToBeImplemented,
                                                ObjectType *classType,
                                                const std::vector<Signature *> &implementedSignatures);
    void ValidateOptionalPropOverriding(const std::vector<FunctionType *> &optionalProps, ObjectType *classType);
    void ApplyModifiersAndRemoveImplementedAbstracts(std::vector<FunctionType *>::iterator &it,
                                                     std::vector<FunctionType *> &abstractsToBeImplemented,
                                                     ObjectType *classType, bool &functionOverridden,
                                                     const Accessor &isGetSetExternal);
    void ValidateAbstractSignature(std::vector<FunctionType *>::iterator &it,
                                   std::vector<FunctionType *> &abstractsToBeImplemented,
                                   const std::vector<Signature *> &implementedSignatures, bool &functionOverridden,
                                   Accessor &isGetSetExternal);
    void ValidateNonOverriddenFunction(ObjectType *classType, std::vector<FunctionType *>::iterator &it,
                                       std::vector<FunctionType *> &abstractsToBeImplemented, bool &functionOverridden,
                                       const Accessor &isGetSet);
    void MaybeReportErrorsForOverridingValidation(std::vector<FunctionType *> &abstractsToBeImplemented,
                                                  ObjectType *classType, const lexer::SourcePosition &pos,
                                                  bool reportError);
    void AddAccessorFlagsForOptionalPropInterface(ObjectType *classType, ObjectType *interfaceType,
                                                  ir::MethodDefinition *ifaceMethod);
    void ValidateOverriding(ObjectType *classType, const lexer::SourcePosition &pos);
    void CheckInterfaceFunctions(ObjectType *classType);
    void CollectImplementedMethodsFromInterfaces(ObjectType *classType, std::vector<Signature *> *implementedSignatures,
                                                 std::vector<FunctionType *> *optionalProps,
                                                 const std::vector<FunctionType *> &abstractsToBeImplemented);
    void AddImplementedSignature(std::vector<Signature *> *implementedSignatures, varbinder::LocalVariable *function,
                                 FunctionType *it);
    void AddOptionalProps(std::vector<FunctionType *> *optionalPropSignatures, varbinder::LocalVariable *function);
    void CheckInnerClassMembers(const ObjectType *classType);
    void CheckLocalClass(ir::ClassDefinition *classDef, CheckerStatus &checkerStatus);
    void CheckClassDefinition(ir::ClassDefinition *classDef);
    void CheckClassElement(ir::ClassDefinition *classDef);
    void CheckClassAnnotations(ir::ClassDefinition *classDef);
    void CheckInterfaceAnnotations(ir::TSInterfaceDeclaration *interfaceDecl);
    void CheckConstructors(ir::ClassDefinition *classDef, ObjectType *classType);
    void FindAssignment(const ir::AstNode *node, const varbinder::LocalVariable *classVar, bool &initialized);
    void FindAssignments(const ir::AstNode *node, const varbinder::LocalVariable *classVar, bool &initialized);
    void CheckConstFields(const ObjectType *classType);
    void CheckConstFieldInitialized(const ObjectType *classType, varbinder::LocalVariable *classVar);
    void CheckConstFieldInitialized(const Signature *signature, varbinder::LocalVariable *classVar);
    void ComputeAbstractsFromInterface(ObjectType *interfaceType);
    std::vector<FunctionType *> &GetAbstractsForClass(ObjectType *classType);
    std::vector<Signature *> CollectAbstractSignaturesFromObject(const ObjectType *objType);
    void CreateFunctionTypesFromAbstracts(const std::vector<Signature *> &abstracts,
                                          std::vector<FunctionType *> *target);
    void CheckCyclicConstructorCall(Signature *signature);
    void CheckAnnotationReference(const ir::MemberExpression *memberExpr, const varbinder::LocalVariable *prop);
    std::vector<ResolveResult *> HandlePropertyResolution(varbinder::LocalVariable *const prop,
                                                          ir::MemberExpression *const memberExpr,
                                                          varbinder::Variable *const globalFunctionVar,
                                                          PropertySearchFlags searchFlag);
    std::vector<ResolveResult *> ResolveMemberReference(const ir::MemberExpression *memberExpr, ObjectType *target);
    varbinder::LocalVariable *ResolveOverloadReference(const ir::Identifier *ident, ObjectType *objType,
                                                       PropertySearchFlags searchFlags);
    void WarnForEndlessLoopInGetterSetter(const ir::MemberExpression *const memberExpr);

    varbinder::Variable *ResolveInstanceExtension(const ir::MemberExpression *memberExpr);
    void CheckImplicitSuper(ObjectType *classType, Signature *ctorSig);
    void CheckThisOrSuperCallInConstructor(ObjectType *classType, Signature *ctorSig);
    void CheckExpressionsInConstructor(const ArenaVector<const ir::Expression *> &arguments);
    ArenaVector<const ir::Expression *> CheckMemberOrCallOrObjectExpressionInConstructor(const ir::Expression *arg);
    bool CheckSuperMemberBeforeCtorCall(const ir::MemberExpression *expr);
    void CheckSuperclassAccessibleDefaultCtor(ObjectType *classType, ObjectType *superType,
                                              ir::ClassDefinition *classDef);
    void CheckValidInheritance(ObjectType *classType, ir::ClassDefinition *classDef);
    bool ReportInterfaceAccessorTypeMismatchIfNeeded(FunctionType *propType, util::StringView propName,
                                                     const lexer::SourcePosition &errorPos);
    void CheckProperties(ObjectType *classType, ir::ClassDefinition *classDef, varbinder::LocalVariable *it,
                         varbinder::LocalVariable *found, ObjectType *interfaceFound);
    void CheckReadonlyClassPropertyInImplementedInterface(ObjectType *classType, varbinder::LocalVariable *field);
    void TransformProperties(ObjectType *classType);
    void CheckGetterSetterProperties(ObjectType *classType);
    void ComputeApparentType(Type *type);
    [[nodiscard]] Type *GetApparentType(Type *type);
    [[nodiscard]] Type const *GetApparentType(Type const *type) const;
    Type *GetConstantBuiltinType(Type *type);

    // Type creation
    ByteType *CreateByteType(int8_t value);
    BooleanType *CreateBooleanType(bool value);
    DoubleType *CreateDoubleType(double value);
    FloatType *CreateFloatType(float value);
    IntType *CreateIntType(int32_t value);
    LongType *CreateLongType(int64_t value);
    ShortType *CreateShortType(int16_t value);
    CharType *CreateCharType(char16_t value);
    BigIntType *CreateBigIntLiteralType(util::StringView value);
    StringType *CreateStringLiteralType(util::StringView value);
    ResizableArrayType *CreateMultiDimResizableArrayType(Type *element, size_t dimSize);
    ResizableArrayType *CreateResizableArrayType(Type *element);
    ArrayType *CreateArrayType(Type *elementType, bool isValueArray = false);

    Type *CreateUnionType(Span<Type *const> constituentTypes, bool needSubtypeReduction = false);
    template <size_t N>
    Type *CreateUnionType(Type *const (&arr)[N])  // NOLINT(modernize-avoid-c-arrays)
    {
        return CreateUnionType(Span(arr));
    }
    Type *CreateUnionType(std::vector<Type *> &&constituentTypes)
    {
        return CreateUnionType(Span<Type *const>(constituentTypes));
    }

    TupleType *CreateTupleType(Span<Type *const> elements, bool readonly);
    TupleType *CreateTupleType(std::vector<Type *> &&elements, bool readonly)
    {
        return CreateTupleType(Span<Type *const>(elements), readonly);
    }

    Type *CreateUnionFromKeyofType(ObjectType *const type);
    TupleType *CreateTupleType(const ArenaVector<Type *> &typeList);
    TypeAliasType *CreateTypeAliasType(util::StringView name, const ir::AstNode *declNode, bool isRecursive = false);
    FunctionType *CreateArrowType(Signature *signature);
    FunctionType *CreateMethodType(util::StringView name, ArenaVector<Signature *> &&signatures);
    ExtensionFuncHelperType *CreateExtensionFuncHelperType(FunctionType *classMethodType,
                                                           FunctionType *extensionFunctionType);
    TypeParameter *CreateTypeParameter();

    ObjectType *CreateObjectType(
        ir::AstNode *declNode, ObjectFlags flags,
        /* this parameter maintanis the behavior of the broken ast-cache logic, avoid it whenever possible */
        std::optional<std::pair<ArenaAllocator *, TypeRelation *>> caches = std::nullopt);
    ObjectType *CreateObjectTypeOrBuiltin(ir::AstNode *declNode, ObjectFlags flags);
    std::tuple<util::StringView, SignatureInfo *> CreateBuiltinArraySignatureInfo(const ArrayType *arrayType,
                                                                                  size_t dim);
    Signature *CreateBuiltinArraySignature(const ArrayType *arrayType, size_t dim);
    ObjectType *CreatePromiseOf(Type *type);

    Signature *CreateSignature(SignatureInfo *info, Type *returnType, ir::ScriptFunction *func);
    Signature *CreateSignature(SignatureInfo *info, Type *returnType, ir::ScriptFunctionFlags sff, bool hasReceiver);
    SignatureInfo *CreateSignatureInfo();

    // Arithmetic
    bool CheckBinaryOperatorForBigInt(Type *left, Type *right, lexer::TokenType op);
    [[nodiscard]] bool CheckBinaryPlusMultDivOperandsForUnionType(const Type *leftType, const Type *rightType,
                                                                  const ir::Expression *left,
                                                                  const ir::Expression *right);
    // CC-OFFNXT(G.FUN.01-CPP) solid logic
    std::tuple<Type *, Type *> CheckBinaryOperator(ir::Expression *left, ir::Expression *right, ir::Expression *expr,
                                                   lexer::TokenType operationType, lexer::SourcePosition pos,
                                                   bool forcePromotion = false);
    std::tuple<Type *, Type *> CheckArithmeticOperations(
        ir::Expression *expr,
        std::tuple<ir::Expression *, ir::Expression *, lexer::TokenType, lexer::SourcePosition> op, bool isEqualOp,
        std::tuple<checker::Type *, checker::Type *, Type *, Type *> types);
    checker::Type *CheckBinaryOperatorMulDivMod(
        std::tuple<ir::Expression *, ir::Expression *, lexer::TokenType, lexer::SourcePosition> op, bool isEqualOp,
        std::tuple<checker::Type *, checker::Type *, Type *, Type *> types);

    checker::Type *CheckBinaryBitwiseOperatorForNumericEnums(checker::Type *const leftType,
                                                             checker::Type *const rightType);

    checker::Type *CheckBinaryOperatorExponentiation(
        std::tuple<ir::Expression *, ir::Expression *, lexer::TokenType, lexer::SourcePosition> op, bool isEqualOp,
        std::tuple<checker::Type *, checker::Type *, Type *, Type *> types);

    checker::Type *CheckBinaryOperatorPlus(
        std::tuple<ir::Expression *, ir::Expression *, lexer::TokenType, lexer::SourcePosition> op, bool isEqualOp,
        std::tuple<checker::Type *, checker::Type *, Type *, Type *> types);
    checker::Type *CheckBinaryOperatorShift(
        std::tuple<ir::Expression *, ir::Expression *, lexer::TokenType, lexer::SourcePosition> op, bool isEqualOp,
        std::tuple<checker::Type *, checker::Type *, Type *, Type *> types);
    checker::Type *CheckBinaryOperatorBitwise(
        std::tuple<ir::Expression *, ir::Expression *, lexer::TokenType, lexer::SourcePosition> op, bool isEqualOp,
        std::tuple<checker::Type *, checker::Type *, Type *, Type *> types);
    // CC-OFFNXT(G.FUN.01-CPP) solid logic
    checker::Type *CheckBinaryOperatorLogical(ir::Expression *left, ir::Expression *right, checker::Type *leftType,
                                              checker::Type *rightType, Type *unboxedL, Type *unboxedR);
    std::tuple<Type *, Type *> CheckBinaryOperatorStrictEqual(ir::Expression *left, lexer::TokenType operationType,
                                                              lexer::SourcePosition pos, checker::Type *leftType,
                                                              checker::Type *rightType);
    // CC-OFFNXT(G.FUN.01-CPP) solid logic
    std::tuple<Type *, Type *> CheckBinaryOperatorLessGreater(ir::Expression *left, ir::Expression *right,
                                                              lexer::TokenType operationType, lexer::SourcePosition pos,
                                                              bool isEqualOp, checker::Type *leftType,
                                                              checker::Type *rightType, Type *unboxedL, Type *unboxedR);
    std::tuple<Type *, Type *> CheckBinaryOperatorInstanceOf(const ir::Expression *right, checker::Type *leftType,
                                                             checker::Type *rightType, lexer::SourcePosition pos);
    checker::Type *CheckBinaryOperatorNullishCoalescing(ir::Expression *left, ir::Expression *right,
                                                        lexer::SourcePosition pos);
    bool CheckIfNumeric(Type *type);
    bool CheckIfFloatingPoint(Type *type);

    bool ValidateArrayTypeInitializerByElement(ir::ArrayExpression *node, Type *target);
    Type *HandleArithmeticOperationOnTypes(Type *left, Type *right, lexer::TokenType operationType);
    void SetGenerateValueOfFlags(std::tuple<checker::Type *, checker::Type *, Type *, Type *> types,
                                 std::tuple<ir::Expression *, ir::Expression *> nodes);
    template <typename TargetType>
    Type *PerformRelationOperationOnTypes(Type *left, Type *right, lexer::TokenType operationType);

    // Function
    static bool NeedTypeInference(const ir::ScriptFunction *lambda);
    void InferTypesForLambda(ir::ScriptFunction *lambda, ir::FunctionType *calleeType,
                             Signature *maybeSubstitutedFunctionSig = nullptr);
    void InferTypesForLambda(ir::ScriptFunction *lambda, Signature *signature);
    void TryInferTypeForLambdaTypeAlias(ir::ArrowFunctionExpression *expr, FunctionType *calleeType);

    ArenaSubstitution *NewArenaSubstitution()
    {
        return Allocator()->New<ArenaSubstitution>(Allocator()->Adapter());
    }

    static Substitution ArenaSubstitutionToSubstitution(const ArenaSubstitution *orig);
    void EmplaceSubstituted(Substitution *substitution, TypeParameter *tparam, Type *typeArg);
    void EmplaceSubstituted(ArenaSubstitution *substitution, TypeParameter *tparam, Type *typeArg);

    [[nodiscard]] bool EnhanceSubstitutionForType(const ArenaVector<Type *> &typeParams, Type *paramType,
                                                  Type *argumentType, Substitution *substitution);
    std::pair<ArenaVector<Type *>, bool> CreateUnconstrainedTypeParameters(
        ir::TSTypeParameterDeclaration const *typeParams);
    bool PrecheckTypeParameterConstraintCycles(ir::TSTypeParameterDeclaration const *typeParams);
    bool ValidateTypeParameterConstraints(ir::TSTypeParameterDeclaration const *typeParams);
    [[nodiscard]] std::optional<Substitution> CheckTypeParamsAndBuildSubstitutionIfValid(
        Signature *signature, const ArenaVector<ir::TypeNode *> &params, const lexer::SourcePosition &pos);
    void AssignTypeParameterConstraints(ir::TSTypeParameterDeclaration const *typeParams);
    void LogSignatureMismatch(ArenaVector<Signature *> const &signatures,
                              const ArenaVector<ir::Expression *> &arguments, const lexer::SourcePosition &pos,
                              std::string_view signatureKind);
    Signature *FirstMatchSignatures(ArenaVector<Signature *> &signatures, ir::CallExpression *expr);
    Signature *MatchOrderSignatures(ArenaVector<Signature *> &signatures,
                                    const ArenaVector<ir::Expression *> &arguments, const ir::Expression *expr,
                                    TypeRelationFlag validateFlags, std::string_view signatureKind = "call");

    Signature *ResolveConstructExpression(ObjectType *type, ir::NewClassInstanceExpression *expr);
    Signature *ComposeSignature(ir::ScriptFunction *func, SignatureInfo *signatureInfo, Type *returnType,
                                varbinder::Variable *nameVar);
    Type *ComposeReturnType(ir::TypeNode *typeAnnotation, bool isAsync);
    SignatureInfo *ComposeSignatureInfo(ir::TSTypeParameterDeclaration *typeParams,
                                        ArenaVector<ir::Expression *> const &params);
    Type *ResolvePreferredReturnTypeForAsyncFunction(ir::ScriptFunction *expr);
    void BuildFunctionSignature(ir::ScriptFunction *func, bool isConstructSig = false);
    FunctionType *BuildMethodType(ir::ScriptFunction *func);
    Type *BuildMethodSignature(ir::MethodDefinition *method);
    static Signature *GetSignatureFromMethodDefinition(const ir::MethodDefinition *methodDef);
    bool CheckIdenticalOverloads(FunctionType *func, FunctionType *overload, const ir::MethodDefinition *currentFunc,
                                 bool omitSameAsm = false,
                                 TypeRelationFlag relationFlags = TypeRelationFlag::NO_RETURN_TYPE_CHECK);
    static bool HasSameAssemblySignature(Signature const *const sig1, Signature const *const sig2,
                                         bool returnTypeCheck = true) noexcept;
    static bool HasSameAssemblySignatures(FunctionType const *const func1, FunctionType const *const func2,
                                          bool returnTypeCheck) noexcept;
    static bool HasParameterlessConstructor(checker::Type *type);
    Signature *AdjustForTypeParameters(Signature *source, Signature *target);
    void CheckOverride(Signature *signature);
    [[nodiscard]] bool IsReturnTypeSubstitutable(Signature *s1, Signature *s2);
    void ValidateSignatureAccessibility(ObjectType *callee, Signature *signature, const lexer::SourcePosition &pos,
                                        const MaybeDiagnosticInfo &maybeErrorInfo = std::nullopt);

    // CC-OFFNXT(G.FUN.01-CPP) solid logic
    ir::MethodDefinition *CreateMethod(const util::StringView &name, ir::ModifierFlags modifiers,
                                       ir::ScriptFunctionFlags flags, ArenaVector<ir::Expression *> &&params,
                                       varbinder::FunctionParamScope *paramScope, ir::TypeNode *returnType,
                                       ir::AstNode *body);
    varbinder::FunctionParamScope *CopyParams(
        const ArenaVector<ir::Expression *> &params, ArenaVector<ir::Expression *> &outParams,
        ArenaUnorderedMap<varbinder::Variable *, varbinder::Variable *> *paramVarMap);
    void ReplaceScope(ir::AstNode *root, ir::AstNode *oldNode, varbinder::Scope *newScope);

    // Helpers
    std::string FunctionalInterfaceInvokeName(size_t arity, bool hasRest);
    static std::string GetAsyncImplName(const util::StringView &name);
    static std::string GetAsyncImplName(ir::MethodDefinition *asyncMethod);
    std::vector<util::StringView> GetNameForSynteticObjectType(const util::StringView &source);
    template <checker::PropertyType TYPE>
    void BindingsModuleObjectAddProperty(checker::ObjectType *moduleObjType, ir::ResolvedImportDeclaration *importDecl,
                                         const varbinder::Scope::VariableMap &bindings,
                                         const util::StringView &importPath);
    std::vector<util::StringView> FindPropNameForNamespaceImport(const util::StringView &originalName,
                                                                 const util::StringView &importPath);
    void SetPropertiesForModuleObject(checker::ObjectType *moduleObjType, const util::StringView &importPath,
                                      ir::ResolvedImportDeclaration *importDecl = nullptr);
    void SetrModuleObjectTsType(ir::Identifier *local, checker::ObjectType *moduleObjType);
    Type *GetReferencedTypeFromBase(Type *baseType, ir::Expression *name);
    Type *GetReferencedTypeBase(ir::Expression *name);
    Type *ResolveReferencedType(varbinder::LocalVariable *refVar, const ir::Expression *name);
    Type *GetTypeFromInterfaceReference(varbinder::Variable *var);
    Type *GetTypeFromTypeAliasReference(varbinder::Variable *var);
    Type *GetTypeFromClassReference(varbinder::Variable *var);
    Type *GetNormalizedType(Type *tsType);
    void ValidateGenericTypeAliasForClonedNode(ir::TSTypeAliasDeclaration *typeAliasNode,
                                               const ir::TSTypeParameterInstantiation *exactTypeParams);
    Type *HandleTypeAlias(ir::Expression *name, const ir::TSTypeParameterInstantiation *typeParams,
                          ir::TSTypeAliasDeclaration *const typeAliasNode);
    bool CheckMinimumTypeArgsPresent(const ir::TSTypeAliasDeclaration *typeAliasNode,
                                     const ir::TSTypeParameterInstantiation *typeParams);
    static ir::TypeNode *ResolveTypeNodeForTypeArg(const ir::TSTypeAliasDeclaration *typeAliasNode,
                                                   const ir::TSTypeParameterInstantiation *typeParams, size_t idx);
    Type *GetTypeFromTypeParameterReference(varbinder::LocalVariable *var, const lexer::SourcePosition &pos);
    Type *GetNonConstantType(Type *type);
    checker::Type *GetElementTypeOfArray(checker::Type *type) const;
    const checker::Type *GetElementTypeOfArray(const checker::Type *type) const;
    Type *GetElementTypeOfIteratorMethod(ObjectType *sourceType, const ir::Expression *expr, bool reportDiagnostics);
    [[nodiscard]] bool HasStandardLibraryIterableInterface(ObjectType *type);
    Type *NormalizeSpreadType(Type *type);
    [[nodiscard]] bool IsValidSpreadType(Type *type);
    [[nodiscard]] bool IsIterableSpreadType(Type *type);
    Type *GetElementTypeOfSpreadType(Type *type);
    void ValidateUnaryOperatorOperand(varbinder::Variable *variable, ir::Expression *expr);
    void CheckFunctionSignatureAnnotations(const ArenaVector<ir::Expression *> &params,
                                           ir::TSTypeParameterDeclaration *typeParams,
                                           ir::TypeNode *returnTypeAnnotation);
    bool CheckAndLogInvalidThisUsage(const ir::TypeNode *type, const diagnostic::DiagnosticKind &diagnostic);
    bool IsFixedArray(ir::TypeReferencePart *part);
    bool IsValueArray(ir::TypeReferencePart *part);
    void ValidateThisUsage(const ir::TypeNode *returnTypeAnnotation);

    template <typename T>
    void CheckAnnotations(ir::AnnotationAllowed<T> *node)
    {
        if (node->HasAnnotations()) {
            CheckAnnotations(node->Annotations());
        }
    }

    void CheckAmbientAnnotation(ir::AnnotationDeclaration *annoImpl, ir::AnnotationDeclaration *annoDecl);
    bool CheckAmbientAnnotationFieldInitializerValue(ir::Expression *init, ir::Expression *expected);
    bool CheckAmbientAnnotationFieldInitializer(ir::Expression *init, ir::Expression *expected);
    void CheckAnnotationRetention(ir::AnnotationUsage *anno);
    void CheckAnnotationTarget(ir::AnnotationUsage *anno);
    std::optional<ir::AnnotationTargets> GetFunctionTarget(ir::ScriptFunction *func);
    std::optional<ir::AnnotationTargets> GetParentNodeTarget(ir::AstNode *parent);
    void HandleAnnotationRetention(ir::AnnotationUsage *anno, ir::AnnotationDeclaration *annoDecl);
    void HandleAnnotationTarget(ir::AnnotationUsage *anno, ir::AnnotationDeclaration *annoDecl);
    void CheckStandardAnnotation(ir::AnnotationUsage *anno);
    void CheckAnnotationPropertyType(ir::ClassProperty *property);
    void CheckSinglePropertyAnnotation(ir::AnnotationUsage *st, ir::AnnotationDeclaration *annoDecl);
    void CheckMultiplePropertiesAnnotation(ir::AnnotationUsage *st, util::StringView const &baseName,
                                           ArenaUnorderedMap<util::StringView, ir::ClassProperty *> &fieldMap);
    void InferLambdaInAssignmentExpression(ir::AssignmentExpression *const expr);
    void InferAliasLambdaType(ir::TypeNode *localTypeAnnotation, ir::ArrowFunctionExpression *init);
    Type *ApplyUnaryOperatorPromotion(ir::Expression *expr, Type *type, bool isCondExpr = false);
    Type *GetUnaryOperatorPromotedType(Type *type, const bool doPromotion = true);

    checker::Type *FixOptionalVariableType(varbinder::Variable *const bindingVar, ir::ModifierFlags flags);
    void CheckEnumType(ir::Expression *init, checker::Type *initType, const util::StringView &varName);
    void CheckRecordType(ir::Expression *init, checker::Type *recordType);
    checker::Type *CheckVariableDeclaration(ir::Identifier *ident, ir::TypeNode *typeAnnotation, ir::Expression *init,
                                            ir::ModifierFlags flags);
    void CheckTruthinessOfType(ir::Expression *expr);

    bool CheckNonNullish(ir::Expression const *expr);
    Type *GetNonNullishType(Type *type);
    Type *RemoveNullType(Type *type);
    Type *RemoveUndefinedType(Type *type);
    std::pair<Type *, Type *> RemoveNullishTypes(Type *type);

    void ConcatConstantString(util::UString &target, Type *type);
    Type *HandleStringConcatenation(Type *leftType, Type *rightType);
    Type *ResolveIdentifier(ir::Identifier *ident);
    FunctionType *FindFunctionInVectorGivenByName(util::StringView name, std::vector<FunctionType *> &list);
    void MergeComputedAbstracts(std::vector<FunctionType *> &merged, std::vector<FunctionType *> &current);
    void MergeSignatures(FunctionType *target, FunctionType *source);
    ir::AstNode *FindAncestorGivenByType(ir::AstNode *node, ir::AstNodeType type, const ir::AstNode *endNode = nullptr);
    util::StringView GetContainingObjectNameFromSignature(Signature *signature);
    bool IsFunctionContainsSignature(FunctionType *funcType, Signature *signature);
    bool CheckFunctionContainsClashingSignature(const FunctionType *funcType, Signature *signature);
    static bool IsReferenceType(const Type *type)
    {
        return type->IsReferenceType();
    }
    void ValidatePropertyAccess(varbinder::Variable *var, ObjectType *obj, ir::Expression const *expr);
    varbinder::VariableFlags GetAccessFlagFromNode(const ir::AstNode *node);
    Type *CheckSwitchDiscriminant(ir::Expression *discriminant);
    Type *MaybeUnboxInRelation(Type *objectType);
    Type *MaybeUnboxConditionalInRelation(Type *objectType);
    Type *MaybeBoxInRelation(Type *objectType);
    Type *MaybeBoxExpression(ir::Expression *expr);
    Type *MaybeBoxType(Type *type) const;
    Type *MaybeUnboxType(Type *type) const;
    Type const *MaybeBoxType(Type const *type) const;
    Type const *MaybeUnboxType(Type const *type) const;
    void CheckForSameSwitchCases(ArenaVector<ir::SwitchCaseStatement *> const &cases);
    std::string GetStringFromIdentifierValue(checker::Type *caseType) const;
    bool CompareIdentifiersValuesAreDifferent(ir::Expression *compareValue, const std::string &caseValue);
    varbinder::Variable *FindVariableInFunctionScope(
        util::StringView name, const varbinder::ResolveBindingOptions options = varbinder::ResolveBindingOptions::ALL);
    std::pair<varbinder::Variable *, const ObjectType *> FindVariableInClassOrEnclosing(util::StringView name,
                                                                                        const ObjectType *classType);
    varbinder::Variable *FindVariableInGlobal(
        const ir::Identifier *identifier,
        const varbinder::ResolveBindingOptions options = varbinder::ResolveBindingOptions::ALL);
    varbinder::Variable *ExtraCheckForResolvedError(ir::Identifier *ident);
    void ValidateResolvedIdentifier(ir::Identifier *ident);
    static bool IsVariableStatic(const varbinder::Variable *var);
    static bool IsVariableGetterSetter(const varbinder::Variable *var);
    static bool IsVariableGetterSetterClassProperty(const varbinder::Variable *var);
    static bool IsVariableExtensionAccessor(const varbinder::Variable *var);
    static bool IsVariableOverloadDeclaration(const varbinder::Variable *var);
    bool IsOverloadDeclaration(ir::Expression *expr);
    bool IsSameDeclarationType(varbinder::LocalVariable *target, varbinder::LocalVariable *compare);
    void SaveCapturedVariable(varbinder::Variable *var, ir::Identifier *ident);
    void CheckUnboxedTypeWidenable(TypeRelation *relation, Type *target, Type *self);
    void CheckUnboxedTypesAssignable(TypeRelation *relation, Type *source, Type *target);
    void CheckBoxedSourceTypeAssignable(TypeRelation *relation, Type *source, Type *target);
    void CheckUnboxedSourceTypeWithWideningAssignable(TypeRelation *relation, Type *source, Type *target);
    void CheckValidGenericTypeParameter(Type *argType, const lexer::SourcePosition &pos);
    void ValidateNamespaceProperty(varbinder::Variable *property, const ObjectType *target,
                                   const ir::Identifier *ident);
    void ValidateResolvedProperty(varbinder::LocalVariable **property, const ObjectType *target,
                                  const ir::Identifier *ident, PropertySearchFlags flags);
    bool CheckNumberOfTypeArguments(ObjectType *type, ir::TSTypeParameterInstantiation *typeArgs,
                                    const lexer::SourcePosition &pos);
    ir::BlockStatement *FindFinalizerOfTryStatement(ir::AstNode *startFrom, const ir::AstNode *p);
    void CheckExceptionClauseType(const std::vector<checker::ObjectType *> &exceptions, ir::CatchClause *catchClause,
                                  checker::Type *clauseType);

    void CheckConstructorOverloadDeclaration(Checker *checker, ir::OverloadDeclaration *node) const;
    void CheckFunctionOverloadDeclaration(Checker *checker, ir::OverloadDeclaration *node) const;
    void CheckClassMethodOverloadDeclaration(Checker *checker, ir::OverloadDeclaration *node) const;
    void CheckInterfaceMethodOverloadDeclaration(Checker *checker, ir::OverloadDeclaration *node) const;
    void CheckInheritedExplicitOverloadRedeclarationRequirement(ObjectType *objectType);

    ObjectType *GetRelevantArgumentedTypeFromChild(ObjectType *child, ObjectType *target);
    util::StringView GetHashFromTypeArguments(const ArenaVector<Type *> &typeArgTypes);
    util::StringView GetHashFromFunctionType(ir::FunctionType *type);
    static ObjectType *GetOriginalBaseType(Type *object);
    void SetArrayPreferredTypeForNestedMemberExpressions(ir::MemberExpression *expr, Type *annotationType);
    bool IsExtensionFunctionType(const checker::Type *type);
    bool IsExtensionAccessorFunctionType(const checker::Type *type);
    bool IsArrayExprSizeValidForTuple(const ir::ArrayExpression *arrayExpr, const TupleType *tuple);
    void ModifyPreferredType(ir::ArrayExpression *arrayExpr, Type *newPreferredType);
    Type *SelectGlobalIntegerTypeForNumeric(Type *type) const;

    ir::Expression *GenerateImplicitInstantiateArg(const std::string &className);
    void GenerateGetterSetterBody(ArenaVector<ir::Statement *> &stmts, ArenaVector<ir::Expression *> &params,
                                  ir::ClassProperty *field, varbinder::FunctionParamScope *paramScope, bool isSetter);
    static ir::MethodDefinition *GenerateDefaultGetterSetter(ir::ClassProperty *property, ir::ClassProperty *field,
                                                             varbinder::ClassScope *scope, bool isSetter,
                                                             Checker *checker);
    void GenerateGetterSetterPropertyAndMethod(ir::ClassProperty *originalProp, ObjectType *classType);
    void SetupGetterSetterFlags(ir::ClassProperty *originalProp, ObjectType *classType, ir::MethodDefinition *getter,
                                ir::MethodDefinition *setter, const bool inExternal);
    [[nodiscard]] bool IsInGeneratedSetterForReadonlyProperty();
    Type *GetImportSpecifierObjectType(ir::ResolvedImportDeclaration *importDecl, ir::Identifier *ident,
                                       std::unordered_set<parser::Program *> *moduleStackCache = nullptr);
    void ImportNamespaceObjectTypeAddReExportType(ir::ResolvedImportDeclaration *importDecl,
                                                  checker::ObjectType *lastObjectType, ir::Identifier *ident,
                                                  std::unordered_set<parser::Program *> *moduleStackCache = nullptr);
    bool CheckValidEqualReferenceType(checker::Type *const leftType, checker::Type *const rightType);
    void ObjectTypeDeclNode(Checker *checker, ObjectType *const objectType);
    ir::CallExpression *CreateExtensionAccessorCall(Checker *checker, ir::MemberExpression *expr,
                                                    ArenaVector<ir::Expression *> &&args);
    Signature *FindRelativeExtensionGetter(ir::MemberExpression *const expr, FunctionType *funcType);
    Signature *FindRelativeExtensionSetter(ir::MemberExpression *const expr, FunctionType *funcType);
    Type *GetExtensionAccessorReturnType(ir::MemberExpression *expr);
    // Utility type handler functions
    std::optional<ir::TypeNode *> GetUtilityTypeTypeParamNode(const ir::TSTypeParameterInstantiation *typeParams,
                                                              const std::string_view &utilityTypeName);
    Type *HandleUtilityTypeParameterNode(const ir::TSTypeParameterInstantiation *typeParams,
                                         const ir::Identifier *const ident);
    // Partial
    Type *CreatePartialType(Type *typeToBePartial);
    Type *HandlePartialInterface(ir::TSInterfaceDeclaration *interfaceDecl, ObjectType *typeToBePartial);

    ir::ClassProperty *CreateNullishProperty(ir::ClassProperty *prop, ir::ClassDefinition *newClassDefinition);
    ir::ClassProperty *CreateNullishProperty(ir::ClassProperty *const prop,
                                             ir::TSInterfaceDeclaration *const newTSInterfaceDefinition);
    ir::MethodDefinition *CreateNullishAccessor(ir::MethodDefinition *const accessor,
                                                ir::TSInterfaceDeclaration *interface);
    ir::ClassProperty *CreateNullishPropertyFromAccessor(ir::MethodDefinition *const accessor,
                                                         ir::ClassDefinition *newClassDefinition);
    void CreatePartialClassDeclaration(ir::ClassDefinition *newClassDefinition, ir::ClassDefinition *classDef);
    ir::TypeReference *BuildSuperPartialTypeReference(Type *superPartialType,
                                                      ir::TSTypeParameterInstantiation *superPartialRefTypeParams);
    ir::TSInterfaceDeclaration *CreateInterfaceProto(util::StringView name, parser::Program *const interfaceDeclProgram,
                                                     const ir::TSInterfaceDeclaration *interfaceDecl);
    ir::TSTypeParameterInstantiation *CreateNewSuperPartialRefTypeParamsDecl(
        ArenaMap<ir::TSTypeParameter *, ir::TSTypeParameter *> *likeSubstitution, const Type *const superPartialType,
        ir::Expression *superRef);
    ir::TSTypeParameterDeclaration *ProcessTypeParamAndGenSubstitution(
        ir::TSTypeParameterDeclaration const *const thisTypeParams,
        ArenaMap<ir::TSTypeParameter *, ir::TSTypeParameter *> *likeSubstitution,
        ir::TSTypeParameterDeclaration *newTypeParams);
    ir::AstNode *CreateGetterOrSetterBodyForOptional(bool isSetter, bool isOptional);
    Type *CreatePartialTypeInterfaceDecl(ir::TSInterfaceDeclaration *const interfaceDecl,
                                         ObjectType *const typeToBePartial,
                                         ir::TSInterfaceDeclaration *partialInterface);
    void CreatePartialTypeInterfaceMethods(ir::TSInterfaceDeclaration *const interfaceDecl,
                                           ir::TSInterfaceDeclaration *partialInterface);
    ir::ClassDefinition *CreateClassPrototype(util::StringView name, parser::Program *classDeclProgram);
    varbinder::Variable *SearchNamesInMultiplePrograms(const std::set<const parser::Program *> &programs,
                                                       const std::set<util::StringView> &classNamesToFind);
    std::pair<ir::ScriptFunction *, ir::Identifier *> CreateScriptFunctionForConstructor(
        varbinder::FunctionScope *scope);
    ir::MethodDefinition *CreateNonStaticClassInitializer(varbinder::ClassScope *classScope,
                                                          varbinder::RecordTable *recordTable);
    bool SetPreferredTypeForExpression(ir::Expression *expr, ir::TypeNode *typeAnnotation, ir::Expression *init,
                                       checker::Type *annotationType);
    // Readonly
    Type *GetReadonlyType(Type *type);
    void MakePropertiesReadonly(ObjectType *classType);
    // Awaited<T>
    Type *HandleAwaitedUtilityType(Type *typeToBeAwaited);
    Type *UnwrapPromiseType(checker::Type *type);
    bool IsPromiseType(Type *type);
    Type *PromiseTypeArg(checker::ObjectType *type);
    // Required
    Type *HandleRequiredType(Type *typeToBeRequired);
    void MakePropertiesNonNullish(ObjectType *classType);
    template <PropertyType PROP_TYPE>
    void MakePropertyNonNullish(ObjectType *classType, varbinder::LocalVariable *prop);
    void ValidateObjectLiteralForRequiredType(const ObjectType *requiredType, const ir::ObjectExpression *initObjExpr);
    // ReturnType
    Type *HandleReturnTypeUtilityType(Type *baseType);
    void ValidateReturnTypeUtilityType(const Type *typeToValidate, const ir::TSTypeParameterInstantiation *typeParams);

    bool IsStaticInvoke(ir::MemberExpression *const expr);
    void ValidateCallExpressionIdentifier(ir::Identifier *const ident, Type *const type);

    using NamedAccessMeta = std::tuple<ObjectType const *, checker::Type const *, const util::StringView>;
    static NamedAccessMeta FormNamedAccessMetadata(varbinder::Variable const *prop);

    // Smart cast support
    [[nodiscard]] checker::Type *ResolveSmartType(checker::Type *sourceType, checker::Type *targetType,
                                                  std::optional<double> value = std::nullopt);
    [[nodiscard]] std::pair<Type *, Type *> CheckTestNullishCondition(Type *testedType, Type *actualType, bool strict);
    [[nodiscard]] std::pair<Type *, Type *> CheckTestObjectCondition(ObjectType *testedType, Type *actualType);
    [[nodiscard]] std::pair<Type *, Type *> CheckTestObjectCondition(ArrayType *testedType, Type *actualType);

    void ApplySmartCast(varbinder::Variable const *variable, checker::Type *smartType) noexcept;

    bool IsInLocalClass(const ir::AstNode *node) const;
    // Exception
    ObjectType *CheckExceptionOrErrorType(checker::Type *type, lexer::SourcePosition pos);

    static Type *TryToInstantiate(Type *type, ArenaAllocator *allocator, TypeRelation *relation,
                                  GlobalTypesHolder *globalTypes);

    // Extension function
    void HandleUpdatedCallExpressionNode(ir::CallExpression *callExpr);
    Signature *FindExtensionSetterInMap(util::StringView name, ObjectType *type);
    Signature *FindExtensionGetterInMap(util::StringView name, ObjectType *type);
    void InsertExtensionSetterToMap(util::StringView name, ObjectType *type, Signature *sig);
    void InsertExtensionGetterToMap(util::StringView name, ObjectType *type, Signature *sig);

    // Static invoke
    void CheckInvokeMethodsLegitimacy(ObjectType *classType);
    bool IsClassStaticMethod(checker::ObjectType *objType, checker::Signature *signature);

    // Covariant and contravariant
    void CheckTypeParameterVariance(ir::ClassDefinition *classDef);
    void CheckTypeParameterVariance(ir::TSInterfaceDeclaration *ifaceDecl);

    checker::Type *CheckArrayElements(ir::ArrayExpression *init);
    void ResolveReturnStatement(ir::ScriptFunction *containingFunc, checker::Type *argumentType,
                                ir::ReturnStatement *st);

    std::recursive_mutex *Mutex()
    {
        return &mtx_;
    }

    template <typename T, typename... Args>
    T *AllocNode(Args &&...args)
    {
        return util::NodeAllocator::ForceSetParent<T>(Allocator(), std::forward<Args>(args)...);
    }

    template <typename T, typename... Args>
    T *ProgramAllocNode(Args &&...args)
    {
        return util::NodeAllocator::ForceSetParent<T>(Allocator(), std::forward<Args>(args)...);
    }

    std::vector<ConstraintCheckRecord> &PendingConstraintCheckRecords();
    size_t &ConstraintCheckScopesCount();

    ObjectType *GetCachedFunctionalInterface(ir::FunctionType *type);
    void CacheFunctionalInterface(ir::FunctionType *type, ObjectType *ifaceType);
    void CollectReturnStatements(ir::AstNode *parent);

    using ClassBuilder = std::function<void(ArenaVector<ir::AstNode *> &)>;
    using ClassInitializerBuilder =
        std::function<void(ArenaVector<ir::Statement *> *, ArenaVector<ir::Expression *> *)>;

    const varbinder::Variable *GetTargetRef(const ir::MemberExpression *memberExpr);

    void LogUnresolvedReferenceError(ir::Identifier *ident);
    void WrongContextErrorClassifyByType(ir::Identifier *ident);
    Type *CreateSyntheticTypeFromOverload(varbinder::Variable *const var);

    ObjectInstantiationMap &GetObjectInstantiationMap()
    {
        return objectInstantiationMap_;
    }

    FunctionSignatureMap &GetInvokeToArrowSignatures()
    {
        return invokeToArrowSignatures_;
    }

    FunctionInterfaceMap &GetArrowToFuncInterfaces()
    {
        return arrowToFuncInterfaces_;
    }

    void ClearApparentTypes() noexcept
    {
        apparentTypes_.clear();
    }
    void CleanUp();

    // This helper finds the intersection of two callSignatures sets
    // The result is stored in callSignatures of newly created
    // FunctionType
    checker::FunctionType *IntersectSignatureSets(const checker::FunctionType *left,
                                                  const checker::FunctionType *right);

    ComputedAbstracts &GetCachedComputedAbstracts()
    {
        return cachedComputedAbstracts_;
    }

private:
    std::pair<const ir::Identifier *, ir::TypeNode *> GetTargetIdentifierAndType(ir::Identifier *ident);
    void NotResolvedError(ir::Identifier *const ident, const varbinder::Variable *classVar,
                          const ObjectType *classType);
    void ValidateNewClassInstanceIdentifier(ir::Identifier *const ident);
    void ValidateMemberIdentifier(ir::Identifier *const ident);
    void ValidateAssignmentIdentifier(ir::Identifier *const ident, Type *const type);
    bool ValidateBinaryExpressionIdentifier(ir::Identifier *const ident, Type *const type);
    FunctionType *ResolveAccessorTypeByFlag(ir::MemberExpression *const memberExpr, FunctionType *propType,
                                            FunctionType *funcType, PropertySearchFlags searchFlag);
    std::vector<ResolveResult *> ValidateAccessor(ir::MemberExpression *const memberExpr,
                                                  varbinder::LocalVariable *const oAcc, varbinder::Variable *const eAcc,
                                                  PropertySearchFlags searchFlag);
    void ValidateAccessorIdentifier(ir::Identifier *ident);
    ir::ClassProperty *FindClassProperty(const ObjectType *objectType, const FunctionType *propType);
    bool IsInitializedProperty(const ir::ClassDefinition *classDefinition, const ir::ClassProperty *prop);
    bool FindPropertyInAssignment(const ir::AstNode *it, const std::string &targetName);
    void ValidateReadonlyProperty(const ir::MemberExpression *memberExpr, const FunctionType *propType,
                                  lexer::SourcePosition sourcePos);
    PropertySearchFlags GetSearchFlags(const ir::MemberExpression *memberExpr, const varbinder::Variable *targetRef);
    PropertySearchFlags GetInitialSearchFlags(const ir::Expression *memberExpr);
    Type *GetTypeOfSetterGetter([[maybe_unused]] varbinder::Variable *var);
    SavedCheckerContext CreateSavedCheckerContext(varbinder::Variable *const var);
    bool CheckInit(ir::Identifier *ident, ir::TypeNode *typeAnnotation, ir::Expression *init,
                   checker::Type *annotationType, varbinder::Variable *const bindingVar);
    void CheckItemCasesConstant(ArenaVector<ir::SwitchCaseStatement *> const &cases);

    void CheckAnnotations(const ArenaVector<ir::AnnotationUsage *> &annotations);
    void ReputCheckerDataProgram(Checker *eChecker);

    template <typename EnumType>
    EnumType *CreateEnumTypeFromEnumDeclaration(ir::TSEnumDeclaration const *const enumDecl);

    using TypeSet = std::unordered_set<varbinder::Variable *>;
    bool CheckDefaultTypeParameter(const ir::TSTypeParameter *param, TypeSet &typeParameterDecls);

    void SetUpReferencedTypeParameterConstraints(ir::TSTypeParameter *param, ir::TypeNode *typeNode,
                                                 varbinder::Scope *paramScope, const TypeSet &localTypeParams);
    void SetUpDefaultTypeDependenciesIfNeeded(ir::TSTypeParameter *param, ir::TypeNode *defaultType,
                                              varbinder::Scope *paramScope, const TypeSet &localTypeParams);
    void SetUpTypeParameterConstraint(ir::TSTypeParameter *param);
    void CheckProgram(parser::Program *program, bool runAnalysis = false);
    void CheckWarnings(parser::Program *program, const util::Options &options);

    template <typename... Args>
    ObjectType *AsObjectType(Type *(GlobalTypesHolder::*typeFunctor)(Args...), Args... args) const;

    template <typename... Args>
    ObjectType *AsObjectType(Type *(GlobalTypesHolder::*typeFunctor)(Args...) const, Args... args) const;

    // Static invoke
    bool SetStaticInvokeValues(ir::Identifier *const ident, ir::Identifier *classId, ir::Identifier *methodId,
                               varbinder::LocalVariable *instantiateMethod);
    void CreateTransformedCallee(ir::Identifier *ident, ir::Identifier *classId, ir::Identifier *methodId,
                                 ir::CallExpression *callExpr);
    bool TryTransformingToStaticInvoke(ir::Identifier *ident, const Type *resolvedType);

    // Partial
    Type *HandleUnionForPartialType(UnionType *typeToBePartial);
    Type *CreatePartialTypeParameter(TypeParameter *typeToBePartial);
    Type *CreatePartialTypeClass(ObjectType *typeToBePartial, ir::AstNode *typeDeclNode);
    Type *CreatePartialTypeClassDef(ir::ClassDefinition *partialClassDef, ir::ClassDefinition *classDef,
                                    ObjectType *typeToBePartial, varbinder::RecordTable *recordTableToUse);
    void CreateConstructorForPartialType(ir::ClassDefinition *partialClassDef, checker::ObjectType *partialType,
                                         varbinder::RecordTable *recordTable);

    // Readonly
    template <PropertyType PROP_TYPE>
    void MakePropertyReadonly(ObjectType *const classType, varbinder::LocalVariable *const prop);

    // Check type alias for recursive cases
    bool IsAllowedTypeAliasRecursion(const ir::TSTypeAliasDeclaration *typeAliasNode,
                                     std::unordered_set<const ir::TSTypeAliasDeclaration *> &typeAliases);
    bool CheckTypeReferencePartRecursion(ir::TypeReferencePart *part,
                                         std::unordered_set<const ir::TSTypeAliasDeclaration *> &typeAliases);
    bool CheckTypeParamsRecursion(ir::TSTypeParameterInstantiation *typeParams,
                                  std::unordered_set<const ir::TSTypeAliasDeclaration *> &typeAliases);
    bool CheckTypeNodeRecursion(const ir::TypeNode *typeNode,
                                std::unordered_set<const ir::TSTypeAliasDeclaration *> &typeAliases);

    bool IsExceptionOrErrorType(checker::Type *type);

    ArrayMap arrayTypes_;
    std::vector<ConstraintCheckRecord> pendingConstraintCheckRecords_ {};
    ObjectInstantiationMap objectInstantiationMap_;
    TypeInstantiationCacheMap<FunctionType> functionTypeInstantiationMap_;
    TypeInstantiationCacheMap<TupleType> tupleInstantiationCacheMap_;
    TypeInstantiationCacheMap<Type> unionInstantiationCacheMap_;
    FunctionSignatureMap invokeToArrowSignatures_;
    FunctionInterfaceMap arrowToFuncInterfaces_;
    size_t constraintCheckScopesCount_ {0};
    GlobalArraySignatureMap globalArraySignatures_;
    std::unordered_set<util::StringView> unionAssemblerTypes_;
    ComputedAbstracts cachedComputedAbstracts_;
    std::unordered_map<Type *, Type *> constantBuiltinTypesCache_;
    FunctionalInterfaceMap functionalInterfaceCache_;
    TypeMapping apparentTypes_;
    std::recursive_mutex mtx_;
    std::unordered_set<ir::TSTypeAliasDeclaration *> elementStack_;
    std::unordered_set<Checker *> readdedChecker_;
    std::unordered_map<std::string, checker::StringType *> stringLiteralTypes_;};

class TypeStackElement final {
public:
    explicit TypeStackElement(Checker *checker, const void *element,
                              const std::optional<util::DiagnosticWithParams> &diag, const lexer::SourcePosition &pos,
                              bool isRecursive = false)
        : checker_(checker), element_(element), isRecursive_(isRecursive)
    {
        if (!checker->typeStack_.insert({element, nullptr}).second) {
            if (isRecursive_) {
                cleanup_ = false;
            } else {
                checker_->LogError(diag->kind, diag->params, pos);
                element_ = nullptr;
            }
        }
    }

    bool HasTypeError()
    {
        hasErrorChecker_ = true;
        return element_ == nullptr;
    }

    Type *GetElementType()
    {
        auto recursiveType = checker_->typeStack_.find(element_);
        if (recursiveType != checker_->typeStack_.end()) {
            return recursiveType->second;
        }
        return nullptr;
    }

    void SetElementType(Type *type)
    {
        checker_->typeStack_[element_] = type;
    }

    ~TypeStackElement()
    {
        ES2PANDA_ASSERT(hasErrorChecker_);
        if (element_ != nullptr && cleanup_) {
            checker_->typeStack_.erase(element_);
        }
    }

    NO_COPY_SEMANTIC(TypeStackElement);
    NO_MOVE_SEMANTIC(TypeStackElement);

private:
    Checker *checker_;
    const void *element_;
    bool hasErrorChecker_ {false};
    bool isRecursive_;
    bool cleanup_ {true};
};

template <typename T>
class RecursionPreserver final {
public:
    explicit RecursionPreserver(std::unordered_set<T *> &elementStack, T *element)
        : elementStack_(elementStack), element_(element)
    {
        recursion_ = !elementStack_.insert(element_).second;
    }

    bool &operator*()
    {
        return recursion_;
    }

    ~RecursionPreserver()
    {
        if (!recursion_) {
            elementStack_.erase(element_);
        }
    }

    NO_COPY_SEMANTIC(RecursionPreserver);
    NO_MOVE_SEMANTIC(RecursionPreserver);

private:
    std::unordered_set<T *> &elementStack_;
    T *element_;
    bool recursion_;
};

class ScopeContext final {
public:
    explicit ScopeContext(Checker *checker, varbinder::Scope *newScope);

    ~ScopeContext()
    {
        checker_->scope_ = prevScope_;
        checker_->SetProgram(prevProgram_);
    }

    NO_COPY_SEMANTIC(ScopeContext);
    NO_MOVE_SEMANTIC(ScopeContext);

private:
    Checker *checker_;
    varbinder::Scope *prevScope_;
    parser::Program *prevProgram_;
};

class SavedCheckerContext final {
public:
    explicit SavedCheckerContext(Checker *checker, CheckerStatus newStatus)
        : SavedCheckerContext(checker, newStatus, nullptr)
    {
    }

    explicit SavedCheckerContext(Checker *checker, CheckerStatus newStatus, const ObjectType *containingClass)
        : SavedCheckerContext(checker, newStatus, containingClass, nullptr)
    {
    }

    explicit SavedCheckerContext(Checker *checker, CheckerStatus newStatus, const ObjectType *containingClass,
                                 Signature *containingSignature)
        : checker_(checker), prev_(checker->context_)
    {
        const bool inExternal = checker->HasStatus(CheckerStatus::IN_EXTERNAL);
        checker_->context_ = CheckerContext(checker, newStatus, containingClass, containingSignature);
        if (inExternal) {
            // handled here instead of at call sites to make things more foolproof
            checker_->context_.Status() |= CheckerStatus::IN_EXTERNAL;
        }
    }

    NO_COPY_SEMANTIC(SavedCheckerContext);

    explicit SavedCheckerContext(SavedCheckerContext &&other) noexcept
        : checker_(other.checker_), prev_(std::move(other.prev_))
    {
        other.checker_ = nullptr;
    }

    SavedCheckerContext &operator=(SavedCheckerContext &&other) noexcept
    {
        if (this != &other) {
            checker_ = other.checker_;
            other.checker_ = nullptr;
            prev_ = std::move(other.prev_);
        }
        return *this;
    }

    ~SavedCheckerContext()
    {
        if (checker_ != nullptr) {
            checker_->context_ = prev_;
        }
    }

private:
    Checker *checker_;
    CheckerContext prev_;
};

class InferMatchContext final {
public:
    explicit InferMatchContext(Checker *checker, util::DiagnosticType diagnosticKind, lexer::SourceRange const &range,
                               bool isLogError = true)
        : diagnosticEngine_(checker->DiagnosticEngine()),
          diagnosticCheckpoint_(),
          diagnosticKind_(diagnosticKind),
          range_(range),
          isLogError_(isLogError)
    {
        diagnosticCheckpoint_ = diagnosticEngine_.Save();
    }

    [[nodiscard]] bool ValidMatchStatus() noexcept;
    void CheckErrorInRange() noexcept;
    bool IsErrorInRange(const util::DiagnosticBase &errorLog) const noexcept;

    // NOLINTNEXTLINE(bugprone-exception-escape)
    ~InferMatchContext() noexcept;

    NO_COPY_SEMANTIC(InferMatchContext);
    NO_MOVE_SEMANTIC(InferMatchContext);

private:
    util::DiagnosticEngine &diagnosticEngine_;
    std::array<size_t, util::DiagnosticType::COUNT> diagnosticCheckpoint_;
    util::DiagnosticType diagnosticKind_;
    const lexer::SourceRange range_;
    bool isLogError_;
    util::DiagnosticStorage validUpdatedDiagnostics_;
};

class SignatureCollectContext final {
public:
    explicit SignatureCollectContext(Checker *checker, varbinder::LocalVariable *overloadDeclaration,
                                     bool isCreateSyntheticVar = false);

    bool IsOverloadDeclarationCall()
    {
        return checker_->Context().ContainingOverloadDeclaration() != nullptr;
    }

    varbinder::LocalVariable *CreateSyntheticVar(ArenaAllocator *const allocator);

    ~SignatureCollectContext();

    NO_COPY_SEMANTIC(SignatureCollectContext);
    NO_MOVE_SEMANTIC(SignatureCollectContext);

private:
    Checker *checker_;
    bool isCreateSyntheticVar_;
    varbinder::LocalVariable *preOverloadDeclaration_;
    varbinder::LocalVariable *syntheticVar_ = nullptr;
};
}  // namespace ark::es2panda::checker

#endif /* CHECKER_H */
