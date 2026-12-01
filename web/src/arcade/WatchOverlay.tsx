import { useEffect, useRef } from 'react'
import { embedUrl, watchUrl } from '../lib/video'
import type { WatchState } from './useWatchMode'
import { WATCH } from './watch'

const btn = 'inline-flex h-10 min-w-10 items-center justify-center rounded-full bg-white/10 px-3 text-sm font-bold text-white hover:bg-white/25 focus-visible:outline focus-visible:outline-2 focus-visible:outline-cyan-300 disabled:opacity-30'

/**
 * The YouTube player (official embedded iframe, autoplay) grows from the cabinet's projected screen rectangle to fill the arcade view
 * (CSS transition). A small strip stays at the bottom: title, index, prev/next, fill toggle, Watch on YouTube, close.
 */
export function WatchOverlay({ state, onClose, onCycle, onToggle }: { state: WatchState; onClose: () => void; onCycle: (d: number) => void; onToggle: () => void }) {
  const root = useRef<HTMLDivElement>(null)
  useEffect(() => { // keys reach the window handlers unless the iframe has focus
    const ae = document.activeElement as HTMLElement | null
    if (ae && ae !== document.body && ae.closest?.('select,input,textarea,button')) ae.blur()
    root.current?.focus({ preventScroll: true })
  }, [])
  const { items, index, mode, rect, grown, slot } = state
  const item = items[index]
  const fill = mode === 'fill' && grown
  const r = rect ?? { left: 0, top: 0, width: 320, height: 200 }
  const box = fill
    ? { left: '0px', top: '0px', width: '100%', height: `calc(100% - ${WATCH.STRIP_H}px)` }
    : { left: `${r.left}px`, top: `${r.top}px`, width: `${r.width}px`, height: `${r.height}px` }
  const t = `${WATCH.GROW}s cubic-bezier(.4,0,.2,1)`
  const many = items.length > 1
  return (
    <div ref={root} tabIndex={-1} role="dialog" aria-label={`Watching ${slot.game.title}`} className="pointer-events-none absolute inset-0 z-20 outline-none">
      <div
        className="pointer-events-auto absolute overflow-hidden bg-black"
        style={{ ...box, transition: `left ${t}, top ${t}, width ${t}, height ${t}, box-shadow ${t}`, boxShadow: fill ? 'none' : `0 0 24px -4px ${slot.scheme.b}` }}
      >
        {item.embeddable === false ? (
          <div className="flex h-full w-full flex-col items-center justify-center gap-3 p-4 text-center text-sm text-zinc-300">
            <p>The owner of this video doesn’t allow it to be played in other sites.</p>
            <a className="btn btn-ghost" href={watchUrl(item.id, item.start)} target="_blank" rel="noopener noreferrer">Watch on YouTube ↗</a>
          </div>
        ) : (
          <iframe
            key={`${item.user}-${item.id}-${item.start ?? 0}`}
            className="h-full w-full border-0"
            src={embedUrl(item.id, item.start, true)}
            title={item.title}
            referrerPolicy="strict-origin-when-cross-origin"
            allow="accelerometer; autoplay; clipboard-write; encrypted-media; gyroscope; picture-in-picture; web-share; fullscreen"
            allowFullScreen
          />
        )}
      </div>

      <div className="pointer-events-auto absolute inset-x-0 bottom-0 flex items-center gap-2 border-t border-white/15 bg-black/85 px-3 backdrop-blur" style={{ height: WATCH.STRIP_H }}>
        <div className="flex shrink-0 items-center gap-1">
          <button type="button" className={btn} onClick={() => onCycle(-1)} disabled={!many} aria-label="Previous video ([ or ←)">‹</button>
          <span className="min-w-[3.2rem] text-center text-xs tabular-nums text-zinc-300" aria-live="polite">{index + 1} / {items.length}</span>
          <button type="button" className={btn} onClick={() => onCycle(1)} disabled={!many} aria-label="Next video (] or →)">›</button>
        </div>
        <p className="min-w-0 flex-1 truncate text-sm" title={item.title}><span className="font-semibold">{item.title}</span><span className="hidden text-zinc-400 sm:inline"> · {slot.game.title}</span></p>
        <button type="button" className={btn} onClick={onToggle} aria-pressed={mode === 'fill'} aria-label={mode === 'fill' ? 'Show on the cabinet screen (F)' : 'Fill the view (F)'} title="F">{mode === 'fill' ? '▢' : '⛶'}<span className="ml-1 hidden sm:inline">{mode === 'fill' ? 'Small' : 'Fill'}</span></button>
        <a className={btn} href={watchUrl(item.id, item.start)} target="_blank" rel="noopener noreferrer" aria-label="Watch on YouTube (opens a new tab)">YouTube ↗</a>
        <button type="button" className={`${btn} !bg-rose-500/80 hover:!bg-rose-500`} onClick={onClose} aria-label="Close (V or Esc)">✕<span className="ml-1 hidden sm:inline">Close</span></button>
      </div>
    </div>
  )
}
