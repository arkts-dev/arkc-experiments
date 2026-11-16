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

#include "checker/checker.h"
#include "checker/types/ets/arrayType.h"
#include "checker/types/ets/objectType.h"

namespace ark::es2panda::checker::conversion {
bool CanWidenPrimitive(const Type *source, const Type *target)
{
    // Character conversions have separate explicit-cast rules.
    constexpr auto TO_SHORT = TypeFlag::BYTE;
    constexpr auto TO_INT = TO_SHORT | TypeFlag::SHORT;
    constexpr auto TO_LONG = TO_INT | TypeFlag::INT;
    constexpr auto TO_FLOAT = TO_LONG | TypeFlag::LONG;
    constexpr auto TO_DOUBLE = TO_FLOAT | TypeFlag::FLOAT;
    switch (Checker::TypeKind(target)) {
        case TypeFlag::SHORT:
            return source->HasTypeFlag(TO_SHORT);
        case TypeFlag::INT:
            return source->HasTypeFlag(TO_INT);
        case TypeFlag::LONG:
            return source->HasTypeFlag(TO_LONG);
        case TypeFlag::FLOAT:
            return source->HasTypeFlag(TO_FLOAT);
        case TypeFlag::DOUBLE:
            return source->HasTypeFlag(TO_DOUBLE);
        default:
            return false;
    }
}

bool CanNarrowReference(TypeRelation *relation, Type *source, Type *target)
{
    ES2PANDA_ASSERT(source->HasTypeFlag(TypeFlag::ARRAY_OR_OBJECT) &&
                    target->HasTypeFlag(TypeFlag::ARRAY_OR_OBJECT | TypeFlag::TUPLE));

    if (target->IsArrayType()) {
        auto *targetElement = target->AsArrayType()->ElementType();
        if (targetElement->IsArrayType()) {
            if (source->IsObjectType()) {
                return CanNarrowReference(relation, source, targetElement);
            }
            auto *sourceElement = source->AsArrayType()->ElementType();
            if (sourceElement->IsArrayType()) {
                return CanNarrowReference(relation, sourceElement, targetElement);
            }
        }
    }

    // Upcasts are handled by the caller.
    if (relation->IsSupertypeOf(target, source)) {
        return false;
    }
    if (source->IsObjectType()) {
        if (!target->IsObjectType()) {
            return true;
        }
        auto *sourceObject = source->AsObjectType();
        auto *targetObject = target->AsObjectType();
        if (relation->IsSupertypeOf(source, target)) {
            return true;
        }
        if (targetObject->HasObjectFlag(ObjectFlags::INTERFACE) &&
            (sourceObject->HasObjectFlag(ObjectFlags::INTERFACE) ||
             (sourceObject->HasObjectFlag(ObjectFlags::CLASS) &&
              !sourceObject->GetDeclNode()->HasAnyModifier(ir::ModifierFlags::FINAL)))) {
            return true;
        }
        auto *checker = relation->GetChecker();
        return relation->IsIdenticalTo(checker->GetNonConstantType(source), checker->GetNonConstantType(target));
    }
    if (source->IsArrayType() && target->IsArrayType()) {
        auto *sourceElement = source->AsArrayType()->ElementType();
        auto *targetElement = target->AsArrayType()->ElementType();
        return sourceElement->IsObjectType() && targetElement->IsObjectType() &&
               CanNarrowReference(relation, sourceElement, targetElement);
    }
    return false;
}

}  // namespace ark::es2panda::checker::conversion
