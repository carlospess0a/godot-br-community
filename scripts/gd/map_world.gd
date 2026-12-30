class_name MapWorld
extends Node2D

signal world_stats_updated(stats: Dictionary)
signal player_arrived(contributor_id: String, city_id: String)

const WORLD_W := BrazilMap.MAP_COLS * BrazilMap.TILE_SIZE
const WORLD_H := BrazilMap.MAP_ROWS * BrazilMap.TILE_SIZE

const COL_SPARKLE := Color(0.729, 0.902, 0.992, 0.32)
const COL_DASH := Color(0.98, 0.8, 0.08, 0.65)
const COL_CHAR_SHADOW := Color(0.04, 0.05, 0.09, 0.35)
const COL_CLOUD_FILL := Color(1, 1, 1, 0.14)
const COL_MARKER_SHADOW := Color(0.06, 0.09, 0.16, 0.4)
const COL_HIGHLIGHT := Color("#facc15")
const COL_WALL := Color("#e2e8f0")
const COL_ROOF_ACTIVE := Color("#ef4444")
const COL_ROOF_CAP := Color("#f59e0b")
const COL_ROOF_TOWN := Color("#64748b")
const COL_DOOR := Color("#1e293b")
const COL_WIN_ACTIVE := Color("#fde047")
const COL_WIN_IDLE := Color("#94a3b8")
const COL_FLAG_POLE := Color("#f8fafc")
const COL_FLAG_ACTIVE := Color("#22c55e")
const COL_FLAG_IDLE := Color("#eab308")

const COL_SUN_GLOW := Color(1.0, 0.92, 0.38, 0.10)
const COL_SUN_CORE := Color("#fde047")
const COL_SUN_CENTER := Color("#fef9c3")
const COL_SUN_RAY_A := Color("#facc15")
const COL_SUN_RAY_B := Color("#fef08a")
const COL_NIGHT_GLOW := Color(0.05, 0.09, 0.25, 0.20)
const COL_MOON_CUT := Color("#0f172a")
const COL_CLOUD_OVERCAST := Color("#94a3b8")
const COL_CLOUD_LIGHT := Color("#cbd5e1")
const COL_CLOUD_WHITE := Color("#f8fafc")
const COL_CLOUD_SHADE := Color(0.06, 0.1, 0.18, 0.14)
const COL_MIST := Color(0.85, 0.92, 0.98, 0.36)
const COL_STORM_TINT := Color(0.04, 0.08, 0.2, 0.30)
const COL_RAIN_TINT := Color(0.04, 0.08, 0.2, 0.20)
const COL_STORM_CLOUD := Color("#334155")
const COL_RAIN_CLOUD := Color("#475569")
const COL_CLOUD_MID := Color("#64748b")
const COL_RAIN_A := Color("#60a5fa")
const COL_RAIN_B := Color("#93c5fd")
const COL_SPLASH := Color("#bae6fd")
const COL_LIGHTNING_FLASH := Color(1.0, 0.98, 0.75, 0.20)

var tiles := PackedInt32Array()
var terrain_texture: ImageTexture = null
var _terrain_image: Image = null
var _ocean_tile_texture: ImageTexture = null
var clearing_stats := {}
var has_active_trails := false

var _cities_ref: Array = []
var _contributors_ref: Array = []
var _city_by_id := {}
var _was_traveling := {}

var city_nodes: Array[Dictionary] = []
var contributor_nodes: Array[Dictionary] = []
var clouds: Array[Dictionary] = []

var selected_kind := ""
var selected_id := ""
var search_query := ""
var weather_by_city := {}
var _time_sec := 0.0
var _trail_rebake_accum := 0.0
var _camera_zoom := 1.0


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var ocean_img := Image.create(BrazilMap.TILE_SIZE * 2, BrazilMap.TILE_SIZE * 2, false, Image.FORMAT_RGBA8)
	for oy in range(2):
		for ox in range(2):
			var c := BrazilMap.COL_DEEP_A if (ox + oy) % 2 == 0 else BrazilMap.COL_DEEP_B
			ocean_img.fill_rect(Rect2i(ox * BrazilMap.TILE_SIZE, oy * BrazilMap.TILE_SIZE, BrazilMap.TILE_SIZE, BrazilMap.TILE_SIZE), c)
	_ocean_tile_texture = ImageTexture.create_from_image(ocean_img)
	for i in range(22):
		clouds.append({
			"x": float((i * 193) % WORLD_W),
			"y": float(60 + ((i * 131) % (WORLD_H - 120))),
			"w": float(32 + (i % 4) * 14),
			"speed": 3.5 + float(i % 3) * 1.8,
		})


