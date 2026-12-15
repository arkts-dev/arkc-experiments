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

#include "plugins/ets/runtime/ets_execution_context.h"
#include "plugins/ets/runtime/ets_platform_types.h"
#include "plugins/ets/runtime/ets_stubs-inl.h"
#include "plugins/ets/runtime/types/ets_box_primitive.h"
#include "plugins/ets/runtime/types/ets_method.h"
#include "plugins/ets/runtime/types/ets_object.h"
#include "plugins/ets/runtime/types/ets_string.h"

#include <cmath>
#include <optional>

namespace ark::ets {

// Long is compared separately. All other numeric values widen exactly.
static std::optional<EtsDouble> WidenNumber(EtsPlatformTypes const *types, EtsObject *obj)
{
    auto *cls = obj->GetClass();
    if (cls == types->coreDouble) {
        return EtsBoxPrimitive<EtsDouble>::Unbox(obj);
    }
    if (cls == types->coreInt) {
        return EtsBoxPrimitive<EtsInt>::Unbox(obj);
    }
    if (cls == types->coreFloat) {
        return EtsBoxPrimitive<EtsFloat>::Unbox(obj);
    }
    if (cls == types->coreShort) {
        return EtsBoxPrimitive<EtsShort>::Unbox(obj);
    }
    if (cls == types->coreByte) {
        return EtsBoxPrimitive<EtsByte>::Unbox(obj);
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

static bool LongEqualsDouble(EtsObject *integer, EtsDouble number)
{
    // The upper bound is exclusive: double rounds INT64_MAX to 2^63.
    constexpr EtsDouble LIMIT = 0x1p63;
    return number >= -LIMIT && number < LIMIT && std::trunc(number) == number &&
           EtsBoxPrimitive<EtsLong>::FromCoreType(integer)->GetValue() == static_cast<EtsLong>(number);
}

static Method *BoundMethod(EtsClass *reference, EtsObject *receiver)
{
    auto *decl = reinterpret_cast<Method *>(reference->GetTypeMetaData());
    ASSERT(decl != nullptr && !decl->IsStatic());
    if (reference->IsDirectMethodReference()) {
        return decl;
    }
    if (decl->IsPrivate() || decl->IsConstructor() || decl->IsFinal()) {
        return decl;
    }

    if (auto *m = receiver->GetClass()->GetRuntimeClass()->ResolveVirtualMethod(decl)) {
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

static bool EqualMethodReferences(EtsExecutionContext *ctx, EtsObject *left, EtsObject *right)
{
    // Binding a method to another reference captures an already constructed
    // value. Walk that chain without recursing on the native stack.
    while (left->GetClass()->IsFunctionReference()) {
        auto *a = left->GetClass();
        auto *b = right->GetClass();
        if (!b->IsFunctionReference() || a->GetFieldsNumber() != b->GetFieldsNumber()) {
            return false;
        }
        if (a->GetFieldsNumber() == 0) {
            return a->GetTypeMetaData() == b->GetTypeMetaData();
        }

        // The linker verifies one receiver field for an instance method.
        auto *f1 = a->GetFieldByIndex(0);
        auto *f2 = b->GetFieldByIndex(0);
        auto type = f1->GetRuntimeField()->GetType();
        if (type.GetId() != f2->GetRuntimeField()->GetType().GetId()) {
            return false;
        }
        if (!type.IsReference()) {
            return a->GetTypeMetaData() == b->GetTypeMetaData() &&
                   PrimitiveFieldsExactEquality(left, f1, right, f2, type.GetId());
        }
        left = left->GetFieldObject(f1);
        right = right->GetFieldObject(f2);
        if (BoundMethod(a, left) != BoundMethod(b, right)) {
            return false;
        }
    }
    return EtsReferenceEquals(ctx, left, right);
}

bool EtsValueTypedEquals(EtsExecutionContext *executionCtx, EtsObject *obj1, EtsObject *obj2)
{
    auto cls1 = obj1->GetClass();
    auto cls2 = obj2->GetClass();
    ASSERT(cls1->IsValueTyped() && cls2->IsValueTyped());

    auto ptypes = PlatformTypes(executionCtx);
    ASSERT(ptypes != nullptr);
    if (cls1->IsStringClass()) {
        LanguageContext ctx = Runtime::GetCurrent()->GetLanguageContext(panda_file::SourceLang::ETS);
        return cls2->IsStringClass() && coretypes::String::Cast(obj1->GetCoreType())
                                                ->Compare(coretypes::String::Cast(obj2->GetCoreType()), ctx) == 0;
    }
    if (cls1 == ptypes->coreChar) {
        return cls2 == ptypes->coreChar && CompareBoxedPrimitive<EtsChar>(obj1, obj2);
    }
    if (cls1 == ptypes->coreBoolean) {
        return cls2 == ptypes->coreBoolean && CompareBoxedPrimitive<EtsBoolean>(obj1, obj2);
    }
    if (UNLIKELY(cls1->IsBigInt())) {
        return cls2->IsBigInt() && EtsBigIntEquality(EtsBigInt::FromEtsObject(obj1), EtsBigInt::FromEtsObject(obj2));
    }
    if (cls1 == ptypes->coreLong) {
        if (cls2 == ptypes->coreLong) {
            return CompareBoxedPrimitive<EtsLong>(obj1, obj2);
        }
        auto number = WidenNumber(ptypes, obj2);
        return number.has_value() && LongEqualsDouble(obj1, *number);
    }
    if (auto number = WidenNumber(ptypes, obj1); number.has_value()) {
        return cls2 == ptypes->coreLong ? LongEqualsDouble(obj2, *number) : number == WidenNumber(ptypes, obj2);
    }
    if (cls1->IsFunctionReference()) {
        return EqualMethodReferences(executionCtx, obj1, obj2);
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

EtsString *EtsGetTypeof(EtsObject *obj)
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
    ASSERT(cls->IsBoxed());

    auto ptypes = PlatformTypes(executionCtx);
    if (cls == ptypes->coreBoolean) {
        return EtsBoxPrimitive<EtsBoolean>::FromCoreType(obj)->GetValue() != 0;
    }

    ASSERT(DbgIsBoxedClass(cls));
    if (cls == ptypes->coreChar) {
        return EtsBoxPrimitive<EtsChar>::Unbox(obj) != 0;
    }
    if (cls == ptypes->coreLong) {
        return EtsBoxPrimitive<EtsLong>::Unbox(obj) != 0;
    }
    if (auto num = WidenNumber(ptypes, obj); num.has_value()) {
        return num.value() != 0 && !std::isnan(num.value());
    }

    UNREACHABLE();
}

}  // namespace ark::ets
