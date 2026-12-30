import type { ContributorAppearance, ContributorsFile } from '../src/types';
import type { CityMatcherRecord } from './city-matcher.d.mts';

export interface ParsedGitAuthor {
  key: string;
  name: string;
  github?: string;
  cityId?: string | null;
  commits: number;
  lastCommitHash: string;
  lastCommitDate: string;
  lastCommitMessage: string;
}

export interface PrHint {
  cityId: string;
  authorLogin: string;
}

export function slugify(value: string): string;
export function extractGithubHandle(email?: string): string | undefined;
export function generateAppearanceFromSeed(seedText: string): ContributorAppearance;
export function isBotAuthor(name: string, email: string): boolean;
export function isSyncAutomationCommit(subject: string): boolean;
export function parseGitLogLines(
  rawOutput: string,
  cities?: CityMatcherRecord[]
): ParsedGitAuthor[];
export function mergeContributors(
  existingFile: ContributorsFile,
  gitAuthors: ParsedGitAuthor[],
  nowIso?: string,
  prHint?: PrHint | null
): ContributorsFile;
