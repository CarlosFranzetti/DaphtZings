import { Suspense, useEffect, useLayoutEffect, useMemo, useRef, useState } from 'react'
import { Canvas, useFrame, useThree } from '@react-three/fiber'
import { PointerLockControls } from '@react-three/drei'
import * as THREE from 'three'
import { useNavigate } from 'react-router-dom'
import { useCatalog } from '../lib/data'
import { defaultOrder, shortTitle } from '../lib/catalog'
import { CATEGORIES, categoryColor, categoryLabel } from '../lib/categories'
import { drawMarquee } from '../lib/art'
import type { Category, Game } from '../lib/types'
import { ErrorBox, Loading } from '../components/Status'

const AISLE_SPACING = 7
const ROW_X = 1.9
const SLOT = 1.2 // 0.7 m cabinet + 0.5 m gap
const Z0 = 1
const NEAR_TEX = 16 // lazy texture radius
const PICK_DIST = 3.2

interface Slot { game: Game; pos: THREE.Vector3; rotY: number; color: string }
interface Aisle { cat: Category; x: number; count: number; z1: number }

function layout(games: Game[]) {
  const ordered = defaultOrder(games, CATEGORIES.map((c) => c.id))
  const slots: Slot[] = []
  const aisles: Aisle[] = []
  CATEGORIES.forEach((c, k) => {
    const inCat = ordered.filter((g) => g.category === c.id)
    if (!inCat.length) return
    const ax = (k - (CATEGORIES.length - 1) / 2) * AISLE_SPACING
    const perSide = Math.ceil(inCat.length / 2)
    inCat.forEach((g, n) => {
      const left = n % 2 === 0
      const row = Math.floor(n / 2)
      slots.push({ game: g, pos: new THREE.Vector3(ax + (left ? -ROW_X : ROW_X), 0, Z0 + row * SLOT), rotY: left ? Math.PI / 2 : -Math.PI / 2, color: c.color })
    })
    aisles.push({ cat: c.id, x: ax, count: inCat.length, z1: Z0 + perSide * SLOT })
  })
  return { slots, aisles }
}

// ---- shared resources (module-level so they survive remounts) ----
const marqueeTex = new Map<string, THREE.CanvasTexture>()
const marqueeMat = new Map<string, THREE.MeshBasicMaterial>()
const blankMat = new Map<string, THREE.MeshBasicMaterial>()
const screenMat = new Map<string, THREE.MeshBasicMaterial>()

function blankMarquee(color: string) {
  let m = blankMat.get(color)
  if (!m) { m = new THREE.MeshBasicMaterial({ color: new THREE.Color(color).multiplyScalar(0.35), toneMapped: false }); blankMat.set(color, m) }
  return m
}
function marqueeMaterial(g: Game) {
  let m = marqueeMat.get(g.id)
  if (!m) {
    const c = document.createElement('canvas'); c.width = 256; c.height = 80
    drawMarquee(c.getContext('2d')!, 256, 80, g)
    const t = new THREE.CanvasTexture(c); t.colorSpace = THREE.SRGBColorSpace; t.anisotropy = 4
    marqueeTex.set(g.id, t)
    m = new THREE.MeshBasicMaterial({ map: t, toneMapped: false })
    marqueeMat.set(g.id, m)
  }
  return m
}

function screenMaterial(g: Game) {
  let m = screenMat.get(g.id)
  if (!m) {
    const c = document.createElement('canvas'); c.width = 256; c.height = 196
    const x = c.getContext('2d')!
    drawMarquee(x, 256, 196, g)
    const t = new THREE.CanvasTexture(c); t.colorSpace = THREE.SRGBColorSpace; t.anisotropy = 4
    m = new THREE.MeshBasicMaterial({ map: t, toneMapped: false })
    screenMat.set(g.id, m)
  }
  return m
}
const darkScreen = new THREE.MeshBasicMaterial({ color: '#0b2a2e', toneMapped: false })

