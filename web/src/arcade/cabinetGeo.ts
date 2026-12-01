import * as THREE from 'three'
import { mergeGeometries } from 'three/examples/jsm/utils/BufferGeometryUtils.js'
import { RECT, bezelWindow, type Rect } from './layout'
import { DIMS, DOOR_ASPECT, MQ_ASPECT, PANEL_ITEMS, SURF, type CabKind } from './kinds'

/** Shader material kinds (see Cabinets.tsx). */
export const K = { BODY: 0, ART: 1, EMIT_ART: 2, EMIT_B: 3, CHROME: 4, BLACK: 5, ACC: 6, AMBER: 7, RED: 8, YELLOW: 9, WHITE: 10, BLUE: 11, SIDE: 12, TMOLD: 13, DARK: 14 }
const BTN = [K.RED, K.YELLOW, K.BLUE, K.WHITE]
const D2R = Math.PI / 180
const SOLID: Rect = [0, 0, 0.01, 0.01]
type P2 = [number, number] // [z, y] in cabinet side profile

const tmpV = new THREE.Vector3(), tmpQ = new THREE.Quaternion(), tmpE = new THREE.Euler(), one = new THREE.Vector3(1, 1, 1)
const M = (x: number, y: number, z: number, rx = 0, ry = 0, rz = 0) => new THREE.Matrix4().compose(tmpV.set(x, y, z), tmpQ.setFromEuler(tmpE.set(rx, ry, rz)), one)

function finish(g: THREE.BufferGeometry, kind: number, rect: Rect, m?: THREE.Matrix4, part = -1) {
  const ng = g.index ? g.toNonIndexed() : g
  if (m) ng.applyMatrix4(m)
  for (const n of Object.keys(ng.attributes)) if (n !== 'position' && n !== 'normal' && n !== 'uv') ng.deleteAttribute(n)
  const uv = ng.attributes.uv
  for (let i = 0; i < uv.count; i++) uv.setXY(i, rect[0] + uv.getX(i) * (rect[2] - rect[0]), rect[1] + (1 - uv.getY(i)) * (rect[3] - rect[1]))
  const n = ng.attributes.position.count
  ng.setAttribute('aKind', new THREE.BufferAttribute(new Float32Array(n).fill(kind), 1))
  ng.setAttribute('aPart', new THREE.BufferAttribute(new Float32Array(n).fill(part), 1))
  return ng
}
const box = (w: number, h: number, d: number, kind: number, x: number, y: number, z: number, rx = 0, ry = 0, rz = 0, part = -1) => finish(new THREE.BoxGeometry(w, h, d), kind, SOLID, M(x, y, z, rx, ry, rz), part)
const quad = (w: number, h: number, kind: number, rect: Rect, x: number, y: number, z: number, rx = 0, ry = 0) => finish(new THREE.PlaneGeometry(w, h), kind, rect, M(x, y, z, rx, ry, 0))
const cyl = (rt: number, rb: number, h: number, seg: number, kind: number, x: number, y: number, z: number, rx = 0, ry = 0, rz = 0, part = -1) => finish(new THREE.CylinderGeometry(rt, rb, h, seg), kind, SOLID, M(x, y, z, rx, ry, rz), part)
const sph = (r: number, kind: number, x: number, y: number, z: number, part = -1) => finish(new THREE.SphereGeometry(r, 12, 8), kind, SOLID, M(x, y, z), part)
const tor = (R: number, r: number, kind: number, x: number, y: number, z: number, rx = 0, ry = 0, rz = 0) => finish(new THREE.TorusGeometry(R, r, 6, 24), kind, SOLID, M(x, y, z, rx, ry, rz))

