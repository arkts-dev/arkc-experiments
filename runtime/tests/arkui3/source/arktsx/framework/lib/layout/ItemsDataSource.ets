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

/**
 * An interface for an ordered sequence of data elements.
 */
export interface ItemsDataSource<ItemsData> {
    /**
     * Total data elements count in the sequence.
     */
    readonly count: long

    /**
     * Returns a data element at the {@link index} in the sequence.
     */
    get(index: long): ItemsData

    /**
     * Returns a unique key for the {@link dataElement}.
     *
     * Note, that all the data elements emitted by this data source
     * must have unique keys.
     */
    key(dataElement: ItemsData): number
}

/**
 * A data element with a key.
 */
export interface ItemsDataElement {
    key(): number
}