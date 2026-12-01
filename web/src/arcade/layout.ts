/** Per-game cell layout inside the shared art atlas (reference pixels for a 160x288 cell). */
export const CW = 160
export const CH = 288
export type Px = [number, number, number, number] // x0,y0,x1,y1 (pixels, y down)
export const REGIONS = {
  marquee: [0, 0, 160, 67] as Px,
  bezel: [0, 67, 160, 187] as Px,
  panel: [0, 187, 160, 237] as Px,
  door: [0, 237, 40, 288] as Px,
  side: [40, 237, 160, 288] as Px,
}
export type Rect = [number, number, number, number] // cell fractions u0,v0,u1,v1 (v down)
const frac = (p: Px): Rect => [p[0] / CW, p[1] / CH, p[2] / CW, p[3] / CH]
export const RECT = {
  marquee: frac(REGIONS.marquee), bezel: frac(REGIONS.bezel), panel: frac(REGIONS.panel), door: frac(REGIONS.door), side: frac(REGIONS.side),
}

/** Screen window inside the bezel art, as fractions of the bezel region. */
export function bezelWindow(aspect: number) {
  const sh = 0.74
  const sw = Math.min((sh * 4) / 3, aspect * 0.8)
  return { fx: (aspect - sw) / 2 / aspect, fy: 0.13, fw: sw / aspect, fh: sh }
}
