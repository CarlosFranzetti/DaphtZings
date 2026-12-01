import * as THREE from 'three'
import { rng } from '../lib/art'

/**
 * Original procedural PBR surfaces for the web arcade: every texture is painted on a canvas from seeded random numbers,
 * then a height field (painted + fractal noise) is turned into a tangent-space normal map. Generated once and cached.
 */
export type Ctx = CanvasRenderingContext2D
export type Rnd = () => number

let QUALITY = 1
/** Call before the first surface is requested (halves texture resolution on phones). */
export function setSurfaceQuality(low: boolean) { if (!cache.size) QUALITY = low ? 0.5 : 1 }
const cache = new Map<string, unknown>()
const once = <T>(k: string, f: () => T): T => { if (!cache.has(k)) cache.set(k, f()); return cache.get(k) as T }
export function disposeSurfaces() {
  for (const v of cache.values()) {
    const s = v as { map?: THREE.Texture; normalMap?: THREE.Texture; roughnessMap?: THREE.Texture } | THREE.Texture
    if (s instanceof THREE.Texture) s.dispose(); else { s.map?.dispose(); s.normalMap?.dispose(); s.roughnessMap?.dispose() }
  }
  cache.clear()
}

// ---------------------------------------------------------------- noise
const sm = (t: number) => t * t * (3 - 2 * t)
/** Tileable value noise, 0..1. `cell` is the lattice spacing in pixels (power-of-two divisor of w and h). */
export function noise(w: number, h: number, cell: number, seed: number): Float32Array {
  const fx = Math.max(1, Math.round(w / cell)), fy = Math.max(1, Math.round(h / cell)), r = rng(seed)
  const lat = new Float32Array(fx * fy); for (let i = 0; i < lat.length; i++) lat[i] = r()
  const out = new Float32Array(w * h)
  for (let y = 0; y < h; y++) {
    const gy = (y / h) * fy, y0 = Math.floor(gy), ty = sm(gy - y0), ya = (y0 % fy) * fx, yb = ((y0 + 1) % fy) * fx
    for (let x = 0; x < w; x++) {
      const gx = (x / w) * fx, x0 = Math.floor(gx), tx = sm(gx - x0), xa = x0 % fx, xb = (x0 + 1) % fx
      const a = lat[ya + xa] + (lat[ya + xb] - lat[ya + xa]) * tx, b = lat[yb + xa] + (lat[yb + xb] - lat[yb + xa]) * tx
      out[y * w + x] = a + (b - a) * ty
    }
  }
  return out
}
export function fbm(w: number, h: number, cell: number, octaves: number, seed: number): Float32Array {
  const out = new Float32Array(w * h); let amp = 1, tot = 0
  for (let o = 0; o < octaves; o++) {
    const n = noise(w, h, Math.max(1, cell >> o), seed + o * 101)
    for (let i = 0; i < out.length; i++) out[i] += n[i] * amp
    tot += amp; amp *= 0.55
  }
  for (let i = 0; i < out.length; i++) out[i] /= tot
  return out
}

