/*
 * Copyright (c) 2026 Huawei Device Co., Ltd.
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

import module std.annotations

class Ordinary {}
@Ordinary @interface WrongKind {}

namespace A { export @interface Tag {} }
@A.Tag @interface UserMeta {}

@std.annotations.Target([AnnotationTargets.CLASS])
@interface OnClass {}
@OnClass function f() {}

@Retention("SOURCE")
@interface SkipVarianceCheckDontUseItWillBeRemoved {}
class Box<out T> {
    consume(value: @SkipVarianceCheckDontUseItWillBeRemoved T) {}
}

@Retention("SOURCE") @Retention("SOURCE")
@interface Duplicate {}

/* @@? 19:2 Error Semantic error ESE0067: 'Ordinary' is not an annotation. */
/* @@? 22:2 Error Semantic error ESE0006: Only standard annotations can be applied to an annotation declaration. */
/* @@? 26:2 Error Semantic error ESE495032: Annotation 'OnClass' cannot be applied to 'FUNCTION'. Allowed targets are CLASS. */
/* @@? 31:61 Error Semantic error ESE0333: Type parameter 'T' is declared 'out' but occurs in an 'in' position. */
/* @@? 34:23 Error Semantic error ESE0041: Annotation 'Retention' is already present here. */
