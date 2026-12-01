import { useMemo, useState } from 'react'
import { Link } from 'react-router-dom'
import { useCatalog } from '../lib/data'
import { categoryCounts, filterGames, sortGames, shortTitle, type SortKey } from '../lib/catalog'
import { CATEGORIES, categoryColor, categoryLabel } from '../lib/categories'
import type { Category } from '../lib/types'
import { ErrorBox, Loading } from '../components/Status'

const COLS: { key: SortKey; label: string; hide?: string }[] = [
  { key: 'title', label: 'Title' },
  { key: 'year', label: 'Year' },
  { key: 'maker', label: 'Maker', hide: 'hidden md:table-cell' },
  { key: 'category', label: 'Category' },
  { key: 'engine', label: 'Engine', hide: 'hidden sm:table-cell' },
]

export default function List() {
  const { games, loading, error } = useCatalog()
  const [text, setText] = useState('')
  const [cat, setCat] = useState<Category | 'all'>('all')
  const [sort, setSort] = useState<SortKey>('title')
  const [dir, setDir] = useState<'asc' | 'desc'>('asc')
  const counts = useMemo(() => categoryCounts(filterGames(games, text)), [games, text])
  const rows = useMemo(() => sortGames(filterGames(games, text, cat), sort, dir), [games, text, cat, sort, dir])

  if (error) return <ErrorBox message={error} />
  if (loading) return <Loading />

  const total = Object.values(counts).reduce((a, b) => a + b, 0)
  const toggle = (k: SortKey) => { if (k === sort) setDir(dir === 'asc' ? 'desc' : 'asc'); else { setSort(k); setDir('asc') } }

  return (
    <div className="mx-auto max-w-7xl px-4 py-8">
      <h1 className="text-3xl sm:text-4xl">Library</h1>
      <div className="mt-4 flex flex-col gap-4">
        <label className="block">
          <span className="sr-only">Search games</span>
          <input
            type="search" value={text} onChange={(e) => setText(e.target.value)} placeholder="Search title, maker, year…"
            className="glass w-full rounded-full px-5 py-3 text-base text-white placeholder:text-zinc-500 sm:max-w-md"
          />
        </label>
        <div className="flex flex-wrap gap-2" role="group" aria-label="Filter by category">
          <button className="chip" aria-pressed={cat === 'all'} onClick={() => setCat('all')} style={cat === 'all' ? { borderColor: '#fff' } : undefined}>All <b>{total}</b></button>
          {CATEGORIES.map((c) => (
            <button key={c.id} className="chip" aria-pressed={cat === c.id} onClick={() => setCat(cat === c.id ? 'all' : c.id)}
              style={{ color: c.color, borderColor: cat === c.id ? c.color : undefined, boxShadow: cat === c.id ? `0 0 14px -2px ${c.color}` : undefined }}>
              {c.label} <b>{counts[c.id] ?? 0}</b>
            </button>
          ))}
        </div>
      </div>

      <div className="glass mt-5 overflow-x-auto rounded-2xl">
        <table className="w-full text-left text-sm">
          <caption className="sr-only">Games, {rows.length} shown</caption>
          <thead className="text-xs uppercase tracking-wider text-zinc-400">
            <tr>
              {COLS.map((c) => (
                <th key={c.key} scope="col" className={`px-4 py-3 ${c.hide ?? ''}`} aria-sort={sort === c.key ? (dir === 'asc' ? 'ascending' : 'descending') : 'none'}>
                  <button onClick={() => toggle(c.key)} className="font-bold uppercase hover:text-white">
                    {c.label} {sort === c.key ? (dir === 'asc' ? '▲' : '▼') : ''}
                  </button>
                </th>
              ))}
            </tr>
          </thead>
          <tbody>
            {rows.map((g) => (
              <tr key={g.id} className="border-t border-white/5 transition-colors hover:bg-white/5">
                <td className="max-w-[18rem] px-4 py-2.5 font-semibold"><Link to={`/game/${g.id}`} className="hover:text-cyan-300" title={g.title}>{shortTitle(g.title)}</Link></td>
                <td className="px-4 py-2.5 tabular-nums text-zinc-300">{g.year ?? '—'}</td>
                <td className="hidden max-w-[16rem] truncate px-4 py-2.5 text-zinc-400 md:table-cell">{g.maker ?? '—'}</td>
                <td className="px-4 py-2.5"><span className="inline-flex items-center gap-2" style={{ color: categoryColor(g.category) }}><span className="h-2 w-2 rounded-full" style={{ background: categoryColor(g.category) }} />{categoryLabel(g.category)}</span></td>
                <td className="hidden px-4 py-2.5 text-zinc-400 sm:table-cell">{g.engine}</td>
              </tr>
            ))}
            {!rows.length && <tr><td colSpan={5} className="px-4 py-10 text-center text-zinc-500">No games match.</td></tr>}
          </tbody>
        </table>
      </div>
    </div>
  )
}