function edgeQuad(p0: P2, p1: P2, w: number, off: number, kind: number, rect: Rect, sub?: { fx: number; fy: number; fw: number; fh: number }) {
  const dz = p1[0] - p0[0], dy = p1[1] - p0[1], len = Math.hypot(dz, dy), a = Math.atan2(dz, dy)
  const nz = dy / len, ny = -dz / len
  let t = 0.5, lx = 0, qw = w, ql = len, r = rect
  if (sub) {
    t = 1 - (sub.fy + sub.fh / 2); lx = (sub.fx + sub.fw / 2 - 0.5) * w; qw = w * sub.fw; ql = len * sub.fh
    const du = rect[2] - rect[0], dv = rect[3] - rect[1]
    r = [rect[0] + sub.fx * du, rect[1] + sub.fy * dv, rect[0] + (sub.fx + sub.fw) * du, rect[1] + (sub.fy + sub.fh) * dv]
  }
  return quad(qw, ql, kind, r, lx, p0[1] + dy * t + ny * off, p0[0] + dz * t + nz * off, a)
}

/** Extruded side profile (z,y) of a given width: beveled body; flat sides show the side art. */
function body(profile: P2[], width: number, bv = 0.012) {
  const shape = new THREE.Shape()
  profile.forEach(([z, y], i) => (i ? shape.lineTo(z, y) : shape.moveTo(z, y)))
  let g: THREE.BufferGeometry = new THREE.ExtrudeGeometry(shape, { depth: width - 2 * bv, bevelEnabled: true, bevelThickness: bv, bevelSize: bv, bevelOffset: -bv, bevelSegments: 2, steps: 1, curveSegments: 1 })
  g.translate(0, 0, -(width - 2 * bv) / 2); g.rotateY(-Math.PI / 2)
  if (g.index) g = g.toNonIndexed()
  g.computeVertexNormals()
  const pos = g.attributes.position, nor = g.attributes.normal, uv = g.attributes.uv
  const kind = new Float32Array(pos.count)
  for (let i = 0; i < pos.count; i++) {
    if (Math.abs(nor.getX(i)) > 0.9) {
      kind[i] = K.SIDE // procedural side art + wear in the shader (see Cabinets.tsx)
      uv.setXY(i, 0, 0)
    } else { kind[i] = K.BODY; uv.setXY(i, 0, 0) }
  }
  for (const n of Object.keys(g.attributes)) if (n !== 'position' && n !== 'normal' && n !== 'uv') g.deleteAttribute(n)
  g.setAttribute('aKind', new THREE.BufferAttribute(kind, 1))
  g.setAttribute('aPart', new THREE.BufferAttribute(new Float32Array(pos.count).fill(-1), 1))
  return g
}

/** T-molding: coloured plastic strip (the cabinet's accent colour), only faintly lit. */
const tm = (w: number, h: number, d: number, x: number, y: number, z: number, rx = 0) => box(w, h, d, K.TMOLD, x, y, z, rx)

