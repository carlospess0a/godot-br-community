extends Node2D

const CITIES_PATH := "res://data/cities.json"
const CONTRIBUTORS_PATH := "res://data/contributors.json"

@onready var map_world: MapWorld = $MapWorld
@onready var camera: DioramaCamera = $DioramaCamera
@onready var supabase: SupabaseClient = $SupabaseClient
@onready var ui_layer: CanvasLayer = $UILayer

var cities: Array = []
var contributors: Array = []
var city_by_id := {}

var _topbar: PanelContainer
var _main_row: HBoxContainer
var _controls_flow: HFlowContainer
var _search_input: LineEdit
var _btn_ranking: Button
var _btn_fit: Button
var _btn_zoom_in: Button
var _btn_zoom_out: Button
var _btn_github_login: Button
var _btn_my_player: Button
var _btn_github_logout: Button

var _stat_players_val: Label
var _stat_cities_val: Label
var _stat_commits_val: Label

var _ranking_panel: PanelContainer
var _left_total_label: Label
var _ranking_list: VBoxContainer

var _inspector_panel: PanelContainer
var _inspector_body: VBoxContainer

var _legend_panel: PanelContainer
var _clearing_label: Label
var _pending_panel: PanelContainer
var _pending_list: HFlowContainer

var _current_github_login := ""
var _current_login_contributor := {}


func _ready() -> void:
	_load_data()
	_build_ui()
	_populate_data()

	camera.world_tapped.connect(_on_world_tapped)
	supabase.session_changed.connect(_on_supabase_session_changed)
	supabase.auth_error.connect(_on_supabase_auth_error)
	get_viewport().size_changed.connect(_apply_responsive_layout)
	_apply_responsive_layout()


func _load_data() -> void:
	var cities_json: Variant = JSON.parse_string(FileAccess.get_file_as_string(CITIES_PATH))
	if cities_json is Dictionary:
		cities = cities_json.get("cities", [])
	for c in cities:
		city_by_id[str(c["id"])] = c

	var contrib_json: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONTRIBUTORS_PATH))
	if contrib_json is Dictionary:
		contributors = contrib_json.get("contributors", [])


func _populate_data() -> void:
	var stats := map_world.setup_world(cities, contributors)

	var occupied := {}
	var total_commits := 0
	for c in contributors:
		var cid = c.get("cityId", null)
		if cid != null and city_by_id.has(str(cid)):
			occupied[str(cid)] = true
		total_commits += int(c.get("commits", 0))

	_stat_players_val.text = str(contributors.size())
	_stat_cities_val.text = str(occupied.size())
	_stat_commits_val.text = str(total_commits)

	var pct := float(stats.get("cleared_percent", 0.0))
	var cleared_tiles := int(stats.get("cleared_tiles", 0))
	_clearing_label.text = "Area aberta: %.1f%% (%d tiles)" % [pct, cleared_tiles]

	_left_total_label.text = "%d %s" % [contributors.size(), "jogador" if contributors.size() == 1 else "jogadores"]
	_rebuild_ranking()
	_rebuild_pending_dock()