// ---------------------------------------------------------------- canvas helpers
export function canvas(w: number, h: number) { const c = document.createElement('canvas'); c.width = w; c.height = h; return c }
/** Draw `fn(dx,dy)` at the position and, when within `rad` of a border, at the wrapped positions so the texture tiles. */
export function wrap(w: number, h: number, x: number, y: number, rad: number, fn: (dx: number, dy: number) => void) {
  for (const dx of [-w, 0, w]) for (const dy of [-h, 0, h]) if (x + dx > -rad && x + dx < w + rad && y + dy > -rad && y + dy < h + rad) fn(dx, dy)
}
export function blob(x: Ctx, cx: number, cy: number, rad: number, rgb: string, a0: number, a1 = 0) {
  const g = x.createRadialGradient(cx, cy, 0, cx, cy, rad)
  g.addColorStop(0, `rgba(${rgb},${a0})`); g.addColorStop(1, `rgba(${rgb},${a1})`)
  x.fillStyle = g; x.fillRect(cx - rad, cy - rad, rad * 2, rad * 2)
}
const gray = (c: HTMLCanvasElement) => {
  const d = c.getContext('2d')!.getImageData(0, 0, c.width, c.height).data, out = new Float32Array(c.width * c.height)
  for (let i = 0; i < out.length; i++) out[i] = d[i * 4 + 1] / 255
  return out
}
/** Tangent-space normal map bytes (RGBA, OpenGL convention, wraps at the borders so tiling textures stay seamless) from a height field. */
export function normalData(hf: Float32Array, w: number, h: number, strength: number): Uint8ClampedArray {
  const out = new Uint8ClampedArray(w * h * 4)
  for (let y = 0; y < h; y++) for (let xx = 0; xx < w; xx++) {
    const l = hf[y * w + ((xx - 1 + w) % w)], rr = hf[y * w + ((xx + 1) % w)], u = hf[((y - 1 + h) % h) * w + xx], d = hf[((y + 1) % h) * w + xx]
    let nx = (l - rr) * strength, ny = (d - u) * strength; const il = 1 / Math.hypot(nx, ny, 1)
    nx *= il; ny *= il
    const o = (y * w + xx) * 4
    out[o] = (nx * 0.5 + 0.5) * 255; out[o + 1] = (ny * 0.5 + 0.5) * 255; out[o + 2] = (il * 0.5 + 0.5) * 255; out[o + 3] = 255
  }
  return out
}
function normalCanvas(hf: Float32Array, w: number, h: number, strength: number) {
  const c = canvas(w, h), x = c.getContext('2d')!
  const img = x.createImageData(w, h); img.data.set(normalData(hf, w, h, strength)); x.putImageData(img, 0, 0)
  return c
}
const tex = (c: HTMLCanvasElement, srgb: boolean, repeat: boolean) => {
  const t = new THREE.CanvasTexture(c)
  if (srgb) t.colorSpace = THREE.SRGBColorSpace
  if (repeat) t.wrapS = t.wrapT = THREE.RepeatWrapping
  t.anisotropy = 8; t.generateMipmaps = true; t.minFilter = THREE.LinearMipmapLinearFilter
  return t
}

export interface PBR { map: THREE.CanvasTexture; normalMap: THREE.CanvasTexture; roughnessMap: THREE.CanvasTexture }
interface Spec {
  w: number; h: number; seed: number; repeat?: boolean; strength: number
  color: (x: Ctx, r: Rnd, w: number, h: number) => void
  /** paint raised = light, recessed = dark on a mid-grey canvas; noise is added on top */
  height: (x: Ctx, r: Rnd, w: number, h: number) => void
  rough: (x: Ctx, r: Rnd, w: number, h: number) => void
  noise?: { cell: number; oct: number; amp: number }
}
function build(s: Spec): PBR {
  const w = Math.max(64, Math.round(s.w * QUALITY)), h = Math.max(64, Math.round(s.h * QUALITY))
  const mkc = (draw: Spec['color'], seedOff: number, fill?: string) => {
    const c = canvas(w, h), x = c.getContext('2d')!
    if (fill) { x.fillStyle = fill; x.fillRect(0, 0, w, h) }
    x.save(); x.scale(w / s.w, h / s.h)
    draw(x, rng(s.seed + seedOff), s.w, s.h)
    x.restore()
    return c
  }
  const col = mkc(s.color, 0)
  const hc = mkc(s.height, 1, '#808080'), hf = gray(hc)
  if (s.noise) { const n = fbm(w, h, Math.max(2, Math.round(s.noise.cell * QUALITY)), s.noise.oct, s.seed + 9); for (let i = 0; i < hf.length; i++) hf[i] += (n[i] - 0.5) * s.noise.amp }
  const rc = mkc(s.rough, 2, '#e0e0e0')
  return { map: tex(col, true, !!s.repeat), normalMap: tex(normalCanvas(hf, w, h, s.strength), false, !!s.repeat), roughnessMap: tex(rc, false, !!s.repeat) }
}
function grain(x: Ctx, w: number, h: number, r: Rnd, amt: number, tint = false) {
  w = x.canvas.width; h = x.canvas.height
  const img = x.getImageData(0, 0, w, h), d = img.data
  for (let i = 0; i < d.length; i += 4) {
    const n = (r() - 0.5) * amt * 255, t = tint ? (r() - 0.5) * amt * 90 : 0
    d[i] += n + t; d[i + 1] += n; d[i + 2] += n - t
  }
  x.putImageData(img, 0, 0)
}
export const NEON90 = ['#22e5f2', '#ff3fb4', '#ffd23a', '#7dff5a', '#ff7a2e', '#8f6bff']