/** Controls placed on a sloped edge (lip p0 -> rear p1). */
function controls(kind: CabKind, p0: P2, p1: P2, w: number, lift = 0.003): THREE.BufferGeometry[] {
  const out: THREE.BufferGeometry[] = []
  const dz = p1[0] - p0[0], dy = p1[1] - p0[1], len = Math.hypot(dz, dy)
  const nz = dy / len, ny = -dz / len, b = Math.atan2(nz, ny)
  const at = (u: number, s: number, off: number): [number, number, number] => [(u - 0.5) * w, p0[1] + dy * s + ny * off, p0[0] + dz * s + nz * off]
  PANEL_ITEMS[kind].forEach((it, i) => {
    if (it.t === 'stick') {
      let p = at(it.u, it.s, lift + 0.004); out.push(cyl(0.034, 0.038, 0.008, 14, K.BLACK, ...p, b)) // base plate
      p = at(it.u, it.s, lift + 0.011); out.push(cyl(0.022, 0.026, 0.012, 12, K.DARK, ...p, b)) // dust washer
      p = at(it.u, it.s, 0.055); out.push(cyl(0.007, 0.007, 0.1, 8, K.CHROME, ...p, b))
      p = at(it.u, it.s, 0.115); out.push(sph(0.025, K.RED, ...p))
    } else if (it.t === 'btn') {
      let p = at(it.u, it.s, lift + 0.003); out.push(cyl(0.03, 0.03, 0.006, 16, K.ACC, ...p, b))
      p = at(it.u, it.s, lift + 0.014); out.push(cyl(0.021, 0.023, 0.018, 14, BTN[it.c ?? 0], ...p, b, 0, 0, i)) // part index: can be hidden per cabinet
    } else { // holstered light gun: cradle, pistol (slide, barrel, grip, trigger guard, sight) and a coiled cable
      const x = (it.u - 0.5) * w, c0 = at(it.u, it.s, 0.0)
      out.push(box(0.11, 0.05, 0.22, K.BLACK, ...at(it.u, it.s, 0.025), b)) // cradle
      out.push(box(0.012, 0.075, 0.2, K.DARK, x - 0.05, c0[1] + ny * 0.07, c0[2] + nz * 0.07, b), box(0.012, 0.075, 0.2, K.DARK, x + 0.05, c0[1] + ny * 0.07, c0[2] + nz * 0.07, b))
      out.push(box(0.042, 0.05, 0.19, K.ACC, ...at(it.u, it.s, 0.085), b)) // slide / body
      out.push(cyl(0.013, 0.013, 0.1, 8, K.BLACK, x, c0[1] + ny * 0.085, c0[2] + nz * 0.085 - 0.13, b + Math.PI / 2, 0, 0)) // barrel
      const g = at(it.u, it.s, 0.075); out.push(box(0.04, 0.1, 0.05, K.BLACK, g[0], g[1] - 0.012, g[2] + 0.07, b + 0.35)) // grip
      out.push(box(0.012, 0.03, 0.05, K.DARK, ...at(it.u, it.s, 0.05).map((v, k) => (k === 2 ? v + 0.03 : v)) as [number, number, number], b)) // trigger guard
      out.push(box(0.012, 0.012, 0.03, K.RED, ...at(it.u, it.s, 0.115).map((v, k) => (k === 2 ? v - 0.08 : v)) as [number, number, number], b)) // front sight
      out.push(cyl(0.006, 0.006, 0.42, 6, K.BLACK, x, 0.78, c0[2] + 0.02)) // tether
    }
  })
  if (kind === 'classic' || kind === 'deluxe') { // 1P / 2P start buttons (lit) and a worn panel edge
    for (const sx of [-0.07, 0.07]) { let p = at(0.5 + sx / w * 0.9, 0.84, lift + 0.003); out.push(cyl(0.017, 0.017, 0.005, 12, K.ACC, ...p, b)); p = at(0.5 + sx / w * 0.9, 0.84, lift + 0.011); out.push(cyl(0.013, 0.015, 0.012, 12, K.AMBER, ...p, b)) }
  }
  return out
}
/** Thin bar along a sloped edge (side rails of a control panel etc). */
function slopeBar(p0: P2, p1: P2, x: number, t: number, kind: number, off = 0.004) {
  const dz = p1[0] - p0[0], dy = p1[1] - p0[1], len = Math.hypot(dz, dy), nz = dy / len, ny = -dz / len
  return box(t, t, len, kind, x, (p0[1] + p1[1]) / 2 + ny * off, (p0[0] + p1[0]) / 2 + nz * off, Math.atan2(nz, ny))
}

