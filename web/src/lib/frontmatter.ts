import type { HistoryMeta } from './types'

function unquote(v: string): string {
  const t = v.trim()
  if ((t.startsWith('"') && t.endsWith('"')) || (t.startsWith("'") && t.endsWith("'"))) return t.slice(1, -1)
  return t
}

/** Tiny front-matter parser: scalar keys plus a `sources:` list of {label,url}. */
export function parseFrontMatter(raw: string): { meta: HistoryMeta; body: string } {
  const text = raw.replace(/^﻿/, '').replace(/\r\n/g, '\n')
  const meta: HistoryMeta = { sources: [] }
  if (!text.startsWith('---\n')) return { meta, body: text }
  const end = text.indexOf('\n---', 4)
  if (end === -1) return { meta, body: text }
  const block = text.slice(4, end)
  const after = text.indexOf('\n', end + 1)
  const body = after === -1 ? '' : text.slice(after + 1)

  let listKey: string | null = null
  let current: Record<string, string> | null = null
  for (const line of block.split('\n')) {
    if (!line.trim()) continue
    const item = /^\s+-\s*(.*)$/.exec(line)
    if (item && listKey === 'sources') {
      current = {}
      meta.sources.push(current as never)
      const kv = /^(\w+):\s*(.*)$/.exec(item[1])
      if (kv) current[kv[1]] = unquote(kv[2])
      continue
    }
    const cont = /^\s+(\w+):\s*(.*)$/.exec(line)
    if (cont && current && listKey === 'sources') {
      current[cont[1]] = unquote(cont[2])
      continue
    }
    const kv = /^(\w+):\s*(.*)$/.exec(line)
    if (kv) {
      listKey = kv[2].trim() === '' ? kv[1] : null
      current = null
      if (kv[2].trim() !== '') meta[kv[1]] = unquote(kv[2])
    }
  }
  meta.sources = meta.sources.filter((s) => s && s.url).map((s) => ({ label: s.label || s.url, url: s.url }))
  return { meta, body }
}