// ---------------------------------------------------------------- 90s carpet (4 m x 4 m repeat)
function squiggle(x: Ctx, px: number, py: number, s: number, r: Rnd) {
  x.beginPath(); x.moveTo(px - s, py)
  for (let i = 0; i < 4; i++) x.quadraticCurveTo(px - s + (i + 0.5) * s * 0.5, py + (i % 2 ? -1 : 1) * s * 0.55, px - s + (i + 1) * s * 0.5, py)
  x.stroke(); void r
}
function confetti(x: Ctx, px: number, py: number, kind: number, s: number, col: string, r: Rnd) {
  x.fillStyle = col; x.strokeStyle = col; x.lineWidth = s * 0.16; x.lineCap = 'round'; x.lineJoin = 'round'
  x.save(); x.translate(px, py); x.rotate(r() * 6.28)
  switch (kind) {
    case 0: x.beginPath(); x.moveTo(0, -s); x.lineTo(s * 0.9, s * 0.7); x.lineTo(-s * 0.9, s * 0.7); x.closePath(); x.stroke(); break // triangle outline
    case 1: x.beginPath(); x.arc(0, 0, s * 0.7, 0, 7); x.fill(); break // dot
    case 2: x.beginPath(); x.arc(0, 0, s * 0.8, 0, 7); x.stroke(); break // ring
    case 3: squiggle(x, 0, 0, s * 1.2, r); break
    case 4: x.beginPath(); x.moveTo(-s, s * 0.4); x.lineTo(-s * 0.3, -s * 0.5); x.lineTo(s * 0.3, s * 0.4); x.lineTo(s, -s * 0.5); x.stroke(); break // zigzag
    case 5: x.fillRect(-s * 0.25, -s, s * 0.5, s * 2); x.fillRect(-s, -s * 0.25, s * 2, s * 0.5); break // plus
    case 6: x.beginPath(); x.arc(0, 0, s, 0.3, 2.6); x.stroke(); break // boomerang
    default: { x.beginPath(); for (let i = 0; i < 10; i++) { const a = (i / 10) * 6.283, rr = i % 2 ? s * 0.35 : s; x.lineTo(Math.cos(a) * rr, Math.sin(a) * rr) } x.closePath(); x.fill() } // star
  }
  x.restore()
}
export function carpet(): PBR {
  return once('carpet', () => build({
    w: 1024, h: 1024, seed: 1101, repeat: true, strength: 2.4, noise: { cell: 4, oct: 3, amp: 0.5 },
    color: (x, r, w, h) => {
      const g = x.createLinearGradient(0, 0, w, h); g.addColorStop(0, '#08102a'); g.addColorStop(0.5, '#150a36'); g.addColorStop(1, '#0a1a2e')
      x.fillStyle = g; x.fillRect(0, 0, w, h)
      for (let i = 0; i < 26; i++) { const px = r() * w, py = r() * h, rad = 40 + r() * 120; wrap(w, h, px, py, rad, (dx, dy) => blob(x, px + dx, py + dy, rad, '40,10,90', 0.35)) }
      const N = 11, cw = w / N
      for (let gy = 0; gy < N; gy++) for (let gx = 0; gx < N; gx++) {
        const px = (gx + 0.2 + r() * 0.6) * cw, py = (gy + 0.2 + r() * 0.6) * cw, s = 14 + r() * 16, col = NEON90[Math.floor(r() * NEON90.length)], k = Math.floor(r() * 8)
        x.globalAlpha = 0.78
        wrap(w, h, px, py, s * 2, (dx, dy) => confetti(x, px + dx, py + dy, k, s, col, rng(gx * 97 + gy * 13 + 5)))
      }
      x.globalAlpha = 1
      for (let i = 0; i < 60; i++) { const px = r() * w, py = r() * h, col = NEON90[Math.floor(r() * NEON90.length)], rd = 2 + r() * 3; x.globalAlpha = 0.6; wrap(w, h, px, py, 8, (dx, dy) => { x.fillStyle = col; x.beginPath(); x.arc(px + dx, py + dy, rd, 0, 7); x.fill() }) }
      x.globalAlpha = 1
      // dirt: grey-brown traffic haze, dark stains, burns, gum and litter specks
      for (let i = 0; i < 30; i++) { const px = r() * w, py = r() * h, rad = 20 + r() * 60, b = r() < 0.5; wrap(w, h, px, py, rad, (dx, dy) => blob(x, px + dx, py + dy, rad, b ? '40,22,8' : '0,0,0', 0.5, 0)) }
      for (let i = 0; i < 18; i++) { const px = r() * w, py = r() * h, rd = 2 + r() * 3; wrap(w, h, px, py, 6, (dx, dy) => { x.fillStyle = 'rgba(4,2,0,.9)'; x.beginPath(); x.arc(px + dx, py + dy, rd, 0, 7); x.fill(); x.strokeStyle = 'rgba(0,0,0,.35)'; x.lineWidth = 2; x.stroke() }) }
      for (let i = 0; i < 60; i++) { const px = r() * w, py = r() * h, a = 0.12 + r() * 0.25, fw = 2 + r() * 6, fh = 1 + r() * 3; wrap(w, h, px, py, 8, (dx, dy) => { x.fillStyle = `rgba(200,190,170,${a})`; x.fillRect(px + dx, py + dy, fw, fh) }) }
      for (let i = 0; i < 8; i++) { const px = r() * w, py = r() * h, cc = r() < 0.5 ? '#c66' : '#6bd', rd = 3 + r() * 2; wrap(w, h, px, py, 10, (dx, dy) => { x.fillStyle = cc; x.globalAlpha = 0.55; x.beginPath(); x.arc(px + dx, py + dy, rd, 0, 7); x.fill(); x.globalAlpha = 1 }) }
      grain(x, w, h, rng(7), 0.22, true)
    },
    height: (x, r, w, h) => { // matted pile: faint dents where the pattern is walked flat
      for (let i = 0; i < 40; i++) { const px = r() * w, py = r() * h, rad = 30 + r() * 70; wrap(w, h, px, py, rad, (dx, dy) => blob(x, px + dx, py + dy, rad, '40,40,40', 0.4)) }
    },
    rough: (x, r, w, h) => { for (let i = 0; i < 50; i++) { const px = r() * w, py = r() * h, rad = 20 + r() * 50; wrap(w, h, px, py, rad, (dx, dy) => blob(x, px + dx, py + dy, rad, '190,190,190', 0.6)) } },
  }))
}

