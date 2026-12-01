import { useEffect, useMemo, useRef } from 'react'
import { useFrame, useThree } from '@react-three/fiber'
import * as THREE from 'three'
import { rng } from '../lib/art'
import { LOOKS, armRects, buildNpcAtlas, cellUv, legRects, shoeRect, RG, type Look, type NpcAtlas, type Rect } from './npcArt'
import { textures } from './textures'
import { BOOTH, patronPos, player, route, type World } from './world'

/**
 * Six individual patrons in ONE draw call: each person is ten rigid parts (torso, head, 2x upper arm, 2x forearm, 2x thigh, 2x calf)
 * merged into a single dynamic geometry whose vertices are re-posed on the CPU every frame (about 6k vertices: trivial).
 * Clothing, skin and faces come from the procedural NPC atlas (npcArt.ts), so every person is textured differently.
 */
type PartId = 'torso' | 'head' | 'armUL' | 'armUR' | 'armLL' | 'armLR' | 'legUL' | 'legUR' | 'legLL' | 'legLR'
const PARTS: PartId[] = ['torso', 'head', 'armUL', 'armUR', 'armLL', 'armLR', 'legUL', 'legUR', 'legLL', 'legLR']
interface Part { id: PartId; pos: number[]; nor: number[]; count: number; rest: Float32Array; restN: Float32Array; ranges: { first: number; n: number }[] }
interface Rig { parts: Record<PartId, Part>; pivot: Record<'torso' | 'head' | 'shL' | 'shR' | 'elL' | 'elR' | 'hipL' | 'hipR' | 'knL' | 'knR', THREE.Vector3>; sy: number }

const PIV = { torso: [0, 0.9, 0], head: [0, 1.5, 0], shL: [0.25, 1.43, 0], shR: [-0.25, 1.43, 0], elL: [0.25, 1.13, 0], elR: [-0.25, 1.13, 0], hipL: [0.1, 0.9, 0], hipR: [-0.1, 0.9, 0], knL: [0.1, 0.48, 0], knR: [-0.1, 0.48, 0] } as const
const _t = new THREE.Matrix4(), _r = new THREE.Matrix4(), _e = new THREE.Euler(0, 0, 0, 'YXZ'), _s = new THREE.Matrix4()

interface Prim { g: THREE.BufferGeometry; t?: [number, number, number]; r?: [number, number, number]; s?: [number, number, number]; pre?: number; uv: Rect }

