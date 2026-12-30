/*
 * Copyright (c) 2025 Huawei Device Co., Ltd.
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

interface PersonInfoInterface{
    age:number
    salary:number
}

class PersonInfoClass{
    age:number
    salary:number
}

function main(){
    let map:Map<string, PersonInfoInterface> = {
        "john":{age:25, salary:10},
        "Mary":{age:21, salary:20}
    };

    let map2:Map<string, PersonInfoClass> = {
        "john":{age:25, salary:10},
        "Mary":{age:21, salary:20}
    };

    let person1:PersonInfoInterface = {age:15, salary:20};
    let person2:PersonInfoInterface = {age:15, salary:20};

    let map3:Map<string, PersonInfoInterface> = {
        "john":person1,
        "Mary":person2
    };

    let errormap:Map<string, PersonInfoInterface> = {
        "john":{age:/* @@ label */"10", salary:10},
        "Mary":{age:21, salary:/* @@ label1 */"100"}
    };

    let errormap2:Map<string, PersonInfoInterface> = {
        "john":/* @@ label2 */{/* @@ label3 */agee:10, salary:10},
        "Mary":{age:21, salary:10, /* @@ label4 */other:10}
    };

    let stringarraymap:Map<string, FixedArray<string>> = {
        "john":["10"],
        "Mary":["20", "30"]
    };
}
/* @@@ label Error Semantic error ESE0319: Type 'String' is not assignable to type 'Double' for property 'age'. */
/* @@@ label1 Error Semantic error ESE0319: Type 'String' is not assignable to type 'Double' for property 'salary'. */
/* @@@ label2 Error Semantic error ESE0400: The object literal is missing required property 'age' of 'PersonInfoInterface'. */
/* @@@ label3 Error Semantic error ESE0065: Type 'PersonInfoInterface' has no property named 'agee'. */
/* @@@ label4 Error Semantic error ESE0065: Type 'PersonInfoInterface' has no property named 'other'. */
