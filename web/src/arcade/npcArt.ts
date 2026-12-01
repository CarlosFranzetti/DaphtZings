import * as THREE from 'three'
import { rng } from '../lib/art'

/** Original procedural clothing, skin and face textures for the arcade patrons (one 512 px cell per person, shared atlas + emissive atlas). */
export type Style = 'bomber' | 'varsity' | 'leather' | 'track' | 'floral' | 'neon'
export type HairStyle = 'crop' | 'slick' | 'bun' | 'long' | 'shag' | 'bald'
export type Headwear = 'none' | 'cap' | 'beanie' | 'bucket'
export type Accessory = 'backpack' | 'bag' | 'headphones' | 'chain' | 'glasses'
export interface Look {
  name: string; style: Style; skin: string; hair: string; hairStyle: HairStyle; headwear: Headwear; hat: string
  accessories: Accessory[]; pack: string; h: number; build: number; speed: number; swagger: number; bounce: number; role: 'player' | 'walker'; seed: number
}

export const CELL = 512
export type Rect = [number, number, number, number]
export const RG = {
  torso: [0, 0, 512, 176] as Rect, head: [0, 176, 256, 304] as Rect, hair: [256, 176, 512, 240] as Rect,
  hat: [256, 240, 384, 304] as Rect, pack: [384, 240, 448, 304] as Rect, black: [448, 240, 480, 304] as Rect, gold: [480, 240, 512, 304] as Rect,
  armL: [0, 304, 128, 512] as Rect, armR: [128, 304, 256, 512] as Rect, legL: [256, 304, 384, 512] as Rect, legR: [384, 304, 512, 512] as Rect,
  hand: [2, 230, 10, 250] as Rect, // plain skin patch at the back-of-head seam
}
const split = (r: Rect, f: number): [Rect, Rect] => { const m = r[1] + (r[3] - r[1]) * f; return [[r[0], r[1], r[2], m], [r[0], m, r[2], r[3]]] }
export const ARM_SPLIT = 0.5, LEG_SPLIT = 0.52
export const armRects = (side: 1 | -1) => split(side > 0 ? RG.armL : RG.armR, ARM_SPLIT)
export const legRects = (side: 1 | -1) => split(side > 0 ? RG.legL : RG.legR, LEG_SPLIT)
export const shoeRect = (side: 1 | -1): Rect => { const r = side > 0 ? RG.legL : RG.legR; return [r[0] + 2, r[3] - 11, r[2] - 2, r[3] - 1] }

type Ctx = CanvasRenderingContext2D
const shade = (c: string, k: number) => { const col = new THREE.Color(c); col.multiplyScalar(k); return '#' + col.getHexString() }
function region(x: Ctx, r: Rect, fn: (w: number, h: number) => void) { x.save(); x.beginPath(); x.rect(r[0], r[1], r[2] - r[0], r[3] - r[1]); x.clip(); x.translate(r[0], r[1]); fn(r[2] - r[0], r[3] - r[1]); x.restore() }
function noise(x: Ctx, w: number, h: number, r: () => number, n: number, a: number) { for (let i = 0; i < n; i++) { x.fillStyle = r() < 0.5 ? `rgba(0,0,0,${a * r()})` : `rgba(255,255,255,${a * r() * 0.7})`; x.fillRect(r() * w, r() * h, 1 + r() * 2, 1 + r() * 2) } }
function folds(x: Ctx, w: number, h: number, r: () => number, n: number, a = 0.18) { x.lineCap = 'round'; for (let i = 0; i < n; i++) { const px = r() * w, py = r() * h, l = 10 + r() * 36; x.strokeStyle = `rgba(0,0,0,${a * (0.4 + r())})`; x.lineWidth = 1 + r() * 2.5; x.beginPath(); x.moveTo(px, py); x.quadraticCurveTo(px + l * 0.5, py + (r() - 0.5) * 8, px + l, py + (r() - 0.5) * 10); x.stroke(); x.strokeStyle = `rgba(255,255,255,${a * 0.5})`; x.lineWidth = 1; x.beginPath(); x.moveTo(px, py - 2); x.lineTo(px + l, py - 2 + (r() - 0.5) * 8); x.stroke() } }
function ribbing(x: Ctx, x0: number, y0: number, w: number, h: number, col: string) { x.fillStyle = col; x.fillRect(x0, y0, w, h); x.strokeStyle = 'rgba(0,0,0,.35)'; x.lineWidth = 1; for (let i = 0; i < w; i += 4) { x.beginPath(); x.moveTo(x0 + i, y0); x.lineTo(x0 + i, y0 + h); x.stroke() } }
function bothSeams(w: number, f: (cx: number) => void) { f(0); f(w) } // the back seam sits at u=0 and u=1
function flower(x: Ctx, px: number, py: number, s: number, petal: string, mid: string, a: number) { x.save(); x.translate(px, py); x.rotate(a); x.fillStyle = petal; for (let i = 0; i < 5; i++) { x.rotate(1.2566); x.beginPath(); x.ellipse(0, -s * 0.6, s * 0.38, s * 0.62, 0, 0, 7); x.fill() } x.fillStyle = mid; x.beginPath(); x.arc(0, 0, s * 0.25, 0, 7); x.fill(); x.restore() }
function leaf(x: Ctx, px: number, py: number, s: number, a: number, col: string) { x.save(); x.translate(px, py); x.rotate(a); x.fillStyle = col; x.beginPath(); x.moveTo(0, -s); x.quadraticCurveTo(s * 0.7, 0, 0, s); x.quadraticCurveTo(-s * 0.7, 0, 0, -s); x.fill(); x.strokeStyle = 'rgba(0,0,0,.25)'; x.beginPath(); x.moveTo(0, -s); x.lineTo(0, s); x.stroke(); x.restore() }

