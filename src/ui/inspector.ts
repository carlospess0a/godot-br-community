import type { City, Contributor, SelectionTarget } from '../types';
import { renderAvatarPreviewDataUrl } from '../sprites/pixelSprites';

export function renderInspector(
  panelEl: HTMLElement,
  contentEl: HTMLElement,
  selection: SelectionTarget,
  onSelectContributor: (contributor: Contributor) => void,
  onSelectCity: (city: City) => void
): void {
  if (!selection) {
    panelEl.classList.add('hidden');
    contentEl.innerHTML = '';
    return;
  }

  panelEl.classList.remove('hidden');

  if (selection.kind === 'contributor') {
    const { contributor, city } = selection;
    const avatarSrc = renderAvatarPreviewDataUrl(contributor.appearance);
    const locationLabel = city
      ? `${city.name} - ${city.state} (${city.region})`
      : 'Cidade ainda não definida';

    contentEl.innerHTML = `
      <div class="inspector-header">
        <img class="pixel-avatar-lg" src="${avatarSrc}" alt="${escapeHtml(contributor.name)}" />
        <div>
          <span class="tag">${escapeHtml(contributor.role)}</span>
          <h2>${escapeHtml(contributor.name)}</h2>
          ${
            contributor.github
              ? `<a class="gh-link" href="https://github.com/${encodeURIComponent(
                  contributor.github
                )}" target="_blank" rel="noreferrer">@${escapeHtml(contributor.github)}</a>`
              : ''
          }
        </div>
      </div>

      <div class="inspector-meta">
        <div class="meta-row">
          <span class="meta-label">CIDADE</span>
          <span class="meta-val">${escapeHtml(locationLabel)}</span>
        </div>
        <div class="meta-row">
          <span class="meta-label">COMMITS</span>
          <span class="meta-val">${contributor.commits}</span>
        </div>
        ${
          contributor.lastCommitMessage
            ? `<div class="meta-row">
                <span class="meta-label">ÚLTIMO COMMIT</span>
                <span class="meta-val commit-msg">${escapeHtml(contributor.lastCommitMessage)}</span>
              </div>`
            : ''
        }
      </div>

      <p class="inspector-bio">${escapeHtml(contributor.bio)}</p>
      ${
        city
          ? `<button id="btn-inspect-city" class="pixel-btn full-width" type="button">VER CIDADE: ${escapeHtml(
              city.name.toUpperCase()
            )}</button>`
          : `<p class="pending-note">Defina o campo <code>"cityId"</code> em <code>public/data/contributors.json</code> para posicionar este personagem no mapa.</p>`
      }
    `;

    const cityBtn = contentEl.querySelector('#btn-inspect-city');
    if (cityBtn && city) {
      cityBtn.addEventListener('click', () => onSelectCity(city));
    }
    return;
  }

  const { city, contributors } = selection;
  const membersHtml =
    contributors.length === 0
      ? `<p class="empty-city">Nenhum dev posicionado aqui ainda. Abra um Pull Request para escolher ${escapeHtml(
          city.name
        )}!</p>`
      : `<ul class="city-member-list">
          ${contributors
            .map(
              (c) => `
              <li>
                <button class="member-item" data-id="${escapeHtml(c.id)}" type="button">
                  <img class="pixel-avatar-sm" src="${renderAvatarPreviewDataUrl(
                    c.appearance
                  )}" alt="" />
                  <div>
                    <strong>${escapeHtml(c.name)}</strong>
                    <span>${c.commits} commit${c.commits === 1 ? '' : 's'}</span>
                  </div>
                </button>
              </li>`
            )
            .join('')}
        </ul>`;

  contentEl.innerHTML = `
    <div class="city-header">
      <span class="tag">${escapeHtml(city.region)} • ${escapeHtml(city.state)}</span>
      <h2>${escapeHtml(city.name)}</h2>
      <p class="coords">Lat ${city.lat.toFixed(2)} • Lon ${city.lon.toFixed(2)}</p>
    </div>
    <div class="city-members-section">
      <h3>MORADORES (${contributors.length})</h3>
      ${membersHtml}
    </div>
  `;

  contentEl.querySelectorAll<HTMLButtonElement>('.member-item').forEach((btn) => {
    btn.addEventListener('click', () => {
      const found = contributors.find((c) => c.id === btn.dataset.id);
      if (found) onSelectContributor(found);
    });
  });
}

function escapeHtml(text: string): string {
  return text
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&#39;');
}
