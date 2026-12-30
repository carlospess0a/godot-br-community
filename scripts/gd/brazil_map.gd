class_name BrazilMap
extends RefCounted

enum TileKind {
	DEEP_OCEAN = 0,
	SHALLOW_OCEAN = 1,
	FOREST = 2,
	CLEARED_EDGE = 3,
	CLEARED = 4,
}

const MAP_COLS := 320
const MAP_ROWS := 320
const TILE_SIZE := 8

const SECONDS_PER_TILE := 5.0
const MIN_TRAVEL_SECONDS := 30.0
const TRAIL_REGROW_SECONDS := 180.0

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

static var _cached_grid_dims := Vector2i.ZERO
static var _cached_base_tiles := PackedInt32Array()
static var _cached_img_dims := Vector2i.ZERO
static var _cached_base_image: Image = null


static func _hash_2d(x: float, y: float) -> float:
	var n := sin(x * 127.1 + y * 311.7) * 43758.5453123
	return n - floor(n)


static func compute_travel_duration_sec(from_world: Vector2, to_world: Vector2) -> float:
	var tiles_dist := from_world.distance_to(to_world) / float(TILE_SIZE)
	return maxf(MIN_TRAVEL_SECONDS, tiles_dist * SECONDS_PER_TILE)


static func format_duration(seconds: float) -> String:
	var total := maxi(0, ceili(seconds))
	var mins := total / 60
	var secs := total % 60
	if mins > 0:
		return "%dm %02ds" % [mins, secs]
	return "%ds" % secs


static func parse_iso_unix(iso_str: String) -> float:
	var s := iso_str.strip_edges()
	if s.is_empty():
		return 0.0

	var tz_offset_sec := 0
	if s.ends_with("Z"):
		s = s.substr(0, s.length() - 1)
	else:
		var plus_idx := s.rfind("+")
		var minus_idx := s.rfind("-")
		var tz_idx := maxi(plus_idx, minus_idx)
		if tz_idx > 10:
			var tz_part := s.substr(tz_idx)
			s = s.substr(0, tz_idx)
			var sign_dir := 1 if tz_part.begins_with("+") else -1
			var hhmm := tz_part.substr(1).split(":")
			if hhmm.size() >= 2:
				tz_offset_sec = sign_dir * (int(hhmm[0]) * 3600 + int(hhmm[1]) * 60)

	var dot_idx := s.find(".")
	if dot_idx != -1:
		s = s.substr(0, dot_idx)

	var base_unix := Time.get_unix_time_from_datetime_string(s)
	if base_unix <= 0:
		return 0.0
	return float(base_unix - tz_offset_sec)


static func format_unix_iso_utc(unix_sec: float) -> String:
	var dt := Time.get_datetime_dict_from_unix_time(int(roundf(unix_sec)))
	return "%04d-%02d-%02dT%02d:%02d:%02dZ" % [
		int(dt["year"]),
		int(dt["month"]),
		int(dt["day"]),
		int(dt["hour"]),
		int(dt["minute"]),
		int(dt["second"]),
	]


static func get_travel_state(contributor: Dictionary, city_by_id: Dictionary, now_unix: float) -> Dictionary:
	var base_cid = contributor.get("cityId", null)
	var base_city_id := str(base_cid) if base_cid != null else ""

	var to_cid = contributor.get("travelToCityId", null)
	var to_city_id := str(to_cid) if to_cid != null else ""
	var start_unix := parse_iso_unix(str(contributor.get("travelStartedAt", "")))
	var arrives_unix := parse_iso_unix(str(contributor.get("travelArrivesAt", "")))

	var has_trip := (
		not to_city_id.is_empty()
		and city_by_id.has(to_city_id)
		and start_unix > 0.0
		and arrives_unix > start_unix
	)

	if not has_trip:
		var static_pos := Vector2(-1.0, -1.0)
		if not base_city_id.is_empty() and city_by_id.has(base_city_id):
			var c: Dictionary = city_by_id[base_city_id]
			static_pos = BrazilGeo.lon_lat_to_grid(float(c["lon"]), float(c["lat"]), MAP_COLS, MAP_ROWS) * float(TILE_SIZE)
		return {
			"is_traveling": false,
			"has_recent_trail": false,
			"effective_city_id": base_city_id,
			"current_pos": static_pos,
			"from_pos": static_pos,
			"to_pos": static_pos,
			"to_city_id": "",
			"start_unix": 0.0,
			"arrives_unix": 0.0,
			"remaining_sec": 0.0,
			"progress": 1.0,
		}

	var dest_city: Dictionary = city_by_id[to_city_id]
	var to_pos := BrazilGeo.lon_lat_to_grid(float(dest_city["lon"]), float(dest_city["lat"]), MAP_COLS, MAP_ROWS) * float(TILE_SIZE)
	var fx := float(contributor.get("travelFromX", to_pos.x))
	var fy := float(contributor.get("travelFromY", to_pos.y))
	var from_pos := Vector2(fx, fy)

	var duration := maxf(1.0, arrives_unix - start_unix)
	var progress := clampf((now_unix - start_unix) / duration, 0.0, 1.0)
	var is_traveling := now_unix < arrives_unix
	var has_recent_trail := now_unix < (arrives_unix + TRAIL_REGROW_SECONDS)
	var current_pos := from_pos.lerp(to_pos, progress)
	var effective_city_id := base_city_id if is_traveling else to_city_id

	return {
		"is_traveling": is_traveling,
		"has_recent_trail": has_recent_trail,
		"effective_city_id": effective_city_id,
		"current_pos": current_pos,
		"from_pos": from_pos,
		"to_pos": to_pos,
		"to_city_id": to_city_id,
		"start_unix": start_unix,
		"arrives_unix": arrives_unix,
		"remaining_sec": maxf(0.0, arrives_unix - now_unix),
		"progress": progress,
	}