// ------------------------------------------------------------------ torso (512 x 176, front centre at x=256, back at both edges)
function torso(x: Ctx, w: number, h: number, L: Look, r: () => number, em: boolean) {
  const fx = w / 2
  if (L.style === 'bomber') {
    if (em) return
    const g = x.createLinearGradient(0, 0, w, 0); g.addColorStop(0, '#3f4d32'); g.addColorStop(0.5, '#53643f'); g.addColorStop(1, '#3f4d32'); x.fillStyle = g; x.fillRect(0, 0, w, h)
    for (let i = 0; i < 60; i++) { x.fillStyle = 'rgba(255,255,255,.04)'; x.fillRect(r() * w, 0, 2, h) }
    ribbing(x, 0, h * 0.84, w, h * 0.16, '#2c3724'); ribbing(x, fx - 90, 0, 180, 14, '#2c3724'); x.fillStyle = '#e8620c'; x.fillRect(fx - 40, 0, 80, 9); x.fillRect(0, h * 0.84 - 2, w, 3)
    x.strokeStyle = '#a9aaa8'; x.lineWidth = 3; x.beginPath(); x.moveTo(fx, 0); x.lineTo(fx, h); x.stroke(); x.fillStyle = '#d6d6d2'; for (let y = 4; y < h; y += 7) x.fillRect(fx - 4, y, 3, 2)
    x.fillStyle = '#c55012'; x.fillRect(fx + 3, 8, 8, 22) // zip pull
    x.fillStyle = '#2c3724'; x.fillRect(fx + 54, h * 0.3, 74, 5); x.fillStyle = '#e8620c'; x.fillRect(fx + 118, h * 0.3 - 1, 10, 9) // chest zip pocket
    x.fillStyle = '#0f1410'; x.beginPath(); x.arc(fx - 84, h * 0.34, 24, 0, 7); x.fill(); x.strokeStyle = '#e8620c'; x.lineWidth = 3; x.stroke() // flight patch: abstract wings
    x.fillStyle = '#e8620c'; x.beginPath(); x.moveTo(fx - 108, h * 0.4); x.lineTo(fx - 84, h * 0.24); x.lineTo(fx - 60, h * 0.4); x.lineTo(fx - 84, h * 0.36); x.fill()
    bothSeams(w, (cx) => { x.fillStyle = '#0f1410'; x.beginPath(); x.arc(cx, h * 0.45, 46, 0, 7); x.fill(); x.strokeStyle = '#e8620c'; x.lineWidth = 4; x.stroke(); x.fillStyle = '#e8620c'; x.font = "900 26px Rubik, 'Exo 2', sans-serif"; x.textAlign = 'center'; x.fillText('SKY', cx, h * 0.5); x.font = '800 11px sans-serif'; x.fillText('SQUADRON', cx, h * 0.66) })
    folds(x, w, h * 0.84, r, 50); noise(x, w, h, r, 900, 0.18)
  } else if (L.style === 'varsity') {
    if (em) return
    x.fillStyle = '#5a1422'; x.fillRect(0, 0, w, h); for (let i = 0; i < 1400; i++) { x.fillStyle = r() < 0.5 ? 'rgba(255,255,255,.06)' : 'rgba(0,0,0,.12)'; x.fillRect(r() * w, r() * h, 2, 1) } // wool
    ribbing(x, 0, h * 0.86, w, h * 0.14, '#e8dfc9'); x.fillStyle = '#5a1422'; x.fillRect(0, h * 0.9, w, 4); x.fillRect(0, h * 0.95, w, 3)
    ribbing(x, fx - 80, 0, 160, 12, '#e8dfc9'); x.fillStyle = '#5a1422'; x.fillRect(fx - 80, 5, 160, 3)
    x.fillStyle = '#d9d2c0'; for (let i = 0; i < 6; i++) { x.beginPath(); x.arc(fx, 12 + i * 22, 5, 0, 7); x.fill(); x.strokeStyle = 'rgba(0,0,0,.4)'; x.lineWidth = 1; x.stroke() } // snaps
    x.strokeStyle = 'rgba(0,0,0,.5)'; x.lineWidth = 2; x.beginPath(); x.moveTo(fx - 100, h * 0.52); x.lineTo(fx - 70, h * 0.62); x.moveTo(fx + 100, h * 0.52); x.lineTo(fx + 70, h * 0.62); x.stroke() // slit pockets
    const letter = (cx: number, cy: number, s: number) => { x.font = `900 ${s}px Georgia, serif`; x.textAlign = 'center'; x.textBaseline = 'middle'; x.lineWidth = s * 0.14; x.strokeStyle = '#d6a21f'; x.strokeText('L', cx, cy); x.fillStyle = '#efe7d2'; x.fillText('L', cx, cy); for (let i = 0; i < 160; i++) { x.fillStyle = 'rgba(0,0,0,.18)'; x.fillRect(cx + (r() - 0.5) * s * 0.7, cy + (r() - 0.5) * s * 0.8, 1.5, 1.5) } }
    letter(fx + 70, h * 0.36, 70)
    bothSeams(w, (cx) => { x.font = "900 17px Georgia, serif"; x.textAlign = 'center'; x.fillStyle = '#efe7d2'; x.fillText('ARCADE', cx, h * 0.26); x.font = '900 60px Georgia, serif'; x.lineWidth = 7; x.strokeStyle = '#d6a21f'; x.strokeText('88', cx, h * 0.6); x.fillText('88', cx, h * 0.6) })
    folds(x, w, h * 0.86, r, 30, 0.14)
  } else if (L.style === 'leather') {
    if (em) return
    const g = x.createLinearGradient(0, 0, w, 0); g.addColorStop(0, '#0f0e0c'); g.addColorStop(0.5, '#1b1916'); g.addColorStop(1, '#0f0e0c'); x.fillStyle = g; x.fillRect(0, 0, w, h)
    for (let i = 0; i < 40; i++) { const px = r() * w, py = r() * h, l = 14 + r() * 40; x.strokeStyle = `rgba(190,185,175,${0.05 + r() * 0.12})`; x.lineWidth = 1 + r() * 3; x.beginPath(); x.moveTo(px, py); x.quadraticCurveTo(px + l / 2, py + (r() - 0.5) * 20, px + l, py + (r() - 0.5) * 14); x.stroke() } // specular creases
    x.fillStyle = '#e6e3dc'; x.beginPath(); x.moveTo(fx - 22, 0); x.lineTo(fx + 22, 0); x.lineTo(fx, 34); x.fill() // white tee at the neck
    x.fillStyle = '#0a0908'; x.beginPath(); x.moveTo(fx - 70, 0); x.lineTo(fx - 22, 0); x.lineTo(fx - 6, 52); x.lineTo(fx - 50, 40); x.fill(); x.beginPath(); x.moveTo(fx + 70, 0); x.lineTo(fx + 22, 0); x.lineTo(fx + 6, 52); x.lineTo(fx + 50, 40); x.fill() // lapels
    x.strokeStyle = '#a8a8a4'; x.lineWidth = 3; x.beginPath(); x.moveTo(fx - 4, 34); x.lineTo(fx + 46, h); x.stroke(); x.fillStyle = '#c9c9c5'; for (let t = 0.05; t < 1; t += 0.06) x.fillRect(fx - 4 + 50 * t - 3, 34 + (h - 34) * t - 1, 6, 2) // diagonal biker zip
    x.fillStyle = '#080706'; x.fillRect(0, h * 0.88, w, h * 0.12); x.fillStyle = '#b8b8b4'; x.fillRect(fx - 18, h * 0.88, 36, h * 0.12); x.fillStyle = '#080706'; x.fillRect(fx - 12, h * 0.9, 24, h * 0.08) // belt + buckle
    x.fillStyle = '#c9c9c5'; for (let i = 0; i < 6; i++) { x.beginPath(); x.arc(fx - 140 + i * 9, 8, 2.5, 0, 7); x.arc(fx + 140 - i * 9, 8, 2.5, 0, 7); x.fill() } // shoulder studs
    bothSeams(w, (cx) => { x.strokeStyle = '#a8a8a4'; x.lineWidth = 2; x.beginPath(); x.moveTo(cx - 60, h * 0.2); x.lineTo(cx + 60, h * 0.2); x.stroke(); x.fillStyle = '#7a1010'; x.font = "900 20px Rubik, sans-serif"; x.textAlign = 'center'; x.fillText('NO MERCY', cx, h * 0.5); x.beginPath(); x.moveTo(cx, h * 0.6); x.lineTo(cx + 18, h * 0.85); x.lineTo(cx - 18, h * 0.85); x.fill() })
    noise(x, w, h, r, 500, 0.14)
  } else if (L.style === 'track') {
    if (em) return
    x.fillStyle = '#17264d'; x.fillRect(0, 0, w, h); x.fillStyle = '#f1f1ee'; x.fillRect(0, 0, w, 40); x.fillStyle = '#17264d'; x.beginPath(); x.moveTo(0, 40); for (let i = 0; i <= 16; i++) x.lineTo((w * i) / 16, 40 + (i % 2 ? 0 : 0)); x.lineTo(w, 48); x.lineTo(0, 48); x.fill() // white yoke
    for (const sx of [w * 0.25, w * 0.75]) { x.fillStyle = '#f1f1ee'; for (let i = 0; i < 3; i++) x.fillRect(sx - 15 + i * 12, 40, 7, h - 40) } // three side stripes
    ribbing(x, 0, h * 0.88, w, h * 0.12, '#f1f1ee'); ribbing(x, fx - 70, 0, 140, 12, '#f1f1ee')
    x.fillStyle = '#d8d8d4'; x.fillRect(fx - 2, 0, 4, h); x.fillStyle = '#a0a0a0'; for (let y = 4; y < h; y += 6) x.fillRect(fx - 3, y, 2, 2)
    x.fillStyle = '#e8322c'; x.beginPath(); x.arc(fx + 62, 62, 17, 0, 7); x.fill(); x.fillStyle = '#f1f1ee'; x.beginPath(); x.moveTo(fx + 62, 49); x.lineTo(fx + 74, 72); x.lineTo(fx + 50, 72); x.fill() // original badge: circle + triangle
    bothSeams(w, (cx) => { x.fillStyle = '#f1f1ee'; x.font = "900 22px Rubik, sans-serif"; x.textAlign = 'center'; x.fillText('TEAM', cx, 86); x.fillText('NINE', cx, 110) })
    folds(x, w, h * 0.88, r, 24, 0.12); noise(x, w, h, r, 700, 0.12)
  } else if (L.style === 'floral') {
    if (em) return
    x.fillStyle = '#0f6b6b'; x.fillRect(0, 0, w, h)
    for (let i = 0; i < 28; i++) leaf(x, r() * w, r() * h, 12 + r() * 12, r() * 6.28, r() < 0.5 ? '#0a8a5e' : '#06503f')
    for (let i = 0; i < 34; i++) flower(x, r() * w, r() * h, 12 + r() * 16, ['#ff5a8a', '#ffb02e', '#ff8a3d', '#fdf0d0'][Math.floor(r() * 4)], '#ffe27a', r() * 6)
    x.fillStyle = '#ecebe5'; x.fillRect(fx - 40, 0, 80, h); x.fillStyle = 'rgba(0,0,0,.15)'; x.fillRect(fx - 40, 0, 80, 18); for (let i = 0; i < 40; i++) { x.fillStyle = 'rgba(0,0,0,.08)'; x.fillRect(fx - 40 + r() * 80, r() * h, 2, 8) } // white tank under the open shirt
    x.strokeStyle = '#0a4a4a'; x.lineWidth = 3; x.beginPath(); x.moveTo(fx - 40, 0); x.lineTo(fx - 40, h); x.moveTo(fx + 40, 0); x.lineTo(fx + 40, h); x.stroke()
    x.fillStyle = '#f2ecd8'; for (let i = 0; i < 3; i++) { x.beginPath(); x.arc(fx - 44, 30 + i * 40, 4, 0, 7); x.fill() }
    folds(x, w, h, r, 40, 0.16); noise(x, w, h, r, 700, 0.1)
  } else { // neon
    if (em) {
      x.lineCap = 'round'; x.lineWidth = 4
      x.strokeStyle = '#23f0ff'; x.shadowColor = '#23f0ff'; x.shadowBlur = 6
      for (const sx of [w * 0.19, w * 0.31, w * 0.69, w * 0.81]) { x.beginPath(); x.moveTo(sx, 20); x.lineTo(sx + (sx < fx ? 12 : -12), h - 22); x.stroke() }
      x.beginPath(); x.moveTo(0, 26); x.lineTo(w, 26); x.stroke()
      x.beginPath(); x.moveTo(fx - 70, 0); x.lineTo(fx - 28, 30); x.lineTo(fx + 28, 30); x.lineTo(fx + 70, 0); x.stroke()
      x.strokeStyle = '#ff2fb1'; x.shadowColor = '#ff2fb1'; x.beginPath(); x.moveTo(fx + 40, 56); x.lineTo(fx + 116, 56); x.lineTo(fx + 116, 92); x.stroke(); x.beginPath(); x.moveTo(fx - 120, 100); x.lineTo(fx - 40, 100); x.stroke()
      bothSeams(w, (cx) => { x.beginPath(); x.arc(cx, 82, 34, 0, 7); x.stroke(); x.strokeStyle = '#23f0ff'; x.shadowColor = '#23f0ff'; x.beginPath(); x.moveTo(cx - 24, 82); x.lineTo(cx + 24, 82); x.moveTo(cx, 52); x.lineTo(cx, 112); x.stroke(); x.strokeStyle = '#ff2fb1'; x.shadowColor = '#ff2fb1' })
      x.shadowBlur = 0; return
    }
    x.fillStyle = '#0d1016'; x.fillRect(0, 0, w, h)
    x.strokeStyle = 'rgba(80,90,110,.25)'; x.lineWidth = 1
    for (let gy = 0; gy < h; gy += 22) for (let gx = 0; gx < w; gx += 26) { x.beginPath(); for (let k = 0; k < 6; k++) x.lineTo(gx + 10 * Math.cos(k * 1.047) + ((gy / 22) % 2) * 13, gy + 10 * Math.sin(k * 1.047)); x.closePath(); x.stroke() }
    x.fillStyle = '#171b24'; x.fillRect(0, 0, w, 26); x.fillStyle = '#080a0e'; x.fillRect(fx - 28, 26, 56, h - 26); x.fillStyle = '#3a4150'; x.fillRect(fx - 1, 0, 2, h)
    folds(x, w, h, r, 26, 0.12); noise(x, w, h, r, 500, 0.12)
  }
}

