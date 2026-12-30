export interface CameraState {
  x: number;
  y: number;
  zoom: number;
  minZoom: number;
  maxZoom: number;
}

interface CameraFlight {
  startX: number;
  startY: number;
  startZoom: number;
  targetX: number;
  targetY: number;
  targetZoom: number;
  elapsed: number;
  duration: number;
}

export class DioramaCamera {
  public x = 0;
  public y = 0;
  public zoom = 1;
  public readonly minZoom = 0.45;
  public readonly maxZoom = 4.5;

  private readonly worldWidth: number;
  private readonly worldHeight: number;
  private flight: CameraFlight | null = null;

  constructor(worldWidth: number, worldHeight: number) {
    this.worldWidth = worldWidth;
    this.worldHeight = worldHeight;
  }

  get isFlying(): boolean {
    return this.flight !== null;
  }

  getFitView(viewWidth: number, viewHeight: number): { x: number; y: number; zoom: number } {
    const padding = 0.88;
    const fitZoom =
      viewWidth > 0 && viewHeight > 0
        ? Math.min(
            (viewWidth * padding) / this.worldWidth,
            (viewHeight * padding) / this.worldHeight
          )
        : 1;
    return {
      x: this.worldWidth / 2,
      y: this.worldHeight / 2,
      zoom: this.clampZoom(fitZoom),
    };
  }

  fitToViewport(viewWidth: number, viewHeight: number): void {
    if (viewWidth <= 0 || viewHeight <= 0) return;
    this.flight = null;
    const fit = this.getFitView(viewWidth, viewHeight);
    this.zoom = fit.zoom;
    this.x = fit.x;
    this.y = fit.y;
  }

  flyToViewportFit(viewWidth: number, viewHeight: number, duration = 0.55): void {
    if (viewWidth <= 0 || viewHeight <= 0) return;
    const fit = this.getFitView(viewWidth, viewHeight);
    this.flyToWorldPoint(fit.x, fit.y, fit.zoom, duration);
  }

  panByScreenDelta(dx: number, dy: number): void {
    this.flight = null;
    this.x -= dx / this.zoom;
    this.y -= dy / this.zoom;
    this.clampPosition();
  }

  zoomAtScreenPoint(
    factor: number,
    screenX: number,
    screenY: number,
    viewWidth: number,
    viewHeight: number
  ): void {
    this.flight = null;
    const before = this.screenToWorld(screenX, screenY, viewWidth, viewHeight);
    this.zoom = this.clampZoom(this.zoom * factor);
    const after = this.screenToWorld(screenX, screenY, viewWidth, viewHeight);
    this.x += before.wx - after.wx;
    this.y += before.wy - after.wy;
    this.clampPosition();
  }

  focusWorldPoint(wx: number, wy: number, targetZoom?: number): void {
    this.flight = null;
    this.x = wx;
    this.y = wy;
    if (targetZoom !== undefined) {
      this.zoom = this.clampZoom(Math.max(this.zoom, targetZoom));
    }
    this.clampPosition();
  }

  flyToWorldPoint(
    wx: number,
    wy: number,
    targetZoom?: number,
    duration = 0.65
  ): void {
    const desiredZoom =
      targetZoom !== undefined ? this.clampZoom(targetZoom) : this.zoom;

    this.flight = {
      startX: this.x,
      startY: this.y,
      startZoom: this.zoom,
      targetX: wx,
      targetY: wy,
      targetZoom: desiredZoom,
      elapsed: 0,
      duration: Math.max(0.05, duration),
    };
  }

  cancelFlight(): void {
    this.flight = null;
  }

  update(dt: number): void {
    if (!this.flight) return;

    this.flight.elapsed += Math.max(0, dt);
    const rawT = Math.min(1, this.flight.elapsed / this.flight.duration);
    // Cubic ease-out for crisp yet fluid diorama glide
    const eased = 1 - Math.pow(1 - rawT, 3);

    this.x = this.flight.startX + (this.flight.targetX - this.flight.startX) * eased;
    this.y = this.flight.startY + (this.flight.targetY - this.flight.startY) * eased;
    this.zoom =
      this.flight.startZoom + (this.flight.targetZoom - this.flight.startZoom) * eased;
    this.clampPosition();

    if (rawT >= 1) {
      this.flight = null;
    }
  }

  screenToWorld(
    sx: number,
    sy: number,
    viewWidth: number,
    viewHeight: number
  ): { wx: number; wy: number } {
    return {
      wx: (sx - viewWidth / 2) / this.zoom + this.x,
      wy: (sy - viewHeight / 2) / this.zoom + this.y,
    };
  }

  worldToScreen(
    wx: number,
    wy: number,
    viewWidth: number,
    viewHeight: number
  ): { sx: number; sy: number } {
    return {
      sx: (wx - this.x) * this.zoom + viewWidth / 2,
      sy: (wy - this.y) * this.zoom + viewHeight / 2,
    };
  }

  private clampZoom(z: number): number {
    return Math.max(this.minZoom, Math.min(this.maxZoom, z));
  }

  private clampPosition(): void {
    const margin = 120;
    this.x = Math.max(-margin, Math.min(this.worldWidth + margin, this.x));
    this.y = Math.max(-margin, Math.min(this.worldHeight + margin, this.y));
  }
}