// ---------------------------------------------------------------- concourse floor tile (1 m repeat, 2x2 checker)
export function floorTile(): PBR {
  return once('tile', () => build({
    w: 512, h: 512, seed: 2202, repeat: true, strength: 3, noise: { cell: 8, oct: 3, amp: 0.1 },
    color: (x, r, w, h) => {
      x.fillStyle = '#8a8579'; x.fillRect(0, 0, w, h)
      x.fillStyle = '#17161f'; x.fillRect(0, 0, w / 2, h / 2); x.fillRect(w / 2, h / 2, w / 2, h / 2)
      for (let i = 0; i < 40; i++) { const px = r() * w, py = r() * h, rad = 15 + r() * 40, cc = r() < 0.5 ? '18,10,2' : '0,0,0'; wrap(w, h, px, py, rad, (dx, dy) => blob(x, px + dx, py + dy, rad, cc, 0.35)) }
      x.lineCap = 'round'
      for (let i = 0; i < 46; i++) { // black heel scuffs and light scrapes
        const px = r() * w, py = r() * h, a = r() * 6.28, l = 10 + r() * 28; x.strokeStyle = r() < 0.7 ? `rgba(0,0,0,${0.25 + r() * 0.35})` : `rgba(210,205,190,${0.1 + r() * 0.2})`; x.lineWidth = 1 + r() * 2.5
        wrap(w, h, px, py, l, (dx, dy) => { x.beginPath(); x.moveTo(px + dx, py + dy); x.quadraticCurveTo(px + dx + Math.cos(a) * l * 0.6 + 4, py + dy + Math.sin(a) * l * 0.6, px + dx + Math.cos(a) * l, py + dy + Math.sin(a) * l); x.stroke() })
      }
      for (let i = 0; i < 5; i++) { const px = r() * w, py = r() * h, rd = 4 + r() * 3; wrap(w, h, px, py, 12, (dx, dy) => { x.fillStyle = 'rgba(120,70,90,.8)'; x.beginPath(); x.arc(px + dx, py + dy, rd, 0, 7); x.fill() }) } // gum
      x.strokeStyle = 'rgba(8,6,4,.85)'; x.lineWidth = 6; x.strokeRect(0, 0, w, h)
      x.beginPath(); x.moveTo(0, h / 2); x.lineTo(w, h / 2); x.moveTo(w / 2, 0); x.lineTo(w / 2, h); x.stroke()
      grain(x, w, h, rng(3), 0.12)
    },
    height: (x, r, w, h) => {
      x.strokeStyle = '#000'; x.lineWidth = 7; x.strokeRect(0, 0, w, h); x.beginPath(); x.moveTo(0, h / 2); x.lineTo(w, h / 2); x.moveTo(w / 2, 0); x.lineTo(w / 2, h); x.stroke()
      x.lineWidth = 1.5; for (let i = 0; i < 4; i++) { let px = r() * w, py = r() * h; x.beginPath(); x.moveTo(px, py); for (let k = 0; k < 6; k++) { px += (r() - 0.5) * 40; py += (r() - 0.2) * 40; x.lineTo(px, py) } x.stroke() } // cracks
      for (let i = 0; i < 8; i++) { x.fillStyle = '#444'; x.beginPath(); x.arc(r() * w, r() * h, 2 + r() * 4, 0, 7); x.fill() } // chips
    },
    rough: (x, r, w, h) => { // waxed (glossy) with scuffed and gritty patches, rough grout
      x.fillStyle = '#5a5a5a'; x.fillRect(0, 0, w, h)
      for (let i = 0; i < 50; i++) { const px = r() * w, py = r() * h, rad = 20 + r() * 50; wrap(w, h, px, py, rad, (dx, dy) => blob(x, px + dx, py + dy, rad, '220,220,220', 0.55)) }
      x.strokeStyle = '#eee'; x.lineWidth = 7; x.strokeRect(0, 0, w, h); x.beginPath(); x.moveTo(0, h / 2); x.lineTo(w, h / 2); x.moveTo(w / 2, 0); x.lineTo(w / 2, h); x.stroke()
    },
  }))
}

