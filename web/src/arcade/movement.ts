/** Frame-rate independent first-person movement physics (pure, no three.js). */
const SPEED = 5.2 // single constant walking speed, m/s (no run key); same as the Mac app
export const MOVE = {
  SPEED,
  ACCEL: SPEED / 0.18, // full speed in ~0.18 s
  FRICTION: SPEED / 0.15, // stop in ~0.15 s
  STEP: 0.75, // one footfall every 0.75 m
  BOB_V: 0.035, // bounce amplitude (zero to peak), m
  BOB_H: 0.01, // lateral sway, m
  ROLL_GAIT: (0.3 * Math.PI) / 180, // gait roll
  LEAN_MAX: (0.6 * Math.PI) / 180, // hard cap on total roll (gait roll + strafe/turn lean)
  SPRING: 14, // yaw critically damped spring rate
  TURN_RATE: 2.2,
  EYE: 1.65,
  DT_MAX: 1 / 30,
} as const

export interface PlayerState {
  x: number; z: number; vx: number; vz: number
  yaw: number; yawVel: number; yawTarget: number
  dist: number; moved: number; bobAmp: number; bobX: number; bobY: number; roll: number; lean: number
}
export function createPlayer(x = 0, z = 1.2, yaw = Math.PI): PlayerState {
  return { x, z, vx: 0, vz: 0, yaw, yawVel: 0, yawTarget: yaw, dist: 0, moved: 0, bobAmp: 0, bobX: 0, bobY: 0, roll: 0, lean: 0 }
}
const TWO_PI = Math.PI * 2
export const wrapPi = (a: number) => a - TWO_PI * Math.floor((a + Math.PI) / TWO_PI)
const clamp = (v: number, a: number, b: number) => (v < a ? a : v > b ? b : v)

/** Accelerate toward a target velocity at a constant rate. */
export function accelerateToward(s: PlayerState, tx: number, tz: number, dt: number) {
  const dx = tx - s.vx, dz = tz - s.vz, len = Math.hypot(dx, dz), step = MOVE.ACCEL * dt
  if (len <= step) { s.vx = tx; s.vz = tz } else { s.vx += (dx / len) * step; s.vz += (dz / len) * step }
}
export function applyFriction(s: PlayerState, dt: number) {
  const sp = Math.hypot(s.vx, s.vz)
  if (sp < 1e-6) { s.vx = s.vz = 0; return }
  const k = Math.max(0, sp - MOVE.FRICTION * dt) / sp
  s.vx *= k; s.vz *= k
}

/** Exact critically damped spring step; yaw follows yawTarget with inertia. */
export function stepYaw(s: PlayerState, dt: number) {
  const k = MOVE.SPRING, delta = s.yaw - s.yawTarget, b = s.yawVel + k * delta, e = Math.exp(-k * dt)
  s.yaw = s.yawTarget + (delta + b * dt) * e
  s.yawVel = (b - k * (delta + b * dt)) * e
}

const PROBE = 0.12
const DIRS = Array.from({ length: 8 }, (_, i) => [Math.cos((i * Math.PI) / 4), Math.sin((i * Math.PI) / 4)] as const)
export const contact = { nx: 0, nz: 0 }
function contactNormal(px: number, pz: number, vx: number, vz: number, walk: (x: number, z: number) => boolean) {
  let nx = 0, nz = 0
  for (let i = 0; i < 8; i++) if (!walk(px + DIRS[i][0] * PROBE, pz + DIRS[i][1] * PROBE)) { nx -= DIRS[i][0]; nz -= DIRS[i][1] }
  let l = Math.hypot(nx, nz)
  if (l < 1e-6) { nx = -vx; nz = -vz; l = Math.hypot(nx, nz) || 1 }
  contact.nx = nx / l; contact.nz = nz / l
}

/** Move by velocity; on contact, slide by projecting velocity onto the contact tangent. Returns true on contact. */
export function moveWithCollision(s: PlayerState, dt: number, walk: (x: number, z: number) => boolean): boolean {
  const ox = s.x, oz = s.z
  const dx = s.vx * dt, dz = s.vz * dt
  let hit = false
  if (walk(s.x + dx, s.z + dz)) { s.x += dx; s.z += dz } else {
    hit = true
    let lo = 0, hi = 1
    for (let i = 0; i < 6; i++) { const m = (lo + hi) / 2; if (walk(s.x + dx * m, s.z + dz * m)) lo = m; else hi = m }
    s.x += dx * lo; s.z += dz * lo
    contactNormal(s.x + dx * hi, s.z + dz * hi, s.vx, s.vz, walk)
    const d = s.vx * contact.nx + s.vz * contact.nz
    if (d < 0) { s.vx -= d * contact.nx; s.vz -= d * contact.nz }
    const rem = (1 - lo) * dt
    const sx = s.vx * rem, sz = s.vz * rem
    if (walk(s.x + sx, s.z + sz)) { s.x += sx; s.z += sz }
    else if (walk(s.x + sx, s.z)) { s.x += sx; s.vz = 0 }
    else if (walk(s.x, s.z + sz)) { s.z += sz; s.vx = 0 }
    else { s.vx = 0; s.vz = 0 }
  }
  s.moved = Math.hypot(s.x - ox, s.z - oz)
  return hit
}

/** Bounce profile in [-0.56, 1]: peak at mid-stance, shallow rounded trough so the dip at heel strike stays soft. */
export const bounce = (sn: number) => sn * (0.78 + 0.22 * sn)

