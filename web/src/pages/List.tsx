import { useMemo, useState } from 'react'
import { Link } from 'react-router-dom'
import { useCatalog } from '../lib/data'
import { PLAYLISTS, byRecency, libraryCounts, libraryGames, shortTitle, sortGames, type Library, type SortKey } from '../lib/catalog'
import { CATEGORIES, categoryColor, categoryLabel } from '../lib/categories'
import { useUserData } from '../lib/userData'
import { Heart } from '../components/Heart'
import { StarsStatic } from '../components/Stars'
import { ErrorBox, Loading } from '../components/Status'

const COLS: { key: SortKey | 'fav' | 'genre'; label: string; hide?: string; sortable?: boolean }[] = [
  { key: 'fav', label: '♥' },
  { key: 'title', label: 'Title', sortable: true },
  { key: 'year', label: 'Year', sortable: true },
  { key: 'maker', label: 'Maker', hide: 'hidden md:table-cell', sortable: true },
  { key: 'genre', label: 'Genre', hide: 'hidden xl:table-cell' },
  { key: 'category', label: 'Category', sortable: true },
  { key: 'rating', label: 'Rating', hide: 'hidden sm:table-cell', sortable: true },
]

const LIB_LABEL: Record<string, string> = { all: 'All games', ...Object.fromEntries(PLAYLISTS.map((p) => [p.id, p.label])), ...Object.fromEntries(CATEGORIES.map((c) => [c.id, c.label])) }