function buildRig(i: number, L: Look, atlas: NpcAtlas): { rig: Rig; verts: number; idx: number[]; uv: number[] } {
  const sx = L.build, sy = L.h / 1.75, sz = L.build * 0.96
  const S = new THREE.Matrix4().makeScale(sx, sy, sz)
  const parts = {} as Record<PartId, Part>
  PARTS.forEach((id) => { parts[id] = { id, pos: [], nor: [], count: 0, rest: new Float32Array(0), restN: new Float32Array(0), ranges: [] } })
  const idx: number[] = [], uvs: number[] = []
  let vtotal = 0
  const order: { id: PartId; first: number; n: number }[] = []
  const add = (id: PartId, p: Prim) => {
    const g = p.g
    if (p.pre) g.rotateY(p.pre)
    const M = new THREE.Matrix4()
    _r.makeRotationFromEuler(_e.set(...(p.r ?? [0, 0, 0])))
    M.multiplyMatrices(S, _t.makeTranslation(...(p.t ?? [0, 0, 0]))).multiply(_r).multiply(_s.makeScale(...(p.s ?? [1, 1, 1])))
    g.applyMatrix4(M)
    const pa = g.attributes.position, na = g.attributes.normal, ua = g.attributes.uv, uv = cellUv(atlas, i, p.uv), ix = g.index!
    const part = parts[id], base = vtotal
    for (let k = 0; k < pa.count; k++) {
      part.pos.push(pa.getX(k), pa.getY(k), pa.getZ(k)); part.nor.push(na.getX(k), na.getY(k), na.getZ(k))
      uvs.push(uv[0] + ua.getX(k) * (uv[2] - uv[0]), uv[1] + ua.getY(k) * (uv[3] - uv[1]))
    }
    for (let k = 0; k < ix.count; k++) idx.push(base + ix.getX(k))
    order.push({ id, first: base, n: pa.count }); vtotal += pa.count
    g.dispose()
  }
  const C = (rt: number, rb: number, h: number, seg = 10, hs = 1, open = false) => new THREE.CylinderGeometry(rt, rb, h, seg, hs, open)
  const Sp = (r: number, w = 10, h = 8, ps = 0, pl = Math.PI * 2, ts = 0, tl = Math.PI) => new THREE.SphereGeometry(r, w, h, ps, pl, ts, tl)
  const Bx = (w: number, h: number, d: number) => new THREE.BoxGeometry(w, h, d)
  const hand = RG.hand
  // torso + neck + carried things
  add('torso', { g: C(0.215, 0.175, 0.6, 18, 2), pre: Math.PI, t: [0, 1.16, 0], s: [1.08, 1, 0.72], uv: RG.torso })
  add('torso', { g: C(0.045, 0.05, 0.12, 8), t: [0, 1.5, 0], uv: hand })
  if (L.accessories.includes('backpack')) add('torso', { g: Bx(0.3, 0.38, 0.14), t: [0, 1.2, -0.2], uv: RG.pack }), add('torso', { g: Bx(0.03, 0.34, 0.02), t: [0.11, 1.22, 0.13], uv: RG.black }), add('torso', { g: Bx(0.03, 0.34, 0.02), t: [-0.11, 1.22, 0.13], uv: RG.black })
  if (L.accessories.includes('chain')) add('torso', { g: new THREE.TorusGeometry(0.1, 0.01, 6, 18), r: [Math.PI / 2, 0, 0], t: [0, 1.43, 0.025], s: [1.05, 0.8, 1], uv: RG.gold })
  if (L.accessories.includes('bag')) add('torso', { g: Bx(0.2, 0.16, 0.08), t: [-0.27, 0.93, 0.03], uv: RG.pack }), add('torso', { g: Bx(0.025, 0.72, 0.02), t: [0, 1.17, 0.125], r: [0, 0, -0.8], uv: RG.black })
  // head, face parts, hair, headwear
  add('head', { g: Sp(0.115, 18, 14), pre: -Math.PI / 2, t: [0, 1.62, 0], s: [0.95, 1.12, 1.0], uv: RG.head })
  add('head', { g: Bx(0.028, 0.04, 0.035), t: [0, 1.603, 0.118], uv: hand })
  for (const k of [-1, 1]) add('head', { g: Sp(0.028, 6, 5), t: [k * 0.112, 1.62, 0], s: [0.6, 1, 1], uv: hand })
  const hw = L.headwear
  if (L.hairStyle !== 'bald') {
    const back = (r: number, sy2: number, y: number) => add('head', { g: Sp(r, 14, 8, Math.PI / 2 + 0.85, Math.PI * 2 - 1.7, 0.25, 1.85), t: [0, y, -0.006], s: [0.97, sy2, 1.0], uv: RG.hair })
    const cap = (r: number, sy2: number, y: number) => add('head', { g: Sp(r, 16, 8, 0, Math.PI * 2, 0, 1.3), t: [0, y, -0.004], s: [0.98, sy2, 1.03], uv: RG.hair })
    if (hw === 'none') cap(0.123, 1.0, 1.652)
    back(0.121, 1.0, 1.652)
    if (hw === 'none') {
      if (L.hairStyle === 'slick') add('head', { g: Bx(0.11, 0.05, 0.1), t: [0, 1.745, 0.05], r: [-0.25, 0, 0], uv: RG.hair })
      if (L.hairStyle === 'bun') add('head', { g: Sp(0.05, 8, 6), t: [0, 1.775, -0.07], uv: RG.hair })
      if (L.hairStyle === 'shag') { cap(0.134, 1.05, 1.656); for (const k of [-1, 1]) add('head', { g: Bx(0.03, 0.1, 0.1), t: [k * 0.118, 1.6, 0.0], uv: RG.hair }) }
    }
    if (L.hairStyle === 'long') { add('head', { g: Bx(0.23, 0.34, 0.06), t: [0, 1.51, -0.098], uv: RG.hair }); for (const k of [-1, 1]) add('head', { g: Bx(0.03, 0.22, 0.09), t: [k * 0.117, 1.55, -0.02], uv: RG.hair }) }
  }
  if (hw === 'cap') { add('head', { g: Sp(0.127, 16, 8, 0, Math.PI * 2, 0, 1.45), t: [0, 1.652, -0.002], s: [1.0, 0.92, 1.04], uv: RG.hat }); add('head', { g: Bx(0.14, 0.012, 0.11), t: [0, 1.672, 0.15], r: [0.14, 0, 0], uv: RG.hat }) }
  if (hw === 'beanie') { add('head', { g: Sp(0.13, 14, 8, 0, Math.PI * 2, 0, 1.7), t: [0, 1.645, -0.003], s: [1.0, 0.95, 1.03], uv: RG.hat }); add('head', { g: C(0.132, 0.132, 0.035, 16, 1, true), t: [0, 1.622, -0.002], s: [1, 1, 1.03], uv: RG.hat }) }
  if (hw === 'bucket') { add('head', { g: C(0.1, 0.122, 0.1, 16), t: [0, 1.7, -0.002], uv: RG.hat }); add('head', { g: C(0.185, 0.185, 0.012, 22), t: [0, 1.655, 0.005], r: [0.06, 0, 0], uv: RG.hat }) }
  if (L.accessories.includes('glasses')) {
    const tall = L.style === 'neon' ? 0.05 : 0.032
    add('head', { g: Bx(L.style === 'neon' ? 0.225 : 0.205, tall, 0.02), t: [0, 1.628, 0.118], uv: RG.black })
    for (const k of [-1, 1]) add('head', { g: Bx(0.012, 0.012, 0.11), t: [k * 0.105, 1.628, 0.06], uv: RG.black })
  }
  if (L.accessories.includes('headphones')) {
    add('head', { g: new THREE.TorusGeometry(0.128, 0.011, 6, 20, Math.PI), t: [0, 1.625, 0], s: [1, 1.06, 0.96], uv: RG.black })
    for (const k of [-1, 1]) add('head', { g: C(0.04, 0.04, 0.026, 10), r: [0, 0, Math.PI / 2], t: [k * 0.128, 1.625, 0], uv: RG.black })
  }
  // arms
  for (const side of [1, -1] as const) {
    const [up, lo] = armRects(side), sfx = side > 0 ? 'L' : 'R', x = 0.25 * side
    add(`armU${sfx}` as PartId, { g: C(0.056, 0.048, 0.3, 10), pre: Math.PI, t: [x, 1.28, 0], uv: up })
    add(`armU${sfx}` as PartId, { g: Sp(0.062, 8, 6), t: [x, 1.425, 0], uv: up })
    add(`armL${sfx}` as PartId, { g: C(0.047, 0.04, 0.29, 10), pre: Math.PI, t: [x, 0.985, 0], uv: lo })
    add(`armL${sfx}` as PartId, { g: Sp(0.04, 8, 6), t: [x, 0.81, 0], s: [0.85, 1.15, 1], uv: hand })
    const [tu, tl] = legRects(side)
    add(`legU${sfx}` as PartId, { g: C(0.088, 0.068, 0.42, 10), pre: Math.PI, t: [0.1 * side, 0.69, 0], uv: tu })
    add(`legL${sfx}` as PartId, { g: C(0.066, 0.052, 0.4, 10), pre: Math.PI, t: [0.1 * side, 0.28, 0], uv: tl })
    add(`legL${sfx}` as PartId, { g: Bx(0.095, 0.07, 0.24), t: [0.1 * side, 0.035, 0.045], uv: shoeRect(side) })
  }
  // finalize parts: contiguous vertex ranges are already in `order`; gather rest arrays in the global order they were pushed
  const rig: Rig = { parts, pivot: {} as Rig['pivot'], sy }
  for (const k of Object.keys(PIV) as (keyof typeof PIV)[]) { const p = PIV[k]; rig.pivot[k] = new THREE.Vector3(p[0] * sx, p[1] * sy, p[2] * sz) }
  // order of vertices in the global buffer is by add() call, not grouped by part: remember ranges per part
  const ranges = new Map<PartId, { first: number; n: number }[]>()
  order.forEach((o) => { if (!ranges.has(o.id)) ranges.set(o.id, []); ranges.get(o.id)!.push({ first: o.first, n: o.n }) })
  PARTS.forEach((id) => { const p = parts[id]; p.rest = Float32Array.from(p.pos); p.restN = Float32Array.from(p.nor); p.count = p.pos.length / 3; p.ranges = ranges.get(id) ?? [] })
  return { rig, verts: vtotal, idx, uv: uvs }
}

