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

// Mask removal and isFunction map building for QR code decoder.

import { getAlignmentPatternPositions } from "../shared/qrcode-shared"
import { QrDecodeError } from "./qrcode-decoder-error"

// Build a map of which cells are function modules (not data).
// This mirrors the encoder's function pattern drawing logic.
export function buildIsFunctionMap(size: int, version: int): boolean[][] {
    let isFunc: boolean[][] = [];
    let row: boolean[] = [];
    for (let i = 0; i < size; i++)
        row.push(false);
    for (let i = 0; i < size; i++)
        isFunc.push(row.slice());

    // Timing patterns
    for (let i = 0; i < size; i++) {
        setFunc(isFunc, 6, i);
        setFunc(isFunc, i, 6);
    }

    // Finder patterns (3 corners)
    drawFinderFunc(isFunc, 3, 3, size);
    drawFinderFunc(isFunc, size - 4, 3, size);
    drawFinderFunc(isFunc, 3, size - 4, size);

    // Alignment patterns
    const alignPos: int[] = getAlignmentPatternPositions(version);
    const numAlign: int = alignPos.length;
    for (let i = 0; i < numAlign; i++) {
        for (let j = 0; j < numAlign; j++) {
            if (!(i == 0 && j == 0 || i == 0 && j == numAlign - 1 || i == numAlign - 1 && j == 0))
                drawAlignmentFunc(isFunc, alignPos[i], alignPos[j]);
        }
    }

    // Format info areas (15 bits around top-left, and split copy)
    // Horizontal format bits: row 8, columns 0-8 and size-8 to size-1
    for (let i = 0; i <= 8; i++)
        setFunc(isFunc, i, 8);
    for (let i = 0; i < 8; i++)
        setFunc(isFunc, size - 1 - i, 8);

    // Vertical format bits: column 8, rows 0-8 and size-8 to size-1
    for (let i = 0; i <= 8; i++)
        setFunc(isFunc, 8, i);
    for (let i = 0; i < 8; i++)
        setFunc(isFunc, 8, size - 8 + i);

    // Dark module at (8, size-8)
    setFunc(isFunc, 8, size - 8);

    // Version info areas (for version 7+)
    if (version >= 7) {
        // Bottom-left version block: 6x3 near bottom-left
        for (let i = 0; i < 6; i++)
            for (let j = 0; j < 3; j++)
                setFunc(isFunc, i, size - 11 + j);
        // Top-right version block: 3x6 near top-right
        for (let i = 0; i < 6; i++)
            for (let j = 0; j < 3; j++)
                setFunc(isFunc, size - 11 + j, i);
    }

    return isFunc;
}

function setFunc(isFunc: boolean[][], x: int, y: int): void {
    if (0 <= x && x < isFunc[0].length && 0 <= y && y < isFunc.length)
        isFunc[y][x] = true;
}

function drawFinderFunc(isFunc: boolean[][], cx: int, cy: int, size: int): void {
    for (let dy = -4; dy <= 4; dy++) {
        for (let dx = -4; dx <= 4; dx++) {
            const xx: int = cx + dx;
            const yy: int = cy + dy;
            setFunc(isFunc, xx, yy);
        }
    }
}

function drawAlignmentFunc(isFunc: boolean[][], cx: int, cy: int): void {
    for (let dy = -2; dy <= 2; dy++)
        for (let dx = -2; dx <= 2; dx++)
            setFunc(isFunc, cx + dx, cy + dy);
}

// Apply inverse mask: XOR data modules with the mask function.
// Since mask is applied via XOR, applying it again undoes it.
export function unmaskGrid(grid: boolean[][], maskPattern: int, isFunction: boolean[][]): void {
    if (maskPattern < 0 || maskPattern > 7)
        throw new QrDecodeError("unmask", "Invalid mask pattern: " + maskPattern.toString());
    const size: int = grid.length;
    for (let y = 0; y < size; y++) {
        for (let x = 0; x < size; x++) {
            if (!isFunction[y][x]) {
                let invert: boolean;
                switch (maskPattern) {
                    case 0: invert = (x + y) % 2 == 0; break;
                    case 1: invert = y % 2 == 0; break;
                    case 2: invert = x % 3 == 0; break;
                    case 3: invert = (x + y) % 3 == 0; break;
                    case 4: invert = (Math.floor(x / 3) + Math.floor(y / 2)) % 2 == 0; break;
                    case 5: invert = x * y % 2 + x * y % 3 == 0; break;
                    case 6: invert = (x * y % 2 + x * y % 3) % 2 == 0; break;
                    case 7: invert = ((x + y) % 2 + x * y % 3) % 2 == 0; break;
                    default: invert = false; break;
                }
                if (invert)
                    grid[y][x] = !grid[y][x];
            }
        }
    }
}
