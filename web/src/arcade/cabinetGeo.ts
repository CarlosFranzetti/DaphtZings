import * as THREE from 'three'
import { mergeGeometries } from 'three/examples/jsm/utils/BufferGeometryUtils.js'
import { RECT, bezelWindow, type Rect } from './layout'
import { DIMS, DOOR_ASPECT, MQ_ASPECT, PANEL_ITEMS, SURF, type CabKind } from './kinds'

/** Shader material kinds (see Cabinets.tsx). */
export const K = { BODY: 0, ART: 1, EMIT_ART: 2, EMIT_B: 3, CHROME: 4, BLACK: 5, ACC: 6, AMBER: 7, RED: 8, YELLOW: 9, WHITE: 10, BLUE: 11 }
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
  let zmin = 1e9, zmax = -1e9, ymax = 0
  for (const [z, y] of profile) { zmin = Math.min(zmin, z); zmax = Math.max(zmax, z); ymax = Math.max(ymax, y) }
  const pos = g.attributes.position, nor = g.attributes.normal, uv = g.attributes.uv, side = RECT.side
  const kind = new Float32Array(pos.count)
  for (let i = 0; i < pos.count; i++) {
    if (Math.abs(nor.getX(i)) > 0.9) {
      kind[i] = K.ART
      const u = (pos.getZ(i) - zmin) / (zmax - zmin), v = pos.getY(i) / ymax
      uv.setXY(i, side[0] + u * (side[2] - side[0]), side[1] + (1 - v) * (side[3] - side[1]))
    } else { kind[i] = K.BODY; uv.setXY(i, 0, 0) }
  }
  for (const n of Object.keys(g.attributes)) if (n !== 'position' && n !== 'normal' && n !== 'uv') g.deleteAttribute(n)
  g.setAttribute('aKind', new THREE.BufferAttribute(kind, 1))
  g.setAttribute('aPart', new THREE.BufferAttribute(new Float32Array(pos.count).fill(-1), 1))
  return g
}

const tm = (w: number, h: number, d: number, x: number, y: number, z: number, rx = 0) => box(w, h, d, K.EMIT_B, x, y, z, rx)

/** Controls placed on a sloped edge (lip p0 -> rear p1). */
function controls(kind: CabKind, p0: P2, p1: P2, w: number, lift = 0.003): THREE.BufferGeometry[] {
  const out: THREE.BufferGeometry[] = []
  const dz = p1[0] - p0[0], dy = p1[1] - p0[1], len = Math.hypot(dz, dy)
  const nz = dy / len, ny = -dz / len, b = Math.atan2(nz, ny)
  const at = (u: number, s: number, off: number): [number, number, number] => [(u - 0.5) * w, p0[1] + dy * s + ny * off, p0[0] + dz * s + nz * off]
  PANEL_ITEMS[kind].forEach((it, i) => {
    if (it.t === 'stick') {
      let p = at(it.u, it.s, lift + 0.004); out.push(cyl(0.032, 0.036, 0.008, 14, K.BLACK, ...p, b))
      p = at(it.u, it.s, 0.055); out.push(cyl(0.007, 0.007, 0.1, 8, K.CHROME, ...p, b))
      p = at(it.u, it.s, 0.115); out.push(sph(0.024, K.RED, ...p))
    } else if (it.t === 'btn') {
      let p = at(it.u, it.s, lift + 0.003); out.push(cyl(0.03, 0.03, 0.006, 16, K.ACC, ...p, b))
      p = at(it.u, it.s, lift + 0.014); out.push(cyl(0.021, 0.023, 0.018, 14, BTN[it.c ?? 0], ...p, b, 0, 0, i)) // part index: can be hidden per cabinet
    } else { // holstered light gun
      let p = at(it.u, it.s, 0.045); out.push(box(0.1, 0.09, 0.2, K.BLACK, ...p, b))
      p = at(it.u, it.s, 0.115); out.push(box(0.04, 0.045, 0.24, K.ACC, p[0], p[1], p[2] - 0.0, b))
      p = at(it.u, it.s, 0.1); out.push(box(0.04, 0.11, 0.05, K.ACC, p[0], p[1] + 0.0, p[2] + 0.06, b + 0.35))
      p = at(it.u, it.s, 0.135); out.push(box(0.012, 0.012, 0.03, K.RED, p[0], p[1], p[2] - 0.13, b))
      out.push(cyl(0.006, 0.006, 0.4, 6, K.BLACK, (it.u - 0.5) * w, 0.78, p[2] - 0.02))
    }
  })
  return out
}

