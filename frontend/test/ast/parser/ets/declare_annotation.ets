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

@interface ClassAuthor {
    au`horName: string
}

class A{
    @ClassAuthor
    foo1(){}

    @ClassAuthor("11")
    foo2(){}

    @ClassAuthor({authorName: "22"})
    foo3()


/* @@? 17:5 Error Syntax error ESY1111: Missing type annotation for 'au'. */
/* @@? 17:7 Error Syntax error ESY0224: Expected an identifier, got '`'. */
/* @@? 21:6 Error Semantic error ESE0044: Missing required annotation field 'au'. */
/* @@? 21:6 Error Semantic error ESE0044: Missing required annotation field 'horName'. */
/* @@? 24:6 Error Semantic error ESE0043: Annotation 'ClassAuthor' requires values for multiple fields. */
/* @@? 27:6 Error Semantic error ESE0044: Missing required annotation field 'au'. */
/* @@? 27:6 Error Semantic error ESE0044: Missing required annotation field 'horName'. */
/* @@? 27:19 Error Semantic error ESE0045: Field 'authorName' is not declared in annotation 'ClassAuthor'. */
/* @@? 28:9 Error Semantic error ESE0017: A concrete function or method requires a body. */
/* @@? 41:1 Error Syntax error ESY0230: Expected '}', got 'end of file'. */
