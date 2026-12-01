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
const ROW_X = 1.8
const SLOT = 0.95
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
    x.fillStyle = '#07080f'; x.fillRect(0, 0, 256, 256)
    x.fillStyle = '#0d1020'; x.fillRect(0, 0, 128, 128); x.fillRect(128, 128, 128, 128)
    x.strokeStyle = '#22d3ee66'; x.lineWidth = 3; x.strokeRect(0, 0, 256, 256)
    x.strokeStyle = '#d946ef33'; x.lineWidth = 2; x.beginPath(); x.moveTo(0, 0); x.lineTo(256, 256); x.stroke()
    x.fillStyle = '#ffffff22'; for (let i = 0; i < 40; i++) x.fillRect(Math.random() * 256, Math.random() * 256, 2, 2)
  }, [w / 2, d / 2]), [w, d])
  useEffect(() => () => tex.dispose(), [tex])
  return (
    <mesh rotation-x={-Math.PI / 2} position={[0, 0, cz]}>
      <planeGeometry args={[w, d]} />
      <meshLambertMaterial map={tex} />
    </mesh>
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
  return (
    <group position={[aisle.x, 3.1, cz]} rotation-y={Math.PI}>
      <mesh><planeGeometry args={[4, 1]} /><meshBasicMaterial map={tex} toneMapped={false} /></mesh>
      <pointLight color={color} intensity={6} distance={9} position={[0, -0.5, 1]} />
    </group>
  )
}

function Cabinets({ slots, near, selected }: { slots: Slot[]; near: Set<string>; selected: Slot | null }) {
  const body = useRef<THREE.InstancedMesh>(null)
  const panel = useRef<THREE.InstancedMesh>(null)
  const screen = useRef<THREE.InstancedMesh>(null)
  const geo = useMemo(() => ({
    body: new THREE.BoxGeometry(0.82, 1.85, 0.7),
    panel: new THREE.BoxGeometry(0.84, 0.08, 0.34),
    screen: new THREE.PlaneGeometry(0.62, 0.46),
    marquee: new THREE.PlaneGeometry(0.8, 0.25),
    hl: new THREE.BoxGeometry(0.92, 1.95, 0.8),
  }), [])
  const mat = useMemo(() => ({
    body: new THREE.MeshLambertMaterial({ color: '#ffffff' }),
    panel: new THREE.MeshLambertMaterial({ color: '#ffffff' }),
    screen: new THREE.MeshBasicMaterial({
      toneMapped: false,
      map: canvasTexture(64, 64, (x) => { x.fillStyle = '#9fb'; x.fillRect(0, 0, 64, 64); x.fillStyle = '#0006'; for (let y = 0; y < 64; y += 4) x.fillRect(0, y, 64, 2) }),
    }),
    hl: new THREE.MeshBasicMaterial({ color: '#ffffff', wireframe: true, toneMapped: false }),
  }), [])

  useLayoutEffect(() => {
    const o = new THREE.Object3D(), c = new THREE.Color()
    slots.forEach((s, i) => {
      o.position.copy(s.pos); o.rotation.set(0, s.rotY, 0); o.updateMatrix()
      const m = o.matrix.clone()
      const set = (mesh: THREE.InstancedMesh | null, local: THREE.Vector3, col: THREE.Color) => {
        if (!mesh) return
        const l = new THREE.Matrix4().makeTranslation(local.x, local.y, local.z)
        mesh.setMatrixAt(i, m.clone().multiply(l)); mesh.setColorAt(i, col)
      }
      const base = new THREE.Color(s.color)
      set(body.current, new THREE.Vector3(0, 0.925, 0), c.set('#14172a').lerp(base, 0.18).clone())
      set(panel.current, new THREE.Vector3(0, 0.98, 0.42), base.clone().multiplyScalar(0.55))
      set(screen.current, new THREE.Vector3(0, 1.35, 0.355), base.clone().lerp(new THREE.Color('#ffffff'), 0.25).multiplyScalar(0.5))
    })
    for (const m of [body.current, panel.current, screen.current]) {
      if (!m) continue
      m.instanceMatrix.needsUpdate = true
      if (m.instanceColor) m.instanceColor.needsUpdate = true
      m.computeBoundingSphere()
    }
  }, [slots])

  useEffect(() => () => { Object.values(geo).forEach((g) => g.dispose()); Object.values(mat).forEach((m) => m.dispose()) }, [geo, mat])

  return (
    <>
      <instancedMesh ref={body} args={[geo.body, mat.body, slots.length]} frustumCulled={false} />
      <instancedMesh ref={panel} args={[geo.panel, mat.panel, slots.length]} frustumCulled={false} />
      <instancedMesh ref={screen} args={[geo.screen, mat.screen, slots.length]} frustumCulled={false} />
      {slots.map((s) => (
        <group key={s.game.id} position={s.pos} rotation-y={s.rotY}>
          <mesh geometry={geo.marquee} position={[0, 1.76, 0.355]} material={near.has(s.game.id) ? marqueeMaterial(s.game) : blankMarquee(s.color)} />
        </group>
      ))}
      {selected && <mesh geometry={geo.hl} material={mat.hl} position={[selected.pos.x, 0.975, selected.pos.z]} rotation-y={selected.rotY} />}
    </>
  )
}