// ---------------------------------------------------------------- scuffed dark walls (5 m x 4.2 m repeat): moulding, wainscot panels, stains
export function wall(): PBR {
  return once('wall', () => build({
    w: 1024, h: 1024, seed: 3303, repeat: true, strength: 2.6, noise: { cell: 16, oct: 4, amp: 0.18 },
    color: (x, r, w, h) => {
      const rail = h * 0.69, base = h * 0.955
      const g = x.createLinearGradient(0, 0, 0, rail); g.addColorStop(0, '#2c2438'); g.addColorStop(1, '#4f4460')
      x.fillStyle = g; x.fillRect(0, 0, w, rail)
      x.fillStyle = '#231a30'; x.fillRect(0, rail, w, base - rail)
      x.fillStyle = '#0b0910'; x.fillRect(0, base, w, h - base)
      x.fillStyle = '#4b4156'; x.fillRect(0, rail - 10, w, 14); x.fillStyle = 'rgba(0,0,0,.5)'; x.fillRect(0, rail + 4, w, 5) // chair rail
      for (let i = 0; i < 5; i++) { const px = i * (w / 5) + 18; x.strokeStyle = 'rgba(255,255,255,.07)'; x.lineWidth = 3; x.strokeRect(px, rail + 30, w / 5 - 36, base - rail - 56); x.strokeStyle = 'rgba(0,0,0,.5)'; x.strokeRect(px + 3, rail + 33, w / 5 - 42, base - rail - 62) }
      for (let i = 0; i < 30; i++) { const px = r() * w, len = 120 + r() * 520, wd = 3 + r() * 14, sg = x.createLinearGradient(0, 0, 0, len); sg.addColorStop(0, 'rgba(0,0,0,0)'); sg.addColorStop(0.35, `rgba(14,8,0,${0.2 + r() * 0.2})`); sg.addColorStop(1, 'rgba(0,0,0,0)'); x.save(); x.translate(px, r() * rail * 0.5); x.fillStyle = sg; x.fillRect(0, 0, wd, len); x.restore() } // drips
      for (let i = 0; i < 16; i++) { const px = r() * w, py = r() * rail, rad = 40 + r() * 110; blob(x, px, py, rad, '50,32,10', 0.28); blob(x, px, py, rad * 0.5, '30,16,4', 0.2) } // water stains
      for (let i = 0; i < 3; i++) { const px = r() * w; blob(x, px, 0, 220, '0,0,0', 0.55) }
      const top = x.createLinearGradient(0, 0, 0, 220); top.addColorStop(0, 'rgba(10,6,0,.55)'); top.addColorStop(1, 'rgba(0,0,0,0)'); x.fillStyle = top; x.fillRect(0, 0, w, 220) // smoke
      for (let i = 0; i < 160; i++) { const px = r() * w, py = rail + r() * (h - rail), wd = 6 + r() * 36; x.fillStyle = `rgba(${r() < 0.6 ? '0,0,0' : '150,140,150'},${0.1 + r() * 0.22})`; x.fillRect(px, py, wd, 1 + r() * 3) } // scuffs
      for (let i = 0; i < 50; i++) { const px = r() * w, py = rail + 40 + r() * (base - rail - 80); x.fillStyle = `rgba(122,108,98,${0.5 + r() * 0.4})`; x.beginPath(); x.ellipse(px, py, 2 + r() * 9, 1 + r() * 5, r() * 3, 0, 7); x.fill() } // chipped paint
      for (let i = 0; i < 24; i++) { const px = r() * w, py = rail * 0.35 + r() * rail * 0.6; blob(x, px, py, 16 + r() * 22, '0,0,0', 0.18) } // hand smudges
      grain(x, w, h, rng(5), 0.1)
    },
    height: (x, r, w, h) => {
      const rail = h * 0.69, base = h * 0.955
      x.fillStyle = '#d0d0d0'; x.fillRect(0, rail - 10, w, 14); x.fillStyle = '#eee'; x.fillRect(0, base, w, h - base); x.fillStyle = '#222'; x.fillRect(0, rail + 6, w, 4)
      for (let i = 0; i < 5; i++) { const px = i * (w / 5) + 18; x.fillStyle = '#6a6a6a'; x.fillRect(px, rail + 30, w / 5 - 36, base - rail - 56) }
      for (let i = 0; i < 50; i++) { x.fillStyle = '#505050'; x.beginPath(); x.ellipse(r() * w, rail + 40 + r() * (base - rail - 80), 2 + r() * 9, 1 + r() * 5, r() * 3, 0, 7); x.fill() }
      for (let i = 0; i < 18; i++) { const px = r() * w, py = r() * h * 0.9; blob(x, px, py, 8 + r() * 14, '30,30,30', 0.5) } // dents
    },
    rough: (x, r, w, h) => {
      const rail = h * 0.69, base = h * 0.955
      x.fillStyle = '#d8d8d8'; x.fillRect(0, 0, w, rail); x.fillStyle = '#8a8a8a'; x.fillRect(0, rail, w, base - rail); x.fillStyle = '#6a6a6a'; x.fillRect(0, base, w, h - base)
      for (let i = 0; i < 80; i++) { x.fillStyle = `rgba(230,230,230,${0.2 + r() * 0.4})`; x.fillRect(r() * w, rail + r() * (h - rail), 6 + r() * 36, 1 + r() * 3) }
    },
  }))
}

