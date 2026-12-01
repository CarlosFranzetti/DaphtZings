import { useEffect, useState } from 'react'
import type { Game } from '../lib/types'
import { embedUrl, formatDuration, parseYouTubeLink, watchUrl } from '../lib/video'
import {
  addUserVideo, browserStorage, getUserVideos, moveUserVideo, removeUserVideo, useCuratedVideos,
  type CuratedVideo, type UserVideo,
} from '../lib/videoStore'

interface Item {
  id: string
  title: string
  channel?: string
  start?: number
  duration?: number | null
  embeddable: boolean | null
  user: boolean
  badges: string[]
  condition?: string | null
}

const KIND: Record<string, string> = { longplay: 'Longplay', playthrough: 'Playthrough', partial: 'Partial', attract: 'Attract mode', documentary: 'Documentary' }
const VERSION: Record<string, string> = { arcade: 'Arcade', dvd: 'DVD', pc: 'PC', steam: 'Steam', 'sega-cd': 'Sega CD', fan: 'Fan', other: 'Other' }

function curatedItem(v: CuratedVideo): Item {
  const badges = [KIND[v.kind] ?? v.kind]
  if (v.complete) badges.push('Complete')
  badges.push(VERSION[v.version] ?? v.version)
  return {
    id: v.youtubeId, title: v.title || 'YouTube video', channel: v.channel || undefined, duration: v.durationSec,
    embeddable: v.embeddable, user: false, badges, condition: v.condition,
  }
}

function userItem(v: UserVideo): Item {
  return { id: v.youtubeId, title: v.title || `YouTube video ${v.youtubeId}`, start: v.start, embeddable: null, user: true, badges: [] }
}

const sameItem = (a: Item | null, b: Item) => !!a && a.id === b.id && a.user === b.user

