// One playlist per game, shared by the game page and the arcade watch mode: curated videos (by workId) first, then the user's links.
import type { CuratedVideo, UserVideo } from './videoStore'

export interface PlayItem {
  id: string
  title: string
  channel?: string
  start?: number
  duration?: number | null
  /** false = the owner blocks embedding; null = unknown (the player shows its own message if it fails). */
  embeddable: boolean | null
  user: boolean
  badges: string[]
  condition?: string | null
}

const KIND: Record<string, string> = { longplay: 'Longplay', playthrough: 'Playthrough', partial: 'Partial', attract: 'Attract mode', documentary: 'Documentary' }
const VERSION: Record<string, string> = { arcade: 'Arcade', dvd: 'DVD', pc: 'PC', steam: 'Steam', 'sega-cd': 'Sega CD', fan: 'Fan', other: 'Other' }

export function curatedItem(v: CuratedVideo): PlayItem {
  const badges = [KIND[v.kind] ?? v.kind]
  if (v.complete) badges.push('Complete')
  badges.push(VERSION[v.version] ?? v.version)
  return {
    id: v.youtubeId, title: v.title || 'YouTube video', channel: v.channel || undefined, duration: v.durationSec,
    embeddable: v.embeddable, user: false, badges, condition: v.condition,
  }
}

export function userItem(v: UserVideo): PlayItem {
  return { id: v.youtubeId, title: v.title || `YouTube video ${v.youtubeId}`, start: v.start, embeddable: null, user: true, badges: [] }
}

/** Curated first, then the user's links; a link that repeats a curated video is dropped. */
export function buildPlaylist(curated: readonly CuratedVideo[], user: readonly UserVideo[]): PlayItem[] {
  const out = curated.map(curatedItem)
  const seen = new Set(out.map((i) => i.id))
  for (const u of user) if (!seen.has(u.youtubeId)) { seen.add(u.youtubeId); out.push(userItem(u)) }
  return out
}

/** Next index with wrap-around (delta may be negative); -1 for an empty list. */
export function cycleIndex(i: number, delta: number, n: number): number {
  if (n <= 0) return -1
  return (((i + delta) % n) + n) % n
}
