import * as THREE from 'three'
import { defaultOrder } from '../lib/catalog'
import { CATEGORIES } from '../lib/categories'
import { hash, rng } from '../lib/art'
import type { Category, Game } from '../lib/types'
import { DIMS, kindOf, PANEL_ITEMS, type CabKind } from './kinds'
import { schemeOf, type Scheme } from './palette'
import { createPlayer } from './movement'

export const CONC = 3 // concourse half width (6 m wide)
export const AW = 3.5 // aisle half width between wall faces
export const WALK_HALF = AW - 1.65 // walkable half width inside an aisle (3.7 m clear)
export const AISLE_PITCH = 7.1
export const LOBBY = 7
export const LOBBY_HALF = 11.5 // the entrance lobby is a closed room 23 m wide, 7 m deep (the concourse opens off its far wall)
export const CEIL = 4.2
export const PICK_DIST = 3.8
export const FOG = '#0b0716'
export const PITCH = -0.07
export const MAX_PER_AISLE = 24
export const BOOTH = { x: -8, z: 1.4, w: 4.4, d: 1 }

export interface Spec { kind: CabKind; w: number; d: number; h: number; s: number }
export interface Slot {
  game: Game; pos: THREE.Vector3; rotY: number; color: string; spec: Spec; aisle: number; node: number
  stand: [number, number, number]; scheme: Scheme; index: number; missing: number; wear: number; wall: number
}
export interface Aisle { id: number; cat: Category; label: string; side: -1 | 1; zc: number; len: number; count: number; color: string; node0: number; nodeN: number }
export interface Graph { nodes: { x: number; z: number }[]; adj: number[][] }
export interface World {
  slots: Slot[]; aisles: Aisle[]; graph: Graph; halfW: number; L: number
  boothNode: number; conNodes: number[]; walkable: (x: number, z: number) => boolean
}

// shared mutable state for minimap/HUD (updated per frame)
export const player = createPlayer(0, 1.2, Math.PI)
export const patronPos = { arr: new Float32Array(0) }
export const fx = { buzz: 1 }

export function buildWorld(games: Game[]): World {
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
  let counter = 0
  groups.forEach((gr, idx) => {
    const side: -1 | 1 = idx % 2 === 0 ? -1 : 1
    const k = Math.floor(idx / 2)
    const zc = zcOf(k)
    const r = rng(hash('aisle-' + gr.label))
    const cum = [0.6, 0.6]
    const made: Slot[] = []
    gr.games.forEach((g, n) => {
      const wall = n % 2 // 0 north wall (faces +z), 1 south wall (faces -z)
      const kind = kindOf(g)
      const s = 0.94 + r() * 0.16 // size variation within a silhouette
      const base = DIMS[kind]
      const spec: Spec = { kind, w: base.w * s, d: base.d * s, h: base.h * s, s }
      const gap = 0.25 + r() * 0.45
      let off = r() * 0.1
      if (kind === 'classic' && r() < 0.13) off += 0.18 + r() * 0.22 // a few pushed out of line
      const yaw = ((3 + r() * 3) * (r() < 0.5 ? -1 : 1) * Math.PI) / 180
      const cx = cum[wall] + spec.w / 2
      const x = side * (CONC + 0.5 + cx)
      const z = wall === 0 ? zc - AW + spec.d / 2 + off + 0.04 : zc + AW - spec.d / 2 - off - 0.04
      const rotY = (wall === 0 ? 0 : Math.PI) + yaw
      const fx_ = Math.sin(rotY), fz_ = Math.cos(rotY)
      const sd = spec.d / 2 + 0.6
      const nb = PANEL_ITEMS[kind].filter((i) => i.t === 'btn').length
      made.push({
        game: g, pos: new THREE.Vector3(x, 0, z), rotY, color: gr.color, spec, aisle: idx, node: -1, wall,
        stand: [x + fx_ * sd, z + fz_ * sd, Math.atan2(-fx_, -fz_)], scheme: schemeOf(g.id, counter), index: counter,
        missing: r() < 0.16 && nb ? PANEL_ITEMS[kind].findIndex((i) => i.t === 'btn') + Math.floor(r() * nb) : -1, wear: r(),
      })
      counter++
      cum[wall] += spec.w + gap
    })
    const len = Math.max(cum[0], cum[1]) + 0.8
    maxLen = Math.max(maxLen, len)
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
    if (z < LOBBY - 0.3) return Math.abs(x) < LOBBY_HALF - 0.6
    const ax = Math.abs(x)
    if (ax < CONC) return true
    const sd = Math.sign(x)
    let a: Aisle | undefined
    for (let i = 0; i < aisles.length; i++) { const q = aisles[i]; if (q.side === sd && Math.abs(z - q.zc) < AW - 0.25) { a = q; break } }
    if (!a || ax > CONC + a.len - 0.4) return false
    if (ax < CONC + 0.6) return true
    return Math.abs(z - a.zc) < WALK_HALF
  }
  return { slots, aisles, graph: { nodes, adj }, halfW, L, boothNode, conNodes, walkable }
}

export function route(g: Graph, from: number, to: number): number[] {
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
