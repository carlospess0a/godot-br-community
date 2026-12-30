class_name MapWorld
extends Node2D

const WORLD_W := BrazilMap.MAP_COLS * BrazilMap.TILE_SIZE
const WORLD_H := BrazilMap.MAP_ROWS * BrazilMap.TILE_SIZE

var tiles := PackedInt32Array()
var terrain_texture: ImageTexture = null
var clearing_stats := {}

var city_nodes: Array[Dictionary] = []
var contributor_nodes: Array[Dictionary] = []
var clouds: Array[Dictionary] = []

var selected_kind := ""
var selected_id := ""
var search_query := ""
var _time_sec := 0.0
var _camera_zoom := 1.0


func _ready() -> void:
	for i in range(12):
		clouds.append({
			"x": float((i * 137) % WORLD_W),
			"y": float(40 + ((i * 97) % (WORLD_H - 80))),
			"w": float(24 + (i % 4) * 10),
			"speed": 3.0 + float(i % 3) * 1.8,
		})


func _process(delta: float) -> void:
	_time_sec += delta
	var cam := get_viewport().get_camera_2d()
	if cam != null:
		_camera_zoom = cam.zoom.x
	queue_redraw()


func setup_world(cities: Array, contributors: Array) -> Dictionary:
	tiles = BrazilMap.generate_grid()
	clearing_stats = BrazilMap.apply_player_clearings(tiles, cities, contributors)
	terrain_texture = BrazilMap.bake_terrain_texture(tiles)

	var by_city := {}
	for c in contributors:
		var cid = c.get("cityId", null)
		if cid == null:
			continue
		var key := str(cid)
		if not by_city.has(key):
			by_city[key] = []
		by_city[key].append(c)

	city_nodes.clear()
	contributor_nodes.clear()

	for city in cities:
		var gpos := BrazilGeo.lon_lat_to_grid(float(city["lon"]), float(city["lat"]), BrazilMap.MAP_COLS, BrazilMap.MAP_ROWS)
		var world_pos := gpos * float(BrazilMap.TILE_SIZE)
		var members: Array = by_city.get(str(city["id"]), [])
		city_nodes.append({
			"city": city,
			"pos": world_pos,
			"contributors": members,
		})

		var count := members.size()
		for idx in range(count):
			var angle := -PI * 0.5 if count == 1 else (float(idx) / float(count)) * TAU - PI * 0.5
			var radius := 10.0 if count == 1 else 14.0 + float(idx / 6) * 8.0
			var cpos := world_pos + Vector2(cos(angle) * radius, sin(angle) * radius + 4.0)
			var contrib: Dictionary = members[idx]
			contributor_nodes.append({
				"contributor": contrib,
				"city": city,
				"pos": cpos,
				"tex": PixelSprites.create_character_texture(contrib.get("appearance", {}), 1, false),
				"tex_hl": PixelSprites.create_character_texture(contrib.get("appearance", {}), 1, true),
			})

	contributor_nodes.sort_custom(func(a, b): return a["pos"].y < b["pos"].y)
	queue_redraw()
	return clearing_stats


