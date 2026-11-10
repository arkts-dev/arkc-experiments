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

import { Orientation } from "./policy"

export enum GridDirection {
    Row,
    RowReverse,
    Column,
    ColumnReverse,
}

export function isReverseGridDirection(direction: GridDirection, rtl: boolean = false): boolean {
    switch (direction) {
        case GridDirection.Row:
            return rtl
        case GridDirection.RowReverse:
            return !rtl
        case GridDirection.Column:
            return false
        case GridDirection.ColumnReverse:
            return true
        default:
            return false
    }
}

export function isVerticalGridDirection(direction: GridDirection): boolean {
    switch (direction) {
        case GridDirection.Row:
        case GridDirection.RowReverse:
            return true
        case GridDirection.Column:
        case GridDirection.ColumnReverse:
            return false
        default:
            return true
    }
}

export function orientationFromGridDirection(direction: GridDirection): Orientation {
    switch (direction) {
        case GridDirection.Row:
        case GridDirection.RowReverse:
            return Orientation.Vertical
        case GridDirection.Column:
        case GridDirection.ColumnReverse:
            return Orientation.Horizontal
        default:
            return Orientation.Vertical
    }
}