type Role = 'player' | 'walker'
interface Person {
  look: Look; rig: Rig; vbase: number; x: number; z: number; yaw: number; speed: number; path: number[]; pi: number
  state: 'walk' | 'stand' | 'play'; wait: number; node: number; stand: [number, number, number] | null; phase: number; amp: number; pw: number; role: Role; ph: number; look_y: number
}

export function Patrons({ world, low }: { world: World; low: boolean }) {
  const T = textures()
  const { camera } = useThree()
  const meshRef = useRef<THREE.Mesh>(null)
  const shadowRef = useRef<THREE.InstancedMesh>(null)
  const rnd = useMemo(() => rng(31), [])

  const built = useMemo(() => {
    const atlas = buildNpcAtlas(LOOKS, low)
    const rigs = LOOKS.map((L, i) => buildRig(i, L, atlas))
    let total = 0; const bases: number[] = []
    rigs.forEach((r) => { bases.push(total); total += r.verts })
    const pos = new Float32Array(total * 3), nor = new Float32Array(total * 3), uv = new Float32Array(total * 2), index: number[] = []
    rigs.forEach((r, i) => { uv.set(r.uv, bases[i] * 2); for (const v of r.idx) index.push(v + bases[i]) })
    const geo = new THREE.BufferGeometry()
    const pa = new THREE.BufferAttribute(pos, 3), na = new THREE.BufferAttribute(nor, 3)
    pa.setUsage(THREE.DynamicDrawUsage); na.setUsage(THREE.DynamicDrawUsage)
    geo.setAttribute('position', pa); geo.setAttribute('normal', na); geo.setAttribute('uv', new THREE.BufferAttribute(uv, 2)); geo.setIndex(index)
    geo.boundingSphere = new THREE.Sphere(new THREE.Vector3(), 1e5)
    const mat = new THREE.MeshStandardMaterial({ map: atlas.map, emissiveMap: atlas.emissive, emissive: new THREE.Color('#ffffff'), emissiveIntensity: 1.5, roughness: 0.78, metalness: 0, envMapIntensity: 0.8 })
    const shMat = new THREE.MeshBasicMaterial({ map: T.radial, color: '#000', transparent: true, depthWrite: false, opacity: 0.6, polygonOffset: true, polygonOffsetFactor: -1 })
    const shGeo = new THREE.PlaneGeometry(1, 1)
    return { atlas, rigs, bases, geo, mat, shMat, shGeo }
  }, [low, T])
  useEffect(() => () => { built.geo.dispose(); built.mat.dispose(); built.shMat.dispose(); built.shGeo.dispose(); built.atlas.map.dispose(); built.atlas.emissive.dispose() }, [built])

  const people = useMemo(() => {
    const r = rng(2024)
    const list: Person[] = LOOKS.map((L, i) => {
      const node = Math.floor(r() * world.graph.nodes.length), nd = world.graph.nodes[node]
      return { look: L, rig: built.rigs[i].rig, vbase: built.bases[i], x: nd.x + (r() - 0.5), z: nd.z + (r() - 0.5), yaw: r() * 6.28, speed: L.speed, path: [], pi: 0, state: 'stand', wait: 0, node, stand: null, phase: r() * 6.28, amp: 0, pw: 0, role: L.role, ph: r() * 6.28, look_y: 0 }
    })
    return list
  }, [world, built])
  useEffect(() => { patronPos.arr = new Float32Array(people.length * 2) }, [people])
  useEffect(() => { if (window.location.search.includes('debug')) (window as unknown as Record<string, unknown>).__arcadeDebug = { people, player, world } }, [people, world])

  const assign = (p: Person, dest: number, stand: [number, number, number], off: number) => {
    const ids = route(world.graph, p.node, dest)
    p.path = []
    for (const id of ids) p.path.push(world.graph.nodes[id].x, world.graph.nodes[id].z)
    p.path.push(stand[0] + Math.cos(stand[2]) * off, stand[1] - Math.sin(stand[2]) * off)
    p.pi = 0; p.stand = stand; p.node = dest; p.state = 'walk'
  }
  const pickTarget = (p: Person) => {
    let dest: number, stand: [number, number, number]
    if (p.role === 'walker' && rnd() < 0.12) { dest = world.boothNode; stand = [BOOTH.x + (rnd() - 0.5) * 2.5, 3.1, Math.PI] }
    else { const s = world.slots[Math.floor(rnd() * world.slots.length)]; dest = s.node; stand = s.stand }
    assign(p, dest, stand, p.role === 'walker' ? (rnd() < 0.5 ? 0.5 : -0.5) : 0.08)
  }
  useEffect(() => {
    people.forEach((p) => {
      if (p.role === 'player') { // start already at a machine, playing
        const s = world.slots[Math.floor(rnd() * world.slots.length)]
        p.x = s.stand[0]; p.z = s.stand[1]; p.yaw = s.stand[2]; p.node = s.node; p.stand = s.stand; p.state = 'play'; p.wait = 40 + rnd() * 60; p.pw = 1
      } else pickTarget(p)
    })
  }, [people]) // eslint-disable-line react-hooks/exhaustive-deps

  const pv = (out: THREE.Matrix4, parent: THREE.Matrix4, p: THREE.Vector3, rx: number, ry: number, rz: number) =>
    out.copy(parent).multiply(_t.makeTranslation(p.x, p.y, p.z)).multiply(_r.makeRotationFromEuler(_e.set(rx, ry, rz))).multiply(_s.makeTranslation(-p.x, -p.y, -p.z))
  const mats = useMemo(() => Array.from({ length: 12 }, () => new THREE.Matrix4()), [])
  const root = useMemo(() => new THREE.Matrix4(), [])

  const posePerson = (p: Person, t: number, posA: Float32Array, norA: Float32Array) => {
    const L = p.look, R = p.rig, A = 0.4 * p.amp * (0.8 + 0.4 * (p.speed - 1)), s = Math.sin(p.phase), c = Math.cos(p.phase), pw = p.pw
    const idle = (1 - p.amp) * (1 - pw)
    const drop = 0.9 * R.sy * (1 - Math.cos(A * Math.abs(s))) * 0.9 // keep the stance foot on the floor
    const bounce = p.amp * L.bounce * 0.018 * (1 + Math.cos(2 * p.phase)) * 0.5
    root.makeRotationY(p.yaw).setPosition(p.x, 0, p.z)
    const hips = mats[0].copy(root).multiply(_t.makeTranslation(L.swagger * 0.022 * p.amp * s, bounce - drop, 0))
    const lean = 0.07 * p.amp + 0.08 * pw, twist = -0.13 * p.amp * s * (1 + L.swagger * 0.4) + Math.sin(t * 2.6 + p.ph) * 0.04 * pw
    const torso = pv(mats[1], hips, R.pivot.torso, lean, twist, L.swagger * 0.05 * p.amp * s + Math.sin(t * 0.7 + p.ph) * 0.012 * idle)
    const look = Math.sin(t * 0.55 + p.ph) * 0.55 * idle + p.look_y
    const head = pv(mats[2], torso, R.pivot.head, -0.1 * pw - lean * 0.6 + Math.sin(t * 0.8 + p.ph) * 0.03 * idle, look - twist * 0.6, 0)
    // arms: opposite swing to the legs; when playing, both hands go to the panel (left on the stick, right mashing buttons)
    const sw = 0.9 * A, bz = 0.045 + 0.09 * pw
    const aL = (sw * s) * (1 - pw) - 0.62 * pw + Math.sin(t * 0.9 + p.ph) * 0.02 * idle, aR = (-sw * s) * (1 - pw) - 0.55 * pw + Math.sin(t * 0.9 + p.ph + 1) * 0.02 * idle
    const eL = -(0.12 + 0.3 * Math.max(0, -s)) * p.amp * (1 - pw) - 0.9 * pw - Math.sin(t * 1.7 + p.ph) * 0.05 * pw
    const eR = -(0.12 + 0.3 * Math.max(0, s)) * p.amp * (1 - pw) - 0.95 * pw - Math.abs(Math.sin(t * 13 + p.ph)) * 0.12 * pw
    const auL = pv(mats[3], torso, R.pivot.shL, aL, 0, bz), auR = pv(mats[4], torso, R.pivot.shR, aR, 0, -bz)
    const alL = pv(mats[5], auL, R.pivot.elL, eL, 0, 0), alR = pv(mats[6], auR, R.pivot.elR, eR, 0, 0)
    const luL = pv(mats[7], hips, R.pivot.hipL, -A * s, 0, 0), luR = pv(mats[8], hips, R.pivot.hipR, A * s, 0, 0)
    const llL = pv(mats[9], luL, R.pivot.knL, 0.95 * p.amp * Math.max(0, c) + 0.04, 0, 0), llR = pv(mats[10], luR, R.pivot.knR, 0.95 * p.amp * Math.max(0, -c) + 0.04, 0, 0)
    const byPart: Record<PartId, THREE.Matrix4> = { torso, head, armUL: auL, armUR: auR, armLL: alL, armLR: alR, legUL: luL, legUR: luR, legLL: llL, legLR: llR }
    for (const id of PARTS) {
      const part = R.parts[id], e = byPart[id].elements
      let k = 0
      for (const rg of part.ranges) {
        let o = (p.vbase + rg.first) * 3
        for (let i = 0; i < rg.n; i++, k += 3, o += 3) {
          const x = part.rest[k], y = part.rest[k + 1], z = part.rest[k + 2], nx = part.restN[k], ny = part.restN[k + 1], nz = part.restN[k + 2]
          posA[o] = e[0] * x + e[4] * y + e[8] * z + e[12]; posA[o + 1] = e[1] * x + e[5] * y + e[9] * z + e[13]; posA[o + 2] = e[2] * x + e[6] * y + e[10] * z + e[14]
          norA[o] = e[0] * nx + e[4] * ny + e[8] * nz; norA[o + 1] = e[1] * nx + e[5] * ny + e[9] * nz; norA[o + 2] = e[2] * nx + e[6] * ny + e[10] * nz
        }
      }
    }
  }

  const sh = useMemo(() => new THREE.Object3D(), [])
  useEffect(() => { void sh }, [sh])
  useFrame(({ clock }, dtRaw) => {
    const dt = Math.min(dtRaw, 1 / 30), cam = camera.position, t = clock.elapsedTime
    const geo = built.geo, posA = geo.attributes.position.array as Float32Array, norA = geo.attributes.normal.array as Float32Array
    for (let i = 0; i < people.length; i++) {
      const p = people[i]
      let moving = false, spd = 0
      if (p.state === 'walk') {
        if (p.pi * 2 >= p.path.length) { p.state = p.role === 'player' ? 'play' : 'stand'; p.wait = p.role === 'player' ? 45 + rnd() * 70 : 3 + rnd() * 6 }
        else {
          const wx = p.path[p.pi * 2], wz = p.path[p.pi * 2 + 1]
          let dx = wx - p.x, dz = wz - p.z
          const d = Math.hypot(dx, dz)
          if (d < 0.25) p.pi++
          else {
            dx /= d; dz /= d
            const px = p.x - cam.x, pz = p.z - cam.z, pd = Math.hypot(px, pz)
            let slow = 1
            if (pd < 2.2) { const w = (2.2 - pd) / 2.2; dx += (px / (pd || 1)) * w * 1.8; dz += (pz / (pd || 1)) * w * 1.8; slow = 0.55 + pd / 5 }
            for (let j = 0; j < people.length; j++) { if (j === i) continue; const q = people[j], ox = p.x - q.x, oz = p.z - q.z, od = Math.hypot(ox, oz); if (od < 0.9 && od > 0) { dx += (ox / od) * 0.6; dz += (oz / od) * 0.6 } }
            const hl = Math.hypot(dx, dz) || 1; dx /= hl; dz /= hl
            let dy = Math.atan2(dx, dz) - p.yaw; dy = Math.atan2(Math.sin(dy), Math.cos(dy))
            p.yaw += dy * Math.min(1, dt * 6)
            spd = p.speed * slow
            p.x += dx * spd * dt; p.z += dz * spd * dt
            moving = true; p.phase += (dt * spd * Math.PI * 2) / 1.45 // one full stride cycle (two steps) per 1.45 m
          }
        }
      } else {
        p.wait -= dt
        if (p.stand) { let dy = p.stand[2] - p.yaw; dy = Math.atan2(Math.sin(dy), Math.cos(dy)); p.yaw += dy * Math.min(1, dt * 5) }
        if (p.wait <= 0) pickTarget(p)
      }
      p.amp += ((moving ? Math.min(1, spd / 1.1) : 0) - p.amp) * (1 - Math.exp(-9 * dt))
      p.pw += ((p.state === 'play' ? 1 : 0) - p.pw) * (1 - Math.exp(-5 * dt))
      posePerson(p, t, posA, norA)
      patronPos.arr[i * 2] = p.x; patronPos.arr[i * 2 + 1] = p.z
      sh.position.set(p.x, 0.008, p.z); sh.rotation.set(-Math.PI / 2, 0, 0); sh.scale.set(0.95 * p.look.build, 0.95 * p.look.build, 1); sh.updateMatrix(); shadowRef.current!.setMatrixAt(i, sh.matrix)
    }
    geo.attributes.position.needsUpdate = true; geo.attributes.normal.needsUpdate = true
    shadowRef.current!.instanceMatrix.needsUpdate = true
  })

  return (
    <>
      <mesh ref={meshRef} geometry={built.geo} material={built.mat} frustumCulled={false} />
      <instancedMesh ref={shadowRef} args={[built.shGeo, built.shMat, people.length]} frustumCulled={false} renderOrder={1} />
    </>
  )
}
