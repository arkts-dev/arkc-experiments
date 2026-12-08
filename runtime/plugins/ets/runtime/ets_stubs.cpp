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

#include "libarkbase/utils/utf.h"
#include "plugins/ets/runtime/ets_platform_types.h"
#include "plugins/ets/runtime/ets_class_linker_extension.h"
#include "plugins/ets/runtime/ets_stubs-inl.h"
#include "plugins/ets/runtime/ets_utils.h"
#include "plugins/ets/runtime/ets_execution_context.h"
#include "plugins/ets/runtime/types/ets_base_enum.h"
#include "plugins/ets/runtime/types/ets_box_primitive.h"
#include "plugins/ets/runtime/types/ets_method.h"
#include "plugins/ets/runtime/types/ets_object.h"
#include "plugins/ets/runtime/types/ets_string.h"

namespace ark::ets {

template <typename T>
static std::optional<T> GetBoxedNumericValue(EtsPlatformTypes const *ptypes, EtsObject *obj)
{
    auto *cls = obj->GetClass();

    auto const getValue = [obj](auto typeId) {
        using Type = typename decltype(typeId)::type;
        return static_cast<T>(EtsBoxPrimitive<Type>::FromCoreType(obj)->GetValue());
    };

    if (cls == ptypes->coreDouble) {
        return getValue(helpers::TypeIdentity<EtsDouble>());
    }
    if (cls == ptypes->coreInt) {
        return getValue(helpers::TypeIdentity<EtsInt>());
    }

    if (cls == ptypes->coreByte) {
        return getValue(helpers::TypeIdentity<EtsByte>());
    }
    if (cls == ptypes->coreShort) {
        return getValue(helpers::TypeIdentity<EtsShort>());
    }
    if (cls == ptypes->coreLong) {
        return getValue(helpers::TypeIdentity<EtsLong>());
    }
    if (cls == ptypes->coreFloat) {
        return getValue(helpers::TypeIdentity<EtsFloat>());
    }
    if (cls == ptypes->coreChar) {
        return getValue(helpers::TypeIdentity<EtsChar>());
    }
    return std::nullopt;
}

bool EtsBigIntEquality(EtsBigInt *obj1, EtsBigInt *obj2)
{
    auto bytes1 = obj1->GetBytes();
    auto bytes2 = obj2->GetBytes();
    ASSERT(bytes1 != nullptr && bytes2 != nullptr);

    auto size1 = bytes1->GetLength();
    auto size2 = bytes2->GetLength();
    if (size1 != size2) {
        return false;
    }

    if (obj1->GetSign() != obj2->GetSign()) {
        return false;
    }

    return (std::memcmp(bytes1->GetCoreType()->GetData(), bytes2->GetCoreType()->GetData(), size1 * sizeof(EtsInt)) ==
            0);
}

template <typename BoxedType>
static bool CompareBoxedPrimitive(EtsObject *obj1, EtsObject *obj2)
{
    return EtsBoxPrimitive<BoxedType>::FromCoreType(obj1)->GetValue() ==
           EtsBoxPrimitive<BoxedType>::FromCoreType(obj2)->GetValue();
}

static bool EqualityResursionAllowed(EtsObject *obj)
{
    return !(obj->GetClass()->IsEtsEnum() || obj->GetClass()->IsFunctionReference());
}

Method *ResolveMethodIfVirtual(Class *recvRc, Method *decl)
{
    ASSERT(!decl->IsStatic());
    if (decl->IsPrivate() || decl->IsConstructor() || decl->IsFinal()) {
        return decl;
    }

    if (auto *m = recvRc->ResolveVirtualMethod(decl)) {
        return m;
    }

    LOG(FATAL, RUNTIME) << "ResolveVirtualMethod failed for method" << decl->GetName().data;
    UNREACHABLE();
}

template <class T>
static inline bool EqPrim(EtsObject *o1, EtsField *f1, EtsObject *o2, EtsField *f2)
{
    return o1->GetFieldPrimitive<T>(f1) == o2->GetFieldPrimitive<T>(f2);
}

static bool PrimitiveFieldsExactEquality(EtsObject *o1, EtsField *f1, EtsObject *o2, EtsField *f2,
                                         panda_file::Type::TypeId id)
{
    ASSERT(id != panda_file::Type::TypeId::REFERENCE);
    ASSERT(id != panda_file::Type::TypeId::TAGGED);

    switch (id) {
        case panda_file::Type::TypeId::U1:
            return EqPrim<EtsBoolean>(o1, f1, o2, f2);
        case panda_file::Type::TypeId::I8:
            return EqPrim<EtsByte>(o1, f1, o2, f2);
        case panda_file::Type::TypeId::U16:
            return EqPrim<EtsChar>(o1, f1, o2, f2);
        case panda_file::Type::TypeId::I16:
            return EqPrim<EtsShort>(o1, f1, o2, f2);
        case panda_file::Type::TypeId::I32:
            return EqPrim<EtsInt>(o1, f1, o2, f2);
        case panda_file::Type::TypeId::I64:
            return EqPrim<EtsLong>(o1, f1, o2, f2);
        case panda_file::Type::TypeId::F32:
            return EqPrim<EtsFloat>(o1, f1, o2, f2);
        case panda_file::Type::TypeId::F64:
            return EqPrim<EtsDouble>(o1, f1, o2, f2);
        case panda_file::Type::TypeId::U8:
            return EqPrim<EtsByte>(o1, f1, o2, f2);
        case panda_file::Type::TypeId::U32:
            return EqPrim<EtsInt>(o1, f1, o2, f2);
        case panda_file::Type::TypeId::U64:
            return EqPrim<EtsLong>(o1, f1, o2, f2);

        default:
            UNREACHABLE();
    }
}

// CC-OFFNXT(huge_cca_cyclomatic_complexity[C++], huge_cyclomatic_complexity[C++], huge_method[C++]) big case
bool EtsValueTypedEquals(EtsExecutionContext *executionCtx, EtsObject *obj1, EtsObject *obj2)
{
    auto cls1 = obj1->GetClass();
    auto cls2 = obj2->GetClass();
    ASSERT(cls1->IsValueTyped() && cls2->IsValueTyped());

    auto ptypes = PlatformTypes(executionCtx);
    ASSERT(ptypes != nullptr);
    if (cls1->IsStringClass()) {
        if (UNLIKELY(cls2->IsEtsEnum())) {
            obj2 = EtsBaseEnum::FromEtsObject(obj2)->GetValue();
            cls2 = obj2->GetClass();
        }
        LanguageContext ctx = Runtime::GetCurrent()->GetLanguageContext(panda_file::SourceLang::ETS);
        return cls2->IsStringClass() && coretypes::String::Cast(obj1->GetCoreType())
                                                ->Compare(coretypes::String::Cast(obj2->GetCoreType()), ctx) == 0;
    }
    if (cls1 == ptypes->coreBoolean) {
        return cls2 == ptypes->coreBoolean && CompareBoxedPrimitive<EtsBoolean>(obj1, obj2);
    }
    if (UNLIKELY(cls1->IsBigInt())) {
        return cls2->IsBigInt() && EtsBigIntEquality(EtsBigInt::FromEtsObject(obj1), EtsBigInt::FromEtsObject(obj2));
    }
    if (cls1 == ptypes->coreLong && cls2 == ptypes->coreLong) {
        return CompareBoxedPrimitive<EtsLong>(obj1, obj2);
    }
    if (auto num1 = GetBoxedNumericValue<EtsDouble>(ptypes, obj1); num1.has_value()) {
        if (UNLIKELY(cls2->IsEtsEnum())) {
            obj2 = EtsBaseEnum::FromEtsObject(obj2)->GetValue();
        }
        auto num2 = GetBoxedNumericValue<EtsDouble>(ptypes, obj2);
        return num2.has_value() && num2.value() == num1.value();
    }
    if (cls1->IsEtsEnum()) {
        auto *value1 = EtsBaseEnum::FromEtsObject(obj1)->GetValue();
        auto *value2 = obj2;
        if (LIKELY(cls2->IsEtsEnum())) {
            value2 = EtsBaseEnum::FromEtsObject(obj2)->GetValue();
        }
        if (!EqualityResursionAllowed(value1) || !EqualityResursionAllowed(value2)) {
            return false;
        }
        return EtsReferenceEquals(executionCtx, value1, value2);
    }
    if (cls1->IsFunctionReference()) {
        // Both sides must be FunctionReference, otherwise not equal
        if (UNLIKELY(!cls2->IsFunctionReference())) {
            return false;
        }

        const auto fnum1 = cls1->GetFieldsNumber();
        const auto fnum2 = cls2->GetFieldsNumber();
        if (fnum1 != fnum2) {
            return false;
        }
        // function or static method
        if (fnum1 == 0) {
            // No receiver: directly compare the Method* stored in TypeMetaData
            return cls1->GetTypeMetaData() == cls2->GetTypeMetaData();
        }
        // For instance method, always only have one field as guaranteed by class initialization
        ASSERT(fnum1 == 1);

        // Retrieve the declaring method pointers stored in TypeMetaData
        auto *decl1 = reinterpret_cast<Method *>(cls1->GetTypeMetaData());
        auto *decl2 = reinterpret_cast<Method *>(cls2->GetTypeMetaData());
        ASSERT(decl1 != nullptr && "Function-reference class missing Method* in TypeMetaData");
        ASSERT(decl2 != nullptr && "Function-reference class missing Method* in TypeMetaData");

        EtsField *f1 = cls1->GetFieldByIndex(0);
        EtsField *f2 = cls2->GetFieldByIndex(0);
        auto t1 = f1->GetRuntimeField()->GetType();
        auto t2 = f2->GetRuntimeField()->GetType();

        // Ensure the captured field types match, and reject TAGGED ("any") type
        const auto id1 = t1.GetId();
        const auto id2 = t2.GetId();
        if (id1 != id2 || id1 == panda_file::Type::TypeId::TAGGED) {
            return false;
        }
        if (!t1.IsReference()) {
            // Receiver is a primitive type: compare field values directly
            return PrimitiveFieldsExactEquality(obj1, f1, obj2, f2, id1);
        }

        // Receiver is a reference type
        auto *recv1 = obj1->GetFieldObject(f1);
        auto *recv2 = obj2->GetFieldObject(f2);
        // Disallow recursion for enums and nested function references
        if (!EqualityResursionAllowed(recv1) || !EqualityResursionAllowed(recv2)) {
            return false;
        }
        auto *rc1 = recv1->GetClass()->GetRuntimeClass();
        auto *rc2 = recv2->GetClass()->GetRuntimeClass();
        // Resolve the actual implementation method (handles virtual dispatch)
        Method *impl1 = ResolveMethodIfVirtual(rc1, decl1);
        Method *impl2 = ResolveMethodIfVirtual(rc2, decl2);
        if (impl1 != impl2) {
            return false;
        }

        // Finally, check equality of the receiver objects themselves
        return EtsReferenceEquals(executionCtx, recv1, recv2);
    }

    UNREACHABLE();
}

[[maybe_unused]] static bool DbgIsBoxedClass(EtsClass *cls)
{
    switch (cls->GetBoxedType()) {
        case EtsClass::BoxedType::BOOLEAN:
        case EtsClass::BoxedType::BYTE:
        case EtsClass::BoxedType::CHAR:
        case EtsClass::BoxedType::SHORT:
        case EtsClass::BoxedType::INT:
        case EtsClass::BoxedType::LONG:
        case EtsClass::BoxedType::FLOAT:
        case EtsClass::BoxedType::DOUBLE: {
            return true;
        }
        default: {
            return false;
        }
    }
}

static EtsString *CreateStringFromBoxedClass(EtsClass *cls)
{
    switch (cls->GetBoxedType()) {
        case EtsClass::BoxedType::BOOLEAN: {
            return EtsString::CreateFromMUtf8("boolean");
        }
        case EtsClass::BoxedType::BYTE: {
            return EtsString::CreateFromMUtf8("byte");
        }
        case EtsClass::BoxedType::CHAR: {
            return EtsString::CreateFromMUtf8("char");
        }
        case EtsClass::BoxedType::SHORT: {
            return EtsString::CreateFromMUtf8("short");
        }
        case EtsClass::BoxedType::INT: {
            return EtsString::CreateFromMUtf8("int");
        }
        case EtsClass::BoxedType::LONG: {
            return EtsString::CreateFromMUtf8("long");
        }
        case EtsClass::BoxedType::FLOAT: {
            return EtsString::CreateFromMUtf8("float");
        }
        case EtsClass::BoxedType::DOUBLE: {
            return EtsString::CreateFromMUtf8("number");
        }
        default: {
            UNREACHABLE();
        }
    }
}

EtsString *EtsGetTypeof(EtsExecutionContext *executionCtx, EtsObject *obj)
{
    // NOTE(vpukhov): #19799 use string constants
    if (obj == nullptr) {
        return EtsString::CreateFromMUtf8("undefined");
    }
    EtsClass *cls = obj->GetClass();

    // NOTE(vpukhov): re-encode subtyping flags if necessary
    if (!cls->IsValueTyped()) {
        if (cls->IsFunction()) {
            return EtsString::CreateFromMUtf8("function");
        }
        return EtsString::CreateFromMUtf8("object");
    }
    if (cls->IsNullValue()) {
        return EtsString::CreateFromMUtf8("object");
    }
    if (obj->IsStringClass()) {
        return EtsString::CreateFromMUtf8("string");
    }
    if (cls->IsBigInt()) {
        return EtsString::CreateFromMUtf8("bigint");
    }
    if (cls->IsEtsEnum()) {
        auto *value = EtsBaseEnum::FromEtsObject(obj)->GetValue();
        if (UNLIKELY(value->GetClass()->IsEtsEnum())) {
            // This situation is unexpected from language point of view. If BaseEnum object is contained
            // as value of enum, then it's treated as object
            return EtsString::CreateFromMUtf8("object");
        }
        return EtsGetTypeof(executionCtx, EtsBaseEnum::FromEtsObject(obj)->GetValue());
    }
    if (cls->IsFunctionReference()) {
        return EtsString::CreateFromMUtf8("function");
    }

    ASSERT(cls->IsBoxed());
    ASSERT(DbgIsBoxedClass(cls));
    return CreateStringFromBoxedClass(cls);
}

bool EtsGetIstrue(EtsExecutionContext *executionCtx, EtsObject *obj)
{
    if (EtsReferenceNullish(executionCtx, obj)) {
        return false;
    }
    EtsClass *cls = obj->GetClass();

    if (!cls->IsValueTyped()) {
        return true;
    }
    if (cls->IsFunctionReference()) {
        return true;
    }
    if (obj->IsStringClass()) {
        return !EtsString::FromEtsObject(obj)->IsEmpty();
    }
    if (cls->IsBigInt()) {
        return EtsBigInt::FromEtsObject(obj)->GetSign() != 0;
    }
    if (cls->IsEtsEnum()) {
        auto *value = EtsBaseEnum::FromEtsObject(obj)->GetValue();
        if (UNLIKELY(value->GetClass()->IsEtsEnum())) {
            // This situation is unexpected from language point of view. If BaseEnum object is contained
            // as value of enum, then it's treated as object
            return true;
        }
        return EtsGetIstrue(executionCtx, value);
    }

    ASSERT(cls->IsBoxed());

    auto ptypes = PlatformTypes(executionCtx);
    if (cls == ptypes->coreBoolean) {
        return EtsBoxPrimitive<EtsBoolean>::FromCoreType(obj)->GetValue() != 0;
    }

    ASSERT(DbgIsBoxedClass(cls));
    if (auto num = GetBoxedNumericValue<EtsDouble>(ptypes, obj); num.has_value()) {
        return num.value() != 0 && !std::isnan(num.value());
    }

    UNREACHABLE();
}

static void ThrowEtsFieldNotFoundException(EtsExecutionContext *executionCtx, const char *holderClassDescriptor,
                                           const char *fieldName)
{
    PandaString message = "Field " + PandaString(fieldName) + " not found in " + PandaString(holderClassDescriptor);
    ThrowEtsException(executionCtx, PlatformTypes(executionCtx)->coreTypeError, message);
}

static void ThrowEtsMethodNotFoundException(EtsExecutionContext *executionCtx, const char *holderClassDescriptor,
                                            const char *methodName, const char *methodSignature)
{
    PandaString message = "Method " + PandaString(methodName) + "(" + methodSignature + ") not found in " +
                          PandaString(holderClassDescriptor);
    ThrowEtsException(executionCtx, PlatformTypes(executionCtx)->coreTypeError, message);
}

static void ThrowEtsInvalidKey(EtsExecutionContext *executionCtx, EtsClass *cls)
{
    PandaString message = "Invalid key type: " + cls->GetName()->GetMutf8();
    ThrowEtsException(executionCtx, PlatformTypes(executionCtx)->coreTypeError, message);
}

static void ThrowEtsInvalidType(EtsExecutionContext *executionCtx, EtsClass *cls)
{
    PandaString message = "Invalid operand type: " + cls->GetName()->GetMutf8();
    ThrowEtsException(executionCtx, PlatformTypes(executionCtx)->coreTypeError, message);
}

static inline EtsMethod *FindGetMethod(EtsExecutionContext *executionCtx, EtsClass *cls)
{
    auto getMethod = cls->GetInstanceMethod(GET_INDEX_METHOD, INDEXED_INT_GET_METHOD_SIGNATURE.data());
    if (getMethod == nullptr) {
        ThrowEtsMethodNotFoundException(executionCtx, cls->GetDescriptor(), GET_INDEX_METHOD,
                                        INDEXED_INT_GET_METHOD_SIGNATURE.data());
    }
    return getMethod;
}

static inline EtsMethod *FindSetMethod(EtsExecutionContext *executionCtx, EtsClass *cls)
{
    auto setMethod = cls->GetInstanceMethod(SET_INDEX_METHOD, INDEXED_INT_SET_METHOD_SIGNATURE.data());
    if (setMethod == nullptr) {
        ThrowEtsMethodNotFoundException(executionCtx, cls->GetDescriptor(), SET_INDEX_METHOD,
                                        INDEXED_INT_SET_METHOD_SIGNATURE.data());
        return nullptr;
    }
    return setMethod;
}

static inline EtsMethod *FindSetterMethod(EtsClass *cls, const char *methodName)
{
    auto setterMethod = cls->GetInstanceMethod((PandaString(SETTER_BEGIN) + methodName).c_str(), nullptr);
    if (setterMethod == nullptr) {
        return nullptr;
    }
    return setterMethod;
}

static inline EtsMethod *FindGetterMethod(EtsClass *cls, const char *methodName)
{
    auto getterMethod = cls->GetInstanceMethod((PandaString(GETTER_BEGIN) + methodName).c_str(), nullptr);
    if (getterMethod == nullptr) {
        return nullptr;
    }
    return getterMethod;
}

bool EtsHasPropertyByName([[maybe_unused]] EtsExecutionContext *executionCtx, EtsObject *thisObj,
                          [[maybe_unused]] EtsString *name)
{
    PandaVector<uint8_t> tree8Buf;
    auto nameView = name->ConvertToStringView(&tree8Buf);
    PandaString str(nameView);
    auto fieldIndex = thisObj->GetClass()->GetFieldIndexByName(str.c_str());
    if (fieldIndex != static_cast<uint32_t>(-1)) {
        return true;
    }
    auto method = thisObj->GetClass()->GetInstanceMethod(str.c_str(), nullptr);
    if (method != nullptr) {
        return true;
    }
    return FindGetterMethod(thisObj->GetClass(), str.c_str()) != nullptr;
}

bool EtsHasPropertyByIdx([[maybe_unused]] EtsExecutionContext *executionCtx, EtsObject *thisObj,
                         [[maybe_unused]] uint32_t idx)
{
    EtsMethod *method = FindGetMethod(executionCtx, thisObj->GetClass());
    if (method == nullptr) {
        return false;
    }
    std::array args {Value(thisObj->GetCoreType()), Value(idx)};
    Value res = method->GetPandaMethod()->Invoke(executionCtx->GetMT(), args.data());
    EtsObject *obj = EtsObject::FromCoreType(res.GetAs<ObjectHeader *>());
    if (executionCtx->GetMT()->HasPendingException()) {
        return false;
    }
    return obj != nullptr;
}

bool EtsHasOwnPropertyByName([[maybe_unused]] EtsExecutionContext *executionCtx, EtsObject *thisObj,
                             [[maybe_unused]] EtsString *name)
{
    PandaVector<uint8_t> tree8Buf;
    auto fieldName = name->ConvertToStringView(&tree8Buf);
    PandaString str(fieldName);
    EtsField *etsFiled = thisObj->GetClass()->GetDeclaredFieldIDByName(str.c_str());
    if (etsFiled != nullptr) {
        return true;
    }
    auto etsMethod = thisObj->GetClass()->GetDirectMethod(str.c_str());
    if (etsMethod != nullptr) {
        return true;
    }
    return FindGetterMethod(thisObj->GetClass(), str.c_str()) != nullptr;
}

bool HandleStaticHasProperty(EtsExecutionContext *executionCtx, EtsObject *thisObj, EtsObject *property, bool isOwn)
{
    if (property->IsStringClass()) {
        if (isOwn) {
            return EtsHasOwnPropertyByName(executionCtx, thisObj, EtsString::FromEtsObject(property));
        }
        PandaVector<uint8_t> tree8Buf;
        EtsString *propertyStr = EtsString::FromEtsObject(property);
        EtsHandle<EtsObject> thisObjHandle(executionCtx, thisObj);
        return EtsHasPropertyByName(executionCtx, thisObjHandle.GetPtr(), propertyStr);
    }
    auto unboxedValue = GetBoxedNumericValue<int64_t>(PlatformTypes(executionCtx), property);
    if (unboxedValue.has_value()) {
        ASSERT(!isOwn);
        return EtsHasPropertyByIdx(executionCtx, thisObj, unboxedValue.value());
    }
    return false;
}

bool EtsHasPropertyByValue([[maybe_unused]] EtsExecutionContext *executionCtx, EtsObject *thisObj,
                           [[maybe_unused]] EtsObject *property, bool isOwn)
{
    return HandleStaticHasProperty(executionCtx, thisObj, property, isOwn);
}

EtsObject *EtsLdbyname(ManagedThread *mThread, EtsObject *thisObj, panda_file::File::StringData name)
{
    auto *executionCtx = EtsExecutionContext::FromMT(mThread);
    auto fieldName = utf::Mutf8AsCString(name.data);
    auto fieldIndex = thisObj->GetClass()->GetFieldIndexByName(fieldName);
    EtsField *field = thisObj->GetClass()->GetFieldByIndex(fieldIndex);
    if (field != nullptr) {
        return GetPropertyValue(executionCtx, thisObj, field);
    }
    auto getMethod = FindGetterMethod(thisObj->GetClass(), fieldName);
    if (getMethod != nullptr) {
        std::array args {ark::Value(thisObj->GetCoreType())};
        Value res = getMethod->GetPandaMethod()->Invoke(executionCtx->GetMT(), args.data());
        EtsObject *resObj {};
        if (res.IsPrimitive()) {
            EtsType returnType = getMethod->GetReturnValueType();
            resObj = GetBoxedValue(executionCtx, res, returnType);
        } else if (res.IsReference()) {
            resObj = EtsObject::FromCoreType(res.GetAs<ObjectHeader *>());
        } else {
            UNREACHABLE();
        }
        return resObj;
    }
    ThrowEtsFieldNotFoundException(executionCtx, thisObj->GetClass()->GetDescriptor(), fieldName);
    return nullptr;
}

bool EtsStbyname(ManagedThread *mThread, EtsObject *thisObj, panda_file::File::StringData name, EtsObject *value)
{
    auto *executionCtx = EtsExecutionContext::FromMT(mThread);
    auto fieldName = utf::Mutf8AsCString(name.data);
    auto fieldIndex = thisObj->GetClass()->GetFieldIndexByName(fieldName);
    EtsField *field = thisObj->GetClass()->GetFieldByIndex(fieldIndex);
    if (field != nullptr) {
        SetPropertyValue(executionCtx, thisObj, field, value);
        return true;
    }

    auto setMethod = FindSetterMethod(thisObj->GetClass(), fieldName);
    if (setMethod != nullptr) {
        std::array args {ark::Value(thisObj->GetCoreType()), ark::Value(value->GetCoreType())};
        setMethod->GetPandaMethod()->Invoke(executionCtx->GetMT(), args.data());
        return true;
    }
    ThrowEtsFieldNotFoundException(executionCtx, thisObj->GetClass()->GetDescriptor(), fieldName);
    return false;
}

EtsObject *EtsLdbyidx(ManagedThread *mThread, EtsObject *thisObj, [[maybe_unused]] uint32_t index)
{
    auto *executionCtx = EtsExecutionContext::FromMT(mThread);
    auto getMethod = FindGetMethod(executionCtx, thisObj->GetClass());
    if (getMethod == nullptr) {
        return nullptr;
    }
    std::array args {ark::Value(thisObj->GetCoreType()), ark::Value(index)};
    Value res = getMethod->GetPandaMethod()->Invoke(executionCtx->GetMT(), args.data());
    return EtsObject::FromCoreType(res.GetAs<ObjectHeader *>());
}

bool EtsStbyidx(ManagedThread *mThread, EtsObject *thisObj, uint32_t idx, EtsObject *value)
{
    auto *executionCtx = EtsExecutionContext::FromMT(mThread);
    auto setMethod = FindSetMethod(executionCtx, thisObj->GetClass());
    if (setMethod == nullptr) {
        return false;
    }
    std::array args {ark::Value(thisObj->GetCoreType()), ark::Value(idx), ark::Value(value->GetCoreType())};
    setMethod->GetPandaMethod()->Invoke(executionCtx->GetMT(), args.data());
    return true;
    UNREACHABLE();
}

EtsObject *EtsLdbyval(ManagedThread *mThread, EtsObject *thisObj, EtsObject *valObj)
{
    auto *executionCtx = EtsExecutionContext::FromMT(mThread);
    if (valObj->IsStringClass()) {
        PandaVector<uint8_t> tree8Buf;
        EtsString *valObjStr = EtsString::FromEtsObject(valObj);
        auto nameView = valObjStr->ConvertToStringView(&tree8Buf);
        PandaString str(nameView);
        panda_file::File::StringData propName = {valObjStr->GetUtf16Length(), utf::CStringAsMutf8(str.c_str())};
        return EtsLdbyname(executionCtx->GetMT(), thisObj, propName);
    }
    auto unboxedValue = GetBoxedNumericValue<int64_t>(PlatformTypes(executionCtx), valObj);
    if (unboxedValue.has_value()) {
        return EtsLdbyidx(executionCtx->GetMT(), thisObj, unboxedValue.value());
    }
    ThrowEtsInvalidKey(executionCtx, valObj->GetClass());
    return nullptr;
}

bool EtsStbyval(ManagedThread *mThread, EtsObject *obj, EtsObject *key, EtsObject *value)
{
    auto *executionCtx = EtsExecutionContext::FromMT(mThread);

    if (key->IsStringClass()) {
        PandaVector<uint8_t> tree8Buf;
        EtsString *keyStr = EtsString::FromEtsObject(key);
        auto nameView = keyStr->ConvertToStringView(&tree8Buf);
        PandaString str(nameView);
        panda_file::File::StringData propName = {keyStr->GetUtf16Length(), utf::CStringAsMutf8(str.c_str())};
        return EtsStbyname(executionCtx->GetMT(), obj, propName, value);
    }
    auto unboxedValue = GetBoxedNumericValue<int64_t>(PlatformTypes(executionCtx), key);
    if (unboxedValue.has_value()) {
        return EtsStbyidx(executionCtx->GetMT(), obj, unboxedValue.value(), value);
    }
    ThrowEtsInvalidKey(executionCtx, key->GetClass());
    return false;
}

bool EtsIsinstance(ManagedThread *, EtsObject *, EtsObject *)
{
    return false;
}

EtsObject *EtsCall([[maybe_unused]] ManagedThread *mThread, EtsObject *funcObj,
                   [[maybe_unused]] Span<VMHandle<ObjectHeader>> args)
{
    auto *executionCtx = EtsExecutionContext::FromMT(mThread);
    if (!funcObj->GetClass()->IsFunction()) {
        ThrowEtsInvalidType(executionCtx, funcObj->GetClass());
        return nullptr;
    }
    constexpr size_t UNSAFE_CALL_PARAM_COUNT = 2;
    auto method = funcObj->GetClass()->GetInstanceMethod("unsafeCall", nullptr);
    EtsHandle<EtsObject> funcObjHandle(executionCtx, funcObj);
    auto restParam = EtsObjectArray::Create(PlatformTypes(executionCtx)->coreObject, args.size());
    for (size_t i = 0; i < args.size(); i++) {
        restParam->Set(i, EtsObject::FromCoreType(args[i].GetPtr()));
    }
    std::array<ark::Value, UNSAFE_CALL_PARAM_COUNT> realArgs {Value(funcObjHandle.GetPtr()->GetCoreType()),
                                                              Value(restParam->GetCoreType())};
    ark::Value res = method->GetPandaMethod()->Invoke(executionCtx->GetMT(), realArgs.data());
    EtsObject *resObj {};
    if (res.IsPrimitive()) {
        EtsType returnType = method->GetReturnValueType();
        resObj = GetBoxedValue(executionCtx, res, returnType);
    } else if (res.IsReference()) {
        resObj = EtsObject::FromCoreType(res.GetAs<ObjectHeader *>());
    } else {
        UNREACHABLE();
    }
    return resObj;
}

EtsObject *EtsCallThis(ManagedThread *mThread, EtsObject *thisObj, [[maybe_unused]] panda_file::File::StringData name,
                       [[maybe_unused]] Span<VMHandle<ObjectHeader>> args)
{
    auto *executionCtx = EtsExecutionContext::FromMT(mThread);
    // Not supported yet, need rethink for overload case
    ThrowEtsInvalidType(executionCtx, thisObj->GetClass());
    return nullptr;
}

EtsObject *EtsCallThis(ManagedThread *mThread, EtsObject *thisObj, [[maybe_unused]] EtsObject *funcObj,
                       [[maybe_unused]] Span<VMHandle<ObjectHeader>> args)
{
    auto *executionCtx = EtsExecutionContext::FromMT(mThread);
    // Not supported yet, need rethink for overload case
    ThrowEtsInvalidType(executionCtx, thisObj->GetClass());
    return nullptr;
}

EtsObject *EtsCallNew([[maybe_unused]] ManagedThread *mThread, EtsObject *ctor,
                      [[maybe_unused]] Span<VMHandle<ObjectHeader>> args)
{
    auto *executionCtx = EtsExecutionContext::FromMT(mThread);
    ThrowEtsInvalidType(executionCtx, ctor->GetClass());
    return nullptr;
}
}  // namespace ark::ets
