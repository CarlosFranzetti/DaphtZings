import { describe, expect, it } from 'vitest'
import { MOVE, PATRON_SPEED, patronSpeed, TAP_MIN, bounce, createKeys, keyActive, keyCodeOf, keyDown, keyTick, keyUp, steer, accelerateToward, applyFriction, createPlayer, glideSteer, moveWithCollision, stepBob, stepYaw, type Glide } from './movement'

const open = () => true
function run(seconds: number, fps: number, f: (dt: number) => void) { const n = Math.round(seconds * fps); for (let i = 0; i < n; i++) f(1 / fps) }

describe('movement', () => {
  it('is 5.2 m/s, reaches full speed in ~0.18 s and stops in ~0.15 s', () => {
    expect(MOVE.SPEED).toBe(5.2)
    const s = createPlayer(0, 0)
    run(0.12, 120, (dt) => accelerateToward(s, MOVE.SPEED, 0, dt))
    expect(s.vx).toBeLessThan(MOVE.SPEED)
    run(0.07, 120, (dt) => accelerateToward(s, MOVE.SPEED, 0, dt))
    expect(s.vx).toBeCloseTo(MOVE.SPEED, 1)
    run(0.16, 120, (dt) => applyFriction(s, dt))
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
  it('bounce gait: ~3.5 cm, one bounce per 0.75 m step, soft bottom, ~1 cm sway, roll <= 0.6 degrees', () => {
    const s = createPlayer(0, 0)
    let maxY = -1, minY = 1, maxX = 0, maxR = 0
    const crossings: number[] = []
    let prev = 0
    run(2, 120, (dt) => {
      s.vx = MOVE.SPEED; s.vz = 0; moveWithCollision(s, dt, open); stepBob(s, dt)
      if (s.bobAmp > 0.98) { maxY = Math.max(maxY, s.bobY); minY = Math.min(minY, s.bobY); maxX = Math.max(maxX, Math.abs(s.bobX)); if (prev < 0 && s.bobY >= 0) crossings.push(s.dist) }
      maxR = Math.max(maxR, Math.abs(s.roll)); prev = s.bobY
    })
    expect(maxY).toBeGreaterThan(0.033); expect(maxY).toBeLessThanOrEqual(0.0351)
    expect(-minY).toBeLessThan(maxY * 0.65) // trough is shallower than the peak
    expect(maxX).toBeGreaterThan(0.009); expect(maxX).toBeLessThanOrEqual(0.0101)
    expect(maxR).toBeLessThanOrEqual((0.6 * Math.PI) / 180 + 1e-9)
    for (let i = 1; i < crossings.length; i++) expect(crossings[i] - crossings[i - 1]).toBeCloseTo(MOVE.STEP, 1)
    expect(bounce(1)).toBe(1)
  })
  it('bob eases out on stop and roll stays within 0.6 degrees', () => {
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

  it('a key tap (down+up in one tick) still moves for at least TAP_MIN seconds of sim time', () => {
    const k = createKeys()
    keyDown(k, 'KeyW', 1000); keyUp(k, 'KeyW', 1000)
    expect(keyActive(k, 'KeyW')).toBe(true)
    let t = 0
    while (keyActive(k, 'KeyW') && t < 5) { keyTick(k, 1 / 30); t += 1 / 30 }
    expect(t).toBeGreaterThanOrEqual(TAP_MIN - 1 / 30)
    expect(t).toBeLessThan(TAP_MIN + 1 / 20)
    const s = createPlayer(0, 0)
    keyDown(k, 'KeyW', 0); keyUp(k, 'KeyW', 0)
    for (let i = 0; i < 40 && keyActive(k, 'KeyW'); i++) { accelerateToward(s, MOVE.SPEED, 0, 1 / 30); moveWithCollision(s, 1 / 30, open); keyTick(k, 1 / 30) }
    expect(s.x).toBeGreaterThan(0.3)
  })
  it('40 quick taps accumulate (capped) and long holds are not extended', () => {
    const k = createKeys()
    for (let i = 0; i < 40; i++) { keyDown(k, 'KeyW', i); keyUp(k, 'KeyW', i) }
    let t = 0
    while (keyActive(k, 'KeyW') && t < 10) { keyTick(k, 1 / 30); t += 1 / 30 }
    expect(t).toBeGreaterThan(1.5)
    expect(t).toBeLessThanOrEqual(2.1)
    keyDown(k, 'KeyS', 0); keyUp(k, 'KeyS', 600) // held 0.6 s: no extra time
    expect(keyActive(k, 'KeyS')).toBe(false)
  })
  it('resolves key events without a code (synthetic) and ignores other keys', () => {
    expect(keyCodeOf({ code: 'KeyW' })).toBe('KeyW')
    expect(keyCodeOf({ key: 'w' })).toBe('KeyW')
    expect(keyCodeOf({ key: 'W' })).toBe('KeyW')
    expect(keyCodeOf({ key: 'ArrowUp' })).toBe('ArrowUp')
    expect(keyCodeOf({ key: 'x', code: 'KeyX' })).toBeNull()
  })
})

describe('patrons', () => {
  it('stroll at 0.55..0.85 m/s whatever the look speed', () => {
    for (const s of [0, 1.05, 1.2, 1.35, 1.5, 3]) { const v = patronSpeed(s); expect(v).toBeGreaterThanOrEqual(PATRON_SPEED.MIN); expect(v).toBeLessThanOrEqual(PATRON_SPEED.MAX) }
    expect(patronSpeed(1.05)).toBeCloseTo(0.55); expect(patronSpeed(1.5)).toBeCloseTo(0.85)
    expect(patronSpeed(1.4)).toBeGreaterThan(patronSpeed(1.2))
  })
  it('the player walks faster than the fastest patron by a wide margin', () => { expect(MOVE.SPEED / PATRON_SPEED.MAX).toBeGreaterThan(5) })
})
