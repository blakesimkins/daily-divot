import Foundation

/// Portable `sin`, `cos` and `atan2`: fdlibm, line for line as V8 has it (Chrome, Node and the server's Workers),
/// so the course and the physics give the same bits on iPhone, Mac, Linux and every browser.
///
/// The system maths libraries are each their own (Apple's libm, glibc, each JS engine's) and differ in the last
/// bit now and then. The physics is chaotic, so one bit can move a ball, and the server, replaying a round,
/// would then reject an honest score. The web game and the server use the same port (`TRIG` in tools/core.js).
/// Everything else the rules use (+ − × ÷, sqrt, floor) is exact in IEEE 754, and `hyp` is V8's own algorithm.
enum Trig {
    static func sin(_ x: Double) -> Double {
        let ix = hi(x) & 0x7fffffff
        if ix <= 0x3fe921fb { return ksin(x, 0, false) }
        if ix >= 0x7ff00000 { return x - x }
        let (n, y0, y1) = remPio2(x)
        switch n & 3 {
        case 0: return ksin(y0, y1, true)
        case 1: return kcos(y0, y1)
        case 2: return -ksin(y0, y1, true)
        default: return -kcos(y0, y1)
        }
    }

    static func cos(_ x: Double) -> Double {
        let ix = hi(x) & 0x7fffffff
        if ix <= 0x3fe921fb { return kcos(x, 0) }
        if ix >= 0x7ff00000 { return x - x }
        let (n, y0, y1) = remPio2(x)
        switch n & 3 {
        case 0: return kcos(y0, y1)
        case 1: return -ksin(y0, y1, true)
        case 2: return -kcos(y0, y1)
        default: return ksin(y0, y1, true)
        }
    }

    static func atan2(_ y: Double, _ x: Double) -> Double {
        if x.isNaN || y.isNaN { return x + y }
        if x == 1 { return atan(y) }
        let hx = hi(x), hy = hi(y), ix = hx & 0x7fffffff, iy = hy & 0x7fffffff
        var m = ((hy >> 31) & 1) | ((hx >> 30) & 2)   // 2 * sign(x) + sign(y)
        if y == 0 { return m < 2 ? y : (m == 2 ? pi : -pi) }
        if x == 0 { return hy < 0 ? -piO2 : piO2 }
        if ix == 0x7ff00000 {
            if iy == 0x7ff00000 { return [piO4, -piO4, 3 * piO4, -3 * piO4][m] }
            return [0, -0.0, pi, -pi][m]
        }
        if iy == 0x7ff00000 { return hy < 0 ? -piO2 : piO2 }
        let k = (iy - ix) >> 20
        let z: Double
        if k > 60 { z = piO2 + 0.5 * piLo; m &= 1 }   // |y/x| > 2^60
        else if hx < 0 && k < -60 { z = 0 }          // |y|/x < -2^60
        else { z = atan(abs(y / x)) }
        switch m {
        case 0: return z
        case 1: return -z
        case 2: return pi - (z - piLo)
        default: return (z - piLo) - pi
        }
    }

    // MARK: Bits

    /// The high 32 bits (sign, exponent, top of the mantissa), sign-extended.
    @inline(__always) private static func hi(_ x: Double) -> Int { Int(Int32(truncatingIfNeeded: x.bitPattern >> 32)) }
    @inline(__always) private static func lo(_ x: Double) -> UInt64 { x.bitPattern & 0xffff_ffff }
    @inline(__always) private static func mk(_ h: UInt64, _ l: UInt64) -> Double { Double(bitPattern: (h & 0xffff_ffff) << 32 | l) }

    // MARK: Kernels, valid on [-pi/4, pi/4]