func _build_ui() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui_layer.add_child(root)

	# Topbar
	_topbar = _make_panel(Color("#111c2e"), Color("#334155"), 2)
	_topbar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_topbar.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(_topbar)

	var top_margin := MarginContainer.new()
	top_margin.add_theme_constant_override("margin_left", 12)
	top_margin.add_theme_constant_override("margin_right", 12)
	top_margin.add_theme_constant_override("margin_top", 8)
	top_margin.add_theme_constant_override("margin_bottom", 8)
	_topbar.add_child(top_margin)

	_main_row = HBoxContainer.new()
	_main_row.add_theme_constant_override("separation", 12)
	top_margin.add_child(_main_row)

	var brand_box := VBoxContainer.new()
	brand_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_main_row.add_child(brand_box)

	var title_lbl := Label.new()
	title_lbl.text = "GODOT BR COMMUNITY"
	title_lbl.add_theme_color_override("font_color", Color("#facc15"))
	title_lbl.add_theme_font_size_override("font_size", 16)
	brand_box.add_child(title_lbl)

	var sub_lbl := Label.new()
	sub_lbl.text = "Mapa do Brasil em pixel art - cada commit ganha um personagem"
	sub_lbl.add_theme_color_override("font_color", Color("#94a3b8"))
	sub_lbl.add_theme_font_size_override("font_size", 12)
	brand_box.add_child(sub_lbl)

	var stats_box := HBoxContainer.new()
	stats_box.add_theme_constant_override("separation", 8)
	_main_row.add_child(stats_box)
	_stat_players_val = _add_stat_pill(stats_box, "JOGADORES")
	_stat_cities_val = _add_stat_pill(stats_box, "CIDADES")
	_stat_commits_val = _add_stat_pill(stats_box, "COMMITS")

	_controls_flow = HFlowContainer.new()
	_controls_flow.add_theme_constant_override("h_separation", 6)
	_controls_flow.add_theme_constant_override("v_separation", 6)
	_controls_flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_main_row.add_child(_controls_flow)

	_search_input = LineEdit.new()
	_search_input.placeholder_text = "Buscar dev ou cidade..."
	_search_input.custom_minimum_size = Vector2(180, 32)
	_search_input.text_changed.connect(func(txt: String): map_world.search_query = txt)
	_search_input.text_submitted.connect(_on_search_submitted)
	_controls_flow.add_child(_search_input)

	_btn_ranking = _make_button("RANKING")
	_btn_ranking.pressed.connect(func(): _set_ranking_visible(not _ranking_panel.visible))
	_controls_flow.add_child(_btn_ranking)

	_btn_fit = _make_button("CENTRALIZAR")
	_btn_fit.pressed.connect(func(): camera.fly_to_viewport_fit(get_viewport_rect().size))
	_controls_flow.add_child(_btn_fit)

	_btn_zoom_in = _make_button("+")
	_btn_zoom_in.pressed.connect(func(): camera.zoom_at_screen_point(1.25, get_viewport_rect().size * 0.5, get_viewport_rect().size))
	_controls_flow.add_child(_btn_zoom_in)

	_btn_zoom_out = _make_button("-")
	_btn_zoom_out.pressed.connect(func(): camera.zoom_at_screen_point(0.8, get_viewport_rect().size * 0.5, get_viewport_rect().size))
	_controls_flow.add_child(_btn_zoom_out)

	_btn_github_login = _make_button("ENTRAR GITHUB", Color("#14532d"), Color("#22c55e"))
	_btn_github_login.pressed.connect(_on_github_login_pressed)
	_controls_flow.add_child(_btn_github_login)

	_btn_my_player = _make_button("@player", Color("#1e3a8a"), Color("#38bdf8"))
	_btn_my_player.visible = false
	_btn_my_player.pressed.connect(_focus_logged_player)
	_controls_flow.add_child(_btn_my_player)

	_btn_github_logout = _make_button("SAIR")
	_btn_github_logout.visible = false
	_btn_github_logout.pressed.connect(func(): supabase.sign_out())
	_controls_flow.add_child(_btn_github_logout)

	# Left Panel: Jogadores & Ranking
	_ranking_panel = _make_panel(Color(0.067, 0.11, 0.18, 0.94), Color("#334155"), 2)
	_ranking_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(_ranking_panel)

	var rank_margin := MarginContainer.new()
	rank_margin.add_theme_constant_override("margin_left", 10)
	rank_margin.add_theme_constant_override("margin_right", 10)
	rank_margin.add_theme_constant_override("margin_top", 10)
	rank_margin.add_theme_constant_override("margin_bottom", 10)
	_ranking_panel.add_child(rank_margin)

	var rank_col := VBoxContainer.new()
	rank_col.add_theme_constant_override("separation", 8)
	rank_margin.add_child(rank_col)

	var rank_head := HBoxContainer.new()
	rank_col.add_child(rank_head)

	var rank_title_box := VBoxContainer.new()
	rank_title_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rank_head.add_child(rank_title_box)

	var rank_title := Label.new()
	rank_title.text = "JOGADORES & RANKING"
	rank_title.add_theme_color_override("font_color", Color("#facc15"))
	rank_title.add_theme_font_size_override("font_size", 13)
	rank_title_box.add_child(rank_title)

	_left_total_label = Label.new()
	_left_total_label.text = "0 jogadores"
	_left_total_label.add_theme_color_override("font_color", Color("#22c55e"))
	_left_total_label.add_theme_font_size_override("font_size", 12)
	rank_title_box.add_child(_left_total_label)

	var btn_close_rank := _make_button("X")
	btn_close_rank.pressed.connect(func(): _set_ranking_visible(false))
	rank_head.add_child(btn_close_rank)

	var rank_scroll := ScrollContainer.new()
	rank_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rank_col.add_child(rank_scroll)

	_ranking_list = VBoxContainer.new()
	_ranking_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ranking_list.add_theme_constant_override("separation", 6)
	rank_scroll.add_child(_ranking_list)

	# Inspector Panel
	_inspector_panel = _make_panel(Color(0.067, 0.11, 0.18, 0.96), Color("#facc15"), 3)
	_inspector_panel.visible = false
	_inspector_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(_inspector_panel)

	var insp_margin := MarginContainer.new()
	insp_margin.add_theme_constant_override("margin_left", 12)
	insp_margin.add_theme_constant_override("margin_right", 12)
	insp_margin.add_theme_constant_override("margin_top", 12)
	insp_margin.add_theme_constant_override("margin_bottom", 12)
	_inspector_panel.add_child(insp_margin)

	var insp_wrap := VBoxContainer.new()
	insp_wrap.add_theme_constant_override("separation", 8)
	insp_margin.add_child(insp_wrap)

	var insp_top := HBoxContainer.new()
	insp_wrap.add_child(insp_top)

	var insp_spacer := Control.new()
	insp_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	insp_top.add_child(insp_spacer)

	var btn_close_insp := _make_button("X", Color("#dc2626"), Color("#fecaca"))
	btn_close_insp.pressed.connect(_clear_selection)
	insp_top.add_child(btn_close_insp)

	var insp_scroll := ScrollContainer.new()
	insp_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	insp_wrap.add_child(insp_scroll)

	_inspector_body = VBoxContainer.new()
	_inspector_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_inspector_body.add_theme_constant_override("separation", 8)
	insp_scroll.add_child(_inspector_body)

	# Legend Card
	_legend_panel = _make_panel(Color(0.067, 0.11, 0.18, 0.92), Color("#334155"), 2)
	_legend_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(_legend_panel)

	var leg_margin := MarginContainer.new()
	leg_margin.add_theme_constant_override("margin_left", 10)
	leg_margin.add_theme_constant_override("margin_right", 10)
	leg_margin.add_theme_constant_override("margin_top", 8)
	leg_margin.add_theme_constant_override("margin_bottom", 8)
	_legend_panel.add_child(leg_margin)

	var leg_col := VBoxContainer.new()
	leg_col.add_theme_constant_override("separation", 5)
	leg_margin.add_child(leg_col)

	var leg_title := Label.new()
	leg_title.text = "MAPA & OCUPACAO"
	leg_title.add_theme_color_override("font_color", Color("#facc15"))
	leg_title.add_theme_font_size_override("font_size", 11)
	leg_col.add_child(leg_title)

	var swatches := GridContainer.new()
	swatches.columns = 2
	swatches.add_theme_constant_override("h_separation", 10)
	swatches.add_theme_constant_override("v_separation", 4)
	leg_col.add_child(swatches)
	_add_swatch(swatches, "Floresta Verde", Color("#1b7a3d"))
	_add_swatch(swatches, "Area Aberta", Color("#c79f62"))
	_add_swatch(swatches, "Borda (Tocos)", Color("#6e853c"))
	_add_swatch(swatches, "Oceano", Color("#1d5b8c"))

	_clearing_label = Label.new()
	_clearing_label.add_theme_color_override("font_color", Color("#facc15"))
	_clearing_label.add_theme_font_size_override("font_size", 11)
	leg_col.add_child(_clearing_label)

	# Pending Dock
	_pending_panel = _make_panel(Color(0.067, 0.11, 0.18, 0.92), Color("#eab308"), 2)
	_pending_panel.visible = false
	_pending_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(_pending_panel)

	var pend_margin := MarginContainer.new()
	pend_margin.add_theme_constant_override("margin_left", 10)
	pend_margin.add_theme_constant_override("margin_right", 10)
	pend_margin.add_theme_constant_override("margin_top", 8)
	pend_margin.add_theme_constant_override("margin_bottom", 8)
	_pending_panel.add_child(pend_margin)

	var pend_col := VBoxContainer.new()
	pend_col.add_theme_constant_override("separation", 6)
	pend_margin.add_child(pend_col)

	var pend_title := Label.new()
	pend_title.text = "AGUARDANDO CIDADE"
	pend_title.add_theme_color_override("font_color", Color("#facc15"))
	pend_title.add_theme_font_size_override("font_size", 11)
	pend_col.add_child(pend_title)

	_pending_list = HFlowContainer.new()
	_pending_list.add_theme_constant_override("h_separation", 6)
	_pending_list.add_theme_constant_override("v_separation", 6)
	pend_col.add_child(_pending_list)