// ------------------------------------------------------------------ sleeves: upper (top half) + forearm (bottom half), 128 x 208; u=.25/.75 are the sides
function sleeve(x: Ctx, w: number, h: number, L: Look, side: 1 | -1, r: () => number, em: boolean) {
  const outer = side > 0 ? w * 0.75 : w * 0.25, mid = h * ARM_SPLIT, skin = L.skin
  const fill = (c: string, a = 0, b = h) => { x.fillStyle = c; x.fillRect(0, a, w, b - a) }
  if (L.style === 'floral') { if (em) return; fill(skin); fill('#0f6b6b', 0, h * 0.36); for (let i = 0; i < 4; i++) flower(x, r() * w, r() * h * 0.3, 8, '#ff5a8a', '#ffe27a', r() * 6); x.fillStyle = 'rgba(0,0,0,.2)'; x.fillRect(0, h * 0.36, w, 3); return }
  if (em) {
    if (L.style !== 'neon') return
    x.strokeStyle = '#23f0ff'; x.shadowColor = '#23f0ff'; x.shadowBlur = 5; x.lineWidth = 3; x.beginPath(); x.moveTo(outer, 0); x.lineTo(outer, h - 16); x.stroke()
    x.strokeStyle = '#ff2fb1'; x.shadowColor = '#ff2fb1'; x.beginPath(); x.moveTo(0, mid); x.lineTo(w, mid); x.stroke(); x.shadowBlur = 0; return
  }
  const base = { bomber: '#4a5a3a', varsity: '#e4dccb', leather: '#161412', track: '#17264d', neon: '#0d1016', floral: skin, }[L.style]
  fill(base)
  if (L.style === 'bomber') { ribbing(x, 0, h - 22, w, 22, '#2c3724'); x.fillStyle = '#e8620c'; x.fillRect(0, h - 24, w, 3); x.fillStyle = '#2c3724'; x.fillRect(outer - 22, 20, 44, 5); x.fillStyle = '#e8620c'; x.fillRect(outer + 12, 18, 8, 10); x.fillStyle = 'rgba(255,255,255,.07)'; x.fillRect(outer - 22, 25, 44, 40) }
  if (L.style === 'varsity') { ribbing(x, 0, h - 20, w, 20, '#5a1422'); x.fillStyle = '#d6a21f'; x.fillRect(0, h - 30, w, 4); x.fillRect(0, h - 38, w, 3); folds(x, w, h - 20, r, 30, 0.2); x.fillStyle = 'rgba(120,90,50,.15)'; x.fillRect(0, h * 0.4, w, 18) }
  if (L.style === 'leather') { x.strokeStyle = '#a8a8a4'; x.lineWidth = 2; x.beginPath(); x.moveTo(outer - 12, h - 20); x.lineTo(outer - 12, h - 56); x.stroke(); for (let i = 0; i < 6; i++) { x.strokeStyle = `rgba(190,185,175,${0.1 + r() * 0.1})`; x.lineWidth = 2; x.beginPath(); x.moveTo(r() * w, 10 + r() * (h - 20)); x.lineTo(r() * w, 10 + r() * (h - 20)); x.stroke() } ribbing(x, 0, h - 14, w, 14, '#0c0b0a'); folds(x, w, h, r, 26, 0.3) }
  if (L.style === 'track') { x.fillStyle = '#f1f1ee'; x.fillRect(outer - 16, 0, 5, h); x.fillRect(outer - 4, 0, 5, h); x.fillRect(outer + 8, 0, 5, h); ribbing(x, 0, h - 18, w, 18, '#f1f1ee'); folds(x, w, h - 18, r, 20, 0.1) }
  if (L.style === 'neon') { x.fillStyle = '#171b24'; x.fillRect(0, mid - 6, w, 12); x.fillStyle = '#080a0e'; x.fillRect(0, h - 22, w, 22); folds(x, w, h, r, 16, 0.1) }
  noise(x, w, h, r, 300, 0.16)
}

