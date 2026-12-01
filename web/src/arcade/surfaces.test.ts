import { describe, expect, it } from 'vitest'
import { fbm, noise, normalData } from './surfaces'

describe('procedural surfaces', () => {
  it('value noise is deterministic, in range and tiles seamlessly', () => {
    const a = noise(64, 64, 16, 7), b = noise(64, 64, 16, 7)
    expect(Array.from(a.slice(0, 50))).toEqual(Array.from(b.slice(0, 50)))
    for (const v of a) { expect(v).toBeGreaterThanOrEqual(0); expect(v).toBeLessThanOrEqual(1) }
    // wrapped lattice: the step across the tile border is no larger than a step inside the tile
    let inner = 0, border = 0
    for (let y = 0; y < 64; y++) { border = Math.max(border, Math.abs(a[y * 64] - a[y * 64 + 63])); for (let x = 1; x < 64; x++) inner = Math.max(inner, Math.abs(a[y * 64 + x] - a[y * 64 + x - 1])) }
    expect(border).toBeLessThanOrEqual(inner + 1e-6)
    const f = fbm(32, 32, 16, 3, 3)
    expect(Math.min(...f)).toBeGreaterThanOrEqual(0); expect(Math.max(...f)).toBeLessThanOrEqual(1)
  })
  it('normal map: flat height is straight up, a ramp tilts the normal against the slope', () => {
    const w = 8, h = 8, flat = normalData(new Float32Array(w * h).fill(0.5), w, h, 2)
    expect([flat[0], flat[1], flat[2]]).toEqual([128, 128, 255])
    const ramp = new Float32Array(w * h); for (let y = 0; y < h; y++) for (let x = 0; x < w; x++) ramp[y * w + x] = x / w // height rises to +u
    const n = normalData(ramp, w, h, 2), o = (3 * w + 3) * 4
    expect(n[o]).toBeLessThan(128) // normal leans toward -u (away from the rise)
    expect(n[o + 2]).toBeGreaterThan(128)
  })
})