static func get_base_grid(cols := MAP_COLS, rows := MAP_ROWS) -> PackedInt32Array:
	if _cached_grid_dims == Vector2i(cols, rows) and _cached_base_tiles.size() == cols * rows:
		return _cached_base_tiles.duplicate()
	var grid := generate_grid(cols, rows)
	_cached_grid_dims = Vector2i(cols, rows)
	_cached_base_tiles = grid.duplicate()
	return grid


static func generate_grid(cols := MAP_COLS, rows := MAP_ROWS) -> PackedInt32Array:
	var land_mask := PackedByteArray()
	land_mask.resize(cols * rows)
	var tiles := PackedInt32Array()
	tiles.resize(cols * rows)

	var n := BrazilGeo.BRAZIL_OUTLINE.size()
	var inv_lon_span := float(cols) / (BrazilGeo.MAX_LON - BrazilGeo.MIN_LON)
	var xs := PackedFloat64Array()

	for y in range(rows):
		var lat := BrazilGeo.MAX_LAT - ((float(y) + 0.5) / float(rows)) * (BrazilGeo.MAX_LAT - BrazilGeo.MIN_LAT)
		xs.clear()
		var j := n - 1
		for i in range(n):
			var vi := BrazilGeo.BRAZIL_OUTLINE[i]
			var vj := BrazilGeo.BRAZIL_OUTLINE[j]
			if (vi.y > lat) != (vj.y > lat):
				var lon := ((vj.x - vi.x) * (lat - vi.y)) / (vj.y - vi.y + 1e-12) + vi.x
				xs.append(lon)
			j = i
		xs.sort()
		var row_offset := y * cols
		var k := 0
		while k + 1 < xs.size():
			var gx_left := (xs[k] - BrazilGeo.MIN_LON) * inv_lon_span
			var gx_right := (xs[k + 1] - BrazilGeo.MIN_LON) * inv_lon_span
			var x_start := maxi(0, int(floor(gx_left - 0.5)) + 1)
			var x_end := mini(cols - 1, int(ceil(gx_right - 0.5)) - 1)
			for x in range(x_start, x_end + 1):
				land_mask[row_offset + x] = 1
			k += 2

	var radius := 4
	var r_sq := radius * radius + 1
	for y in range(rows):
		var row_offset := y * cols
		for x in range(cols):
			var idx := row_offset + x
			if land_mask[idx] == 1:
				tiles[idx] = TileKind.FOREST
				var is_coast := (
					x == 0 or land_mask[idx - 1] == 0
					or x == cols - 1 or land_mask[idx + 1] == 0
					or y == 0 or land_mask[idx - cols] == 0
					or y == rows - 1 or land_mask[idx + cols] == 0
				)
				if is_coast:
					var ny_min := maxi(0, y - radius)
					var ny_max := mini(rows - 1, y + radius)
					var nx_min := maxi(0, x - radius)
					var nx_max := mini(cols - 1, x + radius)
					for ny in range(ny_min, ny_max + 1):
						var dy := ny - y
						var dy_sq := dy * dy
						var nrow := ny * cols
						for nx in range(nx_min, nx_max + 1):
							var dx := nx - x
							if dx * dx + dy_sq <= r_sq and land_mask[nrow + nx] == 0:
								tiles[nrow + nx] = TileKind.SHALLOW_OCEAN

	return tiles