    @inline(__always) private static var s1: Double { Double(bitPattern: 0xBFC55555_55555549) }
    @inline(__always) private static var s2: Double { Double(bitPattern: 0x3F811111_1110F8A6) }
    @inline(__always) private static var s3: Double { Double(bitPattern: 0xBF2A01A0_19C161D5) }
    @inline(__always) private static var s4: Double { Double(bitPattern: 0x3EC71DE3_57B1FE7D) }
    @inline(__always) private static var s5: Double { Double(bitPattern: 0xBE5AE5E6_8A2B9CEB) }
    @inline(__always) private static var s6: Double { Double(bitPattern: 0x3DE5D93A_5ACFD57C) }
    @inline(__always) private static var c1: Double { Double(bitPattern: 0x3FA55555_5555554C) }
    @inline(__always) private static var c2: Double { Double(bitPattern: 0xBF56C16C_16C15177) }
    @inline(__always) private static var c3: Double { Double(bitPattern: 0x3EFA01A0_19CB1590) }
    @inline(__always) private static var c4: Double { Double(bitPattern: 0xBE927E4F_809C52AD) }
    @inline(__always) private static var c5: Double { Double(bitPattern: 0x3E21EE9E_BDB4B1C4) }
    @inline(__always) private static var c6: Double { Double(bitPattern: 0xBDA8FAE9_BE8838D4) }

    /// sin(x + y), y the tail of x (used when `hasTail`).
    private static func ksin(_ x: Double, _ y: Double, _ hasTail: Bool) -> Double {
        if hi(x) & 0x7fffffff < 0x3e400000 { return x }   // |x| < 2^-27
        let z = x * x, v = z * x, r = s2 + z * (s3 + z * (s4 + z * (s5 + z * s6)))
        return hasTail ? x - ((z * (0.5 * y - v * r) - y) - v * s1) : x + v * (s1 + z * r)
    }

    /// cos(x + y), y the tail of x.
    private static func kcos(_ x: Double, _ y: Double) -> Double {
        let ix = hi(x) & 0x7fffffff
        if ix < 0x3e400000 { return 1 }                   // |x| < 2^-27
        let z = x * x, r = z * (c1 + z * (c2 + z * (c3 + z * (c4 + z * (c5 + z * c6)))))
        if ix < 0x3FD33333 { return 1 - (0.5 * z - (z * r - x * y)) }
        let qx = ix > 0x3fe90000 ? 0.28125 : mk(UInt64(ix - 0x00200000), 0)
        return (1 - qx) - ((0.5 * z - qx) - (z * r - x * y))
    }

    // MARK: Argument reduction

    @inline(__always) private static var invpio2: Double { Double(bitPattern: 0x3FE45F30_6DC9C883) }
    @inline(__always) private static var pio2_1: Double { Double(bitPattern: 0x3FF921FB_54400000) }
    @inline(__always) private static var pio2_1t: Double { Double(bitPattern: 0x3DD0B461_1A626331) }
    @inline(__always) private static var pio2_2: Double { Double(bitPattern: 0x3DD0B461_1A600000) }
    @inline(__always) private static var pio2_2t: Double { Double(bitPattern: 0x3BA3198A_2E037073) }
    @inline(__always) private static var pio2_3: Double { Double(bitPattern: 0x3BA3198A_2E000000) }
    @inline(__always) private static var pio2_3t: Double { Double(bitPattern: 0x397B839A_252049C1) }
    /// High words of n * pi/2, n = 1...32.
    private static let npio2hw: [Int] = [
        0x3FF921FB, 0x400921FB, 0x4012D97C, 0x401921FB, 0x401F6A7A, 0x4022D97C, 0x4025FDBB, 0x402921FB,
        0x402C463A, 0x402F6A7A, 0x4031475C, 0x4032D97C, 0x40346B9C, 0x4035FDBB, 0x40378FDB, 0x403921FB,
        0x403AB41B, 0x403C463A, 0x403DD85A, 0x403F6A7A, 0x40407E4C, 0x4041475C, 0x4042106C, 0x4042D97C,
        0x4043A28C, 0x40446B9C, 0x404534AC, 0x4045FDBB, 0x4046C6CB, 0x40478FDB, 0x404858EB, 0x404921FB,
    ]

