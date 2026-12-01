// Copies shared catalog + history into public/data and writes history-index.json.
import { cpSync, existsSync, mkdirSync, readdirSync, rmSync, writeFileSync } from 'node:fs'
import { dirname, join } from 'node:path'
import { fileURLToPath } from 'node:url'

const root = join(dirname(fileURLToPath(import.meta.url)), '..')
const srcData = join(root, '..', 'data')
const out = join(root, 'public', 'data')

rmSync(out, { recursive: true, force: true })
mkdirSync(join(out, 'history'), { recursive: true })

const catalog = join(srcData, 'catalog.json')
if (!existsSync(catalog)) {
  console.error('copy-data: missing ' + catalog)
  process.exit(1)
}
cpSync(catalog, join(out, 'catalog.json'))

// Optional curated gameplay videos (the Watch section works without it).
const videos = join(srcData, 'videos.json')
if (existsSync(videos)) cpSync(videos, join(out, 'videos.json'))

const histDir = join(srcData, 'history')
const ids = []
if (existsSync(histDir)) {
  for (const f of readdirSync(histDir).sort()) {
    if (!f.endsWith('.md')) continue
    cpSync(join(histDir, f), join(out, 'history', f))
    ids.push(f.slice(0, -3))
  }
}
writeFileSync(join(out, 'history-index.json'), JSON.stringify({ workIds: ids }, null, 2))
console.log(`copy-data: catalog.json + ${ids.length} history file(s)`)