func _apply_responsive_layout() -> void:
	var vp := get_viewport_rect().size
	var is_mobile := vp.x < 768.0
	var top_h := 112.0 if is_mobile else 76.0
	_topbar.custom_minimum_size = Vector2(0, top_h)
	_topbar.offset_left = 0.0
	_topbar.offset_top = 0.0
	_topbar.offset_right = 0.0
	_topbar.offset_bottom = top_h

	if is_mobile:
		_ranking_panel.position = Vector2(8, top_h + 8)
		_ranking_panel.size = Vector2(vp.x - 16, minf(320.0, vp.y * 0.48))

		_inspector_panel.position = Vector2(8, maxf(top_h + 8, vp.y - minf(340.0, vp.y * 0.52) - 8))
		_inspector_panel.size = Vector2(vp.x - 16, minf(340.0, vp.y * 0.52))

		_legend_panel.position = Vector2(vp.x - 208, vp.y - 122)
		_legend_panel.size = Vector2(200, 114)

		_pending_panel.position = Vector2(8, vp.y - 110)
		_pending_panel.size = Vector2(maxf(140.0, vp.x - 224), 102)
		if _ranking_panel.visible and vp.x < 500:
			_set_ranking_visible(false)
	else:
		_ranking_panel.position = Vector2(14, top_h + 14)
		_ranking_panel.size = Vector2(280, maxf(180.0, vp.y - top_h - 140))

		_inspector_panel.position = Vector2(vp.x - 324, top_h + 14)
		_inspector_panel.size = Vector2(310, minf(420.0, vp.y - top_h - 150))

		_legend_panel.position = Vector2(vp.x - 248, vp.y - 116)
		_legend_panel.size = Vector2(234, 102)

		_pending_panel.position = Vector2(14, vp.y - 110)
		_pending_panel.size = Vector2(280, 96)


