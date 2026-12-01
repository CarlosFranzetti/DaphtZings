import type { Category, Game } from './types'

export type SortKey = 'title' | 'year' | 'maker' | 'category' | 'engine' | 'rating'
export interface Query { text: string; category: Category | 'all'; sort: SortKey; dir: 'asc' | 'desc' }

const norm = (s: string | null | undefined) => (s ?? '').toLowerCase()

export function filterGames(games: Game[], text: string, category: Category | 'all' = 'all'): Game[] {
  const q = norm(text).trim()
  return games.filter((g) => {
    if (category !== 'all' && g.category !== category) return false
    if (!q) return true
    const lb = g.launchbox
    return [g.title, g.maker, g.summary, g.engine, g.category, g.year == null ? '' : String(g.year), ...g.tags, lb?.developer, lb?.publisher, ...(lb?.genres ?? [])]
      .some((f) => norm(f).includes(q))
  })
}

export function sortGames(games: Game[], key: SortKey, dir: 'asc' | 'desc' = 'asc', ratings: Record<string, number> = {}): Game[] {
  const sign = dir === 'asc' ? 1 : -1
  const val = (g: Game): string | number | null => {
    switch (key) {
      case 'title': return norm(g.sortTitle || g.title)
      case 'year': return g.year
      case 'maker': return g.maker ? norm(g.maker) : null
      case 'category': return g.category
      case 'engine': return g.engine
      case 'rating': return ratings[g.id] || null // unrated always last
    }
  }
  return [...games].sort((a, b) => {
    const va = val(a), vb = val(b)
    if (va === null && vb === null) return norm(a.sortTitle).localeCompare(norm(b.sortTitle))
    if (va === null) return 1 // empty values always last
    if (vb === null) return -1
    const c = typeof va === 'number' && typeof vb === 'number' ? va - vb : String(va).localeCompare(String(vb))
    return c !== 0 ? c * sign : norm(a.sortTitle).localeCompare(norm(b.sortTitle))
  })
}

export function categoryCounts(games: Game[]): Record<string, number> {
  const out: Record<string, number> = {}
  for (const g of games) out[g.category] = (out[g.category] ?? 0) + 1
  return out
}

/** Games grouped in the default browse order: category order, then title. */
export function defaultOrder(games: Game[], order: Category[]): Game[] {
  const idx = (c: Category) => order.indexOf(c)
  return [...games].sort((a, b) => idx(a.category) - idx(b.category) || norm(a.sortTitle).localeCompare(norm(b.sortTitle)))
}

export function shortTitle(title: string): string {
  const t = title.replace(/\s*\(.*?\)\s*/g, ' ').trim()
  return t || title
}

export const playUrl = (id: string) => `lasercade://play/${encodeURIComponent(id)}`

// ---- library views (sidebar): everything, the categories, and the playlists Favorites / Recently viewed / Laserdisc originals / Fan-made
export type Library = 'all' | 'favorites' | 'recent' | 'laserdisc' | 'fan' | Category
export interface LibraryCtx { favorites: ReadonlySet<string>; recent: readonly string[] }
export const PLAYLISTS: { id: Library; label: string }[] = [
  { id: 'favorites', label: 'Favorites' },
  { id: 'recent', label: 'Recently viewed' },
  { id: 'laserdisc', label: 'Laserdisc originals' },
  { id: 'fan', label: 'Fan-made' },
]

export function inLibrary(g: Game, lib: Library, ctx: LibraryCtx): boolean {
  switch (lib) {
    case 'all': return true
    case 'favorites': return ctx.favorites.has(g.id)
    case 'recent': return ctx.recent.includes(g.id)
    case 'laserdisc': return g.engine === 'daphne'
    case 'fan': return g.category === 'fan-made'
    default: return g.category === lib
  }
}

/** Games in a library view, optionally narrowed by the search text. */
export function libraryGames(games: Game[], lib: Library, ctx: LibraryCtx, text = ''): Game[] {
  return filterGames(games, text).filter((g) => inLibrary(g, lib, ctx))
}

/** Counts for every sidebar entry (respecting the current search text). */
export function libraryCounts(games: Game[], ctx: LibraryCtx, text = ''): Record<string, number> {
  const found = filterGames(games, text)
  const out: Record<string, number> = { all: found.length }
  for (const id of ['favorites', 'recent', 'laserdisc', 'fan'] as const) out[id] = found.filter((g) => inLibrary(g, id, ctx)).length
  for (const [c, n] of Object.entries(categoryCounts(found))) out[c] = n
  return out
}

/** Most recently viewed first (ids not in the catalog are dropped). */
export function byRecency(games: Game[], recent: readonly string[]): Game[] {
  const rank = new Map(recent.map((id, i) => [id, i]))
  return games.filter((g) => rank.has(g.id)).sort((a, b) => rank.get(a.id)! - rank.get(b.id)!)
}

/** "1983-06-19" -> "Jun 19, 1983"; anything else is returned unchanged. */
export function formatReleaseDate(s: string | null | undefined): string | null {
  if (!s) return null
  const m = /^(\d{4})-(\d{2})-(\d{2})/.exec(s)
  if (!m) return s
  const mon = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][Number(m[2]) - 1]
  return mon ? `${mon} ${Number(m[3])}, ${m[1]}` : s
}

/** Short one-line summary of the launchbox facts (genre, developer, players), for cards. */
export function factsLine(g: Game): string {
  const lb = g.launchbox
  const players = lb?.maxPlayers ?? (g.players || null)
  return [lb?.genres?.[0], lb?.developer ?? g.maker, players ? `${players} player${players > 1 ? 's' : ''}` : null].filter(Boolean).join(' · ')
}
