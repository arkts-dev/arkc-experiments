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
import { RepeatRange } from 'arkui.incremental.runtime'
import { ComponentNode } from '../components/component'
import { ComponentType } from "../components/types"
import { LazyItemsContainer } from "./LazyItems"
import { ItemsDataSource } from "./ItemsDataSource"

/**
 * Sequentially produces unique {@link item}'s.
 *
 * An {@link item} accepts a sequential index as an argument.
 *
 * @param count the number of {@link item}'s to produce, 0 by default
 * @param item an item to produce
 *
 * @see ItemsWithKey
 * @see ItemsByArray
 */
@memo()
export function Items(
    count: long,
    @memo()
    item: (index: long) => void
): void {
    ItemsImpl(createIndexDataSource(count), item)
}

/**
 * Sequentially produces unique {@link item}'s using the {@link key} callback.
 */
@memo()
export function ItemsWithKey(
    count: long,
    key: (index: long) => number,
    @memo()
    item: (index: long) => void
): void {
    ItemsImpl(createIndexDataSourceWithKey(count, key), item)
}

/**
 * Sequentially produces unique {@link item}'s by iterating the {@link array}.
 */
@memo()
export function ItemsByArray<ItemsData>(
    array: readonly ItemsData[],
    key: (dataElement: ItemsData) => number,
    @memo()
    item: (element: ItemsData) => void
): void {
    const ds: ItemsDataSource<ItemsData> = new ArrayDataSource<ItemsData>(array, key)
    ItemsImpl(ds, item)
}

/**
 * Sequentially produces unique {@link item}'s by iterating the {@link dataSource}.
 */
@memo()
export function ItemsByDataSource<ItemsData>(
    dataSource: ItemsDataSource<ItemsData>,
    @memo()
    item: (dataElement: ItemsData) => void
): void {
    ItemsImpl(dataSource, item)
}

@memo()
function createIndexDataSource(count: long): ItemsDataSource<long> {
    return new IndexDataSource(count)
}

@memo()
function createIndexDataSourceWithKey(count: long, keyFn: (index: long) => number): ItemsDataSource<long> {
    return new IndexDataSourceWithKey(count, keyFn)
}

@memo()
function ItemsImpl<ItemsData>(
    dataSource: ItemsDataSource<ItemsData>,
    @memo()
    item: (dataElement: ItemsData) => void
): void {
    if (dataSource.count <= 0) {
        return
    }
    const node = ComponentNode.byContext('ItemsImpl')
    if (node.isKind(ComponentType.LazyNode)) {
        LazyItemsContainer(dataSource, item)
    }
    else {
        RepeatRange(
            0, dataSource.count.toInt(),
            (index: int): ItemsData => dataSource.get(index.toLong()),
            (element: ItemsData, index: int): int => dataSource.key(element).toInt(),
            (element: ItemsData, index: int): void => item(element)
        )
    }
}

class IndexDataSource implements ItemsDataSource<long> {
    readonly count: long
    constructor(count: long) {
        this.count = count
    }
    get(index: long): long {
        return index
    }
    key(dataElement: long): number {
        return dataElement.toDouble()
    }
}

class IndexDataSourceWithKey implements ItemsDataSource<long> {
    readonly count: long
    private readonly keyFn: (index: long) => number
    constructor(count: long, keyFn: (index: long) => number) {
        this.count = count
        this.keyFn = keyFn
    }
    get(index: long): long {
        return index
    }
    key(dataElement: long): number {
        return this.keyFn(dataElement)
    }
}

class ArrayDataSource<ItemsData> implements ItemsDataSource<ItemsData> {
    readonly count: long
    private readonly array: readonly ItemsData[]
    private readonly keyFn: (dataElement: ItemsData) => number
    constructor(array: readonly ItemsData[], keyFn: (dataElement: ItemsData) => number) {
        this.array = array
        this.keyFn = keyFn
        this.count = array.length
    }
    get(index: long): ItemsData {
        return this.array[index.toInt()]
    }
    key(dataElement: ItemsData): number {
        return this.keyFn(dataElement)
    }
}
