import { Suspense, useEffect, useLayoutEffect, useMemo, useRef, useState } from 'react'
import { Canvas, useFrame, useThree } from '@react-three/fiber'
import { AdaptiveDpr, PerformanceMonitor } from '@react-three/drei'
import * as THREE from 'three'
import { mergeGeometries } from 'three/examples/jsm/utils/BufferGeometryUtils.js'
import { useNavigate } from 'react-router-dom'
import { useCatalog } from '../lib/data'
import { defaultOrder, shortTitle } from '../lib/catalog'
import { CATEGORIES, categoryLabel } from '../lib/categories'
import { drawMarquee, hash, rng } from '../lib/art'
import type { Category, Game } from '../lib/types'
import { ErrorBox, Loading } from '../components/Status'

// ---------------------------------------------------------------- constants
const CONC = 3 // concourse half width (6 m wide)
const AW = 2.9 // aisle half width between wall faces (clear width ~3.5-3.8 m after cabinets)
const AISLE_PITCH = 6.1
const LOBBY = 7
const CEIL = 4.2
const NEAR_TEX = 14
const PICK_DIST = 3.8
const FOG = '#1c1236'
const PITCH = -0.07 // fixed look pitch (about -4 deg)
const MAX_PER_AISLE = 24

// ---------------------------------------------------------------- types
interface Spec { style: 'classic' | 'deluxe' | 'cabaret'; w: number; h: number; d: number; sw: number; sh: number; screenY: number; panelY: number }
interface Slot { game: Game; pos: THREE.Vector3; rotY: number; color: string; spec: Spec; aisle: number; node: number; stand: [number, number, number] }
interface Aisle { id: number; cat: Category; label: string; side: -1 | 1; zc: number; len: number; count: number; color: string; node0: number; nodeN: number }
interface Graph { nodes: { x: number; z: number }[]; adj: number[][] }
interface World {
  slots: Slot[]; aisles: Aisle[]; graph: Graph; halfW: number; L: number
  boothNode: number; conNodes: number[]; walkable: (x: number, z: number) => boolean
}

const BOOTH = { x: -8, z: 1.4, w: 4.4, d: 1 }

// shared mutable state for minimap/HUD (updated per frame)
const player = { x: 0, z: 1.2, yaw: Math.PI }
const patronPos = { arr: new Float32Array(0) }
const fx = { buzz: 1 }

// ---------------------------------------------------------------- layout
function makeSpec(id: string): Spec {
  const r = rng(hash(id + '#cab'))
  const k = r()
  const style = k < 0.55 ? 'classic' : k < 0.8 ? 'deluxe' : 'cabaret'
  let w = 0.62 + r() * 0.28, h = 1.65 + r() * 0.45, d = 0.7 + r() * 0.25
  let ss = 1
  if (style === 'deluxe') { w = Math.max(w, 0.8); d = Math.min(0.95, d + 0.1); ss = 1.25 }
  if (style === 'cabaret') { h = 1.3 + r() * 0.2; ss = 0.95 }
  const sw = Math.min(w - 0.08, 0.55 * ss), sh = sw * 0.76
  const top = h - 0.22 - 0.04
  return { style, w, h, d, sw, sh, screenY: top - sh / 2, panelY: Math.min(1.1, Math.max(0.62, top - sh - 0.1)) }
}

function buildWorld(games: Game[]): World {
  const ordered = defaultOrder(games, CATEGORIES.map((c) => c.id))
  const groups: { cat: Category; label: string; color: string; games: Game[] }[] = []
  for (const c of CATEGORIES) {
    const list = ordered.filter((g) => g.category === c.id)
    if (!list.length) continue
    if (list.length > MAX_PER_AISLE) {
      const half = Math.ceil(list.length / 2)
      groups.push({ cat: c.id, label: c.label + ' I', color: c.color, games: list.slice(0, half) })
      groups.push({ cat: c.id, label: c.label + ' II', color: c.color, games: list.slice(half) })
    } else groups.push({ cat: c.id, label: c.label, color: c.color, games: list })
  }
  const nodes: { x: number; z: number }[] = []
  const adj: number[][] = []
  const addNode = (x: number, z: number) => { nodes.push({ x, z }); adj.push([]); return nodes.length - 1 }
  const link = (a: number, b: number) => { adj[a].push(b); adj[b].push(a) }

  const rows = Math.ceil(groups.length / 2)
  const zcOf = (k: number) => LOBBY + AW + k * AISLE_PITCH
  const L = zcOf(rows - 1) + AW + 1.2
  const startN = addNode(0, 3)
  const boothNode = addNode(BOOTH.x, 3.6)
  link(startN, boothNode)
  const conNodes: number[] = []
  let prev = startN
  for (let k = 0; k < rows; k++) { const n = addNode(0, zcOf(k)); link(prev, n); conNodes.push(n); prev = n }
  link(prev, addNode(0, L - 2))

  const slots: Slot[] = []
  const aisles: Aisle[] = []
  let maxLen = 0
  groups.forEach((gr, idx) => {
    const side: -1 | 1 = idx % 2 === 0 ? -1 : 1
    const k = Math.floor(idx / 2)
    const zc = zcOf(k)
    const r = rng(hash('aisle-' + gr.label))
    const cum = [0.6, 0.6]
    const made: Slot[] = []
    gr.games.forEach((g, n) => {
      const wall = n % 2 // 0 north wall (faces +z), 1 south wall (faces -z)
      const spec = makeSpec(g.id)
      const pitch = 1.6 + r() * r() * 2.4 + (r() < 0.12 ? 0.6 : 0)
      const off = r() * 0.18
      const yaw = ((r() - 0.5) * 8 * Math.PI) / 180
      const x = side * (CONC + 0.5 + cum[wall])
      const z = wall === 0 ? zc - AW + spec.d / 2 + off + 0.04 : zc + AW - spec.d / 2 - off - 0.04
      const rotY = (wall === 0 ? 0 : Math.PI) + yaw
      const fx_ = Math.sin(rotY), fz_ = Math.cos(rotY)
      const sd = spec.d / 2 + 0.6
      made.push({ game: g, pos: new THREE.Vector3(x, 0, z), rotY, color: gr.color, spec, aisle: idx, node: -1,
        stand: [x + fx_ * sd, z + fz_ * sd, Math.atan2(-fx_, -fz_)] })
      cum[wall] += pitch
    })
    const len = Math.max(cum[0], cum[1]) + 0.8
    maxLen = Math.max(maxLen, len)
    // aisle centre-line nodes
    const first = nodes.length
    let prevN = conNodes[k]
    for (let xx = CONC + 0.8; xx < CONC + len - 1; xx += 2.4) { const n = addNode(side * xx, zc); link(prevN, n); prevN = n }
    made.forEach((s) => {
      let best = first, bd = 1e9
      for (let n = first; n < nodes.length; n++) { const d = Math.abs(nodes[n].x - s.pos.x); if (d < bd) { bd = d; best = n } }
      s.node = best
    })
    slots.push(...made)
    aisles.push({ id: idx, cat: gr.cat, label: gr.label, side, zc, len, count: gr.games.length, color: gr.color, node0: first, nodeN: nodes.length })
  })
  const halfW = CONC + maxLen + 1.5

  const walkable = (x: number, z: number) => {
    if (z < 0.4 || z > L - 0.45) return false
    if (x > BOOTH.x - BOOTH.w / 2 - 0.4 && x < BOOTH.x + BOOTH.w / 2 + 0.4 && z < BOOTH.z + BOOTH.d / 2 + 0.55) return false
    if (z < LOBBY - 0.3) return Math.abs(x) < halfW - 0.6
    const ax = Math.abs(x)
    if (ax < CONC) return true
    const sd = Math.sign(x)
    const a = aisles.find((q) => q.side === sd && Math.abs(z - q.zc) < AW - 0.25)
    if (!a || ax > CONC + a.len - 0.4) return false
    if (ax < CONC + 0.6) return true
    return Math.abs(z - a.zc) < AW - 1.3
  }
  return { slots, aisles, graph: { nodes, adj }, halfW, L, boothNode, conNodes, walkable }
}

function route(g: Graph, from: number, to: number): number[] {
  const prev = new Map<number, number>([[from, -1]])
  const q = [from]
  while (q.length) {
    const c = q.shift()!
    if (c === to) break
    for (const n of g.adj[c]) if (!prev.has(n)) { prev.set(n, c); q.push(n) }
  }
  const out: number[] = []
  let c: number | undefined = to
  while (c !== undefined && c !== -1) { out.unshift(c); c = prev.get(c) }
  return out
}

