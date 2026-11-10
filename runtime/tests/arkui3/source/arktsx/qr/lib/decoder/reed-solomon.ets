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

// Reed-Solomon over GF(2^8) primitive 0x11D. Euclidean algorithm (single impl).
// Encoder: gfMultiply, reedSolomonComputeDivisor, reedSolomonComputeRemainder (Russian peasant).
// Decoder: computeSyndromes, correctErrors (Euclidean algorithm, original gfMultiply/gfInverse).

// GF(2^8) multiplication using Russian peasant algorithm
export function gfMultiply(x: int, y: int): int {
    let z: int = 0;
    for (let i = 7; i >= 0; i--) {
        z = (z << 1) ^ ((z >>> 7) * 0x11D);
        z ^= ((y >>> i) & 1) * x;
    }
    return z;
}

// ---- Encoder functions ----

export function reedSolomonComputeDivisor(degree: int): byte[] {
    if (degree < 1 || degree > 255) throw new RangeError("Degree out of range");
    let result: byte[] = []; for (let i = 0; i < degree - 1; i++) result.push(0); result.push(1);
    let root: int = 1;
    for (let i = 0; i < degree; i++) {
        for (let j = 0; j < result.length; j++) {
            result[j] = (gfMultiply(result[j] & 0xFF, root) & 0xFF).toByte();
            if (j + 1 < result.length) result[j] = ((result[j] & 0xFF) ^ (result[j + 1] & 0xFF)).toByte();
        }
        root = gfMultiply(root, 2);
    }
    return result;
}

export function reedSolomonComputeRemainder(data: byte[], divisor: byte[]): byte[] {
    let result: byte[] = divisor.map(_ => (0).toByte());
    for (const b of data) {
        const factor: byte = ((b & 0xFF) ^ ((result.shift() ?? 0) & 0xFF)).toByte();
        result.push(0);
        for (let i = 0; i < divisor.length; i++) {
            result[i] = ((gfMultiply(divisor[i] & 0xFF, factor & 0xFF) ^ (result[i] & 0xFF)) & 0xFF).toByte();
        }
    }
    return result;
}

// ---- Decoder functions (Euclidean algorithm) ----

// x^n in GF(2^8)
export function gfPow(base: int, exp: int): int {
    let result: int = 1;
    for (let i = 0; i < exp; i++) result = gfMultiply(result, base);
    return result;
}

// Multiplicative inverse in GF(2^8)
export function gfInverse(a: int): int {
    if (a == 0) throw new Error("Cannot invert zero");
    return gfPow(a, 254);
}

// Compute syndromes (exported for index.ets)
export function computeSyndromes(data: byte[], ecLength: int): int[] {
    let syndromes: int[] = [];
    for (let j = 0; j < ecLength; j++) {
        const a: int = gfPow(2, j); let s: int = 0;
        for (let i = 0; i < data.length; i++) s = gfMultiply(s, a) ^ (data[i] & 0xFF);
        syndromes.push(s);
    }
    return syndromes;
}

// Polynomial class for Euclidean algorithm
class ZPol {
    c: int[]
    constructor(coeffs: int[]) {
        let f: int = 0; while (f < coeffs.length && coeffs[f] == 0) f++
        if (f == coeffs.length) { this.c = [0] } else { this.c = []; for (let i: int = f; i < coeffs.length; i++) this.c.push(coeffs[i]) }
    }
    get d(): int { return this.c.length - 1 }
    get z(): boolean { return this.c.length == 1 && this.c[0] == 0 }
    gc(d: int): int { return this.c[this.c.length - 1 - d] }
    ev(a: int): int {
        if (a == 0) return this.gc(0)
        let r: int = this.c[0]; for (let i: int = 1; i < this.c.length; i++) r = gfMultiply(a, r) ^ this.c[i]; return r
    }
    add(o: ZPol): ZPol {
        if (this.z) return o; if (o.z) return this
        const l: int[] = this.c.length >= o.c.length ? this.c : o.c
        const s: int[] = this.c.length >= o.c.length ? o.c : this.c; const d: int = l.length - s.length
        let r: int[] = []; for (let i: int = 0; i < d; i++) r.push(l[i])
        for (let i: int = d; i < l.length; i++) r.push(l[i] ^ s[i - d]); return new ZPol(r)
    }
    // multiplyByMonomial: multiply by coeff * x^d (leading zeros for high-degree terms)
    mm(d: int, coeff: int): ZPol {
        if (coeff == 0) return new ZPol([0]); let r: int[] = []
        for (let i: int = 0; i < this.c.length; i++) r.push(gfMultiply(this.c[i], coeff))
        for (let i: int = 0; i < d; i++) r.push(0); return new ZPol(r)
    }
    // polynomial multiply
    mp(o: ZPol): ZPol {
        if (this.z || o.z) return new ZPol([0])
        let p: int[] = []; for (let i: int = 0; i < this.c.length + o.c.length - 1; i++) p.push(0)
        for (let i: int = 0; i < this.c.length; i++)
            for (let j: int = 0; j < o.c.length; j++) p[i + j] ^= gfMultiply(this.c[i], o.c[j])
        return new ZPol(p)
    }
    // scalar multiply
    ms(s: int): ZPol {
        if (s == 0) return new ZPol([0]); let r: int[] = []
        for (let i: int = 0; i < this.c.length; i++) r.push(gfMultiply(this.c[i], s)); return new ZPol(r)
    }
    static mon(d: int, c: int): int[] { let r: int[] = [c]; for (let i: int = 0; i < d; i++) r.push(0); return r }
}

