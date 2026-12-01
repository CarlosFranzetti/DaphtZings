import type { Category, Game } from './types'

export type SortKey = 'title' | 'year' | 'maker' | 'category' | 'engine'
export interface Query { text: string; category: Category | 'all'; sort: SortKey; dir: 'asc' | 'desc' }

const norm = (s: string | null | undefined) => (s ?? '').toLowerCase()

export function filterGames(games: Game[], text: string, category: Category | 'all' = 'all'): Game[] {
  const q = norm(text).trim()
  return games.filter((g) => {
    if (category !== 'all' && g.category !== category) return false
    if (!q) return true
    return [g.title, g.maker, g.summary, g.engine, g.category, g.year == null ? '' : String(g.year), ...g.tags]
      .some((f) => norm(f).includes(q))
  })
}

export function sortGames(games: Game[], key: SortKey, dir: 'asc' | 'desc' = 'asc'): Game[] {
  const sign = dir === 'asc' ? 1 : -1
  const val = (g: Game): string | number | null => {
    switch (key) {
      case 'title': return norm(g.sortTitle || g.title)
      case 'year': return g.year
      case 'maker': return g.maker ? norm(g.maker) : null
      case 'category': return g.category
      case 'engine': return g.engine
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

export const playUrl = (id: string) => `daphtzings://play/${encodeURIComponent(id)}`
