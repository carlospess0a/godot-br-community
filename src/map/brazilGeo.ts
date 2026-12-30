import type { BiomeType } from '../types';

export const GEO_BOUNDS = {
  minLon: -76.5,
  maxLon: -32.0,
  minLat: -35.8,
  maxLat: 7.5,
} as const;

/**
 * Simplified yet geographically faithful Brazil border polygon in [lon, lat].
 * Ordered clockwise starting at northern Roraima (Monte Caburaí).
 */
export const BRAZIL_OUTLINE: ReadonlyArray<readonly [number, number]> = [
  [-60.2, 5.25],   // Monte Caburaí (RR)
  [-58.4, 3.6],    // Guyana border
  [-56.0, 2.2],    // Suriname border
  [-54.2, 2.1],    // French Guiana border
  [-51.8, 4.1],    // Oiapoque (AP)
  [-50.0, 2.0],    // Amapá coast
  [-49.5, 0.2],    // Mouth of Amazon north
  [-48.2, -0.7],   // Marajó / Belém
  [-46.0, -1.1],   // Pará/Maranhão coast
  [-44.1, -2.2],   // São Luís bay
  [-41.8, -2.75],  // Delta do Parnaíba
  [-38.4, -3.65],  // Fortaleza coast
  [-36.5, -4.9],   // Rio Grande do Norte north
  [-35.1, -5.75],  // Natal
  [-34.72, -7.15], // Ponta do Seixas (João Pessoa)
  [-34.78, -8.08], // Recife
  [-35.6, -9.65],  // Maceió
  [-36.9, -10.95], // Aracaju
  [-38.35, -13.0], // Salvador
  [-38.9, -14.8],  // Ilhéus
  [-39.1, -17.6],  // Southern Bahia
  [-39.7, -19.5],  // Northern ES
  [-40.25, -20.35],// Vitória
  [-40.9, -21.9],  // Campos / Norte Fluminense
  [-41.95, -23.0], // Cabo Frio
  [-43.1, -23.02], // Rio de Janeiro
  [-44.7, -23.2],  // Paraty
  [-46.2, -24.05], // Santos
  [-48.4, -25.6],  // Paranaguá
  [-48.4, -27.6],  // Florianópolis
  [-49.3, -29.2],  // Torres
  [-50.9, -31.2],  // Lagoa dos Patos coast
  [-52.1, -32.2],  // Rio Grande
  [-53.35, -33.75],// Chuí (RS)
  [-54.8, -32.5],  // Uruguay border
  [-57.6, -30.2],  // Barra do Quaraí
  [-56.0, -28.2],  // Misiones / Argentina
  [-54.5, -25.55], // Foz do Iguaçu
  [-54.2, -24.0],  // Guaíra / Paraguay
  [-55.6, -22.5],  // Ponta Porã
  [-57.8, -22.1],  // Porto Murtinho
  [-57.9, -19.8],  // Corumbá
  [-58.4, -17.2],  // Cáceres / Pantanal west
  [-60.5, -15.2],  // Mato Grosso / Bolivia
  [-63.8, -13.5],  // Guaporé (RO)
  [-65.4, -11.6],  // Guajará-Mirim
  [-67.1, -10.4],  // Acre border
  [-69.5, -11.0],  // Brasileia
  [-70.8, -9.8],   // Acre interior
  [-72.9, -8.5],   // Cruzeiro do Sul
  [-73.98, -7.5],  // Serra do Divisor (westernmost point)
  [-72.5, -5.8],   // Javari / Peru
  [-70.0, -4.2],   // Tabatinga
  [-69.4, -1.7],   // Cabeça do Cachorro (AM)
  [-67.0, 1.2],    // Pico da Neblina
  [-64.5, 2.2],    // Yanomami / Venezuela
  [-63.5, 4.1],    // Roraima west
  [-61.5, 4.8],    // Monte Roraima
];

export function lonLatToGrid(
  lon: number,
  lat: number,
  cols: number,
  rows: number
): { gx: number; gy: number } {
  const nx = (lon - GEO_BOUNDS.minLon) / (GEO_BOUNDS.maxLon - GEO_BOUNDS.minLon);
  const ny = (GEO_BOUNDS.maxLat - lat) / (GEO_BOUNDS.maxLat - GEO_BOUNDS.minLat);
  return {
    gx: nx * cols,
    gy: ny * rows,
  };
}

export function gridToLonLat(
  gx: number,
  gy: number,
  cols: number,
  rows: number
): { lon: number; lat: number } {
  const lon = GEO_BOUNDS.minLon + (gx / cols) * (GEO_BOUNDS.maxLon - GEO_BOUNDS.minLon);
  const lat = GEO_BOUNDS.maxLat - (gy / rows) * (GEO_BOUNDS.maxLat - GEO_BOUNDS.minLat);
  return { lon, lat };
}

export function pointInPolygon(
  lon: number,
  lat: number,
  polygon: ReadonlyArray<readonly [number, number]> = BRAZIL_OUTLINE
): boolean {
  let inside = false;
  for (let i = 0, j = polygon.length - 1; i < polygon.length; j = i++) {
    const xi = polygon[i][0];
    const yi = polygon[i][1];
    const xj = polygon[j][0];
    const yj = polygon[j][1];

    const intersects =
      yi > lat !== yj > lat &&
      lon < ((xj - xi) * (lat - yi)) / (yj - yi + 1e-12) + xi;
    if (intersects) inside = !inside;
  }
  return inside;
}

/**
 * Deterministic biome classification for a coordinate inside Brazil,
 * modeled after Brazil's 6 major biomes (Amazônia, Caatinga, Cerrado,
 * Mata Atlântica, Pantanal, Pampa).
 */
export function classifyBrazilBiome(lon: number, lat: number, noise: number): BiomeType {
  const jitter = (noise - 0.5) * 1.6;

  // Pampa: southern Rio Grande do Sul
  if (lat + jitter * 0.6 < -28.4 && lon < -50.2) {
    return 'pampa';
  }

  // Pantanal: western MS / southern MT basin
  if (lat > -21.2 + jitter * 0.4 && lat < -15.6 + jitter * 0.4 && lon > -58.8 && lon < -54.6 + jitter * 0.4) {
    return 'pantanal';
  }

  // Caatinga: semi-arid Northeast interior
  if (lat > -15.2 + jitter * 0.6 && lat < -3.0 && lon > -44.2 + jitter * 0.6 && lon < -35.8) {
    return 'caatinga';
  }

  // Mata Atlântica: coastal strip from RN/PE down to RS + Sudeste/Sul forests
  const isAtlanticBelt =
    (lat <= -5.5 && lat >= -23.5 && lon > -43.5 + (lat + 15) * 0.28 + jitter * 0.4) ||
    (lat < -20.5 && lat >= -28.8 && lon > -53.8 + jitter * 0.5);
  if (isAtlanticBelt) {
    return 'mata_atlantica';
  }

  // Amazônia: North and northern MT / western MA
  if (lat > -11.8 + jitter * 0.7 && lon < -45.8 + jitter * 0.6) {
    return 'amazonia';
  }

  // Cerrado: central plateau savanna
  return 'cerrado';
}
