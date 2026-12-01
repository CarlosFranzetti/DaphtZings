import * as THREE from 'three'
import { rng } from '../lib/art'

export const mk = (w: number, h: number, draw: (x: CanvasRenderingContext2D, r: () => number) => void, seed: number, repeat = false) => {
  const c = document.createElement('canvas'); c.width = w; c.height = h
  draw(c.getContext('2d')!, rng(seed))
  const t = new THREE.CanvasTexture(c); t.colorSpace = THREE.SRGBColorSpace; t.anisotropy = 4
  if (repeat) t.wrapS = t.wrapT = THREE.RepeatWrapping
  return t
}
export const NEON = ['#22d3ee', '#d946ef', '#facc15', '#4ade80', '#fb7185', '#60a5fa']

let _tex: Record<'carpet' | 'tile' | 'wall' | 'wood' | 'radial' | 'chevron', THREE.CanvasTexture> | null = null
export function textures() {
  return (_tex ??= {
    carpet: mk(512, 512, (x, r) => {
      const bg = x.createLinearGradient(0, 0, 512, 512); bg.addColorStop(0, '#070b24'); bg.addColorStop(1, '#13093a')
      x.fillStyle = bg; x.fillRect(0, 0, 512, 512)
      for (let i = 0; i < 90; i++) { const sx = r() * 512, sy = r() * 512, s = 1 + r() * 3; x.fillStyle = `rgba(255,255,255,${0.3 + r() * 0.4})`; x.fillRect(sx - s / 2, sy - 0.5, s, 1); x.fillRect(sx - 0.5, sy - s / 2, 1, s) }
      x.lineWidth = 3; x.lineCap = 'round'
      for (let i = 0; i < 12; i++) {
        x.strokeStyle = NEON[i % NEON.length]; x.globalAlpha = 0.7
        x.beginPath(); let px = r() * 512, py = r() * 512; x.moveTo(px, py)
        for (let j = 0; j < 4; j++) { const nx = px + (r() - 0.5) * 120, ny = py + (r() - 0.5) * 120; x.quadraticCurveTo(px + (r() - 0.5) * 90, py + (r() - 0.5) * 90, nx, ny); px = nx; py = ny }
        x.stroke()
      }
      x.globalAlpha = 1
      for (let i = 0; i < 7; i++) {
        const cx = r() * 512, cy = r() * 512, rad = 9 + r() * 14, col = NEON[Math.floor(r() * NEON.length)]
        const g = x.createRadialGradient(cx - rad * 0.3, cy - rad * 0.3, 1, cx, cy, rad); g.addColorStop(0, '#fff'); g.addColorStop(0.3, col); g.addColorStop(1, '#0a0a20')
        x.fillStyle = g; x.beginPath(); x.arc(cx, cy, rad, 0, 7); x.fill()
        if (i % 2 === 0) { x.strokeStyle = col; x.lineWidth = 2; x.beginPath(); x.ellipse(cx, cy, rad * 1.8, rad * 0.5, -0.4, 0, 7); x.stroke() }
      }
      for (let i = 0; i < 70; i++) { x.save(); x.translate(r() * 512, r() * 512); x.rotate(r() * 6); x.fillStyle = NEON[Math.floor(r() * NEON.length)]; x.globalAlpha = 0.7; x.fillRect(0, 0, 6, 2); x.restore() }
      x.globalAlpha = 1
      // stains, spills, cigarette burns, traffic wear
      for (let i = 0; i < 26; i++) {
        const cx = r() * 512, cy = r() * 512, rad = 14 + r() * 50, g = x.createRadialGradient(cx, cy, 0, cx, cy, rad)
        const brown = r() < 0.5
        g.addColorStop(0, brown ? 'rgba(30,14,4,.55)' : 'rgba(0,0,0,.5)'); g.addColorStop(0.7, brown ? 'rgba(30,14,4,.22)' : 'rgba(0,0,0,.2)'); g.addColorStop(1, 'rgba(0,0,0,0)')
        x.fillStyle = g; x.fillRect(cx - rad, cy - rad, rad * 2, rad * 2)
      }
      for (let i = 0; i < 14; i++) { x.fillStyle = 'rgba(5,2,0,.85)'; x.beginPath(); x.arc(r() * 512, r() * 512, 1.5 + r() * 2.5, 0, 7); x.fill() }
      for (let i = 0; i < 40; i++) { x.fillStyle = `rgba(190,180,160,${0.1 + r() * 0.15})`; x.fillRect(r() * 512, r() * 512, 2 + r() * 4, 1 + r() * 2) } // gum / litter
    }, 11, true),
    tile: mk(128, 128, (x, r) => {
      x.fillStyle = '#9b958a'; x.fillRect(0, 0, 128, 128)
      x.fillStyle = '#1d1c29'; x.fillRect(0, 0, 64, 64); x.fillRect(64, 64, 64, 64)
      for (let i = 0; i < 320; i++) { x.fillStyle = `rgba(0,0,0,${r() * 0.12})`; x.fillRect(r() * 128, r() * 128, 2 + r() * 3, 2) }
      for (let i = 0; i < 6; i++) { const cx = r() * 128, cy = r() * 128, rad = 10 + r() * 22, g = x.createRadialGradient(cx, cy, 0, cx, cy, rad); g.addColorStop(0, 'rgba(20,10,0,.35)'); g.addColorStop(1, 'rgba(0,0,0,0)'); x.fillStyle = g; x.fillRect(cx - rad, cy - rad, rad * 2, rad * 2) }
      x.strokeStyle = 'rgba(0,0,0,.5)'; x.lineWidth = 2; x.strokeRect(0, 0, 128, 128); x.beginPath(); x.moveTo(0, 64); x.lineTo(128, 64); x.moveTo(64, 0); x.lineTo(64, 128); x.stroke()
    }, 12, true),
    wall: mk(256, 512, (x, r) => {
      const g = x.createLinearGradient(0, 0, 0, 512); g.addColorStop(0, '#4a3d70'); g.addColorStop(1, '#2f2650')
      x.fillStyle = g; x.fillRect(0, 0, 256, 512)
      x.fillStyle = '#1f1738'; x.fillRect(0, 384, 256, 128)
      x.strokeStyle = 'rgba(255,255,255,.08)'; x.lineWidth = 2
      for (let i = 0; i < 3; i++) x.strokeRect(10 + i * 85, 400, 70, 96)
      x.fillStyle = '#8c7fb0'; x.fillRect(0, 376, 256, 9)
      x.fillStyle = 'rgba(0,0,0,.35)'; x.fillRect(0, 385, 256, 3)
      // grime: drips, water stains, smoke staining toward the ceiling, scuffs near the floor
      for (let i = 0; i < 22; i++) { const sx = r() * 256, len = 60 + r() * 260, sg = x.createLinearGradient(0, 0, 0, len); sg.addColorStop(0, 'rgba(0,0,0,0)'); sg.addColorStop(0.4, 'rgba(10,6,0,.22)'); sg.addColorStop(1, 'rgba(0,0,0,0)'); x.save(); x.translate(sx, r() * 200); x.fillStyle = sg; x.fillRect(0, 0, 2 + r() * 5, len); x.restore() }
      for (let i = 0; i < 9; i++) { const cx = r() * 256, cy = r() * 380, rad = 20 + r() * 50, gg = x.createRadialGradient(cx, cy, 0, cx, cy, rad); gg.addColorStop(0, 'rgba(40,24,6,.32)'); gg.addColorStop(1, 'rgba(0,0,0,0)'); x.fillStyle = gg; x.fillRect(cx - rad, cy - rad, rad * 2, rad * 2) }
      const top = x.createLinearGradient(0, 0, 0, 90); top.addColorStop(0, 'rgba(0,0,0,.45)'); top.addColorStop(1, 'rgba(0,0,0,0)'); x.fillStyle = top; x.fillRect(0, 0, 256, 90)
      for (let i = 0; i < 80; i++) { x.fillStyle = `rgba(0,0,0,${0.1 + r() * 0.2})`; x.fillRect(r() * 256, 390 + r() * 120, 3 + r() * 14, 1 + r() * 2) }
    }, 22, true),
    wood: mk(256, 256, (x, r) => {
      x.fillStyle = '#4a2c18'; x.fillRect(0, 0, 256, 256)
      for (let i = 0; i < 90; i++) { const y0 = r() * 256; x.strokeStyle = r() < 0.5 ? `rgba(20,8,2,${0.15 + r() * 0.25})` : `rgba(150,90,50,${0.08 + r() * 0.12})`; x.lineWidth = 1 + r() * 2; x.beginPath(); x.moveTo(0, y0); for (let xx = 0; xx <= 256; xx += 32) x.lineTo(xx, y0 + Math.sin(xx * 0.03 + i) * 3); x.stroke() }
    }, 33, true),
    radial: mk(128, 128, (x) => {
      const g = x.createRadialGradient(64, 64, 0, 64, 64, 64); g.addColorStop(0, 'rgba(255,255,255,1)'); g.addColorStop(0.5, 'rgba(255,255,255,.35)'); g.addColorStop(1, 'rgba(255,255,255,0)')
      x.fillStyle = g; x.fillRect(0, 0, 128, 128)
    }, 55),
    chevron: mk(64, 64, (x) => {
      x.clearRect(0, 0, 64, 64); x.fillStyle = '#fff'
      x.beginPath(); x.moveTo(12, 8); x.lineTo(30, 8); x.lineTo(52, 32); x.lineTo(30, 56); x.lineTo(12, 56); x.lineTo(34, 32); x.closePath(); x.fill()
    }, 56),
  })
}
