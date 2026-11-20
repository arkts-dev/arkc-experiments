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

#include "checker/callMode.h"
#include "checker/typeCheckRootContext.h"
#include "checker/typeContext.h"
#include "checker/types/signature.h"
#include "checker/types/type.h"
#include "checker/verifiedType.h"
#include "ir/astNodeForwards.h"
#include "util/diagnosticEngine.h"
#include "util/nodeAllocator.h"
#include "util/ustring.h"

#include <cstddef>
#include <mutex>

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
enum class AnnotationTargets : uint32_t;
template <typename T>
class AnnotationAllowed;
}  // namespace ark::es2panda::ir

namespace ark::es2panda::varbinder {
class Binder;
class Decl;
class EnumVariable;
class FunctionDecl;
class LocalVariable;
class Scope;
class Variable;
class RecordTable;
class FunctionParamScope;
}  // namespace ark::es2panda::varbinder

namespace ark::es2panda::public_lib {
struct Context;
}  // namespace ark::es2panda::public_lib

namespace ark::es2panda::checker {
class Checker;
class GlobalTypesHolder;
class SemanticAnalyzer;
class SavedCheckerContext;
class ScopeContext;
struct UtilityProjection;
enum class PropertySearchFlags : std::uint32_t;
enum class ObjectFlags : std::uint64_t;
enum class PropertyType;

using PropertyMap = std::unordered_map<util::StringView, varbinder::LocalVariable *>;
using ArgRange = std::pair<uint32_t, uint32_t>;

// can't use util::DiagnosticWithParams because std::optional can't contain references
using MaybeDiagnosticInfo =
    std::optional<std::pair<const diagnostic::DiagnosticKind, const util::DiagnosticMessageParams>>;

bool IsSignatureAccessible(Signature const *sig, ObjectType *containingClass, TypeRelation *relation);

class Checker final {
public:
    explicit Checker(ArenaAllocator *allocator, util::DiagnosticEngine &diagnosticEngine);
    Checker(GlobalTypeContext &types, util::DiagnosticEngine &diagnosticEngine);
    ~Checker() = default;

    NO_COPY_SEMANTIC(Checker);
    NO_MOVE_SEMANTIC(Checker);

    [[nodiscard]] ArenaAllocator *Allocator() noexcept
    {
        return allocator_;
    }

    [[nodiscard]] varbinder::Scope *Scope() const noexcept
    {
        return root_.scope_;
    }

    [[nodiscard]] TypeExpansionContext *ExpansionContext() noexcept
    {
        return &root_.expansion_;
    }

    [[nodiscard]] TypeRelation *Relation() const noexcept
    {
        return root_.relation_.get();
    }

    GlobalTypeContext &Types() noexcept
    {
        return types_;
    }

    GlobalTypeContext const &Types() const noexcept
    {
        return types_;
    }

