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

export interface ExportPartialContract {
    value: string;
    count: int;
}

export let exportPartialCalls: int = 0;

export class ExportPartialStorage implements ExportPartialContract {
    backingValue: string = "";
    backingCount: int = 0;
    get value(): string { exportPartialCalls += 1; return this.backingValue; }
    set value(value: string) { exportPartialCalls += 1; this.backingValue = value; }
    get count(): int { exportPartialCalls += 1; return this.backingCount; }
    set count(value: int) { exportPartialCalls += 1; this.backingCount = value; }
}