static func apply_player_clearings(
	tiles: PackedInt32Array,
	cities: Array,
	contributors: Array,
	cols := MAP_COLS,
	rows := MAP_ROWS,
	now_unix := -1.0
) -> Dictionary:
	if now_unix < 0.0:
		now_unix = Time.get_unix_time_from_system()

	var city_by_id := {}
	for city in cities:
		city_by_id[str(city.get("id", ""))] = city

	var city_stats := {}
	var active_trails: Array[Dictionary] = []

	for contributor in contributors:
		var tstate := get_travel_state(contributor, city_by_id, now_unix)
		if bool(tstate["has_recent_trail"]):
			active_trails.append(tstate)

		var eff_cid := str(tstate["effective_city_id"])
		if eff_cid.is_empty() or not city_by_id.has(eff_cid):
			continue
		if not city_stats.has(eff_cid):
			city_stats[eff_cid] = {"count": 0, "commits": 0}
		city_stats[eff_cid]["count"] += 1
		city_stats[eff_cid]["commits"] += int(contributor.get("commits", 1))

	var clearings: Array[Dictionary] = []
	for key in city_stats.keys():
		var city: Dictionary = city_by_id[key]
		var st: Dictionary = city_stats[key]
		var gpos := BrazilGeo.lon_lat_to_grid(float(city["lon"]), float(city["lat"]), cols, rows)
		var count := int(st["count"])
		var commits := int(st["commits"])
		var radius := 6.0 + minf(7.0, float(count - 1) * 1.4 + (log(1.0 + float(commits)) / log(2.0)) * 0.85)
		clearings.append({"gx": gpos.x, "gy": gpos.y, "radius": radius})

	var total_land := 0
	var cleared_tiles := 0

	# 1. Reset land tiles to FOREST before stamping clearings
	for i in range(tiles.size()):
		var cur := tiles[i]
		if cur == TileKind.DEEP_OCEAN or cur == TileKind.SHALLOW_OCEAN:
			continue
		total_land += 1
		if cur != TileKind.FOREST:
			tiles[i] = TileKind.FOREST

	# 2. Apply permanent city clearings using tight bounding boxes
	for c in clearings:
		var gx := float(c["gx"])
		var gy := float(c["gy"])
		var r := float(c["radius"])
		var min_x := maxi(0, floori(gx - r - 2.0))
		var max_x := mini(cols - 1, ceili(gx + r + 2.0))
		var min_y := maxi(0, floori(gy - r - 2.0))
		var max_y := mini(rows - 1, ceili(gy + r + 2.0))
		for y in range(min_y, max_y + 1):
			for x in range(min_x, max_x + 1):
				var idx := y * cols + x
				var cur := tiles[idx]
				if cur == TileKind.DEEP_OCEAN or cur == TileKind.SHALLOW_OCEAN:
					continue
				var wobble := (_hash_2d(float(x) * 0.7, float(y) * 0.7) - 0.5) * 1.25
				var dist := Vector2(float(x) + 0.5 - gx, float(y) + 0.5 - gy).length() + wobble
				if dist < r - 1.35:
					tiles[idx] = TileKind.CLEARED
				elif dist < r + 0.35 and cur == TileKind.FOREST:
					tiles[idx] = TileKind.CLEARED_EDGE

	# 3. Carve temporary regrowing travel trails
	for tr in active_trails:
		var a := (tr["from_pos"] as Vector2) / float(TILE_SIZE)
		var b := (tr["to_pos"] as Vector2) / float(TILE_SIZE)
		var start_u := float(tr["start_unix"])
		var end_u := float(tr["arrives_unix"])
		var duration := maxf(1.0, end_u - start_u)
		var walked_prog := float(tr["progress"])

		var ab := b - a
		var ab_len_sq := ab.length_squared()
		var min_x := maxi(0, floori(minf(a.x, b.x)) - 3)
		var max_x := mini(cols - 1, ceili(maxf(a.x, b.x)) + 3)
		var min_y := maxi(0, floori(minf(a.y, b.y)) - 3)
		var max_y := mini(rows - 1, ceili(maxf(a.y, b.y)) + 3)

		for y in range(min_y, max_y + 1):
			for x in range(min_x, max_x + 1):
				var idx := y * cols + x
				var tile := tiles[idx]
				if tile == TileKind.DEEP_OCEAN or tile == TileKind.SHALLOW_OCEAN:
					continue

				var p := Vector2(float(x) + 0.5, float(y) + 0.5)
				var proj_t := 0.0 if ab_len_sq <= 0.0001 else clampf((p - a).dot(ab) / ab_len_sq, 0.0, 1.0)
				if proj_t > walked_prog:
					continue

				var closest := a + ab * proj_t
				var wobble := (_hash_2d(float(x) * 1.3, float(y) * 1.3) - 0.5) * 0.55
				var dist_tiles := p.distance_to(closest) + wobble
				if dist_tiles > 1.7:
					continue

				var cleared_at := start_u + proj_t * duration
				var age := now_unix - cleared_at
				if age < 0.0 or age >= TRAIL_REGROW_SECONDS:
					continue

				if age < TRAIL_REGROW_SECONDS * 0.72 and dist_tiles <= 1.25:
					tiles[idx] = TileKind.CLEARED
				elif tiles[idx] == TileKind.FOREST:
					tiles[idx] = TileKind.CLEARED_EDGE

	for i in range(tiles.size()):
		if tiles[i] == TileKind.CLEARED or tiles[i] == TileKind.CLEARED_EDGE:
			cleared_tiles += 1

	var percent := (float(cleared_tiles) / float(total_land)) * 100.0 if total_land > 0 else 0.0
	return {
		"total_land_tiles": total_land,
		"cleared_tiles": cleared_tiles,
		"cleared_percent": percent,
		"has_active_trails": active_trails.size() > 0,
	}


