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

// Distinct declarations keep the dispatcher on its per-alternative path.
class Variant0 { read(): int { return 0; } }
class Variant1 { read(): int { return 1; } }
class Variant2 { read(): int { return 2; } }
class Variant3 { read(): int { return 3; } }
class Variant4 { read(): int { return 4; } }
class Variant5 { read(): int { return 5; } }
class Variant6 { read(): int { return 6; } }
class Variant7 { read(): int { return 7; } }
class Variant8 { read(): int { return 8; } }
class Variant9 { read(): int { return 9; } }
class Variant10 { read(): int { return 10; } }
class Variant11 { read(): int { return 11; } }
class Variant12 { read(): int { return 12; } }
class Variant13 { read(): int { return 13; } }
class Variant14 { read(): int { return 14; } }
class Variant15 { read(): int { return 15; } }
class Variant16 { read(): int { return 16; } }
class Variant17 { read(): int { return 17; } }
class Variant18 { read(): int { return 18; } }
class Variant19 { read(): int { return 19; } }
class Variant20 { read(): int { return 20; } }
class Variant21 { read(): int { return 21; } }
class Variant22 { read(): int { return 22; } }
class Variant23 { read(): int { return 23; } }
class Variant24 { read(): int { return 24; } }
class Variant25 { read(): int { return 25; } }
class Variant26 { read(): int { return 26; } }
class Variant27 { read(): int { return 27; } }
class Variant28 { read(): int { return 28; } }
class Variant29 { read(): int { return 29; } }
class Variant30 { read(): int { return 30; } }
class Variant31 { read(): int { return 31; } }
function selected(value: Variant0 | Variant1 | Variant2 | Variant3 | Variant4 | Variant5 | Variant6 | Variant7
    | Variant8 | Variant9 | Variant10 | Variant11 | Variant12 | Variant13 | Variant14 | Variant15
    | Variant16 | Variant17 | Variant18 | Variant19 | Variant20 | Variant21 | Variant22 | Variant23
    | Variant24 | Variant25 | Variant26 | Variant27 | Variant28 | Variant29 | Variant30 | Variant31): int {
    return value.read();
}
function main() {
    arktest.assertEQ(selected(new Variant0()), 0);
    arktest.assertEQ(selected(new Variant16()), 16);
    arktest.assertEQ(selected(new Variant31()), 31);
}
