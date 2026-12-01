export function Logo({ size = 34 }: { size?: number }) {
  return (
    <svg width={size} height={size} viewBox="0 0 40 40" aria-hidden="true" className="shrink-0">
      <defs>
        <linearGradient id="lg-ring" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stopColor="#22d3ee" /><stop offset=".5" stopColor="#d946ef" /><stop offset="1" stopColor="#f5a524" /></linearGradient>
      </defs>
      <g className="spin-slow">
        <circle cx="20" cy="20" r="17" fill="none" stroke="url(#lg-ring)" strokeWidth="3" />
        <circle cx="20" cy="20" r="11" fill="none" stroke="url(#lg-ring)" strokeWidth="1.2" opacity=".6" strokeDasharray="3 3" />
        <path d="M20 3 A17 17 0 0 1 37 20" fill="none" stroke="#fff" strokeWidth="2" strokeLinecap="round" opacity=".8" />
      </g>
      <circle cx="20" cy="20" r="4" fill="#05060a" stroke="#fff" strokeWidth="1.5" />
    </svg>
  )
}

export function Wordmark({ size = 34 }: { size?: number }) {
  return (
    <span className="inline-flex items-center gap-2.5">
      <Logo size={size} />
      <span className="font-display text-xl tracking-tight sm:text-2xl" style={{ textShadow: '0 0 18px rgba(34,211,238,.45)' }}>
        Daph<span className="text-cyan-300">tZ</span>ings
      </span>
    </span>
  )
}
