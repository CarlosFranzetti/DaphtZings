import { describe, expect, it } from 'vitest'
import { byRecency, categoryCounts, factsLine, filterGames, formatReleaseDate, libraryCounts, libraryGames, sortGames } from './catalog'
import type { Game } from './types'

const g = (id: string, title: string, year: number | null, category: Game['category'], maker: string | null = null): Game => ({
  id, workId: id, title, sortTitle: title, engine: 'daphne', category, year, maker, summary: '', origin: null, launch: null,
  media: { dir: null, files: [] }, scriptPackage: null, controls: 'joystick', players: 1, bezel: null, mameSet: null,
  historyFile: `history/${id}.md`, links: [], tags: [], status: null,
})
const games = [
  g('b', 'Space Ace', 1983, 'arcade-original', 'Cinematronics'),
  g('a', "Dragon's Lair", 1983, 'arcade-original', 'Cinematronics'),
  g('c', 'Fan Quest', null, 'fan-made'),
  g('d', 'Cliff Hanger', 1983, 'singe-port', 'Stern'),
]

describe('catalog helpers', () => {
  it('filters by text and category', () => {
    expect(filterGames(games, 'dragon').map((x) => x.id)).toEqual(['a'])
    expect(filterGames(games, 'stern').map((x) => x.id)).toEqual(['d'])
    expect(filterGames(games, '', 'fan-made').map((x) => x.id)).toEqual(['c'])
  })
  it('sorts with nulls last in both directions and title tiebreak', () => {
    expect(sortGames(games, 'year').map((x) => x.id)).toEqual(['d', 'a', 'b', 'c'])
    expect(sortGames(games, 'year', 'desc').map((x) => x.id)).toEqual(['d', 'a', 'b', 'c'])
    expect(sortGames(games, 'title', 'desc').map((x) => x.id)).toEqual(['b', 'c', 'a', 'd'])
  })
  it('counts categories', () => {
    expect(categoryCounts(games)).toEqual({ 'arcade-original': 2, 'fan-made': 1, 'singe-port': 1 })
  })
})

describe('library views', () => {
  const lg = (id: string, category: Game['category'], engine: Game['engine'] = 'singe'): Game => ({ ...games[0], id, workId: id, title: id, sortTitle: id, category, engine })
  const set = [lg('a', 'arcade-original', 'daphne'), lg('b', 'fan-made'), lg('c', 'singe-port'), lg('d', 'lightgun')]
  const ctx = { favorites: new Set(['c', 'zz']), recent: ['d', 'a', 'gone'] }
  it('applies playlists and categories', () => {
    expect(libraryGames(set, 'favorites', ctx).map((x) => x.id)).toEqual(['c'])
    expect(libraryGames(set, 'recent', ctx).map((x) => x.id).sort()).toEqual(['a', 'd'])
    expect(libraryGames(set, 'laserdisc', ctx).map((x) => x.id)).toEqual(['a'])
    expect(libraryGames(set, 'fan', ctx).map((x) => x.id)).toEqual(['b'])
    expect(libraryGames(set, 'lightgun', ctx).map((x) => x.id)).toEqual(['d'])
    expect(libraryGames(set, 'all', ctx, 'b').map((x) => x.id)).toEqual(['b'])
  })
  it('counts every entry and orders recents by recency', () => {
    const c = libraryCounts(set, ctx)
    expect(c).toMatchObject({ all: 4, favorites: 1, recent: 2, laserdisc: 1, fan: 1, 'fan-made': 1, lightgun: 1 })
    expect(libraryCounts(set, ctx, 'lightgun').all).toBe(1)
    expect(byRecency(set, ctx.recent).map((x) => x.id)).toEqual(['d', 'a'])
  })
  it('sorts by rating with unrated last, and searches launchbox facts', () => {
    expect(sortGames(set, 'rating', 'desc', { b: 5, d: 2 }).map((x) => x.id)).toEqual(['b', 'd', 'a', 'c'])
    expect(sortGames(set, 'rating', 'asc', { b: 5, d: 2 }).map((x) => x.id)).toEqual(['d', 'b', 'a', 'c'])
    const withLb = { ...set[0], launchbox: { launchboxId: 1, developer: 'Acme Labs', publisher: null, genres: ['Shooter'], maxPlayers: 2, releaseDate: '1983-06-19' } }
    expect(filterGames([withLb, set[1]], 'acme').map((x) => x.id)).toEqual(['a'])
    expect(filterGames([withLb, set[1]], 'shooter').map((x) => x.id)).toEqual(['a'])
  })
  it('formats release dates and fact lines', () => {
    expect(formatReleaseDate('1983-06-19')).toBe('Jun 19, 1983')
    expect(formatReleaseDate('1983')).toBe('1983')
    expect(formatReleaseDate(null)).toBeNull()
    expect(factsLine({ ...set[0], launchbox: { launchboxId: 1, developer: 'Acme', publisher: null, genres: ['Action'], maxPlayers: 2, releaseDate: null } })).toBe('Action · Acme · 2 players')
  })
})
