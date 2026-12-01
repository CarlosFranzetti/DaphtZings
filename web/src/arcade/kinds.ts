import type { Game } from '../lib/types'

/** Cabinet silhouettes. */
export type CabKind = 'classic' | 'deluxe' | 'hologram' | 'bike' | 'cockpit' | 'flight'

export function kindOf(g: Pick<Game, 'id' | 'controls'>): CabKind {
  if (g.id === 'timetraveler') return 'hologram'
  if (g.id === 'star-rider') return 'bike'
  if (g.id === 'firefox') return 'flight'
  if (g.id === 'gpworld') return 'cockpit'
  if (g.controls === 'lightgun') return 'deluxe'
  return 'classic'
}

/** Footprint (x width, z depth incl. control panel) and height, metres. */
export const DIMS: Record<CabKind, { w: number; d: number; h: number }> = {
  classic: { w: 0.68, d: 0.9, h: 1.86 },
  deluxe: { w: 0.92, d: 1.0, h: 2.0 },
  hologram: { w: 1.04, d: 1.04, h: 2.3 },
  bike: { w: 0.8, d: 1.25, h: 1.75 },
  cockpit: { w: 0.95, d: 1.25, h: 1.85 },
  flight: { w: 0.95, d: 1.25, h: 1.85 },
}

export const MQ_ASPECT = 160 / 67
export const DOOR_ASPECT = 40 / 51

/** Physical size (metres) of the bezel and control-panel art quads, so the atlas art is drawn without distortion. */
export const SURF: Record<CabKind, { bezel: { w: number; l: number }; panel: { w: number; l: number } }> = {
  classic: { bezel: { w: 0.6, l: 0.43 }, panel: { w: 0.62, l: 0.25 } },
  deluxe: { bezel: { w: 0.84, l: 0.56 }, panel: { w: 0.86, l: 0.27 } },
  hologram: { bezel: { w: 0.78, l: 0.58 }, panel: { w: 0.4, l: 0.15 } },
  bike: { bezel: { w: 0.66, l: 0.5 }, panel: { w: 0.5, l: 0.2 } },
  cockpit: { bezel: { w: 0.8, l: 0.58 }, panel: { w: 0.7, l: 0.27 } },
  flight: { bezel: { w: 0.8, l: 0.58 }, panel: { w: 0.7, l: 0.27 } },
}

export interface PanelItem { u: number; s: number; t: 'stick' | 'btn' | 'gun'; c?: number }
// u: 0..1 across the panel, s: 0 (front lip) .. 1 (rear edge)
export const PANEL_ITEMS: Record<CabKind, PanelItem[]> = {
  classic: [
    { u: 0.2, s: 0.5, t: 'stick' },
    { u: 0.45, s: 0.3, t: 'btn', c: 0 }, { u: 0.57, s: 0.3, t: 'btn', c: 1 }, { u: 0.69, s: 0.3, t: 'btn', c: 2 }, { u: 0.81, s: 0.3, t: 'btn', c: 3 },
    { u: 0.5, s: 0.68, t: 'btn', c: 1 }, { u: 0.62, s: 0.68, t: 'btn', c: 0 }, { u: 0.74, s: 0.68, t: 'btn', c: 2 },
  ],
  deluxe: [
    { u: 0.1, s: 0.5, t: 'gun' }, { u: 0.9, s: 0.5, t: 'gun' },
    { u: 0.42, s: 0.45, t: 'btn', c: 2 }, { u: 0.58, s: 0.45, t: 'btn', c: 0 },
  ],
  hologram: [{ u: 0.3, s: 0.5, t: 'btn', c: 0 }, { u: 0.5, s: 0.5, t: 'btn', c: 1 }, { u: 0.7, s: 0.5, t: 'btn', c: 2 }],
  bike: [{ u: 0.3, s: 0.5, t: 'btn', c: 0 }, { u: 0.7, s: 0.5, t: 'btn', c: 2 }],
  cockpit: [{ u: 0.18, s: 0.55, t: 'btn', c: 1 }, { u: 0.3, s: 0.55, t: 'btn', c: 0 }, { u: 0.7, s: 0.55, t: 'btn', c: 2 }, { u: 0.82, s: 0.55, t: 'btn', c: 3 }],
  flight: [{ u: 0.2, s: 0.55, t: 'btn', c: 1 }, { u: 0.32, s: 0.55, t: 'btn', c: 0 }, { u: 0.68, s: 0.55, t: 'btn', c: 2 }, { u: 0.8, s: 0.55, t: 'btn', c: 3 }],
}
