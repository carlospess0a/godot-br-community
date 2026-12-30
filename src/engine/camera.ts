export interface CameraState {
  x: number;
  y: number;
  zoom: number;
  minZoom: number;
  maxZoom: number;
}

export class DioramaCamera {
  public x = 0;
  public y = 0;
  public zoom = 1;
  public readonly minZoom = 0.45;
  public readonly maxZoom = 4.5;

  private readonly worldWidth: number;
  private readonly worldHeight: number;

  constructor(worldWidth: number, worldHeight: number) {
    this.worldWidth = worldWidth;
    this.worldHeight = worldHeight;
  }

  fitToViewport(viewWidth: number, viewHeight: number): void {
    if (viewWidth <= 0 || viewHeight <= 0) return;
    const padding = 0.88;
    const fitZoom = Math.min(
      (viewWidth * padding) / this.worldWidth,
      (viewHeight * padding) / this.worldHeight
    );
    this.zoom = this.clampZoom(fitZoom);
    this.x = this.worldWidth / 2;
    this.y = this.worldHeight / 2;
  }

  panByScreenDelta(dx: number, dy: number): void {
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
    const before = this.screenToWorld(screenX, screenY, viewWidth, viewHeight);
    this.zoom = this.clampZoom(this.zoom * factor);
    const after = this.screenToWorld(screenX, screenY, viewWidth, viewHeight);
    this.x += before.wx - after.wx;
    this.y += before.wy - after.wy;
    this.clampPosition();
  }

  focusWorldPoint(wx: number, wy: number, targetZoom?: number): void {
    this.x = wx;
    this.y = wy;
    if (targetZoom !== undefined) {
      this.zoom = this.clampZoom(Math.max(this.zoom, targetZoom));
    }
    this.clampPosition();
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
