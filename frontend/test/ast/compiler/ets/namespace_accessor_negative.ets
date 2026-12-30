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

namespace NS {
    native get nativeNoType()

    native get nativeWithBody(): number { return 1 }

    get noBodyGetter(): number 

    set setterWithReturnType(x: number): void {}

    get getterWithParam(x: number): number { return x }
}

/* @@? 17:16 Error Semantic error ESE0018: This declaration requires an explicit return type. */
/* @@? 19:41 Error Semantic error ESE0083: A native or abstract method cannot have a body. */
/* @@? 21:9 Error Semantic error ESE0017: A concrete function or method requires a body. */
/* @@? 23:5 Error Syntax error ESY0241: A setter cannot declare a return type, even 'void'. */
/* @@? 25:5 Error Syntax error ESY0058: A getter cannot declare parameters. */
