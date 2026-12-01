/** Watch mode maths (pure, no three.js): where a cabinet's screen is, the straight camera zoom to it, and the eased interpolation. */
import type { CabKind } from './kinds'
import { SURF } from './kinds'
import { bezelWindow } from './layout'
import { wrapPi } from './movement'

export const WATCH = {
  DIST: 0.6, // camera distance from the screen centre, square-on (m)
  DURATION: 0.65, // eased zoom in / out (s)
  GROW: 0.35, // overlay grow / shrink (s, CSS)
  STRIP_H: 52, // control strip height (px)
} as const

const D2R = Math.PI / 180
const clamp01 = (v: number) => (v < 0 ? 0 : v > 1 ? 1 : v)
export const smoothstep = (t: number) => { const c = clamp01(t); return c * c * (3 - 2 * c) }

export interface ScreenFrame {
  cx: number; cy: number; cz: number // screen centre (world)
  nx: number; ny: number; nz: number // unit normal, pointing out of the screen toward the player
  w: number; h: number // visible picture size (m)
}

interface Local { z: number; y: number; ny: number; nz: number; w: number; h: number; x: number }

/** Upright cabinets (classic / deluxe): bezel edge from s1 (bottom) to b1 (top), tilted back by `tilt`. Mirrors cabinetGeo.upright(). */
const UPRIGHT = {
  classic: { d: 0.9, lowH: 0.9, panelAng: 21, step: 0.03, tilt: 8, lowFront: 0.14 },
  deluxe: { d: 1.0, lowH: 0.92, panelAng: 18, step: 0.03, tilt: 7, lowFront: 0.16 },
} as const
/** Tower cabinets (bike / cockpit / flight): s1 = (zt - 0.03, yTop0), tilt 8 deg. Mirrors cabinetGeo.towerProfile(). */
const TOWER = { bike: 0.86, cockpit: 0.9, flight: 0.9 } as const

function localScreen(kind: CabKind): Local {
  if (kind === 'hologram') { // floating flat screen, tilted back by 0.16 rad
    const S = SURF.hologram.bezel
    return { x: 0, y: 1.55, z: 0.05, ny: Math.sin(0.16), nz: Math.cos(0.16), w: S.w, h: S.l }
  }
  const S = SURF[kind].bezel
  let s1z: number, s1y: number, t: number
  if (kind === 'classic' || kind === 'deluxe') {
    const c = UPRIGHT[kind], ang = c.panelAng * D2R
    const lipTop = [c.d / 2, c.lowH + 0.12]
    const p1 = [lipTop[0] - Math.cos(ang) * SURF[kind].panel.l, lipTop[1] + Math.sin(ang) * SURF[kind].panel.l]
    s1z = p1[0] - c.step; s1y = p1[1]; t = c.tilt * D2R
  } else { s1z = -0.2 - 0.03; s1y = TOWER[kind]; t = 8 * D2R }
  const win = bezelWindow(S.w / S.l) // the lit picture inside the bezel art, as fractions of the bezel
  return { x: 0, y: s1y + (Math.cos(t) * S.l) / 2, z: s1z - (Math.sin(t) * S.l) / 2, ny: Math.sin(t), nz: Math.cos(t), w: win.fw * S.w, h: win.fh * S.l }
}

/** Screen of a placed cabinet: centre, outward unit normal and picture size, in world space. */
export function screenFrame(kind: CabKind, scale: number, px: number, pz: number, rotY: number): ScreenFrame {
  const L = localScreen(kind), sn = Math.sin(rotY), cs = Math.cos(rotY)
  const wx = (lx: number, lz: number) => lx * cs + lz * sn, wz = (lx: number, lz: number) => -lx * sn + lz * cs
  return {
    cx: px + wx(L.x * scale, L.z * scale), cy: L.y * scale, cz: pz + wz(L.x * scale, L.z * scale),
    nx: wx(0, L.nz), ny: L.ny, nz: wz(0, L.nz),
    w: L.w * scale, h: L.h * scale,
  }
}

/** Camera pose: ground position, eye height, yaw (camera forward = (-sin yaw, -cos yaw)), pitch and roll. */
export interface Pose { x: number; z: number; eye: number; yaw: number; pitch: number; roll: number }
export const makePose = (): Pose => ({ x: 0, z: 0, eye: 1.65, yaw: 0, pitch: 0, roll: 0 })

/** The straight, square-on viewing pose `dist` metres in front of the screen, looking along its normal. */
export function watchPose(f: ScreenFrame, dist: number = WATCH.DIST, out: Pose = makePose()): Pose {
  out.x = f.cx + f.nx * dist; out.z = f.cz + f.nz * dist; out.eye = f.cy + f.ny * dist
  out.yaw = Math.atan2(f.nx, f.nz); out.pitch = Math.asin(-f.ny); out.roll = 0
  return out
}

/** Eased interpolation: smoothstep on position, eye height, yaw (shortest way round), pitch and roll. Writes into `out`. */
export function lerpPose(a: Pose, b: Pose, t: number, out: Pose): Pose {
  const k = smoothstep(t)
  out.x = a.x + (b.x - a.x) * k; out.z = a.z + (b.z - a.z) * k; out.eye = a.eye + (b.eye - a.eye) * k
  out.yaw = a.yaw + wrapPi(b.yaw - a.yaw) * k
  out.pitch = a.pitch + (b.pitch - a.pitch) * k; out.roll = a.roll + (b.roll - a.roll) * k
  return out
}

/** The four corners of the screen picture (world xyz, 12 numbers): bottom-left, bottom-right, top-right, top-left as seen square-on. */
export function screenCorners(f: ScreenFrame, out: Float32Array | number[] = new Float32Array(12)): Float32Array | number[] {
  const hl = Math.hypot(f.nx, f.nz) || 1
  const rx = f.nz / hl, rz = -f.nx / hl // screen-right (horizontal)
  // up = n x right
  const ux = f.ny * rz, uy = f.nz * rx - f.nx * rz, uz = -f.ny * rx
  const hw = f.w / 2, hh = f.h / 2
  const sx = [-1, 1, 1, -1], sy = [-1, -1, 1, 1]
  for (let i = 0; i < 4; i++) {
    out[i * 3] = f.cx + rx * hw * sx[i] + ux * hh * sy[i]
    out[i * 3 + 1] = f.cy + uy * hh * sy[i]
    out[i * 3 + 2] = f.cz + rz * hw * sx[i] + uz * hh * sy[i]
  }
  return out
}

export interface PxRect { left: number; top: number; width: number; height: number }
/** Bounding box (CSS px) of points given in normalised device coordinates (x, y in -1..1, y up) for a view of w x h px. */
export function ndcToRect(ndc: ArrayLike<number>, n: number, w: number, h: number): PxRect {
  let x0 = Infinity, y0 = Infinity, x1 = -Infinity, y1 = -Infinity
  for (let i = 0; i < n; i++) {
    const x = (ndc[i * 2] * 0.5 + 0.5) * w, y = (-ndc[i * 2 + 1] * 0.5 + 0.5) * h
    if (x < x0) x0 = x; if (x > x1) x1 = x; if (y < y0) y0 = y; if (y > y1) y1 = y
  }
  return { left: x0, top: y0, width: Math.max(40, x1 - x0), height: Math.max(24, y1 - y0) }
}
