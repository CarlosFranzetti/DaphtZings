import { useEffect, useState } from 'react'
import { isValidVideoId, type YouTubeLink } from './video'

const base = import.meta.env.BASE_URL

export interface CuratedVideo {
  youtubeId: string
  title: string
  channel: string
  durationSec: number | null
  kind: string
  complete: boolean
  version: string
  verified: boolean
  source: string
  embeddable: boolean | null
  condition: string | null
}

export interface VideosFile { version: number; works: Record<string, CuratedVideo[]> }

const str = (v: unknown, d = ''): string => (typeof v === 'string' ? v : d)

/** Lenient parse of data/videos.json: drops invalid IDs and duplicates, defaults missing fields. */
export function parseVideosFile(json: unknown): VideosFile {
  const out: VideosFile = { version: 1, works: {} }
  if (!json || typeof json !== 'object') return out
  const root = json as { version?: unknown; works?: unknown }
  if (typeof root.version === 'number') out.version = root.version
  if (!root.works || typeof root.works !== 'object') return out
  for (const [workId, list] of Object.entries(root.works as Record<string, unknown>)) {
    if (!Array.isArray(list)) continue
    const seen = new Set<string>()
    const kept: CuratedVideo[] = []
    for (const raw of list) {
      if (!raw || typeof raw !== 'object') continue
      const r = raw as Record<string, unknown>
      const id = str(r.youtubeId)
      if (!isValidVideoId(id) || seen.has(id)) continue
      seen.add(id)
      kept.push({
        youtubeId: id, title: str(r.title), channel: str(r.channel),
        durationSec: typeof r.durationSec === 'number' ? r.durationSec : null,
        kind: str(r.kind, 'playthrough'), complete: r.complete === true,
        version: str(r.version, 'other'), verified: r.verified === true, source: str(r.source),
        embeddable: typeof r.embeddable === 'boolean' ? r.embeddable : null,
        condition: typeof r.condition === 'string' && r.condition ? r.condition : null,
      })
    }
    if (kept.length) out.works[workId] = kept
  }
  return out
}

let filePromise: Promise<VideosFile> | null = null
/** Loads data/videos.json; resolves to an empty file when missing or not JSON (never rejects). */
export function loadVideos(): Promise<VideosFile> {
  filePromise ??= fetch(`${base}data/videos.json`)
    .then((r) => (r.ok ? r.json() : null))
    .then(parseVideosFile)
    .catch(() => parseVideosFile(null))
  return filePromise
}

export function useCuratedVideos(workId: string | undefined): { videos: CuratedVideo[]; loading: boolean } {
  const [s, setS] = useState<{ key?: string; videos: CuratedVideo[] }>({ videos: [] })
  useEffect(() => {
    if (!workId) return
    let live = true
    loadVideos().then((f) => live && setS({ key: workId, videos: f.works[workId] ?? [] }))
    return () => { live = false }
  }, [workId])
  const loading = !!workId && s.key !== workId
  return { videos: loading ? [] : s.videos, loading }
}

// ---- User-pasted links (localStorage; per game id) ----

export interface UserVideo { youtubeId: string; start?: number; title?: string; added: number }
export const USER_VIDEOS_KEY = 'daphtzings.videos.v1'
type Store = Record<string, UserVideo[]>

type StorageLike = Pick<Storage, 'getItem' | 'setItem'>

function readAll(storage: StorageLike | null): Store {
  if (!storage) return {}
  try {
    const parsed: unknown = JSON.parse(storage.getItem(USER_VIDEOS_KEY) ?? '{}')
    if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) return {}
    const out: Store = {}
    for (const [gameId, list] of Object.entries(parsed as Record<string, unknown>)) {
      if (!Array.isArray(list)) continue
      const seen = new Set<string>()
      const kept: UserVideo[] = []
      for (const raw of list) {
        const r = raw as Partial<UserVideo> | null
        if (!r || typeof r.youtubeId !== 'string' || !isValidVideoId(r.youtubeId) || seen.has(r.youtubeId)) continue
        seen.add(r.youtubeId)
        kept.push({
          youtubeId: r.youtubeId,
          start: typeof r.start === 'number' && r.start > 0 ? r.start : undefined,
          title: typeof r.title === 'string' && r.title ? r.title : undefined,
          added: typeof r.added === 'number' ? r.added : 0,
        })
      }
      if (kept.length) out[gameId] = kept
    }
    return out
  } catch { return {} }
}

function writeAll(storage: StorageLike | null, store: Store): boolean {
  if (!storage) return false
  try { storage.setItem(USER_VIDEOS_KEY, JSON.stringify(store)); return true } catch { return false }
}

export function browserStorage(): StorageLike | null {
  try { return typeof localStorage === 'undefined' ? null : localStorage } catch { return null }
}

export function getUserVideos(storage: StorageLike | null, gameId: string): UserVideo[] {
  return readAll(storage)[gameId] ?? []
}

/** Adds a link (or updates start/title of an existing one, keeping its position). Returns the new list. */
export function addUserVideo(storage: StorageLike | null, gameId: string, link: YouTubeLink, title?: string, now = Date.now()): UserVideo[] {
  const store = readAll(storage)
  const list = store[gameId] ?? []
  const i = list.findIndex((v) => v.youtubeId === link.id)
  if (i >= 0) list[i] = { ...list[i], start: link.start ?? list[i].start, title: title || list[i].title }
  else list.push({ youtubeId: link.id, start: link.start, title: title || undefined, added: now })
  store[gameId] = list
  writeAll(storage, store)
  return list
}

export function removeUserVideo(storage: StorageLike | null, gameId: string, youtubeId: string): UserVideo[] {
  const store = readAll(storage)
  const list = (store[gameId] ?? []).filter((v) => v.youtubeId !== youtubeId)
  if (list.length) store[gameId] = list; else delete store[gameId]
  writeAll(storage, store)
  return list
}

/** Moves a link by `delta` positions (clamped). Returns the new list. */
export function moveUserVideo(storage: StorageLike | null, gameId: string, youtubeId: string, delta: number): UserVideo[] {
  const store = readAll(storage)
  const list = store[gameId] ?? []
  const from = list.findIndex((v) => v.youtubeId === youtubeId)
  if (from < 0) return list
  const to = Math.max(0, Math.min(list.length - 1, from + delta))
  const [item] = list.splice(from, 1)
  list.splice(to, 0, item)
  store[gameId] = list
  writeAll(storage, store)
  return list
}
