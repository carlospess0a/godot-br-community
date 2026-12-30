import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { describe, expect, it } from 'vitest';
import { lonLatToGrid, pointInPolygon } from '../src/map/brazilGeo';
import { generateBrazilMapGrid } from '../src/map/brazilMapData';
import type { CitiesFile, Contributor, ContributorsFile } from '../src/types';
import {
  extractGithubHandle,
  mergeContributors,
  parseGitLogLines,
} from '../scripts/sync-contributors.mjs';

describe('Mapa do Brasil em Pixel Art', () => {
  it('gera grade 160x160 com biomas brasileiros válidos', () => {
    const grid = generateBrazilMapGrid();
    expect(grid.cols).toBe(160);
    expect(grid.rows).toBe(160);
    expect(grid.tiles.length).toBe(160 * 160);

    const landCount = grid.tiles.filter(
      (t) => t !== 'deep_ocean' && t !== 'shallow_ocean'
    ).length;
    expect(landCount).toBeGreaterThan(4000);
  });

  it('posiciona todas as cidades de cities.json dentro do território do Brasil', () => {
    const raw = readFileSync(resolve(process.cwd(), 'public/data/cities.json'), 'utf8');
    const data = JSON.parse(raw) as CitiesFile;
    const grid = generateBrazilMapGrid();

    expect(data.cities.length).toBeGreaterThanOrEqual(27);

    for (const city of data.cities) {
      expect(
        pointInPolygon(city.lon, city.lat),
        `${city.name} (${city.state}) deveria estar dentro do polígono do Brasil`
      ).toBe(true);

      const { gx, gy } = lonLatToGrid(city.lon, city.lat, grid.cols, grid.rows);
      expect(gx).toBeGreaterThan(0);
      expect(gx).toBeLessThan(grid.cols);
      expect(gy).toBeGreaterThan(0);
      expect(gy).toBeLessThan(grid.rows);
    }
  });
});

describe('Sincronização de contribuidores', () => {
  it('mantém cityId e aparência existentes e cria novos personagens a partir de commits', () => {
    const raw = readFileSync(
      resolve(process.cwd(), 'public/data/contributors.json'),
      'utf8'
    );
    const existing = JSON.parse(raw) as ContributorsFile;

    const fakeLog = [
      'abc1234\t2026-12-29T23:00:00-03:00\tMaria Silva\t12345+mariadev@users.noreply.github.com\tfeat: add Recife landmark',
      'def5678\t2026-12-29T22:00:00-03:00\tCarlos Pessoa\tcarlospess0a@users.noreply.github.com\tchore: init repo',
      '9999999\t2026-12-29T21:00:00-03:00\tgithub-actions[bot]\t41898282+github-actions[bot]@users.noreply.github.com\tchore: sync [skip ci]',
    ].join('\n');

    const authors = parseGitLogLines(fakeLog);
    expect(authors).toHaveLength(2);

    const updated = mergeContributors(existing, authors, '2026-12-29T23:30:00Z');
    const carlos = updated.contributors.find((c: Contributor) => c.id === 'carlospess0a');
    const maria = updated.contributors.find((c: Contributor) => c.github === 'mariadev');

    expect(carlos?.role).toBe('Criador & Mantenedor');
    expect(carlos?.appearance.hat).toBe('crown');
    expect(maria).toBeDefined();
    expect(maria?.cityId).toBeNull();
    expect(maria?.commits).toBe(1);
    expect(extractGithubHandle('12345+mariadev@users.noreply.github.com')).toBe('mariadev');
  });
});
