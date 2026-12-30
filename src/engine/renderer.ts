import type { BiomeType, City, Contributor, MapGrid, SelectionTarget } from '../types';
import { lonLatToGrid } from '../map/brazilGeo';
import { applyPlayerClearings, type ClearingStats } from '../map/brazilMapData';
import {
  drawBiomeProp,
  drawCityMarker,
  drawPixelCharacter,
} from '../sprites/pixelSprites';
import type { DioramaCamera } from './camera';

const BIOME_PALETTE: Record<BiomeType, [string, string]> = {
  deep_ocean: ['#0d2b45', '#103554'],
  shallow_ocean: ['#1d5b8c', '#256fa8'],
  forest: ['#1b7a3d', '#166833'],
  cleared_edge: ['#6e853c', '#5e7332'],
  cleared: ['#c79f62', '#b89054'],
  coast: ['#e6c88a', '#d8b674'],
  amazonia: ['#1c6b3a', '#165930'],
  caatinga: ['#b6924f', '#a17f42'],
  cerrado: ['#75993b', '#668732'],
  mata_atlantica: ['#278243', '#207038'],
  pantanal: ['#3d855c', '#357468'],
  pampa: ['#6da34d', '#5c9140'],
  river: ['#2a86c7', '#2474ad'],
};

interface CloudEntity {
  x: number;
  y: number;
  width: number;
  speed: number;
}

export interface RenderedCityNode {
  city: City;
  wx: number;
  wy: number;
  contributors: Contributor[];
}

export interface RenderedContributorNode {
  contributor: Contributor;
  city: City;
  wx: number;
  wy: number;
}

export class BrazilPixelRenderer {
  private readonly grid: MapGrid;
  private readonly terrainCanvas: HTMLCanvasElement;
  private readonly clouds: CloudEntity[];
  private cityNodes: RenderedCityNode[] = [];
  private contributorNodes: RenderedContributorNode[] = [];

  constructor(grid: MapGrid) {
    this.grid = grid;
    this.terrainCanvas = document.createElement('canvas');
    this.terrainCanvas.width = grid.cols * grid.tileSize;
    this.terrainCanvas.height = grid.rows * grid.tileSize;
    this.bakeTerrain();

    this.clouds = Array.from({ length: 12 }, (_, i) => ({
      x: (i * 137) % this.terrainCanvas.width,
      y: 40 + ((i * 97) % (this.terrainCanvas.height - 80)),
      width: 24 + (i % 4) * 10,
      speed: 3 + (i % 3) * 1.8,
    }));
  }

  get worldWidth(): number {
    return this.terrainCanvas.width;
  }

  get worldHeight(): number {
    return this.terrainCanvas.height;
  }

  syncEntities(cities: City[], contributors: Contributor[]): ClearingStats {
    const stats = applyPlayerClearings(this.grid, cities, contributors);
    this.bakeTerrain();

    const byCity = new Map<string, Contributor[]>();
    for (const contributor of contributors) {
      if (!contributor.cityId) continue;
      const list = byCity.get(contributor.cityId) ?? [];
      list.push(contributor);
      byCity.set(contributor.cityId, list);
    }

    this.cityNodes = cities.map((city) => {
      const { gx, gy } = lonLatToGrid(city.lon, city.lat, this.grid.cols, this.grid.rows);
      return {
        city,
        wx: gx * this.grid.tileSize,
        wy: gy * this.grid.tileSize,
        contributors: byCity.get(city.id) ?? [],
      };
    });

    this.contributorNodes = [];
    for (const node of this.cityNodes) {
      const count = node.contributors.length;
      node.contributors.forEach((contributor, idx) => {
        const angle = count === 1 ? -Math.PI / 2 : (idx / count) * Math.PI * 2 - Math.PI / 2;
        const radius = count === 1 ? 10 : 14 + Math.floor(idx / 6) * 8;
        this.contributorNodes.push({
          contributor,
          city: node.city,
          wx: node.wx + Math.cos(angle) * radius,
          wy: node.wy + Math.sin(angle) * radius + 4,
        });
      });
    }

    return stats;
  }