/** Real coin door: lit coin entries, return buttons, lock, lower cash-box door seams. */
function coinDoor(w: number, zl: number, kickH: number, out: THREE.BufferGeometry[]) {
  const dw = 0.26, dh = dw / DOOR_ASPECT, dy = 0.5 + dh / 2 - 0.02
  out.push(quad(dw, dh, K.ART, RECT.door, 0, dy, zl + 0.003, 0))
  for (const sx of [-1, 1]) {
    out.push(box(0.075, 0.016, 0.018, K.CHROME, sx * 0.055, dy + dh * 0.2 + 0.065, zl + 0.01), box(0.075, 0.016, 0.018, K.CHROME, sx * 0.055, dy + dh * 0.2 - 0.065, zl + 0.01), box(0.012, 0.04, 0.006, K.AMBER, sx * 0.055, dy + dh * 0.22, zl + 0.008)) // coin entry frame + lit slot
    out.push(cyl(0.011, 0.011, 0.012, 10, sx < 0 ? K.RED : K.YELLOW, sx * 0.055, dy - dh * 0.3, zl + 0.012, Math.PI / 2)) // credit button
  }
  out.push(cyl(0.014, 0.014, 0.01, 10, K.CHROME, 0, dy - dh * 0.46, zl + 0.01, Math.PI / 2), box(0.004, 0.012, 0.004, K.DARK, 0, dy - dh * 0.46, zl + 0.016))
  out.push(box(w - 0.03, kickH, 0.006, K.BLACK, 0, kickH / 2, zl + 0.003)) // kick plate
  for (const yy of [0.2, 0.5 - 0.02]) out.push(box(w - 0.08, 0.004, 0.004, K.DARK, 0, yy, zl + 0.004)) // cash-box door seams
  for (const sx of [-1, 1]) out.push(box(0.004, 0.3, 0.004, K.DARK, sx * (w / 2 - 0.04), 0.35, zl + 0.004))
}

interface UprightCfg { w: number; d: number; lowFront: number; lowH: number; panelAng: number; step: number; tilt: number; hood: number; guns: boolean; kind: CabKind }

/** Upright cabinet: toe-kick, recessed coin door, overhanging control panel, angled monitor, marquee hood that overhangs the bezel and a slanted rear. */
function upright(c: UprightCfg): THREE.BufferGeometry[] {
  const S = SURF[c.kind]
  const zf = c.d / 2, zb = -c.d / 2, zl = zf - c.lowFront, yl = c.lowH
  const lipBot: P2 = [zf, yl + 0.05], lipTop: P2 = [zf, yl + 0.12]
  const ang = c.panelAng * D2R
  const p1: P2 = [lipTop[0] - Math.cos(ang) * S.panel.l, lipTop[1] + Math.sin(ang) * S.panel.l]
  const s1: P2 = [p1[0] - c.step, p1[1]]
  const t = c.tilt * D2R
  const b1: P2 = [s1[0] - Math.sin(t) * S.bezel.l, s1[1] + Math.cos(t) * S.bezel.l]
  const hoodOut: P2 = [b1[0] + c.hood, b1[1] + 0.05]
  const mqW = c.w - 0.04, mqLen = mqW / MQ_ASPECT, mt = 3 * D2R
  const m1: P2 = [hoodOut[0] - Math.sin(mt) * mqLen, hoodOut[1] + Math.cos(mt) * mqLen]
  const top = m1[1] + 0.01
  const toe = 0.04
  const profile: P2[] = [[zb, 0], [zl - toe, 0], [zl - toe, 0.1], [zl, 0.1], [zl, yl], lipBot, lipTop, p1, s1, b1, hoodOut, m1, [m1[0] - 0.02, top], [m1[0] - 0.16, top], [zb, yl + 0.36]]
  const out: THREE.BufferGeometry[] = [body(profile, c.w)]
  out.push(edgeQuad(hoodOut, m1, mqW, 0.003, K.EMIT_ART, RECT.marquee))
  out.push(edgeQuad(s1, b1, S.bezel.w, 0.003, K.ART, RECT.bezel))
  const win = bezelWindow(S.bezel.w / S.bezel.l)
  out.push(edgeQuad(s1, b1, S.bezel.w, 0.006, K.EMIT_ART, RECT.bezel, win))
  out.push(edgeQuad(lipTop, p1, S.panel.w, 0.002, K.ART, RECT.panel))
  out.push(...controls(c.kind, lipTop, p1, S.panel.w))
  coinDoor(c.w, zl, 0.2, out)
  // control panel: chrome front lip, side rails, under-panel shadow bar, T-molding up the front edges and around the hood
  out.push(box(c.w - 0.01, 0.014, 0.016, K.CHROME, 0, lipTop[1] + 0.002, zf + 0.004))
  for (const sx of [-1, 1]) out.push(slopeBar(lipTop, p1, sx * (S.panel.w / 2 + 0.006), 0.014, K.TMOLD))
  out.push(box(c.w - 0.04, 0.05, 0.14, K.DARK, 0, yl + 0.025, zl + 0.07))
  for (const sx of [-1, 1]) out.push(tm(0.014, yl - 0.1, 0.014, sx * (c.w / 2 - 0.004), 0.1 + (yl - 0.1) / 2, zl))
  out.push(tm(mqW + 0.02, 0.014, 0.016, 0, hoodOut[1], hoodOut[0] + 0.004))
  out.push(tm(mqW + 0.02, 0.014, 0.016, 0, m1[1], m1[0] + 0.002))
  for (const sx of [-1, 1]) out.push(tm(0.014, mqLen, 0.014, sx * (mqW / 2 + 0.008), (hoodOut[1] + m1[1]) / 2, (hoodOut[0] + m1[0]) / 2 + 0.004, mt))
  // bezel frame + speaker grille (slotted) under the hood
  out.push(box(mqW, 0.05, 0.02, K.BLACK, 0, b1[1] + 0.01, b1[0] + 0.03))
  for (let i = 0; i < 6; i++) out.push(box(mqW - 0.1, 0.004, 0.004, K.DARK, 0, b1[1] + 0.0 + (i - 2.5) * 0.007, b1[0] + 0.042))
  return out.filter((g) => g.attributes.position.count > 0)
}