func _process(delta: float) -> void:
	_time_sec += delta
	var cam := get_viewport().get_camera_2d()
	if cam != null:
		_camera_zoom = cam.zoom.x

	if has_active_trails:
		var now_unix := Time.get_unix_time_from_system()
		for node in contributor_nodes:
			var tstate := BrazilMap.get_travel_state(node["contributor"], _city_by_id, now_unix)
			node["travel"] = tstate
			if bool(tstate["is_traveling"]):
				node["pos"] = tstate["current_pos"]
			elif _was_traveling.get(str(node["contributor"].get("id", "")), false):
				var cid := str(node["contributor"].get("id", ""))
				_was_traveling[cid] = false
				player_arrived.emit(cid, str(tstate["effective_city_id"]))

		_trail_rebake_accum += delta
		if _trail_rebake_accum >= 1.0:
			_trail_rebake_accum = 0.0
			_rebake_trails_and_emit(now_unix)

	queue_redraw()


func setup_world(cities: Array, contributors: Array) -> Dictionary:
	_cities_ref = cities
	_contributors_ref = contributors
	_city_by_id.clear()
	for c in cities:
		_city_by_id[str(c["id"])] = c

	var prev_tiles := tiles.duplicate() if tiles.size() == BrazilMap.MAP_COLS * BrazilMap.MAP_ROWS else PackedInt32Array()
	tiles = BrazilMap.get_base_grid()
	var now_unix := Time.get_unix_time_from_system()
	clearing_stats = BrazilMap.apply_player_clearings(tiles, cities, contributors, BrazilMap.MAP_COLS, BrazilMap.MAP_ROWS, now_unix)
	_sync_terrain_texture(prev_tiles)
	has_active_trails = bool(clearing_stats.get("has_active_trails", false))
	_trail_rebake_accum = 0.0

	var by_city := {}
	var travelers: Array[Dictionary] = []

	for c in contributors:
		var cid_key := str(c.get("id", ""))
		var tstate := BrazilMap.get_travel_state(c, _city_by_id, now_unix)
		_was_traveling[cid_key] = bool(tstate["is_traveling"])

		if bool(tstate["is_traveling"]):
			travelers.append({"contributor": c, "travel": tstate})
			continue

		var eff_cid := str(tstate["effective_city_id"])
		if eff_cid.is_empty() or not _city_by_id.has(eff_cid):
			continue
		if not by_city.has(eff_cid):
			by_city[eff_cid] = []
		by_city[eff_cid].append({"contributor": c, "travel": tstate})

	city_nodes.clear()
	contributor_nodes.clear()

	for city in cities:
		var gpos := BrazilGeo.lon_lat_to_grid(float(city["lon"]), float(city["lat"]), BrazilMap.MAP_COLS, BrazilMap.MAP_ROWS)
		var world_pos := gpos * float(BrazilMap.TILE_SIZE)
		var entries: Array = by_city.get(str(city["id"]), [])
		var members := []
		for e in entries:
			members.append(e["contributor"])

		city_nodes.append({
			"city": city,
			"id": str(city["id"]),
			"name_lower": str(city.get("name", "")).to_lower(),
			"state_lower": str(city.get("state", "")).to_lower(),
			"pos": world_pos,
			"contributors": members,
		})

		var count := entries.size()
		for idx in range(count):
			var angle := -PI * 0.5 if count == 1 else (float(idx) / float(count)) * TAU - PI * 0.5
			var radius := 11.0 if count == 1 else 16.0 + float(idx / 6) * 10.0
			var cpos := world_pos + Vector2(cos(angle) * radius, sin(angle) * radius + 4.0)
			var contrib: Dictionary = entries[idx]["contributor"]
			var tex := PixelSprites.create_character_texture(contrib.get("appearance", {}), 1, false)
			contributor_nodes.append({
				"contributor": contrib,
				"id": str(contrib.get("id", "")),
				"name_lower": str(contrib.get("name", "")).to_lower(),
				"gh_lower": str(contrib.get("github", "")).to_lower(),
				"city": city,
				"pos": cpos,
				"travel": entries[idx]["travel"],
				"tex": tex,
				"tex_hl": PixelSprites.create_character_texture(contrib.get("appearance", {}), 1, true),
				"tex_size": tex.get_size(),
			})

	for tr in travelers:
		var contrib: Dictionary = tr["contributor"]
		var tstate: Dictionary = tr["travel"]
		var dest_city: Dictionary = _city_by_id.get(str(tstate["to_city_id"]), {})
		var tex := PixelSprites.create_character_texture(contrib.get("appearance", {}), 1, false)
		contributor_nodes.append({
			"contributor": contrib,
			"id": str(contrib.get("id", "")),
			"name_lower": str(contrib.get("name", "")).to_lower(),
			"gh_lower": str(contrib.get("github", "")).to_lower(),
			"city": dest_city,
			"pos": tstate["current_pos"],
			"travel": tstate,
			"tex": tex,
			"tex_hl": PixelSprites.create_character_texture(contrib.get("appearance", {}), 1, true),
			"tex_size": tex.get_size(),
		})

	contributor_nodes.sort_custom(func(a, b): return a["pos"].y < b["pos"].y)
	queue_redraw()
	return clearing_stats


