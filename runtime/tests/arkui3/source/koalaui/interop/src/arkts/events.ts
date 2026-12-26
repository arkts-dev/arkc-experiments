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

import { DeserializerBase } from './DeserializerBase';
import { InteropNativeModule } from './InteropNativeModule';
import { ResourceHolder } from './ResourceManager';
import { KSerializerBuffer } from './InteropTypes';
import { wrapSystemCallback } from './callback';
import { KBuffer } from './NativeBuffer';

const API_KIND_MAX = 100;
const apiEventHandlers = new Array<EventHandler | undefined>(API_KIND_MAX, () => undefined);
export type EventHandler = (deserializer: DeserializerBase) => void;
export function registerApiEventHandler(apiKind: int, handler: EventHandler): void {
    if (apiKind < 0 || apiKind > API_KIND_MAX) {
        throw new Error(`Maximum api kind is ${API_KIND_MAX}, received ${apiKind}`);
    }
    // @SuppressWarnings("constant-condition")
    if (apiEventHandlers[apiKind] !== undefined && apiEventHandlers[apiKind] !== null) {
        throw new Error(`Callback caller for api kind ${apiKind} already was set`);
    }
    apiEventHandlers[apiKind] = handler;
}
export function handleApiEvent(apiKind: int, deserializer: DeserializerBase): void {
    if (apiKind < 0 || apiKind > API_KIND_MAX) {
        throw new Error(`Maximum api kind is ${API_KIND_MAX}, received ${apiKind}`);
    }
    if (apiEventHandlers[apiKind] === undefined) {
        throw new Error(`Callback caller for api kind ${apiKind} was not set`);
    }
    apiEventHandlers[apiKind]!(deserializer);
}
export function wrapSystemApiHandlerCallback(): void {
    wrapSystemCallback(1, (buffer: KSerializerBuffer, len: int) => {
        const deserializer = new DeserializerBase(buffer, len);
        const apiKind = deserializer.readInt32();
        handleApiEvent(apiKind, deserializer);
        return 0;
    });
}
export function checkEvents(): void {
    while (checkSingleEvent()) {}
}

enum CallbackEventKind {
    Event_CallCallback = 0,
    Event_HoldManagedResource = 1,
    Event_ReleaseManagedResource = 2,
}

const bufferSize = 8 * 1024;
const buffer = new KBuffer(bufferSize);
const deserializer = new DeserializerBase(buffer.buffer, bufferSize);
function checkSingleEvent(): boolean {
    deserializer.resetCurrentPosition();
    let result: int = InteropNativeModule._CheckCallbackEvent(buffer.buffer, bufferSize);
    if (result === 0) {
        return false;
    }

    const eventKind = CallbackEventKind.fromValue(deserializer.readInt32());
    switch (eventKind) {
        case CallbackEventKind.Event_CallCallback: {
            const apiKind = deserializer.readInt32();
            handleApiEvent(apiKind, deserializer);
            return true;
        }
        case CallbackEventKind.Event_HoldManagedResource: {
            const resourceId = deserializer.readInt32();
            ResourceHolder.instance().hold(resourceId);
            return true;
        }
        case CallbackEventKind.Event_ReleaseManagedResource: {
            const resourceId = deserializer.readInt32();
            ResourceHolder.instance().release(resourceId);
            return true;
        }
        default: {
            throw new Error(`Unknown callback event kind ${eventKind}`);
        }
    }
}
