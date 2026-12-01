import { describe, expect, it } from 'vitest'
import { embedUrl, formatDuration, isValidVideoId, parseTimestamp, parseYouTubeLink, watchUrl } from './video'
import {
  USER_VIDEOS_KEY, addUserVideo, getUserVideos, moveUserVideo, parseVideosFile, removeUserVideo,
} from './videoStore'

const ID = 'dQw4w9WgXcQ'

describe('parseYouTubeLink', () => {
  it('handles watch URL variants', () => {
    for (const u of [
      `https://www.youtube.com/watch?v=${ID}`, `http://youtube.com/watch?v=${ID}`, `youtube.com/watch?v=${ID}`,
      `www.youtube.com/watch?v=${ID}`, `https://m.youtube.com/watch?v=${ID}`,
      `https://music.youtube.com/watch?v=${ID}&si=abc`, `https://www.youtube.com/watch?feature=share&v=${ID}`,
      `https://www.youtube.com/watch?v=${ID}&list=PLxyz&index=3`, `  https://www.youtube.com/watch?v=${ID} \n`,
      `<https://www.youtube.com/watch?v=${ID}>`,
    ]) expect(parseYouTubeLink(u), u).toEqual({ id: ID })
  })
  it('handles other shapes', () => {
    for (const u of [
      `https://youtu.be/${ID}`, `https://youtu.be/${ID}?si=x`, `youtu.be/${ID}`,
      `https://www.youtube.com/shorts/${ID}`, `https://www.youtube.com/embed/${ID}`,
      `https://www.youtube-nocookie.com/embed/${ID}?rel=0`, `https://www.youtube.com/live/${ID}?feature=share`,
      `https://www.youtube.com/v/${ID}`, ID,
    ]) expect(parseYouTubeLink(u)?.id, u).toBe(ID)
  })
  it('parses start times', () => {
    const s = (u: string) => parseYouTubeLink(u)?.start
    expect(s(`https://youtu.be/${ID}?t=90`)).toBe(90)
    expect(s(`https://youtu.be/${ID}?t=90s`)).toBe(90)
    expect(s(`https://www.youtube.com/watch?v=${ID}&t=1m30s`)).toBe(90)
    expect(s(`https://www.youtube.com/watch?v=${ID}&t=1h2m3s`)).toBe(3723)
    expect(s(`https://www.youtube.com/watch?v=${ID}&start=45`)).toBe(45)
    expect(s(`https://www.youtube.com/embed/${ID}?start=12`)).toBe(12)
    expect(s(`https://www.youtube.com/watch?v=${ID}#t=2m`)).toBe(120)
    expect(s(`https://www.youtube.com/watch?v=${ID}&t=0`)).toBeUndefined()
    expect(parseYouTubeLink(`https://youtu.be/${ID}?t=banana`)).toEqual({ id: ID })
  })
  it('parses timestamps', () => {
    expect(parseTimestamp('90')).toBe(90)
    expect(parseTimestamp('1m30')).toBe(90)
    expect(parseTimestamp('2h')).toBe(7200)
    expect(parseTimestamp('1:30')).toBe(90)
    expect(parseTimestamp('1:02:03')).toBe(3723)
    for (const bad of ['', '-5', '1x', 'abc', 's', '99999999999999999999']) expect(parseTimestamp(bad), bad).toBeNull()
  })
  it('rejects non-YouTube and malformed input', () => {
    for (const u of [
      '', '   ', 'hello world', 'https://vimeo.com/123456789', `https://evilyoutube.com/watch?v=${ID}`,
      `https://youtube.com.evil.example/watch?v=${ID}`, 'https://www.youtube.com/watch?v=tooshort',
      'https://www.youtube.com/playlist?list=PLabcdefghijk', 'https://www.youtube.com/', 'https://www.youtube.com/@chan',
      `ftp://youtu.be/${ID}`, `javascript://youtu.be/${ID}`,
    ]) expect(parseYouTubeLink(u), u).toBeNull()
  })
  it('validates ids and builds urls', () => {
    expect(isValidVideoId(ID)).toBe(true)
    expect(isValidVideoId('short')).toBe(false)
    expect(isValidVideoId('dQw4w9WgXc!')).toBe(false)
    expect(embedUrl(ID)).toBe(`https://www.youtube-nocookie.com/embed/${ID}?rel=0&modestbranding=1&playsinline=1`)
    expect(embedUrl(ID, 30)).toContain('&start=30')
    expect(embedUrl(ID)).not.toContain('autoplay')
    const ap = new URL(embedUrl(ID, 30, true))
    expect(ap.origin + ap.pathname).toBe(`https://www.youtube-nocookie.com/embed/${ID}`)
    expect(ap.searchParams.get('autoplay')).toBe('1')
    expect(ap.searchParams.get('playsinline')).toBe('1')
    expect(ap.searchParams.get('rel')).toBe('0')
    expect(ap.searchParams.get('start')).toBe('30')
    expect(watchUrl(ID, 90)).toBe(`https://www.youtube.com/watch?v=${ID}&t=90s`)
    expect(formatDuration(83)).toBe('1:23')
    expect(formatDuration(3725)).toBe('1:02:05')
    expect(formatDuration(null)).toBeNull()
  })
})

