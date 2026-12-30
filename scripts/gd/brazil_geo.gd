class_name BrazilGeo
extends RefCounted

const MIN_LON := -76.5
const MAX_LON := -32.0
const MIN_LAT := -35.8
const MAX_LAT := 7.5

const BRAZIL_OUTLINE: Array[Vector2] = [
	Vector2(-60.2, 5.25),
	Vector2(-58.4, 3.6),
	Vector2(-56.0, 2.2),
	Vector2(-54.2, 2.1),
	Vector2(-51.8, 4.1),
	Vector2(-50.0, 2.0),
	Vector2(-49.5, 0.2),
	Vector2(-48.2, -0.7),
	Vector2(-46.0, -1.1),
	Vector2(-44.1, -2.2),
	Vector2(-41.8, -2.75),
	Vector2(-38.4, -3.65),
	Vector2(-36.5, -4.9),
	Vector2(-35.1, -5.75),
	Vector2(-34.72, -7.15),
	Vector2(-34.78, -8.08),
	Vector2(-35.6, -9.65),
	Vector2(-36.9, -10.95),
	Vector2(-38.35, -13.0),
	Vector2(-38.9, -14.8),
	Vector2(-39.1, -17.6),
	Vector2(-39.7, -19.5),
	Vector2(-40.25, -20.35),
	Vector2(-40.9, -21.9),
	Vector2(-41.95, -23.0),
	Vector2(-43.1, -23.02),
	Vector2(-44.7, -23.2),
	Vector2(-46.2, -24.05),
	Vector2(-48.4, -25.6),
	Vector2(-48.4, -27.6),
	Vector2(-49.3, -29.2),
	Vector2(-50.9, -31.2),
	Vector2(-52.1, -32.2),
	Vector2(-53.35, -33.75),
	Vector2(-54.8, -32.5),
	Vector2(-57.6, -30.2),
	Vector2(-56.0, -28.2),
	Vector2(-54.5, -25.55),
	Vector2(-54.2, -24.0),
	Vector2(-55.6, -22.5),
	Vector2(-57.8, -22.1),
	Vector2(-57.9, -19.8),
	Vector2(-58.4, -17.2),
	Vector2(-60.5, -15.2),
	Vector2(-63.8, -13.5),
	Vector2(-65.4, -11.6),
	Vector2(-67.1, -10.4),
	Vector2(-69.5, -11.0),
	Vector2(-70.8, -9.8),
	Vector2(-72.9, -8.5),
	Vector2(-73.98, -7.5),
	Vector2(-72.5, -5.8),
	Vector2(-70.0, -4.2),
	Vector2(-69.4, -1.7),
	Vector2(-67.0, 1.2),
	Vector2(-64.5, 2.2),
	Vector2(-63.5, 4.1),
	Vector2(-61.5, 4.8),
]


static func lon_lat_to_grid(lon: float, lat: float, cols: int, rows: int) -> Vector2:
	var nx := (lon - MIN_LON) / (MAX_LON - MIN_LON)
	var ny := (MAX_LAT - lat) / (MAX_LAT - MIN_LAT)
	return Vector2(nx * float(cols), ny * float(rows))


static func grid_to_lon_lat(gx: float, gy: float, cols: int, rows: int) -> Vector2:
	var lon := MIN_LON + (gx / float(cols)) * (MAX_LON - MIN_LON)
	var lat := MAX_LAT - (gy / float(rows)) * (MAX_LAT - MIN_LAT)
	return Vector2(lon, lat)


static func point_in_polygon(lon: float, lat: float) -> bool:
	var inside := false
	var n := BRAZIL_OUTLINE.size()
	var j := n - 1
	for i in range(n):
		var xi := BRAZIL_OUTLINE[i].x
		var yi := BRAZIL_OUTLINE[i].y
		var xj := BRAZIL_OUTLINE[j].x
		var yj := BRAZIL_OUTLINE[j].y
		var intersects := ((yi > lat) != (yj > lat)) and (lon < ((xj - xi) * (lat - yi)) / (yj - yi + 1e-12) + xi)
		if intersects:
			inside = not inside
		j = i
	return inside
