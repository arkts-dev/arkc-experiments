/*
 * Copyright (c) 2024-2025 Huawei Device Co., Ltd.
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

function foo()
{
    class LocalClass
    {
        protected method() : void;
    }
}


/* @@? 18:5 Error Syntax error ESY0040: Class declarations are not allowed here. */
/* @@? 20:9 Error Syntax error ESY0030: Access modifiers are not allowed on local classes, local interfaces or their members. */