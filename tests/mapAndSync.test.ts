import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { describe, expect, it } from 'vitest';
import { lonLatToGrid, pointInPolygon } from '../src/map/brazilGeo';
import { applyPlayerClearings, generateBrazilMapGrid } from '../src/map/brazilMapData';
import { DioramaCamera } from '../src/engine/camera';
import { getPinchMetrics } from '../src/engine/touch';
import {
  extractGithubLoginFromUser,
  matchContributorForGithubLogin,
} from '../src/lib/supabase';
import type { CitiesFile, Contributor, ContributorsFile } from '../src/types';
import { sortContributorsByCommits } from '../src/ui/ranking';
import { findCityInText, loadCities } from '../scripts/city-matcher.mjs';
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

describe('Validação de cidade no título do PR', () => {
  const cities = loadCities(resolve(process.cwd(), 'public/data/cities.json'));

  it('reconhece cidades com ou sem acento e por id', () => {
    expect(findCityInText('[Recife] feat: adiciona sprite', cities)?.id).toBe('recife');
    expect(findCityInText('feat(Sao Paulo): ajusta HUD', cities)?.id).toBe('sao-paulo');
    expect(findCityInText('fix: corrige zoom em Florianópolis', cities)?.id).toBe('florianopolis');
    expect(findCityInText('docs(belo-horizonte): atualiza readme', cities)?.id).toBe(
      'belo-horizonte'
    );
  });

  it('rejeita títulos sem cidade válida ou apenas substring parcial', () => {
    expect(findCityInText('feat: melhora performance geral', cities)).toBeNull();
    expect(findCityInText('fix: corrige bug internatal no mapa', cities)).toBeNull();
  });
});

describe('Sincronização de contribuidores', () => {
  const cities = loadCities(resolve(process.cwd(), 'public/data/cities.json'));

  it('mantém cityId existente e preenche automaticamente para novos commits com cidade', () => {
    const raw = readFileSync(
      resolve(process.cwd(), 'public/data/contributors.json'),
      'utf8'
    );
    const existing = JSON.parse(raw) as ContributorsFile;

    const fakeLog = [
      'abc1234\x1f2026-12-29T23:00:00-03:00\x1fMaria Silva\x1f12345+mariadev@users.noreply.github.com\x1ffeat(Salvador): add landmark\x1f\x1e',
      'def5678\x1f2026-12-29T22:00:00-03:00\x1fCarlos Pessoa\x1fcarlospess0a@users.noreply.github.com\x1fchore: init repo\x1f\x1e',
      '9999999\x1f2026-12-29T21:00:00-03:00\x1fgithub-actions[bot]\x1f41898282+github-actions[bot]@users.noreply.github.com\x1fchore: sync [skip ci]\x1f\x1e',
    ].join('');

    const authors = parseGitLogLines(fakeLog, cities);
    expect(authors).toHaveLength(2);

    const updated = mergeContributors(existing, authors, '2026-12-29T23:30:00Z');
    const carlos = updated.contributors.find((c: Contributor) => c.id === 'carlospess0a');
    const maria = updated.contributors.find((c: Contributor) => c.github === 'mariadev');

    expect(carlos?.role).toBe('Criador & Mantenedor');
    expect(carlos?.cityId).toBe('recife');
    expect(carlos?.appearance.hat).toBe('crown');
    expect(maria).toBeDefined();
    expect(maria?.cityId).toBe('salvador');
    expect(maria?.commits).toBe(1);
    expect(extractGithubHandle('12345+mariadev@users.noreply.github.com')).toBe('mariadev');
  });

  it('preenche cityId a partir do PR_TITLE quando o commit individual não cita a cidade', () => {
    const existing: ContributorsFile = {
      updatedAt: '2026-12-29T00:00:00Z',
      repository: 'carlospess0a/godot-br-community',
      contributors: [],
    };
    const fakeLog =
      'abc1234\x1f2026-12-29T23:00:00-03:00\x1fjoaodev\x1f77+joaodev@users.noreply.github.com\x1ffix: typo\x1f\x1e';
    const authors = parseGitLogLines(fakeLog, cities);

    const updated = mergeContributors(existing, authors, '2026-12-29T23:30:00Z', {
      cityId: 'manaus',
      authorLogin: 'joaodev',
    });
    expect(updated.contributors[0]?.cityId).toBe('manaus');
  });

  it('ignora merges de chore/sync-contributors e não infere handle github pelo nome', () => {
    const fakeLog = [
      'f625d4d\x1f2026-12-29T23:37:59-03:00\x1fCarlos\x1fpessoacarlos98@gmail.com\x1fMerge pull request #1 from carlospess0a/chore/sync-contributors\x1f\x1e',
      'abc1234\x1f2026-12-29T23:00:00-03:00\x1fMaria\x1fmaria@example.com\x1ffeat(Recife): ajuste\x1f\x1e',
    ].join('');

    const authors = parseGitLogLines(fakeLog, cities);
    expect(authors).toHaveLength(1);
    expect(authors[0]?.name).toBe('Maria');
    expect(authors[0]?.github).toBeUndefined();
    expect(extractGithubHandle('pessoacarlos98@gmail.com')).toBeUndefined();
  });
});

