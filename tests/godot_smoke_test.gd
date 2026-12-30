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

	# Realtime profile + GitHub contributors API merge test
	var merged := SupabaseClient.merge_contributors_with_profiles(
		contributors,
		[
			{"github_username": "carlospess0a", "city_id": "salvador"},
			{"github_username": "novadev", "city_id": "manaus"},
		],
		[
			{"login": "carlospess0a", "contributions": 42, "type": "User"},
			{"login": "commitdev", "contributions": 5, "type": "User"},
			{"login": "github-actions[bot]", "contributions": 99, "type": "Bot"},
		]
	)
	var carlos_merged := SupabaseClient.match_contributor_for_login("carlospess0a", merged)
	var nova_merged := SupabaseClient.match_contributor_for_login("novadev", merged)
	var commit_merged := SupabaseClient.match_contributor_for_login("commitdev", merged)
	var bot_merged := SupabaseClient.match_contributor_for_login("github-actions[bot]", merged)
	assert(str(carlos_merged.get("cityId", "")) == "salvador", "Expected remote profile city override")
	assert(int(carlos_merged.get("commits", 0)) == 42, "Expected GitHub API commit count update")
	assert(str(nova_merged.get("cityId", "")) == "manaus", "Expected new GitHub member placed in Manaus")
	assert(int(commit_merged.get("commits", 0)) == 5, "Expected new GitHub committer added automatically")
	assert(bot_merged.is_empty(), "Expected bot accounts to be excluded")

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

	print("ALL GODOT SMOKE TESTS PASSED!")
	quit(0)