function canvasTexture(w: number, h: number, draw: (ctx: CanvasRenderingContext2D) => void, repeat?: [number, number]) {
  const c = document.createElement('canvas'); c.width = w; c.height = h
  draw(c.getContext('2d')!)
  const t = new THREE.CanvasTexture(c); t.colorSpace = THREE.SRGBColorSpace
  if (repeat) { t.wrapS = t.wrapT = THREE.RepeatWrapping; t.repeat.set(...repeat) }
  t.anisotropy = 8
  return t
}

function Floor({ w, d, cz }: { w: number; d: number; cz: number }) {
  const tex = useMemo(() => canvasTexture(256, 256, (x) => {
    x.fillStyle = '#0a0b16'; x.fillRect(0, 0, 256, 256)
    x.strokeStyle = '#1b2040'; x.lineWidth = 2
    for (let i = -256; i < 512; i += 64) { x.beginPath(); x.moveTo(i, 0); x.lineTo(i + 256, 256); x.stroke(); x.beginPath(); x.moveTo(i + 256, 0); x.lineTo(i, 256); x.stroke() }
    const r = (n: number) => (Math.sin(n * 12.9898) * 43758.5453) % 1
    for (let i = 0; i < 90; i++) { x.fillStyle = i % 9 === 0 ? '#22d3ee55' : i % 7 === 0 ? '#d946ef44' : '#ffffff14'; x.fillRect(Math.abs(r(i)) * 256, Math.abs(r(i + 99)) * 256, 3, 3) }
  }, [w / 3, d / 3]), [w, d])
  useEffect(() => () => tex.dispose(), [tex])
  return (
    <mesh rotation-x={-Math.PI / 2} position={[0, 0, cz]}>
      <planeGeometry args={[w, d]} />
      <meshLambertMaterial map={tex} />
    </mesh>
  )
}

function Room({ halfW, z0, z1 }: { halfW: number; z0: number; z1: number }) {
  const len = z1 - z0, cz = (z0 + z1) / 2
  const wall = <meshLambertMaterial color="#070811" />
  const strips: [string, number][] = [['#22d3ee', 0.35], ['#d946ef', 3.2]]
  return (
    <group>
      <mesh position={[-halfW, 2, cz]}><boxGeometry args={[0.3, 4, len]} />{wall}</mesh>
      <mesh position={[halfW, 2, cz]}><boxGeometry args={[0.3, 4, len]} />{wall}</mesh>
      <mesh position={[0, 2, z0]}><boxGeometry args={[halfW * 2, 4, 0.3]} />{wall}</mesh>
      <mesh position={[0, 2, z1]}><boxGeometry args={[halfW * 2, 4, 0.3]} />{wall}</mesh>
      {strips.map(([c, y]) => (
        <group key={y}>
          {[-1, 1].map((sd) => <mesh key={sd} position={[sd * (halfW - 0.17), y, cz]}><boxGeometry args={[0.04, 0.06, len]} /><meshBasicMaterial color={c} toneMapped={false} /></mesh>)}
          <mesh position={[0, y, z1 - 0.17]}><boxGeometry args={[halfW * 2, 0.06, 0.04]} /><meshBasicMaterial color={c} toneMapped={false} /></mesh>
          <mesh position={[0, y, z0 + 0.17]}><boxGeometry args={[halfW * 2, 0.06, 0.04]} /><meshBasicMaterial color={c} toneMapped={false} /></mesh>
        </group>
      ))}
      <mesh position={[0, 4, cz]} rotation-x={Math.PI / 2}><planeGeometry args={[halfW * 2, len]} /><meshBasicMaterial color="#04050a" /></mesh>
    </group>
  )
}