describe('parseVideosFile', () => {
  it('is lenient and filters bad entries', () => {
    const f = parseVideosFile({
      version: 1,
      works: {
        a: [
          { youtubeId: ID, title: 'T', channel: 'C', durationSec: 10, kind: 'longplay', complete: true, version: 'arcade', verified: true, embeddable: false, condition: 'cropped' },
          { youtubeId: ID, title: 'dup' }, { youtubeId: 'bad' }, { youtubeId: 'abc_DEF-123', durationSec: null },
        ],
        b: [], c: 'nope',
      },
    })
    expect(Object.keys(f.works)).toEqual(['a'])
    expect(f.works.a).toHaveLength(2)
    expect(f.works.a[0]).toMatchObject({ complete: true, embeddable: false, condition: 'cropped', kind: 'longplay' })
    expect(f.works.a[1]).toMatchObject({ durationSec: null, embeddable: null, kind: 'playthrough', version: 'other' })
    expect(parseVideosFile(null).works).toEqual({})
    expect(parseVideosFile('x').works).toEqual({})
  })
})

function memoryStorage(initial?: string) {
  const m = new Map<string, string>()
  if (initial !== undefined) m.set(USER_VIDEOS_KEY, initial)
  return { getItem: (k: string) => m.get(k) ?? null, setItem: (k: string, v: string) => { m.set(k, v) } }
}

describe('user video storage', () => {
  it('adds, dedupes, removes and reorders per game', () => {
    const st = memoryStorage()
    const ids = ['aaaaaaaaaaa', 'bbbbbbbbbbb', 'ccccccccccc']
    for (const id of ids) addUserVideo(st, 'g1', { id }, undefined, 1)
    addUserVideo(st, 'g2', { id: ids[0] }, 'Other game', 1)
    addUserVideo(st, 'g1', { id: ids[0], start: 30 }, 'Updated', 2)
    let g1 = getUserVideos(st, 'g1')
    expect(g1.map((v) => v.youtubeId)).toEqual(ids)
    expect(g1[0]).toMatchObject({ start: 30, title: 'Updated' })
    expect(getUserVideos(st, 'g2')).toHaveLength(1)

    moveUserVideo(st, 'g1', ids[0], 1)
    expect(getUserVideos(st, 'g1').map((v) => v.youtubeId)).toEqual([ids[1], ids[0], ids[2]])
    moveUserVideo(st, 'g1', ids[2], -9)
    expect(getUserVideos(st, 'g1').map((v) => v.youtubeId)).toEqual([ids[2], ids[1], ids[0]])

    removeUserVideo(st, 'g1', ids[1])
    g1 = getUserVideos(st, 'g1')
    expect(g1.map((v) => v.youtubeId)).toEqual([ids[2], ids[0]])
  })
  it('survives corrupt storage and a missing storage', () => {
    expect(getUserVideos(memoryStorage('{ nope'), 'g')).toEqual([])
    expect(getUserVideos(memoryStorage('[1,2]'), 'g')).toEqual([])
    expect(getUserVideos(null, 'g')).toEqual([])
    expect(addUserVideo(null, 'g', { id: ID })).toHaveLength(1)
  })
})
