import { useId } from 'react'
import type { Game } from '../lib/types'
import { categoryColor } from '../lib/categories'
import { hash, rng, wrapTitle } from '../lib/art'

/** Original procedural marquee / title card rendered as SVG from the title + category colour. */
export function Marquee({ game, className = '', label = true }: { game: Game; className?: string; label?: boolean }) {
  const uid = useId().replace(/:/g, '')
  const color = categoryColor(game.category)
  const r = rng(hash(game.id))
  const cx = 60 + r() * 280, cy = 60 + r() * 80
  const lines = wrapTitle(game.title, 13)
  const fs = Math.min(40, 150 / (lines.length + 0.6))
  return (
    <svg viewBox="0 0 400 225" className={className} role={label ? 'img' : undefined} aria-label={label ? `Placeholder art for ${game.title}` : undefined} aria-hidden={label ? undefined : true} preserveAspectRatio="xMidYMid slice">
      <defs>
        <linearGradient id={`bg${uid}`} x1="0" y1="0" x2="1" y2="1"><stop offset="0" stopColor="#05060a" /><stop offset="1" stopColor="#1a1f36" /></linearGradient>
        <filter id={`gl${uid}`} x="-20%" y="-20%" width="140%" height="140%"><feGaussianBlur stdDeviation="3" result="b" /><feMerge><feMergeNode in="b" /><feMergeNode in="SourceGraphic" /></feMerge></filter>
        <pattern id={`sc${uid}`} width="4" height="4" patternUnits="userSpaceOnUse"><rect width="4" height="1.4" fill="#000" opacity=".28" /></pattern>
      </defs>
      <rect width="400" height="225" fill={`url(#bg${uid})`} />
      {[0, 1, 2, 3, 4, 5].map((i) => (
        <circle key={i} cx={cx} cy={cy} r={34 + i * 34} fill="none" stroke={color} strokeWidth="2" opacity={0.5 - i * 0.07} />
      ))}
      <circle cx={cx} cy={cy} r="9" fill={color} opacity=".6" />
      <rect width="400" height="225" fill={`url(#sc${uid})`} />
      <g filter={`url(#gl${uid})`} fontFamily="Rubik, Exo 2, system-ui, sans-serif" fontWeight="900" fill="#fff" textAnchor="middle">
        {lines.map((l, i) => (
          <text key={i} x="200" y={112 + (i - (lines.length - 1) / 2) * fs * 1.08 + fs * 0.35} fontSize={fs} textLength={l.length * fs * 0.62 > 360 ? 360 : undefined} lengthAdjust="spacingAndGlyphs">{l}</text>
        ))}
      </g>
      {game.year ? <text x="384" y="212" textAnchor="end" fontSize="18" fontWeight="800" fill={color} fontFamily="Exo 2, sans-serif">{game.year}</text> : null}
      <rect x="3" y="3" width="394" height="219" rx="10" fill="none" stroke={color} strokeWidth="4" filter={`url(#gl${uid})`} />
    </svg>
  )
}
