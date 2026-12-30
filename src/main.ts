import './styles.css';
import { DioramaCamera } from './engine/camera';
import { BrazilPixelRenderer } from './engine/renderer';
import { getPinchMetrics, type ScreenPoint } from './engine/touch';
import {
  extractGithubLoginFromUser,
  matchContributorForGithubLogin,
  signInWithGithub,
  signOutGithub,
  supabase,
  syncAuthenticatedProfile,
} from './lib/supabase';
import { generateBrazilMapGrid } from './map/brazilMapData';
import { renderAvatarPreviewDataUrl } from './sprites/pixelSprites';
import { renderInspector } from './ui/inspector';
import { renderRankingPanel } from './ui/ranking';
import type {
  CitiesFile,
  City,
  ContributorsFile,
  SelectionTarget,
} from './types';

async function bootstrap(): Promise<void> {
  const canvas = document.getElementById('map-canvas') as HTMLCanvasElement;
  const ctx = canvas.getContext('2d');
  if (!ctx) return;

  const inspectorPanel = document.getElementById('inspector-panel')!;
  const inspectorContent = document.getElementById('inspector-content')!;
  const btnCloseInspector = document.getElementById('btn-close-inspector')!;
  const searchInput = document.getElementById('search-input') as HTMLInputElement;
  const btnFit = document.getElementById('btn-fit')!;
  const btnZoomIn = document.getElementById('btn-zoom-in')!;
  const btnZoomOut = document.getElementById('btn-zoom-out')!;
  const btnGithubLogin = document.getElementById('btn-github-login') as HTMLButtonElement;
  const btnMyPlayer = document.getElementById('btn-my-player') as HTMLButtonElement;
  const btnGithubLogout = document.getElementById('btn-github-logout') as HTMLButtonElement;
  const statContributors = document.getElementById('stat-contributors')!;
  const statCities = document.getElementById('stat-cities')!;
  const statCommits = document.getElementById('stat-commits')!;
  const pendingDock = document.getElementById('pending-dock')!;
  const pendingList = document.getElementById('pending-list')!;
  const clearingProgress = document.getElementById('clearing-progress')!;
  const rankingPanel = document.getElementById('ranking-panel')!;
  const rankingList = document.getElementById('ranking-list')!;
  const leftTotalPlayers = document.getElementById('left-total-players')!;
  const btnRanking = document.getElementById('btn-ranking')!;
  const btnCloseRanking = document.getElementById('btn-close-ranking')!;

  const [citiesRes, contributorsRes] = await Promise.all([
    fetch('./data/cities.json'),
    fetch('./data/contributors.json'),
  ]);
  const citiesData = (await citiesRes.json()) as CitiesFile;
  const contributorsData = (await contributorsRes.json()) as ContributorsFile;

  const cities = citiesData.cities;
  const contributors = contributorsData.contributors;
  const cityById = new Map(cities.map((c) => [c.id, c]));

  // HUD counters
  const occupiedCities = new Set(contributors.map((c) => c.cityId).filter(Boolean));
  const totalCommits = contributors.reduce((sum, c) => sum + (c.commits || 0), 0);
  statContributors.textContent = String(contributors.length);
  statCities.textContent = String(occupiedCities.size);
  statCommits.textContent = String(totalCommits);

  const grid = generateBrazilMapGrid();
  const renderer = new BrazilPixelRenderer(grid);
  const clearingStats = renderer.syncEntities(cities, contributors);
  clearingProgress.textContent = `Área aberta: ${clearingStats.clearedPercent.toFixed(1)}% (${clearingStats.clearedTiles} tiles)`;

  const camera = new DioramaCamera(renderer.worldWidth, renderer.worldHeight);
  let selection: SelectionTarget = null;
  let hovered: SelectionTarget = null;
  let searchQuery = '';

  const selectTarget = (target: SelectionTarget): void => {
    selection = target;
    renderInspector(
      inspectorPanel,
      inspectorContent,
      selection,
      (contributor) => {
        const city = contributor.cityId ? cityById.get(contributor.cityId) ?? null : null;
        selectTarget({ kind: 'contributor', contributor, city });
      },
      (city) => {
        const members = contributors.filter((c) => c.cityId === city.id);
        const pos = renderer.getCityWorldPosition(city.id);
        if (pos) camera.flyToWorldPoint(pos.wx, pos.wy, Math.max(camera.zoom, 2.35));
        selectTarget({ kind: 'city', city, contributors: members });
      }
    );
  };

  // Ranking e lista de jogadores na esquerda
  leftTotalPlayers.textContent = `${contributors.length} ${
    contributors.length === 1 ? 'jogador' : 'jogadores'
  }`;

  const setRankingVisible = (visible: boolean): void => {
    rankingPanel.classList.toggle('hidden', !visible);
    btnRanking.classList.toggle('active', visible);
  };
  setRankingVisible(window.innerWidth >= 860);

  renderRankingPanel(rankingList, contributors, cityById, (contributor, city) => {
    if (city) {
      const pos = renderer.getCityWorldPosition(city.id);
      if (pos) camera.flyToWorldPoint(pos.wx, pos.wy, Math.max(camera.zoom, 2.45));
    }
    if (window.innerWidth < 768) {
      setRankingVisible(false);
    }
    selectTarget({ kind: 'contributor', contributor, city });
  });

  btnRanking.addEventListener('click', () => {
    setRankingVisible(rankingPanel.classList.contains('hidden'));
  });
  btnCloseRanking.addEventListener('click', () => setRankingVisible(false));

  // Pending dock for contributors without a city assigned yet
  const pendingContributors = contributors.filter((c) => !c.cityId || !cityById.has(c.cityId));
  if (pendingContributors.length > 0) {
    pendingDock.classList.remove('hidden');
    for (const contributor of pendingContributors) {
      const btn = document.createElement('button');
      btn.type = 'button';
      btn.className = 'pending-chip';
      btn.innerHTML = `
        <img src="${renderAvatarPreviewDataUrl(contributor.appearance)}" alt="" />
        <span>${contributor.name}</span>
      `;
      btn.addEventListener('click', () => {
        selectTarget({ kind: 'contributor', contributor, city: null });
      });
      pendingList.appendChild(btn);
    }
  }

  let viewWidth = 0;
  let viewHeight = 0;
  const resize = (fit = false): void => {
    const rect = canvas.parentElement!.getBoundingClientRect();
    const dpr = window.devicePixelRatio || 1;
    viewWidth = Math.max(1, Math.floor(rect.width));
    viewHeight = Math.max(1, Math.floor(rect.height));
    canvas.width = Math.floor(viewWidth * dpr);
    canvas.height = Math.floor(viewHeight * dpr);
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    if (fit) camera.fitToViewport(viewWidth, viewHeight);
  };

  resize(true);
  window.addEventListener('resize', () => resize(false));

  // Mouse / multi-touch pointer interaction (drag + pinch-to-zoom)
  const activePointers = new Map<number, ScreenPoint>();
  let dragDistance = 0;
  let lastPinchDistance: number | null = null;
  let lastPinchCenter: ScreenPoint | null = null;
  let hadMultiTouch = false;

  const getLocalPoint = (e: PointerEvent): ScreenPoint => {
    const rect = canvas.getBoundingClientRect();
    return { x: e.clientX - rect.left, y: e.clientY - rect.top };
  };

  canvas.addEventListener('pointerdown', (e) => {
    const pt = getLocalPoint(e);
    activePointers.set(e.pointerId, pt);
    canvas.setPointerCapture(e.pointerId);

    if (activePointers.size === 1) {
      dragDistance = 0;
      hadMultiTouch = false;
      lastPinchDistance = null;
      lastPinchCenter = null;
    } else if (activePointers.size === 2) {
      hadMultiTouch = true;
      const [p1, p2] = Array.from(activePointers.values());
      const metrics = getPinchMetrics(p1, p2);
      lastPinchDistance = metrics.distance;
      lastPinchCenter = { x: metrics.centerX, y: metrics.centerY };
    }
  });

  canvas.addEventListener('pointermove', (e) => {
    const pt = getLocalPoint(e);

    if (!activePointers.has(e.pointerId)) {
      hovered = renderer.pickAtScreen(pt.x, pt.y, camera, viewWidth, viewHeight);
      canvas.style.cursor = hovered ? 'pointer' : 'grab';
      return;
    }

    const prev = activePointers.get(e.pointerId)!;
    activePointers.set(e.pointerId, pt);

    if (activePointers.size === 1 && !hadMultiTouch) {
      const dx = pt.x - prev.x;
      const dy = pt.y - prev.y;
      dragDistance += Math.hypot(dx, dy);
      camera.panByScreenDelta(dx, dy);
    } else if (activePointers.size >= 2) {
      const [p1, p2] = Array.from(activePointers.values());
      const metrics = getPinchMetrics(p1, p2);
      if (lastPinchCenter) {
        camera.panByScreenDelta(
          metrics.centerX - lastPinchCenter.x,
          metrics.centerY - lastPinchCenter.y
        );
      }
      if (lastPinchDistance && lastPinchDistance > 8 && metrics.distance > 8) {
        const factor = metrics.distance / lastPinchDistance;
        camera.zoomAtScreenPoint(
          factor,
          metrics.centerX,
          metrics.centerY,
          viewWidth,
          viewHeight
        );
      }
      lastPinchDistance = metrics.distance;
      lastPinchCenter = { x: metrics.centerX, y: metrics.centerY };
    }
  });

  const handlePointerEnd = (e: PointerEvent): void => {
    if (!activePointers.has(e.pointerId)) return;
    const pt = getLocalPoint(e);
    activePointers.delete(e.pointerId);
    if (canvas.hasPointerCapture(e.pointerId)) {
      canvas.releasePointerCapture(e.pointerId);
    }

    if (activePointers.size === 0) {
      if (!hadMultiTouch && dragDistance < 8) {
        const picked = renderer.pickAtScreen(pt.x, pt.y, camera, viewWidth, viewHeight);
        selectTarget(picked);
      }
      lastPinchDistance = null;
      lastPinchCenter = null;
      hadMultiTouch = false;
    } else if (activePointers.size === 1) {
      lastPinchDistance = null;
      lastPinchCenter = null;
    }
  };

  canvas.addEventListener('pointerup', handlePointerEnd);
  canvas.addEventListener('pointercancel', handlePointerEnd);

  canvas.addEventListener(
    'wheel',
    (e) => {
      e.preventDefault();
      const rect = canvas.getBoundingClientRect();
      const factor = e.deltaY < 0 ? 1.16 : 0.86;
      camera.zoomAtScreenPoint(
        factor,
        e.clientX - rect.left,
        e.clientY - rect.top,
        viewWidth,
        viewHeight
      );
    },
    { passive: false }
  );

  // Keyboard navigation
  const keysPressed = new Set<string>();
  window.addEventListener('keydown', (e) => {
    if (document.activeElement === searchInput) return;
    if (e.key === 'Escape') selectTarget(null);
    keysPressed.add(e.key.toLowerCase());
  });
  window.addEventListener('keyup', (e) => {
    keysPressed.delete(e.key.toLowerCase());
  });

  // HUD controls
  btnCloseInspector.addEventListener('click', () => selectTarget(null));
  btnFit.addEventListener('click', () => camera.flyToViewportFit(viewWidth, viewHeight));
  btnZoomIn.addEventListener('click', () =>
    camera.zoomAtScreenPoint(1.25, viewWidth / 2, viewHeight / 2, viewWidth, viewHeight)
  );
  btnZoomOut.addEventListener('click', () =>
    camera.zoomAtScreenPoint(0.8, viewWidth / 2, viewHeight / 2, viewWidth, viewHeight)
  );

  // Supabase GitHub OAuth login vinculando ao personagem da main
  let currentLoginContributor: ReturnType<typeof matchContributorForGithubLogin> = null;
  let currentGithubLogin: string | null = null;

  const focusLoggedPlayer = (): void => {
    if (currentLoginContributor) {
      const city = currentLoginContributor.cityId
        ? cityById.get(currentLoginContributor.cityId) ?? null
        : null;
      if (city) {
        const pos = renderer.getCityWorldPosition(city.id);
        if (pos) camera.flyToWorldPoint(pos.wx, pos.wy, Math.max(camera.zoom, 2.45));
      }
      selectTarget({ kind: 'contributor', contributor: currentLoginContributor, city });
      return;
    }

    if (currentGithubLogin) {
      inspectorPanel.classList.remove('hidden');
      inspectorContent.innerHTML = `
        <div class="city-header">
          <span class="tag">CONTA CONECTADA</span>
          <h2 id="auth-handle-heading"></h2>
        </div>
        <p class="inspector-bio">
          Você está logado com GitHub, mas ainda não possui commit na branch <code>main</code>.
        </p>
        <p class="pending-note">
          Abra um Pull Request incluindo o nome da sua cidade no título para gerar seu personagem automaticamente no mapa!
        </p>
        <a
          class="pixel-btn full-width link-btn"
          href="https://github.com/carlospess0a/godot-br-community"
          target="_blank"
          rel="noreferrer"
        >ABRIR REPOSITÓRIO</a>
      `;
      inspectorContent.querySelector('#auth-handle-heading')!.textContent = `@${currentGithubLogin}`;
    }
  };

  const applyAuthSession = (session: Awaited<ReturnType<typeof supabase.auth.getSession>>['data']['session'], shouldFocus = false): void => {
    currentGithubLogin = extractGithubLoginFromUser(session?.user ?? null);
    currentLoginContributor = matchContributorForGithubLogin(currentGithubLogin, contributors);

    if (currentGithubLogin) {
      btnGithubLogin.classList.add('hidden');
      btnMyPlayer.classList.remove('hidden');
      btnGithubLogout.classList.remove('hidden');
      btnMyPlayer.textContent = currentLoginContributor
        ? `@${currentGithubLogin} ✓`
        : `@${currentGithubLogin}`;
      btnMyPlayer.title = currentLoginContributor
        ? 'Ir para o meu personagem no mapa'
        : 'Conta conectada (sem commit na main ainda)';
      void syncAuthenticatedProfile(session);
      if (shouldFocus) focusLoggedPlayer();
    } else {
      btnGithubLogin.classList.remove('hidden');
      btnMyPlayer.classList.add('hidden');
      btnGithubLogout.classList.add('hidden');
    }
  };

  btnGithubLogin.addEventListener('click', async () => {
    btnGithubLogin.disabled = true;
    btnGithubLogin.textContent = 'CONECTANDO...';
    const { error } = await signInWithGithub();
    if (error) {
      btnGithubLogin.disabled = false;
      btnGithubLogin.textContent = 'ENTRAR GITHUB';
      inspectorPanel.classList.remove('hidden');
      inspectorContent.innerHTML = `
        <div class="city-header">
          <span class="tag">LOGIN GITHUB</span>
          <h2>FALHA AO CONECTAR</h2>
        </div>
        <p id="auth-error-msg" class="pending-note"></p>
      `;
      inspectorContent.querySelector('#auth-error-msg')!.textContent = error.message;
    }
  });

  btnMyPlayer.addEventListener('click', () => focusLoggedPlayer());

  btnGithubLogout.addEventListener('click', async () => {
    await signOutGithub();
    applyAuthSession(null);
  });

  void supabase.auth.getSession().then(({ data }) => {
    applyAuthSession(data.session, Boolean(data.session));
  });

  supabase.auth.onAuthStateChange((event, session) => {
    applyAuthSession(session, event === 'SIGNED_IN');
  });

  searchInput.addEventListener('input', () => {
    searchQuery = searchInput.value;
  });

  searchInput.addEventListener('keydown', (e) => {
    if (e.key !== 'Enter') return;
    const q = searchInput.value.trim().toLowerCase();
    if (!q) return;

    const matchedDev = contributors.find(
      (c) =>
        c.name.toLowerCase().includes(q) ||
        (c.github ?? '').toLowerCase().includes(q)
    );
    if (matchedDev) {
      const city = matchedDev.cityId ? cityById.get(matchedDev.cityId) ?? null : null;
      if (city) {
        const pos = renderer.getCityWorldPosition(city.id);
        if (pos) camera.flyToWorldPoint(pos.wx, pos.wy, Math.max(camera.zoom, 2.45));
      }
      selectTarget({ kind: 'contributor', contributor: matchedDev, city });
      return;
    }

    const matchedCity: City | undefined = cities.find(
      (c) => c.name.toLowerCase().includes(q) || c.state.toLowerCase().includes(q)
    );
    if (matchedCity) {
      const pos = renderer.getCityWorldPosition(matchedCity.id);
      if (pos) camera.flyToWorldPoint(pos.wx, pos.wy, Math.max(camera.zoom, 2.25));
      selectTarget({
        kind: 'city',
        city: matchedCity,
        contributors: contributors.filter((c) => c.cityId === matchedCity.id),
      });
    }
  });

  let lastFrameTime = performance.now();
  const loop = (now: number): void => {
    const dt = Math.min(0.05, (now - lastFrameTime) / 1000);
    lastFrameTime = now;

    camera.update(dt);

    const panSpeed = 280 * dt;
    if (keysPressed.has('arrowleft') || keysPressed.has('a')) camera.panByScreenDelta(panSpeed, 0);
    if (keysPressed.has('arrowright') || keysPressed.has('d')) camera.panByScreenDelta(-panSpeed, 0);
    if (keysPressed.has('arrowup') || keysPressed.has('w')) camera.panByScreenDelta(0, panSpeed);
    if (keysPressed.has('arrowdown') || keysPressed.has('s')) camera.panByScreenDelta(0, -panSpeed);

    renderer.render(
      ctx,
      viewWidth,
      viewHeight,
      camera,
      now / 1000,
      selection,
      hovered,
      searchQuery
    );
    requestAnimationFrame(loop);
  };

  requestAnimationFrame(loop);
}

bootstrap().catch((err) => {
  console.error('Erro ao inicializar Brasil Pixel Map:', err);
});
