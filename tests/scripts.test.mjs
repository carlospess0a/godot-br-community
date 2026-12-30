import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import assert from 'node:assert/strict';
import test from 'node:test';
import { findCityInText, loadCities } from '../scripts/city-matcher.mjs';
import {
  extractGithubHandle,
  mergeContributors,
  parseGitLogLines,
} from '../scripts/sync-contributors.mjs';

test('data/cities.json tem pelo menos 27 capitais válidas', () => {
  const cities = loadCities(resolve(process.cwd(), 'data/cities.json'));
  assert.ok(cities.length >= 27);
  assert.ok(cities.some((c) => c.id === 'recife'));
});

test('validação de cidade no título do PR aceita acento, sem acento e id', () => {
  const cities = loadCities(resolve(process.cwd(), 'data/cities.json'));
  assert.equal(findCityInText('[Recife] feat: adiciona sprite', cities)?.id, 'recife');
  assert.equal(findCityInText('feat(Sao Paulo): ajusta HUD', cities)?.id, 'sao-paulo');
  assert.equal(findCityInText('fix: corrige zoom em Florianópolis', cities)?.id, 'florianopolis');
  assert.equal(findCityInText('feat: melhora performance geral', cities), null);
  assert.equal(findCityInText('fix: corrige bug internatal no mapa', cities), null);
});

test('sincronização preenche cityId via commit/PR e ignora merges de chore/sync-contributors', () => {
  const cities = loadCities(resolve(process.cwd(), 'data/cities.json'));
  const existing = JSON.parse(
    readFileSync(resolve(process.cwd(), 'data/contributors.json'), 'utf8')
  );

  const fakeLog = [
    'abc1234\x1f2026-12-29T23:00:00-03:00\x1fMaria Silva\x1f12345+mariadev@users.noreply.github.com\x1ffeat(Salvador): add landmark\x1f\x1e',
    'f625d4d\x1f2026-12-29T23:37:59-03:00\x1fCarlos\x1fpessoacarlos98@gmail.com\x1fMerge pull request #1 from carlospess0a/chore/sync-contributors\x1f\x1e',
    '9999999\x1f2026-12-29T21:00:00-03:00\x1fgithub-actions[bot]\x1f41898282+github-actions[bot]@users.noreply.github.com\x1fchore: sync [skip ci]\x1f\x1e',
  ].join('');

  const authors = parseGitLogLines(fakeLog, cities);
  assert.equal(authors.length, 1);

  const updated = mergeContributors(existing, authors, '2026-12-29T23:30:00Z');
  const carlos = updated.contributors.find((c) => c.id === 'carlospess0a');
  const maria = updated.contributors.find((c) => c.github === 'mariadev');

  assert.equal(carlos?.cityId, 'recife');
  assert.equal(maria?.cityId, 'salvador');
  assert.equal(extractGithubHandle('12345+mariadev@users.noreply.github.com'), 'mariadev');
  assert.equal(extractGithubHandle('pessoacarlos98@gmail.com'), undefined);
});