describe('Ranking de commits', () => {
  it('ordena contribuidores por commits decrescentes e desempata alfabeticamente', () => {
    const baseAppearance = {
      skin: '#f1c27d',
      hair: '#2b1d14',
      shirt: '#16a34a',
      pants: '#1e3a8a',
      accent: '#facc15',
      hat: 'none' as const,
    };
    const list: Contributor[] = [
      { id: 'b', name: 'Bruno', cityId: 'recife', role: 'Dev', bio: '', commits: 3, appearance: baseAppearance },
      { id: 'c', name: 'Carlos', cityId: 'recife', role: 'Dev', bio: '', commits: 10, appearance: baseAppearance },
      { id: 'a', name: 'Ana', cityId: 'manaus', role: 'Dev', bio: '', commits: 3, appearance: baseAppearance },
    ];

    const ranked = sortContributorsByCommits(list);
    expect(ranked.map((c) => c.id)).toEqual(['c', 'a', 'b']);
  });
});

describe('Movimento dinâmico da câmera', () => {
  it('interpola suavemente até a cidade alvo e para ao concluir', () => {
    const cam = new DioramaCamera(1280, 1280);
    cam.fitToViewport(1000, 800);
    const startX = cam.x;

    cam.flyToWorldPoint(900, 320, 2.5, 0.5);
    expect(cam.isFlying).toBe(true);

    cam.update(0.25);
    expect(cam.x).toBeGreaterThan(startX);
    expect(cam.x).toBeLessThan(900);
    expect(cam.isFlying).toBe(true);

    cam.update(0.3);
    expect(cam.x).toBeCloseTo(900, 3);
    expect(cam.y).toBeCloseTo(320, 3);
    expect(cam.zoom).toBeCloseTo(2.5, 3);
    expect(cam.isFlying).toBe(false);
  });

  it('cancela voo automático quando o usuário arrasta manualmente', () => {
    const cam = new DioramaCamera(1280, 1280);
    cam.flyToWorldPoint(900, 320, 2.5, 0.5);
    expect(cam.isFlying).toBe(true);

    cam.panByScreenDelta(20, 10);
    expect(cam.isFlying).toBe(false);
  });
});

describe('Mapa todo verde e desmatamento por jogador', () => {
  it('inicia 100% verde sem jogadores e abre clareira apenas ao redor da cidade ocupada', () => {
    const rawCities = readFileSync(resolve(process.cwd(), 'public/data/cities.json'), 'utf8');
    const { cities } = JSON.parse(rawCities) as CitiesFile;

    const grid = generateBrazilMapGrid();
    const emptyStats = applyPlayerClearings(grid, cities, []);
    expect(emptyStats.clearedTiles).toBe(0);

    const carlosOnly: Contributor[] = [
      {
        id: 'carlospess0a',
        name: 'Carlos Pessoa',
        cityId: 'recife',
        role: 'Criador',
        bio: '',
        commits: 1,
        appearance: {
          skin: '#f1c27d',
          hair: '#2b1d14',
          shirt: '#16a34a',
          pants: '#1e3a8a',
          accent: '#facc15',
          hat: 'crown',
        },
      },
    ];

    const onePlayerStats = applyPlayerClearings(grid, cities, carlosOnly);
    expect(onePlayerStats.clearedTiles).toBeGreaterThan(20);
    expect(onePlayerStats.clearedTiles).toBeLessThan(200);

    const recife = cities.find((c) => c.id === 'recife')!;
    const manaus = cities.find((c) => c.id === 'manaus')!;
    const recifePos = lonLatToGrid(recife.lon, recife.lat, grid.cols, grid.rows);
    const manausPos = lonLatToGrid(manaus.lon, manaus.lat, grid.cols, grid.rows);

    const recifeTile = grid.tiles[Math.floor(recifePos.gy) * grid.cols + Math.floor(recifePos.gx)];
    const manausTile = grid.tiles[Math.floor(manausPos.gy) * grid.cols + Math.floor(manausPos.gx)];

    expect(recifeTile).toBe('cleared');
    expect(manausTile).toBe('forest');
  });
});

describe('Suporte multi-touch mobile', () => {
  it('calcula centro e distância de pinça entre dois dedos', () => {
    const metrics = getPinchMetrics({ x: 100, y: 200 }, { x: 200, y: 200 });
    expect(metrics.centerX).toBe(150);
    expect(metrics.centerY).toBe(200);
    expect(metrics.distance).toBe(100);
  });
});

describe('Autenticação GitHub via Supabase', () => {
  it('extrai login do GitHub e vincula com personagem da main', () => {
    const login = extractGithubLoginFromUser({
      identities: [
        {
          id: '1',
          user_id: 'u1',
          identity_id: 'i1',
          provider: 'github',
          identity_data: { user_name: 'CarlosPess0a' },
        },
      ],
      user_metadata: {},
    });

    expect(login).toBe('CarlosPess0a');

    const raw = readFileSync(resolve(process.cwd(), 'public/data/contributors.json'), 'utf8');
    const data = JSON.parse(raw) as ContributorsFile;
    const matched = matchContributorForGithubLogin(login, data.contributors);
    expect(matched?.id).toBe('carlospess0a');
    expect(matchContributorForGithubLogin('semcommit', data.contributors)).toBeNull();
  });
});