function towerProfile(zb: number, zt: number, w: number, kind: CabKind, yTop0: number) {
  const S = SURF[kind]
  const s1: P2 = [zt - 0.03, yTop0]
  const t = 8 * D2R
  const b1: P2 = [s1[0] - Math.sin(t) * S.bezel.l, s1[1] + Math.cos(t) * S.bezel.l]
  const hoodOut: P2 = [b1[0] + 0.15, b1[1] + 0.05]
  const mqW = w - 0.04, mqLen = mqW / MQ_ASPECT
  const m1: P2 = [hoodOut[0] - Math.sin(3 * D2R) * mqLen, hoodOut[1] + Math.cos(3 * D2R) * mqLen]
  const top = m1[1] + 0.01
  const profile: P2[] = [[zb, 0], [zt, 0], [zt, yTop0 - 0.02], s1, b1, hoodOut, m1, [m1[0] - 0.02, top], [m1[0] - 0.16, top], [zb, yTop0 + 0.3]]
  const out: THREE.BufferGeometry[] = [body(profile, w)]
  out.push(edgeQuad(hoodOut, m1, mqW, 0.003, K.EMIT_ART, RECT.marquee))
  out.push(edgeQuad(s1, b1, S.bezel.w, 0.003, K.ART, RECT.bezel))
  out.push(edgeQuad(s1, b1, S.bezel.w, 0.006, K.EMIT_ART, RECT.bezel, bezelWindow(S.bezel.w / S.bezel.l)))
  out.push(tm(mqW + 0.02, 0.014, 0.016, 0, hoodOut[1], hoodOut[0] + 0.004), tm(mqW + 0.02, 0.014, 0.016, 0, m1[1], m1[0] + 0.002))
  for (const sx of [-1, 1]) out.push(tm(0.014, yTop0 - 0.1, 0.014, sx * (w / 2 - 0.004), 0.1 + (yTop0 - 0.1) / 2, zt))
  out.push(box(mqW, 0.05, 0.02, K.BLACK, 0, b1[1] + 0.01, b1[0] + 0.03))
  return { out, top }
}