// ---------------------------------------------------------------- procedural textures (generated once)
const mk = (w: number, h: number, draw: (x: CanvasRenderingContext2D, r: () => number) => void, seed: number, repeat = false) => {
  const c = document.createElement('canvas'); c.width = w; c.height = h
  draw(c.getContext('2d')!, rng(seed))
  const t = new THREE.CanvasTexture(c); t.colorSpace = THREE.SRGBColorSpace; t.anisotropy = 4
  if (repeat) t.wrapS = t.wrapT = THREE.RepeatWrapping
  return t
}
const NEON = ['#22d3ee', '#d946ef', '#facc15', '#4ade80', '#fb7185', '#60a5fa']
let _tex: Record<string, THREE.CanvasTexture> | null = null
function textures() {
  return (_tex ??= {
    carpet: mk(512, 512, (x, r) => {
      const bg = x.createLinearGradient(0, 0, 512, 512); bg.addColorStop(0, '#070b24'); bg.addColorStop(1, '#13093a')
      x.fillStyle = bg; x.fillRect(0, 0, 512, 512)
      for (let i = 0; i < 90; i++) { // stars
        const sx = r() * 512, sy = r() * 512, s = 1 + r() * 3
        x.fillStyle = `rgba(255,255,255,${0.35 + r() * 0.5})`; x.fillRect(sx - s / 2, sy - 0.5, s, 1); x.fillRect(sx - 0.5, sy - s / 2, 1, s)
      }
      x.lineWidth = 3; x.lineCap = 'round'
      for (let i = 0; i < 12; i++) { // neon squiggles
        x.strokeStyle = NEON[i % NEON.length]; x.globalAlpha = 0.75
        x.beginPath(); let px = r() * 512, py = r() * 512; x.moveTo(px, py)
        for (let j = 0; j < 4; j++) { const nx = px + (r() - 0.5) * 120, ny = py + (r() - 0.5) * 120; x.quadraticCurveTo(px + (r() - 0.5) * 90, py + (r() - 0.5) * 90, nx, ny); px = nx; py = ny }
        x.stroke()
      }
      x.globalAlpha = 1
      for (let i = 0; i < 7; i++) { // planets
        const cx = r() * 512, cy = r() * 512, rad = 9 + r() * 14, col = NEON[Math.floor(r() * NEON.length)]
        const g = x.createRadialGradient(cx - rad * 0.3, cy - rad * 0.3, 1, cx, cy, rad)
        g.addColorStop(0, '#fff'); g.addColorStop(0.3, col); g.addColorStop(1, '#0a0a20')
        x.fillStyle = g; x.beginPath(); x.arc(cx, cy, rad, 0, 7); x.fill()
        if (i % 2 === 0) { x.strokeStyle = col; x.lineWidth = 2; x.beginPath(); x.ellipse(cx, cy, rad * 1.8, rad * 0.5, -0.4, 0, 7); x.stroke() }
      }
      for (let i = 0; i < 70; i++) { x.save(); x.translate(r() * 512, r() * 512); x.rotate(r() * 6); x.fillStyle = NEON[Math.floor(r() * NEON.length)]; x.globalAlpha = 0.8; x.fillRect(0, 0, 6, 2); x.restore() }
      x.globalAlpha = 1
      for (let i = 0; i < 6; i++) { // faint wear
        const cx = r() * 512, cy = r() * 512, rad = 20 + r() * 40, g = x.createRadialGradient(cx, cy, 0, cx, cy, rad)
        g.addColorStop(0, 'rgba(0,0,0,.18)'); g.addColorStop(1, 'rgba(0,0,0,0)'); x.fillStyle = g; x.fillRect(cx - rad, cy - rad, rad * 2, rad * 2)
      }
    }, 11, true),
    tile: mk(128, 128, (x, r) => {
      x.fillStyle = '#d6cfc0'; x.fillRect(0, 0, 128, 128)
      x.fillStyle = '#2b2a3c'; x.fillRect(0, 0, 64, 64); x.fillRect(64, 64, 64, 64)
      for (let i = 0; i < 260; i++) { x.fillStyle = `rgba(0,0,0,${r() * 0.05})`; x.fillRect(r() * 128, r() * 128, 2, 2) }
      x.strokeStyle = 'rgba(0,0,0,.35)'; x.lineWidth = 2; x.strokeRect(0, 0, 128, 128); x.strokeRect(64, 0, 0, 128); x.beginPath(); x.moveTo(0, 64); x.lineTo(128, 64); x.moveTo(64, 0); x.lineTo(64, 128); x.stroke()
    }, 12, true),
    wall: mk(256, 512, (x, r) => {
      const g = x.createLinearGradient(0, 0, 0, 512); g.addColorStop(0, '#5a4a86'); g.addColorStop(1, '#43366a')
      x.fillStyle = g; x.fillRect(0, 0, 256, 512)
      x.fillStyle = '#2e2350'; x.fillRect(0, 384, 256, 128) // wainscot (0..~1.05 m)
      x.strokeStyle = 'rgba(255,255,255,.12)'; x.lineWidth = 2
      for (let i = 0; i < 3; i++) x.strokeRect(10 + i * 85, 400, 70, 96)
      x.fillStyle = '#b9a8e0'; x.fillRect(0, 376, 256, 9) // dado rail
      x.fillStyle = 'rgba(0,0,0,.25)'; x.fillRect(0, 385, 256, 3)
      for (let i = 0; i < 14; i++) { const sx = r() * 256, len = 60 + r() * 200, sg = x.createLinearGradient(0, 0, 0, len); sg.addColorStop(0, 'rgba(0,0,0,0)'); sg.addColorStop(0.4, 'rgba(0,0,0,.07)'); sg.addColorStop(1, 'rgba(0,0,0,0)'); x.save(); x.translate(sx, r() * 150); x.fillStyle = sg; x.fillRect(0, 0, 2 + r() * 3, len); x.restore() }
    }, 22, true),
    wood: mk(256, 256, (x, r) => {
      x.fillStyle = '#4a2c18'; x.fillRect(0, 0, 256, 256)
      for (let i = 0; i < 90; i++) {
        const y0 = r() * 256; x.strokeStyle = r() < 0.5 ? `rgba(20,8,2,${0.15 + r() * 0.25})` : `rgba(150,90,50,${0.08 + r() * 0.12})`; x.lineWidth = 1 + r() * 2
        x.beginPath(); x.moveTo(0, y0); for (let xx = 0; xx <= 256; xx += 32) x.lineTo(xx, y0 + Math.sin(xx * 0.03 + i) * 3); x.stroke()
      }
      for (let i = 0; i < 2; i++) { x.strokeStyle = 'rgba(20,8,2,.35)'; x.lineWidth = 1.5; x.beginPath(); x.ellipse(r() * 256, r() * 256, 10, 5, 0, 0, 7); x.stroke() }
      for (let i = 0; i < 12; i++) { x.strokeStyle = 'rgba(255,255,255,.07)'; x.lineWidth = 1; const a = r() * 256, b = r() * 256; x.beginPath(); x.moveTo(a, b); x.lineTo(a + (r() - 0.5) * 50, b + (r() - 0.5) * 20); x.stroke() }
    }, 33, true),
    metal: mk(128, 128, (x, r) => {
      x.fillStyle = '#9ea4ae'; x.fillRect(0, 0, 128, 128)
      for (let i = 0; i < 160; i++) { x.fillStyle = r() < 0.5 ? `rgba(255,255,255,${r() * 0.18})` : `rgba(0,0,0,${r() * 0.15})`; x.fillRect(0, r() * 128, 128, 1) }
    }, 34, true),
    smudge: mk(128, 128, (x, r) => {
      for (let i = 0; i < 7; i++) { const cx = r() * 128, cy = r() * 128, rr = 6 + r() * 14, g = x.createRadialGradient(cx, cy, 0, cx, cy, rr); g.addColorStop(0, 'rgba(255,255,255,.16)'); g.addColorStop(1, 'rgba(255,255,255,0)'); x.fillStyle = g; x.fillRect(cx - rr, cy - rr, rr * 2, rr * 2) }
    }, 44),
    scan: mk(8, 64, (x) => {
      for (let y = 0; y < 64; y += 4) { x.fillStyle = 'rgba(0,0,0,.4)'; x.fillRect(0, y + 2, 8, 2) }
      const g = x.createLinearGradient(0, 0, 0, 64); g.addColorStop(0, 'rgba(255,255,255,0)'); g.addColorStop(0.5, 'rgba(255,255,255,.06)'); g.addColorStop(1, 'rgba(255,255,255,0)')
      x.fillStyle = g; x.fillRect(0, 0, 8, 64)
    }, 45, true),
    radial: mk(128, 128, (x) => {
      const g = x.createRadialGradient(64, 64, 0, 64, 64, 64)
      g.addColorStop(0, 'rgba(255,255,255,1)'); g.addColorStop(0.5, 'rgba(255,255,255,.35)'); g.addColorStop(1, 'rgba(255,255,255,0)')
      x.fillStyle = g; x.fillRect(0, 0, 128, 128)
    }, 55),
  })
}

// per-game lazy textures
const marqueeMat = new Map<string, THREE.MeshBasicMaterial>()
const screenMat = new Map<string, THREE.MeshBasicMaterial>()
function gameMaterial(cache: Map<string, THREE.MeshBasicMaterial>, g: Game, w: number, h: number) {
  let m = cache.get(g.id)
  if (!m) {
    const c = document.createElement('canvas'); c.width = w; c.height = h
    drawMarquee(c.getContext('2d')!, w, h, g)
    const t = new THREE.CanvasTexture(c); t.colorSpace = THREE.SRGBColorSpace; t.anisotropy = 4
    m = new THREE.MeshBasicMaterial({ map: t, toneMapped: false }); cache.set(g.id, m)
  }
  return m
}