  getCityWorldPosition(cityId: string): { wx: number; wy: number } | null {
    const found = this.cityNodes.find((n) => n.city.id === cityId);
    return found ? { wx: found.wx, wy: found.wy } : null;
  }

  pickAtScreen(
    sx: number,
    sy: number,
    camera: DioramaCamera,
    viewWidth: number,
    viewHeight: number
  ): SelectionTarget {
    const { wx, wy } = camera.screenToWorld(sx, sy, viewWidth, viewHeight);
    const charHitRadius = Math.max(10, 14 / Math.sqrt(camera.zoom));

    for (let i = this.contributorNodes.length - 1; i >= 0; i--) {
      const node = this.contributorNodes[i];
      const dx = wx - node.wx;
      const dy = wy - (node.wy - 7);
      if (Math.hypot(dx, dy) <= charHitRadius) {
        return { kind: 'contributor', contributor: node.contributor, city: node.city };
      }
    }

    const cityHitRadius = Math.max(10, 13 / Math.sqrt(camera.zoom));
    for (let i = this.cityNodes.length - 1; i >= 0; i--) {
      const node = this.cityNodes[i];
      if (Math.hypot(wx - node.wx, wy - node.wy) <= cityHitRadius) {
        return { kind: 'city', city: node.city, contributors: node.contributors };
      }
    }

    return null;
  }

  render(
    ctx: CanvasRenderingContext2D,
    viewWidth: number,
    viewHeight: number,
    camera: DioramaCamera,
    timeSec: number,
    selection: SelectionTarget,
    hovered: SelectionTarget,
    searchQuery: string
  ): void {
    ctx.imageSmoothingEnabled = false;
    ctx.fillStyle = '#091f33';
    ctx.fillRect(0, 0, viewWidth, viewHeight);

    ctx.save();
    ctx.translate(Math.round(viewWidth / 2), Math.round(viewHeight / 2));
    ctx.scale(camera.zoom, camera.zoom);
    ctx.translate(-camera.x, -camera.y);

    // 1. Baked pixel terrain
    ctx.drawImage(this.terrainCanvas, 0, 0);

    // 2. Subtle animated ocean sparkles
    const sparkleStep = Math.floor(timeSec * 2);
    ctx.fillStyle = 'rgba(186, 230, 253, 0.32)';
    for (let i = 0; i < 48; i++) {
      const gx = ((i * 37 + sparkleStep * 3) % (this.grid.cols - 4)) + 2;
      const gy = ((i * 53) % (this.grid.rows - 4)) + 2;
      const tile = this.grid.tiles[gy * this.grid.cols + gx];
      if (tile === 'deep_ocean' || tile === 'shallow_ocean') {
        ctx.fillRect(gx * this.grid.tileSize, gy * this.grid.tileSize, 3, 1);
      }
    }

    const q = searchQuery.trim().toLowerCase();

    // 3. Cities
    for (const node of this.cityNodes) {
      const isSelected = selection?.kind === 'city' && selection.city.id === node.city.id;
      const isHovered = hovered?.kind === 'city' && hovered.city.id === node.city.id;
      const matchesSearch =
        q.length > 0 &&
        (node.city.name.toLowerCase().includes(q) || node.city.state.toLowerCase().includes(q));

      drawCityMarker(
        ctx,
        node.wx,
        node.wy,
        1,
        Boolean(node.city.isCapital),
        node.contributors.length > 0,
        isHovered || matchesSearch,
        isSelected
      );
    }

    // 4. Contributor pixel characters sorted by Y for proper depth
    const animFrame = Math.floor(timeSec * 2.2);
    const sortedChars = [...this.contributorNodes].sort((a, b) => a.wy - b.wy);
    for (const node of sortedChars) {
      const isSelected =
        selection?.kind === 'contributor' && selection.contributor.id === node.contributor.id;
      const isHovered =
        hovered?.kind === 'contributor' && hovered.contributor.id === node.contributor.id;
      const matchesSearch =
        q.length > 0 &&
        (node.contributor.name.toLowerCase().includes(q) ||
          (node.contributor.github ?? '').toLowerCase().includes(q));

      drawPixelCharacter(
        ctx,
        node.wx,
        node.wy,
        1,
        node.contributor.appearance,
        animFrame + node.contributor.name.length,
        isSelected || isHovered || matchesSearch
      );
    }

    // 5. City & character labels when zoomed in or highlighted
    ctx.font = 'bold 7px "Press Start 2P", monospace';
    ctx.textAlign = 'center';
    for (const node of this.cityNodes) {
      const isSelected = selection?.kind === 'city' && selection.city.id === node.city.id;
      const isHovered = hovered?.kind === 'city' && hovered.city.id === node.city.id;
      const hasMembers = node.contributors.length > 0;
      const showLabel =
        isSelected || isHovered || hasMembers || camera.zoom >= 1.45;
      if (!showLabel) continue;

      const label = hasMembers
        ? `${node.city.name} (${node.contributors.length})`
        : node.city.name;
      const ly = node.wy - 13;
      ctx.fillStyle = 'rgba(15, 23, 42, 0.85)';
      const tw = ctx.measureText(label).width;
      ctx.fillRect(node.wx - tw / 2 - 3, ly - 7, tw + 6, 9);
      ctx.fillStyle = hasMembers ? '#fde047' : '#f8fafc';
      ctx.fillText(label, node.wx, ly);
    }

    // 6. Drifting pixel clouds
    for (const cloud of this.clouds) {
      const cx = (cloud.x + timeSec * cloud.speed) % (this.worldWidth + 60) - 30;
      ctx.fillStyle = 'rgba(255, 255, 255, 0.14)';
      ctx.fillRect(Math.round(cx), Math.round(cloud.y), cloud.width, 6);
      ctx.fillRect(Math.round(cx + 4), Math.round(cloud.y - 3), cloud.width - 8, 3);
    }

    ctx.restore();
  }

