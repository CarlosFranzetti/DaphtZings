import type { Category } from './types'

export interface CategoryInfo { id: Category; label: string; color: string }

export const CATEGORIES: CategoryInfo[] = [
  { id: 'arcade-original', label: 'Arcade original', color: '#f5a524' },
  { id: 'singe-port', label: 'Singe port', color: '#22d3ee' },
  { id: 'lightgun', label: 'Lightgun', color: '#f43f5e' },
  { id: 'remaster', label: 'Remaster', color: '#eab308' },
  { id: 'fan-made', label: 'Fan-made', color: '#d946ef' },
  { id: 'homebrew', label: 'Homebrew', color: '#22c55e' },
  { id: 'history-only', label: 'History only', color: '#71717a' },
]

export const CATEGORY_BY_ID = Object.fromEntries(CATEGORIES.map((c) => [c.id, c])) as Record<Category, CategoryInfo>

export const categoryColor = (c: Category): string => CATEGORY_BY_ID[c]?.color ?? '#71717a'
export const categoryLabel = (c: Category): string => CATEGORY_BY_ID[c]?.label ?? c
