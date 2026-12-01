import { NavLink, Outlet } from 'react-router-dom'
import { Wordmark } from './Logo'

const links = [
  { to: '/', label: 'Flip', end: true },
  { to: '/list', label: 'List' },
  { to: '/arcade', label: '3D Arcade' },
  { to: '/about', label: 'About' },
]

export function Layout() {
  return (
    <div className="flex min-h-screen flex-col">
      <a href="#main" className="sr-only focus:not-sr-only focus:absolute focus:left-2 focus:top-2 focus:z-50 focus:rounded focus:bg-cyan-300 focus:px-3 focus:py-1 focus:text-black">Skip to content</a>
      <header className="glass sticky top-0 z-40 border-x-0 border-t-0">
        <nav className="mx-auto flex max-w-7xl flex-wrap items-center justify-between gap-2 px-4 py-2.5" aria-label="Main">
          <NavLink to="/" aria-label="DaphtZings home"><Wordmark /></NavLink>
          <ul className="flex items-center gap-1">
            {links.map((l) => (
              <li key={l.to}>
                <NavLink
                  to={l.to}
                  end={l.end}
                  className={({ isActive }) => `rounded-full px-3 py-1.5 text-sm font-bold transition duration-200 sm:px-4 ${isActive ? 'bg-white/15 text-white shadow-[0_0_18px_-4px_#22d3ee]' : 'text-zinc-400 hover:bg-white/10 hover:text-white'}`}
                >{l.label}</NavLink>
              </li>
            ))}
          </ul>
        </nav>
      </header>
      <main id="main" className="flex-1"><Outlet /></main>
    </div>
  )
}