func get_city_world_position(city_id: String) -> Vector2:
	for node in city_nodes:
		if str(node["city"]["id"]) == city_id:
			return node["pos"]
	return Vector2(-1, -1)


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
	if terrain_texture != null:
		draw_texture(terrain_texture, Vector2.ZERO)

	# Ocean sparkles
	if tiles.size() == BrazilMap.MAP_COLS * BrazilMap.MAP_ROWS:
		var sparkle_step := int(floor(_time_sec * 2.0))
		var sparkle_col := Color(0.729, 0.902, 0.992, 0.32)
		for i in range(48):
			var gx := ((i * 37 + sparkle_step * 3) % (BrazilMap.MAP_COLS - 4)) + 2
			var gy := ((i * 53) % (BrazilMap.MAP_ROWS - 4)) + 2
			var t := tiles[gy * BrazilMap.MAP_COLS + gx]
			if t == BrazilMap.TileKind.DEEP_OCEAN or t == BrazilMap.TileKind.SHALLOW_OCEAN:
				draw_rect(Rect2(gx * BrazilMap.TILE_SIZE, gy * BrazilMap.TILE_SIZE, 3, 1), sparkle_col)

	var q := search_query.strip_edges().to_lower()

	# Cities
	for node in city_nodes:
		var city: Dictionary = node["city"]
		var pos: Vector2 = node["pos"]
		var has_members := (node["contributors"] as Array).size() > 0
		var is_sel := selected_kind == "city" and selected_id == str(city["id"])
		var matches := not q.is_empty() and (str(city["name"]).to_lower().contains(q) or str(city["state"]).to_lower().contains(q))
		_draw_city_marker(pos, bool(city.get("isCapital", false)), has_members, is_sel or matches)

	# Contributor pixel characters
	var anim_frame := int(floor(_time_sec * 2.2))
	for node in contributor_nodes:
		var contrib: Dictionary = node["contributor"]
		var pos: Vector2 = node["pos"]
		var cname := str(contrib.get("name", ""))
		var cgh := str(contrib.get("github", ""))
		var is_sel := selected_kind == "contributor" and selected_id == str(contrib["id"])
		var matches := not q.is_empty() and (cname.to_lower().contains(q) or cgh.to_lower().contains(q))
		var hl := is_sel or matches
		var tex: Texture2D = node["tex_hl"] if hl else node["tex"]
		var bounce := -1.0 if ((anim_frame + cname.length()) % 2 == 1) else 0.0

		draw_rect(Rect2(pos.x - 4, pos.y - 1, 8, 2), Color(0.04, 0.05, 0.09, 0.35))
		var tex_size := tex.get_size()
		draw_texture(tex, Vector2(roundf(pos.x - tex_size.x * 0.5), roundf(pos.y - tex_size.y + bounce)))

	# City labels
	var font := ThemeDB.fallback_font
	for node in city_nodes:
		var city: Dictionary = node["city"]
		var pos: Vector2 = node["pos"]
		var members: Array = node["contributors"]
		var is_sel := selected_kind == "city" and selected_id == str(city["id"])
		var has_members := members.size() > 0
		if not (is_sel or has_members or _camera_zoom >= 1.45):
			continue
		var label := "%s (%d)" % [str(city["name"]), members.size()] if has_members else str(city["name"])
		var font_size := 8
		var sz := font.get_string_size(label, HORIZONTAL_ALIGNMENT_CENTER, -1, font_size)
		var ly := pos.y - 14.0
		draw_rect(Rect2(pos.x - sz.x * 0.5 - 3, ly - sz.y, sz.x + 6, sz.y + 3), Color(0.06, 0.09, 0.16, 0.86))
		draw_string(font, Vector2(pos.x - sz.x * 0.5, ly - 1), label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color("#fde047") if has_members else Color("#f8fafc"))

	# Drifting pixel clouds
	for c in clouds:
		var cx := fmod(float(c["x"]) + _time_sec * float(c["speed"]), float(WORLD_W) + 60.0) - 30.0
		var cy := float(c["y"])
		var cw := float(c["w"])
		draw_rect(Rect2(roundf(cx), roundf(cy), cw, 6), Color(1, 1, 1, 0.14))
		draw_rect(Rect2(roundf(cx + 4), roundf(cy - 3), cw - 8, 3), Color(1, 1, 1, 0.14))


func _draw_city_marker(pos: Vector2, is_capital: bool, has_contributors: bool, highlight: bool) -> void:
	var px := roundf(pos.x)
	var py := roundf(pos.y)
	draw_rect(Rect2(px - 6, py - 2, 12, 5), Color(0.06, 0.09, 0.16, 0.4))
	if highlight:
		draw_rect(Rect2(px - 6, py - 7, 12, 9), Color("#facc15"))
	draw_rect(Rect2(px - 4, py - 3, 8, 4), Color("#e2e8f0"))
	var roof := Color("#ef4444") if has_contributors else (Color("#f59e0b") if is_capital else Color("#64748b"))
	draw_rect(Rect2(px - 5, py - 5, 10, 2), roof)
	draw_rect(Rect2(px - 3, py - 6, 6, 1), roof)
	draw_rect(Rect2(px - 1, py - 1, 2, 2), Color("#1e293b"))
	var win := Color("#fde047") if has_contributors else Color("#94a3b8")
	draw_rect(Rect2(px - 3, py - 2, 1, 1), win)
	draw_rect(Rect2(px + 2, py - 2, 1, 1), win)
	if is_capital:
		draw_rect(Rect2(px + 3, py - 10, 1, 5), Color("#f8fafc"))
		draw_rect(Rect2(px + 4, py - 10, 3, 2), Color("#22c55e") if has_contributors else Color("#eab308"))
