import type { City, Contributor } from '../types';
import { renderAvatarPreviewDataUrl } from '../sprites/pixelSprites';

export function sortContributorsByCommits(contributors: Contributor[]): Contributor[] {
  return [...contributors].sort((a, b) => {
    const diff = (b.commits || 0) - (a.commits || 0);
    if (diff !== 0) return diff;
    return a.name.localeCompare(b.name, 'pt-BR');
  });
}

export function renderRankingPanel(
  listEl: HTMLElement,
  contributors: Contributor[],
  cityById: Map<string, City>,
  onSelect: (contributor: Contributor, city: City | null) => void
): void {
  const ranked = sortContributorsByCommits(contributors);
  listEl.innerHTML = '';

  if (ranked.length === 0) {
    const empty = document.createElement('li');
    empty.className = 'ranking-empty';
    empty.textContent = 'Nenhum commit registrado ainda.';
    listEl.appendChild(empty);
    return;
  }

  ranked.forEach((contributor, index) => {
    const pos = index + 1;
    const city = contributor.cityId ? cityById.get(contributor.cityId) ?? null : null;
    const cityLabel = city ? `${city.name} - ${city.state}` : 'Sem cidade';

    const li = document.createElement('li');
    const btn = document.createElement('button');
    btn.type = 'button';
    btn.className = 'ranking-item';

    const medalClass =
      pos === 1 ? 'rank-gold' : pos === 2 ? 'rank-silver' : pos === 3 ? 'rank-bronze' : '';

    btn.innerHTML = `
      <span class="rank-pos ${medalClass}">#${pos}</span>
      <img class="pixel-avatar-sm" src="${renderAvatarPreviewDataUrl(contributor.appearance)}" alt="" />
      <span class="rank-info">
        <strong class="rank-name"></strong>
        <span class="rank-city"></span>
      </span>
      <span class="rank-commits">${contributor.commits || 0}</span>
    `;

    btn.querySelector('.rank-name')!.textContent = contributor.name;
    btn.querySelector('.rank-city')!.textContent = cityLabel;
    btn.addEventListener('click', () => onSelect(contributor, city));

    li.appendChild(btn);
    listEl.appendChild(li);
  });
}
