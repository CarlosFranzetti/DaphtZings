import { useEffect, useLayoutEffect, useMemo, useRef } from 'react'
import { useFrame, useThree } from '@react-three/fiber'
import * as THREE from 'three'
import { rng } from '../lib/art'
import { textures } from './textures'
import { BOOTH, patronPos, route, type World } from './world'

const TOPS = ['#e11d48', '#2563eb', '#16a34a', '#f59e0b', '#9333ea', '#0891b2', '#ea580c', '#db2777', '#65a30d', '#e2e8f0', '#111827', '#475569', '#7c2d12', '#be123c']
const SKINS = ['#f7d9bd', '#f2c9a0', '#e0ac7e', '#d9a066', '#b97a4a', '#a56a3f', '#7a4a2a', '#5a3622', '#3b2416']
const PANTS = ['#1e293b', '#334155', '#3f3f46', '#1c2a4a', '#4a3728', '#6b7280', '#111111']
const HAIR = ['#111111', '#2b1b10', '#4a2e18', '#8a5a2b', '#c9a45c', '#b8b8b8', '#7a2e1a']
const HAT = ['#b91c1c', '#1d4ed8', '#111111', '#f1f5f9', '#15803d', '#a16207']

type Role = 'walker' | 'watcher' | 'leader' | 'follower'
interface Patron {
  x: number; z: number; yaw: number; h: number; bw: number; speed: number; gait: number; path: number[]; pi: number
  state: 'walk' | 'play'; wait: number; node: number; stand: [number, number, number] | null; phase: number
  role: Role; buddy: number; off: number; headwear: 0 | 1 | 2; top: 0 | 1 | 2; pack: boolean
  cTop: THREE.Color; cSkin: THREE.Color; cPants: THREE.Color; cHair: THREE.Color; cHat: THREE.Color; cPack: THREE.Color
}

const _root = new THREE.Object3D(), _part = new THREE.Object3D(), _m = new THREE.Matrix4(), _zero = new THREE.Matrix4().makeScale(0, 0, 0)

