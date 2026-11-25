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

class GenericBase { f<T extends Object>(x: T): int { return 11; } }
class OrdinaryChild extends GenericBase {
    f(x: Object): int { return 22; }
}

class OrdinaryBase { f(x: Object): int { return 11; } }
class GenericChild extends OrdinaryBase {
    f<T extends Object>(x: T): int { return 22; }
}

interface GenericDefault { f<T extends Object>(x: T): int { return 11; } }
class OrdinaryImplementation implements GenericDefault {
    f(x: Object): int { return 22; }
}

interface OrdinaryDefault { f(x: Object): int { return 11; } }
class GenericImplementation implements OrdinaryDefault {
    f<T extends Object>(x: T): int { return 22; }
}

interface Marker {}
class Token implements Marker {}
class VarianceBase { f<T extends Marker>(x: T): Object { return new Error(); } }
class VarianceChild extends VarianceBase {
    f(x: Object): Token { return new Token(); }
}

/* @@? 18:6 Error Semantic error ESE293850: Method 'f' in 'OrdinaryChild' conflicts with an inherited method at runtime. */
/* @@? 23:6 Error Semantic error ESE293850: Method 'f' in 'GenericChild' conflicts with an inherited method at runtime. */
/* @@? 28:6 Error Semantic error ESE293850: Method 'f' in 'OrdinaryImplementation' conflicts with an inherited method at runtime. */
/* @@? 33:6 Error Semantic error ESE293850: Method 'f' in 'GenericImplementation' conflicts with an inherited method at runtime. */
/* @@? 40:6 Error Semantic error ESE293850: Method 'f' in 'VarianceChild' conflicts with an inherited method at runtime. */

class GenericArityBase { f<T>(x: T): int { return 11; } }
class GenericArityChild extends GenericArityBase {
    f<T, U>(x: T): int { return 22; }
}

/* @@? 51:6 Error Semantic error ESE293850: Method 'f' in 'GenericArityChild' conflicts with an inherited method at runtime. */
