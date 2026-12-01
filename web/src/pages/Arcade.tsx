import { Suspense, useEffect, useMemo, useRef, useState } from 'react'
import { Canvas, useThree } from '@react-three/fiber'
import { AdaptiveDpr, PerformanceMonitor } from '@react-three/drei'
import { useNavigate } from 'react-router-dom'
import { useCatalog } from '../lib/data'
import { shortTitle } from '../lib/catalog'
import { categoryLabel } from '../lib/categories'
import { ErrorBox, Loading } from '../components/Status'
import { Cabinets } from '../arcade/Cabinets'
import { Atmosphere, Lights } from '../arcade/Fx'
import { FpsProbe, Joystick, Minimap } from '../arcade/Hud'
import { Patrons } from '../arcade/Patrons'
import { Room } from '../arcade/Room'
import { Walker, type NavApi } from '../arcade/Walker'
import { BOOTH, CONC, FOG, buildWorld, type Slot } from '../arcade/world'

function noiseUrl() {
  const c = document.createElement('canvas'); c.width = c.height = 128
  const x = c.getContext('2d')!, img = x.createImageData(128, 128)
  for (let i = 0; i < img.data.length; i += 4) { const v = Math.random() * 255; img.data[i] = img.data[i + 1] = img.data[i + 2] = v; img.data[i + 3] = 30 }
  x.putImageData(img, 0, 0)
  return c.toDataURL()
}

/** Adaptive resolution: PerformanceMonitor lowers dpr (and regresses AdaptiveDpr) when the frame rate dips. */
function Perf({ setDpr }: { setDpr: (n: number) => void }) {
  const regress = useThree((s) => s.performance.regress)
  return (
    <>
      <PerformanceMonitor flipflops={3} onDecline={() => { setDpr(1); regress() }} onIncline={() => setDpr(1.25)} onFallback={() => setDpr(1)} />
      <AdaptiveDpr pixelated />
    </>
  )
}

export default function Arcade() {
  const { games, loading, error } = useCatalog()
  const nav = useNavigate()
  const world = useMemo(() => (games.length ? buildWorld(games) : null), [games])
  const [near, setNear] = useState<Slot | null>(null)
  const [dpr, setDpr] = useState(1.25)
  const grain = useMemo(noiseUrl, [])
  const debug = useMemo(() => new URLSearchParams(window.location.search).has('debug') || window.location.hash.includes('debug'), [])
  const touch = useMemo(() => window.matchMedia?.('(pointer: coarse)').matches || navigator.maxTouchPoints > 0, [])
  const low = useMemo(() => touch || window.innerWidth < 700, [touch])
  const fpsRef = useRef<HTMLDivElement>(null)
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
      <Canvas dpr={[1, dpr]} frameloop="always" camera={{ fov: 70, near: 0.1, far: 70, position: [0, 1.65, 1.2] }} gl={{ antialias: false, powerPreference: 'high-performance' }}
        aria-label="3D arcade. Drag to turn, W A S D to walk, Q E to turn, Enter to open the nearest game.">
        <Perf setDpr={setDpr} />
        <color attach="background" args={[FOG]} />
        <fogExp2 attach="fog" args={[FOG, 0.034]} />
        <Suspense fallback={null}>
          <Room world={world} slots={world.slots} />
          <Cabinets slots={world.slots} low={low} />
          <Patrons world={world} count={16} />
          <Atmosphere />
          <Lights world={world} />
          <Walker world={world} navApi={navApi} onNear={setNear} onOpen={open} />
          {debug && <FpsProbe target={fpsRef} />}
        </Suspense>
      </Canvas>

      <div aria-hidden="true" className="pointer-events-none absolute inset-0" style={{ background: 'radial-gradient(ellipse at center, transparent 45%, rgba(0,0,0,.7) 100%)' }} />
      <div aria-hidden="true" className="grain pointer-events-none absolute -inset-16 opacity-30 mix-blend-overlay" style={{ backgroundImage: `url(${grain})` }} />
      {debug && <div ref={fpsRef} className="pointer-events-none absolute right-2 top-2 rounded bg-black/70 px-2 py-1 font-mono text-[11px] text-lime-300">-- fps</div>}

      <div className={`pointer-events-none absolute left-3 flex flex-col items-start gap-2 ${touch ? 'top-3' : 'bottom-3'}`}>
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
      {touch && <Joystick />}

      <div className={`pointer-events-none absolute inset-x-0 flex flex-col items-center gap-2 px-4 ${touch ? 'bottom-36' : 'bottom-3'}`}>
        {near && (
          <div className="glass fade-up pointer-events-auto max-w-xs rounded-2xl p-3 text-center" role="status" style={{ borderColor: near.scheme.b, boxShadow: `0 0 24px -8px ${near.scheme.b}` }}>
            <p className="text-[10px] font-bold uppercase tracking-widest" style={{ color: near.color }}>{categoryLabel(near.game.category)}</p>
            <p className="font-display text-lg leading-tight">{shortTitle(near.game.title)}</p>
            <p className="text-xs text-zinc-400">{[near.game.year, near.game.maker].filter(Boolean).join(' · ')}</p>
            <button className="btn btn-primary mt-2 !px-4 !py-1.5 !text-xs" onClick={() => open(near)}>Open (Enter)</button>
          </div>
        )}
        <p className="hidden text-center text-[11px] text-zinc-300 sm:block">Drag or ← → / Q E to turn · W S to walk · A D to strafe · follow the floor arrows into an aisle</p>
        {touch && <p className="text-center text-[11px] text-zinc-300 sm:hidden">Left stick to walk · drag the right side to look</p>}
      </div>
    </div>
  )
}