// ------------------------------------------------------------------ legs: thigh (top 52%) + calf; shoes in the last 11 px
function leg(x: Ctx, w: number, h: number, L: Look, side: 1 | -1, r: () => number, em: boolean) {
  const outer = side > 0 ? w * 0.75 : w * 0.25, thigh = h * LEG_SPLIT, shoeY = h - 11
  if (em) {
    if (L.style === 'neon') { x.strokeStyle = '#23f0ff'; x.shadowColor = '#23f0ff'; x.shadowBlur = 5; x.lineWidth = 3; x.beginPath(); x.moveTo(outer, 0); x.lineTo(outer, shoeY - 6); x.stroke(); x.fillStyle = '#ff2fb1'; x.shadowColor = '#ff2fb1'; x.fillRect(0, shoeY + 6, w, 4); x.shadowBlur = 0 }
    return
  }
  const jeans = (c: string) => { x.fillStyle = c; x.fillRect(0, 0, w, shoeY); for (let i = 0; i < 24; i++) { x.fillStyle = `rgba(255,255,255,${0.03 + r() * 0.05})`; x.fillRect(r() * w, 0, 1, shoeY) } for (let i = 0; i < 14; i++) { x.strokeStyle = 'rgba(190,210,235,.12)'; x.lineWidth = 2; x.beginPath(); x.moveTo(r() * w, thigh - 8 + r() * 6); x.lineTo(r() * w, thigh + 14); x.stroke() } x.fillStyle = 'rgba(0,0,0,.12)'; x.fillRect(0, thigh - 4, w, 6) }
  let shoe = '#f2f2f0', sole = '#d0d0cc'
  if (L.style === 'bomber') { jeans('#1f2a44'); x.fillStyle = 'rgba(150,170,200,.18)'; x.beginPath(); x.ellipse(w / 2, thigh, 30, 14, 0, 0, 7); x.fill(); x.fillStyle = '#12182a'; x.fillRect(0, shoeY - 14, w, 14) }
  else if (L.style === 'varsity') { jeans('#4b6c9a'); x.fillStyle = 'rgba(210,225,245,.25)'; x.beginPath(); x.ellipse(w / 2, thigh + 4, 26, 18, 0, 0, 7); x.fill(); x.fillStyle = '#2f4a72'; x.fillRect(0, shoeY - 10, w, 10); shoe = '#c8262b' }
  else if (L.style === 'leather') { jeans('#16161a'); for (const [py, hh] of [[thigh - 6, 22], [thigh + 38, 16]] as const) { x.fillStyle = L.skin; x.fillRect(w * 0.2, py, w * 0.5, hh); x.fillStyle = '#0c0c0e'; for (let i = 0; i < 8; i++) x.fillRect(w * 0.2 + i * 6, py + (i % 2) * 3, 1.5, hh - 3) } shoe = '#0e0e0e'; sole = '#3a3a3a' } // ripped knees
  else if (L.style === 'track') { x.fillStyle = '#17264d'; x.fillRect(0, 0, w, shoeY); x.fillStyle = '#f1f1ee'; x.fillRect(outer - 12, 0, 4, shoeY); x.fillRect(outer - 3, 0, 4, shoeY); x.fillRect(outer + 6, 0, 4, shoeY); ribbing(x, 0, shoeY - 10, w, 10, '#f1f1ee'); shoe = '#e8322c' }
  else if (L.style === 'floral') { x.fillStyle = L.skin; x.fillRect(0, 0, w, shoeY); x.fillStyle = '#b8a27a'; x.fillRect(0, 0, w, thigh * 0.78); x.fillStyle = 'rgba(0,0,0,.2)'; x.fillRect(0, thigh * 0.78, w, 3); folds(x, w, thigh * 0.78, r, 12, 0.18); x.fillStyle = '#f1f1ee'; x.fillRect(0, shoeY - 22, w, 22); x.fillStyle = '#e8322c'; x.fillRect(0, shoeY - 18, w, 3); shoe = '#2a2a30'; for (let i = 0; i < 20; i++) { x.fillStyle = 'rgba(40,24,10,.25)'; x.fillRect(r() * w, thigh * 0.8 + r() * (shoeY - thigh * 0.8 - 22), 2, 1) } }
  else { x.fillStyle = '#0a0c11'; x.fillRect(0, 0, w, shoeY); x.fillStyle = '#171b24'; x.fillRect(0, thigh - 8, w, 16); x.fillStyle = '#12151d'; x.fillRect(0, thigh + 8, w, 40); shoe = '#0b0b10'; sole = '#1b1b24' }
  folds(x, w, shoeY, r, 12, 0.2); noise(x, w, h, r, 200, 0.16)
  x.fillStyle = shoe; x.fillRect(0, shoeY, w, 11); x.fillStyle = sole; x.fillRect(0, h - 3, w, 3)
}
// ------------------------------------------------------------------ head: skin + face (front at x=128)
function head(x: Ctx, w: number, h: number, L: Look, r: () => number) {
  const s = L.skin
  x.fillStyle = s; x.fillRect(0, 0, w, h)
  const g = x.createLinearGradient(0, 0, 0, h); g.addColorStop(0, 'rgba(0,0,0,0)'); g.addColorStop(1, 'rgba(60,20,10,.28)'); x.fillStyle = g; x.fillRect(0, 0, w, h) // under-jaw shade
  x.fillStyle = shade(s, 0.82); for (const ex of [w * 0.25, w * 0.75]) { x.beginPath(); x.ellipse(ex, h * 0.52, 7, 11, 0, 0, 7); x.fill() } // ears
  const fx = w / 2, ey = h * 0.5
  x.fillStyle = 'rgba(255,120,100,.14)'; for (const dx of [-24, 24]) { x.beginPath(); x.ellipse(fx + dx, ey + 18, 12, 8, 0, 0, 7); x.fill() } // cheeks
  for (const dx of [-17, 17]) { // eyes
    x.fillStyle = '#efe8e0'; x.beginPath(); x.ellipse(fx + dx, ey, 8, 4.3, 0, 0, 7); x.fill()
    x.fillStyle = r() < 0.5 ? '#3a2a1a' : '#2c4a5a'; x.beginPath(); x.arc(fx + dx, ey, 3.2, 0, 7); x.fill(); x.fillStyle = '#000'; x.beginPath(); x.arc(fx + dx, ey, 1.5, 0, 7); x.fill()
    x.fillStyle = 'rgba(0,0,0,.3)'; x.fillRect(fx + dx - 9, ey - 5, 18, 2) // lid shadow
    x.strokeStyle = shade(L.hair === '#b8b8b8' ? '#888888' : L.hair, 0.9); x.lineWidth = 3; x.beginPath(); x.moveTo(fx + dx - 9, ey - 11); x.lineTo(fx + dx + 9, ey - 12 + (dx < 0 ? 1 : -1)); x.stroke() // brows
  }
  x.strokeStyle = 'rgba(60,24,14,.4)'; x.lineWidth = 2; x.beginPath(); x.moveTo(fx - 3, ey + 4); x.lineTo(fx - 5, ey + 20); x.lineTo(fx + 5, ey + 21); x.stroke() // nose
  x.strokeStyle = '#6a2a2a'; x.lineWidth = 2.5; x.beginPath(); x.moveTo(fx - 12, ey + 34); x.quadraticCurveTo(fx, ey + 38 + (L.name === 'neon' ? 0 : 2), fx + 12, ey + 33); x.stroke() // mouth
  if (L.style === 'leather' || L.style === 'floral') { x.fillStyle = 'rgba(20,12,8,.22)'; x.beginPath(); x.ellipse(fx, ey + 32, 26, 15, 0, 0, 7); x.fill() } // stubble
  noise(x, w, h, r, 260, 0.08)
}

