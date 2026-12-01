import type { Category } from './types'
import { categoryColor } from './categories'
import { shortTitle } from './catalog'

export function hash(s: string): number {
  let h = 2166136261
  for (let i = 0; i < s.length; i++) { h ^= s.charCodeAt(i); h = Math.imul(h, 16777619) }
  return h >>> 0
}
export function rng(seed: number) {
  let a = seed || 1
  return () => { a |= 0; a = (a + 0x6d2b79f5) | 0; let t = Math.imul(a ^ (a >>> 15), 1 | a); t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t; return ((t ^ (t >>> 14)) >>> 0) / 4294967296 }
}

export function wrapTitle(title: string, maxChars = 14, maxLines = 3): string[] {
  const words = shortTitle(title).toUpperCase().split(/\s+/)
  const lines: string[] = []
  let cur = ''
  for (const w of words) {
    if (cur && (cur + ' ' + w).length > maxChars) { lines.push(cur); cur = w } else cur = cur ? cur + ' ' + w : w
  }
  if (cur) lines.push(cur)
  if (lines.length > maxLines) {
    const kept = lines.slice(0, maxLines)
    kept[maxLines - 1] = kept[maxLines - 1].replace(/.{0,2}$/, '') + '…'
    return kept
  }
  return lines
}

export interface ArtSpec { id: string; title: string; category: Category; year: number | null }

/** Draws an original procedural marquee onto a 2D canvas context. */
export function drawMarquee(ctx: CanvasRenderingContext2D, w: number, h: number, g: ArtSpec): void {
  const color = categoryColor(g.category)
  const r = rng(hash(g.id))
  const bg = ctx.createLinearGradient(0, 0, w, h)
  bg.addColorStop(0, '#05060a'); bg.addColorStop(1, '#161a2b')
  ctx.fillStyle = bg; ctx.fillRect(0, 0, w, h)
  // laserdisc rings
  ctx.lineWidth = Math.max(2, h * 0.012)
  const cx = w * (0.15 + r() * 0.7), cy = h * (0.3 + r() * 0.4)
  for (let i = 0; i < 6; i++) {
    ctx.globalAlpha = 0.5 - i * 0.07; ctx.strokeStyle = color
    ctx.beginPath(); ctx.arc(cx, cy, h * (0.2 + i * 0.16), 0, Math.PI * 2); ctx.stroke()
  }
  ctx.globalAlpha = 1
  // scanlines
  ctx.fillStyle = 'rgba(0,0,0,0.25)'
  for (let y = 0; y < h; y += 4) ctx.fillRect(0, y, w, 1.5)
  // title
  const lines = wrapTitle(g.title, Math.max(8, Math.round(w / 38)))
  const fs = Math.min(h / (lines.length + 1.2), w / 9)
  ctx.font = `900 ${fs}px Rubik, Exo 2, system-ui, sans-serif`
  ctx.textAlign = 'center'; ctx.textBaseline = 'middle'
  ctx.shadowColor = color; ctx.shadowBlur = fs * 0.5
  ctx.fillStyle = '#fff'
  lines.forEach((l, i) => ctx.fillText(l, w / 2, h / 2 + (i - (lines.length - 1) / 2) * fs * 1.05, w * 0.92))
  ctx.shadowBlur = 0
  // frame
  ctx.strokeStyle = color; ctx.lineWidth = Math.max(3, h * 0.025)
  ctx.strokeRect(ctx.lineWidth / 2, ctx.lineWidth / 2, w - ctx.lineWidth, h - ctx.lineWidth)
  if (g.year) {
    ctx.font = `800 ${h * 0.09}px Exo 2, system-ui, sans-serif`; ctx.fillStyle = color
    ctx.textAlign = 'right'; ctx.fillText(String(g.year), w - h * 0.08, h - h * 0.1)
  }
}
