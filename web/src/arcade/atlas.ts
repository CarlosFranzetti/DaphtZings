import * as THREE from 'three'
import { wrapTitle } from '../lib/art'
import { shortTitle } from '../lib/catalog'
import { hash, rng } from '../lib/art'
import type { Game } from '../lib/types'
import { CH, CW, REGIONS, bezelWindow, type Px } from './layout'
import { DOOR_ASPECT, MQ_ASPECT, PANEL_ITEMS, SURF, type CabKind } from './kinds'
import { hexMix, type Scheme } from './palette'

export interface CellJob { game: Game; kind: CabKind; scheme: Scheme }
export interface Atlas { tex: THREE.CanvasTexture; cols: number; rows: number; cellW: number; cellH: number; w: number; h: number }

const FONT = "Rubik, 'Exo 2', system-ui, sans-serif"

/** Draw `fn` in a virtual space of the region's physical aspect, so art is undistorted once stretched onto its quad. */
function inRegion(ctx: CanvasRenderingContext2D, ox: number, oy: number, q: number, reg: Px, aspect: number, fn: (vw: number, vh: number) => void) {
  const W = (reg[2] - reg[0]) * q, H = (reg[3] - reg[1]) * q
  ctx.save()
  ctx.beginPath(); ctx.rect(ox + reg[0] * q, oy + reg[1] * q, W, H); ctx.clip()
  ctx.translate(ox + reg[0] * q, oy + reg[1] * q)
  const vw = H * aspect
  ctx.scale(W / vw, 1)
  fn(vw, H)
  ctx.restore()
}

function rr(ctx: CanvasRenderingContext2D, x: number, y: number, w: number, h: number, r: number) {
  ctx.beginPath()
  if (ctx.roundRect) ctx.roundRect(x, y, w, h, r); else ctx.rect(x, y, w, h)
}

function smallCaps(ctx: CanvasRenderingContext2D, text: string, cx: number, cy: number, size: number, maxW: number) {
  const words = text.toUpperCase().split(/\s+/)
  const measure = (s: number) => {
    let w = 0
    for (const word of words) {
      for (let i = 0; i < word.length; i++) { ctx.font = `800 ${i === 0 ? s : s * 0.78}px ${FONT}`; w += ctx.measureText(word[i]).width + s * 0.03 }
      ctx.font = `800 ${s}px ${FONT}`; w += ctx.measureText(' ').width
    }
    return w
  }
  let s = size
  const w0 = measure(s)
  if (w0 > maxW) s *= maxW / w0
  let x = cx - measure(s) / 2
  ctx.textAlign = 'left'; ctx.textBaseline = 'middle'
  for (const word of words) {
    for (let i = 0; i < word.length; i++) {
      const fs = i === 0 ? s : s * 0.78
      ctx.font = `800 ${fs}px ${FONT}`
      ctx.fillText(word[i], x, cy + (i === 0 ? 0 : s * 0.1)); x += ctx.measureText(word[i]).width + s * 0.03
    }
    ctx.font = `800 ${s}px ${FONT}`; x += ctx.measureText(' ').width
  }
}

