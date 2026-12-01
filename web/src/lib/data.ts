import { useEffect, useState } from 'react'
import type { Catalog, Game, HistoryMeta } from './types'
import { parseFrontMatter } from './frontmatter'

const base = import.meta.env.BASE_URL

let catalogPromise: Promise<Catalog> | null = null
export function loadCatalog(): Promise<Catalog> {
  catalogPromise ??= fetch(`${base}data/catalog.json`).then((r) => {
    if (!r.ok) throw new Error(`catalog.json: HTTP ${r.status}`)
    return r.json() as Promise<Catalog>
  })
  return catalogPromise
}

let indexPromise: Promise<Set<string>> | null = null
function loadHistoryIndex(): Promise<Set<string>> {
  indexPromise ??= fetch(`${base}data/history-index.json`)
    .then((r) => (r.ok ? r.json() : { workIds: [] }))
    .then((j: { workIds?: string[] }) => new Set(j.workIds ?? []))
    .catch(() => new Set<string>())
  return indexPromise
}

export interface AsyncState<T> { data: T | null; loading: boolean; error: string | null }

export function useCatalog(): AsyncState<Catalog> & { games: Game[] } {
  const [s, setS] = useState<AsyncState<Catalog>>({ data: null, loading: true, error: null })
  useEffect(() => {
    let live = true
    loadCatalog().then(
      (data) => live && setS({ data, loading: false, error: null }),
      (e: Error) => live && setS({ data: null, loading: false, error: e.message }),
    )
    return () => { live = false }
  }, [])
  return { ...s, games: s.data?.games ?? [] }
}

export interface History { meta: HistoryMeta; body: string }

const historyCache = new Map<string, Promise<History | null>>()
export function loadHistory(workId: string): Promise<History | null> {
  let p = historyCache.get(workId)
  if (!p) {
    p = loadHistoryIndex().then(async (ids) => {
      if (!ids.has(workId)) return null
      const r = await fetch(`${base}data/history/${encodeURIComponent(workId)}.md`)
      if (!r.ok) return null
      return parseFrontMatter(await r.text())
    }).catch(() => null)
    historyCache.set(workId, p)
  }
  return p
}

/** Resolves to null when the history file is missing (never an error). */
export function useHistory(workId: string | undefined): { history: History | null; loading: boolean } {
  const [s, setS] = useState<{ key?: string; history: History | null }>({ history: null })
  useEffect(() => {
    if (!workId) return
    let live = true
    loadHistory(workId).then((h) => live && setS({ key: workId, history: h }))
    return () => { live = false }
  }, [workId])
  const loading = !!workId && s.key !== workId
  return { history: loading ? null : s.history, loading }
}
