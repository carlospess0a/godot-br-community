export type BiomeType =
  | 'deep_ocean'
  | 'shallow_ocean'
  | 'forest'
  | 'cleared_edge'
  | 'cleared'
  | 'coast'
  | 'amazonia'
  | 'caatinga'
  | 'cerrado'
  | 'mata_atlantica'
  | 'pantanal'
  | 'pampa'
  | 'river';

export type RegionName =
  | 'Norte'
  | 'Nordeste'
  | 'Centro-Oeste'
  | 'Sudeste'
  | 'Sul';

export interface City {
  id: string;
  name: string;
  state: string;
  region: RegionName;
  lat: number;
  lon: number;
  isCapital?: boolean;
  description?: string;
}

export type HatStyle = 'none' | 'cap' | 'beanie' | 'headband' | 'straw' | 'crown';

export interface ContributorAppearance {
  skin: string;
  hair: string;
  shirt: string;
  pants: string;
  accent: string;
  hat: HatStyle;
}

export interface Contributor {
  id: string;
  name: string;
  github?: string;
  cityId: string | null;
  role: string;
  bio: string;
  commits: number;
  lastCommitHash?: string;
  lastCommitDate?: string;
  lastCommitMessage?: string;
  appearance: ContributorAppearance;
}

export interface ContributorsFile {
  updatedAt: string;
  repository: string;
  contributors: Contributor[];
}

export interface CitiesFile {
  cities: City[];
}

export interface MapGrid {
  cols: number;
  rows: number;
  tileSize: number;
  tiles: BiomeType[];
  elevation: Uint8Array;
}

export type SelectionTarget =
  | { kind: 'city'; city: City; contributors: Contributor[] }
  | { kind: 'contributor'; contributor: Contributor; city: City | null }
  | null;
