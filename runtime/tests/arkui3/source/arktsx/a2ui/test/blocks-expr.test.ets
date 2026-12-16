/*
 * Copyright (c) 2026 Huawei Device Co., Ltd.
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *     http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

// Regression test for blocks move-chain expressions on a 10x10 board.
import { Assert } from "@koalaui/harness"
import { getCurrentStateManager } from "arkui.incremental.runtime"
import { SurfaceState } from "../lib/state"
import { Expression, DynamicType } from "../lib/types"

function evalBool(s: SurfaceState, src: string): boolean {
    const e = Expression.parse(src)
    if (e === undefined) {
        console.log(`[BLOCKS-TEST] PARSE FAIL: ${src.substring(0, 100)}`)
        return false
    }
    const r = s.resolveDynamicValueNonMemo(e, DynamicType.BooleanType)
    console.log(`[BLOCKS-TEST] ${src.substring(0, 100)} => ${r === undefined ? "undef" : (r as boolean).toString()}`)
    return r === true
}

function evalNum(s: SurfaceState, src: string): number {
    const e = Expression.parse(src)
    if (e === undefined) return -999
    const r = s.resolveDynamicValueNonMemo(e, DynamicType.NumberType)
    return r === undefined ? -999 : (r as number)
}

export function main(): void {
    getCurrentStateManager(true)
    const s = new SurfaceState()

    // KF table: all 7 pieces x 4 rotations x 4 cells x 2 (dx,dy)
    // Same computation as gen_games.py
    const BASE: number[][][] = [
        [], // index 0 unused
        [[0,0],[1,0],[0,1],[1,1]], // 1: O
        [[0,0],[1,0],[2,0],[3,0]], // 2: I
        [[0,0],[1,0],[2,0],[1,1]], // 3: T
        [[0,0],[0,1],[1,1],[2,1]], // 4: J
        [[2,0],[0,1],[1,1],[2,1]], // 5: L
        [[1,0],[2,0],[0,1],[1,1]], // 6: S
        [[0,0],[1,0],[1,1],[2,1]], // 7: Z
    ]
    const kf: number[] = []
    for (let i = 0; i < 224; i++) kf.push(0)
    for (let p = 1; p <= 7; p++) {
        let rots: number[][][] = [norm(BASE[p])]
        for (let rr = 0; rr < 3; rr++) {
            const prev = rots[rots.length - 1]
            const rotated: number[][] = []
            for (const c of prev) rotated.push([c[1], -c[0]])
            rots.push(norm(rotated))
        }
        for (let rr = 0; rr < 4; rr++) {
            for (let i = 0; i < 4; i++) {
                const cell = rots[rr][i]
                // @SuppressWarnings("constant-condition")
                if (cell !== undefined && cell.length >= 2) {
                    kf[(p-1)*32 + rr*8 + i*2] = cell[0]
                    kf[(p-1)*32 + rr*8 + i*2+1] = cell[1]
                }
            }
        }
    }
    for (let i = 0; i < 224; i++) {
        s.setDynamicNumberValue(`/kf/${i}`, kf[i])
    }

    // 10x10 board, all zeros
    for (let i = 0; i < 100; i++) {
        s.setDynamicNumberValue(`/b/${i}`, 0)
    }

    // --- Test 1: I-piece initial state, can move down ---
    s.setDynamicNumberValue("/p", 2) // I-piece
    s.setDynamicNumberValue("/r", 0)
    s.setDynamicNumberValue("/x", 3)
    s.setDynamicNumberValue("/y", 0)
    // Draw I at r0: cells (0,3)..(0,6) -> flat 3,4,5,6
    for (let c = 3; c <= 6; c++) s.setDynamicNumberValue(`/b/${c}`, 2)
    s.setDynamicBooleanValue("/over", false)
    s.setDynamicNumberValue("/score", 0)

    // Basic reads
    Assert.equal(evalNum(s, "{{ $__dataModel.p }}"), 2)
    Assert.equal(evalNum(s, "{{ $__dataModel.b[3] }}"), 2)
    Assert.equal(evalNum(s, "{{ $__dataModel.b[7] }}"), 0)
    // kf lookup
    Assert.equal(evalNum(s, "{{ $__dataModel.kf[($__dataModel.p - 1) * 32 + $__dataModel.r * 8 + 2] }}"), 1)

    // I-piece at y=0, cell 0 below is (1,3) idx=13, empty
    const canDownI = "{{ ($__dataModel.y + $__dataModel.kf[($__dataModel.p - 1) * 32 + $__dataModel.r * 8 + 1]) < 9 && ($__dataModel.b[(($__dataModel.y + $__dataModel.kf[($__dataModel.p - 1) * 32 + $__dataModel.r * 8 + 1]) + 1) * 10 + (($__dataModel.x + $__dataModel.kf[($__dataModel.p - 1) * 32 + $__dataModel.r * 8 + 0]))] == 0 || $__dataModel.b[(($__dataModel.y + $__dataModel.kf[($__dataModel.p - 1) * 32 + $__dataModel.r * 8 + 1]) + 1) * 10 + (($__dataModel.x + $__dataModel.kf[($__dataModel.p - 1) * 32 + $__dataModel.r * 8 + 0]))] == $__dataModel.p) }}"
    Assert.isTrue(evalBool(s, canDownI))

    // --- Test 2: T-piece spawn state (after I locked at r9) ---
    // Reset board: I locked at r9 (flat 90..93 = 2), T spawned at y=0,x=3
    for (let i = 0; i < 100; i++) {
        s.setDynamicNumberValue(`/b/${i}`, 0)
    }
    for (let c = 90; c <= 93; c++) s.setDynamicNumberValue(`/b/${c}`, 2) // I locked
    // T-piece (p=3) at y=0, x=3, r=0: cells (0,3),(0,4),(0,5),(1,4) -> flat 3,4,5,14
    s.setDynamicNumberValue("/p", 3)
    s.setDynamicNumberValue("/r", 0)
    s.setDynamicNumberValue("/x", 3)
    s.setDynamicNumberValue("/y", 0)
    s.setDynamicNumberValue(`/b/3`, 3)
    s.setDynamicNumberValue(`/b/4`, 3)
    s.setDynamicNumberValue(`/b/5`, 3)
    s.setDynamicNumberValue(`/b/14`, 3)

    // Real h0 expression from the JSONL (full free_down for all 4 cells + !over)
    const h0Expr = "{{ ($__dataModel.y + $__dataModel.kf[($__dataModel.p - 1) * 32 + $__dataModel.r * 8 + 1]) < 9 && ($__dataModel.b[(($__dataModel.y + $__dataModel.kf[($__dataModel.p - 1) * 32 + $__dataModel.r * 8 + 1]) + 1) * 10 + (($__dataModel.x + $__dataModel.kf[($__dataModel.p - 1) * 32 + $__dataModel.r * 8 + 0]))] == 0 || $__dataModel.b[(($__dataModel.y + $__dataModel.kf[($__dataModel.p - 1) * 32 + $__dataModel.r * 8 + 1]) + 1) * 10 + (($__dataModel.x + $__dataModel.kf[($__dataModel.p - 1) * 32 + $__dataModel.r * 8 + 0]))] == $__dataModel.p) && ($__dataModel.y + $__dataModel.kf[($__dataModel.p - 1) * 32 + $__dataModel.r * 8 + 3]) < 9 && ($__dataModel.b[(($__dataModel.y + $__dataModel.kf[($__dataModel.p - 1) * 32 + $__dataModel.r * 8 + 3]) + 1) * 10 + (($__dataModel.x + $__dataModel.kf[($__dataModel.p - 1) * 32 + $__dataModel.r * 8 + 2]))] == 0 || $__dataModel.b[(($__dataModel.y + $__dataModel.kf[($__dataModel.p - 1) * 32 + $__dataModel.r * 8 + 3]) + 1) * 10 + (($__dataModel.x + $__dataModel.kf[($__dataModel.p - 1) * 32 + $__dataModel.r * 8 + 2]))] == $__dataModel.p) && ($__dataModel.y + $__dataModel.kf[($__dataModel.p - 1) * 32 + $__dataModel.r * 8 + 5]) < 9 && ($__dataModel.b[(($__dataModel.y + $__dataModel.kf[($__dataModel.p - 1) * 32 + $__dataModel.r * 8 + 5]) + 1) * 10 + (($__dataModel.x + $__dataModel.kf[($__dataModel.p - 1) * 32 + $__dataModel.r * 8 + 4]))] == 0 || $__dataModel.b[(($__dataModel.y + $__dataModel.kf[($__dataModel.p - 1) * 32 + $__dataModel.r * 8 + 5]) + 1) * 10 + (($__dataModel.x + $__dataModel.kf[($__dataModel.p - 1) * 32 + $__dataModel.r * 8 + 4]))] == $__dataModel.p) && ($__dataModel.y + $__dataModel.kf[($__dataModel.p - 1) * 32 + $__dataModel.r * 8 + 7]) < 9 && ($__dataModel.b[(($__dataModel.y + $__dataModel.kf[($__dataModel.p - 1) * 32 + $__dataModel.r * 8 + 7]) + 1) * 10 + (($__dataModel.x + $__dataModel.kf[($__dataModel.p - 1) * 32 + $__dataModel.r * 8 + 6]))] == 0 || $__dataModel.b[(($__dataModel.y + $__dataModel.kf[($__dataModel.p - 1) * 32 + $__dataModel.r * 8 + 7]) + 1) * 10 + (($__dataModel.x + $__dataModel.kf[($__dataModel.p - 1) * 32 + $__dataModel.r * 8 + 6]))] == $__dataModel.p) && !$__dataModel.over }}"

    Assert.isTrue(evalBool(s, h0Expr))

    // --- Test 3: I-piece at bottom (y=9), should NOT be able to move down ---
    for (let i = 0; i < 100; i++) s.setDynamicNumberValue(`/b/${i}`, 0)
    s.setDynamicNumberValue("/p", 2)
    s.setDynamicNumberValue("/r", 0)
    s.setDynamicNumberValue("/x", 3)
    s.setDynamicNumberValue("/y", 9)
    // I at y=9: cells (9,3)..(9,6) -> flat 93..96
    for (let c = 93; c <= 96; c++) s.setDynamicNumberValue(`/b/${c}`, 2)
    Assert.isFalse(evalBool(s, h0Expr))

    console.log("[TEST] blocks 10x10 index expressions passed")
}

function norm(cells: number[][]): number[][] {
    let minx: number = 999
    let miny: number = 999
    for (const c of cells) {
        if (c[0] < minx) minx = c[0]
        if (c[1] < miny) miny = c[1]
    }
    const result: number[][] = []
    for (const c of cells) {
        result.push([c[0] - minx, c[1] - miny])
    }
    for (let i = 0; i < result.length - 1; i++) {
        for (let j = i + 1; j < result.length; j++) {
            const a = result[i]
            const b = result[j]
            if (a[0] !== b[0] ? a[0] > b[0] : a[1] > b[1]) {
                const tmp = result[i]
                result[i] = result[j]
                result[j] = tmp
            }
        }
    }
    return result
}
