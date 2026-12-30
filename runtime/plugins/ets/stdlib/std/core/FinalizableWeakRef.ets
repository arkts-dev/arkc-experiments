/*
 * Copyright (c) 2024-2026 Huawei Device Co., Ltd.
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

module std.core part

/**
 * Internal weak reference for native finalizers, including external ArrayBuffers.
 * The VM allocates finalization nodes and initializes the referent and callback directly.
 * The callback must not require a managed scope.
 * A weak reference does not prevent its referent from being reclaimed by the GC.
 */
final class FinalizableWeakRef<T extends Object> extends BaseWeakRef<T> {
    /**
     * Constructs a weak reference referring to the given target object.
     *
     * @param target - target object for weak reference
     */
    public constructor(target: T) {
        super(target);
    }

    // The native list uses nullptr for absent links (ArkTS undefined).
    private prevRef: FinalizableWeakRef<T> | undefined = undefined;
    private nextRef: FinalizableWeakRef<T> | undefined = undefined;
    private finalizerPtr: long;
    private finalizerArgPtr: long;
}