// ---------------------------------------------------------------- dropped ceiling (8x8 tiles of 0.6 m = 4.8 m repeat)
export const CEIL_TILES = 8, CEIL_SPAN = 4.8
export function ceiling(): PBR {
  return once('ceiling', () => build({
    w: 1024, h: 1024, seed: 4404, repeat: true, strength: 3.2, noise: { cell: 4, oct: 3, amp: 0.18 },
    color: (x, r, w, h) => {
      const t = w / CEIL_TILES
      x.fillStyle = '#16140f'; x.fillRect(0, 0, w, h)
      const missing = new Set<number>([5, 22, 41]), sag = new Set<number>([13, 50])
      for (let ty = 0; ty < CEIL_TILES; ty++) for (let tx = 0; tx < CEIL_TILES; tx++) {
        const id = ty * CEIL_TILES + tx, ox = tx * t, oy = ty * t
        if (missing.has(id)) { // dark plenum: duct and cable tray
          const g = x.createLinearGradient(ox, oy, ox, oy + t); g.addColorStop(0, '#050407'); g.addColorStop(1, '#14110f'); x.fillStyle = g; x.fillRect(ox, oy, t, t)
          x.fillStyle = '#25272c'; x.fillRect(ox + t * 0.1, oy + t * 0.35, t * 0.8, t * 0.22); x.fillStyle = '#3b3e45'; x.fillRect(ox + t * 0.1, oy + t * 0.35, t * 0.8, 3)
          x.fillStyle = '#0d0d10'; for (let k = 0; k < 4; k++) x.fillRect(ox + t * (0.15 + k * 0.2), oy + t * 0.6, 3, t * 0.3)
          continue
        }
        const l = 0.34 + r() * 0.06
        x.fillStyle = `hsl(${42 + r() * 6},${9 + r() * 6}%,${l * 100 * (sag.has(id) ? 0.8 : 1)}%)`; x.fillRect(ox, oy, t, t)
        if (r() < 0.3) { const sx = ox + t * (0.2 + r() * 0.6), sy = oy + t * (0.2 + r() * 0.6), rad = t * (0.3 + r() * 0.4); blob(x, sx, sy, rad, '70,42,12', 0.55); x.strokeStyle = 'rgba(60,32,8,.55)'; x.lineWidth = 2; x.beginPath(); x.arc(sx, sy, rad * 0.62, 0, 7); x.stroke() }
        for (let k = 0; k < 90; k++) { x.fillStyle = `rgba(20,16,10,${0.25 + r() * 0.4})`; x.fillRect(ox + r() * t, oy + r() * t, 1 + r() * 1.5, 1 + r() * 1.5) } // fissure pinholes
        if (sag.has(id)) { const g = x.createLinearGradient(ox, oy, ox + t, oy + t); g.addColorStop(0, 'rgba(0,0,0,.45)'); g.addColorStop(1, 'rgba(0,0,0,0)'); x.fillStyle = g; x.fillRect(ox, oy, t, t) }
      }
      x.fillStyle = '#7d7d78'
      for (let i = 0; i <= CEIL_TILES; i++) { x.fillRect(i * t - 3, 0, 6, h); x.fillRect(0, i * t - 3, w, 6) } // T-bar grid
      x.fillStyle = 'rgba(255,255,255,.12)'; for (let i = 0; i <= CEIL_TILES; i++) { x.fillRect(i * t - 3, 0, 2, h); x.fillRect(0, i * t - 3, w, 2) }
      for (let i = 0; i < 60; i++) { const px = r() * w, py = r() * h; blob(x, px, py, 6 + r() * 10, '10,6,0', 0.4) }
      grain(x, w, h, rng(11), 0.1)
    },
    height: (x, r, w, h) => {
      const t = w / CEIL_TILES
      for (const id of [5, 22, 41]) { x.fillStyle = '#101010'; x.fillRect((id % CEIL_TILES) * t, Math.floor(id / CEIL_TILES) * t, t, t) }
      x.fillStyle = '#f0f0f0'; for (let i = 0; i <= CEIL_TILES; i++) { x.fillRect(i * t - 3, 0, 6, h); x.fillRect(0, i * t - 3, w, 6) }
      for (let i = 0; i < 400; i++) { x.fillStyle = '#505050'; x.fillRect(r() * w, r() * h, 2, 2) }
    },
    rough: (x, r, w, h) => {
      const t = w / CEIL_TILES
      x.fillStyle = '#f2f2f2'; x.fillRect(0, 0, w, h); x.fillStyle = '#6a6a6a'
      for (let i = 0; i <= CEIL_TILES; i++) { x.fillRect(i * t - 3, 0, 6, h); x.fillRect(0, i * t - 3, w, 6) }
      for (const id of [5, 22, 41]) { x.fillStyle = '#9a9a9a'; x.fillRect((id % CEIL_TILES) * t + 6, Math.floor(id / CEIL_TILES) * t + 6, t - 12, t - 12) }
      void r
    },
  }))
}