func set_weather(data: Dictionary) -> void:
	weather_by_city = data
	queue_redraw()


func _sync_terrain_texture(prev_tiles: PackedInt32Array) -> void:
	if _terrain_image == null or terrain_texture == null:
		var base_tiles := BrazilMap.get_base_grid()
		_terrain_image = BrazilMap.get_base_terrain_image(base_tiles)
		BrazilMap.sync_terrain_image(_terrain_image, base_tiles, tiles)
		terrain_texture = ImageTexture.create_from_image(_terrain_image)
		return
	if BrazilMap.sync_terrain_image(_terrain_image, prev_tiles, tiles):
		terrain_texture.update(_terrain_image)


func _rebake_trails_and_emit(now_unix: float) -> void:
	var prev_tiles := tiles.duplicate()
	clearing_stats = BrazilMap.apply_player_clearings(tiles, _cities_ref, _contributors_ref, BrazilMap.MAP_COLS, BrazilMap.MAP_ROWS, now_unix)
	_sync_terrain_texture(prev_tiles)
	has_active_trails = bool(clearing_stats.get("has_active_trails", false))
	world_stats_updated.emit(clearing_stats)


func get_city_world_position(city_id: String) -> Vector2:
	for node in city_nodes:
		if str(node["city"]["id"]) == city_id:
			return node["pos"]
	return Vector2(-1, -1)


func get_contributor_world_position(contributor_id: String) -> Vector2:
	for node in contributor_nodes:
		if str(node["contributor"].get("id", "")) == contributor_id:
			return node["pos"]
	return Vector2(-1, -1)


func get_visible_city_labels(cam_zoom := -1.0) -> Array[Dictionary]:
	var z := _camera_zoom if cam_zoom < 0.0 else cam_zoom
	var result: Array[Dictionary] = []
	var q := search_query.strip_edges().to_lower()
	for node in city_nodes:
		var city: Dictionary = node["city"]
		var members: Array = node["contributors"]
		var is_sel := selected_kind == "city" and selected_id == str(node["id"])
		var has_members := members.size() > 0
		var matches := not q.is_empty() and (str(node["name_lower"]).contains(q) or str(node["state_lower"]).contains(q))
		if is_sel or has_members or matches or z >= 0.72:
			var label := "%s (%d)" % [str(city["name"]), members.size()] if has_members else str(city["name"])
			var w: Dictionary = weather_by_city.get(str(city["id"]), {})
			if not w.is_empty():
				var temp_i := roundi(float(w.get("temp_c", 0.0)))
				if is_sel or z >= 1.15:
					label = "%s • %d°C %s" % [label, temp_i, str(w.get("short", ""))]
				else:
					label = "%s • %d°C" % [label, temp_i]
			var y_offset := -29.0 if has_members else -14.0
			result.append({
				"text": label,
				"world_pos": node["pos"] + Vector2(0.0, y_offset),
				"has_members": has_members,
				"is_selected": is_sel or matches,
			})

	# Traveling player badges
	for node in contributor_nodes:
		var tstate: Dictionary = node.get("travel", {})
		if not bool(tstate.get("is_traveling", false)):
			continue
		var contrib: Dictionary = node["contributor"]
		var dest_city: Dictionary = node.get("city", {})
		var rem := BrazilMap.format_duration(float(tstate.get("remaining_sec", 0.0)))
		var dest_name := str(dest_city.get("name", ""))
		result.append({
			"text": "%s -> %s (%s)" % [str(contrib.get("name", "")), dest_name, rem],
			"world_pos": (node["pos"] as Vector2) + Vector2(0.0, -20.0),
			"has_members": true,
			"is_selected": true,
		})

	return result


