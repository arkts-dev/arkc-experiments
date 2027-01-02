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
@Retention("SOURCE")
@interface ClassAuthor {}

@Retention("SOURCE")
@interface Log { msg: string }

@Retention("SOURCE")
@interface Anno{}
 
const base = @ClassAuthor (x: number) => x * 2;

const multipleAnno = @ClassAuthor @Log("multiple") @Anno (x: number) => x + 1;

const withArg = @Log("msg") (x: number) => x + 2;

const nested1 = @Log("outer") (x: number) => {
    const inner = @Anno (y: number) => y * 2;
    return inner(x) + 1;
};
const nested2 = @Log("nested") ((x: number) => {
    const inner = @Anno (y: number) => y * x;
    return inner(x);
});

const deeplyNested = @ClassAuthor() @Anno @Log("level 0") (x: number) => {
    const level1 = @ClassAuthor @Anno @Log("level 1") (y: number) => {
        const level2 = @ClassAuthor() @Anno() @Log("level 2") (z: number) => z * 2;
        return level2(y) + 1;
    };
    return level1(x);
};

@ClassAuthor (x: number) => x * 2;

function foo(a:()=>number){}
 
function main(){
    foo(@Log("arg") ()=>1)
}

class A { name = "Bob" }
let a = new A();
let show = @Anno(this: A): string => {
    return "Hi," + this.name;
}

let show2 = @Anno()(this: A): string => {
    return "Hello," + this.name;
}
