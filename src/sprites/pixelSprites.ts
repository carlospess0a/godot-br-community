import type { BiomeType, ContributorAppearance, HatStyle } from '../types';

const CHARACTER_BASE: ReadonlyArray<string> = [
  '....hhhh....',
  '...hhhhhh...',
  '...hsssssh..',
  '...hsksksh..',
  '...hsssssh..',
  '....ssss....',
  '...tttttt...',
  '..tcttttct..',
  '..tcttttct..',
  '...tttttt...',
  '...pppppp...',
  '...pp..pp...',
  '...pp..pp...',
  '...bb..bb...',
];

const HAT_OVERLAYS: Record<HatStyle, ReadonlyArray<string>> = {
  none: [],
  cap: [
    '....aaaa....',
    '...aaaaaa...',
    '..aaaaaaaa..',
  ],
  beanie: [
    '....aaaa....',
    '...aaaaaa...',
    '...hhhhhh...',
  ],
  headband: [
    '............',
    '...aaaaaa...',
  ],
  straw: [
    '...aaaaaa...',
    '.aaaaaaaaaa.',
    '...hsssssh..',
  ],
  crown: [
    '...a.aa.a...',
    '...aaaaaa...',
  ],
};

export function drawPixelCharacter(
  ctx: CanvasRenderingContext2D,
  centerX: number,
  footY: number,
  scale: number,
  appearance: ContributorAppearance,
  animFrame: number,
  highlight = false
): void {
  const w = 12;
  const h = CHARACTER_BASE.length;
  const bounce = animFrame % 2 === 1 ? -scale : 0;
  const startX = Math.round(centerX - (w * scale) / 2);
  const startY = Math.round(footY - h * scale + bounce);

  // Soft pixel shadow
  ctx.fillStyle = 'rgba(10, 14, 24, 0.35)';
  ctx.fillRect(
    Math.round(centerX - 4 * scale),
    Math.round(footY - scale),
    Math.round(8 * scale),
    Math.round(2 * scale)
  );

  const palette: Record<string, string> = {
    h: appearance.hair,
    s: appearance.skin,
    k: '#111827',
    t: appearance.shirt,
    c: appearance.accent,
    p: appearance.pants,
    b: '#1f1612',
    a: appearance.accent,
  };

  if (highlight) {
    ctx.fillStyle = '#fde047';
    for (let row = 0; row < h; row++) {
      const line = CHARACTER_BASE[row];
      for (let col = 0; col < line.length; col++) {
        if (line[col] !== '.') {
          ctx.fillRect(
            startX + (col - 0.5) * scale,
            startY + (row - 0.5) * scale,
            scale * 2,
            scale * 2
          );
        }
      }
    }
  }

  const hatRows = HAT_OVERLAYS[appearance.hat] ?? [];

  for (let row = 0; row < h; row++) {
    const baseLine = CHARACTER_BASE[row];
    const hatLine = row < hatRows.length ? hatRows[row] : null;
    for (let col = 0; col < baseLine.length; col++) {
      const ch = hatLine && hatLine[col] !== '.' ? hatLine[col] : baseLine[col];
      if (ch === '.') continue;
      ctx.fillStyle = palette[ch] ?? '#ffffff';
      ctx.fillRect(startX + col * scale, startY + row * scale, scale, scale);
    }
  }
}

export function renderAvatarPreviewDataUrl(appearance: ContributorAppearance): string {
  const canvas = document.createElement('canvas');
  canvas.width = 48;
  canvas.height = 56;
  const ctx = canvas.getContext('2d');
  if (!ctx) return '';
  ctx.imageSmoothingEnabled = false;
  drawPixelCharacter(ctx, 24, 52, 3, appearance, 0, false);
  return canvas.toDataURL();
}

