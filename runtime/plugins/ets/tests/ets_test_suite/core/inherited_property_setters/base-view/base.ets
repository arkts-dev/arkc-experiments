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

// The derived interfaces were compiled against the getters. At runtime the
// base interfaces also expose setters accepting undefined.
export declare interface Base<T> { readonly item?: T; }
export declare interface OptionalStorageSetting { readonly enabled?: boolean; }
export declare function write<T>(receiver: Base<T>, value: T | undefined): void;