function bike(): THREE.BufferGeometry[] {
  const w = 0.8
  const { out } = towerProfile(-0.625, -0.2, w, 'bike', 0.86)
  const zt = -0.2
  const dw = 0.24, dh = dw / DOOR_ASPECT
  out.push(quad(dw, dh, K.ART, RECT.door, 0.2, 0.3, zt + 0.003), quad(0.4, 0.4 / (SURF.bike.panel.w / SURF.bike.panel.l), K.ART, RECT.panel, -0.15, 0.5, zt + 0.003))
  out.push(box(0.01, 0.04, 0.006, K.AMBER, 0.2 - 0.05, 0.3 + dh * 0.22, zt + 0.006), box(0.01, 0.04, 0.006, K.AMBER, 0.2 + 0.05, 0.3 + dh * 0.22, zt + 0.006))
  out.push(box(0.66, 0.1, 0.9, K.BODY, 0, 0.05, 0.2), box(0.7, 0.012, 0.012, K.EMIT_B, 0, 0.04, 0.66))
  out.push(box(0.3, 0.36, 0.5, K.BLACK, 0, 0.28, 0.16)) // engine
  out.push(box(0.28, 0.2, 0.42, K.ACC, 0, 0.64, 0.02, 0.12)) // tank
  out.push(box(0.46, 0.32, 0.24, K.BODY, 0, 0.66, -0.12, -0.3)) // fairing
  out.push(box(0.16, 0.05, 0.02, K.EMIT_B, 0, 0.62, -0.25)) // headlight
  out.push(box(0.26, 0.09, 0.46, K.BLACK, 0, 0.62, 0.3)) // seat
  out.push(box(0.22, 0.12, 0.24, K.ACC, 0, 0.72, 0.56, -0.2), box(0.16, 0.03, 0.01, K.RED, 0, 0.72, 0.69))
  out.push(cyl(0.012, 0.012, 0.72, 8, K.CHROME, 0, 0.84, -0.04, 0, 0, Math.PI / 2))
  for (const sx of [-1, 1]) out.push(cyl(0.018, 0.018, 0.12, 8, K.BLACK, sx * 0.34, 0.84, -0.04, 0, 0, Math.PI / 2), box(0.1, 0.02, 0.16, K.CHROME, sx * 0.24, 0.26, 0.3))
  for (const sx of [-1, 1]) out.push(cyl(0.02, 0.02, 0.07, 10, BTN[sx > 0 ? 0 : 2], sx * 0.3, 0.86, -0.04, 0, 0, Math.PI / 2, sx > 0 ? 0 : 1))
  return out
}