// ---------------------------------------------------------------- room
function wallPlane(w: number, h: number, pos: [number, number, number], rotY: number) {
  const g = new THREE.PlaneGeometry(w, h)
  const uv = g.attributes.uv
  for (let i = 0; i < uv.count; i++) uv.setXY(i, (uv.getX(i) * w) / 5, uv.getY(i) * (h / CEIL))
  g.rotateY(rotY); g.translate(...pos)
  return g
}

function Room({ world }: { world: World }) {
  const T = textures()
  const { halfW, L, aisles } = world
  const { walls, floorCarpet, floorTile } = useMemo(() => {
    const parts: THREE.BufferGeometry[] = []
    const H = CEIL, mid = H / 2
    // lobby + entrance + concourse far end
    parts.push(wallPlane(halfW * 2, H, [0, mid, 0], 0))
    parts.push(wallPlane(LOBBY, H, [-halfW, mid, LOBBY / 2], Math.PI / 2), wallPlane(LOBBY, H, [halfW, mid, LOBBY / 2], -Math.PI / 2))
    parts.push(wallPlane(CONC * 2, H, [0, mid, L], Math.PI))
    for (const sd of [-1, 1]) parts.push(wallPlane(halfW - CONC, H, [sd * (CONC + halfW) / 2, mid, LOBBY], Math.PI)) // lobby back wall (seen from the lobby)
    for (const a of aisles) {
      const x0 = CONC, x1 = CONC + a.len, cx = a.side * (x0 + x1) / 2, len = x1 - x0
      parts.push(wallPlane(len, H, [cx, mid, a.zc - AW], 0)) // north wall, faces +z
      parts.push(wallPlane(len, H, [cx, mid, a.zc + AW], Math.PI)) // south wall, faces -z
      parts.push(wallPlane(AW * 2, H, [a.side * x1, mid, a.zc], a.side > 0 ? -Math.PI / 2 : Math.PI / 2)) // end wall
      // back of the partitions (seen from lobby/behind) is not reachable; skip
    }
    // wall behind the first aisle row, lobby side (closing the lobby from aisles)
    const w = mergeGeometries(parts.map((p) => p.clone()))!
    const fc = T.carpet.clone(); fc.needsUpdate = true; fc.repeat.set((halfW * 2) / 4, L / 4)
    const ft = T.tile.clone(); ft.needsUpdate = true; ft.repeat.set(CONC * 2, L)
    return { walls: w, floorCarpet: fc, floorTile: ft }
  }, [halfW, L, aisles, T])
  useEffect(() => () => { walls.dispose(); floorCarpet.dispose(); floorTile.dispose() }, [walls, floorCarpet, floorTile])
  return (
    <group>
      <mesh geometry={walls}><meshLambertMaterial map={T.wall} /></mesh>
      <mesh rotation-x={-Math.PI / 2} position={[0, 0, L / 2]}><planeGeometry args={[halfW * 2, L]} /><meshLambertMaterial map={floorCarpet} /></mesh>
      <mesh rotation-x={-Math.PI / 2} position={[0, 0.004, L / 2]}><planeGeometry args={[CONC * 2, L]} /><meshLambertMaterial map={floorTile} /></mesh>
      <mesh rotation-x={Math.PI / 2} position={[0, CEIL, L / 2]}><planeGeometry args={[halfW * 2, L]} /><meshBasicMaterial color="#120c24" /></mesh>
    </group>
  )
}

// ceiling fluorescent tubes (shared flicker material)
function Tubes({ world }: { world: World }) {
  const ref = useRef<THREE.InstancedMesh>(null)
  const mat = useMemo(() => new THREE.MeshBasicMaterial({ color: '#fff4dc', toneMapped: false }), [])
  const geo = useMemo(() => new THREE.BoxGeometry(1, 0.06, 0.12), [])
  const list = useMemo(() => {
    const out: { p: [number, number]; s: number; rot: number }[] = []
    for (let z = 3; z < world.L - 1; z += 6) out.push({ p: [0, z], s: 0.9, rot: Math.PI / 2 })
    for (const a of world.aisles) for (let x = CONC + 2; x < CONC + a.len - 1; x += 4.5) out.push({ p: [a.side * x, a.zc], s: 1, rot: 0 })
    return out
  }, [world])
  useLayoutEffect(() => {
    const o = new THREE.Object3D()
    list.forEach((t, i) => { o.position.set(t.p[0], CEIL - 0.08, t.p[1]); o.rotation.set(0, t.rot, 0); o.scale.set(2.4 * t.s, 1, 1); o.updateMatrix(); ref.current!.setMatrixAt(i, o.matrix) })
    ref.current!.instanceMatrix.needsUpdate = true
  }, [list])
  useFrame(({ clock }) => {
    const t = clock.elapsedTime
    const dip = Math.sin(t * 2.3) * Math.sin(t * 41.7) > 0.96 ? 0.55 : 1
    fx.buzz = (0.95 + 0.05 * Math.sin(t * 61) * Math.sin(t * 5.1)) * dip
    mat.color.setScalar(fx.buzz).multiply(new THREE.Color('#fff4dc'))
  })
  useEffect(() => () => { mat.dispose(); geo.dispose() }, [mat, geo])
  return <instancedMesh ref={ref} args={[geo, mat, list.length]} frustumCulled={false} />
}

// hanging category signs above the concourse, facing the entrance (and the far end)
function AisleSigns({ world }: { world: World }) {
  const T = textures()
  const items = useMemo(() => world.aisles.map((a) => {
    const tex = mk(512, 128, (x) => {
      x.fillStyle = '#0a0814'; x.fillRect(0, 0, 512, 128)
      x.shadowColor = a.color; x.shadowBlur = 22; x.fillStyle = '#fff'
      x.font = '900 52px Rubik, Exo 2, sans-serif'; x.textAlign = 'center'; x.textBaseline = 'middle'
      x.fillText(a.label.toUpperCase(), 256, 50)
      x.shadowBlur = 0; x.font = '800 26px Exo 2, sans-serif'; x.fillStyle = a.color
      x.fillText(`${a.side < 0 ? '◀  ' : ''}${a.count} games${a.side > 0 ? '  ▶' : ''}`, 256, 100)
    }, a.id + 1)
    const neon = new THREE.MeshBasicMaterial({ color: a.color, toneMapped: false })
    return { a, tex, neon }
  }), [world])
  useEffect(() => () => items.forEach((i) => { i.tex.dispose(); i.neon.dispose() }), [items])
  const glow = useMemo(() => new THREE.MeshBasicMaterial({ map: T.radial, transparent: true, depthWrite: false, blending: THREE.AdditiveBlending, opacity: 0.55, color: '#fff' }), [T])
  useFrame(({ clock }) => {
    const t = clock.elapsedTime
    items.forEach((it, i) => {
      const dip = Math.sin(t * 1.7 + i * 3) * Math.sin(t * 33 + i) > 0.94 ? 0.4 : 1
      it.neon.color.set(it.a.color).multiplyScalar((0.85 + 0.15 * Math.sin(t * 8 + i)) * dip)
    })
  })
  return (
    <>
      {items.map(({ a, tex, neon }) => {
        const x = a.side * 1.65
        return (
          <group key={a.id} position={[x, 3.15, a.zc]}>
            {[0, Math.PI].map((ry) => (
              <group key={ry} rotation-y={ry}>
                <mesh position={[0, 0, -0.03]} rotation-y={Math.PI}><planeGeometry args={[3.0, 0.75]} /><meshBasicMaterial map={tex} toneMapped={false} side={THREE.FrontSide} /></mesh>
              </group>
            ))}
            {[[0, 0.4, 3.1, 0.05], [0, -0.4, 3.1, 0.05]].map(([ox, oy, w, h], i) => <mesh key={i} position={[ox, oy, 0]} material={neon}><boxGeometry args={[w, h, 0.07]} /></mesh>)}
            {[-1.5, 1.5].map((ox) => <mesh key={ox} position={[ox, 0.4, 0]} material={neon}><boxGeometry args={[0.05, 0.8, 0.07]} /></mesh>)}
            {[-1.2, 1.2].map((ox) => <mesh key={ox} position={[ox, (CEIL - 3.15) / 2 + 0.4, 0]}><cylinderGeometry args={[0.01, 0.01, CEIL - 3.15 - 0.4, 4]} /><meshBasicMaterial color="#222" /></mesh>)}
            <mesh position={[0, 0, 0.3]} material={glow} rotation-y={Math.PI}><planeGeometry args={[4.6, 2.2]} /></mesh>
          </group>
        )
      })}
      {world.aisles.map((a) => ( // glowing threshold strip on the floor at each aisle mouth
        <mesh key={'t' + a.id} position={[a.side * (CONC + 0.1), 0.012, a.zc]} rotation-x={-Math.PI / 2}><planeGeometry args={[0.18, AW * 2 - 0.4]} /><meshBasicMaterial color={a.color} toneMapped={false} /></mesh>
      ))}
    </>
  )
}