func pick_at_world_pos(world_pos: Vector2) -> Dictionary:
	var char_radius := maxf(11.0, 14.0 / sqrt(maxf(_camera_zoom, 0.2)))
	for i in range(contributor_nodes.size() - 1, -1, -1):
		var node: Dictionary = contributor_nodes[i]
		var center: Vector2 = node["pos"] - Vector2(0.0, 7.0)
		if world_pos.distance_to(center) <= char_radius:
			return {"kind": "contributor", "contributor": node["contributor"], "city": node["city"]}

	var city_radius := maxf(11.0, 13.0 / sqrt(maxf(_camera_zoom, 0.2)))
	for i in range(city_nodes.size() - 1, -1, -1):
		var cnode: Dictionary = city_nodes[i]
		if world_pos.distance_to(cnode["pos"]) <= city_radius:
			return {"kind": "city", "city": cnode["city"], "contributors": cnode["contributors"]}

	return {}


func _draw() -> void:
	if _ocean_tile_texture != null:
		draw_texture_rect(_ocean_tile_texture, Rect2(-1600, -1600, WORLD_W + 3200, WORLD_H + 3200), true)
	else:
		draw_rect(Rect2(-1600, -1600, WORLD_W + 3200, WORLD_H + 3200), BrazilMap.COL_DEEP_A)

	if terrain_texture != null:
		draw_texture(terrain_texture, Vector2.ZERO)

	if tiles.size() == BrazilMap.MAP_COLS * BrazilMap.MAP_ROWS:
		var sparkle_step := int(floor(_time_sec * 2.0))
		for i in range(84):
			var gx := ((i * 59 + sparkle_step * 3) % (BrazilMap.MAP_COLS - 4)) + 2
			var gy := ((i * 83) % (BrazilMap.MAP_ROWS - 4)) + 2
			var t := tiles[gy * BrazilMap.MAP_COLS + gx]
			if t == BrazilMap.TileKind.DEEP_OCEAN or t == BrazilMap.TileKind.SHALLOW_OCEAN:
				draw_rect(Rect2(gx * BrazilMap.TILE_SIZE, gy * BrazilMap.TILE_SIZE, 3, 1), COL_SPARKLE)

	var q := search_query.strip_edges().to_lower()

	# Planned path ahead for active travelers
	if has_active_trails:
		for node in contributor_nodes:
			var tstate: Dictionary = node.get("travel", {})
			if bool(tstate.get("is_traveling", false)):
				draw_dashed_line(node["pos"], tstate["to_pos"], COL_DASH, 1.5, 4.0)

	for node in city_nodes:
		var city: Dictionary = node["city"]
		var pos: Vector2 = node["pos"]
		var has_members := (node["contributors"] as Array).size() > 0
		var is_sel := selected_kind == "city" and selected_id == str(node["id"])
		var matches := not q.is_empty() and (str(node["name_lower"]).contains(q) or str(node["state_lower"]).contains(q))
		_draw_city_marker(pos, bool(city.get("isCapital", false)), has_members, is_sel or matches)

	var idle_frame := int(floor(_time_sec * 2.2))
	var walk_frame := int(floor(_time_sec * 6.0))
	if has_active_trails:
		contributor_nodes.sort_custom(func(a, b): return a["pos"].y < b["pos"].y)

	for node in contributor_nodes:
		var pos: Vector2 = node["pos"]
		var tstate: Dictionary = node.get("travel", {})
		var is_walking := bool(tstate.get("is_traveling", false))
		var name_lower := str(node["name_lower"])
		var gh_lower := str(node["gh_lower"])
		var is_sel := selected_kind == "contributor" and selected_id == str(node["id"])
		var matches := not q.is_empty() and (name_lower.contains(q) or gh_lower.contains(q))
		var hl := is_sel or matches or is_walking
		var tex: Texture2D = node["tex_hl"] if hl else node["tex"]
		var frame := walk_frame if is_walking else (idle_frame + name_lower.length())
		var bounce := -1.5 if (is_walking and frame % 2 == 1) else (-1.0 if (not is_walking and frame % 2 == 1) else 0.0)

		draw_rect(Rect2(pos.x - 4, pos.y - 1, 8, 2), COL_CHAR_SHADOW)
		var tex_size: Vector2 = node["tex_size"]
		draw_texture(tex, Vector2(roundf(pos.x - tex_size.x * 0.5), roundf(pos.y - tex_size.y + bounce)))

	if not weather_by_city.is_empty():
		for idx in range(city_nodes.size()):
			var cnode: Dictionary = city_nodes[idx]
			var w: Dictionary = weather_by_city.get(str(cnode["id"]), {})
			if not w.is_empty():
				_draw_city_weather(cnode["pos"], w, idx)

	for c in clouds:
		var cx := fmod(float(c["x"]) + _time_sec * float(c["speed"]), float(WORLD_W) + 60.0) - 30.0
		var cy := float(c["y"])
		var cw := float(c["w"])
		draw_rect(Rect2(roundf(cx), roundf(cy), cw, 6), COL_CLOUD_FILL)
		draw_rect(Rect2(roundf(cx + 4), roundf(cy - 3), cw - 8, 3), COL_CLOUD_FILL)