function drawMarquee(ctx: CanvasRenderingContext2D, vw: number, vh: number, g: Game, s: Scheme, r: () => number, faded: boolean) {
  const bg = ctx.createLinearGradient(0, 0, vw, vh)
  bg.addColorStop(0, hexMix(s.a, '#000000', 0.35)); bg.addColorStop(0.5, hexMix(s.c, '#000000', 0.3)); bg.addColorStop(1, hexMix(s.d, '#000000', 0.45))
  ctx.fillStyle = bg; ctx.fillRect(0, 0, vw, vh)
  ctx.globalAlpha = 0.28; ctx.fillStyle = s.b
  const sw = vh * 0.18
  for (let x = -vh; x < vw + vh; x += sw * 2.4) { ctx.beginPath(); ctx.moveTo(x, vh); ctx.lineTo(x + sw, vh); ctx.lineTo(x + sw + vh * 0.6, 0); ctx.lineTo(x + vh * 0.6, 0); ctx.fill() }
  ctx.globalAlpha = 1
  const cx = vw * (0.15 + r() * 0.7), cy = vh * 0.5
  ctx.lineWidth = Math.max(1, vh * 0.02)
  for (let i = 0; i < 5; i++) { ctx.globalAlpha = 0.5 - i * 0.08; ctx.strokeStyle = s.b; ctx.beginPath(); ctx.arc(cx, cy, vh * (0.18 + i * 0.17), 0, 7); ctx.stroke() }
  ctx.globalAlpha = 1
  const lines = wrapTitle(g.title, 14, 2)
  let fs = Math.min(vh / (lines.length + 0.8), vh * 0.42)
  ctx.font = `900 ${fs}px ${FONT}`
  const mw = Math.max(...lines.map((l) => ctx.measureText(l).width))
  if (mw > vw * 0.9) { fs *= (vw * 0.9) / mw; ctx.font = `900 ${fs}px ${FONT}` }
  ctx.textAlign = 'center'; ctx.textBaseline = 'middle'
  ctx.lineJoin = 'round'; ctx.lineWidth = fs * 0.2; ctx.strokeStyle = 'rgba(0,0,0,.85)'
  ctx.shadowColor = s.b; ctx.shadowBlur = fs * 0.5; ctx.fillStyle = '#fff'
  lines.forEach((l, i) => { const y = vh / 2 + (i - (lines.length - 1) / 2) * fs * 1.05; ctx.strokeText(l, vw / 2, y, vw * 0.94); ctx.fillText(l, vw / 2, y, vw * 0.94) })
  ctx.shadowBlur = 0
  ctx.fillStyle = s.b; ctx.fillRect(0, 0, vw, vh * 0.06); ctx.fillRect(0, vh * 0.94, vw, vh * 0.06)
  if (faded) { // sun-bleached marquee
    ctx.fillStyle = 'rgba(150,150,140,.42)'; ctx.fillRect(0, 0, vw, vh)
    const g2 = ctx.createLinearGradient(0, 0, 0, vh); g2.addColorStop(0, 'rgba(255,255,240,.28)'); g2.addColorStop(1, 'rgba(255,255,240,0)'); ctx.fillStyle = g2; ctx.fillRect(0, 0, vw, vh)
  }
}

