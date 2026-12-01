import { useEffect, useLayoutEffect, useMemo, useRef } from 'react'
import { useFrame } from '@react-three/fiber'
import * as THREE from 'three'
import { mergeGeometries } from 'three/examples/jsm/utils/BufferGeometryUtils.js'
import { hash, rng } from '../lib/art'
import { NEON, mk, textures } from './textures'
import { AW, BOOTH, CEIL, CONC, LOBBY, fx, type Slot, type World } from './world'

// ---------------------------------------------------------------- geometry helpers
type G = THREE.BufferGeometry
const _c = new THREE.Color()
const _m = new THREE.Matrix4(), _q = new THREE.Quaternion(), _e = new THREE.Euler(), _v = new THREE.Vector3(), _one = new THREE.Vector3(1, 1, 1)
const place = (g: G, x: number, y: number, z: number, rx = 0, ry = 0, rz = 0) => { _m.compose(_v.set(x, y, z), _q.setFromEuler(_e.set(rx, ry, rz)), _one); return g.applyMatrix4(_m) }
/** Non-indexed, position/normal/uv + vertex colour, ready to merge. */
function prep(g: G, color: THREE.ColorRepresentation | number, uvRect?: [number, number, number, number]): G {
  const ng = g.index ? g.toNonIndexed() : g
  for (const n of Object.keys(ng.attributes)) if (n !== 'position' && n !== 'normal' && n !== 'uv') ng.deleteAttribute(n)
  const n = ng.attributes.position.count
  const col = new Float32Array(n * 3)
  if (typeof color === 'number') col.fill(color); else { _c.set(color); for (let i = 0; i < n; i++) col.set([_c.r, _c.g, _c.b], i * 3) }
  ng.setAttribute('color', new THREE.BufferAttribute(col, 3))
  if (uvRect) { const uv = ng.attributes.uv; for (let i = 0; i < n; i++) uv.setXY(i, uvRect[0] + uv.getX(i) * (uvRect[2] - uvRect[0]), uvRect[1] + uv.getY(i) * (uvRect[3] - uvRect[1])) }
  return ng
}
const merge = (parts: G[]) => { const g = mergeGeometries(parts, false)!; parts.forEach((p) => p.dispose()); return g }
const box = (w: number, h: number, d: number, col: THREE.ColorRepresentation | number, x: number, y: number, z: number, rx = 0, ry = 0, rz = 0) => prep(place(new THREE.BoxGeometry(w, h, d), x, y, z, rx, ry, rz), col)
const cyl = (rt: number, rb: number, h: number, col: THREE.ColorRepresentation, x: number, y: number, z: number, seg = 10, rx = 0, ry = 0, rz = 0) => prep(place(new THREE.CylinderGeometry(rt, rb, h, seg), x, y, z, rx, ry, rz), col)

function wallPlane(w: number, h: number, pos: [number, number, number], rotY: number, col: number) {
  const g = new THREE.PlaneGeometry(w, h)
  const uv = g.attributes.uv
  for (let i = 0; i < uv.count; i++) uv.setXY(i, (uv.getX(i) * w) / 5, uv.getY(i) * (h / CEIL))
  return prep(place(g, ...pos, 0, rotY), col)
}

