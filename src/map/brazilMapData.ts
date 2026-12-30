import type { BiomeType, MapGrid } from '../types';
import {
  classifyBrazilBiome,
  gridToLonLat,
  lonLatToGrid,
  pointInPolygon,
} from './brazilGeo';

export const MAP_COLS = 160;
export const MAP_ROWS = 160;
export const TILE_SIZE = 8;

const RIVER_PATHS: ReadonlyArray<ReadonlyArray<readonly [number, number]>> = [
  // Rio Amazonas / Solimões
  [
    [-70.0, -4.2],
    [-66.5, -3.3],
    [-62.0, -3.7],
    [-59.8, -3.1],
    [-55.5, -2.3],
    [-52.0, -1.4],
    [-49.5, -0.3],
  ],
  // Rio São Francisco
  [
    [-46.2, -19.8],
    [-44.8, -16.5],
    [-43.5, -13.2],
    [-41.5, -9.6],
    [-38.5, -9.4],
    [-36.5, -10.5],
  ],
  // Rio Paraná / Tietê
  [
    [-46.8, -23.4],
    [-49.5, -22.2],
    [-51.8, -20.8],
    [-53.2, -23.4],
    [-54.5, -25.4],
  ],
];

function hash2D(x: number, y: number): number {
  const n = Math.sin(x * 127.1 + y * 311.7) * 43758.5453123;
  return n - Math.floor(n);
}

function distToSegment(
  px: number,
  py: number,
  ax: number,
  ay: number,
  bx: number,
  by: number
): number {
  const dx = bx - ax;
  const dy = by - ay;
  const lenSq = dx * dx + dy * dy;
  if (lenSq === 0) return Math.hypot(px - ax, py - ay);
  const t = Math.max(0, Math.min(1, ((px - ax) * dx + (py - ay) * dy) / lenSq));
  return Math.hypot(px - (ax + t * dx), py - (ay + t * dy));
}

export function generateBrazilMapGrid(
  cols = MAP_COLS,
  rows = MAP_ROWS,
  tileSize = TILE_SIZE
): MapGrid {
  const landMask = new Uint8Array(cols * rows);
  const tiles: BiomeType[] = new Array(cols * rows);
  const elevation = new Uint8Array(cols * rows);

  // 1. Rasterize land mask
  for (let y = 0; y < rows; y++) {
    for (let x = 0; x < cols; x++) {
      const { lon, lat } = gridToLonLat(x + 0.5, y + 0.5, cols, rows);
      if (pointInPolygon(lon, lat)) {
        landMask[y * cols + x] = 1;
      }
    }
  }

  // 2. Classify land biomes, coastal beaches, shallow/deep ocean
  for (let y = 0; y < rows; y++) {
    for (let x = 0; x < cols; x++) {
      const idx = y * cols + x;
      const noise = hash2D(x, y);

      if (landMask[idx] === 1) {
        const isCoastEdge = checkNeighborOcean(landMask, x, y, cols, rows, 1);
        const { lon, lat } = gridToLonLat(x + 0.5, y + 0.5, cols, rows);
        const isAtlanticSide = lon > -53.5 && lat > -33.7;

        if (isCoastEdge && isAtlanticSide && noise > 0.25) {
          tiles[idx] = 'coast';
          elevation[idx] = 1;
        } else {
          tiles[idx] = classifyBrazilBiome(lon, lat, noise);
          elevation[idx] = noise > 0.72 ? 3 : 2;
        }
      } else {
        const nearShore = checkNeighborLand(landMask, x, y, cols, rows, 3);
        tiles[idx] = nearShore ? 'shallow_ocean' : 'deep_ocean';
        elevation[idx] = 0;
      }
    }
  }

  // 3. Carve major rivers inside land tiles
  for (const river of RIVER_PATHS) {
    const gridPts = river.map(([lon, lat]) => lonLatToGrid(lon, lat, cols, rows));
    for (let y = 0; y < rows; y++) {
      for (let x = 0; x < cols; x++) {
        const idx = y * cols + x;
        if (landMask[idx] !== 1) continue;

        let minDist = Infinity;
        for (let i = 0; i < gridPts.length - 1; i++) {
          const d = distToSegment(
            x + 0.5,
            y + 0.5,
            gridPts[i].gx,
            gridPts[i].gy,
            gridPts[i + 1].gx,
            gridPts[i + 1].gy
          );
          if (d < minDist) minDist = d;
        }

        if (minDist < 0.85) {
          tiles[idx] = 'river';
          elevation[idx] = 1;
        }
      }
    }
  }

  return { cols, rows, tileSize, tiles, elevation };
}

function checkNeighborOcean(
  mask: Uint8Array,
  x: number,
  y: number,
  cols: number,
  rows: number,
  radius: number
): boolean {
  for (let dy = -radius; dy <= radius; dy++) {
    for (let dx = -radius; dx <= radius; dx++) {
      const nx = x + dx;
      const ny = y + dy;
      if (nx < 0 || ny < 0 || nx >= cols || ny >= rows) return true;
      if (mask[ny * cols + nx] === 0) return true;
    }
  }
  return false;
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
