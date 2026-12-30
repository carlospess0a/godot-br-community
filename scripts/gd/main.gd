extends Node2D

const CITIES_PATH := "res://data/cities.json"
const CONTRIBUTORS_PATH := "res://data/contributors.json"

@onready var map_world: MapWorld = $MapWorld
@onready var camera: DioramaCamera = $DioramaCamera
@onready var supabase: SupabaseClient = $SupabaseClient
@onready var ui_layer: CanvasLayer = $UILayer

var base_cities: Array = []
var cities: Array = []
var base_contributors: Array = []
var contributors: Array = []
var city_by_id := {}

var _ui_root: Control
var _ui_font: SystemFont
var _city_labels_overlay: Control
var _city_label_pool: Array[Label] = []

var _topbar: PanelContainer
var _main_row: HBoxContainer
var _brand_title_lbl: Label
var _brand_sub_lbl: Label
var _stats_box: HBoxContainer
var _controls_flow: HBoxContainer
var _search_input: LineEdit
var _btn_mob_git: Button
var _btn_mobile_search: Button
var _mobile_search_bar: PanelContainer
var _mobile_search_input: LineEdit

var _bottom_bar: PanelContainer
var _bottom_row: HBoxContainer
var _btn_mob_ranking: Button
var _btn_mob_fit: Button
var _btn_mob_zoom_in: Button
var _btn_mob_zoom_out: Button
var _btn_mob_login: Button
var _btn_mob_player: Button
var _btn_mob_settings: Button
var _btn_mob_logout: Button

var _btn_ranking: Button
var _btn_fit: Button
var _btn_zoom_in: Button
var _btn_zoom_out: Button
var _btn_add_city: Button
var _btn_open_git: Button
var _btn_github_login: Button
var _btn_my_player: Button
var _btn_settings: Button
var _btn_github_logout: Button
var _realtime_dot: Panel
var _realtime_label: Label

var _stat_players_val: Label
var _stat_cities_val: Label
var _stat_commits_val: Label

var _ranking_panel: PanelContainer
var _ranking_scroll: ScrollContainer
var _left_total_label: Label
var _ranking_list: VBoxContainer

var _inspector_panel: PanelContainer
var _inspector_scroll: ScrollContainer
var _inspector_body: VBoxContainer

var _legend_panel: PanelContainer
var _clearing_label: Label
var _pending_panel: PanelContainer
var _pending_list: HFlowContainer

var _toast_panel: PanelContainer
var _toast_label: Label
var _toast_timer := 0.0

var _current_github_login := ""
var _current_login_contributor := {}
var _active_selection_kind := ""
var _active_selection_id := ""
var _mobile_search_open := false
var _settings_is_welcome := false
var _pending_welcome_after_gh_check := false
var _verifying_commit_status := false
var weather_service: WeatherService
var city_validator: CityValidator
var weather_by_city := {}

var _add_city_validate_btn: Button = null
var _add_city_status_lbl: Label = null
var _add_city_results_box: VBoxContainer = null

var _labels_dirty := true
var _last_cam_pos := Vector2(INF, INF)
var _last_cam_zoom := -1.0
var _last_vp_size := Vector2.ZERO
var _travel_label_accum := 0.0
var _cached_label_style: StyleBoxFlat
var _rank_row_sb: StyleBoxFlat
var _rank_row_hover_sb: StyleBoxFlat
var _ranking_travel_rows: Array[Dictionary] = []


func _ready() -> void:
	_load_data()
	supabase.base_contributors_ref = base_contributors
	_build_ui()
	_sync_window_scale_to_css()
	_refresh_world_and_ui()

	weather_service = WeatherService.new()
	add_child(weather_service)
	weather_service.weather_updated.connect(_on_weather_updated)
	weather_service.setup_cities(cities)

	city_validator = CityValidator.new()
	add_child(city_validator)
	city_validator.validation_finished.connect(_on_city_validation_finished)

	camera.world_tapped.connect(_on_world_tapped)
	map_world.world_stats_updated.connect(_on_world_stats_updated)
	map_world.player_arrived.connect(_on_player_arrived)
	supabase.session_changed.connect(_on_supabase_session_changed)
	supabase.auth_error.connect(_on_supabase_auth_error)
	supabase.profiles_loaded.connect(_on_profiles_loaded)
	supabase.cities_loaded.connect(_on_cities_loaded)
	supabase.city_created.connect(_on_city_created)
	supabase.city_create_failed.connect(_on_city_create_failed)
	supabase.github_contributors_loaded.connect(_on_github_contributors_loaded)
	supabase.github_contributors_check_finished.connect(_on_github_contributors_check_finished)
	supabase.realtime_status_changed.connect(_on_realtime_status_changed)
	supabase.city_saved.connect(_on_city_saved)
	supabase.travel_started.connect(_on_travel_started)
	supabase.fresh_login_completed.connect(_on_fresh_login_completed)
	supabase.display_name_saved.connect(_on_display_name_saved)
	get_viewport().size_changed.connect(_on_viewport_resized)
	_apply_responsive_layout()
	_ranking_panel.visible = not _is_mobile_layout()
	camera.world_size = Vector2(float(MapWorld.WORLD_W), float(MapWorld.WORLD_H))
	camera.fit_to_viewport(get_viewport_rect().size)


func _on_viewport_resized() -> void:
	_sync_window_scale_to_css()
	_apply_responsive_layout()


func _sync_window_scale_to_css() -> void:
	var win := get_window()
	if win == null:
		return
	if OS.has_feature("web"):
		var css_w := int(JavaScriptBridge.eval("window.innerWidth || 1280", true))
		var css_h := int(JavaScriptBridge.eval("window.innerHeight || 720", true))
		if css_w > 0 and css_h > 0:
			win.content_scale_size = Vector2i(css_w, css_h)
	else:
		var win_size := DisplayServer.window_get_size()
		var scale := maxf(1.0, DisplayServer.screen_get_scale())
		if win_size.x > 0 and win_size.y > 0:
			win.content_scale_size = Vector2i(roundi(float(win_size.x) / scale), roundi(float(win_size.y) / scale))


func _process(delta: float) -> void:
	_update_screen_city_labels(delta)
	if _toast_timer > 0.0:
		_toast_timer -= delta
		if _toast_timer <= 0.0:
			_toast_panel.visible = false


func _load_data() -> void:
	var cities_json: Variant = JSON.parse_string(FileAccess.get_file_as_string(CITIES_PATH))
	if cities_json is Dictionary:
		base_cities = cities_json.get("cities", [])
	cities = base_cities.duplicate(true)
	city_by_id.clear()
	for c in cities:
		city_by_id[str(c["id"])] = c

	var contrib_json: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONTRIBUTORS_PATH))
	if contrib_json is Dictionary:
		base_contributors = contrib_json.get("contributors", [])
	contributors = base_contributors.duplicate(true)


func _refresh_world_and_ui() -> void:
	var prev_city_count := cities.size()
	cities = SupabaseClient.merge_cities(base_cities, supabase.remote_cities)
	city_by_id.clear()
	for c in cities:
		city_by_id[str(c["id"])] = c
	if weather_service != null and cities.size() != prev_city_count:
		weather_service.setup_cities(cities)

	contributors = SupabaseClient.merge_contributors_with_profiles(
		base_contributors,
		supabase.remote_profiles,
		supabase.github_contributors
	)
	if not _current_github_login.is_empty():
		_current_login_contributor = SupabaseClient.match_contributor_for_login(_current_github_login, contributors)
		var btn_name := str(_current_login_contributor.get("name", _current_github_login)).strip_edges()
		if btn_name.is_empty():
			btn_name = "@" + _current_github_login
		_btn_my_player.text = btn_name if btn_name.length() <= 18 else btn_name.substr(0, 16) + ".."
		_btn_mob_player.text = btn_name if btn_name.length() <= 10 else btn_name.substr(0, 8) + ".."
		_sync_logged_in_action_buttons()

	var stats := map_world.setup_world(cities, contributors)

	var occupied := {}
	var total_commits := 0
	var now_unix := Time.get_unix_time_from_system()
	for c in contributors:
		var tstate := BrazilMap.get_travel_state(c, city_by_id, now_unix)
		var eff_cid := str(tstate["effective_city_id"])
		if not eff_cid.is_empty() and city_by_id.has(eff_cid):
			occupied[eff_cid] = true
		total_commits += int(c.get("commits", 0))

	_stat_players_val.text = str(contributors.size())
	_stat_cities_val.text = str(occupied.size())
	_stat_commits_val.text = str(total_commits)
	_btn_mob_ranking.text = "RANK (%d)" % contributors.size()

	var pct := float(stats.get("cleared_percent", 0.0))
	var cleared_tiles := int(stats.get("cleared_tiles", 0))
	_clearing_label.text = "Área aberta: %.1f%% (%d tiles)" % [pct, cleared_tiles]
	_left_total_label.text = "%d %s na comunidade" % [contributors.size(), "jogador" if contributors.size() == 1 else "jogadores"]

	_rebuild_ranking()
	_rebuild_pending_dock()
	_refresh_open_inspector()
	_labels_dirty = true
	call_deferred("_apply_responsive_layout")