interface UprightCfg { w: number; d: number; lowFront: number; lowH: number; panelAng: number; step: number; tilt: number; hood: number; guns: boolean; kind: CabKind }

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
  const profile: P2[] = [[zb, 0], [zl, 0], [zl, yl], lipBot, lipTop, p1, s1, b1, hoodOut, m1, [m1[0], top], [zb, top]]
  const out: THREE.BufferGeometry[] = [body(profile, c.w)]
  out.push(edgeQuad(hoodOut, m1, mqW, 0.003, K.EMIT_ART, RECT.marquee))
  out.push(edgeQuad(s1, b1, S.bezel.w, 0.003, K.ART, RECT.bezel))
  const win = bezelWindow(S.bezel.w / S.bezel.l)
  out.push(edgeQuad(s1, b1, S.bezel.w, 0.006, K.EMIT_ART, RECT.bezel, win))
  out.push(edgeQuad(lipTop, p1, S.panel.w, 0.002, K.ART, RECT.panel))
  out.push(...controls(c.kind, lipTop, p1, S.panel.w))
  // coin door, slots, kick plate
  const dw = 0.26, dh = dw / DOOR_ASPECT, dy = 0.5 + dh / 2 - 0.02
  out.push(quad(dw, dh, K.ART, RECT.door, 0, dy, zl + 0.003, 0))
  for (const sx of [-0.055, 0.055]) out.push(box(0.01, 0.04, 0.006, K.AMBER, sx, dy + dh * 0.22, zl + 0.006))
  out.push(box(c.w - 0.03, 0.2, 0.006, K.BLACK, 0, 0.1, zl + 0.003))
  // T-molding glow
  for (const sx of [-1, 1]) {
    out.push(tm(0.014, yl - 0.2, 0.014, sx * (c.w / 2 - 0.004), 0.2 + (yl - 0.2) / 2, zl))
  }
  out.push(tm(c.w - 0.02, 0.012, 0.012, 0, lipTop[1] - 0.004, zf))
  out.push(tm(mqW + 0.02, 0.014, 0.016, 0, hoodOut[1], hoodOut[0] + 0.004))
  out.push(tm(mqW + 0.02, 0.014, 0.016, 0, m1[1], m1[0] + 0.002))
  for (const sx of [-1, 1]) out.push(tm(0.014, mqLen, 0.014, sx * (mqW / 2 + 0.008), (hoodOut[1] + m1[1]) / 2, (hoodOut[0] + m1[0]) / 2 + 0.004, mt))
  // speaker grille under the hood
  out.push(box(mqW, 0.05, 0.02, K.BLACK, 0, b1[1] + 0.01, b1[0] + 0.03))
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
  const profile: P2[] = [[zb, 0], [zt, 0], [zt, yTop0 - 0.02], s1, b1, hoodOut, m1, [m1[0], top], [zb, top]]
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

function cockpit(): THREE.BufferGeometry[] {
  const w = 0.95
  const { out } = towerProfile(-0.625, -0.2, w, 'cockpit', 0.9)
  // dash console with panel art
  const S = SURF.cockpit, ang = 20 * D2R
  const lip: P2 = [0.2, 0.5], rear: P2 = [lip[0] - Math.cos(ang) * S.panel.l, lip[1] + Math.sin(ang) * S.panel.l]
  out.push(body([[-0.2, 0], [0.2, 0], [0.2, 0.5], rear, [-0.2, rear[1]]], 0.84))
  out.push(edgeQuad(lip, rear, S.panel.w, 0.002, K.ART, RECT.panel), ...controls('cockpit', lip, rear, S.panel.w))
  const dw = 0.24, dh = dw / DOOR_ASPECT
  out.push(quad(dw, dh, K.ART, RECT.door, 0, 0.3, 0.2 + 0.003), box(0.01, 0.04, 0.006, K.AMBER, -0.05, 0.3 + dh * 0.22, 0.206), box(0.01, 0.04, 0.006, K.AMBER, 0.05, 0.3 + dh * 0.22, 0.206))
  out.push(tm(0.84, 0.012, 0.012, 0, 0.5, 0.2))
  // seat
  out.push(box(0.5, 0.12, 0.44, K.ACC, 0, 0.3, 0.4), box(0.5, 0.55, 0.1, K.BODY, 0, 0.6, 0.62, -0.12), box(0.3, 0.16, 0.08, K.BLACK, 0, 0.98, 0.64))
  out.push(box(0.4, 0.2, 0.3, K.BODY, 0, 0.1, 0.42))
  // wheel / yoke
  out.push(tor(0.15, 0.018, K.BLACK, 0, 0.78, 0.08, -0.7), cyl(0.04, 0.04, 0.03, 10, K.CHROME, 0, 0.78, 0.08, -0.7 + Math.PI / 2), cyl(0.02, 0.02, 0.22, 8, K.CHROME, 0, 0.68, 0.0, 0.9))
  out.push(box(0.5, 0.03, 0.3, K.BLACK, 0, 0.02, 0.0), box(0.08, 0.02, 0.12, K.CHROME, -0.1, 0.06, -0.02, 0.4), box(0.08, 0.02, 0.12, K.CHROME, 0.1, 0.06, -0.02, 0.4))
  // wings
  for (const sx of [-1, 1]) out.push(box(0.06, 0.5, 0.8, K.BODY, sx * 0.46, 0.35, 0.22), tm(0.014, 0.014, 0.8, sx * 0.46, 0.61, 0.22), box(0.06, 0.12, 0.2, K.BLACK, sx * 0.46, 0.64, 0.5))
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
    default: parts = cockpit()
  }
  const g = mergeGeometries(parts, false)!
  parts.forEach((p) => p.dispose())
  g.computeBoundingSphere()
  return g
}
export { DIMS }