// ---------------------------------------------------------------- prismatic fluorescent lens (troffer), emissive map
export function lensTexture() {
  return once('lens', () => {
    const c = canvas(256, 128), x = c.getContext('2d')!
    x.fillStyle = '#fff'; x.fillRect(0, 0, 256, 128)
    x.strokeStyle = 'rgba(150,150,150,.5)'; x.lineWidth = 1
    for (let i = 0; i < 256; i += 4) { x.beginPath(); x.moveTo(i, 0); x.lineTo(i, 128); x.stroke() }
    for (let i = 0; i < 128; i += 4) { x.globalAlpha = 0.5; x.beginPath(); x.moveTo(0, i); x.lineTo(256, i); x.stroke(); x.globalAlpha = 1 }
    x.fillStyle = 'rgba(60,58,50,.9)'; x.fillRect(0, 0, 256, 7); x.fillRect(0, 121, 256, 7); x.fillRect(0, 0, 7, 128); x.fillRect(249, 0, 7, 128)
    for (const px of [64, 128, 192]) { x.fillStyle = 'rgba(0,0,0,.18)'; x.fillRect(px - 2, 7, 4, 114) } // tube shadows
    const g = x.createRadialGradient(128, 64, 10, 128, 64, 140); g.addColorStop(0, 'rgba(255,255,255,0)'); g.addColorStop(1, 'rgba(0,0,0,.35)'); x.fillStyle = g; x.fillRect(0, 0, 256, 128)
    const t = tex(c, true, false); return t
  })
}