    /// x - n * pi/2 as y0 + y1, and n. Only called for |x| > pi/4.
    private static func remPio2(_ x: Double) -> (Int, Double, Double) {
        let hx = hi(x), ix = hx & 0x7fffffff
        if ix < 0x4002d97c {                               // |x| < 3pi/4: n = ±1
            if hx > 0 {
                var z = x - pio2_1
                if ix != 0x3ff921fb { let y0 = z - pio2_1t; return (1, y0, (z - y0) - pio2_1t) }
                z -= pio2_2; let y0 = z - pio2_2t; return (1, y0, (z - y0) - pio2_2t)
            }
            var z = x + pio2_1
            if ix != 0x3ff921fb { let y0 = z + pio2_1t; return (-1, y0, (z - y0) + pio2_1t) }
            z += pio2_2; let y0 = z + pio2_2t; return (-1, y0, (z - y0) + pio2_2t)
        }
        if ix <= 0x413921fb {                              // |x| <= 2^19 * pi/2
            var t = abs(x)
            let n = Int(t * invpio2 + 0.5), fn = Double(n)
            var r = t - fn * pio2_1, w = fn * pio2_1t, y0: Double
            if n < 32 && ix != npio2hw[n - 1] {
                y0 = r - w
            } else {
                let j = ix >> 20
                y0 = r - w
                var i = j - ((hi(y0) >> 20) & 0x7ff)
                if i > 16 {
                    t = r; w = fn * pio2_2; r = t - w; w = fn * pio2_2t - ((t - r) - w); y0 = r - w
                    i = j - ((hi(y0) >> 20) & 0x7ff)
                    if i > 49 { t = r; w = fn * pio2_3; r = t - w; w = fn * pio2_3t - ((t - r) - w); y0 = r - w }
                }
            }
            let y1 = (r - y0) - w
            return hx < 0 ? (-n, -y0, -y1) : (n, y0, y1)
        }
        // Large: split |x| into three 24-bit pieces and reduce with as many bits of 2/pi as it takes.
        let e0 = (ix >> 20) - 1046
        var z = mk(UInt64(ix - (e0 << 20)), lo(x))
        var tx = [0.0, 0.0, 0.0]
        for i in 0..<2 { tx[i] = Double(Int(z)); z = (z - tx[i]) * two24 }
        tx[2] = z
        var nx = 3
        while tx[nx - 1] == 0 { nx -= 1 }
        let (n, y0, y1) = kremPio2(tx, e0, nx)
        return hx < 0 ? (-n, -y0, -y1) : (n, y0, y1)
    }

    @inline(__always) private static var two24: Double { 16777216 }
    @inline(__always) private static var twon24: Double { 0x1p-24 }
    /// 2/pi in 24-bit pieces.
    private static let ipio2: [Int] = [
        0xA2F983, 0x6E4E44, 0x1529FC, 0x2757D1, 0xF534DD, 0xC0DB62, 0x95993C, 0x439041, 0xFE5163, 0xABDEBB, 0xC561B7,
        0x246E3A, 0x424DD2, 0xE00649, 0x2EEA09, 0xD1921C, 0xFE1DEB, 0x1CB129, 0xA73EE8, 0x8235F5, 0x2EBB44, 0x84E99C,
        0x7026B4, 0x5F7E41, 0x3991D6, 0x398353, 0x39F49C, 0x845F8B, 0xBDF928, 0x3B1FF8, 0x97FFDE, 0x05980F, 0xEF2F11,
        0x8B5A0A, 0x6D1F6D, 0x367ECF, 0x27CB09, 0xB74F46, 0x3F669E, 0x5FEA2D, 0x7527BA, 0xC7EBE5, 0xF17B3D, 0x0739F7,
        0x8A5292, 0xEA6BFB, 0x5FB11F, 0x8D5D08, 0x560330, 0x46FC7B, 0x6BABF0, 0xCFBC20, 0x9AF436, 0x1DA9E3, 0x91615E,
        0xE61B08, 0x659985, 0x5F14A0, 0x68408D, 0xFFD880, 0x4D7327, 0x310606, 0x1556CA, 0x73A8C9, 0x60E27B, 0xC08C6B,
    ]
    /// pi/2 in pieces of 24 bits.
    private static let pio2: [Double] = [
        mk(0x3FF921FB, 0x40000000), mk(0x3E74442D, 0), mk(0x3CF84698, 0x80000000), mk(0x3B78CC51, 0x60000000),
        mk(0x39F01B83, 0x80000000), mk(0x387A2520, 0x40000000), mk(0x36E38222, 0x80000000), mk(0x3569F31D, 0),
    ]

