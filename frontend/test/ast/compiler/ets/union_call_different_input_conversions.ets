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

enum Value { One = 1 }
class NumericInput { read(value: int): Object { return value; } }
class ObjectInput { read(value: Object): Object { return value; } }

// NumericInput requires enum-to-integer conversion. ObjectInput receives the
// enum object unchanged. A union call cannot choose between these conversions.
function variable(value: NumericInput | ObjectInput, input: Value): Object {
    return /* @@ variable */value.read(input);
}
function member(value: NumericInput | ObjectInput): Object {
    return /* @@ member */value.read(Value.One);
}

/* @@@ variable Error Semantic error ESE0244: The member must have the same type in every member of the union. */
/* @@@ member Error Semantic error ESE0244: The member must have the same type in every member of the union. */
