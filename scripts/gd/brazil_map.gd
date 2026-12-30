class_name BrazilMap
extends RefCounted

enum TileKind {
	DEEP_OCEAN = 0,
	SHALLOW_OCEAN = 1,
	FOREST = 2,
	CLEARED_EDGE = 3,
	CLEARED = 4,
}

const MAP_COLS := 160
const MAP_ROWS := 160
const TILE_SIZE := 8

const COL_DEEP_A := Color("#0d2b45")
const COL_DEEP_B := Color("#103554")
const COL_SHALLOW_A := Color("#1d5b8c")
const COL_SHALLOW_B := Color("#256fa8")
const COL_FOREST_A := Color("#1b7a3d")
const COL_FOREST_B := Color("#166833")
const COL_EDGE_A := Color("#6e853c")
const COL_EDGE_B := Color("#5e7332")
const COL_CLEARED_A := Color("#c79f62")
const COL_CLEARED_B := Color("#b89054")
const COL_SHORE_SHADOW := Color("#0f172a")


static func _hash_2d(x: float, y: float) -> float:
	var n := sin(x * 127.1 + y * 311.7) * 43758.5453123
	return n - floor(n)


static func generate_grid(cols := MAP_COLS, rows := MAP_ROWS) -> PackedInt32Array:
	var land_mask := PackedByteArray()
	land_mask.resize(cols * rows)
	var tiles := PackedInt32Array()
	tiles.resize(cols * rows)

	for y in range(rows):
		for x in range(cols):
			var ll := BrazilGeo.grid_to_lon_lat(float(x) + 0.5, float(y) + 0.5, cols, rows)
			if BrazilGeo.point_in_polygon(ll.x, ll.y):
				land_mask[y * cols + x] = 1

	for y in range(rows):
		for x in range(cols):
			var idx := y * cols + x
			if land_mask[idx] == 1:
				tiles[idx] = TileKind.FOREST
			else:
				tiles[idx] = TileKind.SHALLOW_OCEAN if _has_neighbor_land(land_mask, x, y, cols, rows, 3) else TileKind.DEEP_OCEAN

	return tiles


static func apply_player_clearings(
	tiles: PackedInt32Array,
	cities: Array,
	contributors: Array,
	cols := MAP_COLS,
	rows := MAP_ROWS
) -> Dictionary:
	var city_by_id := {}
	for city in cities:
		city_by_id[str(city.get("id", ""))] = city

	var city_stats := {}
	for contributor in contributors:
		var cid = contributor.get("cityId", null)
		if cid == null or not city_by_id.has(str(cid)):
			continue
		var key := str(cid)
		if not city_stats.has(key):
			city_stats[key] = {"count": 0, "commits": 0}
		city_stats[key]["count"] += 1
		city_stats[key]["commits"] += int(contributor.get("commits", 1))

	var clearings: Array[Dictionary] = []
	for key in city_stats.keys():
		var city: Dictionary = city_by_id[key]
		var st: Dictionary = city_stats[key]
		var gpos := BrazilGeo.lon_lat_to_grid(float(city["lon"]), float(city["lat"]), cols, rows)
		var count := int(st["count"])
		var commits := int(st["commits"])
		var radius := 4.4 + minf(5.5, float(count - 1) * 1.1 + (log(1.0 + float(commits)) / log(2.0)) * 0.65)
		clearings.append({"gx": gpos.x, "gy": gpos.y, "radius": radius})

	var total_land := 0
	var cleared_tiles := 0

	for y in range(rows):
		for x in range(cols):
			var idx := y * cols + x
			var cur := tiles[idx]
			if cur == TileKind.DEEP_OCEAN or cur == TileKind.SHALLOW_OCEAN:
				continue
			total_land += 1
			var next_tile := TileKind.FOREST

			for c in clearings:
				var wobble := (_hash_2d(float(x) * 0.7, float(y) * 0.7) - 0.5) * 1.1
				var dist := Vector2(float(x) + 0.5 - float(c["gx"]), float(y) + 0.5 - float(c["gy"])).length() + wobble
				var r := float(c["radius"])
				if dist < r - 1.15:
					next_tile = TileKind.CLEARED
					break
				elif dist < r + 0.25:
					next_tile = TileKind.CLEARED_EDGE

			tiles[idx] = next_tile
			if next_tile == TileKind.CLEARED or next_tile == TileKind.CLEARED_EDGE:
				cleared_tiles += 1

	var percent := (float(cleared_tiles) / float(total_land)) * 100.0 if total_land > 0 else 0.0
	return {
		"total_land_tiles": total_land,
		"cleared_tiles": cleared_tiles,
		"cleared_percent": percent,
	}


