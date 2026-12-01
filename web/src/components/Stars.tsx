import { actions, useUserData } from '../lib/userData'

/** Read-only compact stars, e.g. in the list. */
export function StarsStatic({ value }: { value: number }) {
  if (!value) return <span className="text-zinc-600" aria-label="Not rated">—</span>
  return <span className="whitespace-nowrap tracking-tight text-amber-300" role="img" aria-label={`${value} out of 5 stars`}>{'★'.repeat(value)}<span className="text-zinc-600">{'★'.repeat(5 - value)}</span></span>
}

/** Star rating 1-5 stored in this browser. Click the current rating again to clear it. */
export function StarRating({ id, title }: { id: string; title: string }) {
  const value = useUserData().ratings[id] ?? 0
  return (
    <div role="group" aria-label={`Your rating for ${title}`} className="flex items-center gap-0.5">
      {[1, 2, 3, 4, 5].map((n) => (
        <button
          key={n}
          type="button"
          onClick={() => actions.setRating(id, value === n ? 0 : n)}
          aria-pressed={value >= n}
          aria-label={`${n} star${n > 1 ? 's' : ''}${value === n ? ' (click to clear)' : ''}`}
          className={`h-9 w-8 text-2xl leading-none transition hover:scale-110 focus-visible:outline focus-visible:outline-2 focus-visible:outline-cyan-300 ${value >= n ? 'text-amber-300' : 'text-zinc-600 hover:text-amber-200'}`}
        >★</button>
      ))}
      {value > 0 && <span className="ml-1 text-xs text-zinc-400">{value}/5</span>}
    </div>
  )
}