// ---------------------------------------------------------------- landmarks
function Booth({ world }: { world: World }) {
  const T = textures()
  const prizes = useRef<THREE.InstancedMesh>(null)
  const pgeo = useMemo(() => new THREE.BoxGeometry(1, 1, 1), [])
  const pmat = useMemo(() => new THREE.MeshLambertMaterial({ color: '#fff' }), [])
  const sign = useMemo(() => mk(512, 128, (x) => {
    x.fillStyle = '#0a0814'; x.fillRect(0, 0, 512, 128); x.shadowColor = '#facc15'; x.shadowBlur = 20; x.fillStyle = '#fff'
    x.font = '900 50px Rubik, Exo 2, sans-serif'; x.textAlign = 'center'; x.textBaseline = 'middle'; x.fillText('PRIZES · CHANGE', 256, 56)
    x.shadowBlur = 0; x.fillStyle = '#facc15'; x.font = '800 24px Exo 2, sans-serif'; x.fillText('TOKENS · TICKETS · FUN', 256, 102)
  }, 99), [])
  const rings = useMemo(() => ['#22d3ee', '#d946ef', '#facc15'].map((c) => new THREE.MeshBasicMaterial({ color: c, toneMapped: false })), [])
  useLayoutEffect(() => {
    const r = rng(5), o = new THREE.Object3D(), m = prizes.current!
    for (let i = 0; i < 30; i++) {
      const row = Math.floor(i / 10), col = i % 10
      o.position.set(BOOTH.x - BOOTH.w / 2 + 0.4 + col * 0.4, 0.95 + row * 0.55, 0.45)
      o.rotation.set(0, (r() - 0.5) * 0.6, 0); o.scale.set(0.25 + r() * 0.12, 0.25 + r() * 0.2, 0.25); o.updateMatrix()
      m.setMatrixAt(i, o.matrix); m.setColorAt(i, new THREE.Color(NEON[i % NEON.length]).multiplyScalar(0.9))
    }
    m.instanceMatrix.needsUpdate = true; m.instanceColor!.needsUpdate = true
  }, [])
  useEffect(() => () => { pgeo.dispose(); pmat.dispose(); sign.dispose(); rings.forEach((m) => m.dispose()) }, [pgeo, pmat, sign, rings])
  return (
    <group>
      <mesh position={[BOOTH.x, 0.55, BOOTH.z]}><boxGeometry args={[BOOTH.w, 1.1, BOOTH.d]} /><meshStandardMaterial map={T.wood} roughness={0.7} /></mesh>
      <mesh position={[BOOTH.x, 1.12, BOOTH.z]}><boxGeometry args={[BOOTH.w + 0.1, 0.06, BOOTH.d + 0.1]} /><meshStandardMaterial map={T.metal} roughness={0.4} metalness={0.3} /></mesh>
      <mesh position={[BOOTH.x, 1.4, BOOTH.z]}><boxGeometry args={[BOOTH.w - 0.2, 0.5, BOOTH.d - 0.2]} /><meshBasicMaterial color="#9fe8ff" transparent opacity={0.16} depthWrite={false} /></mesh>
      <mesh position={[BOOTH.x, 1.3, 0.2]}><boxGeometry args={[BOOTH.w + 0.4, 2.8, 0.2]} /><meshLambertMaterial map={T.wood} /></mesh>
      <instancedMesh ref={prizes} args={[pgeo, pmat, 30]} frustumCulled={false} />
      <mesh position={[BOOTH.x, 3.0, 0.4]} rotation-y={0}><planeGeometry args={[3.6, 0.9]} /><meshBasicMaterial map={sign} toneMapped={false} /></mesh>
      {/* far-end laserdisc ring landmark */}
      <group position={[0, 2.4, world.L - 0.15]} rotation-y={Math.PI}>
        {[1.7, 1.25, 0.8].map((r, i) => <mesh key={i} material={rings[i]}><torusGeometry args={[r, 0.05, 6, 48]} /></mesh>)}
        <mesh><circleGeometry args={[0.18, 16]} /><meshBasicMaterial color="#fff" /></mesh>
      </group>
    </group>
  )
}

// ---------------------------------------------------------------- instancing helper
type Part = { p: [number, number, number]; rx?: number; s?: [number, number, number]; color: THREE.Color }

function Inst({ geometry, material, slots, parts, order }: { geometry: THREE.BufferGeometry; material: THREE.Material; slots: Slot[]; parts: (s: Slot) => Part[]; order?: number }) {
  const ref = useRef<THREE.InstancedMesh>(null)
  const list = useMemo(() => slots.flatMap((s) => parts(s).map((pt) => ({ s, pt }))), [slots, parts])
  useLayoutEffect(() => {
    const m = ref.current
    if (!m) return
    const base = new THREE.Object3D(), loc = new THREE.Object3D()
    list.forEach(({ s, pt }, i) => {
      base.position.copy(s.pos); base.rotation.set(0, s.rotY, 0); base.updateMatrix()
      loc.position.set(...pt.p); loc.rotation.set(pt.rx ?? 0, 0, 0); loc.scale.set(...(pt.s ?? [1, 1, 1])); loc.updateMatrix()
      m.setMatrixAt(i, base.matrix.clone().multiply(loc.matrix)); m.setColorAt(i, pt.color)
    })
    m.instanceMatrix.needsUpdate = true
    if (m.instanceColor) m.instanceColor.needsUpdate = true
    m.computeBoundingSphere()
  }, [list])
  return <instancedMesh ref={ref} key={list.length} args={[geometry, material, list.length]} frustumCulled={false} renderOrder={order ?? 0} />
}

const C = (c: string) => new THREE.Color(c)
const TILT = -0.1745