export function Watch({ game, accent }: { game: Game; accent: string }) {
  const { videos, loading } = useCuratedVideos(game.workId)
  const [user, setUser] = useState<UserVideo[]>([])
  const [selected, setSelected] = useState<Item | null>(null)
  const [input, setInput] = useState('')
  const [error, setError] = useState<string | null>(null)

  useEffect(() => {
    setUser(getUserVideos(browserStorage(), game.id))
    setSelected(null)
    setInput('')
    setError(null)
  }, [game.id])

  const curated = videos.map(curatedItem)
  const mine = user.map(userItem)

  const add = () => {
    const link = parseYouTubeLink(input)
    if (!link) { setError('That doesn’t look like a YouTube video link.'); return }
    const list = addUserVideo(browserStorage(), game.id, link)
    setUser(list)
    setInput('')
    setError(null)
    const added = list.find((v) => v.youtubeId === link.id)
    if (added) setSelected(userItem(added))
  }

  const row = (item: Item, controls?: React.ReactNode) => {
    const active = sameItem(selected, item)
    const meta = [item.channel, formatDuration(item.duration), item.start ? `starts at ${formatDuration(item.start)}` : null].filter(Boolean).join(' · ')
    return (
      <li key={`${item.user ? 'u' : 'c'}-${item.id}`} className="flex items-start gap-2 rounded-xl bg-white/5 p-2" style={active ? { outline: `1.5px solid ${accent}` } : undefined}>
        <button type="button" onClick={() => setSelected(item)} className="min-w-0 flex-1 text-left" aria-label={`Play ${item.title}`} aria-pressed={active}>
          <span className="block text-sm font-semibold">{active ? '▶ ' : ''}{item.title}</span>
          {meta && <span className="block text-xs text-zinc-400">{meta}</span>}
          {(item.badges.length > 0 || item.embeddable === false) && (
            <span className="mt-1 flex flex-wrap gap-1">
              {item.badges.map((b) => <span key={b} className="chip text-[10px]" style={b === 'Arcade' ? { color: '#ffc74d' } : undefined}>{b}</span>)}
              {item.embeddable === false && <span className="chip text-[10px]" style={{ color: '#ff7366' }}>Opens on YouTube</span>}
            </span>
          )}
          {item.condition && <span className="block text-xs text-zinc-500">{item.condition}</span>}
        </button>
        {controls}
        <a className="shrink-0 rounded px-2 py-1 text-xs text-cyan-300 hover:underline" href={watchUrl(item.id, item.start)} target="_blank" rel="noopener noreferrer" aria-label={`Watch ${item.title} on YouTube`}>YouTube ↗</a>
      </li>
    )
  }

  return (
    <section aria-labelledby="watch-h" className="glass mt-8 rounded-2xl p-6">
      <h2 id="watch-h" className="text-2xl">Watch</h2>

      {selected ? (
        <div className="mt-4">
          {selected.embeddable === false ? (
            <div className="flex aspect-video w-full flex-col items-center justify-center gap-3 rounded-xl bg-black/60 p-4 text-center">
              <p className="text-sm text-zinc-300">The owner of this video doesn’t allow it to be played in other sites.</p>
              <a className="btn btn-ghost" href={watchUrl(selected.id, selected.start)} target="_blank" rel="noopener noreferrer">Watch on YouTube ↗</a>
            </div>
          ) : (
            <div className="aspect-video w-full overflow-hidden rounded-xl bg-black" style={{ boxShadow: `0 0 40px -12px ${accent}` }}>
              <iframe
                key={`${selected.user}-${selected.id}-${selected.start ?? 0}`}
                className="h-full w-full"
                src={embedUrl(selected.id, selected.start)}
                title={selected.title}
                loading="lazy"
                referrerPolicy="strict-origin-when-cross-origin"
                allow="accelerometer; autoplay; clipboard-write; encrypted-media; gyroscope; picture-in-picture; web-share; fullscreen"
                allowFullScreen
              />
            </div>
          )}
          <p className="mt-2 text-xs text-zinc-400">
            Plays through YouTube’s official embedded player.{' '}
            If it says the video is unavailable,{' '}
            <a className="text-cyan-300 hover:underline" href={watchUrl(selected.id, selected.start)} target="_blank" rel="noopener noreferrer">watch it on YouTube ↗</a>.
          </p>
        </div>
      ) : (
        <p className="mt-3 text-sm text-zinc-400">
          {loading ? 'Loading videos…' : curated.length || mine.length ? 'Pick a video below to watch it here.' : 'No curated videos for this title yet. Paste a YouTube link below to add your own.'}
        </p>
      )}

      {curated.length > 0 && (
        <div className="mt-5">
          <h3 className="mb-2 text-sm font-bold uppercase tracking-wider text-zinc-400">Gameplay videos</h3>
          <ul className="space-y-2">{curated.map((i) => row(i))}</ul>
        </div>
      )}

      <div className="mt-5">
        <h3 className="mb-2 text-sm font-bold uppercase tracking-wider text-zinc-400">Your links</h3>
        <form className="flex gap-2" onSubmit={(e) => { e.preventDefault(); add() }}>
          <input
            type="text"
            value={input}
            onChange={(e) => { setInput(e.target.value); setError(null) }}
            placeholder="Paste a YouTube link…"
            aria-label="YouTube link"
            className="min-w-0 flex-1 rounded-lg bg-white/10 px-3 py-2 text-sm outline-none focus:ring-2 focus:ring-cyan-400"
          />
          <button type="submit" className="rounded-lg bg-white/10 px-4 py-2 text-sm font-semibold hover:bg-white/20">Add</button>
        </form>
        {error && <p role="alert" className="mt-2 text-xs text-red-300">{error}</p>}
        {mine.length > 0 && (
          <ul className="mt-3 space-y-2">
            {mine.map((i, n) => row(i, (
              <span className="flex shrink-0 gap-1">
                <button type="button" className="rounded px-2 py-1 text-xs hover:bg-white/10 disabled:opacity-30" disabled={n === 0} aria-label="Move up" onClick={() => setUser(moveUserVideo(browserStorage(), game.id, i.id, -1))}>↑</button>
                <button type="button" className="rounded px-2 py-1 text-xs hover:bg-white/10 disabled:opacity-30" disabled={n === mine.length - 1} aria-label="Move down" onClick={() => setUser(moveUserVideo(browserStorage(), game.id, i.id, 1))}>↓</button>
                <button type="button" className="rounded px-2 py-1 text-xs text-red-300 hover:bg-white/10" aria-label={`Remove ${i.title}`} onClick={() => { setUser(removeUserVideo(browserStorage(), game.id, i.id)); if (sameItem(selected, i)) setSelected(null) }}>Remove</button>
              </span>
            )))}
          </ul>
        )}
        <p className="mt-3 text-xs text-zinc-500">Links are saved in this browser only. Nothing is downloaded or cached.</p>
      </div>
    </section>
  )
}