static func get_base_terrain_image(base_tiles: PackedInt32Array, cols := MAP_COLS, rows := MAP_ROWS, tile_size := TILE_SIZE) -> Image:
	var dims := Vector2i(cols * tile_size, rows * tile_size)
	if _cached_img_dims == dims and _cached_base_image != null:
		return _cached_base_image.duplicate()
	var img := _render_full_terrain_image(base_tiles, cols, rows, tile_size)
	_cached_img_dims = dims
	_cached_base_image = img.duplicate()
	return img


static func sync_terrain_image(
	img: Image,
	prev_tiles: PackedInt32Array,
	next_tiles: PackedInt32Array,
	cols := MAP_COLS,
	rows := MAP_ROWS,
	tile_size := TILE_SIZE
) -> bool:
	if prev_tiles.size() != next_tiles.size():
		var full := _render_full_terrain_image(next_tiles, cols, rows, tile_size)
		img.blit_rect(full, Rect2i(0, 0, full.get_width(), full.get_height()), Vector2i.ZERO)
		return true

	var changed := false
	for idx in range(next_tiles.size()):
		if prev_tiles[idx] == next_tiles[idx]:
			continue
		changed = true
		var x := idx % cols
		var y := idx / cols
		bake_tile_patch(img, next_tiles, x, y, cols, rows, tile_size)
	return changed


static func bake_tile_patch(img: Image, tiles: PackedInt32Array, x: int, y: int, cols := MAP_COLS, rows := MAP_ROWS, tile_size := TILE_SIZE) -> void:
	var idx := y * cols + x
	var tile := tiles[idx]
	var checker := (x + y) % 2 == 0
	var color := _tile_color(tile, checker)
	img.fill_rect(Rect2i(x * tile_size, y * tile_size, tile_size, tile_size), color)

	if tile >= TileKind.FOREST and y + 1 < rows:
		var below := tiles[(y + 1) * cols + x]
		if below == TileKind.DEEP_OCEAN or below == TileKind.SHALLOW_OCEAN:
			img.fill_rect(Rect2i(x * tile_size, (y + 1) * tile_size - 2, tile_size, 2), COL_SHORE_SHADOW)

	if x > 0 and x < cols - 1 and y > 0 and y < rows - 1 and (x % 2 == 1) and (y % 2 == 1):
		var seed := absf(sin(float(x) * 78.233 + float(y) * 45.164))
		if tile == TileKind.FOREST and seed > 0.34:
			_draw_forest_tree(img, x * tile_size, y * tile_size, seed)
		elif tile == TileKind.CLEARED_EDGE and seed > 0.45:
			_draw_stump(img, x * tile_size, y * tile_size)


static func bake_terrain_texture(tiles: PackedInt32Array, cols := MAP_COLS, rows := MAP_ROWS, tile_size := TILE_SIZE) -> ImageTexture:
	return ImageTexture.create_from_image(_render_full_terrain_image(tiles, cols, rows, tile_size))


static func _render_full_terrain_image(tiles: PackedInt32Array, cols := MAP_COLS, rows := MAP_ROWS, tile_size := TILE_SIZE) -> Image:
	var img := Image.create(cols * tile_size, rows * tile_size, false, Image.FORMAT_RGBA8)

	for y in range(rows):
		for x in range(cols):
			var idx := y * cols + x
			var tile := tiles[idx]
			var checker := (x + y) % 2 == 0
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

	return img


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