func _build_ui() -> void:
	_ui_font = SystemFont.new()
	_ui_font.font_names = PackedStringArray(["Segoe UI", "Inter", "Ubuntu", "Helvetica Neue", "Arial", "sans-serif"])
	_ui_font.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	_ui_font.hinting = TextServer.HINTING_LIGHT
	_ui_font.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_AUTO

	var theme := _create_ui_theme()

	_ui_root = Control.new()
	_ui_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ui_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui_root.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_ui_root.theme = theme
	ui_layer.add_child(_ui_root)

	# Screen-space sharp city labels overlay
	_city_labels_overlay = Control.new()
	_city_labels_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_city_labels_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui_root.add_child(_city_labels_overlay)

	# Topbar
	_topbar = _make_panel(Color(0.055, 0.09, 0.16, 0.97), Color("#263549"), 2, 0, false)
	_topbar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_topbar.mouse_filter = Control.MOUSE_FILTER_STOP
	_ui_root.add_child(_topbar)

	var top_margin := MarginContainer.new()
	top_margin.add_theme_constant_override("margin_left", 12)
	top_margin.add_theme_constant_override("margin_right", 12)
	top_margin.add_theme_constant_override("margin_top", 6)
	top_margin.add_theme_constant_override("margin_bottom", 6)
	_topbar.add_child(top_margin)

	_main_row = HBoxContainer.new()
	_main_row.add_theme_constant_override("separation", 10)
	top_margin.add_child(_main_row)

	var brand_wrap := HBoxContainer.new()
	brand_wrap.add_theme_constant_override("separation", 8)
	brand_wrap.alignment = BoxContainer.ALIGNMENT_CENTER
	brand_wrap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_main_row.add_child(brand_wrap)

	var badge := _make_panel(Color("#15803d"), Color("#facc15"), 2, 4, false)
	badge.custom_minimum_size = Vector2(32, 32)
	badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	brand_wrap.add_child(badge)
	var badge_lbl := Label.new()
	badge_lbl.text = "BR"
	badge_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	badge_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	badge_lbl.add_theme_color_override("font_color", Color("#fef08a"))
	badge_lbl.add_theme_font_size_override("font_size", 13)
	badge.add_child(badge_lbl)

	var brand_box := VBoxContainer.new()
	brand_box.add_theme_constant_override("separation", 1)
	brand_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	brand_wrap.add_child(brand_box)

	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", 8)
	brand_box.add_child(title_row)

	_brand_title_lbl = Label.new()
	_brand_title_lbl.text = "GODOT BR COMMUNITY"
	_brand_title_lbl.add_theme_color_override("font_color", Color("#facc15"))
	_brand_title_lbl.add_theme_font_size_override("font_size", 15)
	title_row.add_child(_brand_title_lbl)

	var rt_wrap := HBoxContainer.new()
	rt_wrap.add_theme_constant_override("separation", 5)
	rt_wrap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	title_row.add_child(rt_wrap)

	_realtime_dot = Panel.new()
	_realtime_dot.custom_minimum_size = Vector2(8, 8)
	_realtime_dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_set_dot_color(Color("#94a3b8"))
	rt_wrap.add_child(_realtime_dot)

	_realtime_label = Label.new()
	_realtime_label.text = "CONECTANDO"
	_realtime_label.add_theme_color_override("font_color", Color("#94a3b8"))
	_realtime_label.add_theme_font_size_override("font_size", 11)
	rt_wrap.add_child(_realtime_label)

	_brand_sub_lbl = Label.new()
	_brand_sub_lbl.text = "Mapa pixel art do Brasil — escolha sua cidade ao vivo"
	_brand_sub_lbl.add_theme_color_override("font_color", Color("#94a3b8"))
	_brand_sub_lbl.add_theme_font_size_override("font_size", 11)
	brand_box.add_child(_brand_sub_lbl)

	_stats_box = HBoxContainer.new()
	_stats_box.add_theme_constant_override("separation", 6)
	_stats_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_main_row.add_child(_stats_box)
	_stat_players_val = _add_stat_pill(_stats_box, "JOGADORES")
	_stat_cities_val = _add_stat_pill(_stats_box, "CIDADES")
	_stat_commits_val = _add_stat_pill(_stats_box, "COMMITS")

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_main_row.add_child(spacer)

	# Mobile Git & search toggles inside topbar
	_btn_mob_git = _make_button("GIT", Color("#1e293b"), Color("#eab308"), Color("#334155"))
	_btn_mob_git.custom_minimum_size = Vector2(48, 40)
	_btn_mob_git.visible = false
	_btn_mob_git.pressed.connect(func(): _open_contribute_panel(false))
	_main_row.add_child(_btn_mob_git)

	_btn_mobile_search = _make_button("BUSCAR")
	_btn_mobile_search.custom_minimum_size = Vector2(72, 40)
	_btn_mobile_search.visible = false
	_btn_mobile_search.pressed.connect(func():
		_mobile_search_open = not _mobile_search_open
		_mobile_search_bar.visible = _mobile_search_open
		if _mobile_search_open:
			_mobile_search_input.grab_focus()
		_apply_responsive_layout()
	)
	_main_row.add_child(_btn_mobile_search)

	# Desktop controls in topbar
	_controls_flow = HBoxContainer.new()
	_controls_flow.add_theme_constant_override("separation", 6)
	_controls_flow.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_main_row.add_child(_controls_flow)

	_search_input = LineEdit.new()
	_search_input.placeholder_text = "Buscar dev ou cidade..."
	_search_input.custom_minimum_size = Vector2(180, 32)
	_search_input.text_changed.connect(func(txt: String):
		map_world.search_query = txt
		_labels_dirty = true
	)
	_search_input.text_submitted.connect(_on_search_submitted)
	_controls_flow.add_child(_search_input)

	_btn_ranking = _make_button("RANKING")
	_btn_ranking.pressed.connect(func(): _set_ranking_visible(not _ranking_panel.visible))
	_controls_flow.add_child(_btn_ranking)

	_btn_fit = _make_button("CENTRALIZAR")
	_btn_fit.pressed.connect(func(): camera.fly_to_viewport_fit(get_viewport_rect().size))
	_controls_flow.add_child(_btn_fit)

	_btn_zoom_in = _make_button("+")
	_btn_zoom_in.custom_minimum_size = Vector2(32, 32)
	_btn_zoom_in.pressed.connect(func(): camera.zoom_at_screen_point(1.25, get_viewport_rect().size * 0.5, get_viewport_rect().size))
	_controls_flow.add_child(_btn_zoom_in)

	_btn_zoom_out = _make_button("-")
	_btn_zoom_out.custom_minimum_size = Vector2(32, 32)
	_btn_zoom_out.pressed.connect(func(): camera.zoom_at_screen_point(0.8, get_viewport_rect().size * 0.5, get_viewport_rect().size))
	_controls_flow.add_child(_btn_zoom_out)

	_btn_add_city = _make_button("+ CIDADE", Color("#1e293b"), Color("#4ade80"), Color("#14532d"))
	_btn_add_city.pressed.connect(_open_add_city_panel)
	_controls_flow.add_child(_btn_add_city)

	_btn_open_git = _make_button("ABRIR GIT", Color("#1e293b"), Color("#eab308"), Color("#334155"))
	_btn_open_git.pressed.connect(func(): _open_contribute_panel(false))
	_controls_flow.add_child(_btn_open_git)

	_btn_github_login = _make_button("ENTRAR GITHUB", Color("#15803d"), Color("#4ade80"), Color("#166534"))
	_btn_github_login.pressed.connect(_on_github_login_pressed)
	_controls_flow.add_child(_btn_github_login)

	_btn_my_player = _make_button("@player", Color("#1e3a8a"), Color("#38bdf8"), Color("#1d4ed8"))
	_btn_my_player.visible = false
	_btn_my_player.pressed.connect(_focus_logged_player)
	_controls_flow.add_child(_btn_my_player)

	_btn_settings = _make_button("CONFIG")
	_btn_settings.visible = false
	_btn_settings.pressed.connect(func(): _open_settings_panel(false))
	_controls_flow.add_child(_btn_settings)

	_btn_github_logout = _make_button("SAIR")
	_btn_github_logout.visible = false
	_btn_github_logout.pressed.connect(func(): supabase.sign_out())
	_controls_flow.add_child(_btn_github_logout)

	# Mobile Expandable Search Drawer
	_mobile_search_bar = _make_panel(Color(0.055, 0.09, 0.16, 0.97), Color("#263549"), 2, 6, true)
	_mobile_search_bar.visible = false
	_mobile_search_bar.mouse_filter = Control.MOUSE_FILTER_STOP
	_ui_root.add_child(_mobile_search_bar)

	var msearch_margin := MarginContainer.new()
	msearch_margin.add_theme_constant_override("margin_left", 8)
	msearch_margin.add_theme_constant_override("margin_right", 8)
	msearch_margin.add_theme_constant_override("margin_top", 8)
	msearch_margin.add_theme_constant_override("margin_bottom", 8)
	_mobile_search_bar.add_child(msearch_margin)

	var msearch_row := HBoxContainer.new()
	msearch_row.add_theme_constant_override("separation", 6)
	msearch_margin.add_child(msearch_row)

	_mobile_search_input = LineEdit.new()
	_mobile_search_input.placeholder_text = "Buscar jogador ou cidade..."
	_mobile_search_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mobile_search_input.custom_minimum_size = Vector2(0, 44)
	_mobile_search_input.add_theme_font_size_override("font_size", 16)
	_mobile_search_input.text_changed.connect(func(txt: String):
		map_world.search_query = txt
		_search_input.text = txt
		_labels_dirty = true
	)
	_mobile_search_input.text_submitted.connect(func(txt: String):
		_on_search_submitted(txt)
		_mobile_search_open = false
		_mobile_search_bar.visible = false
		_apply_responsive_layout()
	)
	msearch_row.add_child(_mobile_search_input)

	var msearch_go := _make_button("IR", Color("#15803d"), Color("#4ade80"), Color("#166534"))
	msearch_go.custom_minimum_size = Vector2(52, 44)
	msearch_go.pressed.connect(func():
		_on_search_submitted(_mobile_search_input.text)
		_mobile_search_open = false
		_mobile_search_bar.visible = false
		_apply_responsive_layout()
	)
	msearch_row.add_child(msearch_go)

	# Mobile Thumbs-First Bottom Action Bar (44px+ targets)
	_bottom_bar = _make_panel(Color(0.055, 0.09, 0.16, 0.98), Color("#263549"), 2, 0, true)
	_bottom_bar.visible = false
	_bottom_bar.mouse_filter = Control.MOUSE_FILTER_STOP
	_ui_root.add_child(_bottom_bar)

	var bot_margin := MarginContainer.new()
	bot_margin.add_theme_constant_override("margin_left", 8)
	bot_margin.add_theme_constant_override("margin_right", 8)
	bot_margin.add_theme_constant_override("margin_top", 6)
	bot_margin.add_theme_constant_override("margin_bottom", 6)
	_bottom_bar.add_child(bot_margin)

	_bottom_row = HBoxContainer.new()
	_bottom_row.add_theme_constant_override("separation", 6)
	_bottom_row.alignment = BoxContainer.ALIGNMENT_CENTER
	bot_margin.add_child(_bottom_row)

	_btn_mob_ranking = _make_button("RANK (0)")
	_btn_mob_ranking.custom_minimum_size = Vector2(0, 44)
	_btn_mob_ranking.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_mob_ranking.pressed.connect(func(): _set_ranking_visible(not _ranking_panel.visible))
	_bottom_row.add_child(_btn_mob_ranking)

	_btn_mob_fit = _make_button("BRASIL")
	_btn_mob_fit.custom_minimum_size = Vector2(0, 44)
	_btn_mob_fit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_mob_fit.pressed.connect(func(): camera.fly_to_viewport_fit(get_viewport_rect().size))
	_bottom_row.add_child(_btn_mob_fit)

	_btn_mob_zoom_in = _make_button("+")
	_btn_mob_zoom_in.custom_minimum_size = Vector2(44, 44)
	_btn_mob_zoom_in.pressed.connect(func(): camera.zoom_at_screen_point(1.25, get_viewport_rect().size * 0.5, get_viewport_rect().size))
	_bottom_row.add_child(_btn_mob_zoom_in)

	_btn_mob_zoom_out = _make_button("-")
	_btn_mob_zoom_out.custom_minimum_size = Vector2(44, 44)
	_btn_mob_zoom_out.pressed.connect(func(): camera.zoom_at_screen_point(0.8, get_viewport_rect().size * 0.5, get_viewport_rect().size))
	_bottom_row.add_child(_btn_mob_zoom_out)

	_btn_mob_login = _make_button("ENTRAR", Color("#15803d"), Color("#4ade80"), Color("#166534"))
	_btn_mob_login.custom_minimum_size = Vector2(0, 44)
	_btn_mob_login.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_mob_login.pressed.connect(_on_github_login_pressed)
	_bottom_row.add_child(_btn_mob_login)

	_btn_mob_player = _make_button("@player", Color("#1e3a8a"), Color("#38bdf8"), Color("#1d4ed8"))
	_btn_mob_player.custom_minimum_size = Vector2(0, 44)
	_btn_mob_player.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_mob_player.visible = false
	_btn_mob_player.pressed.connect(_focus_logged_player)
	_bottom_row.add_child(_btn_mob_player)

	_btn_mob_settings = _make_button("CONFIG")
	_btn_mob_settings.custom_minimum_size = Vector2(68, 44)
	_btn_mob_settings.visible = false
	_btn_mob_settings.pressed.connect(func(): _open_settings_panel(false))
	_bottom_row.add_child(_btn_mob_settings)

	_btn_mob_logout = _make_button("SAIR")
	_btn_mob_logout.custom_minimum_size = Vector2(54, 44)
	_btn_mob_logout.visible = false
	_btn_mob_logout.pressed.connect(func(): supabase.sign_out())
	_bottom_row.add_child(_btn_mob_logout)

	# Left Panel / Mobile Bottom-Sheet: Jogadores & Ranking
	_ranking_panel = _make_panel(Color(0.055, 0.09, 0.16, 0.96), Color("#263549"), 2, 8, true)
	_ranking_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_ui_root.add_child(_ranking_panel)

	var rank_margin := MarginContainer.new()
	rank_margin.add_theme_constant_override("margin_left", 12)
	rank_margin.add_theme_constant_override("margin_right", 12)
	rank_margin.add_theme_constant_override("margin_top", 10)
	rank_margin.add_theme_constant_override("margin_bottom", 12)
	_ranking_panel.add_child(rank_margin)

	var rank_col := VBoxContainer.new()
	rank_col.add_theme_constant_override("separation", 8)
	rank_margin.add_child(rank_col)

	var rank_head := HBoxContainer.new()
	rank_col.add_child(rank_head)

	var rank_title_box := VBoxContainer.new()
	rank_title_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rank_title_box.add_theme_constant_override("separation", 1)
	rank_head.add_child(rank_title_box)

	var rank_title := Label.new()
	rank_title.text = "JOGADORES & RANKING"
	rank_title.add_theme_color_override("font_color", Color("#facc15"))
	rank_title.add_theme_font_size_override("font_size", 14)
	rank_title_box.add_child(rank_title)

	_left_total_label = Label.new()
	_left_total_label.text = "0 jogadores"
	_left_total_label.add_theme_color_override("font_color", Color("#4ade80"))
	_left_total_label.add_theme_font_size_override("font_size", 12)
	rank_title_box.add_child(_left_total_label)

	var btn_rank_add_city := _make_button("+ CIDADE", Color("#1e293b"), Color("#4ade80"), Color("#14532d"))
	btn_rank_add_city.custom_minimum_size = Vector2(0, 36)
	btn_rank_add_city.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	btn_rank_add_city.pressed.connect(_open_add_city_panel)
	rank_head.add_child(btn_rank_add_city)

	var btn_close_rank := _make_button("X")
	btn_close_rank.custom_minimum_size = Vector2(36, 36)
	btn_close_rank.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	btn_close_rank.pressed.connect(func(): _set_ranking_visible(false))
	rank_head.add_child(btn_close_rank)

	_ranking_scroll = ScrollContainer.new()
	_ranking_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_ranking_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	rank_col.add_child(_ranking_scroll)

	_ranking_list = VBoxContainer.new()
	_ranking_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ranking_list.add_theme_constant_override("separation", 6)
	_ranking_scroll.add_child(_ranking_list)

	# Inspector Panel
	_inspector_panel = _make_panel(Color(0.055, 0.09, 0.16, 0.97), Color("#facc15"), 2, 8, true)
	_inspector_panel.visible = false
	_inspector_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_ui_root.add_child(_inspector_panel)

	var insp_margin := MarginContainer.new()
	insp_margin.add_theme_constant_override("margin_left", 14)
	insp_margin.add_theme_constant_override("margin_right", 14)
	insp_margin.add_theme_constant_override("margin_top", 10)
	insp_margin.add_theme_constant_override("margin_bottom", 14)
	_inspector_panel.add_child(insp_margin)

	var insp_wrap := VBoxContainer.new()
	insp_wrap.add_theme_constant_override("separation", 8)
	insp_margin.add_child(insp_wrap)

	var insp_top := HBoxContainer.new()
	insp_wrap.add_child(insp_top)

	var insp_hint := Label.new()
	insp_hint.text = "INSPETOR"
	insp_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	insp_hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	insp_hint.add_theme_color_override("font_color", Color("#94a3b8"))
	insp_hint.add_theme_font_size_override("font_size", 11)
	insp_top.add_child(insp_hint)

	var btn_close_insp := _make_button("X", Color("#b91c1c"), Color("#fca5a5"), Color("#991b1b"))
	btn_close_insp.custom_minimum_size = Vector2(36, 36)
	btn_close_insp.pressed.connect(_clear_selection)
	insp_top.add_child(btn_close_insp)

	_inspector_scroll = ScrollContainer.new()
	_inspector_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_inspector_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	insp_wrap.add_child(_inspector_scroll)

	_inspector_body = VBoxContainer.new()
	_inspector_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_inspector_body.add_theme_constant_override("separation", 8)
	_inspector_body.minimum_size_changed.connect(func(): call_deferred("_apply_responsive_layout"))
	_inspector_scroll.add_child(_inspector_body)

	# Legend Card
	_legend_panel = _make_panel(Color(0.055, 0.09, 0.16, 0.94), Color("#263549"), 2, 6, true)
	_legend_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_ui_root.add_child(_legend_panel)

	var leg_margin := MarginContainer.new()
	leg_margin.add_theme_constant_override("margin_left", 12)
	leg_margin.add_theme_constant_override("margin_right", 12)
	leg_margin.add_theme_constant_override("margin_top", 8)
	leg_margin.add_theme_constant_override("margin_bottom", 8)
	_legend_panel.add_child(leg_margin)

	var leg_col := VBoxContainer.new()
	leg_col.add_theme_constant_override("separation", 5)
	leg_margin.add_child(leg_col)

	var leg_title := Label.new()
	leg_title.text = "MAPA & OCUPAÇÃO"
	leg_title.add_theme_color_override("font_color", Color("#facc15"))
	leg_title.add_theme_font_size_override("font_size", 12)
	leg_col.add_child(leg_title)

	var swatches := GridContainer.new()
	swatches.columns = 2
	swatches.add_theme_constant_override("h_separation", 12)
	swatches.add_theme_constant_override("v_separation", 4)
	leg_col.add_child(swatches)
	_add_swatch(swatches, "Floresta Verde", Color("#1b7a3d"))
	_add_swatch(swatches, "Área Aberta", Color("#c79f62"))
	_add_swatch(swatches, "Borda (Tocos)", Color("#6e853c"))
	_add_swatch(swatches, "Oceano", Color("#1d5b8c"))

	_clearing_label = Label.new()
	_clearing_label.add_theme_color_override("font_color", Color("#fde047"))
	_clearing_label.add_theme_font_size_override("font_size", 12)
	leg_col.add_child(_clearing_label)

	# Pending Dock
	_pending_panel = _make_panel(Color(0.055, 0.09, 0.16, 0.94), Color("#eab308"), 2, 6, true)
	_pending_panel.visible = false
	_pending_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_ui_root.add_child(_pending_panel)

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
	pend_title.add_theme_font_size_override("font_size", 12)
	pend_col.add_child(pend_title)

	_pending_list = HFlowContainer.new()
	_pending_list.add_theme_constant_override("h_separation", 6)
	_pending_list.add_theme_constant_override("v_separation", 6)
	pend_col.add_child(_pending_list)

	# Toast Banner
	_toast_panel = _make_panel(Color(0.08, 0.32, 0.18, 0.96), Color("#4ade80"), 2, 6, true)
	_toast_panel.visible = false
	_toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui_root.add_child(_toast_panel)

	var toast_margin := MarginContainer.new()
	toast_margin.add_theme_constant_override("margin_left", 14)
	toast_margin.add_theme_constant_override("margin_right", 14)
	toast_margin.add_theme_constant_override("margin_top", 8)
	toast_margin.add_theme_constant_override("margin_bottom", 8)
	_toast_panel.add_child(toast_margin)

	_toast_label = Label.new()
	_toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_toast_label.add_theme_color_override("font_color", Color("#f0fdf4"))
	_toast_label.add_theme_font_size_override("font_size", 13)
	toast_margin.add_child(_toast_label)


