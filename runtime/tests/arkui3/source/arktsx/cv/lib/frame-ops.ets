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

import { DirectBuffer } from "arktsx.io"
import { CvOps, FrameOpsSession as FrameOpsSessionPeer } from "./generated"

// Buffer sizes are validated at this ArkTS chokepoint (the native ops only
// defend passively), so sizing bugs throw instead of reading or writing past
// the end of a DirectBuffer. Products are checked with division: int
// multiplication would wrap for large frames, while
// floor(length / unit / width) >= height holds exactly when the buffer holds
// width*height items of `unit` bytes each.
function requireFrame(buffer: DirectBuffer, width: int, height: int, unit: int, role: string): void {
    if (width <= 0 || height <= 0 || buffer.length() / unit / width < height) {
        throw new Error(`FrameOps: ${role} buffer holds ${buffer.length()} bytes, needs ${width}x${height} pixels of ${unit} bytes`)
    }
}

function requireCount(buffer: DirectBuffer, count: int, bytesPerItem: int, role: string): void {
    if (count <= 0 || buffer.length() / bytesPerItem < count) {
        throw new Error(`FrameOps: ${role} buffer holds ${buffer.length()} bytes, needs ${count} items of ${bytesPerItem} bytes`)
    }
}

// Image primitives over zero-copy DirectBuffer frames. Delegates to the native
// SIMD CvOps implementation (idl/cv/CvOps.idl).
export class FrameOps {
    static grayscale(rgba: DirectBuffer, width: int, height: int, out: DirectBuffer): void {
        requireFrame(rgba, width, height, 4, "rgba source")
        requireFrame(out, width, height, 1, "grayscale destination")
        CvOps.grayscale(rgba.address(), width, height, out.address())
    }

    static resizeRgba(src: DirectBuffer, srcWidth: int, srcHeight: int, dst: DirectBuffer, dstWidth: int, dstHeight: int): void {
        requireFrame(src, srcWidth, srcHeight, 4, "source")
        requireFrame(dst, dstWidth, dstHeight, 4, "destination")
        CvOps.resizeRgba(src.address(), srcWidth, srcHeight, dst.address(), dstWidth, dstHeight)
    }

    static rgbaToPlanarFloat(rgba: DirectBuffer, width: int, height: int, out: DirectBuffer): void {
        requireFrame(rgba, width, height, 4, "rgba source")
        requireFrame(out, width, height, 12, "planar float destination")
        CvOps.rgbaToPlanarFloat(rgba.address(), width, height, out.address())
    }

    static cropRgba(src: DirectBuffer, srcWidth: int, srcHeight: int, x: int, y: int, width: int, height: int, dst: DirectBuffer): void {
        requireFrame(src, srcWidth, srcHeight, 4, "source")
        requireFrame(dst, width, height, 4, "destination")
        CvOps.cropRgba(src.address(), srcWidth, srcHeight, x, y, width, height, dst.address())
    }

    static otsuThreshold(gray: DirectBuffer, width: int, height: int, outMask: DirectBuffer, bias: float = 1.0): int {
        requireFrame(gray, width, height, 1, "grayscale source")
        requireFrame(outMask, width, height, 1, "mask destination")
        return CvOps.otsuThreshold(gray.address(), width, height, outMask.address(), bias)
    }

    static projectProfiles(gray: DirectBuffer, width: int, height: int, outRowSums: DirectBuffer, outColSums: DirectBuffer): void {
        requireFrame(gray, width, height, 1, "grayscale source")
        requireCount(outRowSums, height, 4, "row sums")
        requireCount(outColSums, width, 4, "column sums")
        CvOps.projectProfiles(gray.address(), width, height, outRowSums.address(), outColSums.address())
    }

    static cropGray(src: DirectBuffer, srcWidth: int, srcHeight: int, x: int, y: int, width: int, height: int, dst: DirectBuffer): void {
        requireFrame(src, srcWidth, srcHeight, 1, "source")
        requireFrame(dst, width, height, 1, "destination")
        // The native op treats an invalid rectangle as a no-op, which would
        // leave the malloc'd destination entirely uninitialized — reject the
        // rectangle here instead. Written overflow-safely (no x + width sum).
        if (x < 0 || y < 0 || width > srcWidth - x || height > srcHeight - y) {
            throw new Error(`FrameOps: crop rectangle (${x},${y} ${width}x${height}) outside ${srcWidth}x${srcHeight} source`)
        }
        CvOps.cropGray(src.address(), srcWidth, srcHeight, x, y, width, height, dst.address())
    }