export function drawCityMarker(
  ctx: CanvasRenderingContext2D,
  x: number,
  y: number,
  scale: number,
  isCapital: boolean,
  hasContributors: boolean,
  hovered: boolean,
  selected: boolean
): void {
  const px = Math.round(x);
  const py = Math.round(y);
  const s = scale;

  // Base stone pad
  ctx.fillStyle = 'rgba(15, 23, 42, 0.4)';
  ctx.fillRect(px - 6 * s, py - 2 * s, 12 * s, 5 * s);

  if (selected || hovered) {
    ctx.fillStyle = selected ? '#facc15' : '#fef08a';
    ctx.fillRect(px - 6 * s, py - 7 * s, 12 * s, 9 * s);
  }

  // Pixel tiny house / tower
  ctx.fillStyle = '#e2e8f0';
  ctx.fillRect(px - 4 * s, py - 3 * s, 8 * s, 4 * s);

  // Roof
  ctx.fillStyle = hasContributors ? '#ef4444' : isCapital ? '#f59e0b' : '#64748b';
  ctx.fillRect(px - 5 * s, py - 5 * s, 10 * s, 2 * s);
  ctx.fillRect(px - 3 * s, py - 6 * s, 6 * s, 1 * s);

  // Door & windows
  ctx.fillStyle = '#1e293b';
  ctx.fillRect(px - 1 * s, py - 1 * s, 2 * s, 2 * s);
  ctx.fillStyle = hasContributors ? '#fde047' : '#94a3b8';
  ctx.fillRect(px - 3 * s, py - 2 * s, 1 * s, 1 * s);
  ctx.fillRect(px + 2 * s, py - 2 * s, 1 * s, 1 * s);

  // Capital flag
  if (isCapital) {
    ctx.fillStyle = '#f8fafc';
    ctx.fillRect(px + 3 * s, py - 10 * s, 1 * s, 5 * s);
    ctx.fillStyle = hasContributors ? '#22c55e' : '#eab308';
    ctx.fillRect(px + 4 * s, py - 10 * s, 3 * s, 2 * s);
  }
}

export function drawBiomeProp(
  ctx: CanvasRenderingContext2D,
  x: number,
  y: number,
  biome: BiomeType,
  seed: number
): void {
  const px = Math.round(x);
  const py = Math.round(y);

  switch (biome) {
    case 'forest':
    case 'amazonia': {
      // Dense rounded jungle tree
      ctx.fillStyle = '#3b2313';
      ctx.fillRect(px + 3, py + 5, 2, 3);
      ctx.fillStyle = seed > 0.5 ? '#14532d' : '#166534';
      ctx.fillRect(px + 1, py + 1, 6, 4);
      ctx.fillStyle = seed > 0.78 ? '#4ade80' : '#22c55e';
      ctx.fillRect(px + 2, py, 4, 2);
      break;
    }
    case 'cleared_edge': {
      // Cut pixel tree stump at the edge of a clearing
      ctx.fillStyle = '#5c3a21';
      ctx.fillRect(px + 2, py + 4, 4, 3);
      ctx.fillStyle = '#e2b878';
      ctx.fillRect(px + 2, py + 3, 4, 1);
      break;
    }
    case 'caatinga': {
      // Mandacaru cactus
      ctx.fillStyle = '#3f6212';
      ctx.fillRect(px + 3, py + 1, 2, 6);
      ctx.fillRect(px + 1, py + 3, 2, 1);
      ctx.fillRect(px + 1, py + 2, 1, 2);
      ctx.fillRect(px + 5, py + 2, 2, 1);
      ctx.fillRect(px + 6, py + 1, 1, 2);
      break;
    }
    case 'cerrado': {
      // Golden savanna shrub / twisted tree
      ctx.fillStyle = '#5c3a21';
      ctx.fillRect(px + 3, py + 4, 2, 3);
      ctx.fillStyle = '#84cc16';
      ctx.fillRect(px + 1, py + 2, 5, 2);
      ctx.fillStyle = '#eab308';
      ctx.fillRect(px + 3, py + 1, 2, 1);
      break;
    }
    case 'mata_atlantica': {
      // Araucária / Atlantic tree
      ctx.fillStyle = '#451a03';
      ctx.fillRect(px + 3, py + 4, 2, 3);
      ctx.fillStyle = '#15803d';
      ctx.fillRect(px + 1, py + 2, 6, 2);
      ctx.fillRect(px + 2, py + 1, 4, 1);
      break;
    }
    case 'pantanal': {
      // Reeds & wetland tufts
      ctx.fillStyle = '#38bdf8';
      ctx.fillRect(px + 2, py + 5, 4, 2);
      ctx.fillStyle = '#4d7c0f';
      ctx.fillRect(px + 2, py + 2, 1, 4);
      ctx.fillRect(px + 5, py + 3, 1, 3);
      break;
    }
    case 'pampa': {
      // Grass tuft
      ctx.fillStyle = '#65a30d';
      ctx.fillRect(px + 2, py + 4, 1, 2);
      ctx.fillRect(px + 4, py + 3, 1, 3);
      ctx.fillRect(px + 6, py + 4, 1, 2);
      break;
    }
    default:
      break;
  }
}