function hairSwatch(x: Ctx, w: number, h: number, L: Look, r: () => number) {
  x.fillStyle = L.hair; x.fillRect(0, 0, w, h)
  for (let i = 0; i < 160; i++) { x.strokeStyle = r() < 0.5 ? 'rgba(0,0,0,.28)' : 'rgba(255,255,255,.14)'; x.lineWidth = 1; const px = r() * w; x.beginPath(); x.moveTo(px, 0); x.lineTo(px + (r() - 0.5) * 8, h); x.stroke() }
  if (L.style === 'neon') { const g = x.createLinearGradient(0, 0, w, 0); g.addColorStop(0, L.hair); g.addColorStop(1, '#23f0ff'); x.globalAlpha = 0.6; x.fillStyle = g; x.fillRect(0, 0, w, h); x.globalAlpha = 1 }
}

function paintCell(c: Ctx, e: Ctx, L: Look) {
  const r = rng(L.seed), re = rng(L.seed + 5)
  region(c, RG.torso, (w, h) => torso(c, w, h, L, r, false)); region(e, RG.torso, (w, h) => torso(e, w, h, L, re, true))
  region(c, RG.head, (w, h) => head(c, w, h, L, r))
  region(c, RG.hair, (w, h) => hairSwatch(c, w, h, L, r))
  region(c, RG.hat, (w, h) => { c.fillStyle = L.hat; c.fillRect(0, 0, w, h); for (let i = 0; i < 90; i++) { c.fillStyle = r() < 0.5 ? 'rgba(0,0,0,.18)' : 'rgba(255,255,255,.1)'; c.fillRect(r() * w, r() * h, 2, 1) } c.strokeStyle = 'rgba(0,0,0,.35)'; c.lineWidth = 1; for (let i = 0; i < 6; i++) { c.beginPath(); c.moveTo((w / 6) * i, 0); c.lineTo((w / 6) * i, h); c.stroke() } })
  region(c, RG.pack, (w, h) => { c.fillStyle = L.pack; c.fillRect(0, 0, w, h); c.fillStyle = 'rgba(0,0,0,.25)'; c.fillRect(0, h * 0.5, w, 3); noise(c, w, h, r, 120, 0.2) })
  region(c, RG.black, (w, h) => { c.fillStyle = '#0a0a0c'; c.fillRect(0, 0, w, h); c.fillStyle = 'rgba(255,255,255,.12)'; c.fillRect(2, 2, w - 4, 3) })
  region(c, RG.gold, (w, h) => { const g = c.createLinearGradient(0, 0, w, h); g.addColorStop(0, '#f6d56a'); g.addColorStop(1, '#a8801e'); c.fillStyle = g; c.fillRect(0, 0, w, h) })
  for (const side of [1, -1] as const) {
    region(c, side > 0 ? RG.armL : RG.armR, (w, h) => sleeve(c, w, h, L, side, r, false)); region(e, side > 0 ? RG.armL : RG.armR, (w, h) => sleeve(e, w, h, L, side, re, true))
    region(c, side > 0 ? RG.legL : RG.legR, (w, h) => leg(c, w, h, L, side, r, false)); region(e, side > 0 ? RG.legL : RG.legR, (w, h) => leg(e, w, h, L, side, re, true))
  }
  c.fillStyle = L.skin; c.fillRect(RG.hand[0] - 2, RG.hand[1] - 2, 14, 26) // plain skin patch (hands, neck, nose, ears)
}