// Syndrome polynomial: S(x) = coeffs[0]*x^(2t-1) + ... + coeffs[2t-1], coeffs[k] = received(α^((2t-1)-k))
function synZ(data: byte[], twoS: int): ZPol {
    let cs: int[] = []; for (let i: int = 0; i < data.length; i++) cs.push(data[i] & 0xFF)
    const p: ZPol = new ZPol(cs); let sc: int[] = []
    for (let i: int = 0; i < twoS; i++) sc.push(p.ev(gfPow(2, i)))
    let rv: int[] = []; for (let i: int = sc.length - 1; i >= 0; i--) rv.push(sc[i]); return new ZPol(rv)
}
function zr(p: ZPol): boolean { for (let i: int = 0; i < p.c.length; i++) { if (p.c[i] != 0) return false } return true }

// Euclidean algorithm: find σ(x) and ω(x)
function runE(a: ZPol, b: ZPol, R: int): ZPol[] {
    if (a.d < b.d) { const t: ZPol = a; a = b; b = t }
    let rL: ZPol = a; let r: ZPol = b; let tL: ZPol = new ZPol([0]); let t: ZPol = new ZPol([1])
    let outSafe: int = 0
    while (2 * r.d >= R && outSafe < 200) {
        outSafe++
        const rLL: ZPol = rL; const tLL: ZPol = tL; rL = r; tL = t
        if (rL.z) throw new Error("r_{i-1} was zero"); r = rLL; let q: ZPol = new ZPol([0])
        const inv: int = gfInverse(rL.gc(rL.d))
        let inSafe: int = 0
        while (r.d >= rL.d && !r.z && inSafe < 200) {
            inSafe++
            const dd: int = r.d - rL.d; const s: int = gfMultiply(r.gc(r.d), inv)
            q = q.add(new ZPol(ZPol.mon(dd, s)))
            r = r.add(rL.mm(dd, s))
        }
        t = q.mp(tL).add(tLL); if (r.d >= rL.d) throw new Error("div fail")
    }
    const s0: int = t.gc(0); if (s0 == 0) throw new Error("sigmaTilde(0) was zero"); const iv: int = gfInverse(s0)
    return [t.ms(iv), r.ms(iv)]
}

// Chien search: evaluate σ(α^i) for i=1..254
function el(el: ZPol): int[] {
    const n: int = el.d; let r: int[] = []; let e: int = 0
    for (let i: int = 1; i < 256 && e < n; i++) { if (el.ev(i) == 0) { r.push(gfInverse(i)); e++ } }
    if (e != n) throw new Error("Error locator degree does not match number of roots"); return r
}

// Forney formula: e_i = Omega(X_i^(-1)) / sigma'(X_i^(-1))
function em(ee: ZPol, locs: int[]): int[] {
    let r: int[] = []
    for (let i: int = 0; i < locs.length; i++) {
        const xiInv: int = gfInverse(locs[i]); let d: int = 1
        for (let j: int = 0; j < locs.length; j++) {
            if (i != j) { const t: int = gfMultiply(locs[j], xiInv); d = gfMultiply(d, t ^ 1) }
        }
        r.push(gfMultiply(ee.ev(xiInv), gfInverse(d)))
    }
    return r
}

// GF(256) discrete log for error position
function gl(a: int): int { for (let i: int = 0; i < 255; i++) { if (gfPow(2, i) == a) return i } return -1 }

// Full RS correction using Euclidean algorithm. Returns errors corrected.
export function correctErrors(data: byte[], ecLength: int): int {
    const ss: ZPol = synZ(data, ecLength)
    if (zr(ss)) return 0
    const so: ZPol[] = runE(new ZPol(ZPol.mon(ecLength, 1)), ss, ecLength)
    const e: int[] = el(so[0]); const m: int[] = em(so[1], e)
    for (let i: int = 0; i < e.length; i++) {
        const pos: int = data.length - 1 - gl(e[i]); if (pos < 0) throw new Error("Bad error location")
        data[pos] = ((data[pos] & 0xFF) ^ m[i]).toByte()
    }
    return e.length
}