func _create_ui_theme() -> Theme:
	var t := Theme.new()
	t.default_font = _ui_font
	t.default_font_size = 14

	var input_normal := StyleBoxFlat.new()
	input_normal.bg_color = Color("#0b1320")
	input_normal.border_color = Color("#334155")
	input_normal.set_border_width_all(2)
	input_normal.set_corner_radius_all(4)
	input_normal.content_margin_left = 10
	input_normal.content_margin_right = 10
	input_normal.content_margin_top = 4
	input_normal.content_margin_bottom = 4

	var input_focus := input_normal.duplicate()
	input_focus.border_color = Color("#facc15")

	t.set_stylebox("normal", "LineEdit", input_normal)
	t.set_stylebox("focus", "LineEdit", input_focus)
	t.set_color("font_color", "LineEdit", Color("#f8fafc"))
	t.set_color("font_placeholder_color", "LineEdit", Color("#64748b"))

	var scroll_grab := StyleBoxFlat.new()
	scroll_grab.bg_color = Color("#334155")
	scroll_grab.set_corner_radius_all(3)
	t.set_stylebox("grabber", "VScrollBar", scroll_grab)
	return t


func _is_mobile_layout() -> bool:
	var vp := get_viewport_rect().size
	return vp.x < 768.0


func _apply_responsive_layout() -> void:
	var vp := get_viewport_rect().size
	var is_mobile := vp.x < 768.0

	_controls_flow.visible = not is_mobile
	_stats_box.visible = not is_mobile
	_btn_mob_git.visible = is_mobile
	_btn_mobile_search.visible = is_mobile
	_bottom_bar.visible = is_mobile
	_brand_sub_lbl.visible = vp.x >= 1340.0
	_brand_title_lbl.text = "GODOT BR" if vp.x < 430.0 else "GODOT BR COMMUNITY"

	var top_h := 50.0 if is_mobile else 58.0
	_topbar.custom_minimum_size = Vector2(0, top_h)
	_topbar.offset_left = 0.0
	_topbar.offset_top = 0.0
	_topbar.offset_right = 0.0
	_topbar.offset_bottom = top_h

	var ranking_needed_h := 74.0 + float(maxi(1, contributors.size())) * 54.0

	if is_mobile:
		var bot_h := 58.0
		_bottom_bar.position = Vector2(0, vp.y - bot_h)
		_bottom_bar.size = Vector2(vp.x, bot_h)

		_mobile_search_bar.visible = _mobile_search_open
		_mobile_search_bar.position = Vector2(8, top_h + 6)
		_mobile_search_bar.size = Vector2(vp.x - 16, 60)

		var toast_y := top_h + (72.0 if _mobile_search_open else 8.0)
		_toast_panel.position = Vector2(8, toast_y)
		_toast_panel.size = Vector2(vp.x - 16, 46)

		# Single-sheet discipline on mobile so panels never collide
		var sheet_max_h := maxf(180.0, (vp.y - top_h - bot_h - 24.0) * 0.62)

		var rank_h := clampf(ranking_needed_h, 130.0, sheet_max_h)
		_ranking_panel.position = Vector2(8, vp.y - bot_h - rank_h - 8)
		_ranking_panel.size = Vector2(vp.x - 16, rank_h)

		var insp_content_h := _inspector_body.get_combined_minimum_size().y
		var insp_scroll_h := minf(insp_content_h, sheet_max_h - 70.0)
		_inspector_scroll.custom_minimum_size = Vector2(0, insp_scroll_h)
		var insp_h := clampf(insp_scroll_h + 70.0, 140.0, sheet_max_h)
		_inspector_panel.custom_minimum_size = Vector2(vp.x - 16, 0)
		_inspector_panel.position = Vector2(8, vp.y - bot_h - insp_h - 8)
		_inspector_panel.size = Vector2(vp.x - 16, insp_h)

		var any_sheet_open := _ranking_panel.visible or _inspector_panel.visible
		_legend_panel.visible = not any_sheet_open
		_legend_panel.position = Vector2(vp.x - 226, vp.y - bot_h - 110)
		_legend_panel.size = Vector2(218, 102)

		_pending_panel.position = Vector2(8, vp.y - bot_h - 208)
		_pending_panel.size = Vector2(vp.x - 16, 90)
		if any_sheet_open:
			_pending_panel.visible = false
	else:
		_mobile_search_bar.visible = false
		_legend_panel.visible = true

		_toast_panel.position = Vector2(maxf(12.0, (vp.x - 440.0) * 0.5), top_h + 12.0)
		_toast_panel.size = Vector2(minf(440.0, vp.x - 24.0), 40.0)

		var rank_max_h := maxf(160.0, vp.y - top_h - 140.0)
		_ranking_panel.position = Vector2(14, top_h + 14)
		_ranking_panel.size = Vector2(292, clampf(ranking_needed_h, 124.0, rank_max_h))

		var insp_max_h := maxf(220.0, vp.y - top_h - 150.0)
		var content_h := _inspector_body.get_combined_minimum_size().y
		var scroll_h := minf(content_h, insp_max_h - 62.0)
		_inspector_scroll.custom_minimum_size = Vector2(0, scroll_h)
		var insp_h := clampf(scroll_h + 62.0, 120.0, insp_max_h)
		_inspector_panel.position = Vector2(vp.x - 344, top_h + 14)
		_inspector_panel.custom_minimum_size = Vector2(330, 0)
		_inspector_panel.size = Vector2(330, insp_h)

		_legend_panel.position = Vector2(vp.x - 266, vp.y - 118)
		_legend_panel.size = Vector2(252, 104)

		_pending_panel.position = Vector2(14, vp.y - 108)
		_pending_panel.size = Vector2(292, 94)


