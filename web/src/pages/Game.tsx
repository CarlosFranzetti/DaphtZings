import { useEffect } from 'react'
import { Link, useParams } from 'react-router-dom'
import ReactMarkdown from 'react-markdown'
import remarkGfm from 'remark-gfm'
import { useCatalog, useHistory } from '../lib/data'
import { categoryColor, categoryLabel } from '../lib/categories'
import { formatReleaseDate } from '../lib/catalog'
import { actions } from '../lib/userData'
import { Heart } from '../components/Heart'
import { StarRating } from '../components/Stars'
import type { Game as GameT } from '../lib/types'
import { Marquee } from '../components/Marquee'
import { PlayButton } from '../components/PlayButton'
import { Watch } from '../components/Watch'
import { ErrorBox, Loading } from '../components/Status'
import NotFound from './NotFound'

export function installFiles(g: GameT): { label: string; value: string }[] {
  const l = g.launch
  if (!l) return []
  const out: { label: string; value: string }[] = []
  if (l.rom) out.push({ label: 'ROM zip (roms/)', value: l.rom })
  if (l.zlua) out.push({ label: 'Singe zip (roms/)', value: l.zlua })
  if (l.script) out.push({ label: 'Singe script folder', value: l.script })
  if (l.vldpFolder) out.push({ label: 'Video folder (vldp/)', value: `${l.vldpFolder}/` })
  if (l.framefile) out.push({ label: 'Frame file', value: `${l.vldpFolder ? l.vldpFolder + '/' : ''}${l.framefile}` })
  const dir = g.media.dir && g.media.dir !== '.' ? g.media.dir : ''
  for (const f of g.media.files) out.push({ label: 'Media (.m2v + same-name .ogg)', value: `${l.vldpFolder ? l.vldpFolder + '/' : ''}${dir}${f}` })
  if (l.usealt) out.push({ label: 'Start-up argument', value: `-usealt ${l.usealt}` })
  return out
}

const Fact = ({ k, v }: { k: string; v: React.ReactNode }) => (
  <div className="flex justify-between gap-4 border-b border-white/5 py-2 text-sm last:border-0"><dt className="text-zinc-400">{k}</dt><dd className="text-right font-semibold">{v}</dd></div>
)

