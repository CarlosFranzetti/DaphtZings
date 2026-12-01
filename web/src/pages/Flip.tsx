import { useCallback, useEffect, useMemo, useRef, useState } from 'react'
import { Link } from 'react-router-dom'
import { useCatalog } from '../lib/data'
import { defaultOrder, factsLine, shortTitle } from '../lib/catalog'
import { Heart } from '../components/Heart'
import { CATEGORIES, categoryColor, categoryLabel } from '../lib/categories'
import { Marquee } from '../components/Marquee'
import { PlayButton } from '../components/PlayButton'
import { ErrorBox, Loading } from '../components/Status'

const WINDOW = 7

export default function Flip() {
  const { games: all, loading, error } = useCatalog()
  const games = useMemo(() => defaultOrder(all, CATEGORIES.map((c) => c.id)), [all])
  const [i, setI] = useState(0)
  const go = useCallback((d: number) => setI((v) => Math.max(0, Math.min(games.length - 1, v + d))), [games.length])
  const drag = useRef<{ x: number; moved: boolean } | null>(null)
  const wheelAt = useRef(0)

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      const t = e.target as HTMLElement
      if (t.closest('input,textarea,select')) return
      if (e.key === 'ArrowRight') { go(1); e.preventDefault() }
      else if (e.key === 'ArrowLeft') { go(-1); e.preventDefault() }
      else if (e.key === 'Home') setI(0)
      else if (e.key === 'End') setI(games.length - 1)
    }
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  }, [go, games.length])

  if (error) return <ErrorBox message={error} />
  if (loading || !games.length) return <Loading label="Loading catalog" />
  const g = games[i]
  const color = categoryColor(g.category)

  const onWheel = (e: React.WheelEvent) => {
    const now = performance.now()
    if (now - wheelAt.current < 110) return
    const d = Math.abs(e.deltaX) > Math.abs(e.deltaY) ? e.deltaX : e.deltaY
    if (Math.abs(d) < 8) return
    wheelAt.current = now
    go(d > 0 ? 1 : -1)
  }

  return (
    <section className="relative isolate overflow-hidden" aria-label="Flip through games" style={{ ['--accent' as string]: color }}>
      <div aria-hidden="true" className="absolute inset-0 -z-10 transition-colors duration-700" style={{ background: `radial-gradient(70% 60% at 50% 35%, ${color}55 0%, transparent 70%), linear-gradient(#05060a, #05060a)`, filter: 'blur(30px)' }} />
      <div
        className="relative mx-auto h-[300px] max-w-7xl touch-pan-y select-none sm:h-[380px] lg:h-[440px]"
        style={{ perspective: '1300px' }}
        onWheel={onWheel}
        onPointerDown={(e) => { drag.current = { x: e.clientX, moved: false } }}
        onPointerMove={(e) => {
          const d = drag.current
          if (d && Math.abs(e.clientX - d.x) > 60) { go(e.clientX < d.x ? 1 : -1); d.x = e.clientX; d.moved = true }
        }}
        onPointerUp={() => { setTimeout(() => (drag.current = null), 0) }}
        onPointerLeave={() => (drag.current = null)}
        role="listbox"
        aria-label="Games"
        aria-activedescendant={`flip-${g.id}`}
      >
        {games.slice(Math.max(0, i - WINDOW), i + WINDOW + 1).map((game, k) => {
          const idx = Math.max(0, i - WINDOW) + k
          const off = idx - i
          const abs = Math.abs(off)
          const tx = off === 0 ? 0 : Math.sign(off) * (58 + (abs - 1) * 20)
          return (
            <button
              key={game.id}
              id={`flip-${game.id}`}
              role="option"
              aria-selected={off === 0}
              aria-label={`${game.title}${game.year ? `, ${game.year}` : ''}`}
              tabIndex={off === 0 ? 0 : -1}
              onClick={() => { if (!drag.current?.moved) setI(idx) }}
              className="absolute left-1/2 top-1/2 aspect-video w-[56%] max-w-[560px] cursor-pointer overflow-hidden rounded-2xl border-0 bg-transparent p-0 transition-all duration-500 ease-out sm:w-[44%]"
              style={{
                transform: `translate(-50%,-50%) translateX(${tx}%) translateZ(${off === 0 ? 120 : -abs * 90}px) rotateY(${off === 0 ? 0 : -Math.sign(off) * 52}deg) scale(${off === 0 ? 1.08 : 1})`,
                zIndex: 100 - abs,
                opacity: abs > WINDOW - 1 ? 0 : 1 - abs * 0.1,
                boxShadow: off === 0 ? `0 0 60px -6px ${categoryColor(game.category)}, 0 20px 50px rgba(0,0,0,.6)` : '0 10px 30px rgba(0,0,0,.6)',
              }}
            >
              <Marquee game={game} className="h-full w-full" label={false} />
            </button>
          )
        })}
      </div>

      <div className="mx-auto max-w-3xl px-4 pb-10 pt-4 text-center" aria-live="polite">
        <div key={g.id} className="fade-up">
          <span className="chip" style={{ color }}>
            <span className="h-2 w-2 rounded-full" style={{ background: color, boxShadow: `0 0 8px ${color}` }} />
            {categoryLabel(g.category)}
          </span>
          <h1 className="mt-3 text-3xl leading-tight sm:text-5xl" style={{ textShadow: `0 0 28px ${color}88` }}>{shortTitle(g.title)}</h1>
          <p className="mt-1 text-sm text-zinc-300">
            {[g.year, g.maker].filter(Boolean).join(' · ') || 'Year and maker unknown'}
          </p>
          {factsLine(g) && <p className="text-xs text-zinc-500">{factsLine(g)}</p>}
          <p className="mx-auto mt-3 max-w-xl text-sm text-zinc-400 [display:-webkit-box] [-webkit-box-orient:vertical] [-webkit-line-clamp:2] overflow-hidden">{g.summary}</p>
        </div>
        <div className="mt-5 flex flex-wrap items-center justify-center gap-3">
          <Link to={`/game/${g.id}`} className="btn btn-ghost">History</Link>
          <PlayButton id={g.id} accent={color} />
          <Heart id={g.id} title={shortTitle(g.title)} size="text-2xl" className="!h-11 !w-11 border border-white/15" />
        </div>
        <div className="mt-6 flex items-center justify-center gap-4 text-xs text-zinc-500">
          <button className="btn btn-ghost !px-3 !py-1.5" onClick={() => go(-1)} disabled={i === 0} aria-label="Previous game">←</button>
          <span>{i + 1} / {games.length} · use ← → keys, swipe or scroll</span>
          <button className="btn btn-ghost !px-3 !py-1.5" onClick={() => go(1)} disabled={i === games.length - 1} aria-label="Next game">→</button>
        </div>
      </div>
    </section>
  )
}
