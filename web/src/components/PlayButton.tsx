import { playUrl } from '../lib/catalog'

export function PlayButton({ id, accent, className = '' }: { id: string; accent?: string; className?: string }) {
  return (
    <a
      href={playUrl(id)}
      className={`btn btn-primary ${className}`}
      style={{ ['--accent' as string]: accent }}
      title="Opens the game in the DaphtZings Mac app. Requires the Mac app to be installed (the web version cannot run games)."
      aria-label="Play on Mac (requires the DaphtZings Mac app)"
    >
      <span aria-hidden="true">▶</span> Play on Mac
    </a>
  )
}
