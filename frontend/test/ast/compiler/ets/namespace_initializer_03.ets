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
    static {
        /* @@ label1 */throw new Error();

        try {/* @@ label2 */throw new Error()}
        finally {/* @@ label3 */throw new Error()}

        try {throw new Error()}
        catch(e) {/* @@ label4 */throw new Error()}
    }
}

/* @@@ label1 Error Semantic error ESE293855: A throw in a namespace initializer must be caught. */
/* @@@ label2 Error Semantic error ESE293855: A throw in a namespace initializer must be caught. */
/* @@@ label3 Error Semantic error ESE293855: A throw in a namespace initializer must be caught. */
/* @@@ label4 Error Semantic error ESE293855: A throw in a namespace initializer must be caught. */