function Walker({ slots, bounds, onNear, onNearSet }: {
  slots: Slot[]; bounds: { x: number; z0: number; z1: number }; onNear: (s: Slot | null) => void; onNearSet: (ids: Set<string>) => void
}) {
  const { camera } = useThree()
  const keys = useRef(new Set<string>())
  const tick = useRef(0)
  const last = useRef<string | null>(null)
  const lastSet = useRef('')
  useEffect(() => {
    camera.position.set(0, 1.6, -3.5)
    const dn = (e: KeyboardEvent) => { keys.current.add(e.code) }
    const up = (e: KeyboardEvent) => { keys.current.delete(e.code) }
    window.addEventListener('keydown', dn); window.addEventListener('keyup', up)
    return () => { window.removeEventListener('keydown', dn); window.removeEventListener('keyup', up) }
  }, [camera])

  // collision rectangles: cabinet rows
  const rects = useMemo(() => {
    const r: [number, number, number, number][] = []
    const byX = new Map<number, number>()
    slots.forEach((s) => { const k = Math.round(s.pos.x * 100); byX.set(k, Math.max(byX.get(k) ?? 0, s.pos.z)) })
    byX.forEach((zmax, k) => { const x = k / 100; r.push([x - 0.5, x + 0.5, Z0 - 0.6, zmax + 0.6]) })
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
      <Canvas dpr={[1, 1.5]} camera={{ fov: 70, near: 0.1, far: 80, position: [0, 1.6, -3.5] }} gl={{ antialias: true, powerPreference: 'high-performance' }}
        aria-label="3D arcade. Walk with WASD, look with the mouse, press Enter to open the nearest game."
        onClick={() => { if (locked && nearRef.current) nav(`/game/${nearRef.current.game.id}`) }}>
        <color attach="background" args={['#04050a']} />
        <fog attach="fog" args={['#04050a', 12, 42]} />
        <ambientLight intensity={0.9} />
        <hemisphereLight args={['#6677ff', '#110018', 0.7]} />
        <Suspense fallback={null}>
          <Floor w={halfW * 2} d={depth} cz={cz} />
          <mesh position={[0, 3.6, cz]} rotation-x={Math.PI / 2}><planeGeometry args={[halfW * 2, depth]} /><meshBasicMaterial color="#05060c" /></mesh>
          {aisles.map((a) => <AisleSign key={a.cat} aisle={a} cz={-1.5} />)}
          <Cabinets slots={slots} near={nearIds} selected={near} />
          <Walker slots={slots} bounds={bounds} onNear={setNear} onNearSet={setNearIds} />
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
