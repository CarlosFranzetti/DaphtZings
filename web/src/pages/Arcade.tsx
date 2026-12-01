import { Suspense, useEffect, useLayoutEffect, useMemo, useRef, useState } from 'react'
import { Canvas, useFrame, useThree } from '@react-three/fiber'
import { AdaptiveDpr, PerformanceMonitor } from '@react-three/drei'
import * as THREE from 'three'
import { mergeGeometries } from 'three/examples/jsm/utils/BufferGeometryUtils.js'
import { useNavigate } from 'react-router-dom'
import { useCatalog } from '../lib/data'
import { defaultOrder, shortTitle } from '../lib/catalog'
import { CATEGORIES, categoryColor, categoryLabel } from '../lib/categories'
import { drawMarquee, hash, rng } from '../lib/art'
import type { Category, Game } from '../lib/types'
import { ErrorBox, Loading } from '../components/Status'

const AISLE_SPACING = 9
const AISLE_HALF = 2 // aisles are 4 m wide
const Z0 = 2
const NEAR_TEX = 14 // lazy texture radius
const PICK_DIST = 3.8
const FOG = '#160a28'

interface Spec {
  style: 'classic' | 'deluxe' | 'cabaret'
  w: number; h: number; d: number
  sw: number; sh: number; screenY: number; panelY: number
}
interface Slot { game: Game; pos: THREE.Vector3; rotY: number; color: string; spec: Spec }
interface Aisle { cat: Category; x: number; count: number; z1: number }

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
  const screenY = top - sh / 2
  const panelY = Math.min(1.1, Math.max(0.62, top - sh - 0.1))
  return { style, w, h, d, sw, sh, screenY, panelY }
}

function layout(games: Game[]) {
  const ordered = defaultOrder(games, CATEGORIES.map((c) => c.id))
  const slots: Slot[] = []
  const aisles: Aisle[] = []
  CATEGORIES.forEach((c, k) => {
    const inCat = ordered.filter((g) => g.category === c.id)
    if (!inCat.length) return
    const ax = (k - (CATEGORIES.length - 1) / 2) * AISLE_SPACING
    const r = rng(hash('aisle-' + c.id))
    const z = [Z0, Z0 + 0.7]
    inCat.forEach((g, n) => {
      const side = n % 2 // 0 left, 1 right
      const spec = makeSpec(g.id)
      const pitch = 1.6 + r() * r() * 2.4 + (r() < 0.12 ? 0.6 : 0) // seeded irregular, ~2.0 avg
      const off = r() * 0.18 // depth offset (away from the aisle)
      const yaw = ((r() - 0.5) * 8 * Math.PI) / 180 // +-4 deg
      const dist = AISLE_HALF + spec.d / 2 + off
      const x = ax + (side === 0 ? -dist : dist)
      slots.push({ game: g, pos: new THREE.Vector3(x, 0, z[side]), rotY: (side === 0 ? Math.PI / 2 : -Math.PI / 2) + yaw, color: c.color, spec })
      z[side] += pitch
    })
    aisles.push({ cat: c.id, x: ax, count: inCat.length, z1: Math.max(z[0], z[1]) })
  })
  return { slots, aisles }
}

