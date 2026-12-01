import { useEffect, useMemo, useRef } from 'react'
import { useFrame, useThree } from '@react-three/fiber'
import * as THREE from 'three'
import { rng } from '../lib/art'
import { loft, headGeo } from './npcGeo'
import { LOOKS, armRects, buildNpcAtlas, cellUv, legRects, shoeRect, RG, type Look, type NpcAtlas, type Rect } from './npcArt'
import { textures } from './textures'
import { PATRON_SPEED, patronSpeed } from './movement'
import { BOOTH, patronPos, player, route, type World } from './world'

/** Nobody comes closer than this to the player (m); walkers also steer around the player, and nobody starts within SPAWN_CLEAR of the spawn point. */
export const PERSONAL = 2.5, SPAWN_CLEAR = 6

/**
 * Six individual patrons in ONE draw call: each person is ten rigid parts (torso, head, 2x upper arm, 2x forearm, 2x thigh, 2x calf)
 * merged into a single dynamic geometry whose vertices are re-posed on the CPU every frame (about 6k vertices: trivial).
 * Clothing, skin and faces come from the procedural NPC atlas (npcArt.ts), so every person is textured differently.
 */
type PartId = 'torso' | 'head' | 'armUL' | 'armUR' | 'armLL' | 'armLR' | 'legUL' | 'legUR' | 'legLL' | 'legLR'
const PARTS: PartId[] = ['torso', 'head', 'armUL', 'armUR', 'armLL', 'armLR', 'legUL', 'legUR', 'legLL', 'legLR']
interface Part { id: PartId; pos: number[]; nor: number[]; count: number; rest: Float32Array; restN: Float32Array; ranges: { first: number; n: number }[] }
interface Rig { parts: Record<PartId, Part>; pivot: Record<'torso' | 'head' | 'shL' | 'shR' | 'elL' | 'elR' | 'hipL' | 'hipR' | 'knL' | 'knR', THREE.Vector3>; sy: number }