// ---------------------------------------------------------------- sign atlas (aisle blades, booth, exit)
const SIGN_W = 512, SIGN_H = 128
function signAtlas(world: World) {
  const n = world.aisles.length + 2
  const tex = mk(SIGN_W, SIGN_H * n, (x) => {
    world.aisles.forEach((a, i) => {
      const y0 = i * SIGN_H
      x.fillStyle = '#07050f'; x.fillRect(0, y0, SIGN_W, SIGN_H)
      x.shadowColor = a.color; x.shadowBlur = 22; x.fillStyle = '#fff'
      x.font = "900 56px Rubik, 'Exo 2', sans-serif"; x.textAlign = 'center'; x.textBaseline = 'middle'
      x.fillText(a.label.toUpperCase(), 256, y0 + 48, 490)
      x.shadowBlur = 0; x.font = "800 30px 'Exo 2', sans-serif"; x.fillStyle = a.color
      x.fillText(`${a.side < 0 ? '◀◀  ' : ''}${a.count} GAMES${a.side > 0 ? '  ▶▶' : ''}`, 256, y0 + 100)
    })
    let y0 = world.aisles.length * SIGN_H
    x.fillStyle = '#0a0814'; x.fillRect(0, y0, SIGN_W, SIGN_H); x.shadowColor = '#facc15'; x.shadowBlur = 20; x.fillStyle = '#fff'
    x.font = "900 50px Rubik, 'Exo 2', sans-serif"; x.textAlign = 'center'; x.textBaseline = 'middle'; x.fillText('PRIZES · CHANGE', 256, y0 + 56)
    x.shadowBlur = 0; x.fillStyle = '#facc15'; x.font = "800 24px 'Exo 2', sans-serif"; x.fillText('TOKENS · TICKETS · FUN', 256, y0 + 102)
    y0 += SIGN_H
    x.fillStyle = '#031a0c'; x.fillRect(0, y0, SIGN_W, SIGN_H); x.shadowColor = '#22ff88'; x.shadowBlur = 18; x.fillStyle = '#7dffb4'
    x.font = "900 80px Rubik, 'Exo 2', sans-serif"; x.fillText('EXIT ➜', 256, y0 + 66)
  }, 701)
  tex.generateMipmaps = true; tex.minFilter = THREE.LinearMipmapLinearFilter
  const rect = (i: number): [number, number, number, number] => [0, 1 - ((i + 1) * SIGN_H) / (SIGN_H * n), 1, 1 - (i * SIGN_H) / (SIGN_H * n)]
  return { tex, rect }
}

// ---------------------------------------------------------------- poster atlas
const TITLES = ['HIGH SCORE NIGHT', 'TOKENS 4 FOR $1', 'NO FOOD OR DRINK', 'TOURNAMENT SAT 8PM', 'BEAT THE CLOCK', 'INSERT COIN TO CONTINUE', 'BOSS RUSH WEEKEND', 'LOST A QUARTER?', 'NEW! GAME INSIDE', 'PLAYER ONE WANTED', 'RETRO RUMBLE', 'NO LOITERING']
const PW = 128, PH = 192, PCOLS = 4
function posterAtlas() {
  const rows = Math.ceil((TITLES.length + 1) / PCOLS)
  const tex = mk(PW * PCOLS, PH * rows, (x, r) => {
    const draw = (i: number, title: string, note = false) => {
      const ox = (i % PCOLS) * PW, oy = Math.floor(i / PCOLS) * PH
      x.save(); x.translate(ox, oy); x.beginPath(); x.rect(0, 0, PW, PH); x.clip()
      if (note) {
        x.fillStyle = '#e8e2c8'; x.fillRect(0, 0, PW, PH); x.fillStyle = '#b00'; x.font = '900 34px sans-serif'; x.textAlign = 'center'; x.textBaseline = 'middle'
        x.fillText('OUT OF', PW / 2, 56); x.fillText('ORDER', PW / 2, 100); x.fillStyle = '#333'; x.font = '700 12px sans-serif'; x.fillText('sorry!  -mgmt', PW / 2, 150)
      } else {
        const h1 = r() * 360, bg = x.createLinearGradient(0, 0, 0, PH); bg.addColorStop(0, `hsl(${h1},70%,30%)`); bg.addColorStop(1, `hsl(${h1 + 60},70%,12%)`)
        x.fillStyle = bg; x.fillRect(0, 0, PW, PH)
        x.fillStyle = `hsl(${h1 + 160},90%,60%)`; x.beginPath(); x.arc(PW * (0.3 + r() * 0.4), PH * 0.38, 28 + r() * 16, 0, 7); x.fill()
        x.globalAlpha = 0.5; for (let k = 0; k < 7; k++) { x.fillStyle = `hsl(${h1 + 30},80%,${40 + k * 4}%)`; x.fillRect(0, PH * 0.5 + k * 9, PW, 4) } x.globalAlpha = 1
        x.fillStyle = '#fff'; x.shadowColor = '#000'; x.shadowBlur = 4; x.font = "900 17px Rubik, 'Exo 2', sans-serif"; x.textAlign = 'center'; x.textBaseline = 'middle'
        const words = title.split(' '), lines: string[] = []; let cur = ''
        for (const w of words) { if ((cur + ' ' + w).trim().length > 11) { lines.push(cur); cur = w } else cur = (cur + ' ' + w).trim() }
        lines.push(cur)
        lines.forEach((l, k) => x.fillText(l, PW / 2, PH * 0.78 + (k - (lines.length - 1) / 2) * 20, PW - 10)); x.shadowBlur = 0
        x.fillStyle = 'rgba(0,0,0,.35)'; for (let k = 0; k < 40; k++) x.fillRect(r() * PW, r() * PH, 1 + r() * 4, 1)
        x.fillStyle = 'rgba(0,0,0,.2)'; x.fillRect(0, 0, PW, 4)
        // peeling corner
        x.fillStyle = '#d8d2c0'; x.beginPath(); x.moveTo(PW, PH); x.lineTo(PW - 34, PH); x.lineTo(PW, PH - 38); x.fill()
        x.fillStyle = 'rgba(0,0,0,.4)'; x.beginPath(); x.moveTo(PW - 34, PH); x.lineTo(PW, PH - 38); x.lineTo(PW - 8, PH - 8); x.fill()
        x.fillStyle = 'rgba(0,0,0,.0)'; x.fillStyle = 'rgba(255,255,255,.55)'; x.fillRect(PW / 2 - 12, 0, 24, 8) // tape
      }
      x.restore()
    }
    TITLES.forEach((t, i) => draw(i, t)); draw(TITLES.length, '', true)
  }, 702)
  tex.generateMipmaps = true; tex.minFilter = THREE.LinearMipmapLinearFilter
  const rect = (i: number): [number, number, number, number] => { const c = i % PCOLS, rw = Math.floor(i / PCOLS); return [(c * PW) / (PW * PCOLS), 1 - ((rw + 1) * PH) / (PH * rows), ((c + 1) * PW) / (PW * PCOLS), 1 - (rw * PH) / (PH * rows)] }
  return { tex, rect }
}