// ---------- procedural grime textures (generated once, reused) ----------
const mk = (w: number, h: number, draw: (x: CanvasRenderingContext2D, r: () => number) => void, seed: number, repeat = false) => {
  const c = document.createElement('canvas'); c.width = w; c.height = h
  draw(c.getContext('2d')!, rng(seed))
  const t = new THREE.CanvasTexture(c); t.colorSpace = THREE.SRGBColorSpace; t.anisotropy = 4
  if (repeat) t.wrapS = t.wrapT = THREE.RepeatWrapping
  return t
}
let _tex: Record<string, THREE.CanvasTexture> | null = null
function textures() {
  return (_tex ??= {
    carpet: mk(512, 512, (x, r) => {
      x.fillStyle = '#14101f'; x.fillRect(0, 0, 512, 512)
      x.strokeStyle = '#1d1830'; x.lineWidth = 3
      for (let i = -512; i < 1024; i += 64) { x.beginPath(); x.moveTo(i, 0); x.lineTo(i + 512, 512); x.stroke(); x.beginPath(); x.moveTo(i + 512, 0); x.lineTo(i, 512); x.stroke() }
      for (let i = 0; i < 700; i++) { x.fillStyle = r() < 0.5 ? 'rgba(255,255,255,.035)' : 'rgba(0,0,0,.12)'; x.fillRect(r() * 512, r() * 512, 2 + r() * 3, 2 + r() * 3) }
      for (let i = 0; i < 16; i++) { // stains
        const cx = r() * 512, cy = r() * 512, rad = 15 + r() * 55
        const g = x.createRadialGradient(cx, cy, 0, cx, cy, rad)
        g.addColorStop(0, r() < 0.5 ? 'rgba(0,0,0,.28)' : 'rgba(70,50,20,.18)'); g.addColorStop(1, 'rgba(0,0,0,0)')
        x.fillStyle = g; x.fillRect(cx - rad, cy - rad, rad * 2, rad * 2)
      }
      x.strokeStyle = 'rgba(255,255,255,.06)'; x.lineWidth = 2
      for (let i = 0; i < 30; i++) { const a = r() * 512, b = r() * 512; x.beginPath(); x.moveTo(a, b); x.lineTo(a + (r() - 0.5) * 70, b + (r() - 0.5) * 20); x.stroke() }
    }, 11, true),
    wall: mk(256, 512, (x, r) => {
      x.fillStyle = '#0c0d18'; x.fillRect(0, 0, 256, 512)
      const g = x.createLinearGradient(0, 0, 0, 512)
      g.addColorStop(0, 'rgba(0,0,0,0)'); g.addColorStop(0.6, 'rgba(0,0,0,.1)'); g.addColorStop(1, 'rgba(30,18,6,.55)')
      x.fillStyle = g; x.fillRect(0, 0, 256, 512)
      for (let i = 0; i < 26; i++) { // water streaks
        const sx = r() * 256, len = 80 + r() * 300
        const sg = x.createLinearGradient(0, 0, 0, len)
        sg.addColorStop(0, 'rgba(120,130,160,0)'); sg.addColorStop(0.3, 'rgba(120,130,160,.08)'); sg.addColorStop(1, 'rgba(0,0,0,0)')
        x.save(); x.translate(sx, r() * 200); x.fillStyle = sg; x.fillRect(0, 0, 1 + r() * 3, len); x.restore()
      }
      for (let i = 0; i < 40; i++) { x.fillStyle = `rgba(0,0,0,${0.05 + r() * 0.1})`; x.beginPath(); x.arc(r() * 256, 250 + r() * 262, 4 + r() * 20, 0, 7); x.fill() }
    }, 22, true),
    cab: mk(256, 256, (x, r) => {
      x.fillStyle = '#9a9a9f'; x.fillRect(0, 0, 256, 256)
      for (let i = 0; i < 400; i++) { x.fillStyle = `rgba(${r() < 0.5 ? '255,255,255' : '0,0,0'},${0.02 + r() * 0.04})`; x.fillRect(r() * 256, r() * 256, 1 + r() * 4, 1 + r() * 4) }
      x.lineWidth = 1
      for (let i = 0; i < 40; i++) { x.strokeStyle = `rgba(255,255,255,${0.05 + r() * 0.1})`; const a = r() * 256, b = r() * 256; x.beginPath(); x.moveTo(a, b); x.lineTo(a + (r() - 0.5) * 60, b + (r() - 0.5) * 30); x.stroke() }
      x.strokeStyle = 'rgba(220,220,230,.25)'; x.lineWidth = 8; x.strokeRect(0, 0, 256, 256) // edge wear
      for (let i = 0; i < 6; i++) { x.fillStyle = 'rgba(0,0,0,.12)'; x.beginPath(); x.ellipse(r() * 256, r() * 256, 5 + r() * 6, 7 + r() * 8, r() * 3, 0, 7); x.fill() }
    }, 33, true),
    smudge: mk(128, 128, (x, r) => {
      x.clearRect(0, 0, 128, 128)
      for (let i = 0; i < 9; i++) {
        const cx = r() * 128, cy = r() * 128, rr = 6 + r() * 14
        const g = x.createRadialGradient(cx, cy, 0, cx, cy, rr)
        g.addColorStop(0, 'rgba(255,255,255,.22)'); g.addColorStop(1, 'rgba(255,255,255,0)')
        x.fillStyle = g; x.fillRect(cx - rr, cy - rr, rr * 2, rr * 2)
      }
    }, 44),
    radial: mk(128, 128, (x) => {
      const g = x.createRadialGradient(64, 64, 0, 64, 64, 64)
      g.addColorStop(0, 'rgba(255,255,255,1)'); g.addColorStop(0.5, 'rgba(255,255,255,.35)'); g.addColorStop(1, 'rgba(255,255,255,0)')
      x.fillStyle = g; x.fillRect(0, 0, 128, 128)
    }, 55),
  })
}