export default function GamePage() {
  const { id } = useParams()
  const { games, loading, error } = useCatalog()
  const g = games.find((x) => x.id === id)
  const { history, loading: hLoading } = useHistory(g?.workId)
  const gid = g?.id
  useEffect(() => { if (gid) actions.markViewed(gid) }, [gid]) // feeds the Recently viewed playlist

  if (error) return <ErrorBox message={error} />
  if (loading) return <Loading />
  if (!g) return <NotFound what="game" />
  const color = categoryColor(g.category)
  const versions = games.filter((x) => x.workId === g.workId)
  const files = installFiles(g)
  const sources = [...(history?.meta.sources ?? []), ...g.links.filter((l) => !history?.meta.sources.some((s) => s.url === l.url))]
  const title = g.title

  return (
    <article className="mx-auto max-w-6xl px-4 py-8" style={{ ['--accent' as string]: color }}>
      <Link to="/" className="text-sm text-zinc-400 hover:text-white">← Library</Link>
      <header className="mt-3 grid gap-6 md:grid-cols-2">
        <div className="overflow-hidden rounded-2xl" style={{ boxShadow: `0 0 60px -10px ${color}` }}>
          <Marquee game={g} className="aspect-video w-full" />
        </div>
        <div className="flex flex-col justify-center gap-3">
          <span className="chip w-fit" style={{ color }}><span className="h-2 w-2 rounded-full" style={{ background: color }} />{categoryLabel(g.category)}</span>
          <h1 className="text-3xl leading-tight sm:text-4xl" style={{ textShadow: `0 0 26px ${color}77` }}>{title}</h1>
          <p className="text-zinc-300">{[g.year, g.maker].filter(Boolean).join(' · ')}</p>
          <p className="text-zinc-400">{g.summary}</p>
          <div className="mt-1 flex flex-wrap items-center gap-x-6 gap-y-1">
            <StarRating id={g.id} title={g.title} />
            <span className="inline-flex items-center gap-1 text-sm text-zinc-400"><Heart id={g.id} title={g.title} size="text-2xl" />Favorite</span>
          </div>
          <div className="mt-2 flex flex-wrap gap-3"><PlayButton id={g.id} accent={color} /></div>
        </div>
      </header>

      <Watch game={g} accent={color} />

      <div className="mt-10 grid gap-8 lg:grid-cols-[1fr_20rem]">
        <section aria-labelledby="hist-h" className="glass rounded-2xl p-6">
          <h2 id="hist-h" className="text-2xl">History</h2>
          {hLoading ? <Loading /> : history ? (
            <div className="prose-hist">
              <p className="text-xs text-zinc-500">
                {history.meta.platform}{history.meta.confidence ? ` · confidence: ${history.meta.confidence}` : ''}
              </p>
              <ReactMarkdown remarkPlugins={[remarkGfm]} components={{ a: (p) => <a {...p} target="_blank" rel="noopener noreferrer" /> }}>{history.body}</ReactMarkdown>
            </div>
          ) : (
            <p className="mt-3 text-zinc-400">The history write-up for this title is not published yet.{g.origin ? ` Origin: ${g.origin}.` : ''}</p>
          )}
        </section>

        <aside className="flex flex-col gap-6">
          <section aria-labelledby="facts-h" className="glass rounded-2xl p-5">
            <h2 id="facts-h" className="mb-2 text-lg">Facts</h2>
            <dl>
              <Fact k="Year" v={g.year ?? '—'} />
              <Fact k="Maker" v={g.maker ?? '—'} />
              <Fact k="Engine" v={g.engine} />
              <Fact k="Controls" v={g.controls} />
              <Fact k="Players" v={g.launchbox?.maxPlayers ?? g.players} />
              {g.launchbox?.releaseDate && <Fact k="Released" v={formatReleaseDate(g.launchbox.releaseDate)} />}
              {g.launchbox?.developer && <Fact k="Developer" v={g.launchbox.developer} />}
              {g.launchbox?.publisher && <Fact k="Publisher" v={g.launchbox.publisher} />}
              {g.launchbox && g.launchbox.genres.length > 0 && <Fact k="Genre" v={g.launchbox.genres.join(' · ')} />}
              {g.mameSet && <Fact k="MAME set" v={g.mameSet} />}
              {g.status && <Fact k="Status" v={g.status} />}
              {g.launch && <Fact k="Game type" v={g.launch.gameType} />}
            </dl>
          </section>

          {versions.length > 1 && (
            <section aria-labelledby="ver-h" className="glass rounded-2xl p-5">
              <h2 id="ver-h" className="mb-2 text-lg">Versions</h2>
              <ul className="space-y-1 text-sm">
                {versions.map((v) => (
                  <li key={v.id}>{v.id === g.id ? <span className="font-bold" aria-current="page">{v.title}</span> : <Link className="text-cyan-300 hover:underline" to={`/game/${v.id}`}>{v.title}</Link>} <span className="text-zinc-500">{[v.year, v.engine].filter(Boolean).join(' · ')}</span></li>
                ))}
              </ul>
            </section>
          )}

          <section aria-labelledby="inst-h" className="glass rounded-2xl p-5">
            <h2 id="inst-h" className="mb-2 text-lg">How to install</h2>
            {files.length ? (
              <>
                <p className="mb-3 text-xs text-zinc-400">LaserCade does not host ROMs or video. Place your own copies of these files in your Hypseus home:</p>
                <ul className="space-y-2 text-xs">
                  {files.map((f, n) => (
                    <li key={n}><span className="block text-zinc-500">{f.label}</span><code className="break-all rounded bg-black/40 px-1.5 py-0.5 text-cyan-200">{f.value}</code></li>
                  ))}
                </ul>
                {g.scriptPackage && <p className="mt-3 text-xs text-zinc-400">Script package: <code className="text-cyan-200">{g.scriptPackage}</code></p>}
              </>
            ) : <p className="text-sm text-zinc-400">{g.category === 'history-only' ? 'This title is not emulated, so there is nothing to install.' : 'No launch information for this title.'}</p>}
          </section>

          <section aria-labelledby="src-h" className="glass rounded-2xl p-5">
            <h2 id="src-h" className="mb-2 text-lg">Sources &amp; links</h2>
            {sources.length ? (
              <ul className="list-disc space-y-1 pl-5 text-sm">
                {sources.map((s) => <li key={s.url}><a className="break-words text-cyan-300 hover:underline" href={s.url} target="_blank" rel="noopener noreferrer">{s.label}</a></li>)}
              </ul>
            ) : <p className="text-sm text-zinc-400">No links listed.</p>}
          </section>
        </aside>
      </div>
    </article>
  )
}
