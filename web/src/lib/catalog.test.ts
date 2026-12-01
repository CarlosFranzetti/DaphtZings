import { describe, expect, it } from 'vitest'
import { categoryCounts, filterGames, sortGames } from './catalog'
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
