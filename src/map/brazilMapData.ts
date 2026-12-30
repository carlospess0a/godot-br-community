import type { BiomeType, City, Contributor, MapGrid } from '../types';
import { gridToLonLat, lonLatToGrid, pointInPolygon } from './brazilGeo';

export const MAP_COLS = 160;
export const MAP_ROWS = 160;
export const TILE_SIZE = 8;

function hash2D(x: number, y: number): number {
  const n = Math.sin(x * 127.1 + y * 311.7) * 43758.5453123;
  return n - Math.floor(n);
}

export function generateBrazilMapGrid(
  cols = MAP_COLS,
  rows = MAP_ROWS,
  tileSize = TILE_SIZE
): MapGrid {
  const landMask = new Uint8Array(cols * rows);
  const tiles: BiomeType[] = new Array(cols * rows);
  const elevation = new Uint8Array(cols * rows);

  for (let y = 0; y < rows; y++) {
    for (let x = 0; x < cols; x++) {
      const { lon, lat } = gridToLonLat(x + 0.5, y + 0.5, cols, rows);
      if (pointInPolygon(lon, lat)) {
        landMask[y * cols + x] = 1;
      }
    }
  }

  for (let y = 0; y < rows; y++) {
    for (let x = 0; x < cols; x++) {
      const idx = y * cols + x;
      const noise = hash2D(x, y);

      if (landMask[idx] === 1) {
        tiles[idx] = 'forest';
        elevation[idx] = noise > 0.65 ? 3 : 2;
      } else {
        const nearShore = checkNeighborLand(landMask, x, y, cols, rows, 3);
        tiles[idx] = nearShore ? 'shallow_ocean' : 'deep_ocean';
        elevation[idx] = 0;
      }
    }
  }

  return { cols, rows, tileSize, tiles, elevation };
}

export interface ClearingStats {
  totalLandTiles: number;
  clearedTiles: number;
  clearedPercent: number;
}

/**
 * Applies organic clearings ("desmatamento") around every city that has
 * at least one contributor. Areas without players stay 100% green forest.
 */
export function applyPlayerClearings(
  grid: MapGrid,
  cities: City[],
  contributors: Contributor[]
): ClearingStats {
  const cityById = new Map(cities.map((c) => [c.id, c]));
  const cityStats = new Map<string, { count: number; commits: number }>();

  for (const contributor of contributors) {
    if (!contributor.cityId || !cityById.has(contributor.cityId)) continue;
    const prev = cityStats.get(contributor.cityId) ?? { count: 0, commits: 0 };
    prev.count += 1;
    prev.commits += contributor.commits || 1;
    cityStats.set(contributor.cityId, prev);
  }

  const clearings: Array<{ gx: number; gy: number; radius: number }> = [];
  for (const [cityId, stats] of cityStats.entries()) {
    const city = cityById.get(cityId)!;
    const { gx, gy } = lonLatToGrid(city.lon, city.lat, grid.cols, grid.rows);
    const radius =
      4.4 +
      Math.min(5.5, (stats.count - 1) * 1.1 + Math.log2(1 + stats.commits) * 0.65);
    clearings.push({ gx, gy, radius });
  }

  let totalLandTiles = 0;
  let clearedTiles = 0;

  for (let y = 0; y < grid.rows; y++) {
    for (let x = 0; x < grid.cols; x++) {
      const idx = y * grid.cols + x;
      const tile = grid.tiles[idx];
      if (tile === 'deep_ocean' || tile === 'shallow_ocean') continue;

      totalLandTiles += 1;
      let nextTile: BiomeType = 'forest';

      for (const c of clearings) {
        const wobble = (hash2D(x * 0.7, y * 0.7) - 0.5) * 1.1;
        const dist = Math.hypot(x + 0.5 - c.gx, y + 0.5 - c.gy) + wobble;

        if (dist < c.radius - 1.15) {
          nextTile = 'cleared';
          break;
        }
        if (dist < c.radius + 0.25) {
          nextTile = 'cleared_edge';
        }
      }

      grid.tiles[idx] = nextTile;
      if (nextTile === 'cleared' || nextTile === 'cleared_edge') {
        clearedTiles += 1;
      }
    }
  }

  const clearedPercent =
    totalLandTiles > 0 ? (clearedTiles / totalLandTiles) * 100 : 0;

  return { totalLandTiles, clearedTiles, clearedPercent };
}

function checkNeighborLand(
  mask: Uint8Array,
  x: number,
  y: number,
  cols: number,
  rows: number,
  radius: number
): boolean {
  for (let dy = -radius; dy <= radius; dy++) {
    for (let dx = -radius; dx <= radius; dx++) {
      if (dx * dx + dy * dy > radius * radius + 1) continue;
      const nx = x + dx;
      const ny = y + dy;
      if (nx >= 0 && ny >= 0 && nx < cols && ny < rows) {
        if (mask[ny * cols + nx] === 1) return true;
      }
    }
  }
  return false;
}
