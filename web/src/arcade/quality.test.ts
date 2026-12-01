import { describe, expect, it } from 'vitest'
import { QUALITY, QUALITY_IDS, initialQuality, parseQuality, particleCount } from './quality'

describe('quality presets', () => {
  it('get strictly heavier from low to high', () => {
    const [l, m, h] = QUALITY_IDS.map((id) => QUALITY[id])
    expect(l.dpr).toBeLessThan(m.dpr); expect(m.dpr).toBeLessThan(h.dpr)
    expect(l.patrons).toBeLessThan(m.patrons); expect(m.patrons).toBeLessThanOrEqual(h.patrons)
    expect(l.particles).toBeLessThan(m.particles); expect(m.particles).toBeLessThanOrEqual(h.particles)
    expect(l.shadows).toBe(false); expect(h.shadows).toBe(true)
  })
  it('parses saved values and picks a default for the device', () => {
    expect(parseQuality('medium')).toBe('medium'); expect(parseQuality('ultra')).toBeNull(); expect(parseQuality(null)).toBeNull()
    expect(initialQuality(null, true)).toBe('low'); expect(initialQuality(null, false)).toBe('high')
    expect(initialQuality('medium', true)).toBe('medium'); expect(initialQuality('bogus', false)).toBe('high')
  })
  it('scales particle counts within bounds', () => {
    expect(particleCount(194, 1)).toBe(194); expect(particleCount(194, 0.4)).toBe(78); expect(particleCount(194, 0)).toBe(8); expect(particleCount(5, 1)).toBe(5)
  })
})
