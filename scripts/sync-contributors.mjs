import { execFileSync } from 'node:child_process';
import { readFileSync, writeFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const SKINS = ['#f9d5b5', '#f1c27d', '#e0ac69', '#c68642', '#8d5524'];
const HAIRS = ['#1f1612', '#2b1d14', '#4a3728', '#9a3412', '#d97706', '#0f172a'];
const SHIRTS = ['#16a34a', '#2563eb', '#dc2626', '#9333ea', '#0891b2', '#ea580c', '#db2777'];
const PANTS = ['#1e3a8a', '#1f2937', '#3f6212', '#475569', '#312e81'];
const ACCENTS = ['#facc15', '#38bdf8', '#f472b6', '#a3e635', '#fb923c', '#f8fafc'];
const HATS = ['none', 'cap', 'beanie', 'headband', 'straw'];

function hashString(input) {
  let h = 2166136261;
  for (let i = 0; i < input.length; i++) {
    h ^= input.charCodeAt(i);
    h = Math.imul(h, 16777619);
  }
  return h >>> 0;
}

export function slugify(value) {
  return value
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-+|-+$/g, '') || 'dev';
}

export function extractGithubHandle(email, fallbackName) {
  if (!email) return undefined;
  const noreplyMatch = email.match(/^(?:\d+\+)?([a-zA-Z0-9-]+)@users\.noreply\.github\.com$/);
  if (noreplyMatch) return noreplyMatch[1];
  if (fallbackName && /^[a-zA-Z0-9-]+$/.test(fallbackName)) {
    return fallbackName;
  }
  return undefined;
}

export function generateAppearanceFromSeed(seedText) {
  const h = hashString(seedText);
  return {
    skin: SKINS[h % SKINS.length],
    hair: HAIRS[(h >>> 4) % HAIRS.length],
    shirt: SHIRTS[(h >>> 8) % SHIRTS.length],
    pants: PANTS[(h >>> 12) % PANTS.length],
    accent: ACCENTS[(h >>> 16) % ACCENTS.length],
    hat: HATS[(h >>> 20) % HATS.length],
  };
}

export function isBotAuthor(name, email) {
  const combined = `${name} ${email}`.toLowerCase();
  return (
    combined.includes('[bot]') ||
    combined.includes('github-actions') ||
    combined.includes('noreply@anthropic') ||
    combined.includes('dependabot')
  );
}

export function parseGitLogLines(rawOutput) {
  const authors = new Map();
  const lines = rawOutput
    .split(/\r?\n/)
    .map((l) => l.trim())
    .filter(Boolean);

  for (const line of lines) {
    const [hash, date, name, email, ...subjectParts] = line.split('\t');
    const subject = subjectParts.join('\t').trim();
    if (!name || isBotAuthor(name, email ?? '')) continue;

    const handle = extractGithubHandle(email ?? '', name);
    const key = (handle ?? slugify(name)).toLowerCase();
    const existing = authors.get(key);

    if (!existing) {
      authors.set(key, {
        key,
        name: name.trim(),
        github: handle,
        commits: 1,
        lastCommitHash: hash,
        lastCommitDate: date,
        lastCommitMessage: subject,
      });
    } else {
      existing.commits += 1;
      if (!existing.github && handle) existing.github = handle;
    }
  }

  return Array.from(authors.values());
}

export function mergeContributors(existingFile, gitAuthors, nowIso = new Date().toISOString()) {
  const current = Array.isArray(existingFile?.contributors) ? existingFile.contributors : [];
  const merged = current.map((c) => ({ ...c }));

  for (const author of gitAuthors) {
    const idx = merged.findIndex(
      (c) =>
        c.id.toLowerCase() === author.key ||
        (c.github && author.github && c.github.toLowerCase() === author.github.toLowerCase()) ||
        c.name.toLowerCase() === author.name.toLowerCase()
    );

    if (idx >= 0) {
      const target = merged[idx];
      target.commits = Math.max(target.commits || 0, author.commits);
      target.lastCommitHash = author.lastCommitHash;
      target.lastCommitDate = author.lastCommitDate;
      target.lastCommitMessage = author.lastCommitMessage;
      if (!target.github && author.github) target.github = author.github;
    } else {
      merged.push({
        id: author.key,
        name: author.name,
        ...(author.github ? { github: author.github } : {}),
        cityId: null,
        role: 'Contribuidor',
        bio: 'Novo personagem gerado automaticamente a partir de commit na main!',
        commits: author.commits,
        lastCommitHash: author.lastCommitHash,
        lastCommitDate: author.lastCommitDate,
        lastCommitMessage: author.lastCommitMessage,
        appearance: generateAppearanceFromSeed(author.key),
      });
    }
  }

  return {
    updatedAt: nowIso,
    repository: existingFile?.repository ?? 'carlospess0a/godot-br-community',
    contributors: merged,
  };
}

function main() {
  const dataPath = resolve(process.cwd(), 'public', 'data', 'contributors.json');
  const existing = JSON.parse(readFileSync(dataPath, 'utf8'));

  let rawLog = '';
  try {
    rawLog = execFileSync(
      'git',
      ['log', '--format=%H%x09%aI%x09%an%x09%ae%x09%s'],
      { encoding: 'utf8' }
    );
  } catch {
    console.log('Nenhum histórico git encontrado; mantendo contributors.json atual.');
    return;
  }

  const authors = parseGitLogLines(rawLog);
  const updated = mergeContributors(existing, authors);
  writeFileSync(dataPath, `${JSON.stringify(updated, null, 2)}\n`, 'utf8');
  console.log(`Sincronizados ${updated.contributors.length} contribuidores.`);
}

const isEntrypoint = process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url);
if (isEntrypoint) {
  main();
}