const PIV = { torso: [0, 0.9, 0], head: [0, 1.52, 0], shL: [0.235, 1.41, 0], shR: [-0.235, 1.41, 0], elL: [0.235, 1.13, 0], elR: [-0.235, 1.13, 0], hipL: [0.095, 0.92, 0], hipR: [-0.095, 0.92, 0], knL: [0.095, 0.49, 0], knR: [-0.095, 0.49, 0] } as const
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
  const HY = 1.64, HX = 0.088, HH = 0.118, HZ = 0.1 // head centre and half extents (cap/hair sizes below are derived from these)
  // torso: shoulders, chest, waist, hips as one lofted shape, plus a neck
  add('torso', { g: loft([
    { y: 0.82, a: 0.08, b: 0.06 }, { y: 0.86, a: 0.158, b: 0.1 }, { y: 0.95, a: 0.172, b: 0.108 }, { y: 1.04, a: 0.152, b: 0.097 }, { y: 1.14, a: 0.162, b: 0.105 },
    { y: 1.26, a: 0.188, b: 0.118 }, { y: 1.35, a: 0.198, b: 0.115 }, { y: 1.41, a: 0.19, b: 0.1 }, { y: 1.45, a: 0.12, b: 0.075 }, { y: 1.47, a: 0.06, b: 0.055 }, { y: 1.475, a: 0, b: 0 },
  ], 20, 2.5), uv: RG.torso })
  add('torso', { g: loft([{ y: 1.43, a: 0.052, b: 0.056 }, { y: 1.5, a: 0.046, b: 0.05 }, { y: 1.58, a: 0.044, b: 0.048 }, { y: 1.6, a: 0, b: 0 }], 10), uv: hand })
  if (L.accessories.includes('backpack')) add('torso', { g: Bx(0.3, 0.38, 0.14), t: [0, 1.18, -0.19], uv: RG.pack }), add('torso', { g: Bx(0.03, 0.34, 0.02), t: [0.115, 1.2, 0.121], uv: RG.pack }), add('torso', { g: Bx(0.03, 0.34, 0.02), t: [-0.115, 1.2, 0.121], uv: RG.pack })
  if (L.accessories.includes('chain')) add('torso', { g: new THREE.TorusGeometry(0.085, 0.007, 6, 18, Math.PI), r: [0, 0, Math.PI], t: [0, 1.4, 0.118], s: [1, 0.9, 1], uv: RG.gold })
  if (L.accessories.includes('bag')) add('torso', { g: Bx(0.2, 0.16, 0.08), t: [-0.2, 0.9, -0.1], uv: RG.pack }), add('torso', { g: Bx(0.025, 0.72, 0.02), t: [0, 1.15, 0.122], r: [0, 0, -0.8], uv: RG.black })
  // head: jawed ellipsoid, nose, ears, then hair / headwear sized to the skull
  add('head', { g: headGeo(HX, HH, HZ), t: [0, HY, 0], uv: RG.head })
  add('head', { g: Sp(0.016, 8, 6), t: [0, HY - 0.012, 0.093], s: [0.85, 1.4, 1.2], uv: hand })
  for (const k of [-1, 1]) add('head', { g: Sp(0.026, 8, 6), t: [k * (HX + 0.001), HY - 0.005, -0.006], s: [0.4, 1, 0.8], uv: hand })
  const hw = L.headwear, hv = L.hairStyle === 'shag' ? 0.024 : 0.011
  if (L.hairStyle !== 'bald') {
    const dome = (m: number, tl: number) => add('head', { g: Sp(1, 18, 10, 0, Math.PI * 2, 0, tl), t: [0, HY + 0.002, -0.003], s: [HX + m, HH + m, HZ + m], uv: RG.hair })
    const back = (m: number) => add('head', { g: Sp(1, 18, 10, Math.PI / 2 + 0.85, Math.PI * 2 - 1.7, 0.22, 1.7), t: [0, HY + 0.002, -0.004], s: [HX + m, HH + m, HZ + m], uv: RG.hair })
    if (hw === 'none') dome(hv, 1.2)
    back(hv)
    if (hw === 'none') {
      if (L.hairStyle === 'slick') add('head', { g: Sp(1, 12, 8), t: [0, HY + 0.1, 0.045], s: [0.082, 0.05, 0.085], r: [-0.3, 0, 0], uv: RG.hair })
      if (L.hairStyle === 'bun') add('head', { g: Sp(0.05, 10, 8), t: [0, HY + 0.12, -0.075], uv: RG.hair })
      if (L.hairStyle === 'shag') for (const k of [-1, 1]) add('head', { g: Sp(1, 10, 8), t: [k * (HX + 0.008), HY - 0.03, 0.0], s: [0.022, 0.07, 0.08], uv: RG.hair })
    }
    if (L.hairStyle === 'long') add('head', { g: loft([{ y: 1.4, a: 0.07, b: 0.03, cz: -0.095 }, { y: 1.5, a: 0.11, b: 0.045, cz: -0.095 }, { y: 1.6, a: 0.115, b: 0.06, cz: -0.075 }, { y: 1.7, a: 0.105, b: 0.07, cz: -0.05 }], 14), uv: RG.hair })
  }
  if (hw === 'cap') {
    add('head', { g: Sp(1, 18, 10, 0, Math.PI * 2, 0, 1.3), t: [0, HY + 0.006, -0.004], s: [HX + 0.017, HH + 0.017, HZ + 0.02], uv: RG.hat })
    add('head', { g: new THREE.CircleGeometry(1, 14, 0, Math.PI).rotateX(Math.PI / 2), t: [0, HY + 0.04, 0.085], r: [0.28, 0, 0], s: [0.096, 1, 0.1], uv: RG.hat })
  }
  if (hw === 'beanie') {
    add('head', { g: Sp(1, 18, 10, 0, Math.PI * 2, 0, 1.75), t: [0, HY + 0.004, -0.003], s: [HX + 0.016, HH + 0.022, HZ + 0.02], uv: RG.hat })
    add('head', { g: C(1, 1, 0.04, 18, 1, true), t: [0, HY - 0.018, -0.003], s: [HX + 0.021, 1, HZ + 0.025], uv: RG.hat })
  }
  if (hw === 'bucket') {
    add('head', { g: C(0.096, 0.104, 0.09, 18), t: [0, HY + 0.085, -0.002], uv: RG.hat })
    add('head', { g: C(0.104, 0.136, 0.034, 20, 1, true), t: [0, HY + 0.036, 0.004], r: [0.05, 0, 0], uv: RG.hat })
  }
  if (L.accessories.includes('glasses')) {
    const tall = L.style === 'neon' ? 0.05 : 0.034
    for (const k of [-1, 1]) add('head', { g: Bx(L.style === 'neon' ? 0.09 : 0.064, tall, 0.01), t: [k * 0.044, HY + 0.002, 0.09], uv: RG.black }), add('head', { g: Bx(0.008, 0.01, 0.1), t: [k * 0.085, HY + 0.004, 0.04], uv: RG.black })
    add('head', { g: Bx(0.03, 0.008, 0.01), t: [0, HY + 0.008, 0.092], uv: RG.black })
  }
  if (L.accessories.includes('headphones')) {
    add('head', { g: new THREE.TorusGeometry(0.106, 0.009, 6, 20, Math.PI), t: [0, HY - 0.005, 0], s: [1, 1.12, 0.96], uv: RG.black })
    for (const k of [-1, 1]) add('head', { g: C(0.036, 0.036, 0.024, 12), r: [0, 0, Math.PI / 2], t: [k * 0.104, HY - 0.008, 0], uv: RG.black })
  }
  // arms: shoulder cap, tapered upper arm, elbow, tapered forearm, hand; legs: thigh, knee, calf, shoe
  for (const side of [1, -1] as const) {
    const [up, lo] = armRects(side), sfx = side > 0 ? 'L' : 'R', x = 0.235 * side
    add(`armU${sfx}` as PartId, { g: loft([{ y: 1.125, a: 0.036, b: 0.036 }, { y: 1.16, a: 0.041, b: 0.04 }, { y: 1.25, a: 0.047, b: 0.046 }, { y: 1.34, a: 0.052, b: 0.05 }, { y: 1.4, a: 0.054, b: 0.052 }, { y: 1.44, a: 0.045, b: 0.045 }, { y: 1.455, a: 0.02, b: 0.02 }], 12), t: [x, 0, 0], uv: up })
    add(`armU${sfx}` as PartId, { g: Sp(0.05, 10, 8), t: [x, 1.405, 0], s: [1, 0.95, 1], uv: up })
    add(`armL${sfx}` as PartId, { g: loft([{ y: 0.85, a: 0.03, b: 0.026 }, { y: 0.9, a: 0.033, b: 0.03 }, { y: 1.0, a: 0.039, b: 0.037 }, { y: 1.08, a: 0.043, b: 0.041 }, { y: 1.13, a: 0.042, b: 0.041 }], 12), t: [x, 0, 0], uv: lo })
    add(`armL${sfx}` as PartId, { g: Sp(0.042, 10, 8), t: [x, 1.13, 0], uv: lo })
    add(`armL${sfx}` as PartId, { g: loft([{ y: 0.685, a: 0, b: 0 }, { y: 0.7, a: 0.02, b: 0.012 }, { y: 0.73, a: 0.036, b: 0.017 }, { y: 0.78, a: 0.042, b: 0.02 }, { y: 0.83, a: 0.037, b: 0.021 }, { y: 0.865, a: 0.029, b: 0.025 }], 10), t: [x, 0, 0], uv: hand })
    const [tu, tl] = legRects(side), lx = 0.095 * side
    add(`legU${sfx}` as PartId, { g: loft([{ y: 0.5, a: 0.058, b: 0.062 }, { y: 0.56, a: 0.066, b: 0.07 }, { y: 0.68, a: 0.078, b: 0.082 }, { y: 0.8, a: 0.088, b: 0.09 }, { y: 0.9, a: 0.09, b: 0.092 }, { y: 0.95, a: 0.07, b: 0.08 }], 14), t: [lx, 0, 0], uv: tu })
    add(`legL${sfx}` as PartId, { g: loft([{ y: 0.09, a: 0.034, b: 0.04 }, { y: 0.2, a: 0.041, b: 0.046 }, { y: 0.33, a: 0.054, b: 0.058, cz: -0.008 }, { y: 0.44, a: 0.057, b: 0.058 }, { y: 0.495, a: 0.058, b: 0.058 }], 12), t: [lx, 0, 0], uv: tl })
    add(`legL${sfx}` as PartId, { g: Sp(0.06, 10, 8), t: [lx, 0.49, 0], uv: tl })
    add(`legL${sfx}` as PartId, { g: Sp(1, 12, 8), t: [lx, 0.052, 0.04], s: [0.05, 0.05, 0.13], uv: shoeRect(side) })
    add(`legL${sfx}` as PartId, { g: Bx(0.096, 0.02, 0.255), t: [lx, 0.012, 0.04], uv: RG.black })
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

export function Patrons({ world, low, count = LOOKS.length, shadows = true }: { world: World; low: boolean; count?: number; shadows?: boolean }) {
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
    const mat = new THREE.MeshStandardMaterial({ map: atlas.map, emissiveMap: atlas.emissive, emissive: new THREE.Color('#ffffff'), emissiveIntensity: 1.5, roughness: 0.78, metalness: 0, envMapIntensity: 0.8, side: THREE.DoubleSide })
    const shMat = new THREE.MeshBasicMaterial({ map: T.radial, color: '#000', transparent: true, depthWrite: false, opacity: 0.6, polygonOffset: true, polygonOffsetFactor: -1 })
    const shGeo = new THREE.PlaneGeometry(1, 1)
    return { atlas, rigs, bases, geo, mat, shMat, shGeo }
  }, [low, T])
  useEffect(() => () => { built.geo.dispose(); built.mat.dispose(); built.shMat.dispose(); built.shGeo.dispose(); built.atlas.map.dispose(); built.atlas.emissive.dispose() }, [built])

  const people = useMemo(() => {
    const r = rng(2024)
    const list: Person[] = LOOKS.slice(0, count).map((L, i) => {
      let node = 0, tries = 0
      do { node = Math.floor(r() * world.graph.nodes.length); tries++ } while (tries < 60 && Math.hypot(world.graph.nodes[node].x - player.x, world.graph.nodes[node].z - player.z) < SPAWN_CLEAR + 2)
      const nd = world.graph.nodes[node]
      return { look: L, rig: built.rigs[i].rig, vbase: built.bases[i], x: nd.x + (r() - 0.5), z: nd.z + (r() - 0.5), yaw: r() * 6.28, speed: patronSpeed(L.speed), path: [], pi: 0, state: 'stand', wait: 0, node, stand: null, phase: r() * 6.28, amp: 0, pw: 0, role: L.role, ph: r() * 6.28, look_y: 0 }
    })
    return list
  }, [world, built, count])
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
  const partMats = useMemo(() => ({}) as Record<PartId, THREE.Matrix4>, []) // reused every frame: no per-frame allocation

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
    const byPart = partMats
    byPart.torso = torso; byPart.head = head; byPart.armUL = auL; byPart.armUR = auR; byPart.armLL = alL; byPart.armLR = alR; byPart.legUL = luL; byPart.legUR = luR; byPart.legLL = llL; byPart.legLR = llR
    for (let pi = 0; pi < PARTS.length; pi++) {
      const id = PARTS[pi], part = R.parts[id], e = byPart[id].elements
      let k = 0
      for (let ri = 0; ri < part.ranges.length; ri++) {
        const rg = part.ranges[ri]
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
            const R = PERSONAL * 1.7
            if (pd < R) { // steer around the player: push away and slide along whichever side already points the way we want to go
              const ux = px / (pd || 1), uz = pz / (pd || 1), w = Math.min(1, (R - pd) / (R - PERSONAL * 0.8)), sg = dx * -uz + dz * ux >= 0 ? 1 : -1
              dx += ux * w * 1.5 + -uz * sg * w * 2.2; dz += uz * w * 1.5 + ux * sg * w * 2.2; slow = pd < PERSONAL + 0.7 ? 0.6 : 1
            }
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
        if (p.wait <= 0 || (p.state === 'play' && Math.hypot(p.x - cam.x, p.z - cam.z) < PERSONAL)) pickTarget(p) // a player at a machine also drifts off if you walk up to them
      }
      { // hard personal space: if anyone is inside the radius, ease them back out (only onto walkable floor)
        const ex = p.x - cam.x, ez = p.z - cam.z, ed = Math.hypot(ex, ez)
        if (ed < PERSONAL) {
          const nx = cam.x + (ed > 0.01 ? ex / ed : 1) * PERSONAL, nz = cam.z + (ed > 0.01 ? ez / ed : 0) * PERSONAL, k = Math.min(1, dt * 5)
          if (world.walkable(nx, nz)) { p.x += (nx - p.x) * k; p.z += (nz - p.z) * k }
        }
      }
      p.amp += ((moving ? Math.min(1, spd / PATRON_SPEED.MAX) : 0) - p.amp) * (1 - Math.exp(-9 * dt))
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
      <instancedMesh ref={shadowRef} args={[built.shGeo, built.shMat, people.length]} frustumCulled={false} renderOrder={1} visible={shadows} />
    </>
  )
}