func _rebuild_ranking() -> void:
	for child in _ranking_list.get_children():
		child.queue_free()

	var ranked := sort_contributors_by_commits(contributors)
	for idx in range(ranked.size()):
		var c: Dictionary = ranked[idx]
		var pos := idx + 1
		var cid = c.get("cityId", null)
		var city: Dictionary = city_by_id.get(str(cid), {}) if cid != null else {}
		var city_lbl := "%s - %s" % [str(city["name"]), str(city["state"])] if not city.is_empty() else "Sem cidade"

		var item_btn := Button.new()
		item_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		item_btn.custom_minimum_size = Vector2(0, 44)
		item_btn.text = "#%d  %s (%s)  [%d]" % [pos, str(c.get("name", "")), city_lbl, int(c.get("commits", 0))]
		item_btn.icon = PixelSprites.create_character_texture(c.get("appearance", {}), 2, false)
		var col := Color("#facc15") if pos == 1 else (Color("#e2e8f0") if pos == 2 else (Color("#fb923c") if pos == 3 else Color("#f8fafc")))
		item_btn.add_theme_color_override("font_color", col)
		item_btn.pressed.connect(func():
			_select_contributor(c, city)
			if get_viewport_rect().size.x < 768.0:
				_set_ranking_visible(false)
		)
		_ranking_list.add_child(item_btn)


