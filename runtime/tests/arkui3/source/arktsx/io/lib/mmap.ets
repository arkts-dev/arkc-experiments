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
import { nullptr } from '@koalaui/interop'
import { File, Dir, Libc, Mmap, MmapProt, MmapFlags, OpenFlags } from 'arktsx.libc'
import { DirectBuffer } from './stream'

/**
 * Memory-map a file and return a DirectBuffer over the mapped region.
 * The mapping is released (munmap) when the returned buffer is closed.
 * @param filePath Path of the file to map
 * @param prot Protection flags (default MmapProt.PROT_READ — read-only)
 * @param flags Mapping flags (default MmapFlags.MAP_PRIVATE)
 * @returns DirectBuffer backed by the mapped file contents
 */
export function mapFileSync(filePath: string, prot: int = MmapProt.PROT_READ, flags: int = MmapFlags.MAP_PRIVATE): DirectBuffer {
    const stat = Dir.stat(filePath)
    if (stat.ino === 0) {
        throw new Error(`mapFileSync: cannot stat '${filePath}': ${Libc.strerror_current()}`)
    }
    const size = Long.toInt(stat.size)
    if (size <= 0) {
        // mmap rejects zero-length mappings; an empty file maps to an empty buffer.
        return new DirectBuffer(0)
    }
    const openFlags = (prot & MmapProt.PROT_WRITE) != 0 ? OpenFlags.O_RDWR : OpenFlags.O_RDONLY
    const file = File.open(filePath, openFlags, 0)
    if (file.getFd() < 0) {
        throw new Error(`mapFileSync: cannot open '${filePath}': ${Libc.strerror_current()}`)
    }
    const region = Mmap.map(size, prot, flags, file.getFd(), 0)
    file.close()
    if (region.data() == nullptr) {
        throw new Error(`mapFileSync: mmap failed for '${filePath}': ${Libc.strerror_current()}`)
    }
    return new DirectBuffer(region.data(), size, region.peer)
}

/**
 * Allocate an anonymous (file-less) memory region backed by the kernel and
 * return a DirectBuffer over it. The region is zero-initialized and released
 * (munmap) when the returned buffer is closed.
 * @param length Size of the region in bytes
 * @param prot Protection flags (default PROT_READ | PROT_WRITE)
 * @param flags Mapping flags (default MAP_PRIVATE)
 * @returns DirectBuffer over the anonymous region
 */
export function mapAnonymousSync(length: int, prot: int = MmapProt.PROT_READ | MmapProt.PROT_WRITE, flags: int = MmapFlags.MAP_PRIVATE): DirectBuffer {
    if (length <= 0) {
        return new DirectBuffer(0)
    }
    const region = Mmap.map(length, prot, flags | MmapFlags.MAP_ANONYMOUS, -1, 0)
    if (region.data() == nullptr) {
        throw new Error(`mapAnonymousSync: mmap failed: ${Libc.strerror_current()}`)
    }
    return new DirectBuffer(region.data(), length, region.peer)
}