function drawBezel(ctx: CanvasRenderingContext2D, vw: number, vh: number, g: Game, s: Scheme, aspect: number, r: () => number, wear: { ghost: boolean; crack: boolean; scratch: boolean }) {
  const f = bezelWindow(aspect)
  const gr = ctx.createLinearGradient(0, 0, vw * 0.3, vh)
  gr.addColorStop(0, s.c); gr.addColorStop(1, s.d)
  ctx.fillStyle = '#05050a'; ctx.fillRect(0, 0, vw, vh)
  rr(ctx, vh * 0.01, vh * 0.01, vw - vh * 0.02, vh * 0.98, vh * 0.07); ctx.fillStyle = gr; ctx.fill()
  ctx.lineWidth = vh * 0.012; ctx.strokeStyle = 'rgba(255,255,255,.35)'; ctx.stroke()
  const x0 = f.fx * vw, y0 = f.fy * vh, w = f.fw * vw, h = f.fh * vh
  // inner bevel + dark surround
  rr(ctx, x0 - vh * 0.035, y0 - vh * 0.035, w + vh * 0.07, h + vh * 0.07, vh * 0.05); ctx.fillStyle = '#030306'; ctx.fill()
  ctx.strokeStyle = 'rgba(0,0,0,.6)'; ctx.lineWidth = vh * 0.01; ctx.stroke()
  // title in small caps
  ctx.fillStyle = 'rgba(255,255,255,.92)'; ctx.shadowColor = s.b; ctx.shadowBlur = vh * 0.03
  smallCaps(ctx, shortTitle(g.title), vw / 2, vh * 0.065, vh * 0.085, vw * 0.8)
  ctx.shadowBlur = 0
  ctx.fillStyle = s.b; ctx.fillRect(vw * 0.1, vh * 0.115, vw * 0.8, vh * 0.008)
  // bottom band: LEDs
  for (let i = 0; i < 3; i++) { ctx.fillStyle = i === 0 ? '#ff4d4d' : i === 1 ? '#ffd24d' : '#4dff88'; ctx.beginPath(); ctx.arc(vw * (0.44 + i * 0.06), vh * 0.935, vh * 0.014, 0, 7); ctx.fill() }
  // screen picture (emissive overlay uses these same texels)
  ctx.save(); rr(ctx, x0, y0, w, h, vh * 0.03); ctx.clip(); ctx.translate(x0, y0)
  const sky = ctx.createLinearGradient(0, 0, 0, h); sky.addColorStop(0, hexMix(s.d, '#000000', 0.5)); sky.addColorStop(0.6, s.c); sky.addColorStop(1, s.b)
  ctx.fillStyle = sky; ctx.fillRect(0, 0, w, h)
  const sx = w * (0.2 + r() * 0.6), sy = h * 0.42, sr = h * (0.16 + r() * 0.12)
  const sun = ctx.createRadialGradient(sx, sy, 0, sx, sy, sr); sun.addColorStop(0, '#fff'); sun.addColorStop(0.5, s.b); sun.addColorStop(1, 'rgba(0,0,0,0)')
  ctx.fillStyle = sun; ctx.beginPath(); ctx.arc(sx, sy, sr * 1.6, 0, 7); ctx.fill()
  ctx.fillStyle = hexMix(s.a, '#000000', 0.5)
  ctx.beginPath(); ctx.moveTo(0, h * 0.62); for (let i = 0; i <= 8; i++) ctx.lineTo((w * i) / 8, h * (0.5 + r() * 0.18)); ctx.lineTo(w, h * 0.62); ctx.lineTo(w, h); ctx.lineTo(0, h); ctx.fill()
  ctx.strokeStyle = s.b; ctx.lineWidth = Math.max(0.6, h * 0.01); ctx.globalAlpha = 0.7
  for (let i = 1; i < 6; i++) { const y = h * (0.62 + 0.38 * (i / 6) ** 1.8); ctx.beginPath(); ctx.moveTo(0, y); ctx.lineTo(w, y); ctx.stroke() }
  for (let i = -4; i <= 4; i++) { ctx.beginPath(); ctx.moveTo(w / 2 + i * w * 0.03, h * 0.62); ctx.lineTo(w / 2 + i * w * 0.2, h); ctx.stroke() }
  ctx.globalAlpha = 1
  if (wear.ghost) { // burn-in: a faint static HUD ghost
    ctx.fillStyle = 'rgba(255,255,255,.16)'; ctx.fillRect(w * 0.05, h * 0.06, w * 0.28, h * 0.07); ctx.fillRect(w * 0.67, h * 0.06, w * 0.28, h * 0.07); ctx.fillRect(w * 0.4, h * 0.9, w * 0.2, h * 0.05)
  }
  ctx.fillStyle = 'rgba(0,0,0,.28)'
  for (let y = 0; y < h; y += Math.max(1.5, h / 48)) ctx.fillRect(0, y, w, Math.max(0.6, h / 110))
  const vg = ctx.createRadialGradient(w / 2, h / 2, h * 0.3, w / 2, h / 2, h * 0.85); vg.addColorStop(0, 'rgba(0,0,0,0)'); vg.addColorStop(1, 'rgba(0,0,0,.55)')
  ctx.fillStyle = vg; ctx.fillRect(0, 0, w, h)
  const glare = ctx.createLinearGradient(0, 0, w * 0.8, h * 0.8); glare.addColorStop(0, 'rgba(255,255,255,.28)'); glare.addColorStop(0.35, 'rgba(255,255,255,.06)'); glare.addColorStop(0.5, 'rgba(255,255,255,0)')
  ctx.fillStyle = glare; ctx.fillRect(0, 0, w, h)
  ctx.restore()
  if (wear.crack) { // cracked bezel corner
    ctx.strokeStyle = 'rgba(0,0,0,.8)'; ctx.lineWidth = vh * 0.008
    ctx.beginPath(); ctx.moveTo(vw - vh * 0.02, vh * 0.78); for (let i = 1; i <= 5; i++) ctx.lineTo(vw - vh * (0.02 + i * 0.05) + r() * vh * 0.04, vh * (0.78 + i * 0.04) + r() * vh * 0.03); ctx.stroke()
    ctx.beginPath(); ctx.moveTo(vw - vh * 0.12, vh * 0.86); ctx.lineTo(vw - vh * 0.2, vh * 0.8); ctx.stroke()
    ctx.fillStyle = 'rgba(0,0,0,.45)'; ctx.beginPath(); ctx.moveTo(vw, vh * 0.8); ctx.lineTo(vw - vh * 0.1, vh); ctx.lineTo(vw, vh); ctx.fill()
  }
  if (wear.scratch) { ctx.strokeStyle = 'rgba(255,255,255,.18)'; ctx.lineWidth = 0.7; for (let i = 0; i < 6; i++) { const a = r() * vw, b = r() * vh; ctx.beginPath(); ctx.moveTo(a, b); ctx.lineTo(a + (r() - 0.5) * vh * 0.4, b + (r() - 0.5) * vh * 0.2); ctx.stroke() } }
}