func _rebuild_pending_dock() -> void:
	for child in _pending_list.get_children():
		child.queue_free()

	var count := 0
	for c in contributors:
		var cid = c.get("cityId", null)
		if cid != null and city_by_id.has(str(cid)):
			continue
		count += 1
		var chip := _make_button(str(c.get("name", "")))
		chip.icon = PixelSprites.create_character_texture(c.get("appearance", {}), 2, false)
		chip.pressed.connect(func(): _select_contributor(c, {}))
		_pending_list.add_child(chip)

	_pending_panel.visible = count > 0


static func sort_contributors_by_commits(list: Array) -> Array:
	var copy := list.duplicate()
	copy.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ca := int(a.get("commits", 0))
		var cb := int(b.get("commits", 0))
		if ca != cb:
			return ca > cb
		return str(a.get("name", "")).naturalnocasecmp_to(str(b.get("name", ""))) < 0
	)
	return copy


func _on_world_tapped(world_pos: Vector2) -> void:
	var picked := map_world.pick_at_world_pos(world_pos)
	if picked.is_empty():
		_clear_selection()
		return
	if str(picked.get("kind", "")) == "contributor":
		_select_contributor(picked["contributor"], picked["city"])
	elif str(picked.get("kind", "")) == "city":
		_select_city(picked["city"], picked["contributors"])


func _select_contributor(c: Dictionary, city: Dictionary) -> void:
	map_world.selected_kind = "contributor"
	map_world.selected_id = str(c.get("id", ""))
	if not city.is_empty():
		var pos := map_world.get_city_world_position(str(city["id"]))
		if pos.x >= 0.0:
			camera.fly_to_world_point(pos, maxf(camera.zoom.x, 2.45))
	_show_contributor_inspector(c, city)


func _select_city(city: Dictionary, members: Array) -> void:
	map_world.selected_kind = "city"
	map_world.selected_id = str(city.get("id", ""))
	var pos := map_world.get_city_world_position(str(city["id"]))
	if pos.x >= 0.0:
		camera.fly_to_world_point(pos, maxf(camera.zoom.x, 2.35))
	_show_city_inspector(city, members)


func _clear_selection() -> void:
	map_world.selected_kind = ""
	map_world.selected_id = ""
	_inspector_panel.visible = false