// ---------- per-game lazy textures ----------
const marqueeMat = new Map<string, THREE.MeshBasicMaterial>()
const screenMat = new Map<string, THREE.MeshBasicMaterial>()
function gameMaterial(cache: Map<string, THREE.MeshBasicMaterial>, g: Game, w: number, h: number) {
  let m = cache.get(g.id)
  if (!m) {
    const c = document.createElement('canvas'); c.width = w; c.height = h
    drawMarquee(c.getContext('2d')!, w, h, g)
    const t = new THREE.CanvasTexture(c); t.colorSpace = THREE.SRGBColorSpace; t.anisotropy = 4
    m = new THREE.MeshBasicMaterial({ map: t, toneMapped: false })
    cache.set(g.id, m)
  }
  return m
}

// ---------- room ----------
function wallPlane(w: number, h: number, pos: [number, number, number], rotY: number) {
  const g = new THREE.PlaneGeometry(w, h)
  const uv = g.attributes.uv
  for (let i = 0; i < uv.count; i++) uv.setXY(i, (uv.getX(i) * w) / 5, uv.getY(i))
  g.rotateY(rotY); g.translate(...pos)
  return g
}

function Room({ halfW, z0, z1 }: { halfW: number; z0: number; z1: number }) {
  const T = textures()
  const len = z1 - z0, cz = (z0 + z1) / 2, H = 4
  const { walls, strips, floorTex } = useMemo(() => {
    const walls = mergeGeometries([
      wallPlane(len, H, [-halfW, H / 2, cz], Math.PI / 2),
      wallPlane(len, H, [halfW, H / 2, cz], -Math.PI / 2),
      wallPlane(halfW * 2, H, [0, H / 2, z0], 0),
      wallPlane(halfW * 2, H, [0, H / 2, z1], Math.PI),
    ])
    const box = (w: number, d: number, p: [number, number, number]) => { const b = new THREE.BoxGeometry(w, 0.05, d); b.translate(...p); return b }
    const strips = mergeGeometries([
      box(0.04, len, [-halfW + 0.05, 3.1, cz]), box(0.04, len, [halfW - 0.05, 3.1, cz]),
      box(halfW * 2, 0.04, [0, 3.1, z0 + 0.05]), box(halfW * 2, 0.04, [0, 3.1, z1 - 0.05]),
    ])
    const floorTex = T.carpet.clone(); floorTex.needsUpdate = true
    floorTex.repeat.set((halfW * 2) / 4, len / 4)
    return { walls, strips, floorTex }
  }, [halfW, z0, z1, len, cz, T])
  useEffect(() => () => { walls.dispose(); strips.dispose(); floorTex.dispose() }, [walls, strips, floorTex])
  return (
    <group>
      <mesh geometry={walls}><meshLambertMaterial map={T.wall} side={THREE.FrontSide} /></mesh>
      <mesh geometry={strips}><meshBasicMaterial color="#2a7f93" toneMapped={false} /></mesh>
      <mesh rotation-x={-Math.PI / 2} position={[0, 0, cz]}><planeGeometry args={[halfW * 2, len]} /><meshLambertMaterial map={floorTex} /></mesh>
      <mesh rotation-x={Math.PI / 2} position={[0, H, cz]}><planeGeometry args={[halfW * 2, len]} /><meshBasicMaterial color="#05040a" /></mesh>
    </group>
  )
}

