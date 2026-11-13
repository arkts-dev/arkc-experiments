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

#include "conversion.h"

#include "checker/ets/boxingConverter.h"
#include "checker/ets/unboxingConverter.h"
#include "checker/ets/wideningConverter.h"
#include "checker/types/ets/tupleType.h"
#include "checker/types/globalTypesHolder.h"

namespace ark::es2panda::checker::conversion {
void Identity(TypeRelation *const relation, Type *const source, Type *const target)
{
    relation->IsIdenticalTo(source, target);
}

void WideningPrimitive(TypeRelation *const relation, Type *const source, Type *const target)
{
    ES2PANDA_ASSERT(source->IsPrimitiveType() && target->IsPrimitiveType());

    WideningConverter(relation->GetChecker(), relation, target, source);
}

void WideningReference(TypeRelation *const relation, ObjectType *const source, ObjectType *const target)
{
    relation->IsSupertypeOf(target, source);
}

void WideningReference(TypeRelation *const relation, ArrayType *const source, ObjectType *const target)
{
    relation->IsSupertypeOf(target, source);
}

void WideningReference(TypeRelation *const relation, ArrayType *const source, ArrayType *const target)
{
    relation->IsSupertypeOf(target, source);
}

namespace {

bool IsAllowedNarrowingReferenceConversionObjectObject(TypeRelation *const relation, ObjectType *const source,
                                                       ObjectType *const target)
{
    // 1. S and T are class types, and either |S| <: |T| or |T| <: |S|.
    // NOTE: use type erased S and T
    relation->Result(false);
    if (relation->IsSupertypeOf(target, source) || relation->IsSupertypeOf(source, target)) {
        return true;
    }

    // 2. S and T are interface types.
    if (source->HasObjectFlag(ObjectFlags::INTERFACE) && target->HasObjectFlag(ObjectFlags::INTERFACE)) {
        return true;
    }

    // 3. S is a class type, T is an interface type, and S names class not marked as final.
    if (source->HasObjectFlag(ObjectFlags::CLASS) && target->HasObjectFlag(ObjectFlags::INTERFACE) &&
        !source->GetDeclNode()->HasAnyModifier(ir::ModifierFlags::FINAL)) {
        return true;
    }

    // 4. S is a class type, T is an interface type, and S names a class that is marked as final and that
    //    implements the interface named by T.
    if (source->HasObjectFlag(ObjectFlags::CLASS) && target->HasObjectFlag(ObjectFlags::INTERFACE) &&
        source->GetDeclNode()->HasAnyModifier(ir::ModifierFlags::FINAL) && relation->IsSupertypeOf(source, target)) {
        return true;
    }

    // 5. S is an interface type, T is a class type, and T names a class that implements the interface named by S.
    relation->Result(false);
    if (source->HasObjectFlag(ObjectFlags::INTERFACE) && target->HasObjectFlag(ObjectFlags::CLASS) &&
        relation->IsSupertypeOf(target, source)) {
        return true;
    }

    auto *const checker = relation->GetChecker();
    return relation->IsIdenticalTo(checker->GetNonConstantType(source), checker->GetNonConstantType(target));
}

bool IsAllowedNarrowingReferenceConversion(TypeRelation *const relation, Type *const source, Type *const target)
{
    ES2PANDA_ASSERT(source->HasTypeFlag(checker::TypeFlag::ARRAY_OR_OBJECT) &&
                    target->HasTypeFlag(checker::TypeFlag::ARRAY_OR_OBJECT | TypeFlag::TUPLE));

    // 11.1.6. Narrowing Reference Conversion
    // A narrowing reference conversion exists from reference type S to a reference type T if all of the following are
    // true:

    // - S is not a subtype of T
    relation->Result(false);
    if (relation->IsSupertypeOf(target, source)) {
        return false;
    }

    // - If there exists a parameterized type X that is a supertype of T, and a parameterized type Y that is a supertype
    //   of S, such that the erasures of X and Y are the same, then X and Y are not provably distinct
    // NOTE: implement

    // - One of the following cases applies:

    if (source->HasTypeFlag(TypeFlag::OBJECT) && target->HasTypeFlag(TypeFlag::OBJECT)) {
        if (IsAllowedNarrowingReferenceConversionObjectObject(relation, source->AsObjectType(),
                                                              target->AsObjectType())) {
            return true;
        }
    }

    if (source->HasTypeFlag(TypeFlag::OBJECT) && target->HasTypeFlag(TypeFlag::ARRAY)) {
        // 7. S is the class type Object of the interface type java.io.Serializable or Cloneable (the only interfaces
        //    implemented by arrays (link to class objects for arrays)), and T is an array type.
        // NOTE: implement
        return true;
    }

    if (source->HasTypeFlag(TypeFlag::OBJECT) && target->HasTypeFlag(TypeFlag::TUPLE)) {
        // 7. S is the class type Object of the interface type java.io.Serializable or Cloneable (the only interfaces
        //    implemented by arrays (link to class objects for arrays)), and T is an array type.
        // NOTE: implement
        return true;
    }

    if (source->HasTypeFlag(TypeFlag::ARRAY) && target->HasTypeFlag(TypeFlag::ARRAY)) {
        // 8. S is an array type SC[], that is, an array of components of type SC; T is an array type TC[], that is, an
        //    array of components of type TC; and a narrowing reference conversion exists from SC to TC.
        auto *sc = source->AsArrayType()->ElementType();
        auto *tc = target->AsArrayType()->ElementType();

        if (sc->IsObjectType() && tc->IsObjectType()) {
            relation->Result(false);
            NarrowingReference(relation, sc->AsObjectType(), tc->AsObjectType());
            if (relation->IsTrue()) {
                return true;
            }
        }
    }

    // 9. S is a type variable, and a narrowing reference conversion exists from the upper bound of S to T.
    // NOTE:: implement

    // 10. T is a type variable, and either a widening reference conversion or a narrowing reference conversion exists
    //     from S to the upper bound of T.
    // NOTE: implement

    // 11. S is an intersection type S1 & … & Sn, and for all i (1 ≤ i ≤ n), either a widening reference
    // conversion or a
    //     narrowing reference conversion exists from Si to T.
    // NOTE: implement

    // 12. T is an intersection type T1 & … & Tn, and for all i (1 ≤ i ≤ n), either a widening reference
    // conversion or a
    //     narrowing reference conversion exists from S to Ti.
    // NOTE: implement

    return false;
}

bool IsUncheckedNarrowingReferenceConversion([[maybe_unused]] TypeRelation *const relation,
                                             [[maybe_unused]] Type *const source, [[maybe_unused]] Type *const target)
{
    ES2PANDA_ASSERT(source->HasTypeFlag(checker::TypeFlag::ARRAY_OR_OBJECT) &&
                    target->HasTypeFlag(checker::TypeFlag::ARRAY_OR_OBJECT | TypeFlag::TUPLE));

    // The unchecked narrowing reference conversions are as follows:
    // - A narrowing reference conversion from a type S to a parameterized class or interface
    //   type T is unchecked, unless at least one of the following is true:
    //   - All of the type arguments of T are unbounded wildcard.
    //   - T <: S, and S has no subtype X other than T where the type arguments of X
    //     are not contained in the type arguments of T.
    // - A narrowing reference conversion from a type S to a type variable T is unchecked.
    // - A narrowing reference conversion from a type S to an intersection type T1 & … & Tn
    //     is unchecked if there exists a Ti (1 ≤ i ≤ n) such that S is not a subtype of Ti, and a
    //     narrowing reference conversion from S to Ti is unchecked.
    // NOTE: implement

    return false;
}

void NarrowingReferenceImpl(TypeRelation *const relation, Type *const source, Type *const target)
{
    ES2PANDA_ASSERT(target->HasTypeFlag(checker::TypeFlag::ARRAY_OR_OBJECT | TypeFlag::TUPLE));

    if (!IsAllowedNarrowingReferenceConversion(relation, source, target)) {
        Forbidden(relation);
        return;
    }

    if (!IsUncheckedNarrowingReferenceConversion(relation, source, target)) {
        relation->RemoveFlags(TypeRelationFlag::UNCHECKED_CAST);
    }

    relation->Result(true);
}
}  // namespace

void NarrowingReference(TypeRelation *const relation, ObjectType *const source, ObjectType *const target)
{
    NarrowingReferenceImpl(relation, source, target);
}

void NarrowingReference(TypeRelation *const relation, ArrayType *const source, ArrayType *const target)
{
    if (source->ElementType()->IsArrayType() && target->ElementType()->IsArrayType()) {
        NarrowingReference(relation, source->ElementType()->AsArrayType(), target->ElementType()->AsArrayType());
        return;
    }

    NarrowingReferenceImpl(relation, source, target);
}

void NarrowingReference(TypeRelation *const relation, ObjectType *const source, ArrayType *const target)
{
    if (target->ElementType()->IsArrayType()) {
        NarrowingReference(relation, source, target->ElementType()->AsArrayType());
        return;
    }

    NarrowingReferenceImpl(relation, source, target);
}

void NarrowingReference(TypeRelation *const relation, ObjectType *const source, TupleType *const target)
{
    NarrowingReferenceImpl(relation, source, target);
}

ObjectType *Boxing(TypeRelation *const relation, Type *const source)
{
    auto *const checker = relation->GetChecker();
    const BoxingConverter boxed(checker, relation, source);
    if (!relation->IsTrue()) {
        return nullptr;
    }
    auto *const boxedType = boxed.Result()->AsObjectType();
    return boxedType;
}

Type *Unboxing(TypeRelation *const relation, ObjectType *const source)
{
    auto *const checker = relation->GetChecker();
    const UnboxingConverter unboxed(checker, relation, source);
    if (!relation->IsTrue()) {
        return nullptr;
    }
    auto *const unboxedType = unboxed.Result();
    return unboxedType;
}

void UnboxingWideningPrimitive(TypeRelation *const relation, ObjectType *const source, Type *const target)
{
    auto *const unboxedSource = Unboxing(relation, source);
    if (!relation->IsTrue()) {
        return;
    }
    ES2PANDA_ASSERT(unboxedSource != nullptr);
    WideningPrimitive(relation, target, unboxedSource);
}

void NarrowingReferenceUnboxing(TypeRelation *const relation, ObjectType *const source, Type *const target)
{
    ES2PANDA_ASSERT(target->IsObjectType());
    auto *const targetObj = target->AsObjectType();
    NarrowingReference(relation, source, targetObj);
    if (!relation->IsTrue()) {
        return;
    }
    Unboxing(relation, targetObj);
}

void BoxingWideningReference(TypeRelation *const relation, Type *const source, ObjectType *const target)
{
    auto *const boxedSource = Boxing(relation, source);
    if (!relation->IsTrue()) {
        return;
    }
    ES2PANDA_ASSERT(boxedSource != nullptr);
    WideningReference(relation, boxedSource, target);
}

void String(TypeRelation *const relation, Type *const source)
{
    if (source->HasTypeFlag(TypeFlag::BYTE | TypeFlag::SHORT)) {
        auto *const tempInt = relation->GetChecker()->GetGlobalTypesHolder()->GlobalIntType();
        WideningPrimitive(relation, source, tempInt);
        Boxing(relation, tempInt);
        return;
    }

    if (source->HasTypeFlag(TypeFlag::BOOLEAN | TypeFlag::CHAR | TypeFlag::INT | TypeFlag::LONG | TypeFlag::FLOAT |
                            TypeFlag::DOUBLE)) {
        Boxing(relation, source);
        return;
    }

    ES2PANDA_ASSERT(source->HasTypeFlag(TypeFlag::OBJECT));
}

void Forbidden(TypeRelation *const relation)
{
    relation->Result(false);
}

}  // namespace ark::es2panda::checker::conversion
