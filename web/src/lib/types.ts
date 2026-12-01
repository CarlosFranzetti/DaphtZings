export type Engine = 'daphne' | 'singe' | 'singe2' | 'none'
export type Category =
  | 'arcade-original'
  | 'singe-port'
  | 'lightgun'
  | 'remaster'
  | 'fan-made'
  | 'homebrew'
  | 'history-only'

export interface GameLink { label: string; url: string }

export interface Launch {
  gameType: string
  alternateTypes: string[]
  rom: string | null
  vldpFolder: string | null
  framefile: string | null
  zlua: string | null
  script?: string | null
  usealt: string | null
  extraArgs: string[]
}

export interface Game {
  id: string
  workId: string
  title: string
  sortTitle: string
  engine: Engine
  category: Category
  year: number | null
  maker: string | null
  summary: string
  origin: string | null
  launch: Launch | null
  media: { dir: string | null; files: string[] }
  scriptPackage: string | null
  controls: 'joystick' | 'lightgun' | 'keyboard'
  players: number
  bezel: string | null
  mameSet: string | null
  historyFile: string
  links: GameLink[]
  tags: string[]
  status: string | null
  overview?: string | null
  launchbox?: {
    launchboxId: number | null
    developer: string | null
    publisher: string | null
    genres: string[]
    maxPlayers: number | null
    releaseDate: string | null
  } | null
}

export interface Catalog {
  schemaVersion: number
  generated: string
  hypseusVersion: string
  games: Game[]
}

export interface HistoryMeta {
  workId?: string
  title?: string
  maker?: string
  year?: string
  platform?: string
  confidence?: string
  sources: GameLink[]
  [key: string]: unknown
}
