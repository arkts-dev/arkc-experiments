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

import { memo } from 'arkui.incremental.runtime.annotations'
import { MutableState, rememberMutableState } from "arkui.incremental.runtime"
import { AmbientContext } from "../window/application"
import { PersistentStorage } from "./storage"

/**
 * Get the persistent storage instance from the ambient application context.
 * This function can be used within memo components to access persistent storage.
 */
@memo
export function Settings(): PersistentStorage {
    return AmbientContext().getPersistentStorage()
}

/**
 * Create a reactive persistent state tied to a key in the ambient persistent storage.
 * Changes to the returned state will be automatically persisted.
 *
 * @param key - Storage key
 * @param defaultValue - Default value if key doesn't exist
 * @returns MutableState<T> that can be used like rememberMutableState
 */
@memo
export function rememberPersistentState<T>(key: string, defaultValue: T): MutableState<T> {
    const storage = Settings()
    // Get existing state or create new one
    const state = storage.getState(key, defaultValue)
    return state
}