// ---------------------------------------------------------------- floor wear decal (one non-repeating map over the whole floor)
export interface WearSpec { halfW: number; L: number; paths: { x0: number; z0: number; x1: number; z1: number; w: number }[]; seed: number }
export function wearDecal(s: WearSpec): THREE.CanvasTexture {
  const W = Math.round(1024 * Math.min(1, QUALITY * 1.5)), H = Math.min(2048, Math.round((W * s.L) / (s.halfW * 2)))
  const c = canvas(W, H), x = c.getContext('2d')!, r = rng(s.seed), k = W / (s.halfW * 2)
  const px = (wx: number) => (wx + s.halfW) * k, pz = (wz: number) => wz * k
  x.lineCap = 'round'
  for (const p of s.paths) { // worn traffic lanes: greyer, brighter, soft-edged
    for (let i = 0; i < 4; i++) { x.strokeStyle = `rgba(170,160,150,${0.05 + i * 0.012})`; x.lineWidth = (p.w - i * 0.35) * k; x.beginPath(); x.moveTo(px(p.x0), pz(p.z0)); x.lineTo(px(p.x1), pz(p.z1)); x.stroke() }
  }
  for (let i = 0; i < 240; i++) { // stains, spills
    const sx = r() * W, sy = r() * H, rad = (0.15 + r() * 0.55) * k, dark = r() < 0.7
    blob(x, sx, sy, rad, dark ? (r() < 0.5 ? '30,14,2' : '0,0,0') : '160,150,200', dark ? 0.2 + r() * 0.3 : 0.1, 0)
    if (r() < 0.3) { x.strokeStyle = 'rgba(0,0,0,.25)'; x.lineWidth = 1; x.beginPath(); x.arc(sx, sy, rad * 0.55, 0, 7); x.stroke() }
  }
  for (let i = 0; i < 120; i++) { x.fillStyle = `rgba(0,0,0,${0.3 + r() * 0.4})`; x.beginPath(); x.arc(r() * W, r() * H, 1 + r() * 2, 0, 7); x.fill() }
  const t = new THREE.CanvasTexture(c); t.colorSpace = THREE.SRGBColorSpace; t.anisotropy = 4
  return t
}