func _update_screen_city_labels(delta := 0.0) -> void:
	var vp_size := get_viewport_rect().size
	var cam_pos := camera.position
	var cam_zoom := camera.zoom.x
	var cam_changed := cam_pos != _last_cam_pos or cam_zoom != _last_cam_zoom or vp_size != _last_vp_size
	if map_world.has_active_trails:
		_travel_label_accum += delta
		if _travel_label_accum >= 0.25:
			_travel_label_accum = 0.0
			_labels_dirty = true
	if not cam_changed and not _labels_dirty:
		return

	_last_cam_pos = cam_pos
	_last_cam_zoom = cam_zoom
	_last_vp_size = vp_size
	_labels_dirty = false

	if _cached_label_style == null:
		_cached_label_style = StyleBoxFlat.new()
		_cached_label_style.bg_color = Color(0.05, 0.08, 0.14, 0.9)
		_cached_label_style.border_color = Color("#334155")
		_cached_label_style.set_border_width_all(1)
		_cached_label_style.set_corner_radius_all(3)
		_cached_label_style.content_margin_left = 6
		_cached_label_style.content_margin_right = 6
		_cached_label_style.content_margin_top = 2
		_cached_label_style.content_margin_bottom = 2

	var labels := map_world.get_visible_city_labels(cam_zoom)
	while _city_label_pool.size() < labels.size():
		var lbl := Label.new()
		lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		lbl.add_theme_font_size_override("font_size", 12)
		lbl.add_theme_stylebox_override("normal", _cached_label_style)
		_city_labels_overlay.add_child(lbl)
		_city_label_pool.append(lbl)

	var vp_half := vp_size * 0.5
	const COL_HL := Color("#fde047")
	const COL_PLAIN := Color("#f8fafc")
	for i in range(_city_label_pool.size()):
		var lbl := _city_label_pool[i]
		if i >= labels.size():
			lbl.visible = false
			continue
		var item := labels[i]
		lbl.visible = true
		var txt := str(item["text"])
		var is_hl := bool(item["has_members"]) or bool(item["is_selected"])
		var text_changed := lbl.text != txt
		if text_changed:
			lbl.text = txt
		if not lbl.has_meta("hl") or bool(lbl.get_meta("hl")) != is_hl:
			lbl.set_meta("hl", is_hl)
			lbl.add_theme_color_override("font_color", COL_HL if is_hl else COL_PLAIN)
		var sz: Vector2
		if text_changed or not lbl.has_meta("sz"):
			sz = lbl.get_combined_minimum_size()
			lbl.set_meta("sz", sz)
		else:
			sz = lbl.get_meta("sz")
		var screen_pos: Vector2 = ((item["world_pos"] as Vector2) - cam_pos) * cam_zoom + vp_half
		lbl.position = Vector2(roundf(screen_pos.x - sz.x * 0.5), roundf(screen_pos.y - sz.y))


func _rebuild_ranking() -> void:
	for child in _ranking_list.get_children():
		_ranking_list.remove_child(child)
		child.queue_free()
	_ranking_travel_rows.clear()

	if _rank_row_sb == null:
		_rank_row_sb = _make_btn_style(Color("#0b1320"), Color("#1e293b"), 4)
		_rank_row_hover_sb = _make_btn_style(Color("#131f33"), Color("#facc15"), 4)

	var ranked := sort_contributors_by_commits(contributors)
	var now_unix := Time.get_unix_time_from_system()
	for idx in range(ranked.size()):
		var c: Dictionary = ranked[idx]
		var pos := idx + 1
		var tstate := BrazilMap.get_travel_state(c, city_by_id, now_unix)
		var eff_cid := str(tstate["effective_city_id"])
		var city: Dictionary = city_by_id.get(eff_cid, {}) if not eff_cid.is_empty() else {}
		var city_lbl := "%s - %s" % [str(city["name"]), str(city["state"])] if not city.is_empty() else "Sem cidade"
		if bool(tstate["is_traveling"]):
			var dest_c: Dictionary = city_by_id.get(str(tstate["to_city_id"]), {})
			city_lbl = "Viajando -> %s (%s)" % [str(dest_c.get("name", "")), BrazilMap.format_duration(float(tstate["remaining_sec"]))]

		var row_btn := Button.new()
		row_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		row_btn.custom_minimum_size = Vector2(0, 48)
		row_btn.add_theme_stylebox_override("normal", _rank_row_sb)
		row_btn.add_theme_stylebox_override("hover", _rank_row_hover_sb)
		row_btn.add_theme_stylebox_override("pressed", _rank_row_hover_sb)
		row_btn.add_theme_stylebox_override("focus", _rank_row_hover_sb)
		row_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

		var hbox := HBoxContainer.new()
		hbox.set_anchors_preset(Control.PRESET_FULL_RECT)
		hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hbox.add_theme_constant_override("separation", 8)
		row_btn.add_child(hbox)

		var pos_lbl := Label.new()
		pos_lbl.text = "#%d" % pos
		pos_lbl.custom_minimum_size = Vector2(30, 0)
		pos_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		pos_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		pos_lbl.add_theme_color_override("font_color", Color("#facc15") if pos == 1 else (Color("#e2e8f0") if pos == 2 else (Color("#fb923c") if pos == 3 else Color("#94a3b8"))))
		pos_lbl.add_theme_font_size_override("font_size", 13)
		hbox.add_child(pos_lbl)

		var av := TextureRect.new()
		av.texture = PixelSprites.create_character_texture(c.get("appearance", {}), 2, false)
		av.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		av.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		av.custom_minimum_size = Vector2(26, 32)
		hbox.add_child(av)

		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.alignment = BoxContainer.ALIGNMENT_CENTER
		info.add_theme_constant_override("separation", 0)
		hbox.add_child(info)

		var n_lbl := Label.new()
		n_lbl.text = str(c.get("name", ""))
		n_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		n_lbl.add_theme_color_override("font_color", Color("#f8fafc"))
		n_lbl.add_theme_font_size_override("font_size", 14)
		info.add_child(n_lbl)

		var c_lbl := Label.new()
		c_lbl.text = city_lbl
		c_lbl.add_theme_color_override("font_color", Color("#facc15") if bool(tstate["is_traveling"]) else Color("#94a3b8"))
		c_lbl.add_theme_font_size_override("font_size", 12)
		info.add_child(c_lbl)
		if bool(tstate["is_traveling"]):
			_ranking_travel_rows.append({"label": c_lbl, "contributor": c})

		var cnt_lbl := Label.new()
		cnt_lbl.text = " %d " % int(c.get("commits", 0))
		cnt_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		cnt_lbl.add_theme_color_override("font_color", Color("#4ade80"))
		cnt_lbl.add_theme_font_size_override("font_size", 13)
		hbox.add_child(cnt_lbl)

		row_btn.pressed.connect(func():
			if _is_mobile_layout():
				_set_ranking_visible(false)
			_select_contributor(c, city)
		)
		_ranking_list.add_child(row_btn)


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

	_pending_panel.visible = count > 0 and not (_is_mobile_layout() and (_ranking_panel.visible or _inspector_panel.visible))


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
	_active_selection_kind = "contributor"
	_active_selection_id = str(c.get("id", ""))
	map_world.selected_kind = "contributor"
	map_world.selected_id = _active_selection_id
	_labels_dirty = true
	if _is_mobile_layout():
		_ranking_panel.visible = false
	_show_contributor_inspector(c, city)
	var live_pos := map_world.get_contributor_world_position(_active_selection_id)
	if live_pos.x >= 0.0:
		_fly_camera_to_world_pos(live_pos, maxf(camera.zoom.x, 2.25))
	elif not city.is_empty():
		_fly_camera_to_city(str(city["id"]), maxf(camera.zoom.x, 2.25))


func _select_city(city: Dictionary, members: Array) -> void:
	_active_selection_kind = "city"
	_active_selection_id = str(city.get("id", ""))
	map_world.selected_kind = "city"
	map_world.selected_id = _active_selection_id
	_labels_dirty = true
	if _is_mobile_layout():
		_ranking_panel.visible = false
	_show_city_inspector(city, members)
	_fly_camera_to_city(_active_selection_id, maxf(camera.zoom.x, 2.0))


func _fly_camera_to_city(city_id: String, target_zoom: float) -> void:
	var pos := map_world.get_city_world_position(city_id)
	if pos.x < 0.0:
		return
	_fly_camera_to_world_pos(pos, target_zoom)


func _fly_camera_to_world_pos(pos: Vector2, target_zoom: float) -> void:
	var offset := Vector2.ZERO
	if _is_mobile_layout() and _inspector_panel.visible:
		var sheet_h := maxf(240.0, _inspector_panel.size.y)
		offset.y = (sheet_h * 0.45) / maxf(target_zoom, 0.5)
	camera.fly_to_world_point(pos + offset, target_zoom)