export default function List() {
  const { games, loading, error } = useCatalog()
  const user = useUserData()
  const [text, setText] = useState('')
  const [lib, setLib] = useState<Library>('all')
  const [sort, setSort] = useState<SortKey | null>(null) // null = default order (title; most recent first in Recently viewed)
  const [dir, setDir] = useState<'asc' | 'desc'>('asc')
  const ctx = useMemo(() => ({ favorites: user.favorites, recent: user.recent }), [user.favorites, user.recent])
  const counts = useMemo(() => libraryCounts(games, ctx, text), [games, ctx, text])
  const rows = useMemo(() => {
    const found = libraryGames(games, lib, ctx, text)
    if (sort) return sortGames(found, sort, dir, user.ratings)
    return lib === 'recent' ? byRecency(found, user.recent) : sortGames(found, 'title', 'asc')
  }, [games, lib, ctx, text, sort, dir, user.ratings, user.recent])

  if (error) return <ErrorBox message={error} />
  if (loading) return <Loading />

  const toggle = (k: SortKey) => { if (k === sort) setDir(dir === 'asc' ? 'desc' : 'asc'); else { setSort(k); setDir(k === 'rating' ? 'desc' : 'asc') } }
  const item = (id: Library, label: string, color?: string) => {
    const on = lib === id
    return (
      <li key={id}>
        <button
          type="button" onClick={() => setLib(id)} aria-pressed={on} aria-current={on ? 'true' : undefined}
          className={`flex w-full items-center justify-between gap-3 rounded-xl px-3 py-2 text-left text-sm transition ${on ? 'bg-white/15 text-white' : 'text-zinc-300 hover:bg-white/10'}`}
          style={on && color ? { boxShadow: `inset 3px 0 0 ${color}` } : undefined}
        >
          <span className="flex min-w-0 items-center gap-2">{color && <span className="h-2 w-2 shrink-0 rounded-full" style={{ background: color }} />}<span className="truncate">{label}</span></span>
          <b className="text-xs tabular-nums text-zinc-400">{counts[id] ?? 0}</b>
        </button>
      </li>
    )
  }

  return (
    <div className="mx-auto max-w-7xl px-4 py-8">
      <h1 className="text-3xl sm:text-4xl">Library</h1>
      <div className="mt-4 grid gap-5 lg:grid-cols-[14.5rem_1fr]">
        <nav aria-label="Library" className="glass h-fit rounded-2xl p-3 lg:sticky lg:top-20">
          <ul className="space-y-0.5">{item('all', 'All games')}</ul>
          <h2 className="mb-1 mt-3 px-3 text-[11px] font-bold uppercase tracking-widest text-zinc-500">Categories</h2>
          <ul className="grid grid-cols-2 gap-0.5 lg:block lg:space-y-0.5">{CATEGORIES.map((c) => item(c.id, c.label, c.color))}</ul>
          <h2 className="mb-1 mt-3 px-3 text-[11px] font-bold uppercase tracking-widest text-zinc-500">Playlists</h2>
          <ul className="grid grid-cols-2 gap-0.5 lg:block lg:space-y-0.5">{PLAYLISTS.map((p) => item(p.id, p.label))}</ul>
        </nav>

        <div className="min-w-0">
          <label className="block">
            <span className="sr-only">Search games</span>
            <input
              type="search" value={text} onChange={(e) => setText(e.target.value)} placeholder="Search title, maker, genre, year…"
              className="glass w-full rounded-full px-5 py-3 text-base text-white placeholder:text-zinc-500 sm:max-w-md"
            />
          </label>
          <p className="mt-3 text-sm text-zinc-400" aria-live="polite">{LIB_LABEL[lib]} · {rows.length} game{rows.length === 1 ? '' : 's'}</p>

          <div className="glass mt-2 overflow-x-auto rounded-2xl">
            <table className="w-full text-left text-sm">
              <caption className="sr-only">{LIB_LABEL[lib]}, {rows.length} shown</caption>
              <thead className="text-xs uppercase tracking-wider text-zinc-400">
                <tr>
                  {COLS.map((c) => (
                    <th key={c.key} scope="col" className={`px-3 py-3 ${c.key === 'fav' ? 'w-10' : ''} ${c.hide ?? ''}`} aria-sort={c.sortable && sort === c.key ? (dir === 'asc' ? 'ascending' : 'descending') : 'none'}>
                      {c.sortable ? (
                        <button onClick={() => toggle(c.key as SortKey)} className="font-bold uppercase hover:text-white">
                          {c.label} {sort === c.key ? (dir === 'asc' ? '▲' : '▼') : ''}
                        </button>
                      ) : c.key === 'fav' ? <span className="sr-only">Favorite</span> : c.label}
                    </th>
                  ))}
                </tr>
              </thead>
              <tbody>
                {rows.map((g) => (
                  <tr key={g.id} className="border-t border-white/5 transition-colors hover:bg-white/5">
                    <td className="px-1 py-1"><Heart id={g.id} title={shortTitle(g.title)} /></td>
                    <td className="max-w-[18rem] px-3 py-2.5 font-semibold"><Link to={`/game/${g.id}`} className="hover:text-cyan-300" title={g.title}>{shortTitle(g.title)}</Link></td>
                    <td className="px-3 py-2.5 tabular-nums text-zinc-300">{g.year ?? '—'}</td>
                    <td className="hidden max-w-[14rem] truncate px-3 py-2.5 text-zinc-400 md:table-cell" title={g.launchbox?.developer ? `Developer: ${g.launchbox.developer}` : undefined}>{g.maker ?? '—'}</td>
                    <td className="hidden max-w-[10rem] truncate px-3 py-2.5 text-zinc-400 xl:table-cell">{g.launchbox?.genres?.join(', ') || '—'}</td>
                    <td className="px-3 py-2.5"><span className="inline-flex items-center gap-2" style={{ color: categoryColor(g.category) }}><span className="h-2 w-2 rounded-full" style={{ background: categoryColor(g.category) }} />{categoryLabel(g.category)}</span></td>
                    <td className="hidden px-3 py-2.5 sm:table-cell"><StarsStatic value={user.ratings[g.id] ?? 0} /></td>
                  </tr>
                ))}
                {!rows.length && (
                  <tr><td colSpan={COLS.length} className="px-4 py-10 text-center text-zinc-500">
                    {lib === 'favorites' ? 'No favorites yet. Tap a heart to add one.' : lib === 'recent' ? 'Nothing viewed yet. Open a game page and it shows up here.' : 'No games match.'}
                  </td></tr>
                )}
              </tbody>
            </table>
          </div>
        </div>
      </div>
    </div>
  )
}
