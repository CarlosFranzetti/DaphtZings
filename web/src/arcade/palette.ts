import { hash, rng } from '../lib/art'

export interface Scheme { a: string; b: string; c: string; d: string } // body, accent, bezel hi, bezel lo

export function hsl(h: number, s: number, l: number): string {
  h = ((h % 360) + 360) % 360
  const k = (n: number) => (n + h / 30) % 12
  const a = s * Math.min(l, 1 - l)
  const f = (n: number) => l - a * Math.max(-1, Math.min(k(n) - 3, Math.min(9 - k(n), 1)))
  const x = (v: number) => Math.round(v * 255).toString(16).padStart(2, '0')
  return `#${x(f(0))}${x(f(8))}${x(f(4))}`
}

export function hexMix(a: string, b: string, t: number): string {
  const pa = parseInt(a.slice(1), 16), pb = parseInt(b.slice(1), 16)
  const ch = (sh: number) => Math.round(((pa >> sh) & 255) * (1 - t) + ((pb >> sh) & 255) * t)
  return `#${((1 << 24) | (ch(16) << 16) | (ch(8) << 8) | ch(0)).toString(16).slice(1)}`
}

/** Seeded two-colour scheme per game. The index spreads hues (golden ratio) so neighbours differ. */
export function schemeOf(id: string, index = 0): Scheme {
  const r = rng(hash(id + '#scheme'))
  const h1 = (((index * 0.61803398875 + (hash(id) % 997) / 9970) % 1) * 360)
  const h2 = h1 + [150, 180, 210, 35, -35, 120][Math.floor(r() * 6)]
  const dark = r() < 0.7
  return {
    a: hsl(h1, 0.35 + r() * 0.4, dark ? 0.12 + r() * 0.09 : 0.34 + r() * 0.14),
    b: hsl(h2, 0.8 + r() * 0.2, 0.55 + r() * 0.1),
    c: hsl(h1, 0.65 + r() * 0.25, 0.4 + r() * 0.12),
    d: hsl(h2, 0.6 + r() * 0.3, 0.24 + r() * 0.12),
  }
}