export function Patrons({ world, count }: { world: World; count: number }) {
  const T = textures()
  const { camera } = useThree()
  const refs = { torso: useRef<THREE.InstancedMesh>(null), head: useRef<THREE.InstancedMesh>(null), arms: useRef<THREE.InstancedMesh>(null), legs: useRef<THREE.InstancedMesh>(null), spheres: useRef<THREE.InstancedMesh>(null), boxes: useRef<THREE.InstancedMesh>(null), shadow: useRef<THREE.InstancedMesh>(null) }
  const geo = useMemo(() => ({
    torso: new THREE.CapsuleGeometry(0.18, 0.45, 4, 8), head: new THREE.SphereGeometry(0.12, 10, 8), sphere: new THREE.SphereGeometry(0.125, 10, 8), box: new THREE.BoxGeometry(1, 1, 1),
    arm: new THREE.CylinderGeometry(0.05, 0.045, 0.6, 8).translate(0, -0.3, 0), leg: new THREE.CylinderGeometry(0.065, 0.055, 0.8, 8).translate(0, -0.4, 0), plane: new THREE.PlaneGeometry(1, 1),
  }), [])
  const mat = useMemo(() => ({
    body: new THREE.MeshLambertMaterial({ color: '#fff' }),
    shadow: new THREE.MeshBasicMaterial({ map: T.radial, color: '#000', transparent: true, depthWrite: false, opacity: 0.6, polygonOffset: true, polygonOffsetFactor: -1 }),
  }), [T])
  useEffect(() => () => { Object.values(geo).forEach((g) => g.dispose()); Object.values(mat).forEach((m) => m.dispose()) }, [geo, mat])
  const rnd = useMemo(() => rng(31), [])

  const people = useMemo(() => {
    const r = rng(2024)
    const pick = (a: string[]) => new THREE.Color(a[Math.floor(r() * a.length)])
    const list: Patron[] = []
    for (let i = 0; i < count; i++) {
      const node = Math.floor(r() * world.graph.nodes.length), nd = world.graph.nodes[node]
      const role: Role = i < 2 ? (i === 0 ? 'leader' : 'follower') : i < 4 ? (i === 2 ? 'leader' : 'follower') : i < 8 ? 'watcher' : 'walker'
      const k = r()
      list.push({
        x: nd.x + (r() - 0.5), z: nd.z + (r() - 0.5), yaw: r() * 6.28, h: 1.55 + r() * 0.4, bw: 0.82 + r() * 0.5, speed: 0.8 + r() * 0.7, gait: 5 + r() * 2.2,
        path: [], pi: 0, state: 'walk', wait: 0, node, stand: null, phase: r() * 6.28, role, buddy: role === 'follower' ? (i === 1 ? 0 : 2) : -1, off: (r() < 0.5 ? -1 : 1) * (0.5 + r() * 0.2),
        headwear: k < 0.22 ? 1 : k < 0.4 ? 2 : 0, top: r() < 0.4 ? 0 : r() < 0.6 ? 1 : 2, pack: r() < 0.28,
        cTop: pick(TOPS), cSkin: pick(SKINS), cPants: pick(PANTS), cHair: pick(HAIR), cHat: pick(HAT), cPack: pick(TOPS),
      })
    }
    for (let i = 0; i < list.length; i++) if (list[i].role === 'follower') { const l = list[list[i].buddy]; list[i].speed = l.speed; list[i].gait = l.gait; list[i].node = l.node; list[i].x = l.x + 0.7; list[i].z = l.z }
    return list
  }, [world, count])
  useEffect(() => { patronPos.arr = new Float32Array(count * 2) }, [count])

  useLayoutEffect(() => {
    people.forEach((p, i) => {
      const arm = p.top === 0 ? p.cSkin : p.cTop
      refs.torso.current!.setColorAt(i, p.cTop); refs.head.current!.setColorAt(i, p.cSkin)
      refs.arms.current!.setColorAt(i * 2, arm); refs.arms.current!.setColorAt(i * 2 + 1, arm)
      refs.legs.current!.setColorAt(i * 2, p.cPants); refs.legs.current!.setColorAt(i * 2 + 1, p.cPants)
      refs.spheres.current!.setColorAt(i * 2, p.headwear ? p.cHat : p.cHair); refs.spheres.current!.setColorAt(i * 2 + 1, p.cTop)
      refs.boxes.current!.setColorAt(i * 2, p.cHat); refs.boxes.current!.setColorAt(i * 2 + 1, p.cPack)
    })
    for (const k of ['torso', 'head', 'arms', 'legs', 'spheres', 'boxes'] as const) refs[k].current!.instanceColor!.needsUpdate = true
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [people])

  const assign = (p: Patron, dest: number, stand: [number, number, number], off: number) => {
    const ids = route(world.graph, p.node, dest)
    p.path = []
    for (const id of ids) p.path.push(world.graph.nodes[id].x, world.graph.nodes[id].z)
    p.path.push(stand[0] + Math.cos(stand[2]) * off, stand[1] - Math.sin(stand[2]) * off)
    p.pi = 0; p.stand = stand; p.node = dest; p.state = 'walk'
  }
  const pickTarget = (p: Patron, i: number) => {
    if (p.role === 'follower') return
    let dest: number, stand: [number, number, number]
    if (rnd() < 0.1) { dest = world.boothNode; stand = [BOOTH.x, 3.1, Math.PI] }
    else { const s = world.slots[Math.floor(rnd() * world.slots.length)]; dest = s.node; stand = s.stand }
    assign(p, dest, stand, p.role === 'watcher' ? p.off : rnd() < 0.5 ? 0.1 : -0.1)
    if (p.role === 'leader') for (let j = 0; j < people.length; j++) if (people[j].buddy === i) assign(people[j], dest, stand, p.off)
  }
  useEffect(() => { people.forEach((p, i) => pickTarget(p, i)) }, [people]) // eslint-disable-line react-hooks/exhaustive-deps

  const put = (mesh: THREE.InstancedMesh, idx: number, p: Patron, lx: number, ly: number, lz: number, rx: number, sx = 1, sy = 1, sz = 1) => {
    const sc = p.h / 1.75, bw = p.bw
    _part.position.set(lx * bw * sc, ly * sc, lz * bw * sc); _part.rotation.set(rx, 0, 0); _part.scale.set(sx * bw * sc, sy * sc, sz * bw * sc); _part.updateMatrix()
    _m.multiplyMatrices(_root.matrix, _part.matrix); mesh.setMatrixAt(idx, _m)
  }

  useFrame(({ clock }, dtRaw) => {
    const dt = Math.min(dtRaw, 1 / 30)
    const cam = camera.position
    for (let i = 0; i < people.length; i++) {
      const p = people[i]
      let moving = false, spd = 0
      if (p.state === 'walk') {
        if (p.pi * 2 >= p.path.length) { p.state = 'play'; p.wait = p.role === 'watcher' ? 8 + rnd() * 14 : 4 + rnd() * 8 }
        else {
          const wx = p.path[p.pi * 2], wz = p.path[p.pi * 2 + 1]
          let dx = wx - p.x, dz = wz - p.z
          const d = Math.hypot(dx, dz)
          if (d < 0.25) p.pi++
          else {
            dx /= d; dz /= d
            const px = p.x - cam.x, pz = p.z - cam.z, pd = Math.hypot(px, pz)
            let slow = 1
            if (pd < 1.9) { const w = (1.9 - pd) / 1.9; dx += (px / (pd || 1)) * w * 1.8; dz += (pz / (pd || 1)) * w * 1.8; slow = 0.5 + pd / 4 }
            for (let j = 0; j < people.length; j++) { if (j === i) continue; const q = people[j], ox = p.x - q.x, oz = p.z - q.z, od = Math.hypot(ox, oz); const lim = q.buddy === i || p.buddy === j ? 0.45 : 0.8; if (od < lim && od > 0) { dx += (ox / od) * 0.6; dz += (oz / od) * 0.6 } }
            const hl = Math.hypot(dx, dz) || 1; dx /= hl; dz /= hl
            let dy = Math.atan2(dx, dz) - p.yaw; dy = Math.atan2(Math.sin(dy), Math.cos(dy))
            p.yaw += dy * Math.min(1, dt * 6)
            spd = p.speed * slow
            p.x += dx * spd * dt; p.z += dz * spd * dt
            moving = true; p.phase += dt * spd * p.gait
          }
        }
      } else {
        p.wait -= dt
        if (p.stand) { let dy = p.stand[2] - p.yaw; dy = Math.atan2(Math.sin(dy), Math.cos(dy)); p.yaw += dy * Math.min(1, dt * 5) }
        p.phase += dt * 7
        if (p.wait <= 0 && p.role !== 'follower') pickTarget(p, i)
        else if (p.role === 'follower' && people[p.buddy].state === 'walk' && p.wait <= 0) { p.wait = 0.2 }
      }
      _root.position.set(p.x, 0, p.z); _root.rotation.set(0, p.yaw, 0); _root.updateMatrix()
      const amp = 0.4 + Math.min(1, spd) * 0.25
      const sw = moving ? Math.sin(p.phase) * amp : 0
      const playing = p.state === 'play' && p.role !== 'watcher' && p.role !== 'follower'
      const bob = playing ? Math.sin(p.phase) * 0.07 : 0
      const armUp = p.state === 'play' ? (playing ? -1.25 : -0.15) : 0
      put(refs.torso.current!, i, p, 0, 1.15 + (moving ? Math.abs(Math.sin(p.phase)) * 0.02 : 0), 0, 0, 1, 1, 0.85)
      put(refs.head.current!, i, p, 0, 1.62 + (moving ? Math.abs(Math.sin(p.phase)) * 0.015 : 0), 0, 0)
      put(refs.arms.current!, i * 2, p, -0.26, 1.42, 0, p.state === 'play' ? armUp + bob : -sw)
      put(refs.arms.current!, i * 2 + 1, p, 0.26, 1.42, 0, p.state === 'play' ? armUp - bob : sw)
      put(refs.legs.current!, i * 2, p, -0.1, 0.8, 0, sw); put(refs.legs.current!, i * 2 + 1, p, 0.1, 0.8, 0, -sw)
      // headwear: hair / cap / beanie
      if (p.headwear === 2) put(refs.spheres.current!, i * 2, p, 0, 1.675, 0, 0, 1.0, 1.0, 1.0)
      else if (p.headwear === 1) put(refs.spheres.current!, i * 2, p, 0, 1.67, 0, 0, 1.0, 0.6, 1.0)
      else put(refs.spheres.current!, i * 2, p, 0, 1.665, -0.01, 0, 0.98, 0.75, 1.0)
      if (p.top === 1) put(refs.spheres.current!, i * 2 + 1, p, 0, 1.5, -0.1, 0, 1.15, 0.8, 0.9); else refs.spheres.current!.setMatrixAt(i * 2 + 1, _zero)
      if (p.headwear === 1) put(refs.boxes.current!, i * 2, p, 0, 1.655, 0.14, 0, 0.13, 0.015, 0.11); else refs.boxes.current!.setMatrixAt(i * 2, _zero)
      if (p.pack) put(refs.boxes.current!, i * 2 + 1, p, 0, 1.2, -0.22, 0, 0.28, 0.4, 0.15); else refs.boxes.current!.setMatrixAt(i * 2 + 1, _zero)
      _part.position.set(0, 0.008, 0); _part.rotation.set(-Math.PI / 2, 0, 0); _part.scale.set(0.9 * p.bw, 0.9 * p.bw, 1); _part.updateMatrix()
      _m.multiplyMatrices(_root.matrix, _part.matrix); refs.shadow.current!.setMatrixAt(i, _m)
      patronPos.arr[i * 2] = p.x; patronPos.arr[i * 2 + 1] = p.z
    }
    for (const k of ['torso', 'head', 'arms', 'legs', 'spheres', 'boxes', 'shadow'] as const) refs[k].current!.instanceMatrix.needsUpdate = true
    void clock
  })

  return (
    <>
      <instancedMesh ref={refs.torso} args={[geo.torso, mat.body, count]} frustumCulled={false} />
      <instancedMesh ref={refs.head} args={[geo.head, mat.body, count]} frustumCulled={false} />
      <instancedMesh ref={refs.arms} args={[geo.arm, mat.body, count * 2]} frustumCulled={false} />
      <instancedMesh ref={refs.legs} args={[geo.leg, mat.body, count * 2]} frustumCulled={false} />
      <instancedMesh ref={refs.spheres} args={[geo.sphere, mat.body, count * 2]} frustumCulled={false} />
      <instancedMesh ref={refs.boxes} args={[geo.box, mat.body, count * 2]} frustumCulled={false} />
      <instancedMesh ref={refs.shadow} args={[geo.plane, mat.shadow, count]} frustumCulled={false} renderOrder={1} />
    </>
  )
}