func _refresh_open_inspector() -> void:
	if not _inspector_panel.visible:
		return
	if _active_selection_kind == "settings" or _active_selection_kind == "contribute" or _active_selection_kind == "add_city":
		return
	if _active_selection_kind == "city" and city_by_id.has(_active_selection_id):
		var city: Dictionary = city_by_id[_active_selection_id]
		var members := _get_city_members(_active_selection_id)
		_show_city_inspector(city, members)
	elif _active_selection_kind == "contributor":
		var now_unix := Time.get_unix_time_from_system()
		for c in contributors:
			if str(c.get("id", "")) == _active_selection_id:
				var tstate := BrazilMap.get_travel_state(c, city_by_id, now_unix)
				var cid := str(tstate["to_city_id"]) if bool(tstate["is_traveling"]) else str(tstate["effective_city_id"])
				var city: Dictionary = city_by_id.get(cid, {}) if not cid.is_empty() else {}
				_show_contributor_inspector(c, city)
				return


func _get_city_members(city_id: String) -> Array:
	var members := []
	var now_unix := Time.get_unix_time_from_system()
	for m in contributors:
		var tstate := BrazilMap.get_travel_state(m, city_by_id, now_unix)
		if not bool(tstate["is_traveling"]) and str(tstate["effective_city_id"]) == city_id:
			members.append(m)
	return members


func _clear_selection() -> void:
	_active_selection_kind = ""
	_active_selection_id = ""
	map_world.selected_kind = ""
	map_world.selected_id = ""
	_labels_dirty = true
	_inspector_panel.visible = false
	call_deferred("_apply_responsive_layout")


func _show_contributor_inspector(c: Dictionary, city: Dictionary) -> void:
	_clear_inspector_body()
	_inspector_panel.visible = true

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	_inspector_body.add_child(head)

	var av_frame := _make_panel(Color("#0b1320"), Color("#334155"), 2, 4, false)
	av_frame.custom_minimum_size = Vector2(54, 62)
	head.add_child(av_frame)
	var avatar := TextureRect.new()
	avatar.texture = PixelSprites.create_character_texture(c.get("appearance", {}), 3, false)
	avatar.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	avatar.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	av_frame.add_child(avatar)

	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 2)
	head.add_child(info)

	var role_lbl := Label.new()
	role_lbl.text = str(c.get("role", "Contribuidor")).to_upper()
	role_lbl.add_theme_color_override("font_color", Color("#4ade80"))
	role_lbl.add_theme_font_size_override("font_size", 11)
	info.add_child(role_lbl)

	var name_lbl := Label.new()
	name_lbl.text = str(c.get("name", ""))
	name_lbl.add_theme_color_override("font_color", Color("#facc15"))
	name_lbl.add_theme_font_size_override("font_size", 17)
	info.add_child(name_lbl)

	var gh := str(c.get("github", ""))
	if not gh.is_empty():
		var gh_btn := LinkButton.new()
		gh_btn.text = "@" + gh
		gh_btn.uri = "https://github.com/" + gh.uri_encode()
		gh_btn.add_theme_color_override("font_color", Color("#38bdf8"))
		info.add_child(gh_btn)

	var tstate := BrazilMap.get_travel_state(c, city_by_id, Time.get_unix_time_from_system())
	var is_walking := bool(tstate["is_traveling"])
	var loc_txt := "Clique em uma cidade no mapa"
	if is_walking:
		var dest_c: Dictionary = city_by_id.get(str(tstate["to_city_id"]), {})
		loc_txt = "Viajando para %s (%s restantes)" % [
			str(dest_c.get("name", "")),
			BrazilMap.format_duration(float(tstate["remaining_sec"])),
		]
	elif not city.is_empty():
		loc_txt = "%s - %s (%s)" % [str(city["name"]), str(city["state"]), str(city["region"])]
	_add_meta_row("VIAGEM" if is_walking else "CIDADE", loc_txt)
	if not is_walking and not city.is_empty():
		var w: Dictionary = weather_by_city.get(str(city.get("id", "")), {})
		if not w.is_empty():
			_add_meta_row("CLIMA NA CIDADE", "%.1f°C • %s (ao vivo)" % [float(w.get("temp_c", 0.0)), str(w.get("label", ""))])
	_add_meta_row("COMMITS", str(int(c.get("commits", 0))))
	var last_msg := str(c.get("lastCommitMessage", ""))
	if not last_msg.is_empty():
		_add_meta_row("ÚLTIMO COMMIT", last_msg)

	var bio := Label.new()
	bio.text = str(c.get("bio", ""))
	bio.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	bio.add_theme_color_override("font_color", Color("#cbd5e1"))
	_inspector_body.add_child(bio)

	if not city.is_empty():
		var city_btn := _make_button("VER CIDADE: " + str(city["name"]).to_upper())
		city_btn.custom_minimum_size = Vector2(0, 44 if _is_mobile_layout() else 34)
		city_btn.pressed.connect(func(): _select_city(city, _get_city_members(str(city["id"]))))
		_inspector_body.add_child(city_btn)

	if not _current_github_login.is_empty() and str(c.get("github", "")).to_lower() == _current_github_login.to_lower():
		var edit_btn := _make_button("MUDAR NOME / CONFIGURAÇÕES", Color("#1e3a8a"), Color("#38bdf8"), Color("#1d4ed8"))
		edit_btn.custom_minimum_size = Vector2(0, 44 if _is_mobile_layout() else 34)
		edit_btn.pressed.connect(func(): _open_settings_panel(false))
		_inspector_body.add_child(edit_btn)

	call_deferred("_apply_responsive_layout")


func _show_city_inspector(city: Dictionary, members: Array) -> void:
	_clear_inspector_body()
	_inspector_panel.visible = true

	var city_id := str(city.get("id", ""))
	var tag := Label.new()
	tag.text = "%s  |  %s" % [str(city.get("region", "")).to_upper(), str(city.get("state", ""))]
	tag.add_theme_color_override("font_color", Color("#4ade80"))
	tag.add_theme_font_size_override("font_size", 11)
	_inspector_body.add_child(tag)

	var title := Label.new()
	title.text = str(city.get("name", ""))
	title.add_theme_color_override("font_color", Color("#facc15"))
	title.add_theme_font_size_override("font_size", 19)
	_inspector_body.add_child(title)

	var coords := Label.new()
	coords.text = "Lat %.2f  |  Lon %.2f" % [float(city.get("lat", 0.0)), float(city.get("lon", 0.0))]
	coords.add_theme_color_override("font_color", Color("#94a3b8"))
	coords.add_theme_font_size_override("font_size", 12)
	_inspector_body.add_child(coords)

	var w: Dictionary = weather_by_city.get(city_id, {})
	if not w.is_empty():
		var w_kind := str(w.get("kind", "clear"))
		var w_col := _weather_color(w_kind)
		var w_panel := _make_panel(Color("#0b1320"), w_col.darkened(0.35), 1, 5, false)
		_inspector_body.add_child(w_panel)
		var w_margin := MarginContainer.new()
		w_margin.add_theme_constant_override("margin_left", 10)
		w_margin.add_theme_constant_override("margin_right", 10)
		w_margin.add_theme_constant_override("margin_top", 6)
		w_margin.add_theme_constant_override("margin_bottom", 6)
		w_panel.add_child(w_margin)
		var w_box := VBoxContainer.new()
		w_box.add_theme_constant_override("separation", 2)
		w_margin.add_child(w_box)

		var w_head := Label.new()
		w_head.text = "CLIMA AO VIVO  •  %.1f°C — %s" % [float(w.get("temp_c", 0.0)), str(w.get("label", ""))]
		w_head.add_theme_color_override("font_color", w_col)
		w_head.add_theme_font_size_override("font_size", 13)
		w_head.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		w_box.add_child(w_head)

		var w_meta := Label.new()
		w_meta.text = "Sensação %.1f°C  |  Vento %d km/h  |  Chuva %.1f mm" % [
			float(w.get("feels_c", 0.0)),
			roundi(float(w.get("wind_kmh", 0.0))),
			float(w.get("precip_mm", 0.0)),
		]
		w_meta.add_theme_color_override("font_color", Color("#94a3b8"))
		w_meta.add_theme_font_size_override("font_size", 11)
		w_meta.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		w_box.add_child(w_meta)

	if not _current_github_login.is_empty():
		if not _is_logged_committer():
			var need_commit_btn := _make_button("PRECISA DE 1 COMMIT NO GIT PARA ENTRAR", Color("#78350f"), Color("#facc15"), Color("#92400e"))
			need_commit_btn.custom_minimum_size = Vector2(0, 44 if _is_mobile_layout() else 36)
			need_commit_btn.pressed.connect(func(): _open_contribute_panel(true))
			_inspector_body.add_child(need_commit_btn)
		else:
			var now_unix := Time.get_unix_time_from_system()
			var my_tstate := BrazilMap.get_travel_state(_current_login_contributor, city_by_id, now_unix)
			var is_walking := bool(my_tstate["is_traveling"])
			var my_eff_city := str(my_tstate["effective_city_id"])
			var my_pos: Vector2 = my_tstate["current_pos"]
			var dest_pos := map_world.get_city_world_position(city_id)

			if my_eff_city.is_empty() and not is_walking:
				var claim_btn := _make_button("MORAR AQUI (AO VIVO)", Color("#15803d"), Color("#4ade80"), Color("#166534"))
				claim_btn.custom_minimum_size = Vector2(0, 44 if _is_mobile_layout() else 36)
				claim_btn.pressed.connect(func():
					claim_btn.disabled = true
					claim_btn.text = "SALVANDO..."
					supabase.update_my_city(city_id)
				)
				_inspector_body.add_child(claim_btn)
			elif is_walking and str(my_tstate["to_city_id"]) == city_id:
				var walking_btn := _make_button(
					"EM VIAGEM PARA CÁ (%s)" % BrazilMap.format_duration(float(my_tstate["remaining_sec"])),
					Color("#78350f"),
					Color("#facc15"),
					Color("#78350f")
				)
				walking_btn.custom_minimum_size = Vector2(0, 44 if _is_mobile_layout() else 36)
				walking_btn.disabled = true
				_inspector_body.add_child(walking_btn)
			elif not is_walking and my_eff_city == city_id:
				var already_btn := _make_button("VOCÊ MORA AQUI", Color("#14532d"), Color("#22c55e"), Color("#14532d"))
				already_btn.custom_minimum_size = Vector2(0, 44 if _is_mobile_layout() else 36)
				already_btn.disabled = true
				_inspector_body.add_child(already_btn)
			else:
				var est_sec := BrazilMap.compute_travel_duration_sec(my_pos, dest_pos)
				var est_lbl := BrazilMap.format_duration(est_sec)
				var travel_btn := _make_button(
					"VIAJAR PARA %s (~%s)" % [str(city.get("name", "")).to_upper(), est_lbl],
					Color("#b45309"),
					Color("#facc15"),
					Color("#d97706")
				)
				travel_btn.custom_minimum_size = Vector2(0, 44 if _is_mobile_layout() else 36)
				travel_btn.pressed.connect(func():
					travel_btn.disabled = true
					travel_btn.text = "INICIANDO VIAGEM..."
					supabase.start_travel_to_city(my_pos, city_id, dest_pos, my_eff_city)
				)
				_inspector_body.add_child(travel_btn)
	else:
		var login_hint := _make_button("ENTRAR GITHUB PARA VIAJAR", Color("#1e293b"), Color("#38bdf8"), Color("#1d4ed8"))
		login_hint.custom_minimum_size = Vector2(0, 44 if _is_mobile_layout() else 36)
		login_hint.pressed.connect(_on_github_login_pressed)
		_inspector_body.add_child(login_hint)

		var git_hint := _make_button("COMO ENTRAR (ABRIR GIT)", Color("#1e293b"), Color("#eab308"), Color("#334155"))
		git_hint.custom_minimum_size = Vector2(0, 44 if _is_mobile_layout() else 34)
		git_hint.pressed.connect(func(): _open_contribute_panel(false))
		_inspector_body.add_child(git_hint)

	var sub := Label.new()
	sub.text = "MORADORES (%d)" % members.size()
	sub.add_theme_color_override("font_color", Color("#cbd5e1"))
	sub.add_theme_font_size_override("font_size", 12)
	_inspector_body.add_child(sub)

	if members.is_empty():
		var empty := Label.new()
		empty.text = "Nenhum jogador aqui ainda. Entre com GitHub e clique em 'Morar Aqui'!"
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		empty.add_theme_color_override("font_color", Color("#94a3b8"))
		_inspector_body.add_child(empty)
	else:
		for m in members:
			var mbtn := _make_button("%s  (%d commits)" % [str(m.get("name", "")), int(m.get("commits", 0))])
			mbtn.custom_minimum_size = Vector2(0, 44 if _is_mobile_layout() else 36)
			mbtn.alignment = HORIZONTAL_ALIGNMENT_LEFT
			mbtn.icon = PixelSprites.create_character_texture(m.get("appearance", {}), 2, false)
			mbtn.pressed.connect(func(): _select_contributor(m, city))
			_inspector_body.add_child(mbtn)

	call_deferred("_apply_responsive_layout")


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
			_select_city(city, _get_city_members(str(city["id"])))
			return


