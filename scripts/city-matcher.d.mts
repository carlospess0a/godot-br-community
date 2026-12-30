export interface CityMatcherRecord {
  id: string;
  name: string;
  state: string;
}

export function normalizeText(value: string): string;
export function loadCities(citiesPath?: string): CityMatcherRecord[];
export function findCityInText(
  text: string,
  cities: CityMatcherRecord[]
): CityMatcherRecord | null;
