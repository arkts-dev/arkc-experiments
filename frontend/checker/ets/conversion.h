/*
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

#ifndef ES2PANDA_COMPILER_CHECKER_CONVERSION_H
#define ES2PANDA_COMPILER_CHECKER_CONVERSION_H

#include "checker/types/type.h"
#include "checker/types/typeRelation.h"

namespace ark::es2panda::checker::conversion {
void Identity(TypeRelation *relation, Type *source, Type *target);

void WideningPrimitive(TypeRelation *relation, Type *source, Type *target);

void WideningReference(TypeRelation *relation, ObjectType *source, ObjectType *target);
void WideningReference(TypeRelation *relation, ArrayType *source, ObjectType *target);
void WideningReference(TypeRelation *relation, ArrayType *source, ArrayType *target);

void NarrowingReference(TypeRelation *relation, ObjectType *source, ObjectType *target);
void NarrowingReference(TypeRelation *relation, ObjectType *source, ArrayType *target);
void NarrowingReference(TypeRelation *relation, ArrayType *source, ArrayType *target);
void NarrowingReference(TypeRelation *relation, ObjectType *source, TupleType *target);

ObjectType *Boxing(TypeRelation *relation, Type *source);
Type *Unboxing(TypeRelation *relation, ObjectType *source);

void UnboxingWideningPrimitive(TypeRelation *relation, ObjectType *source, Type *target);
void NarrowingReferenceUnboxing(TypeRelation *relation, ObjectType *source, Type *target);
void BoxingWideningReference(TypeRelation *relation, Type *source, ObjectType *target);

void String(TypeRelation *relation, Type *source);
void Forbidden(TypeRelation *relation);
}  // namespace ark::es2panda::checker::conversion

#endif
