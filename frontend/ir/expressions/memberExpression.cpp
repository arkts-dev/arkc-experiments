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

#include "ir/expressions/assignmentExpression.h"
#include "ir/expressions/literals/numberLiteral.h"
#include "ir/astDump.h"
#include "ir/astNode.h"
#include "ir/ets/unionType.h"
#include "ir/expression.h"
#include "ir/srcDump.h"
#include "memberExpression.h"
#include "checker/checker.h"

#include "checker/ets/castingContext.h"
#include "checker/types/ets/tupleType.h"
#include "util/diagnostic.h"
#include "util/es2pandaMacros.h"

namespace ark::es2panda::ir {
MemberExpression::MemberExpression([[maybe_unused]] Tag const tag, MemberExpression const &other,
                                   ArenaAllocator *allocator)
    : MemberExpression(other)
{
    object_ = other.object_ != nullptr ? other.object_->Clone(allocator, this)->AsExpression() : nullptr;
    property_ = other.property_ != nullptr ? other.property_->Clone(allocator, this)->AsExpression() : nullptr;
}

bool MemberExpression::IsPrivateReference() const noexcept
{
    return property_->IsIdentifier() && property_->AsIdentifier()->IsPrivateIdent();
}

void MemberExpression::TransformChildren(const NodeTransformer &cb, std::string_view const transformationName)
{
    if (auto *transformedNode = cb(object_); object_ != transformedNode) {
        object_->SetTransformedNode(transformationName, transformedNode);
        object_ = transformedNode->AsExpression();
    }

    if (auto *transformedNode = cb(property_); property_ != transformedNode) {
        property_->SetTransformedNode(transformationName, transformedNode);
        property_ = transformedNode->AsExpression();
    }
}

void MemberExpression::Iterate(const NodeTraverser &cb) const
{
    cb(object_);
    cb(property_);
}

void MemberExpression::Dump(ir::AstDumper *dumper) const
{
    dumper->Add({{"type", "MemberExpression"},
                 {"object", object_},
                 {"property", property_},
                 {"computed", computed_},
                 {"optional", IsOptional()}});
}

void MemberExpression::Dump(ir::SrcDumper *dumper) const
{
    ES2PANDA_ASSERT(object_ != nullptr);
    ES2PANDA_ASSERT(property_ != nullptr);

    object_->Dump(dumper);
    if (IsOptional()) {
        dumper->Add("?");
        if ((MemberExpressionKind::ELEMENT_ACCESS & kind_) != 0U) {
            dumper->Add(".");
        }
    }
    if ((MemberExpressionKind::ELEMENT_ACCESS & kind_) != 0U) {
        dumper->Add("[");
        property_->Dump(dumper);
        dumper->Add("]");
    } else {
        dumper->Add(".");
        property_->Dump(dumper);
    }
    if ((parent_ != nullptr) && (parent_->IsBlockStatement() || parent_->IsBlockExpression())) {
        dumper->Add(";");
        dumper->Endl();
    }
}

bool MemberExpression::CheckRequiredCallError(checker::Checker *checker,
                                              const std::vector<checker::ResolveResult *> &resolveRes) const
{
    for (auto *res : resolveRes) {
        auto *var = res->Variable();
        if (var == nullptr || !checker->IsVariableGetterSetter(var)) {
            continue;
        }
        auto *parentNode = var->Declaration()->Node()->Parent();
        if (parentNode != nullptr && parentNode->IsClassDefinition()) {
            return true;
        }
    }
    return false;
}

std::pair<checker::Type *, varbinder::LocalVariable *> MemberExpression::ResolveObjectMember(
    checker::Checker *checker) const
{
    auto resolveRes = checker->ResolveMemberReference(this, objType_);
    if (objType_ != nullptr && objType_->HasObjectFlag(checker::ObjectFlags::REQUIRED) &&
        CheckRequiredCallError(checker, resolveRes)) {
        checker->LogError(diagnostic::REQUIRED_CALL, {}, Start());
        return {checker->GlobalTypeError(), nullptr};
    }
    switch (resolveRes.size()) {
        case 0U: {
            /* resolution failed, error already reported */
            return {nullptr, nullptr};
        }
        case 1U: {
            if (resolveRes[0]->Kind() == checker::ResolvedKind::PROPERTY) {
                auto var = resolveRes[0]->Variable()->AsLocalVariable();
                checker->ValidatePropertyAccess(var, objType_, property_);
                return {checker->GetTypeOfVariable(var), var};
            }

            if (resolveRes[0]->Kind() == checker::ResolvedKind::EXTENSION_ACCESSOR) {
                auto *callee = const_cast<ir::Expression *>(this->AsExpression());
                callee->AsMemberExpression()->AddMemberKind(ir::MemberExpressionKind::EXTENSION_ACCESSOR);
                return {resolveRes[0]->Variable()->TsType(), nullptr};
            }

            return {checker->GetTypeOfVariable(resolveRes[0]->Variable()), nullptr};
        }
        case 2U: {
            auto classMethodType = checker->GetTypeOfVariable(resolveRes[1]->Variable());
            auto extensionMethodType = checker->GetTypeOfVariable(resolveRes[0]->Variable());
            auto *resolvedType = extensionMethodType;
            if (classMethodType->IsArrowType()) {
                auto *callee = const_cast<ir::Expression *>(this->AsExpression());
                callee->AsMemberExpression()->AddMemberKind(ir::MemberExpressionKind::EXTENSION_ACCESSOR);
                return {resolveRes[0]->Variable()->TsType(), nullptr};
            }

            if (classMethodType->IsFunctionType()) {
                ES2PANDA_ASSERT(extensionMethodType->IsFunctionType());
                resolvedType = checker->CreateExtensionFuncHelperType(classMethodType->AsFunctionType(),
                                                                      extensionMethodType->AsFunctionType());
            }
            return {resolvedType, nullptr};
        }
        default: {
            ES2PANDA_UNREACHABLE();
        }
    }
}

void MemberExpression::CollectUnionSignatures(checker::Checker *checker, checker::Type *memberType,
                                              checker::Type *const type, checker::Type **commonPropType,
                                              varbinder::LocalVariable *prop)
{
    if (memberType == nullptr) {
        checker->LogError(diagnostic::MEMBER_TYPE_MISMATCH_ACROSS_UNION, {}, Start());
        *commonPropType = checker->GlobalTypeError();
        return;
    }
    if (!memberType->IsMethodType()) {
        this->AddComponentTypeMemberAccessor(type, prop);
        return;
    }

    const auto memberFunctionType = memberType->AsFunctionType();
    if (Parent()->IsCallExpression() && memberType->IsMethodType()) {
        const auto parentCallExpression = Parent()->AsCallExpression();
        const auto memberTypeSignature =
            checker->FirstMatchSignatures(memberFunctionType->CallSignatures(), parentCallExpression);
        if (memberTypeSignature != nullptr) {
            this->AddComponentTypeMemberAccessor(type, memberTypeSignature);
        } else {
            checker->LogError(diagnostic::MEMBER_TYPE_MISMATCH_ACROSS_UNION, {}, Start());
            *commonPropType = checker->GlobalTypeError();
        }
        return;
    }

    if (memberFunctionType->HasTypeFlag(checker::TypeFlag::GETTER) ||
        memberFunctionType->HasTypeFlag(checker::TypeFlag::SETTER)) {
        ES2PANDA_ASSERT(memberFunctionType->CallSignatures().size() == 1);
        this->AddComponentTypeMemberAccessor(type, prop);
    }
}

static bool haveDifferentSignatures(checker::Checker *checker,
                                    const MemberExpression::ComponentTypeMemberAccessors &typeSignatures)
{
    if (typeSignatures.size() < 2U || !std::holds_alternative<checker::Signature *>(typeSignatures[0].second)) {
        return false;
    }

    const auto first = std::get<checker::Signature *>(typeSignatures[0].second);
    for (size_t i = 1; i < typeSignatures.size(); ++i) {
        const auto current = std::get<checker::Signature *>(typeSignatures[i].second);
        if (!checker->Relation()->SignatureIsIdenticalTo(first, current)) {
            return true;
        }
    }
    return false;
}

checker::Type *MemberExpression::TraverseUnionMember(checker::Checker *checker, checker::UnionType *unionType)
{
    checker::Type *commonPropType = nullptr;

    auto const addPropType = [this, checker, &commonPropType](checker::Type *memberType) {
        if (memberType == nullptr) {
            checker->LogError(diagnostic::MEMBER_TYPE_MISMATCH_ACROSS_UNION, {}, Start());
            commonPropType = checker->GlobalTypeError();
            return;
        }

        if (memberType->IsMethodType() && memberType->Variable()->HasFlag(varbinder::VariableFlags::OVERLOAD)) {
            checker->LogError(diagnostic::OVERLOADED_UNION_CALL, {}, Start());
            commonPropType = checker->GlobalTypeError();
            return;
        }

        if (memberType->IsMethodType() && memberType->AsFunctionType()->CallSignatures().size() > 1U) {
            if (!Parent()->IsCallExpression() || Parent()->AsCallExpression()->Callee() != this) {
                checker->LogError(diagnostic::OVERLOADED_METHOD_AS_VALUE, Start());
                commonPropType = checker->GlobalTypeError();
                return;
            }
        }

        if (memberType->IsMethodType()) {
            if (!Parent()->IsCallExpression()) {
                checker->LogError(diagnostic::UNION_MEMBER_METHOD_REFERENCE, {}, Start());
                commonPropType = checker->GlobalTypeError();
                return;
            }
        }

        if (commonPropType == nullptr) {
            commonPropType = memberType;
            return;
        }

        if (!commonPropType->IsMethodType() && !memberType->IsMethodType()) {
            if (!checker->IsTypeIdenticalTo(commonPropType, memberType)) {
                checker->LogError(diagnostic::MEMBER_TYPE_MISMATCH_ACROSS_UNION, {}, Start());
                commonPropType = checker->GlobalTypeError();
            }
            return;
        }

        if (!commonPropType->IsFunctionType() || !memberType->IsFunctionType()) {
            checker->LogError(diagnostic::MEMBER_TYPE_MISMATCH_ACROSS_UNION, {}, Start());
            commonPropType = checker->GlobalTypeError();
            return;
        }

        auto newType = checker->IntersectSignatureSets(commonPropType->AsFunctionType(), memberType->AsFunctionType());
        if (newType->AsFunctionType()->CallSignatures().empty()) {
            checker->LogError(diagnostic::MEMBER_TYPE_MISMATCH_ACROSS_UNION, {}, Start());
            commonPropType = checker->GlobalTypeError();
            return;
        }

        commonPropType = newType;
    };

    if (componentTypeMemberAccessors_) {
        componentTypeMemberAccessors_->clear();
    }
    for (auto *const type : unionType->ConstituentTypes()) {
        auto *const apparent = checker->GetApparentType(type);
        ES2PANDA_ASSERT(apparent != nullptr);
        if (apparent->IsObjectType()) {
            SetObjectType(apparent->AsObjectType());
            auto resolvedMember = ResolveObjectMember(checker);
            auto *memberType = resolvedMember.first;
            if (memberType != nullptr && memberType->IsTypeError()) {
                return checker->GlobalTypeError();
            }
            addPropType(memberType);
            CollectUnionSignatures(checker, memberType, type, &commonPropType, resolvedMember.second);
        } else if (type->IsArrayType() && Property()->AsIdentifier()->Name() == "length") {
            addPropType(checker->GlobalIntBuiltinType());
            this->AddComponentTypeMemberAccessor(type, static_cast<varbinder::LocalVariable *>(nullptr));
        } else {
            checker->LogError(diagnostic::UNION_MEMBER_ILLEGAL_TYPE, {unionType}, Start());
            commonPropType = checker->GlobalTypeError();
        }
    }
    if (haveDifferentSignatures(checker, this->GetComponentTypeMemberAccessors())) {
        checker->LogError(diagnostic::MEMBER_TYPE_MISMATCH_ACROSS_UNION, {}, Start());
        commonPropType = checker->GlobalTypeError();
    }
    return commonPropType;
}

checker::Type *MemberExpression::CheckUnionMember(checker::Checker *checker, checker::Type *baseType)
{
    componentTypeMemberAccessors_ = ComponentTypeMemberAccessors {checker->Allocator()->Adapter()};
    auto *const unionType = baseType->AsUnionType();
    if (object_->Variable() != nullptr && object_->Variable()->Declaration() != nullptr &&
        object_->Variable()->Declaration()->IsTypeAliasDecl()) {
        checker->LogError(diagnostic::STATIC_UNION, {}, Start());
        return checker->GlobalTypeError();
    }
    auto *const commonPropType = TraverseUnionMember(checker, unionType);
    SetObjectType(checker->GlobalObjectType());
    return commonPropType;
}

static checker::Type *AdjustRecordReturnType(checker::Type *type, checker::Type *objType)
{
    auto *recordKeyType = objType->AsObjectType()->TypeArguments()[0];
    auto *recordValueType = objType->AsObjectType()->TypeArguments()[1];

    auto const isStringLiteralOrConstantUnion = [](checker::Type *recordKey) {
        if (recordKey->IsStringType() && recordKey->IsConstantType()) {
            return true;
        }
        if (!recordKey->IsUnionType()) {
            return false;
        }
        auto constituentTypes = recordKey->AsUnionType()->ConstituentTypes();
        return std::all_of(constituentTypes.begin(), constituentTypes.end(),
                           [](auto *it) { return it->IsStringType() && it->IsConstantType(); });
    };
    if (isStringLiteralOrConstantUnion(recordKeyType)) {
        if (type->IsUnionType()) {
            return recordValueType;
        }

        if (type->IsFunctionType() && !type->IsArrowType() &&
            type->AsFunctionType()->Name().Is(compiler::Signatures::GET_INDEX_METHOD)) {
            type->AsFunctionType()->CallSignatures()[0]->SetReturnType(recordValueType);
        }
    }

    return type;
}

checker::Type *MemberExpression::AdjustType(checker::Checker *checker, checker::Type *type)
{
    auto *const objType = checker->GetApparentType(Object()->TsType());
    ES2PANDA_ASSERT(objType != nullptr);
    if (type != nullptr && objType->IsObjectType() &&
        objType->ToAssemblerName().str() == compiler::Signatures::BUILTIN_RECORD) {
        type = AdjustRecordReturnType(type, objType);
    }

    if (PropVar() != nullptr) {  // access erased property type
        uncheckedType_ = checker->GuaranteedTypeForUncheckedPropertyAccess(PropVar());
    } else if (IsComputed() && objType->IsArrayType()) {  // access erased array or tuple type
        uncheckedType_ = checker->GuaranteedTypeForUncheckedCast(objType->AsArrayType()->ElementType(), type);
    } else if (IsComputed() && objType->IsTupleType()) {
        if (!checker->ValidateTupleIndex(objType->AsTupleType(), this, false)) {
            // error recovery
            return checker->InvalidateType(this);
        }
        uncheckedType_ = checker->GetApparentType(checker->MaybeBoxType(GetTypeOfTupleElement(checker, objType)));
    } else if (objType->IsUnionType()) {
        uncheckedType_ = checker->GuaranteedTypeForUnionFieldAccess(this, objType->AsUnionType());
    } else if (checker->IsExtensionAccessorFunctionType(type)) {
        SetTsType(type);
        checker::Type *accessorReturnType = checker->GetExtensionAccessorReturnType(this);
        SetTsType(accessorReturnType == nullptr ? checker->GlobalTypeError() : accessorReturnType);
        return TsType();
    }
    SetTsType(type == nullptr ? checker->GlobalTypeError() : type);
    return TsType();
}

checker::Type *MemberExpression::SetAndAdjustType(checker::Checker *checker, checker::ObjectType *objectType)
{
    SetObjectType(objectType);
    auto [resType, resVar] = ResolveObjectMember(checker);
    if (resType == nullptr) {
        return checker->InvalidateType(this);
    }
    SetPropVar(resVar);
    return AdjustType(checker, resType);
}

std::optional<std::size_t> MemberExpression::GetTupleIndexValue(const checker::Checker *checker) const
{
    if (object_->TsType() == nullptr || !checker->GetApparentType(object_->TsType())->IsTupleType() ||
        !property_->IsNumberLiteral()) {
        return std::nullopt;
    }
    return property_->AsNumberLiteral()->Number().GetValueAndCastTo<std::size_t>();
}

bool MemberExpression::CheckArrayIndexValue(checker::Checker *checker) const
{
    std::size_t index;

    auto const &number = property_->AsNumberLiteral()->Number();

    if (number.IsInteger()) {
        auto const value = number.GetValueAndCastTo<int64_t>();
        if (value < 0) {
            checker->LogError(diagnostic::NEGATIVE_INDEX, {}, property_->Start());
            return false;
        }
        index = static_cast<std::size_t>(value);
    } else {
        ES2PANDA_ASSERT(number.IsReal());
        auto value = number.GetValueAndCastTo<double>();
        double fraction = std::modf(value, &value);
        if (value < 0.0 || fraction >= std::numeric_limits<double>::epsilon()) {
            checker->LogError(diagnostic::INDEX_NEGATIVE_OR_FRACTIONAL, {}, property_->Start());
            return false;
        }
        index = static_cast<std::size_t>(value);
    }

    if (object_->IsArrayExpression() && object_->AsArrayExpression()->Elements().size() <= index) {
        checker->LogError(diagnostic::INDEX_OOB, {}, property_->Start());
        return false;
    }

    return true;
}

checker::Type *MemberExpression::ResolveReturnTypeFromSignature(checker::Checker *checker, bool isSetter,
                                                                ArenaVector<ir::Expression *> &arguments,
                                                                ArenaVector<checker::Signature *> &signatures,
                                                                std::string_view const methodName)
{
    auto flags = checker::TypeRelationFlag::NONE;
    auto *exprForMatching = isSetter ? this->Parent()->AsExpression()  // assignment expression
                                     : this;

    checker::Signature *signature =
        checker->MatchOrderSignatures(signatures, arguments, exprForMatching, flags, "indexing");
    if (signature == nullptr) {
        if (isSetter) {
            Parent()->AsAssignmentExpression()->Right()->SetParent(Parent());
        }
        checker->LogError(diagnostic::MISSING_INDEX_ACCESSOR_WITH_SIG, {}, Property()->Start());
        return nullptr;
    }
    checker->ValidateSignatureAccessibility(objType_, signature, Start());

    ES2PANDA_ASSERT(signature->Function() != nullptr);

    if (isSetter) {
        if (checker->IsClassStaticMethod(objType_, signature)) {
            checker->LogError(diagnostic::PROP_IS_STATIC, {methodName, objType_->Name()}, Property()->Start());
        }
        // Restore the right assignment node's parent to keep AST invariant valid.
        Parent()->AsAssignmentExpression()->Right()->SetParent(Parent());
        return signature->Params()[1]->TsType();
    }

    // #24301: requires enum refactoring
    if (!signature->Owner()->IsEnumType() && checker->IsClassStaticMethod(objType_, signature)) {
        checker->LogError(diagnostic::PROP_IS_STATIC, {methodName, objType_->Name()}, Property()->Start());
        return nullptr;
    }
    return signature->ReturnType();
}

checker::Type *MemberExpression::CheckIndexAccessMethod(checker::Checker *checker)
{
    checker::PropertySearchFlags searchFlag = checker::PropertySearchFlags::SEARCH_METHOD;
    searchFlag |= checker::PropertySearchFlags::SEARCH_IN_BASE | checker::PropertySearchFlags::SEARCH_IN_INTERFACES;
    // NOTE(DZ) maybe we need to exclude static methods: search_flag &= ~(checker::PropertySearchFlags::SEARCH_STATIC);

    if (objType_->HasTypeFlag(checker::TypeFlag::GENERIC)) {
        searchFlag |= checker::PropertySearchFlags::SEARCH_ALL;
    }

    bool const isSetter = Parent()->IsAssignmentExpression() && Parent()->AsAssignmentExpression()->Left() == this;
    std::string_view const methodName =
        isSetter ? compiler::Signatures::SET_INDEX_METHOD : compiler::Signatures::GET_INDEX_METHOD;
    auto *const method = objType_->GetProperty(checker, methodName, searchFlag);
    if (isSetter && objType_->IsReadonlyArrayType()) {
        checker->LogError(diagnostic::READONLY_ARRAYLIKE_MODIFICATION, {},
                          Parent()->AsAssignmentExpression()->Left()->Start());
        return nullptr;
    }

    if (method == nullptr || !method->HasFlag(varbinder::VariableFlags::METHOD)) {
        checker->LogError(diagnostic::NO_INDEX_ACCESS_METHOD, {}, Start());
        return nullptr;
    }

    if (objType_->IsResizableArrayType() && property_->IsNumberLiteral()) {
        CheckArrayIndexValue(checker);
    }

    ArenaVector<Expression *> arguments {checker->Allocator()->Adapter()};
    arguments.emplace_back(property_);
    if (isSetter) {
        //  Temporary change the parent of right assignment node to check if correct "$_set" function presents.
        //  later on in lowering the entire assignment expression will be replace top the call to that method.
        auto *value = Parent()->AsAssignmentExpression()->Right();
        value->SetParent(this);
        arguments.emplace_back(value);
    }
    auto &signatures = checker->GetTypeOfVariable(method)->AsFunctionType()->CallSignatures();

    return ResolveReturnTypeFromSignature(checker, isSetter, arguments, signatures, methodName);
}

checker::Type *MemberExpression::GetTypeOfTupleElement(checker::Checker *checker, checker::Type *baseType)
{
    ES2PANDA_ASSERT(baseType->IsTupleType());
    auto const idxIfAny = checker->GetTupleElementAccessValue(Property());
    return idxIfAny.has_value() ? baseType->AsTupleType()->GetTypeAtIndex(*idxIfAny) : nullptr;
}

static void CastTupleElementFromClassMemberType(checker::Checker *checker, ir::MemberExpression *tupleElementAccessor,
                                                checker::Type *baseType)
{
    auto *typeOfTuple = tupleElementAccessor->GetTypeOfTupleElement(checker, baseType);
    auto *storedTupleType = checker->MaybeBoxType(typeOfTuple);

    const checker::CastingContext tupleCast(
        checker->Relation(), diagnostic::CAST_FAIL_UNREACHABLE, {},
        checker::CastingContext::ConstructorData {tupleElementAccessor, storedTupleType, typeOfTuple,
                                                  tupleElementAccessor->Start(), checker::TypeRelationFlag::NONE});
}

checker::Type *MemberExpression::CheckComputed(checker::Checker *checker, checker::Type *baseType)
{
    if (baseType->IsArrayType()) {
        auto *dflt = baseType->AsArrayType()->ElementType();
        if (!checker->ValidateArrayIndex(property_)) {
            // error already reported to log
            return dflt;
        }

        // Check if the index value is inside array bounds if it is defined explicitly
        if (property_->IsNumberLiteral() && !CheckArrayIndexValue(checker)) {
            // error reported to log
            return dflt;
        }

        return dflt;
    }

    if (baseType->IsTupleType()) {
        if (!checker->ValidateTupleIndex(baseType->AsTupleType(), this)) {
            // error reported to log
            return baseType;
        }

        if (Parent()->IsAssignmentExpression() && Parent()->AsAssignmentExpression()->Left() == this) {
            // NOTE (smartin): When an assignment to a tuple type happens, see it as the boxed (stored) type of the
            // element. This can be removed, when generics without type erasure is possible
            auto *typeOfTuple = GetTypeOfTupleElement(checker, baseType);
            auto *storedTupleType = checker->MaybeBoxType(typeOfTuple);
            return storedTupleType;
        }

        CastTupleElementFromClassMemberType(checker, this, baseType);

        // NOTE: apply capture conversion on this type
        auto *res = GetTypeOfTupleElement(checker, baseType);
        return (res == nullptr) ? baseType : res;
    }

    if (baseType->IsObjectType()) {
        SetObjectType(baseType->AsObjectType());
        return CheckIndexAccessMethod(checker);
    }

    checker->LogError(diagnostic::INDEX_ON_INVALID_TYPE, {}, Object()->Start());
    return checker->GlobalTypeError();
}

MemberExpression *MemberExpression::Clone(ArenaAllocator *const allocator, AstNode *const parent)
{
    auto *const clone = allocator->New<MemberExpression>(Tag {}, *this, allocator);
    ES2PANDA_ASSERT(clone != nullptr);
    if (parent != nullptr) {
        clone->SetParent(parent);
    }

    clone->SetRange(Range());
    return clone;
}

std::string MemberExpression::ToString() const
{
    auto str1 = object_ != nullptr ? object_->ToString() : std::string {INVALID_EXPRESSION};
    if (str1 == INVALID_EXPRESSION) {
        return str1;
    }

    auto str2 = property_ != nullptr ? property_->ToString() : std::string {INVALID_EXPRESSION};

    if (kind_ == MemberExpressionKind::ELEMENT_ACCESS) {
        return str1 + '[' + str2 + ']';
    }

    if (str2 == INVALID_EXPRESSION) {
        return str1 + str2;
    }

    return str1 + '.' + str2;
}

void MemberExpression::AddComponentTypeMemberAccessor(checker::Type *t, MemberAccessor m)
{
    componentTypeMemberAccessors_->emplace_back(t, m);
}

const MemberExpression::ComponentTypeMemberAccessors &MemberExpression::GetComponentTypeMemberAccessors() const
{
    return *componentTypeMemberAccessors_;
}
}  // namespace ark::es2panda::ir
