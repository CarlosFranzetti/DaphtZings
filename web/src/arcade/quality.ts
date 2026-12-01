/** Arcade quality presets (stored in localStorage). Shadows = the soft contact-shadow decals under cabinets and patrons. */
export type QualityId = 'low' | 'medium' | 'high'
export interface QualitySpec { label: string; dpr: number; patrons: number; particles: number; shadows: boolean }
export const QUALITY: Record<QualityId, QualitySpec> = {
  low: { label: 'Low', dpr: 1, patrons: 3, particles: 0.4, shadows: false },
  medium: { label: 'Medium', dpr: 1.25, patrons: 5, particles: 0.75, shadows: true },
  high: { label: 'High', dpr: 1.75, patrons: 6, particles: 1, shadows: true },
}
export const QUALITY_IDS: QualityId[] = ['low', 'medium', 'high']
export const QUALITY_KEY = 'lasercade.quality.v1'

export const parseQuality = (raw: string | null | undefined): QualityId | null => (raw === 'low' || raw === 'medium' || raw === 'high' ? raw : null)
/** Saved choice, else Low on phones / narrow windows and High elsewhere (adaptive resolution still backs off when the frame rate dips). */
export function initialQuality(saved: string | null | undefined, smallDevice: boolean): QualityId {
  return parseQuality(saved) ?? (smallDevice ? 'low' : 'high')
}
/** Smoke + dust points drawn for a particle factor (always at least a little haze). */
export const particleCount = (total: number, factor: number) => Math.min(total, Math.max(8, Math.round(total * factor)))