/** Sit-down cabinet. `fly`: yoke + throttle (flight games); otherwise bucket seat, wheel, pedals and shifter (driving games). */
function cockpit(fly: boolean): THREE.BufferGeometry[] {
  const kind: CabKind = fly ? 'flight' : 'cockpit'
  const w = 0.95
  const { out } = towerProfile(-0.625, -0.2, w, kind, 0.9)
  // dash console with panel art
  const S = SURF[kind], ang = 20 * D2R
  const lip: P2 = [0.2, 0.5], rear: P2 = [lip[0] - Math.cos(ang) * S.panel.l, lip[1] + Math.sin(ang) * S.panel.l]
  out.push(body([[-0.2, 0], [0.2, 0], [0.2, 0.5], rear, [-0.2, rear[1]]], 0.84))
  out.push(edgeQuad(lip, rear, S.panel.w, 0.002, K.ART, RECT.panel), ...controls(kind, lip, rear, S.panel.w))
  out.push(box(0.84, 0.014, 0.016, K.CHROME, 0, 0.504, 0.204), slopeBar(lip, rear, -0.4, 0.014, K.TMOLD), slopeBar(lip, rear, 0.4, 0.014, K.TMOLD))
  coinDoor(0.84, 0.2, 0.16, out)
  // floor deck + footwell, pedals
  out.push(body([[-0.2, 0], [0.62, 0], [0.62, 0.1], [0.2, 0.1]], 0.86))
  out.push(box(0.5, 0.012, 0.3, K.BLACK, 0, 0.115, 0.1))
  // seat: bucket with bolsters, headrest, slider rails
  out.push(box(0.46, 0.1, 0.44, K.ACC, 0, 0.3, 0.42), box(0.5, 0.52, 0.09, K.ACC, 0, 0.62, 0.62, -0.14), box(0.12, 0.2, 0.1, K.ACC, -0.22, 0.46, 0.62, -0.14), box(0.12, 0.2, 0.1, K.ACC, 0.22, 0.46, 0.62, -0.14))
  out.push(box(0.3, 0.16, 0.08, K.ACC, 0, 0.98, 0.65, -0.14), box(0.5, 0.2, 0.3, K.BODY, 0, 0.18, 0.42), box(0.5, 0.012, 0.012, K.CHROME, 0, 0.12, 0.28))
  for (const sx of [-1, 1]) out.push(box(0.03, 0.03, 0.4, K.CHROME, sx * 0.2, 0.125, 0.45))
  if (fly) {
    // yoke: tilted column, crossbar and two grips; throttle quadrant on the left console
    out.push(cyl(0.022, 0.022, 0.36, 8, K.CHROME, 0, 0.7, 0.12, 0.9), box(0.44, 0.035, 0.035, K.BLACK, 0, 0.84, 0.0), box(0.03, 0.2, 0.05, K.BLACK, -0.22, 0.76, 0.0), box(0.03, 0.2, 0.05, K.BLACK, 0.22, 0.76, 0.0))
    out.push(sph(0.03, K.RED, -0.22, 0.88, 0.0), sph(0.03, K.RED, 0.22, 0.88, 0.0), cyl(0.012, 0.012, 0.2, 8, K.CHROME, -0.34, 0.6, 0.3, 0.7), sph(0.03, K.YELLOW, -0.34, 0.69, 0.22), box(0.08, 0.2, 0.34, K.BLACK, -0.34, 0.5, 0.3))
    for (const sx of [-1, 1]) out.push(box(0.06, 0.5, 0.8, K.BODY, sx * 0.46, 0.35, 0.22), tm(0.014, 0.014, 0.8, sx * 0.46, 0.61, 0.22), box(0.06, 0.12, 0.2, K.BLACK, sx * 0.46, 0.64, 0.5))
  } else {
    // steering wheel with spokes on a raked column, pedals, shifter
    out.push(tor(0.15, 0.019, K.BLACK, 0, 0.78, 0.08, -0.7), cyl(0.045, 0.045, 0.035, 12, K.CHROME, 0, 0.78, 0.08, -0.7 + Math.PI / 2), cyl(0.02, 0.02, 0.24, 8, K.CHROME, 0, 0.68, 0.0, 0.9))
    for (let k = 0; k < 3; k++) { const a = (k / 3) * Math.PI * 2 + Math.PI / 2; out.push(box(0.012, 0.012, 0.13, K.BLACK, Math.cos(a) * 0.075, 0.78 + Math.sin(a) * 0.075 * Math.cos(0.7), 0.08 - Math.sin(a) * 0.075 * Math.sin(0.7), -0.7, 0, a - Math.PI / 2)) }
    out.push(box(0.08, 0.02, 0.14, K.CHROME, -0.1, 0.14, 0.04, 0.5), box(0.08, 0.02, 0.14, K.CHROME, 0.1, 0.14, 0.04, 0.5), box(0.1, 0.012, 0.01, K.BLACK, 0, 0.14, 0.09))
    out.push(cyl(0.012, 0.012, 0.22, 8, K.CHROME, 0.33, 0.4, 0.34, -0.25), sph(0.03, K.BLACK, 0.325, 0.51, 0.31), box(0.1, 0.1, 0.22, K.DARK, 0.33, 0.32, 0.34))
    // swept side fairings carrying the side art
    for (const sx of [-1, 1]) {
      const wing = body([[-0.2, 0.02], [0.62, 0.02], [0.62, 0.3], [0.34, 0.38], [0.14, 0.62], [-0.2, 0.78]], 0.05, 0.008)
      wing.translate(sx * 0.46, 0, 0); out.push(wing, tm(0.014, 0.014, 0.5, sx * 0.46, 0.34, 0.45, 0.2))
    }
  }
  return out
}

