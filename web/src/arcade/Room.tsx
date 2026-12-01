import { useEffect, useLayoutEffect, useMemo, useRef } from 'react'
import { useFrame } from '@react-three/fiber'
import * as THREE from 'three'
import { mergeGeometries } from 'three/examples/jsm/utils/BufferGeometryUtils.js'
import { hash, rng } from '../lib/art'
import { mk, textures } from './textures'
import { carpet, ceiling, CEIL_SPAN, floorTile, lensTexture, wall, wearDecal } from './surfaces'
import { AW, BOOTH, CEIL, CONC, LOBBY, LOBBY_HALF, fx, type Slot, type World } from './world'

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

/** Wall run split into ~3 m painted panels, each with its own paint tint and texture offset so the wall never repeats visibly. */
const WALL_TINTS = ['#cfc6dc', '#b5c9c3', '#d2b6aa', '#aeb6d6', '#c2bcb2', '#9fa8a4']
function wallPlane(w: number, h: number, pos: [number, number, number], rotY: number, r: () => number, lift = 1): G[] {
  const n = Math.max(1, Math.round(w / 3.1)), sw = w / n, out: G[] = []
  for (let i = 0; i < n; i++) {
    const g = new THREE.PlaneGeometry(sw, h), uo = r(), uv = g.attributes.uv
    for (let j = 0; j < uv.count; j++) uv.setXY(j, uo + (uv.getX(j) * sw) / 5, uv.getY(j) * (h / CEIL))
    g.translate(-w / 2 + sw * (i + 0.5), 0, 0)
    const tint = new THREE.Color(WALL_TINTS[Math.floor(r() * WALL_TINTS.length)]).multiplyScalar((0.68 + r() * 0.4) * lift)
    out.push(prep(place(g, ...pos, 0, rotY), tint))
  }
  return out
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
      x.font = "900 50px Rubik, 'Exo 2', sans-serif"; x.textAlign = 'center'; x.textBaseline = 'middle'
      x.fillText(a.label.toUpperCase(), 256, y0 + 46, 420)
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

// ---------------------------------------------------------------- prop art atlas (neon OPEN sign, soda machine, change machine): all original, text only
const PROP_RECT = { open: [0, 0.69, 1, 1], vend: [0, 0, 0.5, 0.69], change: [0.5, 0, 1, 0.69] } as const
function propAtlas() {
  const W = 512, H = 512
  return mk(W, H, (x) => {
    // OPEN neon tube sign on a black board
    x.fillStyle = '#05040a'; x.fillRect(0, 0, W, 160)
    x.lineCap = 'round'; x.lineJoin = 'round'
    x.strokeStyle = '#22e5f2'; x.shadowColor = '#22e5f2'; x.shadowBlur = 16; x.lineWidth = 6; x.strokeRect(14, 14, W - 28, 132)
    x.strokeStyle = '#ff3fb4'; x.shadowColor = '#ff3fb4'; x.lineWidth = 9
    const L = (pts: number[][]) => { x.beginPath(); pts.forEach((p, i) => (i ? x.lineTo(p[0], p[1]) : x.moveTo(p[0], p[1]))); x.stroke() }
    const cy = 80, hh = 40
    x.beginPath(); x.ellipse(96, cy, 28, hh, 0, 0, 7); x.stroke() // O
    L([[170, cy + hh], [170, cy - hh], [210, cy - hh], [210, cy], [170, cy]]) // P
    L([[256, cy + hh], [256, cy - hh], [300, cy - hh]]); L([[256, cy], [292, cy]]); L([[256, cy + hh], [300, cy + hh]]) // E
    L([[336, cy + hh], [336, cy - hh], [392, cy + hh], [392, cy - hh]]) // N
    x.shadowBlur = 0; x.fillStyle = '#facc15'; x.font = "800 18px 'Exo 2', sans-serif"; x.textAlign = 'center'; x.fillText('LATE · TOKENS · HIGH SCORES', 256 + 100, 138)
    // soda machine front (backlit), 256 x 352
    const vx = 0, vy = 160
    x.shadowBlur = 0
    const bg = x.createLinearGradient(0, vy, 0, vy + 352); bg.addColorStop(0, '#c4202c'); bg.addColorStop(1, '#6e0f18'); x.fillStyle = bg; x.fillRect(vx, vy, 256, 352)
    x.fillStyle = '#fff'; x.font = "900 34px Rubik, 'Exo 2', sans-serif"; x.textAlign = 'center'; x.fillText('FIZZ-O', 128, vy + 34)
    x.font = "800 13px 'Exo 2', sans-serif"; x.fillText('ICE COLD', 128, vy + 54)
    x.fillStyle = 'rgba(10,6,10,.85)'; x.fillRect(vx + 14, vy + 66, 228, 190)
    const cols = ['#2dd4bf', '#f97316', '#a3e635', '#e879f9', '#facc15', '#60a5fa', '#f43f5e', '#fde047']
    for (let rw = 0; rw < 4; rw++) for (let c = 0; c < 6; c++) { x.fillStyle = cols[(rw * 3 + c * 5) % cols.length]; x.fillRect(vx + 22 + c * 37, vy + 74 + rw * 46, 24, 38); x.fillStyle = 'rgba(255,255,255,.35)'; x.fillRect(vx + 24 + c * 37, vy + 76 + rw * 46, 4, 34) }
    x.fillStyle = '#16161a'; x.fillRect(vx + 14, vy + 268, 228, 70); x.fillStyle = '#ffb93a'; x.fillRect(vx + 30, vy + 280, 70, 14); x.fillStyle = '#0a0a0c'; x.fillRect(vx + 120, vy + 282, 100, 40); x.fillStyle = '#2a2a2e'; x.fillRect(vx + 30, vy + 304, 70, 24)
    // change machine front, 256 x 352
    const cx = 256
    x.fillStyle = '#5a636f'; x.fillRect(cx, vy, 256, 352); x.fillStyle = 'rgba(255,255,255,.12)'; x.fillRect(cx, vy, 256, 6)
    x.fillStyle = '#0b0b10'; x.fillRect(cx + 24, vy + 24, 208, 70); x.fillStyle = '#19e66b'; x.font = "900 26px 'Exo 2', monospace"; x.fillText('INSERT BILL', cx + 128, vy + 66)
    x.fillStyle = '#facc15'; x.font = "900 30px Rubik, sans-serif"; x.fillText('CHANGE', cx + 128, vy + 134)
    x.fillStyle = '#0b0b10'; x.fillRect(cx + 40, vy + 160, 176, 22); x.fillStyle = '#ff3b3b'; x.fillRect(cx + 40, vy + 160, 176, 4)
    x.fillStyle = '#0b0b10'; x.fillRect(cx + 70, vy + 240, 116, 56); x.fillStyle = '#3b3f48'; x.fillRect(cx + 74, vy + 244, 108, 8)
    x.fillStyle = '#fff'; x.font = "800 13px 'Exo 2', sans-serif"; x.fillText('1 TOKEN  ·  $0.25', cx + 128, vy + 218)
  }, 703)
}

// ---------------------------------------------------------------- poster atlas: original generic flyers with creases, stains, fading, torn edges
const TITLES = ['HIGH SCORE NIGHT', 'TOKENS 4 FOR $1', 'NO FOOD OR DRINK', 'TOURNAMENT SAT 8PM', 'BEAT THE CLOCK', 'INSERT COIN TO CONTINUE', 'BOSS RUSH WEEKEND', 'LOST A QUARTER?', 'NEW! GAME INSIDE', 'PLAYER ONE WANTED', 'RETRO RUMBLE', 'NO LOITERING', 'LADIES NIGHT FREE PLAY', 'TEAM UP: 2P MODE', 'WANTED: HIGH SCORER', 'COMBO KING CONTEST']
const PW = 128, PH = 192, PCOLS = 4
const NOTE = TITLES.length // OUT OF ORDER
const SCRAP = TITLES.length + 1 // torn remnants left on the wall
function posterAtlas() {
  const rows = Math.ceil((TITLES.length + 2) / PCOLS)
  const tex = mk(PW * PCOLS, PH * rows, (x, r) => {
    const draw = (i: number, title: string, mode: 'poster' | 'note' | 'scrap') => {
      const ox = (i % PCOLS) * PW, oy = Math.floor(i / PCOLS) * PH
      x.save(); x.translate(ox, oy); x.beginPath(); x.rect(0, 0, PW, PH); x.clip()
      if (mode === 'note') {
        x.fillStyle = '#e8e2c8'; x.fillRect(0, 0, PW, PH); x.fillStyle = '#b00'; x.font = '900 34px sans-serif'; x.textAlign = 'center'; x.textBaseline = 'middle'
        x.fillText('OUT OF', PW / 2, 56); x.fillText('ORDER', PW / 2, 100); x.fillStyle = '#333'; x.font = '700 12px sans-serif'; x.fillText('sorry!  -mgmt', PW / 2, 150)
        x.fillStyle = 'rgba(60,40,10,.25)'; x.fillRect(0, 0, PW, PH * 0.12)
      } else if (mode === 'scrap') {
        for (let k = 0; k < 6; k++) { // torn strips of older flyers and tape residue
          const h1 = r() * 360, sx = (k % 3) * (PW / 3), sy = Math.floor(k / 3) * (PH / 2)
          x.fillStyle = `hsl(${h1},${40 + r() * 30}%,${20 + r() * 25}%)`; x.beginPath(); x.moveTo(sx, sy)
          for (let t = 0; t <= 6; t++) x.lineTo(sx + (PW / 3) * (t / 6), sy + (t % 2 ? 4 : 0) + r() * 4)
          x.lineTo(sx + PW / 3, sy + PH / 2 - 6); for (let t = 6; t >= 0; t--) x.lineTo(sx + (PW / 3) * (t / 6), sy + PH / 2 - 6 - r() * 18); x.fill()
          x.fillStyle = 'rgba(210,205,180,.5)'; x.fillRect(sx + 6, sy + 2, 22, 7)
        }
      } else {
        const h1 = r() * 360, v = Math.floor(r() * 3), bg = x.createLinearGradient(0, 0, 0, PH); bg.addColorStop(0, `hsl(${h1},70%,30%)`); bg.addColorStop(1, `hsl(${h1 + 60},70%,12%)`)
        x.fillStyle = bg; x.fillRect(0, 0, PW, PH)
        if (v === 0) { x.fillStyle = `hsl(${h1 + 160},90%,60%)`; x.beginPath(); x.arc(PW * (0.3 + r() * 0.4), PH * 0.38, 28 + r() * 16, 0, 7); x.fill() }
        else if (v === 1) { x.strokeStyle = `hsl(${h1 + 160},90%,60%)`; x.lineWidth = 5; for (let k = 0; k < 4; k++) { x.beginPath(); x.moveTo(0, PH * 0.15 + k * 18); x.lineTo(PW, PH * 0.4 + k * 12); x.stroke() } }
        else { x.fillStyle = `hsl(${h1 + 180},90%,62%)`; x.beginPath(); for (let k = 0; k < 16; k++) { const a = (k / 16) * 6.283, rr = k % 2 ? 14 : 40; x.lineTo(PW / 2 + Math.cos(a) * rr, PH * 0.38 + Math.sin(a) * rr) } x.closePath(); x.fill() }
        x.globalAlpha = 0.5; for (let k = 0; k < 7; k++) { x.fillStyle = `hsl(${h1 + 30},80%,${40 + k * 4}%)`; x.fillRect(0, PH * 0.5 + k * 9, PW, 4) } x.globalAlpha = 1
        x.fillStyle = '#fff'; x.shadowColor = '#000'; x.shadowBlur = 4; x.font = "900 17px Rubik, 'Exo 2', sans-serif"; x.textAlign = 'center'; x.textBaseline = 'middle'
        const words = title.split(' '), lines: string[] = []; let cur = ''
        for (const w of words) { if ((cur + ' ' + w).trim().length > 11) { lines.push(cur); cur = w } else cur = (cur + ' ' + w).trim() }
        lines.push(cur)
        lines.forEach((l, k) => x.fillText(l, PW / 2, PH * 0.78 + (k - (lines.length - 1) / 2) * 20, PW - 10)); x.shadowBlur = 0
        // age: sun fade, stains, creases, grime
        x.fillStyle = `rgba(150,140,130,${0.12 + r() * 0.3})`; x.fillRect(0, 0, PW, PH)
        for (let k = 0; k < 3; k++) { const sx = r() * PW, sy = r() * PH, rad = 14 + r() * 34, g = x.createRadialGradient(sx, sy, 0, sx, sy, rad); g.addColorStop(0, 'rgba(60,36,10,.4)'); g.addColorStop(1, 'rgba(60,36,10,0)'); x.fillStyle = g; x.fillRect(sx - rad, sy - rad, rad * 2, rad * 2) }
        x.strokeStyle = 'rgba(255,255,255,.2)'; x.lineWidth = 1; x.beginPath(); x.moveTo(0, PH / 2); x.lineTo(PW, PH / 2 + (r() - 0.5) * 4); x.moveTo(PW / 2, 0); x.lineTo(PW / 2 + (r() - 0.5) * 4, PH); x.stroke()
        x.strokeStyle = 'rgba(0,0,0,.25)'; x.beginPath(); x.moveTo(0, PH / 2 + 1); x.lineTo(PW, PH / 2 + 1); x.moveTo(PW / 2 + 1, 0); x.lineTo(PW / 2 + 1, PH); x.stroke()
        x.fillStyle = 'rgba(0,0,0,.35)'; for (let k = 0; k < 40; k++) x.fillRect(r() * PW, r() * PH, 1 + r() * 4, 1)
        const dg = x.createLinearGradient(0, PH * 0.7, 0, PH); dg.addColorStop(0, 'rgba(0,0,0,0)'); dg.addColorStop(1, 'rgba(0,0,0,.35)'); x.fillStyle = dg; x.fillRect(0, PH * 0.7, PW, PH * 0.3)
        // tape on top, torn jagged edges (alpha cut-outs)
        x.fillStyle = 'rgba(235,230,200,.6)'; x.fillRect(PW / 2 - 14, 0, 28, 9); x.fillRect(2, 0, 16, 8)
        x.globalCompositeOperation = 'destination-out'; x.fillStyle = '#000'
        if (r() < 0.6) { x.beginPath(); x.moveTo(0, PH); for (let t = 0; t <= 12; t++) x.lineTo((PW * t) / 12, PH - (t % 2 ? 2 : 9) * r() - 1); x.lineTo(PW, PH); x.fill() }
        if (r() < 0.5) { x.beginPath(); x.moveTo(0, 0); x.lineTo(0, 30 + r() * 30); x.lineTo(10 + r() * 14, 0); x.fill() }
        x.globalCompositeOperation = 'source-over'
      }
      x.restore()
    }
    TITLES.forEach((t, i) => draw(i, t, 'poster')); draw(NOTE, '', 'note'); draw(SCRAP, '', 'scrap')
  }, 702)
  tex.generateMipmaps = true; tex.minFilter = THREE.LinearMipmapLinearFilter
  const rect = (i: number): [number, number, number, number] => { const c = i % PCOLS, rw = Math.floor(i / PCOLS); return [(c * PW) / (PW * PCOLS), 1 - ((rw + 1) * PH) / (PH * rows), ((c + 1) * PW) / (PW * PCOLS), 1 - (rw * PH) / (PH * rows)] }
  return { tex, rect }
}

/** Poster quad with an optional peeling corner (the corner lifts off the wall and curls). */
function posterGeo(w: number, h: number, curl: number, corner: number, rect: [number, number, number, number]) {
  const g = new THREE.PlaneGeometry(w, h, 6, 8), p = g.attributes.position
  if (curl > 0) {
    const sx = corner & 1 ? 1 : -1, sy = corner & 2 ? 1 : -1, smax = (w / 2) * sx * sx + (h / 2) * sy * sy, R = Math.min(w, h) * 0.5 * curl
    for (let i = 0; i < p.count; i++) {
      const x = p.getX(i), y = p.getY(i), s = x * sx + y * sy
      if (s > smax - R) { const t = (s - (smax - R)) / R, k = t * t; p.setZ(i, 0.006 + k * R * 0.42); p.setX(i, x - sx * k * R * 0.16); p.setY(i, y - sy * k * R * 0.16) }
    }
    g.computeVertexNormals()
  }
  const uv = g.attributes.uv
  for (let i = 0; i < uv.count; i++) uv.setXY(i, rect[0] + uv.getX(i) * (rect[2] - rect[0]), rect[1] + uv.getY(i) * (rect[3] - rect[1]))
  return g
}

// ---------------------------------------------------------------- the room
interface Troffer { x: number; z: number; rot: number }

export function Room({ world, slots }: { world: World; slots: Slot[] }) {
  const T = textures()
  const built = useMemo(() => {
    const { halfW, L, aisles } = world
    const H = CEIL, mid = H / 2
    const wr = rng(808)
    // --- walls (panelled, per-panel tint) + fixtures
    const wp: G[] = []
    wp.push(...wallPlane(LOBBY_HALF * 2, H, [0, mid, 0], 0, wr, 1.9))
    wp.push(...wallPlane(LOBBY, H, [-LOBBY_HALF, mid, LOBBY / 2], Math.PI / 2, wr, 1.9), ...wallPlane(LOBBY, H, [LOBBY_HALF, mid, LOBBY / 2], -Math.PI / 2, wr, 1.9))
    wp.push(...wallPlane(CONC * 2, H, [0, mid, L], Math.PI, wr, 1.2))
    for (const sd of [-1, 1]) wp.push(...wallPlane(LOBBY_HALF - CONC, H, [sd * (CONC + LOBBY_HALF) / 2, mid, LOBBY], Math.PI, wr, 1.9))
    for (const a of aisles) {
      const x0 = CONC, x1 = CONC + a.len, cx = a.side * (x0 + x1) / 2, len = x1 - x0
      wp.push(...wallPlane(len, H, [cx, mid, a.zc - AW], 0, wr), ...wallPlane(len, H, [cx, mid, a.zc + AW], Math.PI, wr), ...wallPlane(AW * 2, H, [a.side * x1, mid, a.zc], a.side > 0 ? -Math.PI / 2 : Math.PI / 2, wr))
    }
    const r = rng(404)
    // ceiling plenum vents, conduit and cable runs
    for (let z = 5; z < L - 2; z += 9) wp.push(box(1.0, 0.04, 0.6, 0.05, (r() - 0.5) * 3, CEIL - 0.02, z))
    const conduit = (x0: number, x1: number, y: number, z: number) => {
      const len = Math.abs(x1 - x0), cx = (x0 + x1) / 2
      wp.push(box(len, 0.045, 0.045, '#25252c', cx, y, z), box(len, 0.012, 0.03, '#4a4a55', cx, y + 0.026, z))
      for (let k = 0.5; k < len; k += 1.6) wp.push(box(0.03, 0.09, 0.06, '#16161b', Math.min(x0, x1) + k, y, z))
      for (let k = 0; k < 3 + Math.floor(r() * 3); k++) { // drooping cables between brackets
        const sx = Math.min(x0, x1) + 0.5 + r() * (len - 2), seg = 1.0 + r() * 1.0, sag = 0.12 + r() * 0.2, drop = r() < 0.5 ? 0.1 : -0.1
        for (let i = 0; i < 6; i++) { const t0 = i / 6, t1 = (i + 1) / 6, y0 = y - 0.04 - sag * 4 * t0 * (1 - t0), y1 = y - 0.04 - sag * 4 * t1 * (1 - t1); wp.push(box(seg / 6 + 0.01, 0.014, 0.014, '#0c0c10', sx + seg * (t0 + t1) / 2, (y0 + y1) / 2, z + drop * 0.1, 0, 0, Math.atan2(y1 - y0, seg / 6))) }
      }
    }
    for (const a of aisles) {
      for (let x = CONC + 3; x < CONC + a.len - 1; x += 7 + r() * 4) wp.push(box(0.8, 0.04, 0.5, 0.05, a.side * x, CEIL - 0.02, a.zc + (r() - 0.5) * 3))
      const lo = a.side * (CONC + 0.4), hi = a.side * (CONC + a.len - 0.3)
      conduit(lo, hi, 3.85, a.zc - AW + 0.05); if (r() < 0.7) conduit(lo, hi, 3.6, a.zc + AW - 0.05)
    }
    // troffer housings (recessed fluorescent fixtures: metal frame around an emissive prismatic lens, see `lens` below)
    const troffers: Troffer[] = []
    for (let z = 3; z < L - 1; z += 6) troffers.push({ x: 0, z, rot: Math.PI / 2 })
    for (const a of aisles) for (let x = CONC + 2; x < CONC + a.len - 1; x += 4.5) troffers.push({ x: a.side * x, z: a.zc, rot: 0 })
    for (const zz of [2.0, 5.0]) for (const xx of [-9.5, -5.0, 5.0, 9.5]) troffers.push({ x: xx, z: zz, rot: 0 }) // entrance lobby fixtures
    for (const t of troffers) {
      wp.push(box(2.66, 0.07, 0.72, '#2a2a30', t.x, CEIL - 0.035, t.z, 0, -t.rot), box(2.5, 0.03, 0.04, '#4a4a52', t.x, CEIL - 0.08, t.z, 0, -t.rot), box(0.04, 0.03, 0.62, '#4a4a52', t.x, CEIL - 0.08, t.z, 0, -t.rot))
    }
    const walls = merge(wp)
    // dropped ceiling
    const ceilG = new THREE.PlaneGeometry(halfW * 2, L); ceilG.rotateX(Math.PI / 2); ceilG.translate(0, CEIL, L / 2)
    { const uv = ceilG.attributes.uv; for (let i = 0; i < uv.count; i++) uv.setXY(i, (uv.getX(i) * halfW * 2) / CEIL_SPAN, (uv.getY(i) * L) / CEIL_SPAN) }

    // --- floors
    const carpetG = new THREE.PlaneGeometry(halfW * 2, L); carpetG.rotateX(-Math.PI / 2); carpetG.translate(0, 0, L / 2)
    { const uv = carpetG.attributes.uv; for (let i = 0; i < uv.count; i++) uv.setXY(i, uv.getX(i) * (halfW * 2) / 4, uv.getY(i) * L / 4) }
    const tile = new THREE.PlaneGeometry(CONC * 2, L); tile.rotateX(-Math.PI / 2); tile.translate(0, 0.004, L / 2)
    { const uv = tile.attributes.uv; for (let i = 0; i < uv.count; i++) uv.setXY(i, uv.getX(i) * CONC * 2, uv.getY(i) * L) }
    const wearG = new THREE.PlaneGeometry(halfW * 2, L); wearG.rotateX(-Math.PI / 2); wearG.translate(0, 0.007, L / 2)
    const paths = [{ x0: 0, z0: 0.6, x1: 0, z1: L - 1, w: 2.6 }, { x0: -LOBBY_HALF + 2, z0: 3.2, x1: LOBBY_HALF - 2, z1: 3.2, w: 3.2 }]
    for (const a of aisles) paths.push({ x0: a.side * CONC, z0: a.zc, x1: a.side * (CONC + a.len - 1), z1: a.zc, w: 1.7 })
    const wear = wearDecal({ halfW, L, paths, seed: 6606 })

    // --- signs: blades facing the concourse axis, side blades at aisle mouths, exit, booth sign
    const sa = signAtlas(world)
    const sp: G[] = [], neon: G[] = [], glow: G[] = [], arrows: G[] = []
    const face = (w: number, h: number, i: number, x: number, y: number, z: number, ry: number) => sp.push(prep(place(new THREE.PlaneGeometry(w, h), x, y, z, 0, ry), 1, sa.rect(i)))
    const nc = (hex: string, k = 1) => new THREE.Color(hex).multiplyScalar(k)
    aisles.forEach((a, i) => {
      const x = a.side * 1.75, y = 3.0, zc = a.zc, W = 3.0, Hh = 0.75
      face(W, Hh, i, x, y, zc - 0.03, Math.PI); face(W, Hh, i, x, y, zc + 0.03, 0)
      const col = new THREE.Color(a.color)
      neon.push(box(W + 0.1, 0.05, 0.07, col, x, y + Hh / 2 + 0.02, zc), box(W + 0.1, 0.05, 0.07, col, x, y - Hh / 2 - 0.02, zc), box(0.05, Hh + 0.1, 0.07, col, x - W / 2 - 0.02, y, zc), box(0.05, Hh + 0.1, 0.07, col, x + W / 2 + 0.02, y, zc))
      for (const hx of [-1.2, 1.2]) neon.push(box(0.012, CEIL - y - Hh / 2, 0.012, 0.05, x + hx, (CEIL + y + Hh / 2) / 2, zc))
      const bx = a.side * (CONC - 0.15)
      face(2.0, 0.5, i, bx - a.side * 0.03, 3.82, zc, a.side > 0 ? -Math.PI / 2 : Math.PI / 2); face(2.0, 0.5, i, bx + a.side * 0.03, 3.82, zc, a.side > 0 ? Math.PI / 2 : -Math.PI / 2)
      neon.push(box(0.05, 0.56, 2.06, col, bx, 3.82, zc))
      neon.push(box(0.012, CEIL - 4.1, 0.012, 0.05, bx, (CEIL + 4.1) / 2, zc - 0.9), box(0.012, CEIL - 4.1, 0.012, 0.05, bx, (CEIL + 4.1) / 2, zc + 0.9))
      const gl = new THREE.PlaneGeometry(5.0, 2.4); glow.push(prep(place(gl, x, y, zc + 0.35, 0, Math.PI), nc(a.color, 0.18)))
      // coloured wall-wash: the aisle's end wall and the upper wall above the cabinets never fall to black
      glow.push(prep(place(new THREE.PlaneGeometry(AW * 2, 4), a.side * (CONC + a.len - 0.05), 2.1, zc, 0, a.side > 0 ? -Math.PI / 2 : Math.PI / 2), nc(a.color, 0.34)))
      for (let gx = CONC + 2; gx < CONC + a.len - 1; gx += 4.6) for (const sz of [-1, 1]) glow.push(prep(place(new THREE.PlaneGeometry(5.4, 2.2), a.side * gx, 3.1, zc + sz * (AW - 0.05), 0, sz < 0 ? 0 : Math.PI), nc(a.color, 0.15)))
      const dir = a.side
      for (let ax = 0.9; ax < CONC + 1.6; ax += 0.85) {
        const g = new THREE.PlaneGeometry(0.55, 0.55); g.rotateZ(dir < 0 ? Math.PI : 0); g.rotateX(-Math.PI / 2); g.translate(dir * ax, 0.016, zc)
        arrows.push(prep(g, col))
      }
      neon.push(box((CONC + 1.6) - 0.5, 0.004, 0.07, nc(a.color, 0.5), dir * ((CONC + 1.6 + 0.5) / 2), 0.012, zc - 0.42), box((CONC + 1.6) - 0.5, 0.004, 0.07, nc(a.color, 0.5), dir * ((CONC + 1.6 + 0.5) / 2), 0.012, zc + 0.42))
      neon.push(box(0.2, 0.012, AW * 2 - 0.4, col, a.side * (CONC + 0.1), 0.012, zc))
    })
    const exitI = aisles.length + 1
    face(1.1, 0.275, exitI, 0, 3.4, L - 0.04, Math.PI); face(1.1, 0.275, exitI, LOBBY_HALF - 0.05, 3.4, 3.5, -Math.PI / 2)
    face(3.6, 0.9, aisles.length, BOOTH.x, 3.0, 0.4, 0)
    const ringCols = ['#22d3ee', '#d946ef', '#facc15']
    ;[1.7, 1.25, 0.8].forEach((rad, i) => { const g = new THREE.TorusGeometry(rad, 0.05, 6, 48); neon.push(prep(place(g, 0, 2.4, L - 0.2, 0, Math.PI), ringCols[i])) })
    neon.push(prep(place(new THREE.CircleGeometry(0.18, 16), 0, 2.4, L - 0.2, 0, Math.PI), '#ffffff'))

    // --- booth (wood, counter top) with static prizes
    const bw: G[] = [
      box(BOOTH.w, 1.1, BOOTH.d, 0.9, BOOTH.x, 0.55, BOOTH.z), box(BOOTH.w + 0.1, 0.06, BOOTH.d + 0.1, new THREE.Color('#b9bdc9'), BOOTH.x, 1.12, BOOTH.z),
      box(BOOTH.w + 0.4, 2.8, 0.2, 0.8, BOOTH.x, 1.3, 0.2),
    ]
    const NEONS = ['#22d3ee', '#d946ef', '#facc15', '#4ade80', '#fb7185', '#60a5fa']
    const rpz = rng(5)
    for (let i = 0; i < 30; i++) {
      const row = Math.floor(i / 10), col = i % 10, sw = 0.25 + rpz() * 0.12, sh = 0.25 + rpz() * 0.2
      bw.push(box(sw, sh, 0.25, new THREE.Color(NEONS[i % NEONS.length]).multiplyScalar(0.7), BOOTH.x - BOOTH.w / 2 + 0.4 + col * 0.4, 0.95 + row * 0.55, 0.45, 0, (rpz() - 0.5) * 0.6))
    }
    const boothWood = merge(bw)
    const glass = new THREE.BoxGeometry(BOOTH.w - 0.2, 0.5, BOOTH.d - 0.2); glass.translate(BOOTH.x, 1.4, BOOTH.z)

    // --- props, seeded: trash cans (some tipped), stools, change + soda machines, cups, litter, cables, wet-floor signs, cable ramps
    const props: G[] = []
    const rp = rng(909 + slots.length)
    const can = (x: number, z: number) => {
      const v = rp()
      if (v < 0.22) { // knocked over
        props.push(cyl(0.22, 0.19, 0.72, '#3b4a44', x, 0.2, z, 12, 0, 0, Math.PI / 2 + (rp() - 0.5) * 0.3), cyl(0.2, 0.2, 0.02, '#161b19', x + 0.37, 0.2, z, 12, 0, 0, Math.PI / 2))
        for (let k = 0; k < 7; k++) props.push(box(0.1 + rp() * 0.08, 0.02, 0.1 + rp() * 0.1, rp() < 0.5 ? '#c9c2a8' : '#8a4a3a', x + 0.5 + rp() * 0.9, 0.012, z + (rp() - 0.5) * 0.7, 0, rp() * 6))
      } else {
        props.push(cyl(0.22, 0.19, 0.72, v < 0.5 ? '#3b4a44' : '#4a4540', x, 0.36, z, 12), cyl(0.235, 0.235, 0.05, '#1e2724', x, 0.74, z, 12), box(0.2, 0.03, 0.2, 0.05, x, 0.78, z))
        if (v > 0.8) props.push(cyl(0.2, 0.15, 0.18, '#15171a', x, 0.85, z, 8)) // overflowing bag
      }
    }
    const stool = (x: number, z: number) => {
      if (rp() < 0.15) { props.push(cyl(0.16, 0.16, 0.06, '#7a1f2a', x, 0.16, z, 12, 0, 0, Math.PI / 2 - 0.1), cyl(0.02, 0.03, 0.6, '#9aa0aa', x + 0.3, 0.1, z, 6, 0, 0, Math.PI / 2)); return }
      props.push(cyl(0.16, 0.16, 0.06, rp() < 0.5 ? '#7a1f2a' : '#1f3a7a', x, 0.62, z, 12), cyl(0.02, 0.03, 0.6, '#9aa0aa', x, 0.3, z, 6), cyl(0.15, 0.15, 0.02, '#9aa0aa', x, 0.01, z, 10))
    }
    for (const a of aisles) { can(a.side * (CONC + a.len - 0.6), a.zc - AW + 0.35); if (rp() < 0.5) can(a.side * (CONC + 1.0), a.zc + AW - 0.3) }
    can(-LOBBY_HALF + 0.5, 0.9); can(LOBBY_HALF - 0.5, 6.2); can(3.6, LOBBY - 0.4); can(-2.6, L - 0.5); can(2.6, L - 0.5)
    for (const s of slots) if (rp() < 0.11 && s.spec.kind !== 'hologram') { const f = Math.sin(s.rotY), g = Math.cos(s.rotY); stool(s.pos.x + f * (s.spec.d / 2 + 0.55) + g * 0.1, s.pos.z + g * (s.spec.d / 2 + 0.55) - f * 0.1) }
    // lobby machines on the lobby's far wall, flanking the concourse mouth (so they are in view from the spawn): change machine + soda vending machine (art quads go in `propArt`)
    const WZ = LOBBY, FR = Math.PI // wall plane z, rotation that makes a quad face -z (toward the spawn)
    props.push(box(0.75, 1.55, 0.45, '#5b6470', -5.0, 0.78, WZ - 0.25), box(0.76, 0.06, 0.46, '#2a2d35', -5.0, 1.56, WZ - 0.25), box(0.7, 0.1, 0.02, 0.03, -5.0, 0.22, WZ - 0.49))
    props.push(box(0.95, 1.85, 0.86, '#8c1520', -6.5, 0.93, WZ - 0.44), box(0.97, 0.06, 0.88, '#2a0a0e', -6.5, 1.86, WZ - 0.44), box(0.9, 0.12, 0.03, 0.03, -6.5, 0.1, WZ - 0.88))
    const pArt = propAtlas()
    const artQ: G[] = []
    artQ.push(prep(place(new THREE.PlaneGeometry(0.66, 0.66 * (352 / 256) * 0.78), -5.0, 0.98, WZ - 0.4955, 0, FR), 1, [PROP_RECT.change[0], PROP_RECT.change[1], PROP_RECT.change[2], PROP_RECT.change[3]]))
    artQ.push(prep(place(new THREE.PlaneGeometry(0.84, 1.15), -6.5, 1.02, WZ - 0.8765, 0, FR), 1, [PROP_RECT.vend[0], PROP_RECT.vend[1], PROP_RECT.vend[2], PROP_RECT.vend[3]]))
    // neon OPEN sign on the same wall, right of the concourse mouth
    props.push(box(1.36, 0.52, 0.05, '#0a0a10', 5.4, 2.55, WZ - 0.045))
    artQ.push(prep(place(new THREE.PlaneGeometry(1.3, 0.42), 5.4, 2.55, WZ - 0.073, 0, FR), 1, [PROP_RECT.open[0], PROP_RECT.open[1], PROP_RECT.open[2], PROP_RECT.open[3]]))
    // a bench and a trash can by the OPEN sign, plus a worn doormat strip at the entrance
    props.push(box(1.5, 0.06, 0.4, '#3a2a1e', 5.4, 0.46, WZ - 0.3), box(0.06, 0.44, 0.34, '#1a1a1e', 4.8, 0.22, WZ - 0.3), box(0.06, 0.44, 0.34, '#1a1a1e', 6.0, 0.22, WZ - 0.3))
    props.push(box(2.4, 0.012, 1.0, '#151219', 0, 0.011, 0.9), box(2.3, 0.004, 0.06, '#7a1f2a', 0, 0.02, 0.55))
    glow.push(prep(place(new THREE.PlaneGeometry(3.4, 1.7), 5.4, 2.55, WZ - 0.35, 0, FR), nc('#ff3fb4', 0.2)), prep(place(new THREE.PlaneGeometry(2.4, 2.8), -6.5, 1.1, WZ - 0.95, 0, FR), nc('#ff5a3a', 0.14)), prep(place(new THREE.PlaneGeometry(1.4, 1.8), -5.0, 1.0, WZ - 0.7, 0, FR), nc('#44ff99', 0.07)))
    // warm wall-wash on the lobby walls (additive, no lights needed): keeps the room reading as lit all the way to its corners
    for (const sd of [-1, 1]) {
      for (let k = 0; k < 2; k++) glow.push(prep(place(new THREE.PlaneGeometry(6.2, 3.4), sd * (CONC + 1.2 + k * 3.4), 2.3, WZ - 0.04, 0, FR), nc(k % 2 ? '#8f7bd8' : '#d9a56a', 0.2)))
      for (let k = 0; k < 2; k++) glow.push(prep(place(new THREE.PlaneGeometry(6.2, 3.4), sd * (LOBBY_HALF - 0.04), 2.3, 1.8 + k * 3.4, 0, -sd * Math.PI / 2), nc(k % 2 ? '#d9a56a' : '#8f7bd8', 0.2)))
    }
    glow.push(prep(place(new THREE.PlaneGeometry(7, 3.4), -4, 2.3, 0.04, 0, 0), nc('#d9a56a', 0.2)), prep(place(new THREE.PlaneGeometry(7, 3.4), 4, 2.3, 0.04, 0, 0), nc('#8f7bd8', 0.2)))
    // soda cups on some control panels
    for (const s of slots) if ((s.spec.kind === 'classic' || s.spec.kind === 'deluxe') && hash(s.game.id + 'cup') % 100 < 22) {
      const c = new THREE.Matrix4().compose(s.pos, new THREE.Quaternion().setFromAxisAngle(new THREE.Vector3(0, 1, 0), s.rotY), new THREE.Vector3(s.spec.s, s.spec.s, s.spec.s))
      const g = cyl(0.033, 0.026, 0.1, hash(s.game.id) % 2 ? '#e8e8ee' : '#c8262b', (((hash(s.game.id + 'x') % 100) / 100) - 0.5) * 0.3, s.spec.kind === 'deluxe' ? 1.1 : 1.12, s.spec.kind === 'deluxe' ? 0.36 : 0.33, 8)
      props.push(g.applyMatrix4(c))
    }
    // floor litter: cups (some lying down), flyers, tickets, wet-floor signs, yellow cable ramps
    const walk = (): [number, number] => { for (let k = 0; k < 20; k++) { const x = (rp() - 0.5) * 2 * (halfW - 2), z = 1 + rp() * (L - 2); if (world.walkable(x, z)) return [x, z] } return [0, 2] }
    for (let i = 0; i < 70; i++) {
      const [x, z] = walk(), k = rp()
      if (k < 0.3) props.push(cyl(0.035, 0.027, 0.11, rp() < 0.5 ? '#e8e8ee' : '#c8262b', x, 0.035, z, 8, 0, 0, rp() < 0.7 ? Math.PI / 2 : 0))
      else if (k < 0.8) props.push(box(0.1 + rp() * 0.1, 0.003, 0.08 + rp() * 0.12, rp() < 0.4 ? '#d8d0b0' : NEONS[Math.floor(rp() * 6)], x, 0.009, z, 0, rp() * 6))
      else props.push(box(0.05, 0.003, 0.12, '#e8c84a', x, 0.009, z, 0, rp() * 6))
    }
    for (let i = 0; i < 2; i++) { const [x, z] = walk(), a = rp() * 6; props.push(box(0.34, 0.5, 0.025, '#d8b31a', x, 0.26, z, 0, a), box(0.3, 0.02, 0.22, '#c8a216', x, 0.012, z, 0, a)) } // wet-floor signs
    for (let i = 0; i < 18; i++) {
      const s = slots[Math.floor(rp() * slots.length)], f = Math.sin(s.rotY), g = Math.cos(s.rotY)
      let cx = s.pos.x + f * (s.spec.d / 2 + 0.3), cz = s.pos.z + g * (s.spec.d / 2 + 0.3), ang = s.rotY + (rp() - 0.5)
      for (let k = 0; k < 4; k++) { const ln = 0.5 + rp() * 0.5; props.push(box(0.025, 0.02, ln, 0.04, cx + Math.sin(ang) * ln / 2, 0.012, cz + Math.cos(ang) * ln / 2, 0, ang)); cx += Math.sin(ang) * ln; cz += Math.cos(ang) * ln; ang += (rp() - 0.5) * 1.1 }
      if (rp() < 0.3) props.push(box(0.3, 0.025, 0.5, '#b8941a', cx, 0.014, cz, 0, ang), box(0.3, 0.03, 0.04, 0.05, cx, 0.016, cz, 0, ang))
    }
    for (const a of aisles) for (let k = 0; k < 2; k++) { const x = a.side * (CONC + 2 + rp() * Math.max(1, a.len - 4)), s = rp() < 0.5 ? -1 : 1; props.push(box(0.7, 0.4, 0.05, '#222228', x, 3.65, a.zc + s * (AW - 0.02))) }
    const propGeo = merge(props)
    const propArt = merge(artQ)

    // --- posters: layered, curling and half torn off; one cabinet carries an OUT OF ORDER note
    const pa = posterAtlas()
    const pp: G[] = []
    const spot = (x: number, y: number, z: number, ry: number) => {
      const nz = Math.cos(ry)
      const layers = rp() < 0.4 ? 1 : rp() < 0.6 ? 2 : 3
      for (let k = 0; k < layers; k++) {
        const off = k * 0.007, w = 0.52 + rp() * 0.32, curl = rp() < 0.4 ? 0.7 + rp() * 0.6 : 0
        const px = x + Math.cos(ry) * (k ? (rp() - 0.5) * 0.5 : 0), pz = z - Math.sin(ry) * (k ? (rp() - 0.5) * 0.5 : 0)
        pp.push(prep(place(posterGeo(w, w * 1.5, curl, Math.floor(rp() * 4), pa.rect(Math.floor(rp() * TITLES.length))), px + Math.sin(ry) * off, y + (k ? (rp() - 0.5) * 0.35 : 0), pz + nz * off, 0, ry, (rp() - 0.5) * 0.22), new THREE.Color().setScalar(0.5 + rp() * 0.4)))
      }
      if (rp() < 0.45) pp.push(prep(place(posterGeo(0.6, 0.6 * 1.5, 0, 0, pa.rect(SCRAP)), x + Math.cos(ry) * (rp() - 0.5) * 0.4 + Math.sin(ry) * -0.002, y - 0.1, z - Math.sin(ry) * (rp() - 0.5) * 0.4 + nz * -0.002, 0, ry, 0), new THREE.Color().setScalar(0.45)))
    }
    for (const a of aisles) for (let xx = CONC + 1.5; xx < CONC + a.len - 1.2; xx += 2.3 + rp() * 1.6) {
      if (rp() < 0.3) continue
      const s = rp() < 0.5 ? -1 : 1
      spot(a.side * xx, 2.75 + rp() * 0.4, a.zc + s * (AW - 0.015), s < 0 ? 0 : Math.PI)
    }
    for (let k = 0; k < 6; k++) { spot(-LOBBY_HALF + 0.015, 2.4 + rp() * 0.5, 1 + k * 1.0, Math.PI / 2); spot(LOBBY_HALF - 0.015, 2.4 + rp() * 0.5, 1 + k * 1.0, -Math.PI / 2) }
    for (let k = 0; k < 10; k++) spot(-4.1 + k * 1.5, 2.3 + rp() * 0.5, 0.015, 0)
    for (let k = 0; k < 4; k++) { spot(-CONC - 0.8 - k * 1.8, 2.3 + rp() * 0.5, LOBBY - 0.015, Math.PI); if (k !== 1) spot(CONC + 0.8 + k * 1.8, 2.7 + rp() * 0.4, LOBBY - 0.015, Math.PI) }
    const dead = slots.filter((s) => s.spec.kind === 'classic')[3]
    if (dead) {
      const g = prep(place(posterGeo(0.22, 0.33, 1, 1, pa.rect(NOTE)), 0.08, 1.32, 0.205, -0.14, 0, 0.1), 0.95)
      g.applyMatrix4(new THREE.Matrix4().compose(dead.pos, new THREE.Quaternion().setFromAxisAngle(new THREE.Vector3(0, 1, 0), dead.rotY), new THREE.Vector3(dead.spec.s, dead.spec.s, dead.spec.s)))
      pp.push(g)
    }
    const posters = merge(pp)

    // fluorescent troffer lenses (two 1.2 m lenses per fixture): one fixture flickers, one is dead, a few have a tired half
    const flickerFix = Math.min(1, troffers.length - 1), deadFix = Math.min(troffers.length - 1, 9 + (aisles.length % 3))
    const lensState: number[] = [] // per lens: 0 dead, 1 flicker, 2 steady
    const lensPos: { x: number; z: number; rot: number; fix: number }[] = []
    troffers.forEach((t, i) => {
      for (const k of [-1, 1]) {
        lensPos.push({ x: t.x + (t.rot ? 0 : k * 0.62), z: t.z + (t.rot ? k * 0.62 : 0), rot: t.rot, fix: i })
        lensState.push(i === deadFix ? 0 : i === flickerFix ? 1 : (hash('lens' + i + k) % 100 < 7 ? 0 : 2))
      }
    })
    return { walls, ceilG, carpetG, tile, wearG, wear, sa, signs: merge(sp), neon: merge(neon), glow: merge(glow), arrows: merge(arrows), boothWood, glass, propGeo, propArt, pArt, pa, posters, troffers, lensPos, lensState, flickerFix }
  }, [world, slots])

  const surf = useMemo(() => ({ carpet: carpet(), tile: floorTile(), wall: wall(), ceiling: ceiling(), lens: lensTexture() }), [])
  const mats = useMemo(() => ({
    wall: new THREE.MeshStandardMaterial({ map: surf.wall.map, normalMap: surf.wall.normalMap, roughnessMap: surf.wall.roughnessMap, normalScale: new THREE.Vector2(1.1, 1.1), roughness: 1, metalness: 0, vertexColors: true, envMapIntensity: 0.5 }),
    ceiling: new THREE.MeshStandardMaterial({ map: surf.ceiling.map, normalMap: surf.ceiling.normalMap, roughnessMap: surf.ceiling.roughnessMap, normalScale: new THREE.Vector2(1.2, 1.2), roughness: 1, metalness: 0, color: '#c4bdb0', envMapIntensity: 0.45 }),
    carpet: new THREE.MeshStandardMaterial({ map: surf.carpet.map, normalMap: surf.carpet.normalMap, roughnessMap: surf.carpet.roughnessMap, normalScale: new THREE.Vector2(1.0, 1.0), roughness: 1, metalness: 0, color: '#d0d0e0', envMapIntensity: 0.35 }),
    tile: new THREE.MeshStandardMaterial({ map: surf.tile.map, normalMap: surf.tile.normalMap, roughnessMap: surf.tile.roughnessMap, normalScale: new THREE.Vector2(0.9, 0.9), roughness: 1, metalness: 0.05, color: '#b0aeb8', envMapIntensity: 0.9, polygonOffset: true, polygonOffsetFactor: -1 }),
    wear: new THREE.MeshLambertMaterial({ map: built.wear, transparent: true, depthWrite: false, polygonOffset: true, polygonOffsetFactor: -2, polygonOffsetUnits: -2 }),
    sign: new THREE.MeshBasicMaterial({ map: built.sa.tex, toneMapped: false, side: THREE.FrontSide }),
    propArt: new THREE.MeshBasicMaterial({ map: built.pArt, toneMapped: false }),
    neon: new THREE.MeshBasicMaterial({ vertexColors: true, toneMapped: false }),
    glow: new THREE.MeshBasicMaterial({ map: T.radial, vertexColors: true, transparent: true, depthWrite: false, blending: THREE.AdditiveBlending, toneMapped: false }),
    arrows: new THREE.MeshBasicMaterial({ map: T.chevron, vertexColors: true, transparent: true, opacity: 0.85, depthWrite: false, polygonOffset: true, polygonOffsetFactor: -3, toneMapped: false }),
    wood: new THREE.MeshStandardMaterial({ map: T.wood, vertexColors: true, roughness: 0.7, metalness: 0 }),
    glass: new THREE.MeshBasicMaterial({ color: '#9fe8ff', transparent: true, opacity: 0.14, depthWrite: false }),
    props: new THREE.MeshStandardMaterial({ vertexColors: true, roughness: 0.62, metalness: 0.1, envMapIntensity: 0.6 }),
    poster: new THREE.MeshLambertMaterial({ map: built.pa.tex, vertexColors: true, alphaTest: 0.5, side: THREE.DoubleSide }),
    lens: new THREE.MeshBasicMaterial({ map: surf.lens, color: '#fff', toneMapped: false }),
    pool: new THREE.MeshBasicMaterial({ map: T.radial, color: '#fff', transparent: true, depthWrite: false, blending: THREE.AdditiveBlending, toneMapped: false, polygonOffset: true, polygonOffsetFactor: -3 }),
  }), [T, built, surf])

  const lensRef = useRef<THREE.InstancedMesh>(null)
  const poolRef = useRef<THREE.InstancedMesh>(null)
  const lgeo = useMemo(() => { const g = new THREE.PlaneGeometry(1.18, 0.56); g.rotateX(Math.PI / 2); return g }, [])
  const pgeo = useMemo(() => { const g = new THREE.PlaneGeometry(1, 1); g.rotateX(-Math.PI / 2); return g }, [])
  const WHITE = useMemo(() => new THREE.Color('#fff4dc'), [])
  const cw = useMemo(() => new THREE.Color(), [])
  useLayoutEffect(() => {
    const o = new THREE.Object3D(), t = lensRef.current!, pl = poolRef.current!
    built.lensPos.forEach((l, i) => {
      o.position.set(l.x, CEIL - 0.085, l.z); o.rotation.set(0, -l.rot, 0); o.scale.set(1, 1, 1); o.updateMatrix(); t.setMatrixAt(i, o.matrix)
      const st = built.lensState[i]
      t.setColorAt(i, cw.copy(WHITE).multiplyScalar(st === 0 ? 0.04 : 1))
    })
    built.troffers.forEach((tf, i) => {
      o.position.set(tf.x, 0.02, tf.z); o.rotation.set(0, tf.rot ? Math.PI / 2 : 0, 0); o.scale.set(3.4, 1, 2.6); o.updateMatrix(); pl.setMatrixAt(i, o.matrix)
      const dead = built.lensState[i * 2] === 0 && built.lensState[i * 2 + 1] === 0
      pl.setColorAt(i, cw.set('#ffe2b0').multiplyScalar(dead ? 0 : 0.11))
    })
    t.instanceMatrix.needsUpdate = true; t.instanceColor!.needsUpdate = true; pl.instanceMatrix.needsUpdate = true; pl.instanceColor!.needsUpdate = true
  }, [built, WHITE, cw])
  const flick = useMemo(() => built.lensState.map((s, i) => (s === 1 ? i : -1)).filter((i) => i >= 0), [built])
  useFrame(({ clock }) => {
    const t = clock.elapsedTime
    // the flickering fixture: irregular stutters with brief dark gaps (lens and its floor pool together)
    const stut = Math.sin(t * 2.3) * Math.sin(t * 5.1 + 1) > 0.15 ? Math.sin(t * 47) * Math.sin(t * 31 + 2) > -0.2 : true
    const on = stut && Math.sin(t * 0.9) > -0.85
    const lvl = on ? 0.85 + 0.15 * Math.sin(t * 60) : 0.04
    for (let k = 0; k < flick.length; k++) lensRef.current!.setColorAt(flick[k], cw.copy(WHITE).multiplyScalar(lvl))
    if (flick.length) lensRef.current!.instanceColor!.needsUpdate = true
    poolRef.current!.setColorAt(built.flickerFix, cw.set('#ffe2b0').multiplyScalar(0.11 * (on ? 0.8 + 0.2 * Math.sin(t * 60) : 0.1))); poolRef.current!.instanceColor!.needsUpdate = true
    const dip = Math.sin(t * 2.3) * Math.sin(t * 41.7) > 0.96 ? 0.55 : 1
    fx.buzz = (0.95 + 0.05 * Math.sin(t * 61) * Math.sin(t * 5.1)) * dip
    const k = 0.85 + 0.15 * Math.sin(t * 8) * (Math.sin(t * 1.7) * Math.sin(t * 33) > 0.94 ? 0.4 : 1)
    mats.neon.color.setScalar(k); mats.sign.color.setScalar(0.9 + 0.1 * k)
    // OPEN neon sign stutters now and then
    mats.propArt.color.setScalar(Math.sin(t * 0.7) * Math.sin(t * 29) > 0.93 ? 0.35 : 0.95)
  })
  useEffect(() => () => {
    Object.values(built).forEach((v) => { if (v instanceof THREE.BufferGeometry) v.dispose() })
    built.sa.tex.dispose(); built.pa.tex.dispose(); built.pArt.dispose(); built.wear.dispose(); Object.values(mats).forEach((m) => m.dispose()); lgeo.dispose(); pgeo.dispose()
  }, [built, mats, lgeo, pgeo])
  return (
    <group>
      <mesh geometry={built.walls} material={mats.wall} />
      <mesh geometry={built.ceilG} material={mats.ceiling} />
      <mesh geometry={built.carpetG} material={mats.carpet} />
      <mesh geometry={built.tile} material={mats.tile} />
      <mesh geometry={built.wearG} material={mats.wear} renderOrder={1} />
      <mesh geometry={built.signs} material={mats.sign} />
      <mesh geometry={built.propArt} material={mats.propArt} />
      <mesh geometry={built.neon} material={mats.neon} />
      <mesh geometry={built.glow} material={mats.glow} renderOrder={5} />
      <mesh geometry={built.arrows} material={mats.arrows} renderOrder={2} />
      <mesh geometry={built.boothWood} material={mats.wood} />
      <mesh geometry={built.glass} material={mats.glass} renderOrder={3} />
      <mesh geometry={built.propGeo} material={mats.props} />
      <mesh geometry={built.posters} material={mats.poster} />
      <instancedMesh ref={lensRef} args={[lgeo, mats.lens, built.lensPos.length]} frustumCulled={false} />
      <instancedMesh ref={poolRef} args={[pgeo, mats.pool, built.troffers.length]} frustumCulled={false} renderOrder={4} />
    </group>
  )
}