func _draw_city_marker(pos: Vector2, is_capital: bool, has_contributors: bool, highlight: bool) -> void:
	var px := roundf(pos.x)
	var py := roundf(pos.y)
	draw_rect(Rect2(px - 6, py - 2, 12, 5), COL_MARKER_SHADOW)
	if highlight:
		draw_rect(Rect2(px - 6, py - 7, 12, 9), COL_HIGHLIGHT)
	draw_rect(Rect2(px - 4, py - 3, 8, 4), COL_WALL)
	var roof := COL_ROOF_ACTIVE if has_contributors else (COL_ROOF_CAP if is_capital else COL_ROOF_TOWN)
	draw_rect(Rect2(px - 5, py - 5, 10, 2), roof)
	draw_rect(Rect2(px - 3, py - 6, 6, 1), roof)
	draw_rect(Rect2(px - 1, py - 1, 2, 2), COL_DOOR)
	var win := COL_WIN_ACTIVE if has_contributors else COL_WIN_IDLE
	draw_rect(Rect2(px - 3, py - 2, 1, 1), win)
	draw_rect(Rect2(px + 2, py - 2, 1, 1), win)
	if is_capital:
		draw_rect(Rect2(px + 3, py - 10, 1, 5), COL_FLAG_POLE)
		draw_rect(Rect2(px + 4, py - 10, 3, 2), COL_FLAG_ACTIVE if has_contributors else COL_FLAG_IDLE)


