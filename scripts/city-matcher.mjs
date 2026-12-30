import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';

export function normalizeText(value) {
  return String(value || '')
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .toLowerCase()
    .trim();
}

export function loadCities(citiesPath = resolve(process.cwd(), 'public', 'data', 'cities.json')) {
  const raw = readFileSync(citiesPath, 'utf8');
  const parsed = JSON.parse(raw);
  return Array.isArray(parsed?.cities) ? parsed.cities : [];
}

function escapeRegExp(str) {
  return str.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
}

/**
 * Finds the first matching city in `text` by comparing both city `id` (e.g. `sao-paulo`)
 * and normalized city `name` (e.g. `São Paulo` or `Sao Paulo`) on word boundaries.
 */
export function findCityInText(text, cities) {
  const normalized = normalizeText(text);
  if (!normalized) return null;

  // Prefer longest city names/ids first so compound names match before shorter substrings
  const sorted = [...cities].sort((a, b) => b.name.length - a.name.length);

  for (const city of sorted) {
    const normName = normalizeText(city.name);
    const normId = normalizeText(city.id);

    const namePattern = new RegExp(`(^|[^a-z0-9])${escapeRegExp(normName)}([^a-z0-9]|$)`);
    const idPattern = new RegExp(`(^|[^a-z0-9])${escapeRegExp(normId)}([^a-z0-9]|$)`);

    if (namePattern.test(normalized) || idPattern.test(normalized)) {
      return city;
    }
  }

  return null;
}