function Cabinets({ slots, near }: { slots: Slot[]; near: Set<string> }) {
  const T = textures()
  const geo = useMemo(() => ({
    box: new THREE.BoxGeometry(1, 1, 1), plane: new THREE.PlaneGeometry(1, 1),
    stick: new THREE.CylinderGeometry(0.012, 0.012, 0.11, 8), ball: new THREE.SphereGeometry(0.03, 10, 8),
    button: new THREE.CylinderGeometry(0.022, 0.022, 0.015, 10),
  }), [])
  const mat = useMemo(() => {
    const additive = { transparent: true, depthWrite: false, blending: THREE.AdditiveBlending } as const
    return {
      body: new THREE.MeshStandardMaterial({ color: '#fff', map: T.wood, roughness: 0.75, metalness: 0.02 }),
      panel: new THREE.MeshStandardMaterial({ color: '#fff', map: T.metal, roughness: 0.45, metalness: 0.35 }),
      edge: new THREE.MeshBasicMaterial({ color: '#fff', toneMapped: false }),
      chrome: new THREE.MeshStandardMaterial({ color: '#fff', roughness: 0.35, metalness: 0.4 }),
      bezel: new THREE.MeshStandardMaterial({ color: '#08080c', roughness: 0.22, metalness: 0.3 }),
      glow: new THREE.MeshBasicMaterial({ color: '#fff', toneMapped: false }),
      glass: new THREE.MeshBasicMaterial({ map: T.smudge, transparent: true, depthWrite: false }),
      scan: new THREE.MeshBasicMaterial({ map: T.scan, transparent: true, depthWrite: false, opacity: 0.55 }),
      halo: new THREE.MeshBasicMaterial({ map: T.radial, color: '#fff', opacity: 0.55, ...additive }),
      pool: new THREE.MeshBasicMaterial({ map: T.radial, color: '#fff', opacity: 0.55, polygonOffset: true, polygonOffsetFactor: -2, ...additive }),
      shadow: new THREE.MeshBasicMaterial({ map: T.radial, color: '#000', transparent: true, depthWrite: false, opacity: 0.7, polygonOffset: true, polygonOffsetFactor: -1 }),
    }
  }, [T])
  useEffect(() => () => { Object.values(geo).forEach((g) => g.dispose()); Object.values(mat).forEach((m) => m.dispose()) }, [geo, mat])
  useFrame((_, dt) => { T.scan.offset.y -= dt * 0.35 }) // CRT scanline shimmer

  const wood = (s: Slot) => C('#ffffff').lerp(C(s.color), 0.22)
  const P = useMemo(() => ({
    body: (s: Slot): Part[] => [{ p: [0, s.spec.h / 2, 0], s: [s.spec.w, s.spec.h, s.spec.d], color: wood(s) }],
    panel: (s: Slot): Part[] => [{ p: [0, s.spec.panelY, s.spec.d / 2 + 0.12], s: [s.spec.w + 0.02, 0.07, 0.36], color: C('#ffffff') }],
    edge: (s: Slot): Part[] => [-1, 1].map((sd) => ({ p: [sd * s.spec.w / 2, s.spec.h / 2, s.spec.d / 2] as [number, number, number], s: [0.035, s.spec.h, 0.035] as [number, number, number], color: C(s.color) })),
    stick: (s: Slot): Part[] => s.game.controls === 'lightgun' ? [] : [{ p: [-0.14, s.spec.panelY + 0.06, s.spec.d / 2 + 0.12], color: C('#d8dbe8') }],
    ball: (s: Slot): Part[] => s.game.controls === 'lightgun' ? [] : [{ p: [-0.14, s.spec.panelY + 0.13, s.spec.d / 2 + 0.12], color: C('#f43f5e') }],
    gun: (s: Slot): Part[] => s.game.controls === 'lightgun' ? [{ p: [0, s.spec.panelY + 0.08, s.spec.d / 2 + 0.12], s: [0.07, 0.09, 0.2], color: C(s.color) }] : [],
    btn: (s: Slot): Part[] => [0.05, 0.14, 0.23].map((x, i) => ({ p: [x, s.spec.panelY + 0.045, s.spec.d / 2 + 0.12 + (i === 1 ? -0.04 : 0.02)] as [number, number, number], color: C(['#facc15', '#22d3ee', '#f43f5e'][i]) })),
    bezel: (s: Slot): Part[] => [{ p: [0, s.spec.screenY, s.spec.d / 2 + 0.002], rx: TILT, s: [s.spec.sw + 0.07, s.spec.sh + 0.07, 0.02], color: C('#ffffff') }],
    screen: (s: Slot): Part[] => [{ p: [0, s.spec.screenY, s.spec.d / 2 + 0.016], rx: TILT, s: [s.spec.sw, s.spec.sh, 1], color: C(s.color).lerp(C('#ffffff'), 0.25).multiplyScalar(0.75) }],
    scan: (s: Slot): Part[] => [{ p: [0, s.spec.screenY, s.spec.d / 2 + 0.021], rx: TILT, s: [s.spec.sw, s.spec.sh, 1], color: C('#fff') }],
    glass: (s: Slot): Part[] => [{ p: [0, s.spec.screenY, s.spec.d / 2 + 0.024], rx: TILT, s: [s.spec.sw + 0.04, s.spec.sh + 0.04, 1], color: C('#fff') }],
    mq: (s: Slot): Part[] => [{ p: [0, s.spec.h - 0.11, s.spec.d / 2 + 0.005], s: [s.spec.w, 0.22, 1], color: C(s.color).lerp(C('#ffffff'), 0.2) }],
    haloMq: (s: Slot): Part[] => [{ p: [0, s.spec.h - 0.11, s.spec.d / 2 + 0.06], s: [s.spec.w * 2.2, 0.8, 1], color: C(s.color).multiplyScalar(0.7) }],
    haloSc: (s: Slot): Part[] => [{ p: [0, s.spec.screenY, s.spec.d / 2 + 0.07], s: [s.spec.sw * 1.9, s.spec.sh * 1.9, 1], color: C(s.color).multiplyScalar(0.5) }],
    shadow: (s: Slot): Part[] => [{ p: [0, 0.006, 0.1], rx: -Math.PI / 2, s: [s.spec.w + 0.9, s.spec.d + 1.1, 1], color: C('#000') }],
    pool: (s: Slot): Part[] => [{ p: [0, 0.012, s.spec.d / 2 + 0.9], rx: -Math.PI / 2, s: [2.6, 2.4, 1], color: C(s.color).multiplyScalar(0.6) }],
  }), [])

  return (
    <>
      <Inst geometry={geo.plane} material={mat.shadow} slots={slots} parts={P.shadow} order={1} />
      <Inst geometry={geo.plane} material={mat.pool} slots={slots} parts={P.pool} order={2} />
      <Inst geometry={geo.box} material={mat.body} slots={slots} parts={P.body} />
      <Inst geometry={geo.box} material={mat.panel} slots={slots} parts={P.panel} />
      <Inst geometry={geo.box} material={mat.edge} slots={slots} parts={P.edge} />
      <Inst geometry={geo.stick} material={mat.chrome} slots={slots} parts={P.stick} />
      <Inst geometry={geo.ball} material={mat.chrome} slots={slots} parts={P.ball} />
      <Inst geometry={geo.box} material={mat.chrome} slots={slots} parts={P.gun} />
      <Inst geometry={geo.button} material={mat.chrome} slots={slots} parts={P.btn} />
      <Inst geometry={geo.box} material={mat.bezel} slots={slots} parts={P.bezel} />
      <Inst geometry={geo.plane} material={mat.glow} slots={slots} parts={P.mq} />
      <Inst geometry={geo.plane} material={mat.glow} slots={slots} parts={P.screen} />
      <Inst geometry={geo.plane} material={mat.scan} slots={slots} parts={P.scan} order={3} />
      <Inst geometry={geo.plane} material={mat.glass} slots={slots} parts={P.glass} order={3} />
      <Inst geometry={geo.plane} material={mat.halo} slots={slots} parts={P.haloMq} order={4} />
      <Inst geometry={geo.plane} material={mat.halo} slots={slots} parts={P.haloSc} order={4} />
      {slots.filter((s) => near.has(s.game.id)).map((s) => {
        const sp = s.spec
        return (
          <group key={s.game.id} position={s.pos} rotation-y={s.rotY}>
            <mesh geometry={geo.plane} scale={[sp.w, 0.22, 1]} position={[0, sp.h - 0.11, sp.d / 2 + 0.008]} material={gameMaterial(marqueeMat, s.game, Math.round((80 * sp.w) / 0.22), 80)} />
            <mesh geometry={geo.plane} scale={[sp.sw, sp.sh, 1]} position={[0, sp.screenY, sp.d / 2 + 0.019]} rotation-x={TILT} material={gameMaterial(screenMat, s.game, 256, Math.round(256 * 0.76))} />
          </group>
        )
      })}
    </>
  )
}

// ---------------------------------------------------------------- haze + dust
function Atmosphere() {
  const T = textures()
  const { camera } = useThree()
  const smoke = useRef<THREE.Points>(null)
  const dust = useRef<THREE.Points>(null)
  const S = useMemo(() => {
    const r = rng(777), n = 34, pos = new Float32Array(n * 3), vel = new Float32Array(n * 3)
    for (let i = 0; i < n; i++) { pos[i * 3] = (r() - 0.5) * 60; pos[i * 3 + 1] = 2.4 + r() * 1.5; pos[i * 3 + 2] = (r() - 0.5) * 60; vel[i * 3] = (r() - 0.5) * 0.3; vel[i * 3 + 1] = (r() - 0.5) * 0.03; vel[i * 3 + 2] = (r() - 0.5) * 0.3 }
    return { n, pos, vel }
  }, [])
  const D = useMemo(() => {
    const r = rng(888), n = 110, pos = new Float32Array(n * 3), ph = new Float32Array(n)
    for (let i = 0; i < n; i++) { pos[i * 3] = (r() - 0.5) * 24; pos[i * 3 + 1] = 0.3 + r() * 3.4; pos[i * 3 + 2] = (r() - 0.5) * 24; ph[i] = r() * 6.28 }
    return { n, pos, ph }
  }, [])
  useFrame(({ clock }, dt) => {
    const cx = camera.position.x, cz = camera.position.z, t = clock.elapsedTime
    const sp = smoke.current?.geometry.attributes.position as THREE.BufferAttribute | undefined
    if (sp) {
      for (let i = 0; i < S.n; i++) {
        for (let a = 0; a < 3; a++) S.pos[i * 3 + a] += S.vel[i * 3 + a] * dt
        if (S.pos[i * 3 + 1] > 3.9 || S.pos[i * 3 + 1] < 2.3) S.vel[i * 3 + 1] *= -1
        for (const a of [0, 2]) { const c = a === 0 ? cx : cz; if (S.pos[i * 3 + a] - c > 30) S.pos[i * 3 + a] -= 60; else if (S.pos[i * 3 + a] - c < -30) S.pos[i * 3 + a] += 60 }
      }
      sp.needsUpdate = true
    }
    const dp = dust.current?.geometry.attributes.position as THREE.BufferAttribute | undefined
    if (dp) {
      for (let i = 0; i < D.n; i++) {
        D.pos[i * 3] += Math.sin(t * 0.3 + D.ph[i]) * 0.08 * dt; D.pos[i * 3 + 1] += Math.cos(t * 0.2 + D.ph[i]) * 0.05 * dt - 0.015 * dt; D.pos[i * 3 + 2] += Math.cos(t * 0.25 + D.ph[i]) * 0.08 * dt
        if (D.pos[i * 3 + 1] < 0.2) D.pos[i * 3 + 1] = 3.6
        for (const a of [0, 2]) { const c = a === 0 ? cx : cz; if (D.pos[i * 3 + a] - c > 12) D.pos[i * 3 + a] -= 24; else if (D.pos[i * 3 + a] - c < -12) D.pos[i * 3 + a] += 24 }
      }
      dp.needsUpdate = true
    }
  })
  return (
    <>
      <points ref={smoke} frustumCulled={false} renderOrder={6}>
        <bufferGeometry><bufferAttribute attach="attributes-position" args={[S.pos, 3]} /></bufferGeometry>
        <pointsMaterial map={T.radial} color="#b49be6" size={7} sizeAttenuation transparent opacity={0.05} depthWrite={false} />
      </points>
      <points ref={dust} frustumCulled={false} renderOrder={6}>
        <bufferGeometry><bufferAttribute attach="attributes-position" args={[D.pos, 3]} /></bufferGeometry>
        <pointsMaterial map={T.radial} color="#ffe9c0" size={0.1} sizeAttenuation transparent opacity={0.55} depthWrite={false} blending={THREE.AdditiveBlending} />
      </points>
    </>
  )
}