    /// fdlibm's __kernel_rem_pio2 at 53-bit precision (the only one sin and cos use).
    private static func kremPio2(_ x: [Double], _ e0: Int, _ nx: Int) -> (Int, Double, Double) {
        let jk = 4, jp = jk, jx = nx - 1, jv = max(0, (e0 - 3) / 24)
        var q0 = e0 - 24 * (jv + 1)
        var f = [Double](repeating: 0, count: 20), q = f, fq = f, iq = [Int](repeating: 0, count: 20)
        var j = jv - jx
        for i in 0...(jx + jk) { f[i] = j < 0 ? 0 : Double(ipio2[j]); j += 1 }
        for i in 0...jk {
            var fw = 0.0
            for j in 0...jx { fw += x[j] * f[jx + i - j] }
            q[i] = fw
        }
        var jz = jk, z = 0.0, n = 0, ih = 0
        while true {
            // Distill q into 24-bit integers, reversed.
            var i = 0
            j = jz; z = q[jz]
            while j > 0 {
                let fw = Double(Int(twon24 * z))
                iq[i] = Int(z - two24 * fw)
                z = q[j - 1] + fw
                i += 1; j -= 1
            }
            z = scalb(z, q0)
            z -= 8 * (z * 0.125).rounded(.down)
            n = Int(z)
            z -= Double(n)
            ih = 0
            if q0 > 0 {
                let k = iq[jz - 1] >> (24 - q0)
                n += k
                iq[jz - 1] -= k << (24 - q0)
                ih = iq[jz - 1] >> (23 - q0)
            } else if q0 == 0 {
                ih = iq[jz - 1] >> 23
            } else if z >= 0.5 {
                ih = 2
            }
            if ih > 0 {   // q > 0.5: take 1 - q
                n += 1
                var carry = false
                for i in 0..<jz {
                    let v = iq[i]
                    if !carry {
                        if v != 0 { carry = true; iq[i] = 0x1000000 - v }
                    } else {
                        iq[i] = 0xffffff - v
                    }
                }
                if q0 == 1 { iq[jz - 1] &= 0x7fffff } else if q0 == 2 { iq[jz - 1] &= 0x3fffff }
                if ih == 2 {
                    z = 1 - z
                    if carry { z -= scalb(1, q0) }
                }
            }
            // Too few bits of 2/pi: take more and go again.
            if z == 0 {
                var any = 0
                var i = jz - 1
                while i >= jk { any |= iq[i]; i -= 1 }
                if any == 0 {
                    var k = 1
                    while iq[jk - k] == 0 { k += 1 }
                    for i in (jz + 1)...(jz + k) {
                        f[jx + i] = Double(ipio2[jv + i])
                        var fw = 0.0
                        for j in 0...jx { fw += x[j] * f[jx + i - j] }
                        q[i] = fw
                    }
                    jz += k
                    continue
                }
            }
            break
        }
        if z == 0 {
            jz -= 1; q0 -= 24
            while iq[jz] == 0 { jz -= 1; q0 -= 24 }
        } else {
            z = scalb(z, -q0)
            if z >= two24 {
                let fw = Double(Int(twon24 * z))
                iq[jz] = Int(z - two24 * fw)
                jz += 1; q0 += 24
                iq[jz] = Int(fw)
            } else {
                iq[jz] = Int(z)
            }
        }
        var fw = scalb(1, q0)
        for i in stride(from: jz, through: 0, by: -1) { q[i] = fw * Double(iq[i]); fw *= twon24 }
        for i in stride(from: jz, through: 0, by: -1) {
            var s = 0.0, k = 0
            while k <= jp && k <= jz - i { s += pio2[k] * q[i + k]; k += 1 }
            fq[jz - i] = s
        }
        fw = 0
        for i in stride(from: jz, through: 0, by: -1) { fw += fq[i] }
        let y0 = ih == 0 ? fw : -fw
        fw = fq[0] - fw
        if jz >= 1 { for i in 1...jz { fw += fq[i] } }
        let y1 = ih == 0 ? fw : -fw
        return (n & 7, y0, y1)
    }

