/*
 * Copyright (c) 2022-2026 Huawei Device Co., Ltd.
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

import { createHash } from 'node:crypto';

/**
 * The streaming SHA-1 id builder the memo transformer uses for positional ids.
 * The same type lives in `@koalaui/common` together with a portable SHA-1.
 * This copy keeps the same byte order (the Int32Array view is little-endian on
 * every supported host) and avoids that dependency.
 */
export class UniqueId {
    private readonly hash = createHash('sha1');

    public addString(data: string): UniqueId {
        this.hash.update(data, 'utf8');
        return this;
    }

    public addI32(data: number): UniqueId {
        const buffer = Buffer.alloc(4);
        buffer.writeInt32LE(data);
        this.hash.update(buffer);
        return this;
    }

    public compute(): string {
        return this.hash.digest('hex');
    }
}
