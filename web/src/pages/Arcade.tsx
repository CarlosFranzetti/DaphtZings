import { Suspense, useCallback, useEffect, useMemo, useRef, useState } from 'react'
import { Canvas, useThree } from '@react-three/fiber'
import { AdaptiveDpr, PerformanceMonitor } from '@react-three/drei'
import { useNavigate } from 'react-router-dom'
import { useCatalog } from '../lib/data'
import { factsLine, shortTitle } from '../lib/catalog'
import { actions, useUserData } from '../lib/userData'
import { categoryLabel } from '../lib/categories'
import { ErrorBox, Loading } from '../components/Status'
import { Cabinets } from '../arcade/Cabinets'
import { Atmosphere, Lights } from '../arcade/Fx'
import { FpsProbe, Joystick, Minimap } from '../arcade/Hud'
import { Patrons } from '../arcade/Patrons'
import { Env, PostFx } from '../arcade/PostFx'
import { carpet, ceiling, floorTile, lensTexture, setSurfaceQuality, wall } from '../arcade/surfaces'
import { QUALITY, QUALITY_IDS, QUALITY_KEY, initialQuality, type QualityId } from '../arcade/quality'
import { Warmup } from '../arcade/Warmup'
import { WatchOverlay } from '../arcade/WatchOverlay'
import { useWatchMode } from '../arcade/useWatchMode'
import { Room } from '../arcade/Room'
import { Walker, type NavApi } from '../arcade/Walker'
import { WATCH } from '../arcade/watch'
import { BOOTH, CONC, FOG, buildWorld, type Slot } from '../arcade/world'

/** Adaptive resolution: PerformanceMonitor drops the pixel ratio to 1 (and regresses AdaptiveDpr) when the frame rate dips; the quality preset sets the cap. */
function Perf({ setBackoff }: { setBackoff: (b: boolean) => void }) {
  const regress = useThree((s) => s.performance.regress)
  return (
    <>
      <PerformanceMonitor flipflops={3} onDecline={() => { setBackoff(true); regress() }} onIncline={() => setBackoff(false)} onFallback={() => setBackoff(true)} />
      <AdaptiveDpr pixelated />
    </>
  )
}

/** Heavy one-off texture generation, one step per task (cached by surfaces.ts, so Room's own calls are then instant). */
const PRE: (() => void)[] = [() => { carpet() }, () => { floorTile(); lensTexture() }, () => { wall() }, () => { ceiling() }]

const storedQuality = (): string | null => { try { return localStorage.getItem(QUALITY_KEY) } catch { return null } }