// ---------------------------------------------------------------- real lights (4), fluorescent buzz, following the player
function Lights({ world }: { world: World }) {
  const { camera } = useThree()
  const refs = useRef<(THREE.PointLight | null)[]>([])
  const targets = useRef<THREE.Vector3[]>([])
  const acc = useRef(9)
  const anchors = useMemo(() => {
    const a: { p: THREE.Vector3; c: string }[] = []
    for (let z = 3; z < world.L - 1; z += 7) a.push({ p: new THREE.Vector3(0, 3.5, z), c: '#ffe2b8' })
    for (const q of world.aisles) for (let x = CONC + 2.5; x < CONC + q.len - 1; x += 7) a.push({ p: new THREE.Vector3(q.side * x, 3.5, q.zc), c: q.color })
    return a
  }, [world])
  const cols = useRef<string[]>([])
  useFrame((_, dt) => {
    acc.current += dt
    if (acc.current > 0.35) {
      acc.current = 0
      const near = anchors.map((a) => ({ a, d: a.p.distanceToSquared(camera.position) })).sort((p, q) => p.d - q.d).slice(0, 4)
      targets.current = near.map((n) => n.a.p); cols.current = near.map((n) => n.a.c)
    }
    refs.current.forEach((l, i) => {
      const t = targets.current[i]
      if (!l || !t) return
      if (l.intensity === 0) l.position.copy(t); else l.position.lerp(t, 1 - Math.exp(-2.5 * dt))
      l.color.set(cols.current[i]).lerp(C('#ffe6c4'), 0.5)
      l.intensity = 38 * fx.buzz
    })
  })
  return <>{[0, 1, 2, 3].map((n) => <pointLight key={n} ref={(l) => { refs.current[n] = l }} intensity={0} distance={22} decay={1.6} />)}</>
}

// ---------------------------------------------------------------- patrons
const SHIRTS = ['#e11d48', '#2563eb', '#16a34a', '#f59e0b', '#9333ea', '#0891b2', '#ea580c', '#db2777', '#65a30d', '#f1f5f9']
const SKINS = ['#f2c9a0', '#d9a066', '#a56a3f', '#7a4a2a', '#f7d9bd', '#8d5a3a']
const PANTS = ['#1e293b', '#334155', '#3f3f46', '#1c2a4a', '#4a3728']
interface Patron { x: number; z: number; yaw: number; sc: number; speed: number; path: [number, number][]; state: 'walk' | 'play'; wait: number; node: number; stand: [number, number, number] | null; phase: number; shirt: THREE.Color; skin: THREE.Color; pants: THREE.Color }