export interface NpcAtlas { map: THREE.CanvasTexture; emissive: THREE.CanvasTexture; cols: number; rows: number; cell: number; w: number; h: number }
export function buildNpcAtlas(looks: Look[], low: boolean): NpcAtlas {
  const cols = Math.min(3, looks.length), rows = Math.ceil(looks.length / cols), cell = low ? 384 : CELL, q = cell / CELL
  const mkc = () => { const c = document.createElement('canvas'); c.width = cols * cell; c.height = rows * cell; return c }
  const cc = mkc(), ec = mkc(), c = cc.getContext('2d')!, e = ec.getContext('2d')!
  c.fillStyle = '#202020'; c.fillRect(0, 0, cc.width, cc.height); e.fillStyle = '#000'; e.fillRect(0, 0, ec.width, ec.height)
  looks.forEach((L, i) => {
    const ox = (i % cols) * cell, oy = Math.floor(i / cols) * cell
    for (const ctx of [c, e]) { ctx.save(); ctx.translate(ox, oy); ctx.scale(q, q); ctx.beginPath(); ctx.rect(0, 0, CELL, CELL); ctx.clip() }
    paintCell(c, e, L)
    c.restore(); e.restore()
  })
  // faint self-fill so clothes still read in the dark hall: a dim copy of the colour map is added to the emissive map
  e.save(); e.globalCompositeOperation = 'lighter'; e.globalAlpha = 0.13; e.drawImage(cc, 0, 0); e.restore()
  const t = (cv: HTMLCanvasElement) => { const tx = new THREE.CanvasTexture(cv); tx.colorSpace = THREE.SRGBColorSpace; tx.anisotropy = 4; tx.generateMipmaps = true; tx.minFilter = THREE.LinearMipmapLinearFilter; return tx }
  return { map: t(cc), emissive: t(ec), cols, rows, cell, w: cc.width, h: cc.height }
}
/** Atlas UV (u right, v up) of a cell-pixel rect for person `i`. */
export function cellUv(a: NpcAtlas, i: number, r: Rect): [number, number, number, number] {
  const ox = (i % a.cols) * a.cell, oy = Math.floor(i / a.cols) * a.cell, k = a.cell / CELL
  return [(ox + r[0] * k) / a.w, 1 - (oy + r[3] * k) / a.h, (ox + r[2] * k) / a.w, 1 - (oy + r[1] * k) / a.h]
}

