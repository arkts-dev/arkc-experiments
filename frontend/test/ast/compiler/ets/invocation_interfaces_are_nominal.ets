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

// A named invoke protocol is not a structural arrow or another protocol.
import { Function0, Function1 } from "arkruntime";
function fixed(value: Function1<Any, Any>): Function0<Any> {
    return value;
}
function arrow(value: Function1<Any, Any>): (...args: Any[]) => Any {
    return value;
}
function nominal(value: (...args: Any[]) => Any): Function1<Any, Any> {
    return value;
}

/* @@? 19:12 Error Semantic error ESE0091: Type 'Function1<Any,Any>' is not compatible with the enclosing method's return type 'Function0<Any>' */
/* @@? 22:12 Error Semantic error ESE0091: Type 'Function1<Any,Any>' is not compatible with the enclosing method's return type '((...p1: Array<Any>) => Any)' */
/* @@? 25:12 Error Semantic error ESE0091: Type '((...p1: Array<Any>) => Any)' is not compatible with the enclosing method's return type 'Function1<Any,Any>' */
