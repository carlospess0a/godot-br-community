extends SceneTree


func _init() -> void:
	call_deferred("_run_tests")


func _run_tests() -> void:
	print("Running Godot BR Community smoke tests...")

	var cities_raw := FileAccess.get_file_as_string("res://data/cities.json")
	var cities_data: Variant = JSON.parse_string(cities_raw)
	assert(cities_data is Dictionary, "cities.json must parse as Dictionary")
	var cities: Array = cities_data.get("cities", [])
	assert(cities.size() >= 27, "Expected at least 27 cities")

	for city in cities:
		var lon := float(city["lon"])
		var lat := float(city["lat"])
		assert(BrazilGeo.point_in_polygon(lon, lat), "City outside Brazil polygon: " + str(city["name"]))

	# 100% green Brazil with 0 players
	var tiles := BrazilMap.generate_grid()
	var empty_stats := BrazilMap.apply_player_clearings(tiles, cities, [])
	assert(int(empty_stats["cleared_tiles"]) == 0, "Expected 0 cleared tiles without players")

	# 1 player in Recife clears around Recife while keeping Manaus as forest
	var contrib_raw := FileAccess.get_file_as_string("res://data/contributors.json")
	var contrib_data: Variant = JSON.parse_string(contrib_raw)
	assert(contrib_data is Dictionary, "contributors.json must parse as Dictionary")
	var contributors: Array = contrib_data.get("contributors", [])

	var stats := BrazilMap.apply_player_clearings(tiles, cities, contributors)
	assert(int(stats["cleared_tiles"]) > 20, "Expected clearing around Recife")

	var recife := {}
	var manaus := {}
	for c in cities:
		if str(c["id"]) == "recife":
			recife = c
		elif str(c["id"]) == "manaus":
			manaus = c

	var recife_g := BrazilGeo.lon_lat_to_grid(float(recife["lon"]), float(recife["lat"]), BrazilMap.MAP_COLS, BrazilMap.MAP_ROWS)
	var manaus_g := BrazilGeo.lon_lat_to_grid(float(manaus["lon"]), float(manaus["lat"]), BrazilMap.MAP_COLS, BrazilMap.MAP_ROWS)
	assert(tiles[int(recife_g.y) * BrazilMap.MAP_COLS + int(recife_g.x)] == BrazilMap.TileKind.CLEARED, "Recife must be cleared")
	assert(tiles[int(manaus_g.y) * BrazilMap.MAP_COLS + int(manaus_g.x)] == BrazilMap.TileKind.FOREST, "Manaus must remain green forest")

	# Pixel sprite & Supabase matching checks
	var tex := PixelSprites.create_character_texture(contributors[0].get("appearance", {}), 2, false)
	assert(tex != null and tex.get_width() == 24, "Expected 24px wide character preview")

	var matched := SupabaseClient.match_contributor_for_login("CarlosPess0a", contributors)
	assert(str(matched.get("id", "")) == "carlospess0a", "Expected GitHub login match to carlospess0a")

	# Realtime profile + GitHub contributors API merge test (commit-gated!)
	var merged := SupabaseClient.merge_contributors_with_profiles(
		contributors,
		[
			{"github_username": "carlospess0a", "city_id": "salvador", "display_name": "Carlão Godot"},
			{"github_username": "commitdev", "city_id": "manaus", "display_name": "Dev Manaus"},
			{"github_username": "nocommitdev", "city_id": "recife", "display_name": "Sem Commit"},
		],
		[
			{"login": "carlospess0a", "contributions": 42, "type": "User"},
			{"login": "commitdev", "contributions": 5, "type": "User"},
			{"login": "zero_commits", "contributions": 0, "type": "User"},
			{"login": "github-actions[bot]", "contributions": 99, "type": "Bot"},
		]
	)
	var carlos_merged := SupabaseClient.match_contributor_for_login("carlospess0a", merged)
	var commit_merged := SupabaseClient.match_contributor_for_login("commitdev", merged)
	var nocommit_merged := SupabaseClient.match_contributor_for_login("nocommitdev", merged)
	var zero_merged := SupabaseClient.match_contributor_for_login("zero_commits", merged)
	var bot_merged := SupabaseClient.match_contributor_for_login("github-actions[bot]", merged)
	assert(str(carlos_merged.get("cityId", "")) == "salvador", "Expected remote profile city override")
	assert(str(carlos_merged.get("name", "")) == "Carlão Godot", "Expected custom display_name override")
	assert(int(carlos_merged.get("commits", 0)) == 42, "Expected GitHub API commit count update")
	assert(str(commit_merged.get("cityId", "")) == "manaus", "Expected committed GitHub member placed in Manaus")
	assert(str(commit_merged.get("name", "")) == "Dev Manaus", "Expected custom display_name on committed member")
	assert(int(commit_merged.get("commits", 0)) == 5, "Expected new GitHub committer added automatically")
	assert(nocommit_merged.is_empty(), "Expected Supabase-only account without commits to be excluded")
	assert(zero_merged.is_empty(), "Expected 0-contribution account to be excluded")
	assert(bot_merged.is_empty(), "Expected bot accounts to be excluded")

	# Distance-based travel duration & temporary regrowing trail tests
	var salvador := {}
	var sp := {}
	for c in cities:
		if str(c["id"]) == "salvador":
			salvador = c
		elif str(c["id"]) == "sao-paulo":
			sp = c

	var recife_w := BrazilGeo.lon_lat_to_grid(float(recife["lon"]), float(recife["lat"]), BrazilMap.MAP_COLS, BrazilMap.MAP_ROWS) * float(BrazilMap.TILE_SIZE)
	var salvador_w := BrazilGeo.lon_lat_to_grid(float(salvador["lon"]), float(salvador["lat"]), BrazilMap.MAP_COLS, BrazilMap.MAP_ROWS) * float(BrazilMap.TILE_SIZE)
	var sp_w := BrazilGeo.lon_lat_to_grid(float(sp["lon"]), float(sp["lat"]), BrazilMap.MAP_COLS, BrazilMap.MAP_ROWS) * float(BrazilMap.TILE_SIZE)
	var dur_salvador := BrazilMap.compute_travel_duration_sec(recife_w, salvador_w)
	var dur_sp := BrazilMap.compute_travel_duration_sec(recife_w, sp_w)
	assert(dur_salvador >= 120.0, "Recife -> Salvador should take multiple minutes")
	assert(dur_sp > dur_salvador * 2.0, "Recife -> Sao Paulo should take longer than Recife -> Salvador")

	var base_unix := 1798620000.0
	var parsed_u := BrazilMap.parse_iso_unix("2026-12-30T11:52:11.123456+00:00")
	assert(parsed_u > 1700000000.0, "Must parse Postgres timestamptz with fractional seconds")

	# Simulate travel from Recife to Brasilia (long inland forest path)
	var brasilia := {}
	for c in cities:
		if str(c["id"]) == "brasilia":
			brasilia = c
	var bsb_w := BrazilGeo.lon_lat_to_grid(float(brasilia["lon"]), float(brasilia["lat"]), BrazilMap.MAP_COLS, BrazilMap.MAP_ROWS) * float(BrazilMap.TILE_SIZE)
	var trip_dur := BrazilMap.compute_travel_duration_sec(recife_w, bsb_w)
	var start_iso := BrazilMap.format_unix_iso_utc(base_unix)
	var arrives_iso := BrazilMap.format_unix_iso_utc(base_unix + trip_dur)
	var traveler := [{
		"id": "walker",
		"name": "Walker",
		"cityId": "recife",
		"commits": 1,
		"appearance": {},
		"travelFromX": recife_w.x,
		"travelFromY": recife_w.y,
		"travelToCityId": "brasilia",
		"travelStartedAt": start_iso,
		"travelArrivesAt": arrives_iso,
	}]

	var mid_tiles := BrazilMap.generate_grid()
	var mid_stats := BrazilMap.apply_player_clearings(mid_tiles, cities, traveler, BrazilMap.MAP_COLS, BrazilMap.MAP_ROWS, base_unix + trip_dur * 0.5)
	assert(bool(mid_stats["has_active_trails"]), "Active trail expected mid-trip")
	var recent_pt := recife_w.lerp(bsb_w, 0.45) / float(BrazilMap.TILE_SIZE)
	var quarter_pt := recife_w.lerp(bsb_w, 0.25) / float(BrazilMap.TILE_SIZE)
	var three_quarter_pt := recife_w.lerp(bsb_w, 0.75) / float(BrazilMap.TILE_SIZE)
	assert(mid_tiles[int(recent_pt.y) * BrazilMap.MAP_COLS + int(recent_pt.x)] == BrazilMap.TileKind.CLEARED, "Recently walked 45% point must be deforested")
	var q_kind: int = mid_tiles[int(quarter_pt.y) * BrazilMap.MAP_COLS + int(quarter_pt.x)]
	assert(q_kind == BrazilMap.TileKind.CLEARED or q_kind == BrazilMap.TileKind.CLEARED_EDGE, "Earlier walked 25% point must be deforested or regrowing")
	assert(mid_tiles[int(three_quarter_pt.y) * BrazilMap.MAP_COLS + int(three_quarter_pt.x)] == BrazilMap.TileKind.FOREST, "Unwalked 75% point must still be green forest")

	# After full regrowth window past arrival, walked interior trail regrows back to FOREST
	var regrown_tiles := BrazilMap.generate_grid()
	var regrown_stats := BrazilMap.apply_player_clearings(regrown_tiles, cities, traveler, BrazilMap.MAP_COLS, BrazilMap.MAP_ROWS, base_unix + trip_dur + BrazilMap.TRAIL_REGROW_SECONDS + 5.0)
	assert(not bool(regrown_stats["has_active_trails"]), "Trail should be fully regrown")
	var midpoint_pt := recife_w.lerp(bsb_w, 0.5) / float(BrazilMap.TILE_SIZE)
	assert(regrown_tiles[int(midpoint_pt.y) * BrazilMap.MAP_COLS + int(midpoint_pt.x)] == BrazilMap.TileKind.FOREST, "Interior trail must regrow to green forest")

	# JWT expiration parsing & session expiry detection
	var fake_payload := Marshalls.raw_to_base64("{\"exp\":1800000000,\"sub\":\"test\"}".to_utf8_buffer()).replace("+", "-").replace("/", "_").replace("=", "")
	var fake_jwt := "eyJhbGciOiJFUzI1NiJ9." + fake_payload + ".sig"
	assert(SupabaseClient.extract_jwt_exp(fake_jwt) == 1800000000, "Must decode JWT exp claim")
	assert(SupabaseClient.is_session_expiring({"access_token": fake_jwt}, 60, 1799999950.0), "Session within leeway must be marked expiring")
	assert(not SupabaseClient.is_session_expiring({"access_token": fake_jwt}, 60, 1799999000.0), "Fresh session must not be marked expiring")

	# Instantiate Main scene and verify scripts + ready ran cleanly
	var main_scene := load("res://scenes/main.tscn") as PackedScene
	assert(main_scene != null, "main.tscn must load cleanly")
	var inst := main_scene.instantiate()
	assert(inst != null, "main.tscn must instantiate")
	assert(inst.get_script() != null, "main.gd script must attach without parse errors")
	get_root().add_child(inst)

	await process_frame
	assert(inst.cities.size() >= 27, "Main._ready must load cities")
	assert(inst.map_world.tiles.size() == BrazilMap.MAP_COLS * BrazilMap.MAP_ROWS, "MapWorld must bake tiles")
	assert(BrazilMap.MAP_COLS == 320 and MapWorld.WORLD_W == 2560, "Map dimensions must be 320x320 (2560px)")
	assert(inst.camera.max_zoom >= 8.0 and inst.camera.min_zoom <= 0.15, "Camera zoom range must support full fit and deep zoom")

	# Verify weather classification & Open-Meteo batch parsing
	var rain_info := WeatherService.classify_wmo(51, 1)
	assert(str(rain_info["kind"]) == "rain" and str(rain_info["label"]) == "Garoa", "WMO 51 must classify as Garoa")
	var sun_info := WeatherService.classify_wmo(0, 1)
	assert(str(sun_info["kind"]) == "clear" and str(sun_info["label"]) == "Ensolarado", "WMO 0 day must classify as Ensolarado")
	var storm_info := WeatherService.classify_wmo(95, 0)
	assert(str(storm_info["kind"]) == "storm", "WMO 95 must classify as storm")
	var parsed_w := WeatherService.parse_open_meteo_response(
		[recife, brasilia],
		[
			{"current": {"temperature_2m": 29.6, "apparent_temperature": 32.9, "weather_code": 61, "is_day": 1, "precipitation": 1.4, "wind_speed_10m": 17.8}},
			{"current": {"temperature_2m": 27.1, "apparent_temperature": 28.0, "weather_code": 0, "is_day": 1, "precipitation": 0.0, "wind_speed_10m": 6.2}},
		]
	)
	assert(str(parsed_w["recife"]["kind"]) == "rain" and is_equal_approx(float(parsed_w["recife"]["temp_c"]), 29.6), "Recife weather parsed cleanly")
	assert(str(parsed_w["brasilia"]["kind"]) == "clear", "Brasilia clear weather parsed cleanly")

	# Verify commit-gate redirects non-committers to contribute panel & committers to settings
	inst._current_github_login = "semcommit"
	inst._refresh_world_and_ui()
	assert(not inst._is_logged_committer(), "0-commit user must not unlock committer actions")
	inst._open_settings_panel(true)
	assert(inst._inspector_panel.visible and inst._active_selection_kind == "contribute", "0-commit user must see commit-gate Git panel")

	# Verify welcome & settings panel UI opens cleanly for committed logged-in user
	inst._current_github_login = "carlospess0a"
	inst._refresh_world_and_ui()
	assert(inst._is_logged_committer(), "Committed user must unlock committer actions")
	inst._on_weather_updated(parsed_w)
	inst._open_settings_panel(true)
	assert(inst._inspector_panel.visible and inst._active_selection_kind == "settings", "Settings panel must open on fresh login")
	assert(inst._inspector_body.get_child_count() >= 6, "Settings panel must build name input and action buttons")

	# Verify caching & incremental terrain sync speed
	var tex_a := PixelSprites.create_character_texture(contributors[0].get("appearance", {}), 1, false)
	var tex_b := PixelSprites.create_character_texture(contributors[0].get("appearance", {}), 1, false)
	assert(tex_a == tex_b, "PixelSprites must return cached ImageTexture instance")

	var t0 := Time.get_ticks_msec()
	var cached_grid := BrazilMap.get_base_grid()
	var t1 := Time.get_ticks_msec()
	assert(cached_grid.size() == BrazilMap.MAP_COLS * BrazilMap.MAP_ROWS, "Cached grid size must match 320x320")
	var unchanged := BrazilMap.sync_terrain_image(inst.map_world._terrain_image, inst.map_world.tiles, inst.map_world.tiles)
	assert(not unchanged, "Unchanged tiles must skip Image pixel writes")
	inst.map_world.setup_world(cities, contributors)
	var t2 := Time.get_ticks_msec()
	assert(inst.map_world.get_visible_city_labels(0.12).size() == 1, "Zoomed-out mobile view must only show occupied/selected city labels")
	assert(inst.map_world.get_visible_city_labels(1.0).size() == cities.size(), "Zoomed-in view must show all city labels")
	print("Perf smoke: get_base_grid=%dms, incremental setup_world=%dms" % [t1 - t0, t2 - t1])

	# Verify CityValidator IBGE + Geocoding + Supabase merge_cities
	assert(CityValidator.to_slug("São José dos Campos") == "sao-jose-dos-campos", "Slugify must normalize Portuguese accents")
	assert(CityValidator.build_city_id("Gravatá", "PE") == "gravata-pe", "City ID must combine slug and UF")
	var ibge_single := {"id": 2606408, "nome": "Gravatá", "microrregiao": {"mesorregiao": {"UF": {"sigla": "PE", "nome": "Pernambuco", "regiao": {"nome": "Nordeste"}}}}}
	var cands := CityValidator.extract_ibge_candidates(ibge_single)
	assert(cands.size() == 1 and str(cands[0]["state"]) == "PE", "Must extract IBGE municipality metadata")
	assert(CityValidator.extract_ibge_candidates([]).is_empty(), "Non-existent city must return empty candidates")

	var geo_sample := [
		{"name": "Gravatá", "country_code": "BR", "admin1": "Alagoas", "admin2": "Batalha", "feature_code": "PPL", "latitude": -9.65, "longitude": -37.08, "population": 100},
		{"name": "Gravatá", "country_code": "BR", "admin1": "Pernambuco", "admin2": "Gravatá", "feature_code": "PPL", "latitude": -8.20111, "longitude": -35.56472, "population": 92429},
		{"name": "Gravata", "country_code": "US", "admin1": "Texas", "feature_code": "PPL", "latitude": 30.0, "longitude": -97.0, "population": 50000},
	]
	var validated := CityValidator.match_geocoding_for_candidates(cands, geo_sample)
	assert(validated.size() == 1 and str(validated[0]["id"]) == "gravata-pe", "Must match Gravatá - PE and ignore wrong state/country")

	var merged_cities := SupabaseClient.merge_cities(cities, [
		{"id": "recife-dup", "name": "Recife", "state": "PE", "region": "Nordeste", "lat": -8.05, "lon": -34.88, "ibge_id": 2611606, "is_capital": true},
		validated[0],
	])
	assert(merged_cities.size() == cities.size() + 1, "merge_cities must deduplicate Recife and append Gravatá")

	inst._open_add_city_panel()
	assert(inst._inspector_panel.visible and inst._active_selection_kind == "add_city", "Add city panel must open for logged committer")
	await process_frame

	print("ALL GODOT SMOKE TESTS PASSED!")
	quit(0)
