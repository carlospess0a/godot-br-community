import type { ContributorAppearance, ContributorsFile } from '../src/types';

export interface ParsedGitAuthor {
  key: string;
  name: string;
  github?: string;
  commits: number;
  lastCommitHash: string;
  lastCommitDate: string;
  lastCommitMessage: string;
}

export function slugify(value: string): string;
export function extractGithubHandle(email?: string, fallbackName?: string): string | undefined;
export function generateAppearanceFromSeed(seedText: string): ContributorAppearance;
export function isBotAuthor(name: string, email: string): boolean;
export function parseGitLogLines(rawOutput: string): ParsedGitAuthor[];
export function mergeContributors(
  existingFile: ContributorsFile,
  gitAuthors: ParsedGitAuthor[],
  nowIso?: string
): ContributorsFile;
