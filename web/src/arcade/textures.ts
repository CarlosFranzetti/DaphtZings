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

let _tex: Record<'wood' | 'radial' | 'chevron', THREE.CanvasTexture> | null = null
export function textures() {
  return (_tex ??= {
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