function AisleSign({ aisle, cz }: { aisle: Aisle; cz: number }) {
  const color = categoryColor(aisle.cat)
  const tex = useMemo(() => canvasTexture(512, 128, (x) => {
    x.fillStyle = '#05060a'; x.fillRect(0, 0, 512, 128)
    x.strokeStyle = color; x.lineWidth = 8; x.strokeRect(6, 6, 500, 116)
    x.shadowColor = color; x.shadowBlur = 24; x.fillStyle = '#fff'
    x.font = '900 52px Rubik, Exo 2, sans-serif'; x.textAlign = 'center'; x.textBaseline = 'middle'
    x.fillText(categoryLabel(aisle.cat).toUpperCase(), 256, 56)
    x.font = '700 26px Exo 2, sans-serif'; x.fillStyle = color; x.fillText(`${aisle.count} games`, 256, 100)
  }), [aisle, color])
  useEffect(() => () => tex.dispose(), [tex])
  const mid = (1 + aisle.z1) / 2
  return (
    <>
      <group position={[aisle.x, 3.0, cz]} rotation-y={Math.PI}>
        <mesh><planeGeometry args={[3.2, 0.8]} /><meshBasicMaterial map={tex} toneMapped={false} /></mesh>
      </group>
      <mesh position={[aisle.x, 3.95, mid]}><boxGeometry args={[0.08, 0.04, aisle.z1 - 1]} /><meshBasicMaterial color={color} toneMapped={false} /></mesh>
      <pointLight color={color} intensity={14} distance={16} decay={2} position={[aisle.x, 3.2, mid]} />
    </>
  )
}

type Part = { p: [number, number, number]; rx?: number; color: THREE.Color }

function Inst({ geometry, material, slots, parts }: { geometry: THREE.BufferGeometry; material: THREE.Material; slots: Slot[]; parts: (s: Slot) => Part[] }) {
  const ref = useRef<THREE.InstancedMesh>(null)
  const list = useMemo(() => slots.flatMap((s) => parts(s).map((pt) => ({ s, pt }))), [slots, parts])
  useLayoutEffect(() => {
    const m = ref.current
    if (!m) return
    const base = new THREE.Object3D(), loc = new THREE.Object3D()
    list.forEach(({ s, pt }, i) => {
      base.position.copy(s.pos); base.rotation.set(0, s.rotY, 0); base.scale.set(1, 1, 1); base.updateMatrix()
      loc.position.set(...pt.p); loc.rotation.set(pt.rx ?? 0, 0, 0); loc.scale.set(1, 1, 1); loc.updateMatrix()
      m.setMatrixAt(i, base.matrix.clone().multiply(loc.matrix)); m.setColorAt(i, pt.color)
    })
    m.instanceMatrix.needsUpdate = true
    if (m.instanceColor) m.instanceColor.needsUpdate = true
    m.computeBoundingSphere()
  }, [list])
  return <instancedMesh ref={ref} key={list.length} args={[geometry, material, list.length]} frustumCulled={false} />
}

const W = 0.7, H = 1.8, D = 0.8