/** Stride-tied bounce gait (one bounce per footfall), lateral sway and a tiny roll; all fade with speed. Total roll <= 0.6 degrees. */
export function stepBob(s: PlayerState, dt: number) {
  s.dist += s.moved
  const speed = dt > 0 ? s.moved / dt : 0
  const target = Math.min(1, speed / MOVE.SPEED)
  s.bobAmp += (target - s.bobAmp) * (1 - Math.exp(-(target > s.bobAmp ? 10 : 7) * dt))
  const ph = (TWO_PI * s.dist) / MOVE.STEP
  s.bobY = MOVE.BOB_V * s.bobAmp * bounce(Math.sin(ph))
  s.bobX = MOVE.BOB_H * s.bobAmp * Math.sin(ph / 2)
  const sy = Math.sin(s.yaw), cy = Math.cos(s.yaw)
  const lat = s.vx * cy - s.vz * sy // component along camera-right
  const raw = -(lat / MOVE.SPEED) * MOVE.LEAN_MAX * 0.5 + clamp(s.yawVel / 2.5, -1, 1) * MOVE.LEAN_MAX * 0.3
  s.lean += (clamp(raw, -MOVE.LEAN_MAX * 0.55, MOVE.LEAN_MAX * 0.55) - s.lean) * (1 - Math.exp(-8 * dt))
  s.roll = clamp(s.lean + MOVE.ROLL_GAIT * s.bobAmp * Math.sin(ph / 2 + 0.6), -MOVE.LEAN_MAX, MOVE.LEAN_MAX)
}

/** Arrive steering along a polyline: same physics, desired velocity eases to zero at the end. */
export interface Glide { pts: number[]; i: number; finalYaw: number | null; arrived: boolean }
export const steer = { tx: 0, tz: 0 }
export function glideSteer(s: PlayerState, g: Glide) {
  steer.tx = 0; steer.tz = 0
  while (g.i < g.pts.length / 2) {
    const px = g.pts[g.i * 2], pz = g.pts[g.i * 2 + 1]
    const dx = px - s.x, dz = pz - s.z, d = Math.hypot(dx, dz)
    const last = g.i === g.pts.length / 2 - 1
    if (!last && d < 0.8) { g.i++; continue }
    if (last && d < 0.05) { g.arrived = true; return }
    const brake = Math.sqrt(2 * MOVE.ACCEL * 0.8 * d)
    const sp = Math.min(MOVE.SPEED, last ? Math.max(brake, 0.2) : MOVE.SPEED)
    steer.tx = (dx / d) * sp; steer.tz = (dz / d) * sp
    return
  }
  g.arrived = true
}

/**
 * Keyboard state with a minimum press length: a key that goes down and up inside one frame (a tap, or a synthetic
 * key event pair) still moves for TAP_MIN seconds of simulated time in total. Repeated taps accumulate up to TAP_CAP.
 */
export const TAP_MIN = 0.25
export const TAP_CAP = 2
export interface KeyState { held: Set<string>; since: Map<string, number>; budget: Map<string, number> }
export const createKeys = (): KeyState => ({ held: new Set(), since: new Map(), budget: new Map() })
export function keyDown(s: KeyState, code: string, nowMs: number) {
  if (s.held.has(code)) return
  s.held.add(code); s.since.set(code, nowMs)
}
export function keyUp(s: KeyState, code: string, nowMs: number) {
  if (!s.held.delete(code)) return
  const held = Math.max(0, (nowMs - (s.since.get(code) ?? nowMs)) / 1000)
  if (held < TAP_MIN) s.budget.set(code, Math.min(TAP_CAP, (s.budget.get(code) ?? 0) + TAP_MIN - held))
}
export const keyActive = (s: KeyState, code: string) => s.held.has(code) || (s.budget.get(code) ?? 0) > 0
/** Spend remaining tap time (simulated seconds) for keys that are no longer held. */
export function keyTick(s: KeyState, dt: number) {
  if (s.budget.size === 0) return // no iterator allocation on the common path
  for (const [c, b] of s.budget) { if (s.held.has(c)) continue; const nb = b - dt; if (nb <= 0) s.budget.delete(c); else s.budget.set(c, nb) }
}
export function keyClear(s: KeyState) { s.held.clear(); s.since.clear(); s.budget.clear() }
const KEY_ALIAS: Record<string, string> = { w: 'KeyW', a: 'KeyA', s: 'KeyS', d: 'KeyD', q: 'KeyQ', e: 'KeyE', arrowup: 'ArrowUp', arrowdown: 'ArrowDown', arrowleft: 'ArrowLeft', arrowright: 'ArrowRight' }
const CODES = new Set(Object.values(KEY_ALIAS))
/** Resolve a KeyboardEvent to one of our key codes; falls back to `key` for synthetic events that carry no `code`. */
export function keyCodeOf(e: { code?: string; key?: string }): string | null {
  if (e.code && CODES.has(e.code)) return e.code
  const k = e.key?.toLowerCase()
  return k && KEY_ALIAS[k] ? KEY_ALIAS[k] : null
}

/** Patrons stroll: maps the six look speeds (1.05..1.5) onto 0.55..0.85 m/s. */
export const PATRON_SPEED = { MIN: 0.55, MAX: 0.85 } as const
export function patronSpeed(lookSpeed: number): number {
  const t = clamp((lookSpeed - 1.05) / (1.5 - 1.05), 0, 1)
  return PATRON_SPEED.MIN + t * (PATRON_SPEED.MAX - PATRON_SPEED.MIN)
}