export default function Arcade() {
  const { games, loading, error } = useCatalog()
  const nav = useNavigate()
  const world = useMemo(() => (games.length ? buildWorld(games) : null), [games])
  const [near, setNear] = useState<Slot | null>(null)
  const [backoff, setBackoff] = useState(false)
  const debug = useMemo(() => new URLSearchParams(window.location.search).has('debug') || window.location.hash.includes('debug'), [])
  const touch = useMemo(() => window.matchMedia?.('(pointer: coarse)').matches || navigator.maxTouchPoints > 0, [])
  const low = useMemo(() => touch || window.innerWidth < 700, [touch])
  const [quality, setQualityState] = useState<QualityId>(() => initialQuality(storedQuality(), touch || window.innerWidth < 700))
  const spec = QUALITY[quality]
  const setQuality = (q: QualityId) => { setQualityState(q); try { localStorage.setItem(QUALITY_KEY, q) } catch { /* private mode */ } }
  const user = useUserData()
  setSurfaceQuality(low) // before any surface is generated (no-op afterwards)
  const fpsRef = useRef<HTMLDivElement>(null)
  const nearRef = useRef<Slot | null>(null)
  nearRef.current = near
  const navApi = useRef<NavApi | null>(null)
  const open = useMemo(() => (s: Slot) => nav(`/game/${s.game.id}`), [nav])

  const [toast, setToast] = useState<string | null>(null)
  const toastTimer = useRef(0)
  const showToast = useCallback((m: string) => { setToast(m); window.clearTimeout(toastTimer.current); toastTimer.current = window.setTimeout(() => setToast(null), 3800) }, [])
  useEffect(() => () => window.clearTimeout(toastTimer.current), [])
  const { watch, begin, close, cycle, toggleMode, onPhase } = useWatchMode(navApi, showToast)
  const watchRef = useRef(watch)
  watchRef.current = watch

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (watchRef.current || e.ctrlKey || e.metaKey || e.altKey) return // watch mode has its own keys
      const t = e.target as HTMLElement
      if (t.closest?.('input,textarea,select,[contenteditable="true"]')) return
      if (e.key === 'Enter' && nearRef.current && !t.closest?.('select,button')) open(nearRef.current)
      else if (e.key.toLowerCase() === 'v') { e.preventDefault(); void begin(nearRef.current) }
    }
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  }, [open, begin])

  // while the player fills the whole view the 3D scene is hidden behind it: stop rendering it so the video gets the whole GPU
  const covered = !!watch && watch.phase === 'on' && watch.mode === 'fill' && watch.grown && !watch.closing
  const [paused, setPaused] = useState(false)
  useEffect(() => {
    if (!covered) { setPaused(false); return }
    const id = window.setTimeout(() => setPaused(true), WATCH.GROW * 1000 + 150)
    return () => window.clearTimeout(id)
  }, [covered])
  const watching = !!watch

  // Build the scene in stages so the browser can paint between the heavy texture-generation steps; nothing is drawn until everything is
  // built, uploaded and compiled (Warmup), so there is no hitch from texture generation or upload once the first frame appears.
  const [stage, setStage] = useState(0)
  const STAGES = PRE.length + 4 // generate surfaces, then Room, Cabinets, Patrons, the rest + warm-up
  useEffect(() => {
    if (stage >= STAGES || !world) return
    const id = window.setTimeout(() => { PRE[stage]?.(); setStage((s) => s + 1) }, 24)
    return () => window.clearTimeout(id)
  }, [stage, world])
  const ready = stage >= STAGES
  const warmed = useCallback(() => setStage(STAGES), [])

  if (error) return <ErrorBox message={error} />
  if (loading || !world) return <Loading label="Building arcade" />

  const goto = (v: string) => {
    if (v === 'entrance') navApi.current?.glideTo(0, 1.2, Math.PI)
    else if (v === 'booth') navApi.current?.glideTo(BOOTH.x, 3.4, Math.PI)
    else { const a = world.aisles[Number(v)]; if (a) navApi.current?.glideTo(a.side * (CONC + 2.8), a.zc, a.side > 0 ? -Math.PI / 2 : Math.PI / 2) }
  }

  return (
    <div className="relative h-[calc(100vh-57px)] min-h-[420px] w-full touch-none select-none overflow-hidden bg-black">
      <Canvas dpr={[1, backoff ? 1 : spec.dpr]} frameloop={ready && !paused ? 'always' : 'never'} camera={{ fov: 70, near: 0.1, far: 70, position: [0, 1.65, 1.2] }} gl={{ antialias: false, powerPreference: 'high-performance' }}
        aria-label="3D arcade. Drag to turn, W A S D to walk, Q E to turn, Enter to open the nearest game, V to watch its videos.">
        <Perf setBackoff={setBackoff} />
        <color attach="background" args={[FOG]} />
        <fogExp2 attach="fog" args={[FOG, 0.034]} />
        <Suspense fallback={null}>
          {stage >= PRE.length + 1 && <Room world={world} slots={world.slots} />}
          {stage >= PRE.length + 2 && <Cabinets slots={world.slots} low={low} shadows={spec.shadows} />}
          {stage >= PRE.length + 3 && <Patrons key={spec.patrons} world={world} low={low} count={spec.patrons} shadows={spec.shadows} />}
          {stage >= PRE.length + 4 && (
            <>
              <Atmosphere factor={spec.particles} />
              <Lights world={world} />
              <Env />
              <Walker world={world} navApi={navApi} onNear={setNear} onOpen={open} onWatch={onPhase} />
              <PostFx />
              {debug && <FpsProbe target={fpsRef} />}
              <Warmup onDone={warmed} />
            </>
          )}
        </Suspense>
      </Canvas>

      {!ready && <div role="status" className="absolute inset-0 z-10 flex items-center justify-center bg-[#0b0716] text-sm text-zinc-300">Building arcade… {Math.min(stage, STAGES - 1) + 1} / {STAGES}</div>}
      {debug && <div ref={fpsRef} className="pointer-events-none absolute right-2 top-2 rounded bg-black/70 px-2 py-1 font-mono text-[11px] text-lime-300">-- fps</div>}

      {!watching && (
        <div className={`pointer-events-none absolute left-3 flex flex-col items-start gap-2 ${touch ? 'top-3' : 'bottom-3'}`}>
          <div className="pointer-events-auto flex flex-wrap items-center gap-2 text-xs text-zinc-200">
            <label className="flex items-center gap-2">
              <span className="sr-only sm:not-sr-only">Go to</span>
              <select className="glass rounded-full bg-black/60 px-3 py-1.5 text-xs text-white" value="" onChange={(e) => goto(e.target.value)} aria-label="Go to aisle">
                <option value="" disabled>Go to aisle…</option>
                <option value="entrance">Entrance</option>
                <option value="booth">Prize counter</option>
                {world.aisles.map((a, i) => <option key={a.id} value={i}>{a.label} ({a.count})</option>)}
              </select>
            </label>
            <label className="flex items-center gap-2">
              <span className="sr-only sm:not-sr-only">Quality</span>
              <select className="glass rounded-full bg-black/60 px-3 py-1.5 text-xs text-white" value={quality} onChange={(e) => setQuality(e.target.value as QualityId)} aria-label="Quality">
                {QUALITY_IDS.map((q) => <option key={q} value={q}>{QUALITY[q].label}</option>)}
              </select>
            </label>
          </div>
          <Minimap world={world} navApi={navApi} />
        </div>
      )}
      {touch && !watching && <Joystick />}

      {!watching && (
        <div className={`pointer-events-none absolute inset-x-0 flex flex-col items-center gap-2 px-4 ${touch ? 'bottom-36' : 'bottom-3'}`}>
          {near && (
            <div className="glass fade-up pointer-events-auto max-w-xs rounded-2xl p-3 text-center" role="status" style={{ borderColor: near.scheme.b, boxShadow: `0 0 24px -8px ${near.scheme.b}` }}>
              <p className="text-[10px] font-bold uppercase tracking-widest" style={{ color: near.color }}>{categoryLabel(near.game.category)}</p>
              <p className="font-display text-lg leading-tight">{shortTitle(near.game.title)}</p>
              <p className="text-xs text-zinc-400">{[near.game.year, near.game.maker].filter(Boolean).join(' · ')}</p>
              {factsLine(near.game) && <p className="text-[11px] text-zinc-500">{factsLine(near.game)}</p>}
              <div className="mt-2 flex items-center justify-center gap-2">
                <button className="btn btn-primary !px-4 !py-1.5 !text-xs" onClick={() => open(near)}>Open (Enter)</button>
                <button className="btn btn-ghost !px-3 !py-1.5 !text-xs" onClick={() => void begin(near)} aria-label={`Watch videos for ${near.game.title} (V)`}>▶ Watch (V)</button>
                <button className="btn btn-ghost !px-2.5 !py-1.5 !text-sm" onClick={() => actions.toggleFavorite(near.game.id)} aria-pressed={user.favorites.has(near.game.id)} aria-label={user.favorites.has(near.game.id) ? 'Remove from favorites' : 'Add to favorites'} style={user.favorites.has(near.game.id) ? { color: '#fb7185' } : undefined}>{user.favorites.has(near.game.id) ? '♥' : '♡'}</button>
              </div>
            </div>
          )}
          <p className="hidden text-center text-[11px] text-zinc-300 sm:block">Drag or ← → / Q E to turn · W S to walk · A D to strafe · V to watch videos at a cabinet · follow the floor arrows into an aisle</p>
          {touch && <p className="text-center text-[11px] text-zinc-300 sm:hidden">Left stick to walk · drag the right side to look</p>}
        </div>
      )}

      {watch && watch.phase === 'on' && watch.rect && <WatchOverlay state={watch} onClose={close} onCycle={cycle} onToggle={toggleMode} />}
      {watch && watch.phase === 'in' && (
        <div className="pointer-events-none absolute inset-x-0 bottom-3 flex justify-center"><button className="btn btn-ghost pointer-events-auto !px-4 !py-1.5 !text-xs" onClick={close} aria-label="Cancel (V or Esc)">✕ Cancel</button></div>
      )}
      {toast && <div role="status" className="glass fade-up pointer-events-none absolute left-1/2 top-4 z-30 max-w-[90%] -translate-x-1/2 rounded-full px-4 py-2 text-center text-sm text-white">{toast}</div>}
    </div>
  )
}