static func bake_terrain_texture(tiles: PackedInt32Array, cols := MAP_COLS, rows := MAP_ROWS, tile_size := TILE_SIZE) -> ImageTexture:
	var img := Image.create(cols * tile_size, rows * tile_size, false, Image.FORMAT_RGBA8)

	for y in range(rows):
		for x in range(cols):
			var idx := y * cols + x
			var tile := tiles[idx]
			var checker := (x + y) % 2 == 0
			var edge_dist := mini(mini(x, cols - 1 - x), mini(y, rows - 1 - y))
			if tile == TileKind.DEEP_OCEAN and edge_dist < 8:
				checker = true
			var color := _tile_color(tile, checker)
			img.fill_rect(Rect2i(x * tile_size, y * tile_size, tile_size, tile_size), color)

			if tile >= TileKind.FOREST and y + 1 < rows:
				var below := tiles[(y + 1) * cols + x]
				if below == TileKind.DEEP_OCEAN or below == TileKind.SHALLOW_OCEAN:
					img.fill_rect(Rect2i(x * tile_size, (y + 1) * tile_size - 2, tile_size, 2), COL_SHORE_SHADOW)

	for y in range(1, rows - 1, 2):
		for x in range(1, cols - 1, 2):
			var tile := tiles[y * cols + x]
			var seed := absf(sin(float(x) * 78.233 + float(y) * 45.164))
			if tile == TileKind.FOREST and seed > 0.34:
				_draw_forest_tree(img, x * tile_size, y * tile_size, seed)
			elif tile == TileKind.CLEARED_EDGE and seed > 0.45:
				_draw_stump(img, x * tile_size, y * tile_size)

	return ImageTexture.create_from_image(img)


static func _tile_color(tile: int, checker: bool) -> Color:
	match tile:
		TileKind.DEEP_OCEAN:
			return COL_DEEP_A if checker else COL_DEEP_B
		TileKind.SHALLOW_OCEAN:
			return COL_SHALLOW_A if checker else COL_SHALLOW_B
		TileKind.FOREST:
			return COL_FOREST_A if checker else COL_FOREST_B
		TileKind.CLEARED_EDGE:
			return COL_EDGE_A if checker else COL_EDGE_B
		TileKind.CLEARED:
			return COL_CLEARED_A if checker else COL_CLEARED_B
		_:
			return COL_DEEP_A


static func _draw_forest_tree(img: Image, px: int, py: int, seed: float) -> void:
	img.fill_rect(Rect2i(px + 3, py + 5, 2, 3), Color("#3b2313"))
	var canopy := Color("#14532d") if seed > 0.5 else Color("#166534")
	var top := Color("#4ade80") if seed > 0.78 else Color("#22c55e")
	img.fill_rect(Rect2i(px + 1, py + 1, 6, 4), canopy)
	img.fill_rect(Rect2i(px + 2, py, 4, 2), top)


static func _draw_stump(img: Image, px: int, py: int) -> void:
	img.fill_rect(Rect2i(px + 2, py + 4, 4, 3), Color("#5c3a21"))
	img.fill_rect(Rect2i(px + 2, py + 3, 4, 1), Color("#e2b878"))


static func _has_neighbor_land(mask: PackedByteArray, x: int, y: int, cols: int, rows: int, radius: int) -> bool:
	for dy in range(-radius, radius + 1):
		for dx in range(-radius, radius + 1):
			if dx * dx + dy * dy > radius * radius + 1:
				continue
			var nx := x + dx
			var ny := y + dy
			if nx >= 0 and ny >= 0 and nx < cols and ny < rows:
				if mask[ny * cols + nx] == 1:
					return true
	return false
