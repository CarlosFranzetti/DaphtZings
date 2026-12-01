import { actions, useUserData } from '../lib/userData'

/** Favorite toggle (heart), stored in this browser. */
export function Heart({ id, title, className = '', size = 'text-lg' }: { id: string; title: string; className?: string; size?: string }) {
  const on = useUserData().favorites.has(id)
  return (
    <button
      type="button"
      onClick={(e) => { e.preventDefault(); e.stopPropagation(); actions.toggleFavorite(id) }}
      aria-pressed={on}
      aria-label={on ? `Remove ${title} from favorites` : `Add ${title} to favorites`}
      title={on ? 'Remove from favorites' : 'Add to favorites'}
      className={`inline-flex h-9 w-9 items-center justify-center rounded-full leading-none transition hover:bg-white/10 focus-visible:outline focus-visible:outline-2 focus-visible:outline-cyan-300 ${size} ${on ? 'text-rose-400' : 'text-zinc-500 hover:text-zinc-200'} ${className}`}
    >{on ? '♥' : '♡'}</button>
  )
}
