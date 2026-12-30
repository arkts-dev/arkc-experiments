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

function collide(f: (x: FixedArray<int>) => int): int { return 1; }
function collide(f: (...x: FixedArray<int>) => int): int { return 2; }

function pair(f: (x: int, y: int) => int): int { return 1; }
function pair(f: (...xs: [int, int]) => int): int { return 2; }

function large(f: (p0: int, p1: int, p2: int, p3: int, p4: int, p5: int, p6: int, p7: int, p8: int, p9: int, p10: int, p11: int, p12: int, p13: int, p14: int, p15: int) => int): int { return 1; }
function large(f: (p0: int, p1: int, p2: int, p3: int, p4: int, p5: int, p6: int, p7: int, p8: int, p9: int, p10: int, p11: int, p12: int, p13: int, p14: int, p15: int, p16: int) => int): int { return 2; }

/* @@? 17:1 Error Semantic error ESE0131: Another overload of 'collide' has the same runtime parameter types. */
/* @@? 20:1 Error Semantic error ESE0131: Another overload of 'pair' has the same runtime parameter types. */
/* @@? 23:1 Error Semantic error ESE0131: Another overload of 'large' has the same runtime parameter types. */