function Cabinets({ slots, near, selected }: { slots: Slot[]; near: Set<string>; selected: Slot | null }) {
  const geo = useMemo(() => ({
    body: new THREE.BoxGeometry(W, H, D),
    panel: new THREE.BoxGeometry(W + 0.02, 0.07, 0.34),
    edge: new THREE.BoxGeometry(0.035, H, 0.035),
    stick: new THREE.CylinderGeometry(0.012, 0.012, 0.11, 8),
    ball: new THREE.SphereGeometry(0.03, 10, 8),
    button: new THREE.CylinderGeometry(0.022, 0.022, 0.015, 10),
    gun: new THREE.BoxGeometry(0.07, 0.09, 0.2),
    screen: new THREE.PlaneGeometry(0.55, 0.42),
    marquee: new THREE.PlaneGeometry(0.7, 0.22),
    bezel: new THREE.BoxGeometry(0.62, 0.5, 0.02),
    hl: new THREE.BoxGeometry(W + 0.2, H + 0.1, D + 0.2),
  }), [])
  const mat = useMemo(() => ({
    body: new THREE.MeshLambertMaterial({ color: '#ffffff' }),
    panel: new THREE.MeshLambertMaterial({ color: '#ffffff' }),
    edge: new THREE.MeshBasicMaterial({ color: '#ffffff', toneMapped: false }),
    chrome: new THREE.MeshLambertMaterial({ color: '#ffffff' }),
    bezel: new THREE.MeshLambertMaterial({ color: '#05060a' }),
    hl: new THREE.MeshBasicMaterial({ color: '#ffffff', wireframe: true, toneMapped: false }),
  }), [])
  useEffect(() => () => { Object.values(geo).forEach((g) => g.dispose()); Object.values(mat).forEach((m) => m.dispose()) }, [geo, mat])

  const col = (s: Slot, mix: number, mul = 1) => new THREE.Color('#171a2b').lerp(new THREE.Color(s.color), mix).multiplyScalar(mul)
  const partsBody = useMemo(() => (s: Slot): Part[] => [{ p: [0, H / 2, 0], color: col(s, 0.14) }], [])
  const partsPanel = useMemo(() => (s: Slot): Part[] => [{ p: [0, 1.0, 0.5], color: col(s, 0.22, 0.9) }], [])
  const partsEdge = useMemo(() => (s: Slot): Part[] => [-1, 1].map((sd) => ({ p: [sd * (W / 2), H / 2, D / 2 - 0.01] as [number, number, number], color: new THREE.Color(s.color) })), [])
  const white = useMemo(() => new THREE.Color('#d8dbe8'), [])
  const partsStick = useMemo(() => (s: Slot): Part[] => (s.game.controls === 'lightgun' ? [] : [{ p: [-0.14, 1.09, 0.5], color: white }]), [white])
  const partsBall = useMemo(() => (s: Slot): Part[] => (s.game.controls === 'lightgun' ? [] : [{ p: [-0.14, 1.17, 0.5], color: new THREE.Color('#f43f5e') }]), [])
  const partsGun = useMemo(() => (s: Slot): Part[] => (s.game.controls === 'lightgun' ? [{ p: [0, 1.08, 0.5], color: new THREE.Color(s.color) }] : []), [])
  const partsBtn = useMemo(() => (_s: Slot): Part[] => [0.05, 0.14, 0.23].map((x, i) => ({ p: [x, 1.045, 0.5 + (i === 1 ? -0.03 : 0.02)] as [number, number, number], color: new THREE.Color(['#facc15', '#22d3ee', '#f43f5e'][i]) })), [])

  return (
    <>
      <Inst geometry={geo.body} material={mat.body} slots={slots} parts={partsBody} />
      <Inst geometry={geo.panel} material={mat.panel} slots={slots} parts={partsPanel} />
      <Inst geometry={geo.edge} material={mat.edge} slots={slots} parts={partsEdge} />
      <Inst geometry={geo.stick} material={mat.chrome} slots={slots} parts={partsStick} />
      <Inst geometry={geo.ball} material={mat.chrome} slots={slots} parts={partsBall} />
      <Inst geometry={geo.gun} material={mat.chrome} slots={slots} parts={partsGun} />
      <Inst geometry={geo.button} material={mat.chrome} slots={slots} parts={partsBtn} />
      {slots.map((s) => {
        const isNear = near.has(s.game.id)
        return (
          <group key={s.game.id} position={s.pos} rotation-y={s.rotY}>
            <mesh geometry={geo.marquee} position={[0, 1.69, D / 2 + 0.005]} material={isNear ? marqueeMaterial(s.game) : blankMarquee(s.color)} />
            <mesh geometry={geo.bezel} position={[0, 1.38, D / 2 + 0.002]} rotation-x={-0.1745} material={mat.bezel} />
            <mesh geometry={geo.screen} position={[0, 1.38, D / 2 + 0.016]} rotation-x={-0.1745} material={isNear ? screenMaterial(s.game) : darkScreen} />
          </group>
        )
      })}
      {selected && <mesh geometry={geo.hl} material={mat.hl} position={[selected.pos.x, H / 2, selected.pos.z]} rotation-y={selected.rotY} />}
    </>
  )
}

