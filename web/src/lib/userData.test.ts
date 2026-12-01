import { describe, expect, it } from 'vitest'
import { FAVORITES_KEY, RATINGS_KEY, RECENT_KEY, RECENT_MAX, clampRating, getFavorites, getRatings, getRecent, pushRecent, setFavorite, setRating, toggleFavorite } from './userData'

const mem = (init: Record<string, string> = {}) => {
  const m = new Map(Object.entries(init))
  return { getItem: (k: string) => m.get(k) ?? null, setItem: (k: string, v: string) => void m.set(k, v) }
}

describe('favorites', () => {
  it('toggles, keeps order and ignores duplicates', () => {
    const s = mem()
    expect(toggleFavorite(s, 'a')).toEqual(['a'])
    expect(toggleFavorite(s, 'b')).toEqual(['a', 'b'])
    expect(setFavorite(s, 'a', true)).toEqual(['b', 'a'])
    expect(toggleFavorite(s, 'b')).toEqual(['a'])
    expect(getFavorites(s)).toEqual(['a'])
  })
  it('survives corrupt storage and a missing storage', () => {
    expect(getFavorites(mem({ [FAVORITES_KEY]: '{nope' }))).toEqual([])
    expect(getFavorites(mem({ [FAVORITES_KEY]: '{"a":1}' }))).toEqual([])
    expect(getFavorites(mem({ [FAVORITES_KEY]: '["a",3,"a","b",""]' }))).toEqual(['a', 'b'])
    expect(toggleFavorite(null, 'a')).toEqual(['a'])
    expect(getFavorites(null)).toEqual([])
  })
})

describe('ratings', () => {
  it('clamps to 0..5 integers and clears on 0', () => {
    expect(clampRating(7)).toBe(5)
    expect(clampRating(-2)).toBe(0)
    expect(clampRating(3.6)).toBe(4)
    expect(clampRating('x')).toBe(0)
    const s = mem()
    expect(setRating(s, 'a', 4)).toEqual({ a: 4 })
    expect(setRating(s, 'b', 9)).toEqual({ a: 4, b: 5 })
    expect(setRating(s, 'a', 0)).toEqual({ b: 5 })
    expect(getRatings(s)).toEqual({ b: 5 })
  })
  it('drops invalid stored values', () => {
    expect(getRatings(mem({ [RATINGS_KEY]: '{"a":3,"b":0,"c":"x","d":99}' }))).toEqual({ a: 3, d: 5 })
    expect(getRatings(mem({ [RATINGS_KEY]: '[1,2]' }))).toEqual({})
  })
})

describe('recently viewed', () => {
  it('puts the newest first without duplicates and caps the length', () => {
    const s = mem()
    pushRecent(s, 'a'); pushRecent(s, 'b'); pushRecent(s, 'a')
    expect(getRecent(s)).toEqual(['a', 'b'])
    for (let i = 0; i < RECENT_MAX + 10; i++) pushRecent(s, `g${i}`)
    expect(getRecent(s)).toHaveLength(RECENT_MAX)
    expect(getRecent(s)[0]).toBe(`g${RECENT_MAX + 9}`)
    expect(getRecent(mem({ [RECENT_KEY]: 'garbage' }))).toEqual([])
  })
})
