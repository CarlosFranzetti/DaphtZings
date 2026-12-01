import { describe, expect, it } from 'vitest'
import { MOVE, steer, accelerateToward, applyFriction, createPlayer, glideSteer, moveWithCollision, stepBob, stepYaw, type Glide } from './movement'

const open = () => true
function run(seconds: number, fps: number, f: (dt: number) => void) { const n = Math.round(seconds * fps); for (let i = 0; i < n; i++) f(1 / fps) }

describe('movement', () => {
  it('reaches full speed in about a quarter second and stops in about 0.2 s', () => {
    const s = createPlayer(0, 0)
    run(0.26, 60, (dt) => accelerateToward(s, MOVE.SPEED, 0, dt))
    expect(s.vx).toBeCloseTo(MOVE.SPEED, 1)
    run(0.21, 60, (dt) => applyFriction(s, dt))
    expect(s.vx).toBe(0)
  })
  it('is frame-rate independent for distance travelled', () => {
    const d = (fps: number) => { const s = createPlayer(0, 0); run(2, fps, (dt) => { accelerateToward(s, MOVE.SPEED, 0, dt); moveWithCollision(s, dt, open) }); return s.x }
    expect(Math.abs(d(30) - d(144))).toBeLessThan(0.1)
  })
  it('slides along a wall instead of stopping', () => {
    const s = createPlayer(0, 0)
    s.vx = 1.5; s.vz = 1.5
    const wall = (x: number) => x < 1
    for (let i = 0; i < 30; i++) moveWithCollision(s, 1 / 60, (x, z) => wall(x) && z > -10)
    expect(s.x).toBeLessThan(1.001)
    expect(s.z).toBeGreaterThan(0.5)
  })
  it('yaw spring converges without overshoot, independent of frame rate', () => {
    const t = (fps: number) => { const s = createPlayer(0, 0, 0); s.yawTarget = 1; let max = 0; run(1.5, fps, (dt) => { stepYaw(s, dt); max = Math.max(max, s.yaw) }); return [s.yaw, max] }
    for (const fps of [30, 60, 144]) { const [y, m] = t(fps); expect(y).toBeCloseTo(1, 2); expect(m).toBeLessThanOrEqual(1.0001) }
  })
  it('bob eases out on stop and lean stays within 0.8 degrees', () => {
    const s = createPlayer(0, 0)
    run(1, 60, (dt) => { s.vx = MOVE.SPEED; s.vz = 0; moveWithCollision(s, dt, open); stepBob(s, dt); expect(Math.abs(s.roll)).toBeLessThanOrEqual(MOVE.LEAN_MAX + 1e-9) })
    expect(s.bobAmp).toBeGreaterThan(0.9)
    s.vx = 0
    run(1, 60, (dt) => { moveWithCollision(s, dt, open); stepBob(s, dt) })
    expect(s.bobAmp).toBeLessThan(0.01)
  })
  it('glide arrives at the final point and stops', () => {
    const s = createPlayer(0, 0)
    const g: Glide = { pts: [3, 0, 3, 4], i: 0, finalYaw: null, arrived: false }
    for (let i = 0; i < 600 && !g.arrived; i++) { glideSteer(s, g); const dt = 1 / 60; accelerateToward(s, g.arrived ? 0 : steer.tx, g.arrived ? 0 : steer.tz, dt); moveWithCollision(s, dt, open) }
    expect(g.arrived).toBe(true)
  })
})