func _on_github_login_pressed() -> void:
	_btn_github_login.disabled = true
	_btn_github_login.text = "CONECTANDO..."
	_btn_mob_login.disabled = true
	_btn_mob_login.text = "..."
	supabase.start_github_login()


func _on_supabase_session_changed(github_login: String) -> void:
	_current_github_login = github_login
	_btn_github_login.disabled = false
	_btn_github_login.text = "ENTRAR GITHUB"
	_btn_mob_login.disabled = false
	_btn_mob_login.text = "ENTRAR"

	if github_login.is_empty():
		_current_login_contributor = {}
		_pending_welcome_after_gh_check = false
		_btn_github_login.visible = true
		_btn_my_player.visible = false
		_btn_settings.visible = false
		_btn_github_logout.visible = false
		_btn_mob_login.visible = true
		_btn_mob_player.visible = false
		_btn_mob_settings.visible = false
		_btn_mob_logout.visible = false
		if _active_selection_kind == "settings" or _active_selection_kind == "contribute":
			_clear_selection()
		_refresh_world_and_ui()
		return

	_btn_github_login.visible = false
	_btn_my_player.visible = true
	_btn_github_logout.visible = true
	_btn_mob_login.visible = false
	_btn_mob_player.visible = true
	_refresh_world_and_ui()
	if _is_logged_committer():
		_show_toast("Logado como @%s! Clique em qualquer cidade para morar nela." % github_login)
		_focus_logged_player()
	elif supabase.github_contributors_loaded_once:
		_show_toast("@%s ainda não tem commit no repositório! Abra o Git para enviar um PR." % github_login)
		_open_contribute_panel(true)


func _on_fresh_login_completed(_github_login: String) -> void:
	if _is_logged_committer():
		_open_settings_panel(true)
	elif supabase.github_contributors_loaded_once:
		_open_contribute_panel(true)
	else:
		_pending_welcome_after_gh_check = true
		_show_toast("Verificando seus commits no GitHub...")


func _on_github_contributors_check_finished(ok: bool) -> void:
	_refresh_world_and_ui()
	if _pending_welcome_after_gh_check:
		_pending_welcome_after_gh_check = false
		if _is_logged_committer():
			_open_settings_panel(true)
		elif not _current_github_login.is_empty():
			_open_contribute_panel(true)
		return

	if _verifying_commit_status:
		_verifying_commit_status = false
		if _is_logged_committer():
			_show_toast("Commit encontrado! Bem-vindo ao mapa, @%s!" % _current_github_login)
			_open_settings_panel(true)
		elif ok:
			_show_toast("Nenhum commit seu em main ainda. Envie um PR e tente novamente!")
			if _active_selection_kind == "contribute":
				_open_contribute_panel(true)
		else:
			_show_toast("Não foi possível consultar o GitHub agora. Tente novamente em instantes.")
			if _active_selection_kind == "contribute":
				_open_contribute_panel(true)


func _is_logged_committer() -> bool:
	return not _current_github_login.is_empty() and not _current_login_contributor.is_empty() and int(_current_login_contributor.get("commits", 0)) >= 1


func _sync_logged_in_action_buttons() -> void:
	if _current_github_login.is_empty():
		return
	var is_committer := _is_logged_committer()
	_btn_settings.visible = is_committer
	_btn_mob_settings.visible = is_committer
	_btn_mob_logout.visible = not is_committer


func _open_contribute_panel(is_commit_gate := false) -> void:
	_active_selection_kind = "contribute"
	_active_selection_id = ""
	map_world.selected_kind = ""
	map_world.selected_id = ""
	_labels_dirty = true
	if _is_mobile_layout():
		_ranking_panel.visible = false

	_clear_inspector_body()
	_inspector_panel.visible = true

	var is_mob := _is_mobile_layout()
	var tag := Label.new()
	tag.text = "COMMIT NECESSÁRIO PARA ENTRAR" if is_commit_gate else "CONTRIBUIR NO GIT"
	tag.add_theme_color_override("font_color", Color("#fb923c") if is_commit_gate else Color("#facc15"))
	tag.add_theme_font_size_override("font_size", 11)
	_inspector_body.add_child(tag)

	var title := Label.new()
	title.text = ("Falta seu 1º commit, @%s!" % _current_github_login) if (is_commit_gate and not _current_github_login.is_empty()) else "Participe do Godot BR!"
	title.add_theme_color_override("font_color", Color("#facc15"))
	title.add_theme_font_size_override("font_size", 18)
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_inspector_body.add_child(title)

	var desc := Label.new()
	desc.text = "Para ganhar um personagem no mapa, escolher cidade e viajar ao vivo, não basta logar: você precisa de pelo menos 1 commit aceito na branch main do repositório."
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.add_theme_color_override("font_color", Color("#cbd5e1"))
	desc.add_theme_font_size_override("font_size", 13)
	_inspector_body.add_child(desc)

	_add_meta_row("PASSO 1", "Abra o repositório no GitHub e faça um Fork")
	_add_meta_row("PASSO 2", "Faça qualquer commit (código, docs ou melhoria) e abra um Pull Request")
	_add_meta_row("PASSO 3", "Assim que seu PR for aceito em main, entre ou clique em Verificar")

	var repo_btn := _make_button("ABRIR REPOSITÓRIO NO GIT", Color("#15803d"), Color("#4ade80"), Color("#166534"))
	repo_btn.custom_minimum_size = Vector2(0, 44 if is_mob else 36)
	repo_btn.pressed.connect(func(): OS.shell_open(SupabaseClient.GITHUB_REPO_URL))
	_inspector_body.add_child(repo_btn)

	var fork_btn := _make_button("FAZER FORK E COMMITAR", Color("#b45309"), Color("#facc15"), Color("#d97706"))
	fork_btn.custom_minimum_size = Vector2(0, 44 if is_mob else 36)
	fork_btn.pressed.connect(func(): OS.shell_open(SupabaseClient.GITHUB_FORK_URL))
	_inspector_body.add_child(fork_btn)

	if not _current_github_login.is_empty():
		var verify_btn := _make_button("JÁ COMMITEI (VERIFICAR)", Color("#1e3a8a"), Color("#38bdf8"), Color("#1d4ed8"))
		verify_btn.custom_minimum_size = Vector2(0, 44 if is_mob else 36)
		if _verifying_commit_status:
			verify_btn.disabled = true
			verify_btn.text = "VERIFICANDO..."
		verify_btn.pressed.connect(func():
			_verifying_commit_status = true
			verify_btn.disabled = true
			verify_btn.text = "VERIFICANDO..."
			supabase.fetch_github_contributors(true)
		)
		_inspector_body.add_child(verify_btn)

		var logout_btn := _make_button("SAIR DA CONTA (@%s)" % _current_github_login, Color("#7f1d1d"), Color("#f87171"), Color("#991b1b"))
		logout_btn.custom_minimum_size = Vector2(0, 44 if is_mob else 34)
		logout_btn.pressed.connect(func(): supabase.sign_out())
		_inspector_body.add_child(logout_btn)
	else:
		var login_btn := _make_button("JÁ COMMITEI • ENTRAR GITHUB", Color("#1e3a8a"), Color("#38bdf8"), Color("#1d4ed8"))
		login_btn.custom_minimum_size = Vector2(0, 44 if is_mob else 36)
		login_btn.pressed.connect(_on_github_login_pressed)
		_inspector_body.add_child(login_btn)

	call_deferred("_apply_responsive_layout")


func _on_display_name_saved(new_name: String) -> void:
	var shown := new_name if not new_name.is_empty() else "@" + _current_github_login
	var was_welcome := _settings_is_welcome
	_settings_is_welcome = false
	_refresh_world_and_ui()
	var my_cid = _current_login_contributor.get("cityId", null)
	if was_welcome and (my_cid == null or str(my_cid).is_empty()):
		_clear_selection()
		_show_toast("Nome definido para %s! Clique em uma cidade para morar nela." % shown)
	else:
		_show_toast("Nome atualizado para %s!" % shown)
		_focus_logged_player()


