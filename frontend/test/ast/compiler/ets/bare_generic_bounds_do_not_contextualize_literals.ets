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

class Message { text: string = ""; }

function keep<T extends float>(value: T): T { return value; }
function makeObject<T extends Message>(x: T): T { return x; }
function makeArray<T extends float[]>(x: T): T { return x; }
function makeTuple<T extends [float, float]>(x: T): T { return x; }
function makeLambda<T extends (x: string) => int>(f: T): T { return f; }

const n = /* @@ numeric */keep(16777217);
const obj = /* @@ object */makeObject(/* @@ composite */{ text: "ok" });
const array = /* @@ array */makeArray([1, 2]);
const tuple = /* @@ tuple */makeTuple([1, 2]);
const lambda = /* @@ lambda */makeLambda(x => x.length);

/* @@@ numeric Error Semantic error ESE0127: No matching call signature for keep(Int) */
/* @@@ numeric Error Semantic error ESE0228: Type argument 'Int' should be a subtype of 'Float' constraint */
/* @@@ object Error Semantic error ESE0127: No matching call signature for makeObject(...) */
/* @@@ composite Error Semantic error ESE0062: need to specify target type for class composite */
/* @@@ array Error Semantic error ESE0127: No matching call signature for makeArray(Array<Int>) */
/* @@@ array Error Semantic error ESE0228: Type argument 'Array<Int>' should be a subtype of 'Array<Float>' constraint */
/* @@@ tuple Error Semantic error ESE0127: No matching call signature for makeTuple(Array<Int>) */
/* @@@ tuple Error Semantic error ESE0228: Type argument 'Array<Int>' should be a subtype of '[Float, Float]' constraint */
/* @@@ lambda Error Semantic error ESE0127: No matching call signature for makeLambda(...) */
/* @@@ lambda Error Semantic error ESE8745: Type parameter 'T' can not be inferred for the call to 'makeLambda'. Specify the type argument explicitly. */