export const LOOKS: Look[] = [
  { name: 'bomber', style: 'bomber', skin: '#d9a066', hair: '#1b130d', hairStyle: 'crop', headwear: 'cap', hat: '#8a1c1c', accessories: ['backpack'], pack: '#2b3a52', h: 1.78, build: 1.05, speed: 1.35, swagger: 0.4, bounce: 1.1, role: 'walker', seed: 9101 },
  { name: 'varsity', style: 'varsity', skin: '#f2c9a0', hair: '#7a4a22', hairStyle: 'slick', headwear: 'none', hat: '#222', accessories: ['headphones'], pack: '#222', h: 1.84, build: 1.12, speed: 1.2, swagger: 0.3, bounce: 0.8, role: 'player', seed: 9102 },
  { name: 'leather', style: 'leather', skin: '#c18a58', hair: '#2a0e0e', hairStyle: 'long', headwear: 'none', hat: '#222', accessories: ['glasses', 'chain'], pack: '#222', h: 1.74, build: 0.98, speed: 1.15, swagger: 1.0, bounce: 0.7, role: 'walker', seed: 9103 },
  { name: 'track', style: 'track', skin: '#7a4a2a', hair: '#0e0a08', hairStyle: 'bun', headwear: 'none', hat: '#222', accessories: ['bag'], pack: '#e8322c', h: 1.7, build: 0.94, speed: 1.4, swagger: 0.5, bounce: 1.3, role: 'player', seed: 9104 },
  { name: 'floral', style: 'floral', skin: '#e8b890', hair: '#c9a45c', hairStyle: 'shag', headwear: 'bucket', hat: '#e2c24a', accessories: ['glasses', 'chain'], pack: '#222', h: 1.8, build: 1.16, speed: 1.05, swagger: 1.2, bounce: 0.9, role: 'walker', seed: 9105 },
  { name: 'neon', style: 'neon', skin: '#f3dcc8', hair: '#d62fa0', hairStyle: 'slick', headwear: 'none', hat: '#222', accessories: ['glasses'], pack: '#222', h: 1.68, build: 0.9, speed: 1.5, swagger: 0.6, bounce: 1.0, role: 'walker', seed: 9106 },
]
