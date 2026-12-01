import { describe, expect, it } from 'vitest'
import { DIMS } from './kinds'
import { WATCH, lerpPose, makePose, ndcToRect, screenCorners, screenFrame, smoothstep, watchPose } from './watch'

const KINDS = ['classic', 'deluxe', 'hologram', 'bike', 'cockpit', 'flight'] as const

describe('smoothstep', () => {
  it('eases 0..1 with zero slope at both ends and clamps', () => {
    expect(smoothstep(0)).toBe(0); expect(smoothstep(1)).toBe(1); expect(smoothstep(0.5)).toBe(0.5)
    expect(smoothstep(-3)).toBe(0); expect(smoothstep(9)).toBe(1)
    expect(smoothstep(0.01)).toBeLessThan(0.001) // flat start
    expect(1 - smoothstep(0.99)).toBeLessThan(0.001) // flat end
    let prev = 0
    for (let t = 0; t <= 1; t += 0.05) { const v = smoothstep(t); expect(v).toBeGreaterThanOrEqual(prev); prev = v }
  })
})

describe('screen frame', () => {
  it('sits on the cabinet front at plausible heights for every kind, facing out', () => {
    for (const k of KINDS) {
      const f = screenFrame(k, 1, 0, 0, 0)
      expect(Math.hypot(f.nx, f.ny, f.nz)).toBeCloseTo(1, 6)
      expect(f.nz).toBeGreaterThan(0.9) // faces +z for rotY = 0
      expect(f.ny).toBeGreaterThan(0) // tilted back: faces slightly up
      expect(f.cy).toBeGreaterThan(1.0); expect(f.cy).toBeLessThan(DIMS[k].h)
      expect(f.w).toBeGreaterThan(0.3); expect(f.h).toBeGreaterThan(0.25)
    }
    expect(screenFrame('classic', 1, 0, 0, 0).cy).toBeCloseTo(1.32, 1)
  })
  it('rotates and scales with the cabinet', () => {
    const a = screenFrame('classic', 1, 10, 5, 0), b = screenFrame('classic', 1, 10, 5, Math.PI)
    expect(b.nz).toBeCloseTo(-a.nz, 6)
    expect(b.cz - 5).toBeCloseTo(-(a.cz - 5), 6)
    const q = screenFrame('classic', 1, 0, 0, Math.PI / 2)
    expect(q.nx).toBeGreaterThan(0.9) // rotY = 90 deg faces +x
    const big = screenFrame('classic', 1.1, 0, 0, 0)
    expect(big.cy).toBeCloseTo(a.cy * 1.1, 6); expect(big.w).toBeCloseTo(a.w * 1.1, 6)
  })
  it('puts the corners in a plane around the centre, size w x h, perpendicular to the normal', () => {
    for (const rot of [0, 1.1, Math.PI]) {
      const f = screenFrame('deluxe', 1, 3, -2, rot), c = screenCorners(f) as Float32Array
      const e = (i: number, j: number) => Math.hypot(c[j * 3] - c[i * 3], c[j * 3 + 1] - c[i * 3 + 1], c[j * 3 + 2] - c[i * 3 + 2])
      expect(e(0, 1)).toBeCloseTo(f.w, 4); expect(e(1, 2)).toBeCloseTo(f.h, 4)
      const mx = (c[0] + c[6]) / 2, my = (c[1] + c[7]) / 2, mz = (c[2] + c[8]) / 2
      expect(mx).toBeCloseTo(f.cx, 4); expect(my).toBeCloseTo(f.cy, 4); expect(mz).toBeCloseTo(f.cz, 4)
      const dot = (c[3] - c[0]) * f.nx + (c[4] - c[1]) * f.ny + (c[5] - c[2]) * f.nz
      expect(dot).toBeCloseTo(0, 5)
      expect(c[7]).toBeGreaterThan(c[1]) // corner 2 (top-right) is above corner 1 (bottom-right)
    }
  })
})

describe('watch pose', () => {
  it('is 0.6 m from the screen centre along its normal and looks straight at it', () => {
    for (const k of KINDS) for (const rot of [0, 0.7, 2.5, -2]) {
      const f = screenFrame(k, 1, 4, 9, rot), p = watchPose(f)
      expect(Math.hypot(p.x - f.cx, p.eye - f.cy, p.z - f.cz)).toBeCloseTo(WATCH.DIST, 6)
      // camera forward (yaw/pitch) is exactly -normal
      const fx = -Math.sin(p.yaw) * Math.cos(p.pitch), fy = Math.sin(p.pitch), fz = -Math.cos(p.yaw) * Math.cos(p.pitch)
      expect(fx).toBeCloseTo(-f.nx, 6); expect(fy).toBeCloseTo(-f.ny, 6); expect(fz).toBeCloseTo(-f.nz, 6)
      expect(p.roll).toBe(0)
    }
  })
})

describe('pose interpolation', () => {
  const a = { x: 0, z: 0, eye: 1.65, yaw: 0, pitch: -0.07, roll: 0.01 }
  const b = { x: 2, z: -4, eye: 1.3, yaw: 1, pitch: -0.1, roll: 0 }
  it('hits the endpoints, is eased and straight', () => {
    const o = makePose()
    expect(lerpPose(a, b, 0, o)).toEqual(a)
    expect(lerpPose(a, b, 1, o)).toEqual(b)
    lerpPose(a, b, 0.5, o)
    expect(o.x).toBeCloseTo(1, 9); expect(o.z).toBeCloseTo(-2, 9); expect(o.eye).toBeCloseTo(1.475, 9)
    lerpPose(a, b, 0.1, o)
    expect(o.x).toBeCloseTo(2 * smoothstep(0.1), 9)
    expect(o.z / o.x).toBeCloseTo(-2, 9) // moves along a straight line (no walking sway)
  })
  it('turns the short way round the circle', () => {
    const o = makePose()
    lerpPose({ ...a, yaw: 3 }, { ...a, yaw: -3 }, 0.5, o)
    expect(Math.cos(o.yaw)).toBeLessThan(-0.99) // passes through pi, not through 0
    lerpPose({ ...a, yaw: 0.1 + 4 * Math.PI }, { ...a, yaw: 0.2 }, 1, o)
    expect(Math.sin(o.yaw)).toBeCloseTo(Math.sin(0.2), 6)
  })
  it('does not allocate: writes into the given pose', () => {
    const o = makePose(); expect(lerpPose(a, b, 0.3, o)).toBe(o)
  })
})

describe('ndc to px rect', () => {
  it('maps the bounding box of NDC points to CSS pixels (y flipped)', () => {
    const r = ndcToRect([-0.5, -0.5, 0.5, -0.5, 0.5, 0.5, -0.5, 0.5], 4, 800, 400)
    expect(r.left).toBeCloseTo(200); expect(r.width).toBeCloseTo(400)
    expect(r.top).toBeCloseTo(100); expect(r.height).toBeCloseTo(200)
  })
})
