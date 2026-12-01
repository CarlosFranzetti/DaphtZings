import { describe, expect, it } from 'vitest'
import { buildPlaylist, curatedItem, cycleIndex } from './playlist'
import type { CuratedVideo, UserVideo } from './videoStore'

const cv = (id: string, extra: Partial<CuratedVideo> = {}): CuratedVideo => ({
  youtubeId: id, title: `T ${id}`, channel: 'Ch', durationSec: 100, kind: 'longplay', complete: true, version: 'arcade',
  verified: true, source: '', embeddable: null, condition: null, ...extra,
})
const uv = (id: string, extra: Partial<UserVideo> = {}): UserVideo => ({ youtubeId: id, added: 1, ...extra })

describe('playlist', () => {
  it('lists curated videos first, then user links, without repeats', () => {
    const list = buildPlaylist([cv('aaaaaaaaaaa'), cv('bbbbbbbbbbb')], [uv('ccccccccccc', { start: 30 }), uv('aaaaaaaaaaa')])
    expect(list.map((i) => [i.id, i.user])).toEqual([['aaaaaaaaaaa', false], ['bbbbbbbbbbb', false], ['ccccccccccc', true]])
    expect(list[2].start).toBe(30)
    expect(list[2].title).toContain('ccccccccccc')
  })
  it('labels curated videos with kind, completeness and version', () => {
    expect(curatedItem(cv('aaaaaaaaaaa')).badges).toEqual(['Longplay', 'Complete', 'Arcade'])
    expect(buildPlaylist([], [])).toEqual([])
  })
  it('cycles with wrap-around', () => {
    expect(cycleIndex(0, 1, 3)).toBe(1)
    expect(cycleIndex(2, 1, 3)).toBe(0)
    expect(cycleIndex(0, -1, 3)).toBe(2)
    expect(cycleIndex(0, 1, 1)).toBe(0)
    expect(cycleIndex(0, 1, 0)).toBe(-1)
  })
})
