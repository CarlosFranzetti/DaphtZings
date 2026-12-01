// Personal data kept in this browser only: favorites, star ratings and recently viewed games.
import { useSyncExternalStore } from 'react'

type StorageLike = Pick<Storage, 'getItem' | 'setItem'>

export const FAVORITES_KEY = 'lasercade.favorites.v1'
export const RATINGS_KEY = 'lasercade.ratings.v1'
export const RECENT_KEY = 'lasercade.recent.v1'
export const RECENT_MAX = 30

function readJson(storage: StorageLike | null, key: string): unknown {
  if (!storage) return null
  try { return JSON.parse(storage.getItem(key) ?? 'null') } catch { return null }
}
function writeJson(storage: StorageLike | null, key: string, value: unknown): boolean {
  if (!storage) return false
  try { storage.setItem(key, JSON.stringify(value)); return true } catch { return false }
}
const ids = (v: unknown): string[] => {
  if (!Array.isArray(v)) return []
  const seen = new Set<string>()
  for (const x of v) if (typeof x === 'string' && x) seen.add(x)
  return [...seen]
}

// ---- favorites (ordered by when they were added, oldest first)
export const getFavorites = (s: StorageLike | null): string[] => ids(readJson(s, FAVORITES_KEY))
export function setFavorite(s: StorageLike | null, id: string, on: boolean): string[] {
  const list = getFavorites(s).filter((x) => x !== id)
  if (on) list.push(id)
  writeJson(s, FAVORITES_KEY, list)
  return list
}
export function toggleFavorite(s: StorageLike | null, id: string): string[] {
  return setFavorite(s, id, !getFavorites(s).includes(id))
}

// ---- star ratings: 1..5, 0 / absent = unrated
export const clampRating = (n: unknown): number => (typeof n === 'number' && Number.isFinite(n) ? Math.max(0, Math.min(5, Math.round(n))) : 0)
export function getRatings(s: StorageLike | null): Record<string, number> {
  const raw = readJson(s, RATINGS_KEY)
  const out: Record<string, number> = {}
  if (raw && typeof raw === 'object' && !Array.isArray(raw)) {
    for (const [id, v] of Object.entries(raw)) { const r = clampRating(v); if (r > 0) out[id] = r }
  }
  return out
}
/** Sets a rating (0 clears it). Returns all ratings. */
export function setRating(s: StorageLike | null, id: string, rating: number): Record<string, number> {
  const all = getRatings(s)
  const r = clampRating(rating)
  if (r > 0) all[id] = r; else delete all[id]
  writeJson(s, RATINGS_KEY, all)
  return all
}

// ---- recently viewed (newest first)
export const getRecent = (s: StorageLike | null): string[] => ids(readJson(s, RECENT_KEY)).slice(0, RECENT_MAX)
export function pushRecent(s: StorageLike | null, id: string): string[] {
  const list = [id, ...getRecent(s).filter((x) => x !== id)].slice(0, RECENT_MAX)
  writeJson(s, RECENT_KEY, list)
  return list
}

// ---- reactive store over localStorage (same tab via a custom event, other tabs via 'storage')
export interface UserData { favorites: ReadonlySet<string>; favoriteOrder: string[]; ratings: Record<string, number>; recent: string[] }
const browser = (): StorageLike | null => { try { return typeof localStorage === 'undefined' ? null : localStorage } catch { return null } }
const EVT = 'lasercade:userdata'
let snapshot: UserData | null = null
const load = (): UserData => {
  const s = browser(), fav = getFavorites(s)
  return { favorites: new Set(fav), favoriteOrder: fav, ratings: getRatings(s), recent: getRecent(s) }
}
const changed = () => { snapshot = null; if (typeof window !== 'undefined') window.dispatchEvent(new Event(EVT)) }
const subscribe = (cb: () => void) => {
  const onStorage = (e: StorageEvent) => { if (!e.key || e.key.startsWith('lasercade.')) { snapshot = null; cb() } }
  window.addEventListener(EVT, cb); window.addEventListener('storage', onStorage)
  return () => { window.removeEventListener(EVT, cb); window.removeEventListener('storage', onStorage) }
}
export const useUserData = (): UserData => useSyncExternalStore(subscribe, () => (snapshot ??= load()), () => EMPTY)
const EMPTY: UserData = { favorites: new Set(), favoriteOrder: [], ratings: {}, recent: [] }

export const actions = {
  toggleFavorite: (id: string) => { toggleFavorite(browser(), id); changed() },
  setRating: (id: string, r: number) => { setRating(browser(), id, r); changed() },
  markViewed: (id: string) => { pushRecent(browser(), id); changed() },
}