function drawPanel(ctx: CanvasRenderingContext2D, vw: number, vh: number, kind: CabKind, s: Scheme, r: () => number) {
  const bg = ctx.createLinearGradient(0, 0, vw, vh)
  bg.addColorStop(0, hexMix(s.a, '#000000', 0.2)); bg.addColorStop(1, hexMix(s.d, '#000000', 0.45))
  ctx.fillStyle = bg; ctx.fillRect(0, 0, vw, vh)
  ctx.fillStyle = s.b; ctx.globalAlpha = 0.5
  ctx.beginPath(); ctx.moveTo(0, vh * 0.75); ctx.bezierCurveTo(vw * 0.3, vh * 0.2, vw * 0.6, vh * 1.1, vw, vh * 0.3); ctx.lineTo(vw, vh * 0.5); ctx.bezierCurveTo(vw * 0.6, vh * 1.3, vw * 0.3, vh * 0.45, 0, vh * 0.95); ctx.fill()
  ctx.globalAlpha = 1
  // screen glow spilling onto the rear (top) of the panel
  const sp = ctx.createLinearGradient(0, 0, 0, vh * 0.6); sp.addColorStop(0, hexMix(s.c, '#ffffff', 0.35) + 'cc'); sp.addColorStop(1, 'rgba(0,0,0,0)')
  ctx.fillStyle = sp; ctx.globalAlpha = 0.5; ctx.fillRect(0, 0, vw, vh * 0.6); ctx.globalAlpha = 1
  const words = ['FIRE', 'JUMP', 'START', 'BOOST', 'SHOOT', 'GRAB', 'DUCK', 'ACT']
  const items = PANEL_ITEMS[kind]
  const rad = (0.034 / SURF[kind].panel.l) * vh
  items.forEach((it, i) => {
    const x = it.u * vw, y = (1 - it.s) * vh
    ctx.strokeStyle = it.t === 'gun' ? 'rgba(0,0,0,.5)' : s.b; ctx.lineWidth = Math.max(1, vh * 0.025)
    ctx.beginPath(); ctx.arc(x, y, it.t === 'stick' ? rad * 1.5 : rad * (it.t === 'gun' ? 1.8 : 1.15), 0, 7); ctx.stroke()
    if (it.t === 'btn') { ctx.fillStyle = 'rgba(255,255,255,.85)'; ctx.font = `800 ${vh * 0.1}px ${FONT}`; ctx.textAlign = 'center'; ctx.textBaseline = 'top'; ctx.fillText(words[(i + (hash(s.a) % 8)) % 8], x, Math.min(vh * 0.86, y + rad * 1.3)) }
  })
  // wear: scuffs and a cigarette burn
  ctx.strokeStyle = 'rgba(255,255,255,.12)'; ctx.lineWidth = 0.7
  for (let i = 0; i < 14; i++) { const a = r() * vw, b = r() * vh; ctx.beginPath(); ctx.moveTo(a, b); ctx.lineTo(a + r() * vh * 0.5, b + (r() - 0.5) * vh * 0.2); ctx.stroke() }
  ctx.fillStyle = 'rgba(10,6,0,.7)'; ctx.beginPath(); ctx.arc(vw * (0.05 + r() * 0.1), vh * (0.2 + r() * 0.6), vh * 0.035, 0, 7); ctx.fill()
  ctx.strokeStyle = 'rgba(0,0,0,.55)'; ctx.lineWidth = vh * 0.04; ctx.strokeRect(0, 0, vw, vh)
}

