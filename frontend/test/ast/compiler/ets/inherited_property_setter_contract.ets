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

class Item {}
interface Base { item?: Item; }
interface Derived extends Base { /* @@ item */item: Item; }
interface Generic<T> { entry: T; }
interface Narrow extends Generic<Item | undefined> { /* @@ generic */entry: Item; }
interface Same extends Generic<Item> { entry: Item; }
interface Readable { readonly item?: Item; }
interface Present extends Readable { readonly item: Item; }
interface Style { onClick?: (event: Item) => void; }
interface ButtonStyle extends Style { /* @@ handler */onClick?: () => void; }

/* @@@ item Error Semantic error ESE0319: Type 'Item|undefined' is not compatible with type 'Item' at property 'item' */
/* @@@ generic Error Semantic error ESE0319: Type 'Item|undefined' is not compatible with type 'Item' at property 'entry' */
/* @@@ handler Error Semantic error ESE0319: Type '(((p1: Item) => undefined))|undefined' is not compatible with type '((() => undefined))|undefined' at property 'onClick' */
/* @@? 17:18 Warning Warning W1030304: Optional properties can hide missing implementations. Declare accessors explicitly. */
/* @@? 22:31 Warning Warning W1030304: Optional properties can hide missing implementations. Declare accessors explicitly. */
/* @@? 24:19 Warning Warning W1030304: Optional properties can hide missing implementations. Declare accessors explicitly. */
/* @@? 25:55 Warning Warning W1030304: Optional properties can hide missing implementations. Declare accessors explicitly. */