function hologram(): THREE.BufferGeometry[] {
  const out: THREE.BufferGeometry[] = []
  const ext = [new THREE.Vector2(0.5, 0), new THREE.Vector2(0.5, 0.06), new THREE.Vector2(0.42, 0.1), new THREE.Vector2(0.4, 0.8), new THREE.Vector2(0.5, 0.92), new THREE.Vector2(0.52, 0.96)]
  let g: THREE.BufferGeometry = new THREE.LatheGeometry(ext, 8)
  g.rotateY(Math.PI / 8)
  g = g.toNonIndexed(); g.computeVertexNormals()
  out.push(finish(g, K.BLACK, SOLID))
  const bowl = [new THREE.Vector2(0.46, 0.97), new THREE.Vector2(0.3, 0.92), new THREE.Vector2(0.14, 0.88), new THREE.Vector2(0.001, 0.87)]
  out.push(finish(new THREE.LatheGeometry(bowl, 28), K.BODY, SOLID))
  out.push(tor(0.5, 0.012, K.EMIT_B, 0, 0.98, 0, Math.PI / 2), tor(0.3, 0.008, K.EMIT_B, 0, 0.925, 0, Math.PI / 2))
  out.push(finish(new THREE.CircleGeometry(0.1, 20), K.EMIT_B, SOLID, M(0, 0.872, 0, -Math.PI / 2)))
  // front control strip
  const S = SURF.hologram
  const py = 0.52
  out.push(quad(S.panel.w, S.panel.l, K.ART, RECT.panel, 0, py, 0.375))
  PANEL_ITEMS.hologram.forEach((it, i) => {
    out.push(cyl(0.03, 0.03, 0.006, 16, K.ACC, (it.u - 0.5) * S.panel.w, py + (it.s - 0.5) * S.panel.l, 0.377, Math.PI / 2))
    out.push(cyl(0.021, 0.023, 0.018, 14, BTN[it.c ?? 0], (it.u - 0.5) * S.panel.w, py + (it.s - 0.5) * S.panel.l, 0.386, Math.PI / 2, 0, 0, i))
  })
  const dw = 0.2, dh = dw / DOOR_ASPECT
  out.push(quad(dw, dh, K.ART, RECT.door, 0, 0.26, 0.405), box(0.01, 0.04, 0.006, K.AMBER, -0.04, 0.26 + dh * 0.22, 0.41), box(0.01, 0.04, 0.006, K.AMBER, 0.04, 0.26 + dh * 0.22, 0.41))
  // floating screen + banner
  const sw = S.bezel.w, sl = S.bezel.l
  out.push(quad(sw, sl, K.EMIT_ART, RECT.bezel, 0, 1.55, 0.05, -0.16))
  for (const sx of [-1, 1]) out.push(box(0.012, sl, 0.012, K.EMIT_B, sx * sw / 2, 1.55, 0.05, -0.16))
  out.push(box(sw, 0.012, 0.012, K.EMIT_B, 0, 1.55 + sl / 2 * Math.cos(0.16), 0.05 - sl / 2 * Math.sin(0.16), -0.16), box(sw, 0.012, 0.012, K.EMIT_B, 0, 1.55 - sl / 2 * Math.cos(0.16), 0.05 + sl / 2 * Math.sin(0.16), -0.16))
  out.push(quad(0.8, 0.8 / MQ_ASPECT, K.EMIT_ART, RECT.marquee, 0, 2.12, 0.0, -0.1))
  return out
}

export function buildGeometry(kind: CabKind): THREE.BufferGeometry {
  let parts: THREE.BufferGeometry[]
  switch (kind) {
    case 'classic': parts = upright({ kind, w: 0.68, d: 0.9, lowFront: 0.14, lowH: 0.9, panelAng: 21, step: 0.03, tilt: 8, hood: 0.15, guns: false }); break
    case 'deluxe': parts = upright({ kind, w: 0.92, d: 1.0, lowFront: 0.16, lowH: 0.92, panelAng: 18, step: 0.03, tilt: 7, hood: 0.17, guns: true }); break
    case 'hologram': parts = hologram(); break
    case 'bike': parts = bike(); break
    case 'flight': parts = cockpit(true); break
    default: parts = cockpit(false)
  }
  const g = mergeGeometries(parts, false)!
  parts.forEach((p) => p.dispose())
  g.computeBoundingSphere()
  return g
}
export { DIMS }