  private bakeTerrain(): void {
    const ctx = this.terrainCanvas.getContext('2d');
    if (!ctx) return;
    ctx.imageSmoothingEnabled = false;

    const { cols, rows, tileSize, tiles } = this.grid;

    for (let y = 0; y < rows; y++) {
      for (let x = 0; x < cols; x++) {
        const idx = y * cols + x;
        const biome = tiles[idx];
        const [c1, c2] = BIOME_PALETTE[biome];
        const checker = (x + y) % 2 === 0;
        ctx.fillStyle = checker ? c1 : c2;
        ctx.fillRect(x * tileSize, y * tileSize, tileSize, tileSize);

        // Crisp 2px pixel shoreline drop-edge when land borders ocean
        if (biome !== 'deep_ocean' && biome !== 'shallow_ocean' && y + 1 < rows) {
          const below = tiles[(y + 1) * cols + x];
          if (below === 'deep_ocean' || below === 'shallow_ocean') {
            ctx.fillStyle = '#0f172a';
            ctx.fillRect(x * tileSize, (y + 1) * tileSize - 2, tileSize, 2);
          }
        }
      }
    }

    // Deterministic pixel props (dense green forest trees & clearing-edge stumps)
    for (let y = 1; y < rows - 1; y += 2) {
      for (let x = 1; x < cols - 1; x += 2) {
        const idx = y * cols + x;
        const biome = tiles[idx];
        const seed = Math.abs(Math.sin(x * 78.233 + y * 45.164));
        const threshold =
          biome === 'forest' ? 0.34 : biome === 'cleared_edge' ? 0.45 : 0.72;
        if (seed > threshold) {
          drawBiomeProp(ctx, x * tileSize, y * tileSize, biome, seed);
        }
      }
    }
  }
}