    [[nodiscard]] GlobalTypesHolder *GetGlobalTypesHolder() const noexcept
    {
        return types_.GlobalTypes();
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
    SemanticAnalyzer &Analyzer() noexcept
    {
        return root_.analyzer_;
    }

    friend class ObjectType;
    friend class RuntimeTypeQuery;
    friend ObjectType *ArrowToFunctionalInterface(Checker *, ArrowType *);
    friend Type *CreateUnionType(Checker *, Span<Type *const>, bool);
    friend struct public_lib::Context;
    friend class ScopeContext;
    friend class TypeStackElement;
    friend class FunctionBodyCheck;
    friend class AliasTargetConstruction;
    friend void ConstructObjectHeader(Checker *, ObjectType *, ObjectType *, Substitution const &);
    friend void CompleteObjectHeaderApplications(Checker *, ObjectType *);
    friend class SavedCheckerContext;

    varbinder::Binder *Binder() const;

    bool IsCheckingSource() const
    {
        return root_.checkingSource_;
    }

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
    ObjectType *CreateObjectUtilityView(ObjectType *source, ObjectType *carrier, bool removeNullish, bool optional,
                                        bool readonly);
    parser::Program *Program() const;
    void SetProgram(parser::Program *program);

    using UtilityType = TypeCheckRootContext::UtilityType;

    template <std::size_t N>
    [[nodiscard]] std::unordered_map<Type *, Type *> &CachedUtilityTypes() noexcept
    {
        static_assert(N < static_cast<std::size_t>(UtilityType::TOTAL), "Invalid array index.");
        return root_.cachedUtilityTypes_[N];
    }

private:
    QuerySystem &Queries() const noexcept
    {
        return types_.queries_;
    }

    // Standalone consumers may own a view; the compiler driver supplies its own.
    std::unique_ptr<GlobalTypeContext> ownedTypes_;
    GlobalTypeContext &types_;
    ArenaAllocator *allocator_;
    TypeCheckRootContext root_;
    varbinder::Binder *varbinder_ {};
    util::DiagnosticEngine &diagnosticEngine_;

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

    Type *GlobalTypeError() const;
    [[nodiscard]] Type *InvalidateType(ir::Typed<ir::AstNode> *node);
    [[nodiscard]] Type *TypeError(ir::Typed<ir::AstNode> *node, const diagnostic::DiagnosticKind &diagKind,
                                  const lexer::SourcePosition &at);
    [[nodiscard]] Type *TypeError(ir::Typed<ir::AstNode> *node, const diagnostic::DiagnosticKind &diagKind,
                                  const util::DiagnosticMessageParams &list, const lexer::SourcePosition &at);

    void InitializeBuiltins(varbinder::Binder *varbinder);
    void InitializeBuiltin(varbinder::Variable *var, const util::StringView &name);
    bool StartChecker([[maybe_unused]] varbinder::Binder *varbinder, const util::Options &options);
    Type *GetTypeOfVariable([[maybe_unused]] varbinder::Variable *var);
    Type *GuaranteedTypeForUncheckedCast(Type *base, Type *substituted);
    Type *GuaranteedTypeForUncheckedCallReturn(Signature const *sig);
    Type *GuaranteedTypeForUncheckedPropertyAccess(varbinder::Variable *prop);
    Type *GuaranteedTypeForUnionFieldAccess(ir::MemberExpression *memberExpression, UnionType *etsUnionType);

    // Object
    void CheckObjectLiteralKeys(const ArenaVector<ir::Expression *> &properties);
    Type *BuildBasicClassProperties(ir::ClassDefinition *classDef);
    Type *BuildBasicInterfaceProperties(ir::TSInterfaceDeclaration *interfaceDecl);
    ObjectType *GetSuperType(ObjectType *type);
    ArenaVector<ObjectType *> const &GetInterfaces(ObjectType *type);
    std::optional<std::size_t> GetTupleElementAccessValue(const ir::Expression *expr);
    bool ValidateArrayIndex(ir::Expression *expr, bool relaxed = false);
    bool ValidateResizableArrayDimension(ir::Expression *expr, size_t dimensionIndex = 1U);
    bool ValidateTupleIndex(const TupleType *tuple, ir::MemberExpression *expr, bool reportError = true);
    Type *CheckThisOrSuperAccess(ir::Expression *node, ObjectType *classType, std::string_view msg);
    TypeParameter *SetUpParameterType(ir::TSTypeParameter *param);
    std::vector<MethodType *> const &ValidateOverriding(ObjectType *classType, const lexer::SourcePosition &pos);
    void CheckClassDefinition(ir::ClassDefinition *classDef);
    void CheckClassElement(ir::ClassDefinition *classDef);
    void CheckClassAnnotations(ir::ClassDefinition *classDef);
    void CheckInterfaceAnnotations(ir::TSInterfaceDeclaration *interfaceDecl);
    varbinder::LocalVariable *ResolveOverloadReference(const ir::Identifier *ident, ObjectType *objType,
                                                       PropertySearchFlags searchFlags);
    void WarnForEndlessLoopInGetterSetter(const ir::MemberExpression *const memberExpr);

    bool CheckSuperMemberBeforeCtorCall(const ir::MemberExpression *expr);
    bool ReportInterfaceAccessorTypeMismatchIfNeeded(MethodType *propType, util::StringView propName,
                                                     const lexer::SourcePosition &errorPos);
    void CheckReadonlyClassPropertyInImplementedInterface(ObjectType *classType, varbinder::LocalVariable *field);
    void ComputeApparentType(Type *type);
    [[nodiscard]] Type *GetApparentType(Type *type);
    [[nodiscard]] Type const *GetApparentType(Type const *type) const;

    // Type creation
    StringType *CreateStringLiteralType(util::StringView value);
    ResizableArrayType *CreateMultiDimResizableArrayType(Type *element, size_t dimSize);
    ResizableArrayType *CreateResizableArrayType(Type *element);
    ArrayType *CreateArrayType(Type *elementType, bool isValueArray = false, bool readonly = false);

    TupleType *CreateTupleType(Span<Type *const> elements, bool readonly);
    TupleType *CreateTupleType(std::vector<Type *> &&elements, bool readonly)
    {
        return CreateTupleType(Span<Type *const>(elements), readonly);
    }

    Type *CreateUnionFromKeyofType(ObjectType *const type);
    TupleType *CreateTupleType(const ArenaVector<Type *> &typeList);
    TypeAliasType *CreateTypeAliasType(util::StringView name, const ir::AstNode *declNode, bool isRecursive = false);
    ArrowType *CreateArrowType(Signature const *signature);
    ExtensionFuncHelperType *CreateExtensionFuncHelperType(MethodType *classMethodType,
                                                           MethodType *extensionFunctionType);

    ObjectType *CreateObjectType(ir::AstNode *declNode, ObjectFlags flags,
                                 UtilityProjection const *projection = nullptr, bool readonly = false,
                                 ObjectType *base = nullptr);
    Signature const *CreateBuiltinArraySignature(const ArrayType *arrayType, uint32_t allocatedDimensions);
    ObjectType *CreatePromiseOf(Type *type);

    Signature const *CreateSignature(SignatureInfo *info, Type *returnType, ir::ScriptFunction *func,
                               SignatureFlags extraFlags = SignatureFlags::NO_OPTS, ObjectType *owner = nullptr,
                               varbinder::Variable *ownerVar = nullptr);
    Signature const *CreateSignature(SignatureInfo *info, Type *returnType, ir::ScriptFunctionFlags sff, bool hasReceiver,
                               ObjectType *owner = nullptr, util::StringView internalName = util::StringView {});
    SignatureInfo *CreateSignatureInfo();

    // Arithmetic
    // CC-OFFNXT(G.FUN.01-CPP) solid logic
    std::tuple<Type *, Type *> CheckBinaryOperator(ir::Expression *left, ir::Expression *right, ir::Expression *expr,
                                                   lexer::TokenType operationType, lexer::SourcePosition pos,
                                                   bool forcePromotion = false);
    checker::Type *CheckBinaryOperatorMulDivMod(
        std::tuple<ir::Expression *, ir::Expression *, lexer::TokenType, lexer::SourcePosition> op, bool isEqualOp,
        std::tuple<checker::Type *, checker::Type *, Type *, Type *> types);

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
    // CC-OFFNXT(G.FUN.01-CPP) solid logic
    bool CheckIfNumeric(Type *type);
    bool CheckIfFloatingPoint(Type *type);

    bool ValidateArrayTypeInitializerByElement(ir::ArrayExpression *node, Type *target);
    Type *HandleArithmeticOperationOnTypes(Type *left, Type *right, lexer::TokenType operationType);
    template <typename TargetType>
    Type *PerformRelationOperationOnTypes(Type *left, Type *right, lexer::TokenType operationType);

    // Function
    static bool NeedTypeInference(const ir::ScriptFunction *lambda);
    void InferTypesForLambda(ir::ScriptFunction *lambda, Signature const *signature);
    void TryInferTypeForLambdaTypeAlias(ir::ArrowFunctionExpression *expr, ArrowType *calleeType);

    void EmplaceSubstituted(Substitution *substitution, TypeParameter *tparam, Type *typeArg);

    std::pair<ArenaVector<Type *>, bool> CreateUnconstrainedTypeParameters(
        ir::TSTypeParameterDeclaration const *typeParams);
    bool PrecheckTypeParameterConstraintCycles(ir::TSTypeParameterDeclaration const *typeParams);
    bool ValidateTypeParameterConstraints(ir::TSTypeParameterDeclaration const *typeParams);
    [[nodiscard]] std::optional<Substitution> CheckTypeParamsAndBuildSubstitutionIfValid(
        Signature const *signature, const ArenaVector<ir::TypeNode *> &params, const lexer::SourcePosition &pos);
    void AssignTypeParameterConstraints(ir::TSTypeParameterDeclaration const *typeParams);
    void LogSignatureMismatch(Span<Signature const *const> signatures,
                              const ArenaVector<ir::Expression *> &arguments, const lexer::SourcePosition &pos,
                              std::string_view signatureKind);
    Signature const *FirstMatchSignatures(Span<Signature const *const> signatures,
                                          const ArenaVector<ir::Expression *> &arguments, ir::CallExpression *expr);
    Signature const *MatchOrderSignatures(Span<Signature const *const> signatures,
                                    const ArenaVector<ir::Expression *> &arguments, const ir::Expression *expr,
                                    CallMode validateFlags, std::string_view signatureKind = "call");

    Signature const *ResolveConstructExpression(ObjectType *type, ir::NewClassInstanceExpression *expr);
    Type *ResolvePreferredReturnTypeForAsyncFunction(ir::ScriptFunction *expr);
    static Signature const *GetSignatureFromMethodDefinition(const ir::MethodDefinition *methodDef);
    bool CheckIdenticalOverloads(MethodType *func, MethodType *overload, const ir::MethodDefinition *currentFunc,
                                 bool omitSameAsm = false,
                                 bool checkReturn = false);
    static bool HasSameAssemblySignature(Signature const *const sig1, Signature const *const sig2,
                                         bool returnTypeCheck = true) noexcept;
    Signature const *AdjustForTypeParameters(Signature const *source, Signature const *target);
    void CheckOverride(Signature const *signature);
    bool Overrides(ir::ScriptFunction const *derived, ir::ScriptFunction const *base) const;
    [[nodiscard]] bool IsReturnTypeSubstitutable(Signature const *s1, Signature const *s2);
    void ValidateSignatureAccessibility(ObjectType *callee, Signature const *signature, const lexer::SourcePosition &pos,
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
    Type *GetReferencedTypeFromBase(Type *baseType, ir::Expression *name);
    Type *GetReferencedTypeBase(ir::Expression *name);
    Type *GetTypeFromInterfaceReference(varbinder::Variable *var);
    Type *GetTypeFromTypeAliasReference(varbinder::Variable *var);
    Type *GetTypeFromClassReference(varbinder::Variable *var);
    Type *GetNormalizedType(Type *tsType);
    Type *HandleTypeAlias(ir::Expression *name, const ir::TSTypeParameterInstantiation *typeParams,
                          ir::TSTypeAliasDeclaration *const typeAliasNode);
    Type *GetTypeFromTypeParameterReference(varbinder::LocalVariable *var, const lexer::SourcePosition &pos);
    Type *WidenStringLiterals(Type *type);
    checker::Type *GetElementTypeOfArray(checker::Type *type) const;
    const checker::Type *GetElementTypeOfArray(const checker::Type *type) const;
    Type *GetElementTypeOfIteratorMethod(ObjectType *sourceType, const ir::Expression *expr, bool reportDiagnostics);
    [[nodiscard]] bool HasStandardLibraryIterableInterface(ObjectType *type);
    Type *NormalizeSpreadType(Type *type);
    [[nodiscard]] bool IsValidSpreadType(Type *type);
    Type *GetElementTypeOfSpreadType(Type *type);
    void ValidateUnaryOperatorOperand(varbinder::Variable *variable, ir::Expression *expr);
    void CheckFunctionSignatureAnnotations(const ArenaVector<ir::Expression *> &params,
                                           ir::TSTypeParameterDeclaration *typeParams,
                                           ir::TypeNode *returnTypeAnnotation);
    bool IsFixedArray(ir::TypeReferencePart *part);
    bool IsValueArray(ir::TypeReferencePart *part);

    template <typename T>
    void CheckAnnotations(ir::AnnotationAllowed<T> *node)
    {
        if (node->HasAnnotations()) {
            CheckAnnotations(node->Annotations());
        }
    }

    void CheckAmbientAnnotation(ir::AnnotationDeclaration *annoImpl, ir::AnnotationDeclaration *annoDecl);
    void CheckStandardAnnotation(ir::AnnotationUsage *anno);
    void CheckAnnotationPropertyType(ir::ClassProperty *property);
    void CheckSinglePropertyAnnotation(ir::AnnotationUsage *st, ir::AnnotationDeclaration *annoDecl);
    void CheckMultiplePropertiesAnnotation(ir::AnnotationUsage *st, util::StringView const &baseName,
                                           ArenaUnorderedMap<util::StringView, ir::ClassProperty *> &fieldMap);
    void InferLambdaInAssignmentExpression(ir::AssignmentExpression *const expr);
    Type *ApplyUnaryOperatorPromotion(ir::Expression *expr, Type *type, bool isCondExpr = false);
    Type *GetUnaryOperatorPromotedType(Type *type, const bool doPromotion = true);

    checker::Type *FixOptionalVariableType(varbinder::Variable *const bindingVar, ir::ModifierFlags flags);
    void CheckRecordType(ir::Expression *init, checker::Type *recordType);
    checker::Type *CheckVariableDeclaration(ir::Identifier *ident, ir::TypeNode *typeAnnotation, ir::Expression *init,
                                            ir::ModifierFlags flags);
    void CheckTruthinessOfType(ir::Expression *expr);

    bool CheckNonNullish(ir::Expression const *expr);
    Type *GetNonNullishType(Type *type);
    Type *RemoveNullType(Type *type);
    Type *RemoveUndefinedType(Type *type);
    std::pair<Type *, Type *> RemoveNullishTypes(Type *type);

    Type *HandleStringConcatenation(Type *leftType, Type *rightType);
    Type *ResolveIdentifier(ir::Identifier *ident);
    MethodType *FindFunctionInVectorGivenByName(util::StringView name, std::vector<MethodType *> &list);
    void MergeComputedAbstracts(std::vector<MethodType *> &merged, std::vector<MethodType *> &current);
    ir::AstNode *FindAncestorGivenByType(ir::AstNode *node, ir::AstNodeType type, const ir::AstNode *endNode = nullptr);
    util::StringView GetContainingObjectNameFromSignature(Signature const *signature);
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
    varbinder::Variable *FindVariableInFunctionScope(
        util::StringView name, const varbinder::ResolveBindingOptions options = varbinder::ResolveBindingOptions::ALL);
    void ValidateResolvedIdentifier(ir::Identifier *ident);
    static bool IsVariableStatic(const varbinder::Variable *var);
    static bool IsVariableGetterSetter(const varbinder::Variable *var);
    static bool IsVariableGetterSetterClassProperty(const varbinder::Variable *var);
    static bool IsVariableExtensionAccessor(const varbinder::Variable *var);
    static bool IsVariableOverloadDeclaration(const varbinder::Variable *var);
    bool IsOverloadDeclaration(ir::Expression *expr);
    bool IsSameDeclarationType(varbinder::LocalVariable *target, varbinder::LocalVariable *compare);

    bool CheckNumberOfTypeArguments(ObjectType *type, ir::TSTypeParameterInstantiation *typeArgs,
                                    const lexer::SourcePosition &pos);
    void CheckExceptionClauseType(const std::vector<checker::ObjectType *> &exceptions, ir::CatchClause *catchClause,
                                  checker::Type *clauseType);

    void CheckConstructorOverloadDeclaration(Checker *checker, ir::OverloadDeclaration *node) const;
    void CheckFunctionOverloadDeclaration(Checker *checker, ir::OverloadDeclaration *node) const;
    void CheckClassMethodOverloadDeclaration(Checker *checker, ir::OverloadDeclaration *node) const;
    void CheckInterfaceMethodOverloadDeclaration(Checker *checker, ir::OverloadDeclaration *node) const;
    void CheckInheritedExplicitOverloadRedeclarationRequirement(ObjectType *objectType);

    static ObjectType *GetOriginalBaseType(Type *object);
    void SetArrayPreferredTypeForNestedMemberExpressions(ir::MemberExpression *expr, Type *annotationType);
    bool IsArrayExprSizeValidForTuple(const ir::ArrayExpression *arrayExpr, const TupleType *tuple);
    void ModifyPreferredType(ir::ArrayExpression *arrayExpr, Type *newPreferredType);
    Type *SelectGlobalIntegerTypeForNumeric(Type *type) const;

    [[nodiscard]] bool IsInGeneratedSetterForReadonlyProperty();
    Type *GetImportSpecifierObjectType(ir::ResolvedImportDeclaration *importDecl, ir::Identifier *ident,
                                       std::unordered_set<parser::Program *> *moduleStackCache = nullptr);
    // Utility type handler functions
    Type *HandleUtilityTypeParameterNode(const ir::TSTypeParameterInstantiation *typeParams,
                                         const ir::Identifier *const ident);
    // Partial
    Type *CreatePartialType(Type *typeToBePartial);
    bool SetPreferredTypeForExpression(ir::Expression *expr, ir::Expression *init, checker::Type *annotationType);
    // Readonly
    Type *GetReadonlyType(Type *type);
    // Awaited<T>
    Type *HandleAwaitedUtilityType(Type *typeToBeAwaited);
    Type *UnwrapPromiseType(checker::Type *type);
    bool IsPromiseType(Type *type);
    Type *PromiseTypeArg(checker::ObjectType *type);
    // Required
    Type *HandleRequiredType(Type *typeToBeRequired);
    void ValidateObjectLiteralForRequiredType(const ObjectType *requiredType, const ir::ObjectExpression *initObjExpr);
    // ReturnType
    Type *HandleReturnTypeUtilityType(Type *baseType);

    void ValidateCallExpressionIdentifier(ir::Identifier *const ident, Type *const type);

    // Smart cast support
    // Legacy one-type flow view selection, not an intersection/refinement judgment.
    [[nodiscard]] checker::Type *ResolveLegacySmartType(checker::Type *sourceType, checker::Type *targetType);

    void ApplySmartCast(varbinder::Variable const *variable, checker::Type *smartType) noexcept;

    // Exception
    ObjectType *CheckExceptionOrErrorType(checker::Type *type, lexer::SourcePosition pos);

    // Extension function
    void HandleUpdatedCallExpressionNode(ir::CallExpression *callExpr);

    // Static invoke
    void CheckInvokeMethodsLegitimacy(ObjectType *classType);
    bool IsClassStaticMethod(checker::ObjectType *objType, checker::Signature const *signature);

    // Covariant and contravariant
    void CheckTypeParameterVariance(ir::ClassDefinition *classDef);
    void CheckTypeParameterVariance(ir::TSInterfaceDeclaration *ifaceDecl);

    void ResolveReturnStatement(ir::ScriptFunction *containingFunc, checker::Type *argumentType);

    std::recursive_mutex *Mutex()
    {
        return &root_.mtx_;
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

    using ClassBuilder = std::function<void(ArenaVector<ir::AstNode *> &)>;
    using ClassInitializerBuilder =
        std::function<void(ArenaVector<ir::Statement *> *, ArenaVector<ir::Expression *> *)>;

    void WrongContextErrorClassifyByType(ir::Identifier *ident);
    Type *CreateSyntheticTypeFromOverload(varbinder::Variable *const var);

    void ClearApparentTypes() noexcept
    {
        Queries().apparentTypes_.clear();
    }
    void ResetForRecheck();

    // This helper finds the intersection of two callSignatures sets
    // The result is stored in callSignatures of newly created
    // MethodType
    checker::MethodType *IntersectSignatureSets(const checker::MethodType *left,
                                                  const checker::MethodType *right);

private:
    bool CheckInit(ir::Identifier *ident, ir::TypeNode *typeAnnotation, ir::Expression *init,
                   checker::Type *annotationType, varbinder::Variable *const bindingVar);

    void CheckAnnotations(const ArenaVector<ir::AnnotationUsage *> &annotations);

    template <typename EnumType>
    EnumType *CreateEnumTypeFromEnumDeclaration(ir::TSEnumDeclaration const *const enumDecl);

    void CheckProgram(parser::Program *program, bool runAnalysis = false);

    // Static invoke
    bool SetStaticInvokeValues(ir::Identifier *const ident, ir::Identifier *classId, ir::Identifier *methodId,
                               varbinder::LocalVariable *instantiateMethod);
    bool TryTransformingToStaticInvoke(ir::Identifier *ident, const Type *resolvedType);

    std::unordered_map<std::string, checker::StringType *> stringLiteralTypes_;
};

class TypeStackElement final {
public:
    explicit TypeStackElement(Checker *checker, const void *element,
                              const std::optional<util::DiagnosticWithParams> &diag, const lexer::SourcePosition &pos,
                              bool isRecursive = false)
        : checker_(checker), element_(element), isRecursive_(isRecursive)
    {
        if (!checker->root_.typeStack_.insert({element, nullptr}).second) {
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
        auto recursiveType = checker_->root_.typeStack_.find(element_);
        if (recursiveType != checker_->root_.typeStack_.end()) {
            return recursiveType->second;
        }
        return nullptr;
    }

    void SetElementType(Type *type)
    {
        checker_->root_.typeStack_[element_] = type;
    }

    ~TypeStackElement()
    {
        ES2PANDA_ASSERT(hasErrorChecker_);
        if (element_ != nullptr && cleanup_) {
            checker_->root_.typeStack_.erase(element_);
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
                                 Signature const *containingSignature)
        : checker_(checker), prev_(std::move(checker->root_.analyzer_.State()))
    {
        const bool inExternal = (prev_.Status() & CheckerStatus::IN_EXTERNAL) != 0;
        checker_->root_.analyzer_.State() = CheckerContext(checker, newStatus, containingClass, containingSignature);
        if (inExternal) {
            // handled here instead of at call sites to make things more foolproof
            checker_->root_.analyzer_.State().Status() |= CheckerStatus::IN_EXTERNAL;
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
            checker_->root_.analyzer_.State() = std::move(prev_);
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

}  // namespace ark::es2panda::checker

#endif /* CHECKER_H */