func _open_settings_panel(is_welcome := false) -> void:
	if _current_github_login.is_empty():
		_on_github_login_pressed()
		return
	if not _is_logged_committer():
		_open_contribute_panel(true)
		return
	_settings_is_welcome = is_welcome
	_active_selection_kind = "settings"
	_active_selection_id = ""
	map_world.selected_kind = ""
	map_world.selected_id = ""
	if _is_mobile_layout():
		_ranking_panel.visible = false

	_clear_inspector_body()
	_inspector_panel.visible = true

	var tag := Label.new()
	tag.text = "PRIMEIRO ACESSO  •  PERFIL" if is_welcome else "CONFIGURAÇÕES"
	tag.add_theme_color_override("font_color", Color("#4ade80"))
	tag.add_theme_font_size_override("font_size", 11)
	_inspector_body.add_child(tag)

	var title := Label.new()
	title.text = ("Bem-vindo, @%s!" % _current_github_login) if is_welcome else "Configurações do Jogador"
	title.add_theme_color_override("font_color", Color("#facc15"))
	title.add_theme_font_size_override("font_size", 18)
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_inspector_body.add_child(title)

	var desc := Label.new()
	desc.text = "Escolha como seu nome aparece no mapa, no ranking e nas viagens ao vivo para todos."
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.add_theme_color_override("font_color", Color("#cbd5e1"))
	desc.add_theme_font_size_override("font_size", 13)
	_inspector_body.add_child(desc)

	var field_lbl := Label.new()
	field_lbl.text = "NOME DE EXIBIÇÃO (1 A 32 CARACTERES)"
	field_lbl.add_theme_color_override("font_color", Color("#94a3b8"))
	field_lbl.add_theme_font_size_override("font_size", 11)
	_inspector_body.add_child(field_lbl)

	var is_mob := _is_mobile_layout()
	var name_input := LineEdit.new()
	name_input.text = supabase.get_default_display_name(_current_login_contributor)
	name_input.placeholder_text = "Seu nome no mapa..."
	name_input.max_length = 32
	name_input.custom_minimum_size = Vector2(0, 44 if is_mob else 36)
	name_input.add_theme_font_size_override("font_size", 16 if is_mob else 14)
	_inspector_body.add_child(name_input)

	var err_lbl := Label.new()
	err_lbl.visible = false
	err_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	err_lbl.add_theme_color_override("font_color", Color("#f87171"))
	err_lbl.add_theme_font_size_override("font_size", 12)
	_inspector_body.add_child(err_lbl)

	var save_btn := _make_button("SALVAR NOME", Color("#15803d"), Color("#4ade80"), Color("#166534"))
	save_btn.custom_minimum_size = Vector2(0, 44 if is_mob else 36)
	_inspector_body.add_child(save_btn)

	var submit_name := func():
		var clean := name_input.text.strip_edges()
		if clean.is_empty():
			err_lbl.text = "Digite pelo menos 1 caractere para seu nome."
			err_lbl.visible = true
			return
		err_lbl.visible = false
		save_btn.disabled = true
		save_btn.text = "SALVANDO..."
		supabase.update_my_display_name(clean)

	save_btn.pressed.connect(submit_name)
	name_input.text_submitted.connect(func(_txt: String): submit_name.call())

	if not supabase.get_my_saved_display_name().is_empty():
		var reset_btn := _make_button("RESTAURAR PADRÃO (@%s)" % _current_github_login)
		reset_btn.custom_minimum_size = Vector2(0, 44 if is_mob else 34)
		reset_btn.pressed.connect(func():
			reset_btn.disabled = true
			reset_btn.text = "RESTAURANDO..."
			supabase.update_my_display_name("")
		)
		_inspector_body.add_child(reset_btn)

	var skip_btn := _make_button("CONTINUAR E ESCOLHER CIDADE" if is_welcome else "VER MEU PERSONAGEM")
	skip_btn.custom_minimum_size = Vector2(0, 44 if is_mob else 34)
	skip_btn.pressed.connect(func():
		_settings_is_welcome = false
		if is_welcome and _current_login_contributor.get("cityId", null) == null:
			_clear_selection()
			_show_toast("Clique em qualquer cidade no mapa para morar nela!")
		else:
			_focus_logged_player()
	)
	_inspector_body.add_child(skip_btn)

	var logout_btn := _make_button("SAIR DA CONTA (@%s)" % _current_github_login, Color("#7f1d1d"), Color("#f87171"), Color("#991b1b"))
	logout_btn.custom_minimum_size = Vector2(0, 44 if is_mob else 34)
	logout_btn.pressed.connect(func():
		_settings_is_welcome = false
		supabase.sign_out()
	)
	_inspector_body.add_child(logout_btn)

	call_deferred("_apply_responsive_layout")
	call_deferred("_safe_focus_line_edit", name_input, true)


func _on_profiles_loaded(_profiles: Array) -> void:
	_refresh_world_and_ui()


func _on_cities_loaded(_remote_cities: Array) -> void:
	_refresh_world_and_ui()


func _on_city_created(new_city: Dictionary) -> void:
	_refresh_world_and_ui()
	var cid := str(new_city.get("id", ""))
	var cname := str(new_city.get("name", cid))
	var cstate := str(new_city.get("state", ""))
	_show_toast("Cidade %s - %s adicionada ao mapa!" % [cname, cstate])
	if city_by_id.has(cid):
		_select_city(city_by_id[cid], _get_city_members(cid))


func _on_city_create_failed(message: String) -> void:
	if is_instance_valid(_add_city_status_lbl):
		_add_city_status_lbl.text = message
		_add_city_status_lbl.add_theme_color_override("font_color", Color("#f87171"))
		_add_city_status_lbl.visible = true
	else:
		_show_toast(message)


func _find_existing_city(city_name: String, state_uf: String) -> Dictionary:
	var target_name := CityValidator.normalize_text(city_name)
	var target_uf := state_uf.strip_edges().to_upper()
	for c in cities:
		if CityValidator.normalize_text(str(c.get("name", ""))) == target_name and str(c.get("state", "")).to_upper() == target_uf:
			return c
	return {}


func _open_add_city_panel() -> void:
	if _current_github_login.is_empty():
		_active_selection_kind = "add_city"
		_active_selection_id = ""
		map_world.selected_kind = ""
		map_world.selected_id = ""
		_labels_dirty = true
		if _is_mobile_layout():
			_ranking_panel.visible = false
		_clear_inspector_body()
		_inspector_panel.visible = true

		var tag := Label.new()
		tag.text = "NOVA CIDADE"
		tag.add_theme_color_override("font_color", Color("#4ade80"))
		tag.add_theme_font_size_override("font_size", 11)
		_inspector_body.add_child(tag)

		var title := Label.new()
		title.text = "Adicionar Cidade ao Mapa"
		title.add_theme_color_override("font_color", Color("#facc15"))
		title.add_theme_font_size_override("font_size", 18)
		_inspector_body.add_child(title)

		var msg := Label.new()
		msg.text = "Entre com sua conta GitHub (com pelo menos 1 commit no repositório) para validar e cadastrar novas cidades brasileiras."
		msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		msg.add_theme_color_override("font_color", Color("#cbd5e1"))
		_inspector_body.add_child(msg)

		var is_mob := _is_mobile_layout()
		var login_btn := _make_button("ENTRAR GITHUB", Color("#15803d"), Color("#4ade80"), Color("#166534"))
		login_btn.custom_minimum_size = Vector2(0, 44 if is_mob else 36)
		login_btn.pressed.connect(_on_github_login_pressed)
		_inspector_body.add_child(login_btn)

		var git_btn := _make_button("ABRIR GIT PARA COMMITAR", Color("#1e293b"), Color("#eab308"), Color("#334155"))
		git_btn.custom_minimum_size = Vector2(0, 44 if is_mob else 34)
		git_btn.pressed.connect(func(): _open_contribute_panel(false))
		_inspector_body.add_child(git_btn)
		call_deferred("_apply_responsive_layout")
		return

	if not _is_logged_committer():
		_open_contribute_panel(true)
		return

	_active_selection_kind = "add_city"
	_active_selection_id = ""
	map_world.selected_kind = ""
	map_world.selected_id = ""
	_labels_dirty = true
	if _is_mobile_layout():
		_ranking_panel.visible = false

	_clear_inspector_body()
	_inspector_panel.visible = true
	var is_mob := _is_mobile_layout()

	var tag := Label.new()
	tag.text = "NOVA CIDADE  •  VALIDAÇÃO IBGE"
	tag.add_theme_color_override("font_color", Color("#4ade80"))
	tag.add_theme_font_size_override("font_size", 11)
	_inspector_body.add_child(tag)

	var title := Label.new()
	title.text = "Adicionar Cidade do Brasil"
	title.add_theme_color_override("font_color", Color("#facc15"))
	title.add_theme_font_size_override("font_size", 18)
	_inspector_body.add_child(title)

	var desc := Label.new()
	desc.text = "O sistema consulta o IBGE e o geocódigo oficial para confirmar se o município existe antes de liberá-lo no mapa."
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.add_theme_color_override("font_color", Color("#cbd5e1"))
	desc.add_theme_font_size_override("font_size", 12)
	_inspector_body.add_child(desc)

	var name_input := LineEdit.new()
	name_input.placeholder_text = "Nome da cidade (ex: Gravatá, Caruaru)"
	name_input.max_length = 60
	name_input.custom_minimum_size = Vector2(0, 44 if is_mob else 36)
	name_input.add_theme_font_size_override("font_size", 16 if is_mob else 14)
	_inspector_body.add_child(name_input)

	var uf_opt := OptionButton.new()
	uf_opt.custom_minimum_size = Vector2(0, 44 if is_mob else 34)
	uf_opt.add_item("UF: Qualquer estado")
	uf_opt.set_item_metadata(0, "")
	for i in range(1, CityValidator.UF_LIST.size()):
		var uf := CityValidator.UF_LIST[i]
		uf_opt.add_item("UF: " + uf)
		uf_opt.set_item_metadata(i, uf)
	_inspector_body.add_child(uf_opt)

	_add_city_validate_btn = _make_button("VALIDAR CIDADE NO IBGE", Color("#1e3a8a"), Color("#38bdf8"), Color("#1d4ed8"))
	_add_city_validate_btn.custom_minimum_size = Vector2(0, 44 if is_mob else 36)
	_inspector_body.add_child(_add_city_validate_btn)

	_add_city_status_lbl = Label.new()
	_add_city_status_lbl.visible = false
	_add_city_status_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_add_city_status_lbl.add_theme_font_size_override("font_size", 12)
	_inspector_body.add_child(_add_city_status_lbl)

	_add_city_results_box = VBoxContainer.new()
	_add_city_results_box.add_theme_constant_override("separation", 6)
	_inspector_body.add_child(_add_city_results_box)

	var run_validation := func():
		var q := name_input.text.strip_edges()
		if q.length() < 2:
			_add_city_status_lbl.text = "Digite o nome do município (mínimo 2 letras)."
			_add_city_status_lbl.add_theme_color_override("font_color", Color("#f87171"))
			_add_city_status_lbl.visible = true
			return
		for ch in _add_city_results_box.get_children():
			_add_city_results_box.remove_child(ch)
			ch.queue_free()
		_add_city_validate_btn.disabled = true
		_add_city_validate_btn.text = "VALIDANDO NO IBGE..."
		_add_city_status_lbl.text = "Consultando IBGE e localizando coordenadas..."
		_add_city_status_lbl.add_theme_color_override("font_color", Color("#94a3b8"))
		_add_city_status_lbl.visible = true
		var uf_val := str(uf_opt.get_selected_metadata())
		city_validator.validate_city(q, uf_val)

	_add_city_validate_btn.pressed.connect(run_validation)
	name_input.text_submitted.connect(func(_txt: String): run_validation.call())

	call_deferred("_apply_responsive_layout")
	call_deferred("_safe_focus_line_edit", name_input, false)


