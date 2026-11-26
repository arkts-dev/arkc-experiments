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

class Directory {
    static closed: int = 0;
    remaining: int = 2;

    static open(): Directory { return new Directory(); }
    read(): string { return this.remaining-- > 0 ? "entry" : ""; }
    close(): void { Directory.closed++; }
}

class Scanner {
    count: int = 0;

    scan(): void {
        try {
            const dir = Directory.open();
            if (!dir) return;
            try {
                while (true) {
                    const entry = dir.read();
                    if (entry.length === 0) break;
                    this.count++;
                }
            } finally {
                dir.close();
            }
        } catch (e) {}
    }
}

function main(): void {
    let scanner = new Scanner();
    scanner.scan();
    arktest.assertEQ(scanner.count, 2);
    arktest.assertEQ(Directory.closed, 1);
}