    static longestRunProfile(mask: DirectBuffer, width: int, height: int, outColRuns: DirectBuffer, outRowRuns: DirectBuffer): void {
        requireFrame(mask, width, height, 1, "mask source")
        requireCount(outColRuns, width, 4, "column runs")
        requireCount(outRowRuns, height, 4, "row runs")
        CvOps.longestRunProfile(mask.address(), width, height, outColRuns.address(), outRowRuns.address())
    }

    static removeGrid(mask: DirectBuffer, width: int, height: int, kernelSize: int, outCellsMask: DirectBuffer): void {
        requireFrame(mask, width, height, 1, "mask source")
        requireFrame(outCellsMask, width, height, 1, "cells mask destination")
        // kernelSize is a derived value (e.g. min(width, height) / k) that
        // hits 0 on small frames; the native op would return early and leave
        // the malloc'd output entirely uninitialized.
        if (kernelSize <= 0) {
            throw new Error(`FrameOps: kernelSize must be positive, got ${kernelSize}`)
        }
        // The native op only writes mask pixels and the runs it clears, so it
        // expects a zeroed destination. DirectBuffer memory is malloc'd, not
        // zeroed, and recycles previous allocations — zero explicitly rather
        // than depending on the caller's buffer being fresh.
        const total = width * height
        for (let i: int = 0; i < total; i++) {
            outCellsMask.writeInt8(i, 0)
        }
        CvOps.removeGrid(mask.address(), width, height, kernelSize, outCellsMask.address())
    }

    static flatField(gray: DirectBuffer, width: int, height: int, radius: int, outCorrected: DirectBuffer): void {
        requireFrame(gray, width, height, 1, "grayscale source")
        requireFrame(outCorrected, width, height, 1, "corrected destination")
        // radius is a derived value that hits 0 on small frames; the native
        // op would return early and leave the malloc'd output entirely
        // uninitialized.
        if (radius <= 0) {
            throw new Error(`FrameOps: radius must be positive, got ${radius}`)
        }
        CvOps.flatField(gray.address(), width, height, radius, outCorrected.address())
    }

    static followFlows(flowY: DirectBuffer, flowX: DirectBuffer, width: int, height: int, pY: DirectBuffer, pX: DirectBuffer, count: int, niter: int): int {
        requireFrame(flowY, width, height, 4, "flowY source")
        requireFrame(flowX, width, height, 4, "flowX source")
        requireCount(pY, count, 4, "pY seeds")
        requireCount(pX, count, 4, "pX seeds")
        if (niter <= 0) {
            throw new Error(`FrameOps: niter must be positive, got ${niter}`)
        }
        return CvOps.followFlows(flowY.address(), flowX.address(), width, height, pY.address(), pX.address(), count, niter)
    }

    static removeBadFlowMasks(mask: DirectBuffer, flowY: DirectBuffer, flowX: DirectBuffer, width: int, height: int, threshold: float): int {
        requireFrame(mask, width, height, 4, "mask labels")
        requireFrame(flowY, width, height, 4, "flowY source")
        requireFrame(flowX, width, height, 4, "flowX source")
        return CvOps.removeBadFlowMasks(mask.address(), flowY.address(), flowX.address(), width, height, threshold)
    }
}

// Instance owner for stateful frame ops. The connected-components flood-fill
// work buffer is allocated once per session and reused across calls instead
// of being pinned in static storage — create one session per worker thread
// and keep it for the pipeline's lifetime. Not thread-safe: sharing one
// session across threads races on the work buffer (memory corruption, not
// just wrong results). The native session is released by its finalizer;
// close() releases the work buffer deterministically ahead of it.
export class FrameOpsSession {
    // One blob record is 7 int32 fields (x, y, area, minX, minY, maxX, maxY).
    // Keep in sync with the FrameOpsSession.idl contract and the native
    // writer in src/cpp/FrameOpsSession.cc.
    static readonly BLOB_RECORD_BYTES: int = 28

    private readonly session: FrameOpsSessionPeer

    constructor() {
        this.session = FrameOpsSessionPeer.create()
    }

    connectedComponents(mask: DirectBuffer, width: int, height: int, maxBlobs: int, outBlobs: DirectBuffer): int {
        requireFrame(mask, width, height, 1, "mask source")
        requireCount(outBlobs, maxBlobs, FrameOpsSession.BLOB_RECORD_BYTES, "blob output")
        return this.session.connectedComponents(mask.address(), width, height, maxBlobs, outBlobs.address())
    }

    close(): void {
        this.session.close()
    }
}