function Walker({ slots, bounds, startX, onNear, onNearSet }: {
  slots: Slot[]; startX: number; bounds: { x: number; z0: number; z1: number }; onNear: (s: Slot | null) => void; onNearSet: (ids: Set<string>) => void
}) {
  const { camera } = useThree()
  const keys = useRef(new Set<string>())
  const tick = useRef(0)
  const last = useRef<string | null>(null)
  const lastSet = useRef('')
  useEffect(() => {
    camera.position.set(startX, 1.65, -1.2)
    camera.rotation.set(0, Math.PI, 0)
    const dn = (e: KeyboardEvent) => { keys.current.add(e.code) }
    const up = (e: KeyboardEvent) => { keys.current.delete(e.code) }
    window.addEventListener('keydown', dn); window.addEventListener('keyup', up)
    return () => { window.removeEventListener('keydown', dn); window.removeEventListener('keyup', up) }
  }, [camera, startX])

  // collision rectangles: cabinet rows
  const rects = useMemo(() => {
    const r: [number, number, number, number][] = []
    const byX = new Map<number, number>()
    slots.forEach((s) => { const k = Math.round(s.pos.x * 100); byX.set(k, Math.max(byX.get(k) ?? 0, s.pos.z)) })
    byX.forEach((zmax, k) => { const x = k / 100; r.push([x - 0.55, x + 0.55, Z0 - 0.6, zmax + 0.6]) })
    return r
  }, [slots])
  const blocked = (x: number, z: number) => rects.some(([a, b, c, d]) => x > a && x < b && z > c && z < d)

  const dir = useMemo(() => new THREE.Vector3(), [])
  useFrame((_, dt) => {
    const k = keys.current
    const speed = (k.has('ShiftLeft') || k.has('ShiftRight') ? 6 : 3.4) * Math.min(dt, 0.05)
    const f = (k.has('KeyW') || k.has('ArrowUp') ? 1 : 0) - (k.has('KeyS') || k.has('ArrowDown') ? 1 : 0)
    const s = (k.has('KeyD') ? 1 : 0) - (k.has('KeyA') ? 1 : 0)
    if (f || s) {
      camera.getWorldDirection(dir); dir.y = 0; dir.normalize()
      const nx = camera.position.x + (dir.x * f - dir.z * s) * speed
      const nz = camera.position.z + (dir.z * f + dir.x * s) * speed
      const cx = Math.max(-bounds.x, Math.min(bounds.x, nx))
      const cz = Math.max(bounds.z0, Math.min(bounds.z1, nz))
      if (!blocked(cx, camera.position.z)) camera.position.x = cx
      if (!blocked(camera.position.x, cz)) camera.position.z = cz
    }
    if (k.has('ArrowLeft')) camera.rotation.y += 1.8 * dt
    if (k.has('ArrowRight')) camera.rotation.y -= 1.8 * dt

    tick.current += dt
    if (tick.current < 0.2) return
    tick.current = 0
    const p = camera.position
    let best: Slot | null = null, bd = PICK_DIST * PICK_DIST
    const near = new Set<string>()
    for (const sl of slots) {
      const dx = sl.pos.x - p.x, dz = sl.pos.z - p.z, d2 = dx * dx + dz * dz
      if (d2 < NEAR_TEX * NEAR_TEX) near.add(sl.game.id)
      if (d2 < bd) { bd = d2; best = sl }
    }
    const sig = [...near].sort().join(',')
    if (sig !== lastSet.current) { lastSet.current = sig; onNearSet(near) }
    if ((best?.game.id ?? null) !== last.current) { last.current = best?.game.id ?? null; onNear(best) }
  })
  return null
}