function drawDoor(ctx: CanvasRenderingContext2D, vw: number, vh: number) {
  const g = ctx.createLinearGradient(0, 0, vw, 0); g.addColorStop(0, '#5f646f'); g.addColorStop(0.5, '#9a9fab'); g.addColorStop(1, '#575c67')
  ctx.fillStyle = g; ctx.fillRect(0, 0, vw, vh)
  ctx.strokeStyle = '#25282f'; ctx.lineWidth = vh * 0.02; ctx.strokeRect(vh * 0.02, vh * 0.02, vw - vh * 0.04, vh * 0.96)
  ctx.fillStyle = '#2a2d35'; for (const [sx, sy] of [[0.1, 0.06], [0.9, 0.06], [0.1, 0.94], [0.9, 0.94]]) { ctx.beginPath(); ctx.arc(vw * sx, vh * sy, vh * 0.018, 0, 7); ctx.fill() } // door screws
  for (const cx of [0.28, 0.72]) {
    ctx.fillStyle = '#0a0a0c'; rr(ctx, vw * (cx - 0.12), vh * 0.1, vw * 0.24, vh * 0.34, vh * 0.02); ctx.fill()
    ctx.fillStyle = '#ffb93a'; ctx.shadowColor = '#ffb93a'; ctx.shadowBlur = vh * 0.04; ctx.fillRect(vw * (cx - 0.012), vh * 0.14, vw * 0.024, vh * 0.2); ctx.shadowBlur = 0
    ctx.fillStyle = '#e8e6df'; ctx.font = `800 ${vh * 0.06}px ${FONT}`; ctx.textAlign = 'center'; ctx.textBaseline = 'middle'; ctx.fillText('25¢', vw * cx, vh * 0.395)
    ctx.fillStyle = '#16161a'; rr(ctx, vw * (cx - 0.09), vh * 0.5, vw * 0.18, vh * 0.1, vh * 0.012); ctx.fill() // coin return flap
    ctx.fillStyle = '#6b707b'; ctx.fillRect(vw * (cx - 0.07), vh * 0.52, vw * 0.14, vh * 0.012)
  }
  ctx.fillStyle = '#c33'; ctx.fillRect(vw * 0.42, vh * 0.68, vw * 0.16, vh * 0.045)
  ctx.fillStyle = '#16161a'; ctx.beginPath(); ctx.arc(vw * 0.5, vh * 0.8, vh * 0.035, 0, 7); ctx.fill() // lock
  ctx.fillStyle = 'rgba(40,30,10,.25)'; ctx.fillRect(0, vh * 0.7, vw, vh * 0.3)
}

export function drawCell(ctx: CanvasRenderingContext2D, ox: number, oy: number, q: number, job: CellJob) {
  const { game, kind, scheme } = job
  const r = rng(hash(game.id + '#art'))
  const wear = { ghost: r() < 0.35, crack: r() < 0.14, scratch: r() < 0.6 }
  const faded = r() < 0.22
  const S = SURF[kind]
  inRegion(ctx, ox, oy, q, REGIONS.marquee, MQ_ASPECT, (vw, vh) => drawMarquee(ctx, vw, vh, game, scheme, r, faded))
  inRegion(ctx, ox, oy, q, REGIONS.bezel, S.bezel.w / S.bezel.l, (vw, vh) => drawBezel(ctx, vw, vh, game, scheme, S.bezel.w / S.bezel.l, r, wear))
  inRegion(ctx, ox, oy, q, REGIONS.panel, S.panel.w / S.panel.l, (vw, vh) => drawPanel(ctx, vw, vh, kind, scheme, r))
  inRegion(ctx, ox, oy, q, REGIONS.door, DOOR_ASPECT, (vw, vh) => drawDoor(ctx, vw, vh))
}

const COLS = 12
export function buildAtlas(jobs: CellJob[], q: number): Atlas {
  const cellW = Math.round(CW * q), cellH = Math.round(CH * q)
  const rows = Math.max(1, Math.ceil(jobs.length / COLS))
  const w = cellW * COLS, h = cellH * rows
  const c = document.createElement('canvas'); c.width = w; c.height = h
  const ctx = c.getContext('2d')!
  ctx.fillStyle = '#222'; ctx.fillRect(0, 0, w, h)
  jobs.forEach((j, i) => drawCell(ctx, (i % COLS) * cellW, Math.floor(i / COLS) * cellH, cellW / CW, j))
  const tex = new THREE.CanvasTexture(c)
  tex.colorSpace = THREE.SRGBColorSpace; tex.anisotropy = 4
  tex.generateMipmaps = true; tex.minFilter = THREE.LinearMipmapLinearFilter
  return { tex, cols: COLS, rows, cellW, cellH, w, h }
}