// ---------------------------------------------------------------- the room
export function Room({ world, slots }: { world: World; slots: Slot[] }) {
  const T = textures()
  const built = useMemo(() => {
    const { halfW, L, aisles } = world
    const H = CEIL, mid = H / 2
    // --- walls + ceiling + fixtures (wall texture, vertex colours)
    const wp: G[] = []
    wp.push(wallPlane(halfW * 2, H, [0, mid, 0], 0, 0.8))
    wp.push(wallPlane(LOBBY, H, [-halfW, mid, LOBBY / 2], Math.PI / 2, 0.8), wallPlane(LOBBY, H, [halfW, mid, LOBBY / 2], -Math.PI / 2, 0.8))
    wp.push(wallPlane(CONC * 2, H, [0, mid, L], Math.PI, 0.8))
    for (const sd of [-1, 1]) wp.push(wallPlane(halfW - CONC, H, [sd * (CONC + halfW) / 2, mid, LOBBY], Math.PI, 0.8))
    for (const a of aisles) {
      const x0 = CONC, x1 = CONC + a.len, cx = a.side * (x0 + x1) / 2, len = x1 - x0
      wp.push(wallPlane(len, H, [cx, mid, a.zc - AW], 0, 0.8), wallPlane(len, H, [cx, mid, a.zc + AW], Math.PI, 0.8), wallPlane(AW * 2, H, [a.side * x1, mid, a.zc], a.side > 0 ? -Math.PI / 2 : Math.PI / 2, 0.8))
    }
    const ceil = new THREE.PlaneGeometry(halfW * 2, L)
    wp.push(prep(place(ceil, 0, CEIL, L / 2, Math.PI / 2), 0.22))
    const r = rng(404)
    // ceiling vents (dark grates) and tube housings
    for (let z = 5; z < L - 2; z += 9) wp.push(box(1.0, 0.04, 0.6, 0.05, (r() - 0.5) * 3, CEIL - 0.02, z))
    for (const a of aisles) for (let x = CONC + 3; x < CONC + a.len - 1; x += 7 + r() * 4) wp.push(box(0.8, 0.04, 0.5, 0.05, a.side * x, CEIL - 0.02, a.zc + (r() - 0.5) * 3))
    for (let z = 3; z < L - 1; z += 6) wp.push(box(0.2, 0.05, 2.5, 0.12, 0, CEIL - 0.03, z))
    for (const a of aisles) for (let x = CONC + 2; x < CONC + a.len - 1; x += 4.5) wp.push(box(2.5, 0.05, 0.2, 0.12, a.side * x, CEIL - 0.03, a.zc))
    const walls = merge(wp)

    // --- floors
    const carpet = new THREE.PlaneGeometry(halfW * 2, L); carpet.rotateX(-Math.PI / 2); carpet.translate(0, 0, L / 2)
    { const uv = carpet.attributes.uv; for (let i = 0; i < uv.count; i++) uv.setXY(i, uv.getX(i) * (halfW * 2) / 4, uv.getY(i) * L / 4) }
    const tile = new THREE.PlaneGeometry(CONC * 2, L); tile.rotateX(-Math.PI / 2); tile.translate(0, 0.004, L / 2)
    { const uv = tile.attributes.uv; for (let i = 0; i < uv.count; i++) uv.setXY(i, uv.getX(i) * CONC * 2, uv.getY(i) * L) }

    // --- signs: blades facing the concourse axis, side blades at aisle mouths, exit, booth sign
    const sa = signAtlas(world)
    const sp: G[] = [], neon: G[] = [], glow: G[] = [], arrows: G[] = []
    const face = (w: number, h: number, i: number, x: number, y: number, z: number, ry: number) => sp.push(prep(place(new THREE.PlaneGeometry(w, h), x, y, z, 0, ry), 1, sa.rect(i)))
    const nc = (hex: string, k = 1) => new THREE.Color(hex).multiplyScalar(k)
    aisles.forEach((a, i) => {
      const x = a.side * 1.9, y = 2.95, zc = a.zc, W = 3.7, Hh = 0.925
      face(W, Hh, i, x, y, zc - 0.03, Math.PI); face(W, Hh, i, x, y, zc + 0.03, 0)
      const col = new THREE.Color(a.color)
      neon.push(box(W + 0.1, 0.05, 0.07, col, x, y + Hh / 2 + 0.02, zc), box(W + 0.1, 0.05, 0.07, col, x, y - Hh / 2 - 0.02, zc), box(0.05, Hh + 0.1, 0.07, col, x - W / 2 - 0.02, y, zc), box(0.05, Hh + 0.1, 0.07, col, x + W / 2 + 0.02, y, zc))
      for (const hx of [-1.4, 1.4]) neon.push(box(0.012, CEIL - y - Hh / 2, 0.012, 0.05, x + hx, (CEIL + y + Hh / 2) / 2, zc))
      // perpendicular blade at the aisle mouth, readable from the concourse looking sideways
      const bx = a.side * (CONC - 0.15)
      face(2.4, 0.6, i, bx - a.side * 0.03, 3.25, zc, a.side > 0 ? -Math.PI / 2 : Math.PI / 2); face(2.4, 0.6, i, bx + a.side * 0.03, 3.25, zc, a.side > 0 ? Math.PI / 2 : -Math.PI / 2)
      neon.push(box(0.05, 0.66, 2.46, col, bx, 3.25, zc))
      neon.push(box(0.012, CEIL - 3.55, 0.012, 0.05, bx, (CEIL + 3.55) / 2, zc - 1.1), box(0.012, CEIL - 3.55, 0.012, 0.05, bx, (CEIL + 3.55) / 2, zc + 1.1))
      const gl = new THREE.PlaneGeometry(5.0, 2.4); glow.push(prep(place(gl, x, y, zc + 0.35, 0, Math.PI), nc(a.color, 0.18)))
      // floor guidance: chevrons from the concourse into the aisle plus a guide line
      const dir = a.side
      for (let ax = 0.9; ax < CONC + 1.6; ax += 0.85) {
        const g = new THREE.PlaneGeometry(0.55, 0.55); g.rotateZ(dir < 0 ? Math.PI : 0); g.rotateX(-Math.PI / 2); g.translate(dir * ax, 0.016, zc)
        arrows.push(prep(g, col))
      }
      neon.push(box((CONC + 1.6) - 0.5, 0.004, 0.07, nc(a.color, 0.5), dir * ((CONC + 1.6 + 0.5) / 2), 0.012, zc - 0.42), box((CONC + 1.6) - 0.5, 0.004, 0.07, nc(a.color, 0.5), dir * ((CONC + 1.6 + 0.5) / 2), 0.012, zc + 0.42))
      neon.push(box(0.2, 0.012, AW * 2 - 0.4, col, a.side * (CONC + 0.1), 0.012, zc)) // threshold strip
    })
    const exitI = aisles.length + 1
    face(1.1, 0.275, exitI, 0, 3.4, L - 0.04, Math.PI); face(1.1, 0.275, exitI, halfW - 0.05, 3.4, 3.5, -Math.PI / 2)
    // booth sign
    face(3.6, 0.9, aisles.length, BOOTH.x, 3.0, 0.4, 0)
    // far end laserdisc rings
    const ringCols = ['#22d3ee', '#d946ef', '#facc15']
    ;[1.7, 1.25, 0.8].forEach((rad, i) => { const g = new THREE.TorusGeometry(rad, 0.05, 6, 48); neon.push(prep(place(g, 0, 2.4, L - 0.2, 0, Math.PI), ringCols[i])) })
    neon.push(prep(place(new THREE.CircleGeometry(0.18, 16), 0, 2.4, L - 0.2, 0, Math.PI), '#ffffff'))

    // --- booth (wood, counter top, prizes handled separately)
    const bw: G[] = [
      box(BOOTH.w, 1.1, BOOTH.d, 0.9, BOOTH.x, 0.55, BOOTH.z), box(BOOTH.w + 0.1, 0.06, BOOTH.d + 0.1, new THREE.Color('#b9bdc9'), BOOTH.x, 1.12, BOOTH.z),
      box(BOOTH.w + 0.4, 2.8, 0.2, 0.8, BOOTH.x, 1.3, 0.2),
    ]
    const boothWood = merge(bw)
    const glass = new THREE.BoxGeometry(BOOTH.w - 0.2, 0.5, BOOTH.d - 0.2); glass.translate(BOOTH.x, 1.4, BOOTH.z)

    // --- props: trash cans, stools, change machine, cups, cables, vents (Lambert + vertex colours); lit emissive bits in `neon`
    const props: G[] = []
    const rp = rng(909)
    const can = (x: number, z: number) => { props.push(cyl(0.22, 0.19, 0.72, '#3b4a44', x, 0.36, z, 12), cyl(0.235, 0.235, 0.05, '#1e2724', x, 0.74, z, 12), box(0.2, 0.03, 0.2, 0.05, x, 0.78, z)) }
    const stool = (x: number, z: number) => { props.push(cyl(0.16, 0.16, 0.06, '#7a1f2a', x, 0.62, z, 12), cyl(0.02, 0.03, 0.6, '#9aa0aa', x, 0.3, z, 6), cyl(0.15, 0.15, 0.02, '#9aa0aa', x, 0.01, z, 10)) }
    for (const a of aisles) {
      can(a.side * (CONC + a.len - 0.6), a.zc - AW + 0.35); if (rp() < 0.5) can(a.side * (CONC + 1.0), a.zc + AW - 0.3)
    }
    can(-halfW + 0.5, 0.9); can(halfW - 0.5, 6.2); can(-2.6, L - 0.5); can(2.6, L - 0.5)
    for (const s of slots) if (rp() < 0.11 && s.spec.kind !== 'hologram') { const f = Math.sin(s.rotY), g = Math.cos(s.rotY); stool(s.pos.x + f * (s.spec.d / 2 + 0.55) + g * 0.1, s.pos.z + g * (s.spec.d / 2 + 0.55) - f * 0.1) }
    // change machine on the lobby wall
    props.push(box(0.75, 1.55, 0.45, '#66707c', 5.2, 0.78, 0.25), box(0.55, 0.18, 0.02, 0.03, 5.2, 1.25, 0.49), box(0.3, 0.05, 0.02, 0.03, 5.2, 0.85, 0.49), box(0.5, 0.06, 0.02, 0.05, 5.2, 0.55, 0.49))
    neon.push(box(0.5, 0.14, 0.01, '#19e66b', 5.2, 1.25, 0.5), box(0.05, 0.14, 0.01, '#ff3b3b', 4.98, 0.85, 0.5))
    // cups on some control panels
    for (const s of slots) if ((s.spec.kind === 'classic' || s.spec.kind === 'deluxe') && hash(s.game.id + 'cup') % 100 < 22) {
      const c = new THREE.Matrix4().compose(s.pos, new THREE.Quaternion().setFromAxisAngle(new THREE.Vector3(0, 1, 0), s.rotY), new THREE.Vector3(s.spec.s, s.spec.s, s.spec.s))
      const g = cyl(0.033, 0.026, 0.1, hash(s.game.id) % 2 ? '#e8e8ee' : '#c8262b', (((hash(s.game.id + 'x') % 100) / 100) - 0.5) * 0.3, s.spec.kind === 'deluxe' ? 1.1 : 1.12, s.spec.kind === 'deluxe' ? 0.36 : 0.33, 8)
      props.push(g.applyMatrix4(c))
    }
    // floor cables
    for (let i = 0; i < 18; i++) {
      const s = slots[Math.floor(rp() * slots.length)], f = Math.sin(s.rotY), g = Math.cos(s.rotY)
      let cx = s.pos.x + f * (s.spec.d / 2 + 0.3), cz = s.pos.z + g * (s.spec.d / 2 + 0.3), ang = s.rotY + (rp() - 0.5)
      for (let k = 0; k < 4; k++) { const ln = 0.5 + rp() * 0.5; props.push(box(0.025, 0.02, ln, 0.04, cx + Math.sin(ang) * ln / 2, 0.012, cz + Math.cos(ang) * ln / 2, 0, ang)); cx += Math.sin(ang) * ln; cz += Math.cos(ang) * ln; ang += (rp() - 0.5) * 1.1 }
    }
    // wall vents
    for (const a of aisles) for (let k = 0; k < 2; k++) { const x = a.side * (CONC + 2 + rp() * Math.max(1, a.len - 4)), s = rp() < 0.5 ? -1 : 1; props.push(box(0.7, 0.4, 0.05, '#222228', x, 3.65, a.zc + s * (AW - 0.02))) }
    const propGeo = merge(props)

    // --- posters (tilted, peeling), "out of order" note on one cabinet
    const pa = posterAtlas()
    const pp: G[] = []
    const poster = (x: number, y: number, z: number, ry: number, w: number, tile: number, tilt: number) => pp.push(prep(place(new THREE.PlaneGeometry(w, w * 1.5), x, y, z, 0, ry, tilt), 0.85, pa.rect(tile)))
    for (const a of aisles) for (let xx = CONC + 1.5; xx < CONC + a.len - 1.2; xx += 2.3 + rp() * 1.6) {
      if (rp() < 0.3) continue
      const s = rp() < 0.5 ? -1 : 1
      poster(a.side * xx, 2.75 + rp() * 0.4, a.zc + s * (AW - 0.015), s < 0 ? 0 : Math.PI, 0.6 + rp() * 0.25, Math.floor(rp() * TITLES.length), (rp() - 0.5) * 0.18)
    }
    for (let k = 0; k < 6; k++) { poster(-halfW + 0.015, 2.5 + rp() * 0.5, 1 + k * 1.0, Math.PI / 2, 0.8, Math.floor(rp() * TITLES.length), (rp() - 0.5) * 0.15); poster(halfW - 0.015, 2.5 + rp() * 0.5, 1 + k * 1.0, -Math.PI / 2, 0.8, Math.floor(rp() * TITLES.length), (rp() - 0.5) * 0.15) }
    const dead = slots.filter((s) => s.spec.kind === 'classic')[3]
    if (dead) {
      const g = prep(place(new THREE.PlaneGeometry(0.22, 0.33), 0.08, 1.32, 0.205, -0.14, 0, 0.1), 0.95, pa.rect(TITLES.length))
      g.applyMatrix4(new THREE.Matrix4().compose(dead.pos, new THREE.Quaternion().setFromAxisAngle(new THREE.Vector3(0, 1, 0), dead.rotY), new THREE.Vector3(dead.spec.s, dead.spec.s, dead.spec.s)))
      pp.push(g)
    }
    const posters = merge(pp)

    // --- ceiling tubes (instanced): some flicker, a few are dead
    const tubes: { p: [number, number]; rot: number; s: number }[] = []
    for (let z = 3; z < L - 1; z += 6) tubes.push({ p: [0, z], rot: Math.PI / 2, s: 0.9 })
    for (const a of aisles) for (let x = CONC + 2; x < CONC + a.len - 1; x += 4.5) tubes.push({ p: [a.side * x, a.zc], rot: 0, s: 1 })
    const tubeState = tubes.map((_, i) => { const h = hash('tube' + i) % 100; return h < 14 ? 0 : h < 32 ? 1 : 2 }) // 0 dead, 1 flicker, 2 steady

    return { walls, carpet, tile, sa, signs: merge(sp), neon: merge(neon), glow: merge(glow), arrows: merge(arrows), boothWood, glass, propGeo, pa, posters, tubes, tubeState }
  }, [world, slots])

  const mats = useMemo(() => ({
    wall: new THREE.MeshLambertMaterial({ map: T.wall, vertexColors: true }),
    carpet: new THREE.MeshLambertMaterial({ map: T.carpet, color: '#a8a8b8' }),
    tile: new THREE.MeshLambertMaterial({ map: T.tile, color: '#9a98a8', polygonOffset: true, polygonOffsetFactor: -1 }),
    sign: new THREE.MeshBasicMaterial({ map: built.sa.tex, toneMapped: false, side: THREE.FrontSide }),
    neon: new THREE.MeshBasicMaterial({ vertexColors: true, toneMapped: false }),
    glow: new THREE.MeshBasicMaterial({ map: T.radial, vertexColors: true, transparent: true, depthWrite: false, blending: THREE.AdditiveBlending, toneMapped: false }),
    arrows: new THREE.MeshBasicMaterial({ map: T.chevron, vertexColors: true, transparent: true, opacity: 0.85, depthWrite: false, polygonOffset: true, polygonOffsetFactor: -3, toneMapped: false }),
    wood: new THREE.MeshLambertMaterial({ map: T.wood, vertexColors: true }),
    glass: new THREE.MeshBasicMaterial({ color: '#9fe8ff', transparent: true, opacity: 0.14, depthWrite: false }),
    props: new THREE.MeshLambertMaterial({ vertexColors: true }),
    poster: new THREE.MeshLambertMaterial({ map: built.pa.tex, vertexColors: true }),
    tube: new THREE.MeshBasicMaterial({ color: '#fff4dc', toneMapped: false }),
    prize: new THREE.MeshLambertMaterial({ color: '#fff' }),
  }), [T, built])

  // prizes + tubes (instanced)
  const prizes = useRef<THREE.InstancedMesh>(null)
  const tubeRef = useRef<THREE.InstancedMesh>(null)
  const pgeo = useMemo(() => new THREE.BoxGeometry(1, 1, 1), [])
  const tgeo = useMemo(() => new THREE.BoxGeometry(2.4, 0.06, 0.12), [])
  const base = useMemo(() => built.tubeState.map((s, i) => new THREE.Color(s === 0 ? '#120d0a' : '#fff4dc').multiplyScalar(s === 0 ? 1 : 1 + 0 * i)), [built])
  useLayoutEffect(() => {
    const r = rng(5), o = new THREE.Object3D(), m = prizes.current!
    for (let i = 0; i < 30; i++) {
      const row = Math.floor(i / 10), col = i % 10
      o.position.set(BOOTH.x - BOOTH.w / 2 + 0.4 + col * 0.4, 0.95 + row * 0.55, 0.45)
      o.rotation.set(0, (r() - 0.5) * 0.6, 0); o.scale.set(0.25 + r() * 0.12, 0.25 + r() * 0.2, 0.25); o.updateMatrix()
      m.setMatrixAt(i, o.matrix); m.setColorAt(i, new THREE.Color(NEON[i % NEON.length]).multiplyScalar(0.7))
    }
    m.instanceMatrix.needsUpdate = true; m.instanceColor!.needsUpdate = true
    const t = tubeRef.current!
    built.tubes.forEach((tb, i) => { o.position.set(tb.p[0], CEIL - 0.08, tb.p[1]); o.rotation.set(0, tb.rot, 0); o.scale.set(2.4 * tb.s / 2.4 * 1, 1, 1); o.updateMatrix(); t.setMatrixAt(i, o.matrix); t.setColorAt(i, base[i]) })
    t.instanceMatrix.needsUpdate = true; t.instanceColor!.needsUpdate = true
  }, [built, base])
  const flick = useMemo(() => built.tubeState.map((s, i) => (s === 1 ? i : -1)).filter((i) => i >= 0), [built])
  const cw = useMemo(() => new THREE.Color(), [])
  useFrame(({ clock }) => {
    const t = clock.elapsedTime
    for (let k = 0; k < flick.length; k++) {
      const i = flick[k]
      const on = Math.sin(t * (2.1 + (i % 5) * 0.37) + i) * Math.sin(t * (37 + (i % 7) * 5.3) + i * 2.1) > -0.35
      cw.set('#fff4dc').multiplyScalar(on ? 0.9 + 0.1 * Math.sin(t * 60 + i) : 0.05); tubeRef.current!.setColorAt(i, cw)
    }
    if (flick.length) tubeRef.current!.instanceColor!.needsUpdate = true
    const dip = Math.sin(t * 2.3) * Math.sin(t * 41.7) > 0.96 ? 0.55 : 1
    fx.buzz = (0.95 + 0.05 * Math.sin(t * 61) * Math.sin(t * 5.1)) * dip
    const k = 0.85 + 0.15 * Math.sin(t * 8) * (Math.sin(t * 1.7) * Math.sin(t * 33) > 0.94 ? 0.4 : 1)
    mats.neon.color.setScalar(k); mats.sign.color.setScalar(0.9 + 0.1 * k)
  })
  useEffect(() => () => {
    Object.values(built).forEach((v) => { if (v instanceof THREE.BufferGeometry) v.dispose() })
    built.sa.tex.dispose(); built.pa.tex.dispose(); Object.values(mats).forEach((m) => m.dispose()); pgeo.dispose(); tgeo.dispose()
  }, [built, mats, pgeo, tgeo])
  const { halfW: _h, L: _l } = world
  void _h; void _l
  return (
    <group>
      <mesh geometry={built.walls} material={mats.wall} />
      <mesh geometry={built.carpet} material={mats.carpet} />
      <mesh geometry={built.tile} material={mats.tile} />
      <mesh geometry={built.signs} material={mats.sign} />
      <mesh geometry={built.neon} material={mats.neon} />
      <mesh geometry={built.glow} material={mats.glow} renderOrder={5} />
      <mesh geometry={built.arrows} material={mats.arrows} renderOrder={2} />
      <mesh geometry={built.boothWood} material={mats.wood} />
      <mesh geometry={built.glass} material={mats.glass} renderOrder={3} />
      <mesh geometry={built.propGeo} material={mats.props} />
      <mesh geometry={built.posters} material={mats.poster} />
      <instancedMesh ref={prizes} args={[pgeo, mats.prize, 30]} frustumCulled={false} />
      <instancedMesh ref={tubeRef} args={[tgeo, mats.tube, built.tubes.length]} frustumCulled={false} />
    </group>
  )
}