func _show_contributor_inspector(c: Dictionary, city: Dictionary) -> void:
	_clear_inspector_body()
	_inspector_panel.visible = true

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	_inspector_body.add_child(head)

	var avatar := TextureRect.new()
	avatar.texture = PixelSprites.create_character_texture(c.get("appearance", {}), 3, false)
	avatar.stretch_mode = TextureRect.STRETCH_KEEP
	head.add_child(avatar)

	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(info)

	var role_lbl := Label.new()
	role_lbl.text = str(c.get("role", "Contribuidor"))
	role_lbl.add_theme_color_override("font_color", Color("#22c55e"))
	role_lbl.add_theme_font_size_override("font_size", 11)
	info.add_child(role_lbl)

	var name_lbl := Label.new()
	name_lbl.text = str(c.get("name", ""))
	name_lbl.add_theme_color_override("font_color", Color("#facc15"))
	name_lbl.add_theme_font_size_override("font_size", 15)
	info.add_child(name_lbl)

	var gh := str(c.get("github", ""))
	if not gh.is_empty():
		var gh_btn := LinkButton.new()
		gh_btn.text = "@" + gh
		gh_btn.uri = "https://github.com/" + gh.uri_encode()
		info.add_child(gh_btn)

	var loc_txt := "%s - %s (%s)" % [str(city["name"]), str(city["state"]), str(city["region"])] if not city.is_empty() else "Cidade ainda nao definida"
	_add_meta_row("CIDADE", loc_txt)
	_add_meta_row("COMMITS", str(int(c.get("commits", 0))))
	var last_msg := str(c.get("lastCommitMessage", ""))
	if not last_msg.is_empty():
		_add_meta_row("ULTIMO COMMIT", last_msg)

	var bio := Label.new()
	bio.text = str(c.get("bio", ""))
	bio.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_inspector_body.add_child(bio)

	if not city.is_empty():
		var city_btn := _make_button("VER CIDADE: " + str(city["name"]).to_upper())
		city_btn.pressed.connect(func():
			var members := []
			for m in contributors:
				if str(m.get("cityId", "")) == str(city["id"]):
					members.append(m)
			_select_city(city, members)
		)
		_inspector_body.add_child(city_btn)


func _show_city_inspector(city: Dictionary, members: Array) -> void:
	_clear_inspector_body()
	_inspector_panel.visible = true

	var tag := Label.new()
	tag.text = "%s - %s" % [str(city.get("region", "")), str(city.get("state", ""))]
	tag.add_theme_color_override("font_color", Color("#22c55e"))
	tag.add_theme_font_size_override("font_size", 11)
	_inspector_body.add_child(tag)

	var title := Label.new()
	title.text = str(city.get("name", ""))
	title.add_theme_color_override("font_color", Color("#facc15"))
	title.add_theme_font_size_override("font_size", 16)
	_inspector_body.add_child(title)

	var coords := Label.new()
	coords.text = "Lat %.2f | Lon %.2f" % [float(city.get("lat", 0.0)), float(city.get("lon", 0.0))]
	coords.add_theme_color_override("font_color", Color("#94a3b8"))
	_inspector_body.add_child(coords)

	var sub := Label.new()
	sub.text = "MORADORES (%d)" % members.size()
	sub.add_theme_color_override("font_color", Color("#cbd5e1"))
	_inspector_body.add_child(sub)

	if members.is_empty():
		var empty := Label.new()
		empty.text = "Nenhum dev aqui ainda. Abra um PR com %s no titulo!" % str(city.get("name", ""))
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		empty.add_theme_color_override("font_color", Color("#94a3b8"))
		_inspector_body.add_child(empty)
	else:
		for m in members:
			var mbtn := _make_button("%s (%d commits)" % [str(m.get("name", "")), int(m.get("commits", 0))])
			mbtn.icon = PixelSprites.create_character_texture(m.get("appearance", {}), 2, false)
			mbtn.pressed.connect(func(): _select_contributor(m, city))
			_inspector_body.add_child(mbtn)


func _on_search_submitted(query: String) -> void:
	var q := query.strip_edges().to_lower()
	if q.is_empty():
		return
	for c in contributors:
		if str(c.get("name", "")).to_lower().contains(q) or str(c.get("github", "")).to_lower().contains(q):
			var cid = c.get("cityId", null)
			var city: Dictionary = city_by_id.get(str(cid), {}) if cid != null else {}
			_select_contributor(c, city)
			return
	for city in cities:
		if str(city.get("name", "")).to_lower().contains(q) or str(city.get("state", "")).to_lower().contains(q):
			var members := []
			for m in contributors:
				if str(m.get("cityId", "")) == str(city["id"]):
					members.append(m)
			_select_city(city, members)
			return


func _on_github_login_pressed() -> void:
	_btn_github_login.disabled = true
	_btn_github_login.text = "CONECTANDO..."
	supabase.start_github_login()