    /// x * 2^n, exact here (the results stay normal).
    @inline(__always) private static func scalb(_ x: Double, _ n: Int) -> Double { x * Double(sign: .plus, exponent: n, significand: 1) }

    // MARK: atan

    private static let atanhi = [mk(0x3FDDAC67, 0x0561BB4F), mk(0x3FE921FB, 0x54442D18), mk(0x3FEF730B, 0xD281F69B), mk(0x3FF921FB, 0x54442D18)]
    private static let atanlo = [mk(0x3C7A2B7F, 0x222F65E2), mk(0x3C81A626, 0x33145C07), mk(0x3C700788, 0x7AF0CBBD), mk(0x3C91A626, 0x33145C07)]
    @inline(__always) private static var a0: Double { Double(bitPattern: 0x3FD55555_5555550D) }
    @inline(__always) private static var a1: Double { Double(bitPattern: 0xBFC99999_9998EBC4) }
    @inline(__always) private static var a2: Double { Double(bitPattern: 0x3FC24924_920083FF) }
    @inline(__always) private static var a3: Double { Double(bitPattern: 0xBFBC71C6_FE231671) }
    @inline(__always) private static var a4: Double { Double(bitPattern: 0x3FB745CD_C54C206E) }
    @inline(__always) private static var a5: Double { Double(bitPattern: 0xBFB3B0F2_AF749A6D) }
    @inline(__always) private static var a6: Double { Double(bitPattern: 0x3FB10D66_A0D03D51) }
    @inline(__always) private static var a7: Double { Double(bitPattern: 0xBFADDE2D_52DEFD9A) }
    @inline(__always) private static var a8: Double { Double(bitPattern: 0x3FA97B4B_24760DEB) }
    @inline(__always) private static var a9: Double { Double(bitPattern: 0xBFA2B444_2C6A6C2F) }
    @inline(__always) private static var a10: Double { Double(bitPattern: 0x3F90AD3A_E322DA11) }
    @inline(__always) private static var pi: Double { Double(bitPattern: 0x400921FB_54442D18) }
    @inline(__always) private static var piLo: Double { Double(bitPattern: 0x3CA1A626_33145C07) }
    @inline(__always) private static var piO2: Double { Double(bitPattern: 0x3FF921FB_54442D18) }
    @inline(__always) private static var piO4: Double { Double(bitPattern: 0x3FE921FB_54442D18) }

    private static func atan(_ x0: Double) -> Double {
        let hx = hi(x0), ix = hx & 0x7fffffff
        var x = x0, id = -1
        if ix >= 0x44100000 {                              // |x| >= 2^66
            if x.isNaN { return x + x }
            return hx > 0 ? atanhi[3] + atanlo[3] : -atanhi[3] - atanlo[3]
        }
        if ix < 0x3fdc0000 {                               // |x| < 0.4375
            if ix < 0x3e200000 { return x }                // |x| < 2^-29
        } else {
            x = abs(x)
            if ix < 0x3ff30000 {                           // |x| < 1.1875
                if ix < 0x3fe60000 { id = 0; x = (2 * x - 1) / (2 + x) } else { id = 1; x = (x - 1) / (x + 1) }
            } else if ix < 0x40038000 {                    // |x| < 2.4375
                id = 2; x = (x - 1.5) / (1 + 1.5 * x)
            } else {
                id = 3; x = -1 / x
            }
        }
        let z = x * x, w = z * z
        let sa = z * (a0 + w * (a2 + w * (a4 + w * (a6 + w * (a8 + w * a10)))))
        let sb = w * (a1 + w * (a3 + w * (a5 + w * (a7 + w * a9))))
        if id < 0 { return x - x * (sa + sb) }
        let r = atanhi[id] - ((x * (sa + sb) - atanlo[id]) - x)
        return hx < 0 ? -r : r
    }
}