function AisleSign({ aisle }: { aisle: Aisle }) {
  const color = categoryColor(aisle.cat)
  const tex = useMemo(() => mk(512, 128, (x) => {
    x.fillStyle = '#07060d'; x.fillRect(0, 0, 512, 128)
    x.strokeStyle = color; x.lineWidth = 6; x.strokeRect(6, 6, 500, 116)
    x.shadowColor = color; x.shadowBlur = 20; x.fillStyle = '#fff'
    x.font = '900 52px Rubik, Exo 2, sans-serif'; x.textAlign = 'center'; x.textBaseline = 'middle'
    x.fillText(categoryLabel(aisle.cat).toUpperCase(), 256, 56)
    x.font = '700 26px Exo 2, sans-serif'; x.fillStyle = color; x.fillText(`${aisle.count} games`, 256, 100)
  }, 1), [aisle, color])
  useEffect(() => () => tex.dispose(), [tex])
  return (
    <mesh position={[aisle.x, 3.0, 0]} rotation-y={Math.PI}>
      <planeGeometry args={[3.2, 0.8]} /><meshBasicMaterial map={tex} toneMapped={false} />
    </mesh>
  )
}

// ---------- instancing ----------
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
  const mat = useMemo(() => ({
    body: new THREE.MeshStandardMaterial({ color: '#fff', map: T.cab, roughnessMap: T.cab, roughness: 0.85, metalness: 0.05 }),
    panel: new THREE.MeshLambertMaterial({ color: '#fff' }),
    edge: new THREE.MeshBasicMaterial({ color: '#fff', toneMapped: false }),
    chrome: new THREE.MeshLambertMaterial({ color: '#fff' }),
    bezel: new THREE.MeshLambertMaterial({ color: '#05060a' }),
    glow: new THREE.MeshBasicMaterial({ color: '#fff', toneMapped: false }),
    glass: new THREE.MeshBasicMaterial({ map: T.smudge, transparent: true, depthWrite: false, opacity: 0.6 }),
    pool: new THREE.MeshBasicMaterial({ map: T.radial, color: '#fff', transparent: true, depthWrite: false, blending: THREE.AdditiveBlending, opacity: 0.5, polygonOffset: true, polygonOffsetFactor: -2 }),
    shadow: new THREE.MeshBasicMaterial({ map: T.radial, color: '#000', transparent: true, depthWrite: false, opacity: 0.8, polygonOffset: true, polygonOffsetFactor: -1 }),
  }), [T])
  useEffect(() => () => { Object.values(geo).forEach((g) => g.dispose()); Object.values(mat).forEach((m) => m.dispose()) }, [geo, mat])

  const tint = (s: Slot, mix: number, mul = 1) => C('#2a2c3c').lerp(C(s.color), mix).multiplyScalar(mul)
  const P = useMemo(() => ({
    body: (s: Slot): Part[] => [{ p: [0, s.spec.h / 2, 0], s: [s.spec.w, s.spec.h, s.spec.d], color: tint(s, 0.1) }],
    panel: (s: Slot): Part[] => [{ p: [0, s.spec.panelY, s.spec.d / 2 + 0.12], s: [s.spec.w + 0.02, 0.07, 0.36], color: tint(s, 0.18, 0.8) }],
    edge: (s: Slot): Part[] => [-1, 1].map((sd) => ({ p: [sd * s.spec.w / 2, s.spec.h / 2, s.spec.d / 2] as [number, number, number], s: [0.035, s.spec.h, 0.035] as [number, number, number], color: C(s.color) })),
    stick: (s: Slot): Part[] => s.game.controls === 'lightgun' ? [] : [{ p: [-0.14, s.spec.panelY + 0.06, s.spec.d / 2 + 0.12], color: C('#d8dbe8') }],
    ball: (s: Slot): Part[] => s.game.controls === 'lightgun' ? [] : [{ p: [-0.14, s.spec.panelY + 0.13, s.spec.d / 2 + 0.12], color: C('#f43f5e') }],
    gun: (s: Slot): Part[] => s.game.controls === 'lightgun' ? [{ p: [0, s.spec.panelY + 0.08, s.spec.d / 2 + 0.12], s: [0.07, 0.09, 0.2], color: C(s.color) }] : [],
    btn: (s: Slot): Part[] => [0.05, 0.14, 0.23].map((x, i) => ({ p: [x, s.spec.panelY + 0.045, s.spec.d / 2 + 0.12 + (i === 1 ? -0.04 : 0.02)] as [number, number, number], color: C(['#facc15', '#22d3ee', '#f43f5e'][i]) })),
    bezel: (s: Slot): Part[] => [{ p: [0, s.spec.screenY, s.spec.d / 2 + 0.002], rx: TILT, s: [s.spec.sw + 0.07, s.spec.sh + 0.07, 0.02], color: C('#ffffff') }],
    screen: (s: Slot): Part[] => [{ p: [0, s.spec.screenY, s.spec.d / 2 + 0.016], rx: TILT, s: [s.spec.sw, s.spec.sh, 1], color: C(s.color).multiplyScalar(0.35) }],
    glass: (s: Slot): Part[] => [{ p: [0, s.spec.screenY, s.spec.d / 2 + 0.022], rx: TILT, s: [s.spec.sw + 0.04, s.spec.sh + 0.04, 1], color: C('#fff') }],
    mq: (s: Slot): Part[] => [{ p: [0, s.spec.h - 0.11, s.spec.d / 2 + 0.005], s: [s.spec.w, 0.22, 1], color: C(s.color).multiplyScalar(0.4) }],
    shadow: (s: Slot): Part[] => [{ p: [0, 0.006, 0.1], rx: -Math.PI / 2, s: [s.spec.w + 0.9, s.spec.d + 1.1, 1], color: C('#000') }],
    pool: (s: Slot): Part[] => [{ p: [0, 0.012, s.spec.d / 2 + 0.9], rx: -Math.PI / 2, s: [2.4, 2.2, 1], color: C(s.color).multiplyScalar(0.55) }],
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
      <Inst geometry={geo.plane} material={mat.glass} slots={slots} parts={P.glass} order={3} />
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

// ---------- smoke ----------
function Smoke({ count = 56 }: { count?: number }) {
  const T = textures()
  const ref = useRef<THREE.Points>(null)
  const { camera } = useThree()
  const { pos, vel } = useMemo(() => {
    const r = rng(777)
    const pos = new Float32Array(count * 3), vel = new Float32Array(count * 3)
    for (let i = 0; i < count; i++) {
      pos[i * 3] = (r() - 0.5) * 70; pos[i * 3 + 1] = 1.8 + r() * 2; pos[i * 3 + 2] = (r() - 0.5) * 70
      vel[i * 3] = (r() - 0.5) * 0.25; vel[i * 3 + 1] = (r() - 0.5) * 0.03; vel[i * 3 + 2] = (r() - 0.5) * 0.25
    }
    return { pos, vel }
  }, [count])
  useFrame((_, dt) => {
    const g = ref.current?.geometry.attributes.position as THREE.BufferAttribute | undefined
    if (!g) return
    const cx = camera.position.x, cz = camera.position.z
    for (let i = 0; i < count; i++) {
      pos[i * 3] += vel[i * 3] * dt; pos[i * 3 + 1] += vel[i * 3 + 1] * dt; pos[i * 3 + 2] += vel[i * 3 + 2] * dt
      if (pos[i * 3 + 1] > 3.9 || pos[i * 3 + 1] < 1.6) vel[i * 3 + 1] *= -1
      for (const a of [0, 2]) { const c = a === 0 ? cx : cz; if (pos[i * 3 + a] - c > 35) pos[i * 3 + a] -= 70; else if (pos[i * 3 + a] - c < -35) pos[i * 3 + a] += 70 }
    }
    g.needsUpdate = true
  })
  return (
    <points ref={ref} frustumCulled={false} renderOrder={5}>
      <bufferGeometry><bufferAttribute attach="attributes-position" args={[pos, 3]} /></bufferGeometry>
      <pointsMaterial map={T.radial} color="#a58ad8" size={7} sizeAttenuation transparent opacity={0.06} depthWrite={false} />
    </points>
  )
}

// ---------- flickering aisle tube lights (5 real lights, following the player) ----------
function Lights({ aisles }: { aisles: Aisle[] }) {
  const { camera } = useThree()
  const refs = useRef<(THREE.PointLight | null)[]>([])
  const ids = useRef<number[]>([])
  const acc = useRef(10)
  useFrame(({ clock }, dt) => {
    acc.current += dt
    if (acc.current > 0.3) {
      acc.current = 0
      ids.current = aisles.map((a, i) => ({ i, d: Math.abs(a.x - camera.position.x) })).sort((a, b) => a.d - b.d).slice(0, 5).map((o) => o.i)
    }
    const t = clock.elapsedTime
    refs.current.forEach((l, n) => {
      const ai = ids.current[n]
      if (!l || ai === undefined) { if (l) l.intensity = 0; return }
      const a = aisles[ai]
      const ph = ai * 17.3
      const dip = Math.sin(t * 3.1 + ph) * Math.sin(t * 47 + ph) > 0.93 ? 0.45 : 1
      const flick = 1 + 0.05 * Math.sin(t * 37 + ph) + 0.03 * Math.sin(t * 11 + ph * 2)
      l.intensity = 26 * flick * dip
      l.color.set(a.cat ? categoryColor(a.cat) : '#fff').lerp(C('#ffd9a8'), 0.55)
      l.position.set(a.x, 3.3, Math.min(Math.max(camera.position.z, 3), Math.max(a.z1 - 2, 3)))
    })
  })
  return <>{Array.from({ length: Math.min(5, aisles.length) }, (_, n) => <pointLight key={n} ref={(l) => { refs.current[n] = l }} intensity={0} distance={20} decay={1.7} />)}</>
}

// ---------- walker: drag-look, WASD/arrows with damped motion ----------
function Walker({ slots, aisles, bounds, startX, onNear, onNearSet, onOpen }: {
  slots: Slot[]; aisles: Aisle[]; startX: number; bounds: { x: number; z0: number; z1: number }
  onNear: (s: Slot | null) => void; onNearSet: (ids: Set<string>) => void; onOpen: (s: Slot) => void
}) {
  const { camera, gl } = useThree()
  const keys = useRef(new Set<string>())
  const vel = useRef({ x: 0, z: 0, yaw: 0 })
  const look = useRef({ yaw: Math.PI, pitch: 0 })
  const nearest = useRef<Slot | null>(null)
  const tick = useRef(9)
  const lastId = useRef<string | null>(null)
  const lastSet = useRef('')

  useEffect(() => {
    camera.rotation.order = 'YXZ'
    camera.position.set(startX, 1.65, -1.5)
    const el = gl.domElement
    const dn = (e: KeyboardEvent) => {
      if ((e.target as HTMLElement).closest?.('input,textarea')) return
      keys.current.add(e.code)
      if (e.code.startsWith('Arrow')) e.preventDefault()
    }
    const up = (e: KeyboardEvent) => { keys.current.delete(e.code) }
    let drag: { x: number; y: number; moved: number } | null = null
    const pd = (e: PointerEvent) => { drag = { x: e.clientX, y: e.clientY, moved: 0 }; el.setPointerCapture?.(e.pointerId) }
    const pm = (e: PointerEvent) => {
      const locked = document.pointerLockElement === el
      if (!drag && !locked) return
      const dx = locked ? e.movementX : e.clientX - (drag?.x ?? 0)
      const dy = locked ? e.movementY : e.clientY - (drag?.y ?? 0)
      if (drag) { drag.x = e.clientX; drag.y = e.clientY; drag.moved += Math.abs(dx) + Math.abs(dy) }
      look.current.yaw -= dx * 0.0042
      look.current.pitch = Math.max(-1.2, Math.min(1.2, look.current.pitch - dy * 0.0042))
    }
    const pu = () => { if (drag && drag.moved < 6 && nearest.current) onOpen(nearest.current); drag = null }
    const dbl = () => { el.requestPointerLock?.() }
    const blur = () => keys.current.clear()
    window.addEventListener('keydown', dn); window.addEventListener('keyup', up); window.addEventListener('blur', blur)
    el.addEventListener('pointerdown', pd); el.addEventListener('pointermove', pm); el.addEventListener('pointerup', pu); el.addEventListener('dblclick', dbl)
    return () => {
      window.removeEventListener('keydown', dn); window.removeEventListener('keyup', up); window.removeEventListener('blur', blur)
      el.removeEventListener('pointerdown', pd); el.removeEventListener('pointermove', pm); el.removeEventListener('pointerup', pu); el.removeEventListener('dblclick', dbl)
    }
  }, [camera, gl, startX, onOpen])

  const rects = useMemo(() => aisles.flatMap((a) => [
    [a.x - 3.5, a.x - AISLE_HALF + 0.1, Z0 - 0.8, a.z1 + 0.8], [a.x + AISLE_HALF - 0.1, a.x + 3.5, Z0 - 0.8, a.z1 + 0.8],
  ] as [number, number, number, number][]), [aisles])
  const blocked = (x: number, z: number) => rects.some(([a, b, c, d]) => x > a && x < b && z > c && z < d)

  useFrame((_, dtRaw) => {
    const dt = Math.min(dtRaw, 0.05), k = keys.current, v = vel.current, L = look.current
    const fwd = (k.has('KeyW') || k.has('ArrowUp') ? 1 : 0) - (k.has('KeyS') || k.has('ArrowDown') ? 1 : 0)
    const str = (k.has('KeyD') ? 1 : 0) - (k.has('KeyA') ? 1 : 0)
    const turn = (k.has('ArrowLeft') ? 1 : 0) - (k.has('ArrowRight') ? 1 : 0)
    const sp = k.has('ShiftLeft') || k.has('ShiftRight') ? 5.5 : 3
    const a = 1 - Math.exp(-7 * dt)
    v.x += (str * sp - v.x) * a; v.z += (fwd * sp - v.z) * a; v.yaw += (turn * 1.7 - v.yaw) * a
    L.yaw += v.yaw * dt
    const sy = Math.sin(L.yaw), cy = Math.cos(L.yaw)
    const dx = (-sy * v.z + cy * v.x) * dt, dz = (-cy * v.z - sy * v.x) * dt
    const p = camera.position
    const nx = Math.max(-bounds.x, Math.min(bounds.x, p.x + dx)), nz = Math.max(bounds.z0, Math.min(bounds.z1, p.z + dz))
    if (!blocked(nx, p.z)) p.x = nx
    if (!blocked(p.x, nz)) p.z = nz
    p.y = 1.65 + Math.sin(performance.now() * 0.009) * 0.012 * Math.min(1, Math.hypot(v.x, v.z) / 3)
    camera.rotation.set(L.pitch, L.yaw, 0)

    tick.current += dt
    if (tick.current < 0.15) return
    tick.current = 0
    const fx = -sy, fz = -cy
    let best: Slot | null = null, bd = PICK_DIST
    const near = new Set<string>()
    for (const s of slots) {
      const ox = s.pos.x - p.x, oz = s.pos.z - p.z, d = Math.hypot(ox, oz)
      if (d < NEAR_TEX) near.add(s.game.id)
      if (d < bd && (ox * fx + oz * fz) / (d || 1) > 0.35) { bd = d; best = s }
    }
    nearest.current = best
    const sig = [...near].sort().join(',')
    if (sig !== lastSet.current) { lastSet.current = sig; onNearSet(near) }
    if ((best?.game.id ?? null) !== lastId.current) { lastId.current = best?.game.id ?? null; onNear(best) }
  })
  return null
}

function noiseUrl() {
  const c = document.createElement('canvas'); c.width = c.height = 128
  const x = c.getContext('2d')!, img = x.createImageData(128, 128)
  for (let i = 0; i < img.data.length; i += 4) { const v = Math.random() * 255; img.data[i] = img.data[i + 1] = img.data[i + 2] = v; img.data[i + 3] = 38 }
  x.putImageData(img, 0, 0)
  return c.toDataURL()
}

export default function Arcade() {
  const { games, loading, error } = useCatalog()
  const nav = useNavigate()
  const { slots, aisles } = useMemo(() => layout(games), [games])
  const [near, setNear] = useState<Slot | null>(null)
  const [nearIds, setNearIds] = useState<Set<string>>(new Set())
  const [dpr, setDpr] = useState(1.5)
  const grain = useMemo(noiseUrl, [])
  const nearRef = useRef<Slot | null>(null)
  nearRef.current = near
  const open = useMemo(() => (s: Slot) => nav(`/game/${s.game.id}`), [nav])

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => { if (e.key === 'Enter' && nearRef.current) open(nearRef.current) }
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  }, [open])

  if (error) return <ErrorBox message={error} />
  if (loading || !slots.length) return <Loading label="Building arcade" />

  const halfW = (CATEGORIES.length * AISLE_SPACING) / 2 + 2
  const maxZ = Math.max(...aisles.map((a) => a.z1)) + 4
  const bounds = { x: halfW - 0.6, z0: -5.5, z1: maxZ - 0.6 }

  return (
    <div className="relative h-[calc(100vh-57px)] min-h-[420px] w-full touch-none overflow-hidden bg-black">
      <Canvas dpr={[1, dpr]} frameloop="always" camera={{ fov: 70, near: 0.1, far: 70 }} gl={{ antialias: true, powerPreference: 'high-performance' }}
        aria-label="3D arcade. Drag to look, W A S D or arrow keys to walk, Enter to open the nearest game.">
        <PerformanceMonitor onDecline={() => setDpr(1)} onIncline={() => setDpr(1.5)} />
        <AdaptiveDpr pixelated />
        <color attach="background" args={[FOG]} />
        <fogExp2 attach="fog" args={[FOG, 0.06]} />
        <ambientLight intensity={0.4} color="#ffb98a" />
        <hemisphereLight args={['#8a78c8', '#1a0e12', 0.35]} />
        <Suspense fallback={null}>
          <Room halfW={halfW} z0={-6} z1={maxZ} />
          {aisles.map((a) => <AisleSign key={a.cat} aisle={a} />)}
          <Cabinets slots={slots} near={nearIds} />
          <Smoke />
          <Lights aisles={aisles} />
          <Walker slots={slots} aisles={aisles} startX={aisles[0].x} bounds={bounds} onNear={setNear} onNearSet={setNearIds} onOpen={open} />
        </Suspense>
      </Canvas>

      <div aria-hidden="true" className="pointer-events-none absolute inset-0" style={{ background: 'radial-gradient(ellipse at center, transparent 45%, rgba(0,0,0,.75) 100%)' }} />
      <div aria-hidden="true" className="grain pointer-events-none absolute -inset-16 opacity-40 mix-blend-overlay" style={{ backgroundImage: `url(${grain})` }} />

      <div className="pointer-events-none absolute inset-x-0 bottom-4 flex flex-col items-center gap-2 px-4">
        {near && (
          <div className="glass fade-up pointer-events-auto max-w-xs rounded-2xl p-3 text-center" role="status" style={{ borderColor: near.color, boxShadow: `0 0 24px -8px ${near.color}` }}>
            <p className="text-[10px] font-bold uppercase tracking-widest" style={{ color: near.color }}>{categoryLabel(near.game.category)}</p>
            <p className="font-display text-lg leading-tight">{shortTitle(near.game.title)}</p>
            <p className="text-xs text-zinc-400">{[near.game.year, near.game.maker].filter(Boolean).join(' · ')}</p>
            <button className="btn btn-primary mt-2 !px-4 !py-1.5 !text-xs" onClick={() => open(near)}>Open (Enter)</button>
          </div>
        )}
        <p className="text-center text-[11px] text-zinc-400">Drag to look · WASD / arrows to walk · Shift to run · double-click for mouse look</p>
      </div>
    </div>
  )
}