func _on_city_validation_finished(ok: bool, candidates: Array, error_msg: String) -> void:
	if is_instance_valid(_add_city_validate_btn):
		_add_city_validate_btn.disabled = false
		_add_city_validate_btn.text = "VALIDAR CIDADE NO IBGE"
	if not is_instance_valid(_add_city_status_lbl) or not is_instance_valid(_add_city_results_box):
		return

	for ch in _add_city_results_box.get_children():
		_add_city_results_box.remove_child(ch)
		ch.queue_free()

	if not ok or candidates.is_empty():
		_add_city_status_lbl.text = error_msg if not error_msg.is_empty() else "Cidade não encontrada."
		_add_city_status_lbl.add_theme_color_override("font_color", Color("#f87171"))
		_add_city_status_lbl.visible = true
		call_deferred("_apply_responsive_layout")
		return

	_add_city_status_lbl.text = "%d %s:" % [candidates.size(), "município encontrado" if candidates.size() == 1 else "municípios encontrados"]
	_add_city_status_lbl.add_theme_color_override("font_color", Color("#4ade80"))
	_add_city_status_lbl.visible = true

	var is_mob := _is_mobile_layout()
	for cand in candidates:
		var cname := str(cand.get("name", ""))
		var cstate := str(cand.get("state", ""))
		var cregion := str(cand.get("region", ""))
		var existing := _find_existing_city(cname, cstate)

		var card := _make_panel(Color("#0b1320"), Color("#eab308") if not existing.is_empty() else Color("#22c55e"), 1, 5, false)
		_add_city_results_box.add_child(card)
		var m := MarginContainer.new()
		m.add_theme_constant_override("margin_left", 8)
		m.add_theme_constant_override("margin_right", 8)
		m.add_theme_constant_override("margin_top", 6)
		m.add_theme_constant_override("margin_bottom", 6)
		card.add_child(m)
		var vb := VBoxContainer.new()
		vb.add_theme_constant_override("separation", 4)
		m.add_child(vb)

		var head := Label.new()
		head.text = "%s - %s (%s)" % [cname, cstate, cregion]
		head.add_theme_color_override("font_color", Color("#facc15"))
		head.add_theme_font_size_override("font_size", 14)
		head.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		vb.add_child(head)

		var meta := Label.new()
		meta.text = "IBGE #%d  •  Lat %.3f, Lon %.3f" % [int(cand.get("ibge_id", 0)), float(cand.get("lat", 0.0)), float(cand.get("lon", 0.0))]
		meta.add_theme_color_override("font_color", Color("#94a3b8"))
		meta.add_theme_font_size_override("font_size", 11)
		vb.add_child(meta)

		if not existing.is_empty():
			var exist_btn := _make_button("JÁ NO MAPA • VER %s" % cname.to_upper())
			exist_btn.custom_minimum_size = Vector2(0, 44 if is_mob else 32)
			exist_btn.pressed.connect(func(): _select_city(existing, _get_city_members(str(existing["id"]))))
			vb.add_child(exist_btn)
		else:
			var add_btn := _make_button("ADICIONAR %s - %s" % [cname.to_upper(), cstate], Color("#15803d"), Color("#4ade80"), Color("#166534"))
			add_btn.custom_minimum_size = Vector2(0, 44 if is_mob else 34)
			add_btn.pressed.connect(func():
				add_btn.disabled = true
				add_btn.text = "SALVANDO..."
				supabase.create_city(cand)
			)
			vb.add_child(add_btn)

	call_deferred("_apply_responsive_layout")


func _on_github_contributors_loaded(_gh_contributors: Array) -> void:
	_refresh_world_and_ui()


func _on_weather_updated(data: Dictionary) -> void:
	weather_by_city = data
	map_world.set_weather(weather_by_city)
	_labels_dirty = true
	_refresh_open_inspector()


static func _weather_color(kind: String) -> Color:
	if kind == "rain":
		return Color("#38bdf8")
	if kind == "storm":
		return Color("#f87171")
	if kind == "fog" or kind == "cloudy":
		return Color("#cbd5e1")
	return Color("#fde047")


func _on_realtime_status_changed(connected: bool) -> void:
	if connected:
		_set_dot_color(Color("#4ade80"))
		_realtime_label.text = "AO VIVO"
		_realtime_label.add_theme_color_override("font_color", Color("#4ade80"))
	else:
		_set_dot_color(Color("#fbbf24"))
		_realtime_label.text = "RECONECTANDO"
		_realtime_label.add_theme_color_override("font_color", Color("#fbbf24"))


func _on_city_saved(city_id: String) -> void:
	var city: Dictionary = city_by_id.get(city_id, {})
	var cname := str(city.get("name", city_id))
	_show_toast("Cidade definida para %s! Todos estão vendo ao vivo." % cname)


func _on_travel_started(city_id: String, duration_sec: float) -> void:
	var city: Dictionary = city_by_id.get(city_id, {})
	var cname := str(city.get("name", city_id))
	_show_toast("Viajando para %s (~%s)! Desmatando o caminho..." % [cname, BrazilMap.format_duration(duration_sec)])
	_refresh_world_and_ui()


func _on_world_stats_updated(stats: Dictionary) -> void:
	var pct := float(stats.get("cleared_percent", 0.0))
	var cleared_tiles := int(stats.get("cleared_tiles", 0))
	_clearing_label.text = "Área aberta: %.1f%% (%d tiles)" % [pct, cleared_tiles]
	if _ranking_panel.visible and not _ranking_travel_rows.is_empty():
		var now_unix := Time.get_unix_time_from_system()
		for item in _ranking_travel_rows:
			var lbl: Label = item["label"]
			if not is_instance_valid(lbl):
				continue
			var tstate := BrazilMap.get_travel_state(item["contributor"], city_by_id, now_unix)
			if bool(tstate["is_traveling"]):
				var dest_c: Dictionary = city_by_id.get(str(tstate["to_city_id"]), {})
				lbl.text = "Viajando -> %s (%s)" % [str(dest_c.get("name", "")), BrazilMap.format_duration(float(tstate["remaining_sec"]))]


func _on_player_arrived(contributor_id: String, city_id: String) -> void:
	if not _current_login_contributor.is_empty() and str(_current_login_contributor.get("id", "")) == contributor_id:
		supabase.finalize_arrived_city(city_id)
		var city: Dictionary = city_by_id.get(city_id, {})
		_show_toast("Você chegou em %s!" % str(city.get("name", city_id)))
	_refresh_world_and_ui()


func _on_supabase_auth_error(msg: String) -> void:
	_btn_github_login.disabled = false
	_btn_github_login.text = "ENTRAR GITHUB"
	_btn_mob_login.disabled = false
	_btn_mob_login.text = "ENTRAR"
	_clear_inspector_body()
	_inspector_panel.visible = true
	var title := Label.new()
	title.text = "FALHA NO LOGIN GITHUB"
	title.add_theme_color_override("font_color", Color("#f87171"))
	title.add_theme_font_size_override("font_size", 15)
	_inspector_body.add_child(title)
	var err_lbl := Label.new()
	err_lbl.text = msg
	err_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_inspector_body.add_child(err_lbl)
	call_deferred("_apply_responsive_layout")


func _focus_logged_player() -> void:
	if not _is_logged_committer():
		if not _current_github_login.is_empty():
			_open_contribute_panel(true)
		return
	var tstate := BrazilMap.get_travel_state(_current_login_contributor, city_by_id, Time.get_unix_time_from_system())
	var cid := str(tstate["to_city_id"]) if bool(tstate["is_traveling"]) else str(tstate["effective_city_id"])
	var city: Dictionary = city_by_id.get(cid, {}) if not cid.is_empty() else {}
	_select_contributor(_current_login_contributor, city)


func _set_dot_color(col: Color) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_corner_radius_all(4)
	_realtime_dot.add_theme_stylebox_override("panel", sb)


func _show_toast(message: String) -> void:
	_toast_label.text = message
	_toast_panel.visible = true
	_toast_timer = 4.5


func _set_ranking_visible(visible_state: bool) -> void:
	_ranking_panel.visible = visible_state
	if visible_state and _is_mobile_layout():
		_inspector_panel.visible = false
	call_deferred("_apply_responsive_layout")


func _clear_inspector_body() -> void:
	for child in _inspector_body.get_children():
		_inspector_body.remove_child(child)
		child.queue_free()


func _safe_focus_line_edit(ctrl: LineEdit, do_select := false) -> void:
	if is_instance_valid(ctrl) and ctrl.is_inside_tree() and ctrl.is_visible_in_tree():
		ctrl.grab_focus()
		if do_select:
			ctrl.select_all()


func _add_meta_row(label_text: String, val_text: String) -> void:
	var row := VBoxContainer.new()
	row.add_theme_constant_override("separation", 1)
	var k := Label.new()
	k.text = label_text
	k.add_theme_color_override("font_color", Color("#94a3b8"))
	k.add_theme_font_size_override("font_size", 11)
	var v := Label.new()
	v.text = val_text
	v.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_theme_color_override("font_color", Color("#f8fafc"))
	row.add_child(k)
	row.add_child(v)
	_inspector_body.add_child(row)


func _add_stat_pill(parent: HBoxContainer, title: String) -> Label:
	var panel := _make_panel(Color("#0b1320"), Color("#263549"), 1, 4, false)
	panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	parent.add_child(panel)
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 9)
	m.add_theme_constant_override("margin_right", 9)
	m.add_theme_constant_override("margin_top", 2)
	m.add_theme_constant_override("margin_bottom", 2)
	panel.add_child(m)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", -1)
	m.add_child(vb)
	var k := Label.new()
	k.text = title
	k.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	k.add_theme_color_override("font_color", Color("#94a3b8"))
	k.add_theme_font_size_override("font_size", 9)
	var v := Label.new()
	v.text = "0"
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_theme_color_override("font_color", Color("#4ade80"))
	v.add_theme_font_size_override("font_size", 13)
	vb.add_child(k)
	vb.add_child(v)
	return v


func _add_swatch(parent: GridContainer, label_txt: String, col: Color) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	var sq := ColorRect.new()
	sq.color = col
	sq.custom_minimum_size = Vector2(12, 12)
	var lbl := Label.new()
	lbl.text = label_txt
	lbl.add_theme_font_size_override("font_size", 12)
	row.add_child(sq)
	row.add_child(lbl)
	parent.add_child(row)


func _make_panel(bg: Color, border: Color, border_w: int, radius := 4, with_shadow := false) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	if with_shadow:
		sb.shadow_color = Color(0.0, 0.0, 0.0, 0.45)
		sb.shadow_size = 8
		sb.shadow_offset = Vector2(0, 4)
	p.add_theme_stylebox_override("panel", sb)
	return p


func _make_btn_style(bg: Color, border: Color, radius := 4) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 5
	sb.content_margin_bottom = 5
	return sb


func _make_button(text: String, bg := Color("#1e293b"), border := Color("#475569"), hover_bg := Color("#283548")) -> Button:
	var b := Button.new()
	b.text = text
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_stylebox_override("normal", _make_btn_style(bg, border, 4))
	b.add_theme_stylebox_override("hover", _make_btn_style(hover_bg, Color("#facc15"), 4))
	b.add_theme_stylebox_override("pressed", _make_btn_style(bg.darkened(0.2), Color("#facc15"), 4))
	b.add_theme_stylebox_override("focus", _make_btn_style(hover_bg, Color("#facc15"), 4))
	b.add_theme_stylebox_override("disabled", _make_btn_style(Color("#0f172a"), Color("#334155"), 4))
	b.add_theme_color_override("font_color", Color("#f8fafc"))
	b.add_theme_color_override("font_hover_color", Color("#fef08a"))
	b.add_theme_color_override("font_disabled_color", Color("#4ade80"))
	return b