export default function Arcade() {
  const { games, loading, error } = useCatalog()
  const nav = useNavigate()
  const { slots, aisles } = useMemo(() => layout(games), [games])
  const [near, setNear] = useState<Slot | null>(null)
  const [nearIds, setNearIds] = useState<Set<string>>(new Set())
  const [locked, setLocked] = useState(false)
  const nearRef = useRef<Slot | null>(null)
  nearRef.current = near

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => { if (e.key === 'Enter' && nearRef.current) nav(`/game/${nearRef.current.game.id}`) }
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  }, [nav])

  if (error) return <ErrorBox message={error} />
  if (loading || !slots.length) return <Loading label="Building arcade" />

  const halfW = (CATEGORIES.length * AISLE_SPACING) / 2 + 1
  const maxZ = Math.max(...aisles.map((a) => a.z1)) + 3
  const bounds = { x: halfW - 0.5, z0: -5.5, z1: maxZ - 0.5 }
  const depth = maxZ + 6
  const cz = (maxZ - 6) / 2

  return (
    <div className="relative h-[calc(100vh-57px)] min-h-[420px] w-full bg-black">
      <Canvas dpr={[1, 1.5]} camera={{ fov: 70, near: 0.1, far: 80, position: [aisles[0]?.x ?? 0, 1.65, -1.2] }} gl={{ antialias: true, powerPreference: 'high-performance' }}
        aria-label="3D arcade. Walk with WASD, look with the mouse, press Enter to open the nearest game."
        onClick={() => { if (locked && nearRef.current) nav(`/game/${nearRef.current.game.id}`) }}>
        <color attach="background" args={['#04050a']} />
        <fog attach="fog" args={['#04050a', 14, 46]} />
        <ambientLight intensity={0.55} />
        <hemisphereLight args={['#6677ff', '#110018', 0.5]} />
        <Suspense fallback={null}>
          <Floor w={halfW * 2} d={depth} cz={cz} />
          <Room halfW={halfW} z0={bounds.z0 - 0.5} z1={maxZ + 0.5} />
          {aisles.map((a) => <AisleSign key={a.cat} aisle={a} cz={-0.4} />)}
          <Cabinets slots={slots} near={nearIds} selected={near} />
          <Walker slots={slots} startX={aisles[0].x} bounds={bounds} onNear={setNear} onNearSet={setNearIds} />
        </Suspense>
        <PointerLockControls onLock={() => setLocked(true)} onUnlock={() => setLocked(false)} />
      </Canvas>

      <div className="pointer-events-none absolute inset-x-0 bottom-4 flex flex-col items-center gap-3 px-4">
        {near && (
          <div className="glass fade-up max-w-sm rounded-2xl p-4 text-center" role="status" style={{ borderColor: near.color, boxShadow: `0 0 28px -6px ${near.color}` }}>
            <p className="text-xs font-bold uppercase tracking-widest" style={{ color: near.color }}>{categoryLabel(near.game.category)}</p>
            <p className="font-display text-xl">{shortTitle(near.game.title)}</p>
            <p className="text-xs text-zinc-400">{[near.game.year, near.game.maker].filter(Boolean).join(' · ')}</p>
            <p className="mt-1 text-xs text-zinc-300">Press Enter {locked ? 'or click ' : ''}to open</p>
            {!locked && <button className="btn btn-primary pointer-events-auto mt-2 !py-1.5" onClick={() => nav(`/game/${near.game.id}`)}>Open game page</button>}
          </div>
        )}
        {!locked && (
          <div className="glass pointer-events-none rounded-full px-5 py-2 text-center text-xs text-zinc-200">
            Click the scene to look around · W A S D / arrows to walk · Shift to run · Esc to release the mouse
          </div>
        )}
      </div>
    </div>
  )
}
