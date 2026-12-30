export interface ScreenPoint {
  x: number;
  y: number;
}

export interface PinchMetrics {
  centerX: number;
  centerY: number;
  distance: number;
}

export function getPinchMetrics(a: ScreenPoint, b: ScreenPoint): PinchMetrics {
  return {
    centerX: (a.x + b.x) / 2,
    centerY: (a.y + b.y) / 2,
    distance: Math.hypot(b.x - a.x, b.y - a.y),
  };
}