func _draw_city_weather(pos: Vector2, weather: Dictionary, seed_idx: int) -> void:
	var px := roundf(pos.x)
	var py := roundf(pos.y)
	var kind := str(weather.get("kind", "clear"))
	var wmo := int(weather.get("wmo", 0))
	var is_day := int(weather.get("is_day", 1))

	if kind == "clear":
		if is_day == 1:
			draw_rect(Rect2(px - 10, py - 10, 20, 18), COL_SUN_GLOW)
			var sx := px + 8.0
			var sy := py - 14.0
			draw_rect(Rect2(sx - 1, sy - 1, 3, 3), COL_SUN_CORE)
			draw_rect(Rect2(sx, sy, 1, 1), COL_SUN_CENTER)
			var pulse := int(floor(_time_sec * 2.5 + float(seed_idx))) % 2
			if pulse == 0:
				draw_rect(Rect2(sx, sy - 3, 1, 1), COL_SUN_RAY_A)
				draw_rect(Rect2(sx, sy + 3, 1, 1), COL_SUN_RAY_A)
				draw_rect(Rect2(sx - 3, sy, 1, 1), COL_SUN_RAY_A)
				draw_rect(Rect2(sx + 3, sy, 1, 1), COL_SUN_RAY_A)
			else:
				draw_rect(Rect2(sx - 2, sy - 2, 1, 1), COL_SUN_RAY_B)
				draw_rect(Rect2(sx + 2, sy - 2, 1, 1), COL_SUN_RAY_B)
				draw_rect(Rect2(sx - 2, sy + 2, 1, 1), COL_SUN_RAY_B)
				draw_rect(Rect2(sx + 2, sy + 2, 1, 1), COL_SUN_RAY_B)
		else:
			draw_rect(Rect2(px - 10, py - 10, 20, 18), COL_NIGHT_GLOW)
			draw_rect(Rect2(px + 7, py - 14, 3, 3), COL_WALL)
			draw_rect(Rect2(px + 9, py - 14, 1, 2), COL_MOON_CUT)
			if int(floor(_time_sec * 2.0 + float(seed_idx))) % 2 == 0:
				draw_rect(Rect2(px - 8, py - 12, 1, 1), COL_SUN_RAY_B)
		return

	if kind == "cloudy":
		var drift := roundf(sin(_time_sec * 0.9 + float(seed_idx)) * 2.0)
		var main_col := COL_CLOUD_OVERCAST if wmo == 3 else COL_CLOUD_LIGHT
		var top_col := COL_CLOUD_LIGHT if wmo == 3 else COL_CLOUD_WHITE
		if wmo == 3:
			draw_rect(Rect2(px - 10, py - 10, 20, 18), COL_CLOUD_SHADE)
		draw_rect(Rect2(px - 6 + drift, py - 15, 12, 3), main_col)
		draw_rect(Rect2(px - 4 + drift, py - 17, 7, 2), top_col)
		return

	if kind == "fog":
		var drift := roundf(sin(_time_sec * 0.7 + float(seed_idx)) * 2.5)
		draw_rect(Rect2(px - 10 + drift, py - 7, 16, 2), COL_MIST)
		draw_rect(Rect2(px - 7 - drift, py - 2, 18, 2), COL_MIST)
		draw_rect(Rect2(px - 9 + drift * 0.5, py + 3, 14, 2), COL_MIST)
		return

	var is_storm := (kind == "storm")
	var heavy := is_storm or (wmo in [63, 65, 66, 67, 81, 82])
	draw_rect(Rect2(px - 11, py - 10, 22, 18), COL_STORM_TINT if is_storm else COL_RAIN_TINT)

	var cloud_dark := COL_STORM_CLOUD if is_storm else COL_RAIN_CLOUD
	var cloud_top := COL_RAIN_CLOUD if is_storm else COL_CLOUD_MID
	draw_rect(Rect2(px - 7, py - 16, 14, 3), cloud_dark)
	draw_rect(Rect2(px - 4, py - 18, 8, 2), cloud_top)

	var drop_count := 8 if is_storm else (7 if heavy else 5)
	for d in range(drop_count):
		var phase := fmod(_time_sec * 24.0 + float(seed_idx * 5 + d * 4), 16.0)
		var dx := px - 7.0 + float((d * 5 + seed_idx) % 14) - phase * 0.16
		var dy := py - 12.0 + phase
		var drop_col := COL_RAIN_A if (d % 2 == 0) else COL_RAIN_B
		draw_rect(Rect2(roundf(dx), roundf(dy), 1.0, 2.5), drop_col)
		if phase > 13.5:
			draw_rect(Rect2(roundf(dx - 0.5), roundf(py - 12.0 + 15.5), 2.0, 1.0), COL_SPLASH)

	if is_storm:
		var flash_phase := fmod(_time_sec + float(seed_idx) * 1.37, 3.6)
		if flash_phase < 0.14:
			draw_rect(Rect2(px - 10, py - 10, 20, 18), COL_LIGHTNING_FLASH)
			draw_rect(Rect2(px, py - 13, 1, 3), COL_SUN_RAY_B)
			draw_rect(Rect2(px - 1, py - 10, 3, 1), COL_SUN_RAY_B)
			draw_rect(Rect2(px + 1, py - 9, 1, 3), COL_SUN_RAY_B)
