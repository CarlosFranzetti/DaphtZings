// YouTube link parsing + embed/watch URL helpers. Only YouTube's official embedded player is ever used:
// nothing is downloaded, extracted or proxied.

export interface YouTubeLink {
  id: string
  /** Start offset in seconds (> 0) or undefined. */
  start?: number
}

const ID_RE = /^[A-Za-z0-9_-]{11}$/

export const isValidVideoId = (s: string): boolean => ID_RE.test(s)

/** `90`, `90s`, `1m30s`, `1h2m3s`, `1m30`, `1:30`, `1:02:03` -> seconds, or null when invalid/zero. */
export function parseTimestamp(raw: string): number | null {
  const t = raw.trim().toLowerCase()
  if (!t) return null
  const positive = (n: number): number | null => (Number.isFinite(n) && n > 0 ? n : null)
  if (t.includes(':')) {
    const parts = t.split(':')
    if (parts.length < 2 || parts.length > 3) return null
    let total = 0
    for (const p of parts) {
      if (!/^\d{1,6}$/.test(p)) return null
      total = total * 60 + Number(p)
    }
    return positive(total)
  }
  if (/^\d+$/.test(t)) return t.length <= 7 ? positive(Number(t)) : null
  const m = /^(?:(\d{1,7})h)?(?:(\d{1,7})m)?(?:(\d{1,7})s?)?$/.exec(t)
  if (!m) return null
  return positive(Number(m[1] ?? 0) * 3600 + Number(m[2] ?? 0) * 60 + Number(m[3] ?? 0))
}

/** Parses watch?v=, youtu.be/, /shorts/, /embed/, /live/, /v/, m./music./www. hosts, tracking params,
 *  start times (t=90, t=1m30s, start=, #t=) or a bare 11-char ID. */
export function parseYouTubeLink(input: string): YouTubeLink | null {
  let text = input.trim().replace(/^[<>"']+|[<>"']+$/g, '')
  if (!text) return null
  if (isValidVideoId(text)) return { id: text }

  if (text.includes('://')) {
    if (!/^https?:\/\//i.test(text)) return null
  } else {
    text = `https://${text}`
  }
  let url: URL
  try { url = new URL(text) } catch { return null }

  let host = url.hostname.toLowerCase()
  if (host.startsWith('www.')) host = host.slice(4)
  const isShort = host === 'youtu.be'
  const isYT = host === 'youtube.com' || host.endsWith('.youtube.com')
    || host === 'youtube-nocookie.com' || host.endsWith('.youtube-nocookie.com')
  if (!isShort && !isYT) return null

  const segs = url.pathname.split('/').filter(Boolean)
  let candidate: string | null | undefined
  if (isShort) candidate = segs[0]
  else if (segs.length === 0) candidate = url.searchParams.get('v')
  else {
    switch (segs[0].toLowerCase()) {
      case 'shorts': case 'embed': case 'live': case 'v': case 'e': candidate = segs[1]; break
      case 'watch': candidate = url.searchParams.get('v'); break
      default: candidate = null
    }
  }
  if (!candidate || !isValidVideoId(candidate)) return null

  let start: number | null = null
  for (const name of ['t', 'start', 'time_continue']) {
    const v = url.searchParams.get(name)
    if (v != null) { start = parseTimestamp(v); if (start) break }
  }
  if (!start && url.hash.toLowerCase().startsWith('#t=')) start = parseTimestamp(url.hash.slice(3))
  return start ? { id: candidate, start } : { id: candidate }
}

/** YouTube's official privacy-enhanced embed. `autoplay` is only for embeds opened by a user click (the click is the gesture). */
export function embedUrl(id: string, start?: number, autoplay = false): string {
  const q = new URLSearchParams({ rel: '0', modestbranding: '1', playsinline: '1' })
  if (start && start > 0) q.set('start', String(Math.floor(start)))
  if (autoplay) q.set('autoplay', '1')
  return `https://www.youtube-nocookie.com/embed/${id}?${q.toString()}`
}

export function watchUrl(id: string, start?: number): string {
  return `https://www.youtube.com/watch?v=${id}${start && start > 0 ? `&t=${Math.floor(start)}s` : ''}`
}

export function formatDuration(sec: number | null | undefined): string | null {
  if (!sec || sec <= 0) return null
  const h = Math.floor(sec / 3600), m = Math.floor((sec % 3600) / 60), s = sec % 60
  const pad = (n: number) => String(n).padStart(2, '0')
  return h > 0 ? `${h}:${pad(m)}:${pad(s)}` : `${m}:${pad(s)}`
}
