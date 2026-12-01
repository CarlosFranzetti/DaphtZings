import { useCallback, useEffect, useRef, useState } from 'react'
import { buildPlaylist, cycleIndex, type PlayItem } from '../lib/playlist'
import { browserStorage, getUserVideos, loadVideos } from '../lib/videoStore'
import type { WatchPhase, NavApi } from './Walker'
import { WATCH, type PxRect } from './watch'
import type { Slot } from './world'

export const NO_VIDEOS = 'No videos yet. Paste a link on the game’s page.'

export interface WatchState {
  slot: Slot
  items: PlayItem[]
  index: number
  mode: 'fill' | 'screen'
  /** in: camera easing to the screen; on: parked (overlay shown); out: easing back. */
  phase: 'in' | 'on' | 'out'
  /** Projected screen rectangle (CSS px of the 3D view). */
  rect: PxRect | null
  /** Overlay at its target size (false = still at / shrinking to the on-screen rectangle). */
  grown: boolean
  closing: boolean
}

/** Watch mode controller: playlist, zoom state machine and overlay state. The camera work lives in Walker (NavApi.watch). */
export function useWatchMode(navApi: React.MutableRefObject<NavApi | null>, toast: (msg: string) => void) {
  const [w, setW] = useState<WatchState | null>(null)
  const ref = useRef<WatchState | null>(null)
  ref.current = w
  const busy = useRef(false)
  const timers = useRef<number[]>([])
  useEffect(() => { const t = timers.current; return () => t.forEach((x) => window.clearTimeout(x)) }, [])
  useEffect(() => { void loadVideos() }, []) // warm the curated list so the first V is instant

  const begin = useCallback(async (slot: Slot | null | undefined) => {
    if (!slot) { toast('Walk up to a cabinet and face it to watch its videos.'); return }
    if (busy.current || ref.current) return
    busy.current = true
    try {
      const curated = (await loadVideos()).works[slot.game.workId] ?? []
      const items = buildPlaylist(curated, getUserVideos(browserStorage(), slot.game.id))
      if (!items.length) { toast(NO_VIDEOS); return }
      if (!navApi.current) return
      const next: WatchState = { slot, items, index: 0, mode: 'fill', phase: 'in', rect: null, grown: false, closing: false }
      ref.current = next // before the state flush, so a second key press in the same tick is ignored
      setW(next)
      navApi.current.watch.enter(slot)
    } finally { busy.current = false }
  }, [navApi, toast])

  /** Called by Walker when the zoom has arrived ('on') or the camera is back ('idle'). */
  const onPhase = useCallback((p: WatchPhase) => {
    if (p === 'on') {
      const rect = navApi.current?.watch.rect() ?? null
      setW((s) => (s ? { ...s, phase: 'on', rect } : s))
      requestAnimationFrame(() => requestAnimationFrame(() => setW((s) => (s && s.phase === 'on' && !s.closing ? { ...s, grown: true } : s))))
    } else if (p === 'idle') setW(null)
  }, [navApi])

  const close = useCallback(() => {
    const s = ref.current
    if (!s || s.closing || s.phase === 'out') return
    const leave = () => { navApi.current?.watch.exit(); setW((x) => (x ? { ...x, phase: 'out', closing: true } : x)) }
    if (s.phase === 'on' && s.grown && s.mode === 'fill') { // shrink back onto the cabinet screen first, then ease the camera back
      setW({ ...s, grown: false, closing: true })
      timers.current.push(window.setTimeout(leave, WATCH.GROW * 1000 + 30))
    } else leave()
  }, [navApi])

  const cycle = useCallback((d: number) => {
    setW((s) => (s && s.phase === 'on' && !s.closing ? { ...s, index: cycleIndex(s.index, d, s.items.length) } : s))
  }, [])
  const toggleMode = useCallback(() => {
    setW((s) => (s && s.phase === 'on' && !s.closing ? { ...s, mode: s.mode === 'fill' ? 'screen' : 'fill' } : s))
  }, [])

  // the projected rectangle changes with the viewport size; the camera itself stays still
  const phase = w?.phase
  useEffect(() => {
    if (phase !== 'on') return
    let raf = 0
    const re = () => { cancelAnimationFrame(raf); raf = requestAnimationFrame(() => raf = requestAnimationFrame(() => { const r = navApi.current?.watch.rect(); if (r) setW((s) => (s ? { ...s, rect: r } : s)) })) }
    window.addEventListener('resize', re)
    return () => { cancelAnimationFrame(raf); window.removeEventListener('resize', re) }
  }, [phase, navApi])

  // keys on window (the iframe takes focus when clicked; the visible buttons cover that case)
  const active = !!w
  useEffect(() => {
    if (!active) return
    const onKey = (e: KeyboardEvent) => {
      if (e.ctrlKey || e.metaKey || e.altKey) return
      if ((e.target as HTMLElement | null)?.closest?.('input,textarea,select,[contenteditable="true"]')) return
      const k = e.key.toLowerCase()
      if (k === 'v' || k === 'escape') close()
      else if (k === 'f') toggleMode()
      else if (k === 'arrowleft' || k === '[') cycle(-1)
      else if (k === 'arrowright' || k === ']') cycle(1)
      else return
      e.preventDefault(); e.stopPropagation()
    }
    window.addEventListener('keydown', onKey, true)
    return () => window.removeEventListener('keydown', onKey, true)
  }, [active, close, toggleMode, cycle])

  return { watch: w, begin, close, cycle, toggleMode, onPhase }
}