function Patrons({ world, count }: { world: World; count: number }) {
  const T = textures()
  const { camera } = useThree()
  const refs = { torso: useRef<THREE.InstancedMesh>(null), head: useRef<THREE.InstancedMesh>(null), arms: useRef<THREE.InstancedMesh>(null), legs: useRef<THREE.InstancedMesh>(null), shadow: useRef<THREE.InstancedMesh>(null) }
  const geo = useMemo(() => ({
    torso: new THREE.CapsuleGeometry(0.18, 0.45, 4, 8), head: new THREE.SphereGeometry(0.12, 10, 8),
    arm: new THREE.CylinderGeometry(0.05, 0.045, 0.6, 8).translate(0, -0.3, 0), leg: new THREE.CylinderGeometry(0.065, 0.055, 0.8, 8).translate(0, -0.4, 0),
    plane: new THREE.PlaneGeometry(1, 1),
  }), [])
  const mat = useMemo(() => ({
    body: new THREE.MeshLambertMaterial({ color: '#fff' }),
    shadow: new THREE.MeshBasicMaterial({ map: T.radial, color: '#000', transparent: true, depthWrite: false, opacity: 0.6, polygonOffset: true, polygonOffsetFactor: -1 }),
  }), [T])
  useEffect(() => () => { Object.values(geo).forEach((g) => g.dispose()); Object.values(mat).forEach((m) => m.dispose()) }, [geo, mat])

  const people = useMemo(() => {
    const r = rng(2024)
    const pick = (a: string[]) => new THREE.Color(a[Math.floor(r() * a.length)])
    const list: Patron[] = []
    for (let i = 0; i < count; i++) {
      const node = Math.floor(r() * world.graph.nodes.length), nd = world.graph.nodes[node]
      list.push({ x: nd.x + (r() - 0.5), z: nd.z + (r() - 0.5), yaw: r() * 6.28, sc: 0.9 + r() * 0.18, speed: 0.95 + r() * 0.4, path: [], state: 'walk', wait: 0, node, stand: null, phase: r() * 6.28, shirt: pick(SHIRTS), skin: pick(SKINS), pants: pick(PANTS) })
    }
    return list
  }, [world, count])
  useEffect(() => { patronPos.arr = new Float32Array(count * 2) }, [count])

  const O = useMemo(() => ({ root: new THREE.Object3D(), part: new THREE.Object3D(), m: new THREE.Matrix4(), rnd: rng(31) }), [])

  useLayoutEffect(() => {
    people.forEach((p, i) => {
      refs.torso.current!.setColorAt(i, p.shirt); refs.head.current!.setColorAt(i, p.skin)
      refs.arms.current!.setColorAt(i * 2, p.shirt); refs.arms.current!.setColorAt(i * 2 + 1, p.shirt)
      refs.legs.current!.setColorAt(i * 2, p.pants); refs.legs.current!.setColorAt(i * 2 + 1, p.pants)
    })
    for (const k of ['torso', 'head', 'arms', 'legs'] as const) refs[k].current!.instanceColor!.needsUpdate = true
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [people])

  const pickTarget = (p: Patron) => {
    const r = O.rnd
    let dest: number, stand: [number, number, number]
    if (r() < 0.12) { dest = world.boothNode; stand = [BOOTH.x, 3.1, Math.PI] }
    else { const s = world.slots[Math.floor(r() * world.slots.length)]; dest = s.node; stand = s.stand }
    const ids = route(world.graph, p.node, dest)
    p.path = ids.map((id) => [world.graph.nodes[id].x, world.graph.nodes[id].z] as [number, number])
    p.path.push([stand[0], stand[1]]); p.stand = stand; p.node = dest; p.state = 'walk'
  }
  useEffect(() => { people.forEach(pickTarget) }, [people]) // eslint-disable-line react-hooks/exhaustive-deps

  useFrame(({ clock }, dtRaw) => {
    const dt = Math.min(dtRaw, 0.05), t = clock.elapsedTime
    const { root, part, m } = O
    const put = (mesh: THREE.InstancedMesh, idx: number, lx: number, ly: number, lz: number, rx: number, sc: number) => {
      part.position.set(lx * sc, ly * sc, lz * sc); part.rotation.set(rx, 0, 0); part.scale.setScalar(sc); part.updateMatrix()
      m.multiplyMatrices(root.matrix, part.matrix); mesh.setMatrixAt(idx, m)
    }
    people.forEach((p, i) => {
      let moving = false
      if (p.state === 'walk') {
        const wp = p.path[0]
        if (!wp) { p.state = 'play'; p.wait = 4 + O.rnd() * 8 }
        else {
          let dx = wp[0] - p.x, dz = wp[1] - p.z
          const d = Math.hypot(dx, dz)
          if (d < 0.25) p.path.shift()
          else {
            dx /= d; dz /= d
            const px = p.x - camera.position.x, pz = p.z - camera.position.z, pd = Math.hypot(px, pz) // avoid the player
            let slow = 1
            if (pd < 1.9) { const w = (1.9 - pd) / 1.9; dx += (px / (pd || 1)) * w * 1.8; dz += (pz / (pd || 1)) * w * 1.8; slow = 0.5 + pd / 4 }
            for (let j = 0; j < people.length; j++) { if (j === i) continue; const q = people[j], ox = p.x - q.x, oz = p.z - q.z, od = Math.hypot(ox, oz); if (od < 0.8 && od > 0) { dx += (ox / od) * 0.6; dz += (oz / od) * 0.6 } }
            const hl = Math.hypot(dx, dz) || 1; dx /= hl; dz /= hl
            let dy = Math.atan2(dx, dz) - p.yaw; dy = Math.atan2(Math.sin(dy), Math.cos(dy))
            p.yaw += dy * Math.min(1, dt * 6)
            p.x += dx * p.speed * slow * dt; p.z += dz * p.speed * slow * dt
            moving = true; p.phase += dt * p.speed * 6
          }
        }
      } else {
        p.wait -= dt
        if (p.stand) { let dy = p.stand[2] - p.yaw; dy = Math.atan2(Math.sin(dy), Math.cos(dy)); p.yaw += dy * Math.min(1, dt * 5) }
        p.phase += dt * 7
        if (p.wait <= 0) pickTarget(p)
      }
      root.position.set(p.x, 0, p.z); root.rotation.set(0, p.yaw, 0); root.updateMatrix()
      const sw = moving ? Math.sin(p.phase) * 0.6 : 0
      const bob = p.state === 'play' ? Math.sin(p.phase) * 0.07 : 0
      put(refs.torso.current!, i, 0, 1.15 + (moving ? Math.abs(Math.sin(p.phase)) * 0.02 : 0), 0, 0, p.sc)
      put(refs.head.current!, i, 0, 1.62, 0, 0, p.sc)
      const armX = p.state === 'play' ? -1.25 + bob : -sw
      put(refs.arms.current!, i * 2, -0.26, 1.42, 0, armX, p.sc); put(refs.arms.current!, i * 2 + 1, 0.26, 1.42, 0, p.state === 'play' ? -1.25 - bob : sw, p.sc)
      put(refs.legs.current!, i * 2, -0.1, 0.8, 0, sw, p.sc); put(refs.legs.current!, i * 2 + 1, 0.1, 0.8, 0, -sw, p.sc)
      part.position.set(0, 0.008, 0); part.rotation.set(-Math.PI / 2, 0, 0); part.scale.set(0.9, 0.9, 1); part.updateMatrix()
      m.multiplyMatrices(root.matrix, part.matrix); refs.shadow.current!.setMatrixAt(i, m)
      patronPos.arr[i * 2] = p.x; patronPos.arr[i * 2 + 1] = p.z
    })
    for (const k of ['torso', 'head', 'arms', 'legs', 'shadow'] as const) refs[k].current!.instanceMatrix.needsUpdate = true
    void t
  })

  return (
    <>
      <instancedMesh ref={refs.torso} args={[geo.torso, mat.body, count]} frustumCulled={false} />
      <instancedMesh ref={refs.head} args={[geo.head, mat.body, count]} frustumCulled={false} />
      <instancedMesh ref={refs.arms} args={[geo.arm, mat.body, count * 2]} frustumCulled={false} />
      <instancedMesh ref={refs.legs} args={[geo.leg, mat.body, count * 2]} frustumCulled={false} />
      <instancedMesh ref={refs.shadow} args={[geo.plane, mat.shadow, count]} frustumCulled={false} renderOrder={1} />
    </>
  )
}

// ---------------------------------------------------------------- walker (yaw only, no pointer lock) + glide
interface NavApi { glideTo: (x: number, z: number, finalYaw?: number | null) => void }

function Walker({ world, navApi, onNear, onNearSet, onOpen }: {
  world: World; navApi: React.MutableRefObject<NavApi | null>
  onNear: (s: Slot | null) => void; onNearSet: (ids: Set<string>) => void; onOpen: (s: Slot) => void
}) {
  const { camera, gl } = useThree()
  const keys = useRef(new Set<string>())
  const vel = useRef({ x: 0, z: 0, yaw: 0 })
  const glide = useRef<{ route: [number, number][]; finalYaw: number | null; v: number } | null>(null)
  const nearest = useRef<Slot | null>(null)
  const tick = useRef(9)
  const lastId = useRef<string | null>(null)
  const lastSet = useRef('')

  useEffect(() => {
    camera.rotation.order = 'YXZ'
    player.x = 0; player.z = 1.2; player.yaw = Math.PI
    camera.position.set(player.x, 1.65, player.z)
    const el = gl.domElement
    const MOVE = new Set(['KeyW', 'KeyA', 'KeyS', 'KeyD', 'KeyQ', 'KeyE', 'ArrowUp', 'ArrowDown', 'ArrowLeft', 'ArrowRight'])
    const dn = (e: KeyboardEvent) => {
      if ((e.target as HTMLElement).closest?.('input,textarea,select')) return
      if (MOVE.has(e.code)) { keys.current.add(e.code); glide.current = null; if (e.code.startsWith('Arrow')) e.preventDefault() }
      else if (e.code === 'ShiftLeft' || e.code === 'ShiftRight') keys.current.add(e.code)
    }
    const up = (e: KeyboardEvent) => { keys.current.delete(e.code) }
    let drag: { x: number; moved: number } | null = null
    const pd = (e: PointerEvent) => { drag = { x: e.clientX, moved: 0 }; el.setPointerCapture?.(e.pointerId) }
    const pm = (e: PointerEvent) => {
      if (!drag) return
      const dx = e.clientX - drag.x; drag.x = e.clientX; drag.moved += Math.abs(dx)
      player.yaw -= dx * 0.0045 // horizontal drag only; pitch is fixed
    }
    const pu = () => { if (drag && drag.moved < 6 && nearest.current) onOpen(nearest.current); drag = null }
    const blur = () => keys.current.clear()
    window.addEventListener('keydown', dn); window.addEventListener('keyup', up); window.addEventListener('blur', blur)
    el.addEventListener('pointerdown', pd); el.addEventListener('pointermove', pm); el.addEventListener('pointerup', pu)
    return () => {
      window.removeEventListener('keydown', dn); window.removeEventListener('keyup', up); window.removeEventListener('blur', blur)
      el.removeEventListener('pointerdown', pd); el.removeEventListener('pointermove', pm); el.removeEventListener('pointerup', pu)
    }
  }, [camera, gl, onOpen])

  useEffect(() => {
    const aisleAt = (x: number, z: number) => world.aisles.filter((a) => a.side === Math.sign(x)).sort((p, q) => Math.abs(p.zc - z) - Math.abs(q.zc - z))[0]
    const toConc = (x: number, z: number): [number, number][] => {
      if (Math.abs(x) < CONC) return []
      if (z < LOBBY) return [[0, z]]
      const a = aisleAt(x, z)
      return a ? [[x, a.zc], [0, a.zc]] : [[0, z]]
    }
    navApi.current = {
      glideTo: (x, z, finalYaw = null) => {
        const sameAisle = Math.abs(player.x) > CONC && Math.abs(x) > CONC && aisleAt(player.x, player.z) === aisleAt(x, z)
        const r: [number, number][] = sameAisle ? [[x, z]] : [...toConc(player.x, player.z), ...toConc(x, z).reverse(), [x, z]]
        glide.current = { route: r, finalYaw, v: 0 }
      },
    }
    return () => { navApi.current = null }
  }, [world, navApi])

  useFrame((_, dtRaw) => {
    const dt = Math.min(dtRaw, 0.05), k = keys.current, v = vel.current, P = player
    const gl_ = glide.current
    if (gl_) {
      const wp = gl_.route[0]
      let desired = gl_.finalYaw
      if (wp) {
        let remain = 0, cx = P.x, cz = P.z
        for (const q of gl_.route) { remain += Math.hypot(q[0] - cx, q[1] - cz); cx = q[0]; cz = q[1] }
        const dx = wp[0] - P.x, dz = wp[1] - P.z, d = Math.hypot(dx, dz)
        gl_.v += (Math.min(11, 2 + remain * 1.1) - gl_.v) * (1 - Math.exp(-5 * dt))
        const step = gl_.v * dt
        if (step >= d) { P.x = wp[0]; P.z = wp[1]; gl_.route.shift() } else { P.x += (dx / d) * step; P.z += (dz / d) * step }
        if (d > 0.5) desired = Math.atan2(-dx, -dz)
        else if (gl_.finalYaw === null) desired = P.yaw
      }
      if (desired !== null) { let dy = desired - P.yaw; dy = Math.atan2(Math.sin(dy), Math.cos(dy)); P.yaw += dy * (1 - Math.exp(-6 * dt)); if (!wp && Math.abs(dy) < 0.02) glide.current = null }
      else if (!wp) glide.current = null
      v.x = v.z = 0
    } else {
      const fwd = (k.has('KeyW') || k.has('ArrowUp') ? 1 : 0) - (k.has('KeyS') || k.has('ArrowDown') ? 1 : 0)
      const str = (k.has('KeyD') ? 1 : 0) - (k.has('KeyA') ? 1 : 0)
      const turn = (k.has('ArrowLeft') || k.has('KeyQ') ? 1 : 0) - (k.has('ArrowRight') || k.has('KeyE') ? 1 : 0)
      const sp = k.has('ShiftLeft') || k.has('ShiftRight') ? 5.5 : 2.8
      const a = 1 - Math.exp(-7 * dt)
      v.x += (str * sp - v.x) * a; v.z += (fwd * sp - v.z) * a; v.yaw += (turn * 1.8 - v.yaw) * a
      P.yaw += v.yaw * dt
      const sy = Math.sin(P.yaw), cy = Math.cos(P.yaw)
      const dx = (-sy * v.z + cy * v.x) * dt, dz = (-cy * v.z - sy * v.x) * dt
      if (world.walkable(P.x + dx, P.z)) P.x += dx
      if (world.walkable(P.x, P.z + dz)) P.z += dz
    }
    const moving = Math.hypot(v.x, v.z) / 3
    camera.position.set(P.x, 1.65 + Math.sin(performance.now() * 0.009) * 0.012 * Math.min(1, moving), P.z)
    camera.rotation.set(PITCH, P.yaw, 0)

    tick.current += dt
    if (tick.current < 0.15) return
    tick.current = 0
    const sy = Math.sin(P.yaw), cy = Math.cos(P.yaw), fx_ = -sy, fz_ = -cy
    let best: Slot | null = null, bd = PICK_DIST
    const near = new Set<string>()
    for (const s of world.slots) {
      const ox = s.pos.x - P.x, oz = s.pos.z - P.z, d = Math.hypot(ox, oz)
      if (d < NEAR_TEX) near.add(s.game.id)
      if (d < bd && (ox * fx_ + oz * fz_) / (d || 1) > 0.4) { bd = d; best = s }
    }
    nearest.current = best
    const sig = [...near].sort().join(',')
    if (sig !== lastSet.current) { lastSet.current = sig; onNearSet(near) }
    if ((best?.game.id ?? null) !== lastId.current) { lastId.current = best?.game.id ?? null; onNear(best) }
  })
  return null
}

// ---------------------------------------------------------------- minimap
function Minimap({ world, navApi }: { world: World; navApi: React.MutableRefObject<NavApi | null> }) {
  const ref = useRef<HTMLCanvasElement>(null)
  const W = 180
  const sc = W / (world.halfW * 2)
  const H = Math.ceil(world.L * sc)
  useEffect(() => {
    const c = ref.current!, x = c.getContext('2d')!
    const px = (wx: number) => (wx + world.halfW) * sc, py = (wz: number) => wz * sc
    const id = setInterval(() => {
      x.clearRect(0, 0, W, H)
      x.fillStyle = 'rgba(8,8,18,.85)'; x.fillRect(0, 0, W, H)
      x.fillStyle = 'rgba(80,70,140,.35)'; x.fillRect(px(-CONC), 0, CONC * 2 * sc, H); x.fillRect(0, 0, W, py(LOBBY))
      for (const a of world.aisles) {
        x.fillStyle = 'rgba(60,55,110,.45)'
        const x0 = a.side > 0 ? px(CONC) : px(-CONC - a.len)
        x.fillRect(x0, py(a.zc - AW), a.len * sc, AW * 2 * sc)
        x.strokeStyle = a.color; x.globalAlpha = 0.5; x.strokeRect(x0, py(a.zc - AW), a.len * sc, AW * 2 * sc); x.globalAlpha = 1
      }
      for (const s of world.slots) { x.fillStyle = s.color; x.fillRect(px(s.pos.x) - 1, py(s.pos.z) - 1, 2.2, 2.2) }
      x.fillStyle = '#facc15'; x.fillRect(px(BOOTH.x - BOOTH.w / 2), py(0.6), BOOTH.w * sc, 3)
      x.fillStyle = '#ffffffaa'; const pp = patronPos.arr
      for (let i = 0; i < pp.length; i += 2) x.fillRect(px(pp[i]) - 1, py(pp[i + 1]) - 1, 2, 2)
      const fxx = -Math.sin(player.yaw), fzz = -Math.cos(player.yaw), ang = Math.atan2(fzz, fxx)
      x.save(); x.translate(px(player.x), py(player.z)); x.rotate(ang)
      x.fillStyle = '#22d3ee'; x.beginPath(); x.moveTo(7, 0); x.lineTo(-4, -4); x.lineTo(-2, 0); x.lineTo(-4, 4); x.closePath(); x.fill(); x.restore()
    }, 60)
    return () => clearInterval(id)
  }, [world, sc, H])
  const click = (e: React.PointerEvent<HTMLCanvasElement>) => {
    const r = e.currentTarget.getBoundingClientRect()
    const wx = ((e.clientX - r.left) / r.width) * W / sc - world.halfW, wz = ((e.clientY - r.top) / r.height) * H / sc
    for (let rad = 0; rad < 6; rad += 0.5) for (let a = 0; a < 12; a++) {
      const tx = wx + Math.cos(a) * rad, tz = wz + Math.sin(a) * rad
      if (world.walkable(tx, tz)) { navApi.current?.glideTo(tx, tz); return }
    }
  }
  return <canvas ref={ref} width={W} height={H} onPointerDown={click} role="img" aria-label="Arcade minimap. Click to walk to a spot." className="pointer-events-auto cursor-pointer rounded-lg border border-white/20 shadow-lg" style={{ width: W, height: H }} />
}

function noiseUrl() {
  const c = document.createElement('canvas'); c.width = c.height = 128
  const x = c.getContext('2d')!, img = x.createImageData(128, 128)
  for (let i = 0; i < img.data.length; i += 4) { const v = Math.random() * 255; img.data[i] = img.data[i + 1] = img.data[i + 2] = v; img.data[i + 3] = 30 }
  x.putImageData(img, 0, 0)
  return c.toDataURL()
}

// ---------------------------------------------------------------- page
export default function Arcade() {
  const { games, loading, error } = useCatalog()
  const nav = useNavigate()
  const world = useMemo(() => (games.length ? buildWorld(games) : null), [games])
  const [near, setNear] = useState<Slot | null>(null)
  const [nearIds, setNearIds] = useState<Set<string>>(new Set())
  const [dpr, setDpr] = useState(1.5)
  const grain = useMemo(noiseUrl, [])
  const nearRef = useRef<Slot | null>(null)
  nearRef.current = near
  const navApi = useRef<NavApi | null>(null)
  const open = useMemo(() => (s: Slot) => nav(`/game/${s.game.id}`), [nav])

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => { if (e.key === 'Enter' && nearRef.current && !(e.target as HTMLElement).closest?.('select,button')) open(nearRef.current) }
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  }, [open])

  if (error) return <ErrorBox message={error} />
  if (loading || !world) return <Loading label="Building arcade" />

  const goto = (v: string) => {
    if (v === 'entrance') navApi.current?.glideTo(0, 1.2, Math.PI)
    else if (v === 'booth') navApi.current?.glideTo(BOOTH.x, 3.4, Math.PI)
    else { const a = world.aisles[Number(v)]; if (a) navApi.current?.glideTo(a.side * (CONC + 2.8), a.zc, a.side > 0 ? -Math.PI / 2 : Math.PI / 2) }
  }

  return (
    <div className="relative h-[calc(100vh-57px)] min-h-[420px] w-full touch-none select-none overflow-hidden bg-black">
      <Canvas dpr={[1, dpr]} frameloop="always" camera={{ fov: 70, near: 0.1, far: 80, position: [0, 1.65, 1.2] }} gl={{ antialias: true, powerPreference: 'high-performance' }}
        aria-label="3D arcade. Drag to turn, W A S D to walk, Q E to turn, Enter to open the nearest game.">
        <PerformanceMonitor onDecline={() => setDpr(1)} onIncline={() => setDpr(1.5)} />
        <AdaptiveDpr pixelated />
        <color attach="background" args={[FOG]} />
        <fogExp2 attach="fog" args={[FOG, 0.026]} />
        <ambientLight intensity={0.35} color="#ffd9b0" />
        <hemisphereLight args={['#a99aff', '#2a1a30', 0.75]} />
        <Suspense fallback={null}>
          <Room world={world} />
          <Tubes world={world} />
          <AisleSigns world={world} />
          <Booth world={world} />
          <Cabinets slots={world.slots} near={nearIds} />
          <Patrons world={world} count={14} />
          <Atmosphere />
          <Lights world={world} />
          <Walker world={world} navApi={navApi} onNear={setNear} onNearSet={setNearIds} onOpen={open} />
        </Suspense>
      </Canvas>

      <div aria-hidden="true" className="pointer-events-none absolute inset-0" style={{ background: 'radial-gradient(ellipse at center, transparent 55%, rgba(0,0,0,.55) 100%)' }} />
      <div aria-hidden="true" className="grain pointer-events-none absolute -inset-16 opacity-30 mix-blend-overlay" style={{ backgroundImage: `url(${grain})` }} />

      <div className="pointer-events-none absolute bottom-3 left-3 flex flex-col items-start gap-2">
        <label className="pointer-events-auto flex items-center gap-2 text-xs text-zinc-200">
          <span className="sr-only sm:not-sr-only">Go to</span>
          <select className="glass rounded-full bg-black/60 px-3 py-1.5 text-xs text-white" value="" onChange={(e) => goto(e.target.value)} aria-label="Go to aisle">
            <option value="" disabled>Go to aisle…</option>
            <option value="entrance">Entrance</option>
            <option value="booth">Prize counter</option>
            {world.aisles.map((a, i) => <option key={a.id} value={i}>{a.label} ({a.count})</option>)}
          </select>
        </label>
        <Minimap world={world} navApi={navApi} />
      </div>

      <div className="pointer-events-none absolute inset-x-0 bottom-3 flex flex-col items-center gap-2 px-4">
        {near && (
          <div className="glass fade-up pointer-events-auto max-w-xs rounded-2xl p-3 text-center" role="status" style={{ borderColor: near.color, boxShadow: `0 0 24px -8px ${near.color}` }}>
            <p className="text-[10px] font-bold uppercase tracking-widest" style={{ color: near.color }}>{categoryLabel(near.game.category)}</p>
            <p className="font-display text-lg leading-tight">{shortTitle(near.game.title)}</p>
            <p className="text-xs text-zinc-400">{[near.game.year, near.game.maker].filter(Boolean).join(' · ')}</p>
            <button className="btn btn-primary mt-2 !px-4 !py-1.5 !text-xs" onClick={() => open(near)}>Open (Enter)</button>
          </div>
        )}
        <p className="hidden text-center text-[11px] text-zinc-300 sm:block">Drag or ← → / Q E to turn · W S to walk · A D to strafe · Shift to run</p>
      </div>
    </div>
  )
}