func _on_supabase_session_changed(github_login: String) -> void:
	_current_github_login = github_login
	_btn_github_login.disabled = false
	_btn_github_login.text = "ENTRAR GITHUB"

	if github_login.is_empty():
		_current_login_contributor = {}
		_btn_github_login.visible = true
		_btn_my_player.visible = false
		_btn_github_logout.visible = false
		return

	_current_login_contributor = SupabaseClient.match_contributor_for_login(github_login, contributors)
	_btn_github_login.visible = false
	_btn_my_player.visible = true
	_btn_github_logout.visible = true
	_btn_my_player.text = "@%s ✓" % github_login if not _current_login_contributor.is_empty() else "@" + github_login
	_focus_logged_player()


func _on_supabase_auth_error(msg: String) -> void:
	_btn_github_login.disabled = false
	_btn_github_login.text = "ENTRAR GITHUB"
	_clear_inspector_body()
	_inspector_panel.visible = true
	var title := Label.new()
	title.text = "FALHA NO LOGIN GITHUB"
	title.add_theme_color_override("font_color", Color("#f87171"))
	_inspector_body.add_child(title)
	var err_lbl := Label.new()
	err_lbl.text = msg
	err_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_inspector_body.add_child(err_lbl)


func _focus_logged_player() -> void:
	if not _current_login_contributor.is_empty():
		var cid = _current_login_contributor.get("cityId", null)
		var city: Dictionary = city_by_id.get(str(cid), {}) if cid != null else {}
		_select_contributor(_current_login_contributor, city)
		return
	if not _current_github_login.is_empty():
		_clear_inspector_body()
		_inspector_panel.visible = true
		var lbl := Label.new()
		lbl.text = "@" + _current_github_login
		lbl.add_theme_color_override("font_color", Color("#facc15"))
		_inspector_body.add_child(lbl)
		var msg := Label.new()
		msg.text = "Conta conectada! Abra um PR com o nome da sua cidade no titulo para ganhar seu personagem na main."
		msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_inspector_body.add_child(msg)


func _set_ranking_visible(visible_state: bool) -> void:
	_ranking_panel.visible = visible_state


func _clear_inspector_body() -> void:
	for child in _inspector_body.get_children():
		child.queue_free()


func _add_meta_row(label_text: String, val_text: String) -> void:
	var row := VBoxContainer.new()
	var k := Label.new()
	k.text = label_text
	k.add_theme_color_override("font_color", Color("#94a3b8"))
	k.add_theme_font_size_override("font_size", 10)
	var v := Label.new()
	v.text = val_text
	v.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	row.add_child(k)
	row.add_child(v)
	_inspector_body.add_child(row)


func _add_stat_pill(parent: HBoxContainer, title: String) -> Label:
	var panel := _make_panel(Color("#0b1320"), Color("#334155"), 2)
	parent.add_child(panel)
	var vb := VBoxContainer.new()
	panel.add_child(vb)
	var k := Label.new()
	k.text = title
	k.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	k.add_theme_color_override("font_color", Color("#94a3b8"))
	k.add_theme_font_size_override("font_size", 9)
	var v := Label.new()
	v.text = "0"
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_theme_color_override("font_color", Color("#22c55e"))
	v.add_theme_font_size_override("font_size", 13)
	vb.add_child(k)
	vb.add_child(v)
	return v


func _add_swatch(parent: GridContainer, label_txt: String, col: Color) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 5)
	var sq := ColorRect.new()
	sq.color = col
	sq.custom_minimum_size = Vector2(11, 11)
	var lbl := Label.new()
	lbl.text = label_txt
	lbl.add_theme_font_size_override("font_size", 11)
	row.add_child(sq)
	row.add_child(lbl)
	parent.add_child(row)


func _make_panel(bg: Color, border: Color, border_w: int) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	p.add_theme_stylebox_override("panel", sb)
	return p


func _make_button(text: String, bg := Color("#1e293b"), border := Color("#64748b")) -> Button:
	var b := Button.new()
	b.text = text
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(2)
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	b.add_theme_stylebox_override("normal", sb)
	return b
