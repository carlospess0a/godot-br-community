class_name SupabaseClient
extends Node

signal session_changed(github_login: String)
signal auth_error(message: String)
signal profiles_loaded(profiles: Array)
signal github_contributors_loaded(gh_contributors: Array)
signal github_contributors_check_finished(ok: bool)
signal realtime_status_changed(connected: bool)
signal city_saved(city_id: String)
signal cities_loaded(cities: Array)
signal city_created(city: Dictionary)
signal city_create_failed(message: String)
signal travel_started(city_id: String, duration_sec: float)
signal fresh_login_completed(github_login: String)
signal display_name_saved(new_name: String)

const SUPABASE_URL := "https://ynyyusjtacnhfumknrmu.supabase.co"
const SUPABASE_REALTIME_URL := "wss://ynyyusjtacnhfumknrmu.supabase.co/realtime/v1/websocket"
const SUPABASE_PUBLISHABLE_KEY := "sb_publishable_tTEepjmMiSHeDgLfiMTxlg_SK6DTiO9"
const GITHUB_CONTRIBUTORS_URL := "https://api.github.com/repos/carlospess0a/godot-br-community/contributors?per_page=100"
const GITHUB_REPO_URL := "https://github.com/carlospess0a/godot-br-community"
const GITHUB_FORK_URL := "https://github.com/carlospess0a/godot-br-community/fork"
const SESSION_PATH := "user://supabase_session.json"
const LOCAL_PORTS: Array[int] = [54329, 54330, 54331, 54332]

var current_session := {}
var current_github_login := ""
var remote_profiles: Array = []
var remote_cities: Array = []
var github_contributors: Array = []
var base_contributors_ref: Array = []
var github_contributors_loaded_once := false

var _pending_verifier := ""
var _tcp_server: TCPServer = null
var _callback_port := 0
var _http_auth: HTTPRequest = null
var _http_profiles: HTTPRequest = null
var _http_cities: HTTPRequest = null
var _http_github: HTTPRequest = null
var _is_refreshing := false
var _profiles_in_flight := false
var _cities_in_flight := false
var _github_in_flight := false
var _refresh_waiters: Array[Callable] = []

var _ws := WebSocketPeer.new()
var _ws_started := false
var _ws_joined := false
var _ws_ref := 1
var _heartbeat_timer := 0.0
var _reconnect_timer := 0.0
var _poll_timer := 0.0
var _cities_poll_timer := 0.0
var _gh_poll_timer := 0.0
var _refresh_timer := 0.0
var _last_profiles_raw := ""
var _last_cities_raw := ""
var _last_gh_raw := ""


func _ready() -> void:
	_http_auth = HTTPRequest.new()
	_http_auth.accept_gzip = false
	add_child(_http_auth)
	_http_profiles = HTTPRequest.new()
	_http_profiles.accept_gzip = false
	add_child(_http_profiles)
	_http_cities = HTTPRequest.new()
	_http_cities.accept_gzip = false
	add_child(_http_cities)
	_http_github = HTTPRequest.new()
	_http_github.accept_gzip = false
	add_child(_http_github)

	_load_saved_session()
	if OS.has_feature("web"):
		_check_web_oauth_callback()

	fetch_all_profiles()
	fetch_all_cities()
	fetch_github_contributors()
	_connect_realtime()


func _process(delta: float) -> void:
	_poll_oauth_loopback()
	_poll_realtime_socket(delta)

	_poll_timer += delta
	if _poll_timer >= 15.0:
		_poll_timer = 0.0
		fetch_all_profiles()

	_cities_poll_timer += delta
	if _cities_poll_timer >= 45.0:
		_cities_poll_timer = 0.0
		fetch_all_cities()

	_gh_poll_timer += delta
	if _gh_poll_timer >= 90.0:
		_gh_poll_timer = 0.0
		fetch_github_contributors()

	_refresh_timer += delta
	if _refresh_timer >= 60.0:
		_refresh_timer = 0.0
		if not current_session.is_empty() and is_session_expiring(current_session, 180) and not _is_refreshing:
			_refresh_session()


func start_github_login() -> void:
	var verifier := _generate_code_verifier()
	var challenge := _generate_code_challenge(verifier)
	_pending_verifier = verifier

	if OS.has_feature("web"):
		var base_url := str(JavaScriptBridge.eval("window.location.origin + window.location.pathname", true))
		JavaScriptBridge.eval("window.localStorage.setItem('godot_sb_pkce_verifier', '%s')" % verifier, true)
		var auth_url := _build_authorize_url(base_url, challenge)
		JavaScriptBridge.eval("window.location.href = '%s'" % auth_url.replace("'", "%27"), true)
		return

	_callback_port = _start_local_server()
	if _callback_port <= 0:
		auth_error.emit("Não foi possível abrir porta local para callback OAuth.")
		return

	var redirect_to := "http://127.0.0.1:%d/callback" % _callback_port
	OS.shell_open(_build_authorize_url(redirect_to, challenge))


func sign_out() -> void:
	current_session = {}
	current_github_login = ""
	if FileAccess.file_exists(SESSION_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SESSION_PATH))
	session_changed.emit("")
	_rejoin_realtime()


func fetch_all_profiles() -> void:
	if _http_profiles == null or _profiles_in_flight:
		return
	if _http_profiles.get_http_client_status() != HTTPClient.STATUS_DISCONNECTED:
		return
	var url := "%s/rest/v1/player_profiles?select=id,github_username,display_name,city_id,avatar_url,last_seen_at,travel_from_x,travel_from_y,travel_to_city_id,travel_started_at,travel_arrives_at" % SUPABASE_URL
	var headers := PackedStringArray([
		"apikey: " + SUPABASE_PUBLISHABLE_KEY,
	])
	_profiles_in_flight = true
	if not _http_profiles.request_completed.is_connected(_on_profiles_fetched):
		_http_profiles.request_completed.connect(_on_profiles_fetched, CONNECT_ONE_SHOT)
	if _http_profiles.request(url, headers, HTTPClient.METHOD_GET) != OK:
		_profiles_in_flight = false


func fetch_all_cities() -> void:
	if _http_cities == null or _cities_in_flight:
		return
	if _http_cities.get_http_client_status() != HTTPClient.STATUS_DISCONNECTED:
		return
	var url := "%s/rest/v1/cities?select=id,name,state,region,lat,lon,ibge_id,is_capital&order=created_at.asc" % SUPABASE_URL
	var headers := PackedStringArray([
		"apikey: " + SUPABASE_PUBLISHABLE_KEY,
	])
	_cities_in_flight = true
	if not _http_cities.request_completed.is_connected(_on_cities_fetched):
		_http_cities.request_completed.connect(_on_cities_fetched, CONNECT_ONE_SHOT)
	if _http_cities.request(url, headers, HTTPClient.METHOD_GET) != OK:
		_cities_in_flight = false


func create_city(city_data: Dictionary) -> void:
	var user: Dictionary = current_session.get("user", {})
	var user_id := str(user.get("id", ""))
	if str(current_session.get("access_token", "")).is_empty() or user_id.is_empty() or current_github_login.is_empty():
		city_create_failed.emit("Entre com GitHub primeiro para adicionar uma cidade.")
		return
	if not has_github_commit(current_github_login, base_contributors_ref):
		city_create_failed.emit("Você precisa de pelo menos 1 commit em main para adicionar cidades.")
		return

	var cid := str(city_data.get("id", "")).strip_edges()
	var cname := str(city_data.get("name", "")).strip_edges()
	var cstate := str(city_data.get("state", "")).strip_edges().to_upper()
	var cregion := str(city_data.get("region", "")).strip_edges()
	var clat := float(city_data.get("lat", 0.0))
	var clon := float(city_data.get("lon", 0.0))
	var ibge_id := int(city_data.get("ibge_id", 0))
	if cid.is_empty() or cname.is_empty() or cstate.length() != 2 or cregion.is_empty() or ibge_id <= 0:
		city_create_failed.emit("Dados inválidos da cidade.")
		return

	var url := "%s/rest/v1/cities" % SUPABASE_URL
	var extra_headers := PackedStringArray([
		"Prefer: return=representation",
	])
	var body := JSON.stringify({
		"id": cid,
		"name": cname,
		"state": cstate,
		"region": cregion,
		"lat": clat,
		"lon": clon,
		"ibge_id": ibge_id,
		"is_capital": false,
		"created_by": user_id,
	})
	_authed_request(
		HTTPClient.METHOD_POST,
		url,
		extra_headers,
		body,
		func(resp_body: PackedByteArray):
			var text := resp_body.get_string_from_utf8().strip_edges()
			var parsed: Variant = JSON.parse_string(text) if not text.is_empty() else null
			if parsed is Array and parsed.size() > 0 and parsed[0] is Dictionary:
				var normalized := _normalize_remote_city(parsed[0])
				_upsert_local_city(parsed[0])
				city_created.emit(normalized)
			else:
				city_created.emit(city_data)
			fetch_all_cities(),
		func(code: int, err_msg: String):
			if code == 409:
				city_create_failed.emit("%s - %s já existe no mapa!" % [cname, cstate])
				fetch_all_cities()
			elif code == 401 and not err_msg.is_empty():
				city_create_failed.emit(err_msg)
			else:
				city_create_failed.emit("Não foi possível salvar cidade (HTTP %d)." % code)
	)


static func merge_cities(base_cities: Array, remote_list: Array) -> Array:
	var merged: Array = []
	var seen_ids := {}
	var seen_keys := {}
	for c in base_cities:
		if not (c is Dictionary):
			continue
		var copy: Dictionary = (c as Dictionary).duplicate(true)
		var cid := str(copy.get("id", ""))
		var key := "%s|%s" % [CityValidator.normalize_text(str(copy.get("name", ""))), str(copy.get("state", "")).to_upper()]
		seen_ids[cid] = true
		seen_keys[key] = true
		merged.append(copy)

	for rc in remote_list:
		if not (rc is Dictionary):
			continue
		var norm := _normalize_remote_city(rc)
		var cid := str(norm.get("id", ""))
		var key := "%s|%s" % [CityValidator.normalize_text(str(norm.get("name", ""))), str(norm.get("state", "")).to_upper()]
		if cid.is_empty() or seen_ids.has(cid) or seen_keys.has(key):
			continue
		seen_ids[cid] = true
		seen_keys[key] = true
		merged.append(norm)
	return merged


static func _normalize_remote_city(rc: Dictionary) -> Dictionary:
	return {
		"id": str(rc.get("id", "")),
		"name": str(rc.get("name", "")),
		"state": str(rc.get("state", "")),
		"region": str(rc.get("region", "")),
		"lat": float(rc.get("lat", 0.0)),
		"lon": float(rc.get("lon", 0.0)),
		"isCapital": bool(rc.get("is_capital", rc.get("isCapital", false))),
		"ibge_id": int(rc.get("ibge_id", 0)),
	}


func fetch_github_contributors(force := false) -> void:
	if _http_github == null or _github_in_flight:
		return
	if _http_github.get_http_client_status() != HTTPClient.STATUS_DISCONNECTED:
		return
	if force:
		_last_gh_raw = ""
	var headers := PackedStringArray([
		"Accept: application/vnd.github+json",
		"User-Agent: godot-br-community",
	])
	_github_in_flight = true
	if not _http_github.request_completed.is_connected(_on_github_contributors_fetched):
		_http_github.request_completed.connect(_on_github_contributors_fetched, CONNECT_ONE_SHOT)
	if _http_github.request(GITHUB_CONTRIBUTORS_URL, headers, HTTPClient.METHOD_GET) != OK:
		_github_in_flight = false


func update_my_city(city_id: String) -> void:
	var user: Dictionary = current_session.get("user", {})
	var user_id := str(user.get("id", ""))
	if str(current_session.get("access_token", "")).is_empty() or user_id.is_empty() or current_github_login.is_empty():
		auth_error.emit("Entre com GitHub primeiro para escolher sua cidade.")
		return

	var meta: Dictionary = user.get("user_metadata", {})
	var avatar_url: Variant = meta.get("avatar_url", null)
	var now_iso := Time.get_datetime_string_from_system(true, true) + "Z"

	var url := "%s/rest/v1/player_profiles?on_conflict=id" % SUPABASE_URL
	var extra_headers := PackedStringArray([
		"Prefer: resolution=merge-duplicates,return=representation",
	])
	var body := JSON.stringify({
		"id": user_id,
		"github_username": current_github_login,
		"city_id": city_id,
		"travel_to_city_id": null,
		"travel_started_at": null,
		"travel_arrives_at": null,
		"avatar_url": avatar_url,
		"last_seen_at": now_iso,
		"updated_at": now_iso,
	})

	_authed_request(
		HTTPClient.METHOD_POST,
		url,
		extra_headers,
		body,
		func(resp_body: PackedByteArray):
			_upsert_profile_from_response(resp_body)
			city_saved.emit(city_id)
			fetch_all_profiles(),
		func(code: int, err_msg: String):
			if code == 401 and not err_msg.is_empty():
				auth_error.emit(err_msg)
			else:
				auth_error.emit("Não foi possível salvar cidade (HTTP %d)." % code)
	)


func start_travel_to_city(from_world: Vector2, dest_city_id: String, to_world: Vector2, current_city_id := "") -> void:
	var user: Dictionary = current_session.get("user", {})
	var user_id := str(user.get("id", ""))
	if str(current_session.get("access_token", "")).is_empty() or user_id.is_empty() or current_github_login.is_empty():
		auth_error.emit("Entre com GitHub primeiro para viajar.")
		return

	var now_unix := Time.get_unix_time_from_system()
	var duration_sec := BrazilMap.compute_travel_duration_sec(from_world, to_world)
	var start_iso := BrazilMap.format_unix_iso_utc(now_unix)
	var arrives_iso := BrazilMap.format_unix_iso_utc(now_unix + duration_sec)

	var meta: Dictionary = user.get("user_metadata", {})
	var avatar_url: Variant = meta.get("avatar_url", null)

	var payload_dict := {
		"id": user_id,
		"github_username": current_github_login,
		"avatar_url": avatar_url,
		"travel_from_x": from_world.x,
		"travel_from_y": from_world.y,
		"travel_to_city_id": dest_city_id,
		"travel_started_at": start_iso,
		"travel_arrives_at": arrives_iso,
		"last_seen_at": start_iso,
		"updated_at": start_iso,
	}
	if not current_city_id.is_empty():
		payload_dict["city_id"] = current_city_id

	var url := "%s/rest/v1/player_profiles?on_conflict=id" % SUPABASE_URL
	var extra_headers := PackedStringArray([
		"Prefer: resolution=merge-duplicates,return=representation",
	])

	_authed_request(
		HTTPClient.METHOD_POST,
		url,
		extra_headers,
		JSON.stringify(payload_dict),
		func(resp_body: PackedByteArray):
			_upsert_profile_from_response(resp_body)
			travel_started.emit(dest_city_id, duration_sec)
			fetch_all_profiles(),
		func(code: int, err_msg: String):
			if code == 401 and not err_msg.is_empty():
				auth_error.emit(err_msg)
			else:
				auth_error.emit("Não foi possível iniciar viagem (HTTP %d)." % code)
	)


func finalize_arrived_city(dest_city_id: String) -> void:
	var user: Dictionary = current_session.get("user", {})
	var user_id := str(user.get("id", ""))
	if str(current_session.get("access_token", "")).is_empty() or user_id.is_empty():
		return

	var now_iso := BrazilMap.format_unix_iso_utc(Time.get_unix_time_from_system())
	var url := "%s/rest/v1/player_profiles?id=eq.%s" % [SUPABASE_URL, user_id.uri_encode()]
	var extra_headers := PackedStringArray([
		"Prefer: return=representation",
	])
	var body := JSON.stringify({
		"city_id": dest_city_id,
		"last_seen_at": now_iso,
		"updated_at": now_iso,
	})
	_authed_request(
		HTTPClient.METHOD_PATCH,
		url,
		extra_headers,
		body,
		func(resp_body: PackedByteArray):
			_upsert_profile_from_response(resp_body),
		func(_code: int, _err_msg: String):
			pass
	)


func get_my_saved_display_name() -> String:
	var user: Dictionary = current_session.get("user", {})
	var user_id := str(user.get("id", ""))
	var target_login := current_github_login.strip_edges().to_lower()
	for prof in remote_profiles:
		if not (prof is Dictionary):
			continue
		var pid := str(prof.get("id", ""))
		var plogin := str(prof.get("github_username", "")).strip_edges().to_lower()
		if (not user_id.is_empty() and pid == user_id) or (not target_login.is_empty() and plogin == target_login):
			var dname = prof.get("display_name", null)
			if dname != null:
				return str(dname).strip_edges()
	return ""


func get_default_display_name(current_contributor := {}) -> String:
	var saved := get_my_saved_display_name()
	if not saved.is_empty():
		return saved
	var contrib_name := str(current_contributor.get("name", "")).strip_edges()
	if not contrib_name.is_empty():
		return contrib_name
	var user: Dictionary = current_session.get("user", {})
	var meta: Dictionary = user.get("user_metadata", {})
	var meta_name := str(meta.get("full_name", meta.get("name", ""))).strip_edges()
	if not meta_name.is_empty():
		return meta_name
	return current_github_login


func update_my_display_name(new_name: String) -> void:
	var user: Dictionary = current_session.get("user", {})
	var user_id := str(user.get("id", ""))
	if str(current_session.get("access_token", "")).is_empty() or user_id.is_empty() or current_github_login.is_empty():
		auth_error.emit("Entre com GitHub primeiro para alterar seu nome.")
		return

	var clean := new_name.strip_edges()
	if clean.length() > 32:
		clean = clean.substr(0, 32).strip_edges()
	var stored_val: Variant = clean if not clean.is_empty() else null

	var meta: Dictionary = user.get("user_metadata", {})
	var avatar_url: Variant = meta.get("avatar_url", null)
	var now_iso := BrazilMap.format_unix_iso_utc(Time.get_unix_time_from_system())
	var url := "%s/rest/v1/player_profiles?on_conflict=id" % SUPABASE_URL
	var extra_headers := PackedStringArray([
		"Prefer: resolution=merge-duplicates,return=representation",
	])
	var body := JSON.stringify({
		"id": user_id,
		"github_username": current_github_login,
		"display_name": stored_val,
		"avatar_url": avatar_url,
		"last_seen_at": now_iso,
		"updated_at": now_iso,
	})

	_authed_request(
		HTTPClient.METHOD_POST,
		url,
		extra_headers,
		body,
		func(resp_body: PackedByteArray):
			_upsert_profile_from_response(resp_body)
			display_name_saved.emit(clean)
			fetch_all_profiles(),
		func(code: int, err_msg: String):
			if code == 401 and not err_msg.is_empty():
				auth_error.emit(err_msg)
			else:
				auth_error.emit("Não foi possível salvar nome (HTTP %d)." % code)
	)


static func extract_github_login(user: Dictionary) -> String:
	if user.is_empty():
		return ""
	var identities: Array = user.get("identities", [])
	for ident in identities:
		if ident is Dictionary and str(ident.get("provider", "")) == "github":
			var idata: Dictionary = ident.get("identity_data", {})
			var uname := str(idata.get("user_name", idata.get("preferred_username", ""))).strip_edges()
			if not uname.is_empty():
				return uname

	var meta: Dictionary = user.get("user_metadata", {})
	return str(meta.get("user_name", meta.get("preferred_username", ""))).strip_edges()


static func match_contributor_for_login(login: String, contributors: Array) -> Dictionary:
	var target := login.strip_edges().to_lower()
	if target.is_empty():
		return {}
	for c in contributors:
		if not (c is Dictionary):
			continue
		var gh := str(c.get("github", "")).to_lower()
		var cid := str(c.get("id", "")).to_lower()
		if (not gh.is_empty() and gh == target) or cid == target:
			return c
	return {}


static func generate_appearance_from_seed(seed_text: String) -> Dictionary:
	const SKINS := ["#f9d5b5", "#f1c27d", "#e0ac69", "#c68642", "#8d5524"]
	const HAIRS := ["#1f1612", "#2b1d14", "#4a3728", "#9a3412", "#d97706", "#0f172a"]
	const SHIRTS := ["#16a34a", "#2563eb", "#dc2626", "#9333ea", "#0891b2", "#ea580c", "#db2777"]
	const PANTS := ["#1e3a8a", "#1f2937", "#3f6212", "#475569", "#312e81"]
	const ACCENTS := ["#facc15", "#38bdf8", "#f472b6", "#a3e635", "#fb923c", "#f8fafc"]
	const HATS := ["none", "cap", "beanie", "headband", "straw"]

	var h := hash(seed_text.to_lower())
	return {
		"skin": SKINS[absi(h) % SKINS.size()],
		"hair": HAIRS[absi(h >> 3) % HAIRS.size()],
		"shirt": SHIRTS[absi(h >> 6) % SHIRTS.size()],
		"pants": PANTS[absi(h >> 9) % PANTS.size()],
		"accent": ACCENTS[absi(h >> 12) % ACCENTS.size()],
		"hat": HATS[absi(h >> 15) % HATS.size()],
	}


static func merge_contributors_with_profiles(
	base_contributors: Array,
	profiles: Array,
	gh_contributors: Array = []
) -> Array:
	var merged: Array = []
	for item in base_contributors:
		if item is Dictionary and int(item.get("commits", 0)) >= 1:
			merged.append(item.duplicate(true))

	# 1. Merge automatic GitHub repository contributors API results (commits >= 1 only)
	for gh in gh_contributors:
		if not (gh is Dictionary):
			continue
		var login := str(gh.get("login", "")).strip_edges()
		if login.is_empty() or str(gh.get("type", "")) == "Bot" or login.to_lower().contains("[bot]"):
			continue
		var commits_cnt := int(gh.get("contributions", 0))
		if commits_cnt <= 0:
			continue
		var existing_idx := _find_index_by_login(merged, login)
		if existing_idx >= 0:
			merged[existing_idx]["commits"] = maxi(int(merged[existing_idx].get("commits", 0)), commits_cnt)
		else:
			merged.append({
				"id": login.to_lower(),
				"name": login,
				"github": login,
				"cityId": null,
				"role": "Contribuidor",
				"bio": "Contribuidor no GitHub! Entre com GitHub para escolher sua cidade.",
				"commits": commits_cnt,
				"appearance": generate_appearance_from_seed(login),
			})

	# 2. Merge live Supabase player profiles ONLY for accounts with at least 1 repository commit
	for prof in profiles:
		if not (prof is Dictionary):
			continue
		var gh_login := str(prof.get("github_username", "")).strip_edges()
		if gh_login.is_empty():
			continue
		var existing_idx := _find_index_by_login(merged, gh_login)
		if existing_idx < 0:
			continue
		var prof_city = prof.get("city_id", null)
		var city_str := str(prof_city).strip_edges() if prof_city != null else ""
		var prof_dname = prof.get("display_name", null)
		var dname_str := str(prof_dname).strip_edges() if prof_dname != null else ""
		if dname_str.length() > 32:
			dname_str = dname_str.substr(0, 32).strip_edges()

		if not dname_str.is_empty():
			merged[existing_idx]["name"] = dname_str
		if not city_str.is_empty():
			merged[existing_idx]["cityId"] = city_str
		_apply_travel_fields(merged[existing_idx], prof)

	return merged


static func _apply_travel_fields(target: Dictionary, prof: Dictionary) -> void:
	var to_cid = prof.get("travel_to_city_id", null)
	if to_cid == null or str(to_cid).strip_edges().is_empty():
		return
	target["travelFromX"] = prof.get("travel_from_x", null)
	target["travelFromY"] = prof.get("travel_from_y", null)
	target["travelToCityId"] = str(to_cid).strip_edges()
	target["travelStartedAt"] = str(prof.get("travel_started_at", ""))
	target["travelArrivesAt"] = str(prof.get("travel_arrives_at", ""))


static func _find_index_by_login(list: Array, login: String) -> int:
	var target := login.to_lower()
	for i in range(list.size()):
		var c: Dictionary = list[i]
		if str(c.get("github", "")).to_lower() == target or str(c.get("id", "")).to_lower() == target:
			return i
	return -1


func _on_profiles_fetched(_result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	_profiles_in_flight = false
	if code < 200 or code >= 300 or body.is_empty():
		return
	var text := body.get_string_from_utf8().strip_edges()
	if text.is_empty() or text == _last_profiles_raw:
		return
	var parsed: Variant = JSON.parse_string(text)
	if parsed is Array:
		_last_profiles_raw = text
		remote_profiles = parsed
		profiles_loaded.emit(remote_profiles)


func has_github_commit(login: String, base_contributors: Array = []) -> bool:
	var target := login.strip_edges().to_lower()
	if target.is_empty():
		return false
	for b in base_contributors:
		if b is Dictionary and int(b.get("commits", 0)) >= 1:
			var gh := str(b.get("github", "")).to_lower()
			var cid := str(b.get("id", "")).to_lower()
			if gh == target or cid == target:
				return true
	for gh_item in github_contributors:
		if gh_item is Dictionary and int(gh_item.get("contributions", 0)) >= 1:
			if str(gh_item.get("login", "")).strip_edges().to_lower() == target:
				return true
	return false


func _on_github_contributors_fetched(_result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	_github_in_flight = false
	github_contributors_loaded_once = true
	if code < 200 or code >= 300 or body.is_empty():
		github_contributors_check_finished.emit(false)
		return
	var text := body.get_string_from_utf8().strip_edges()
	if text.is_empty():
		github_contributors_check_finished.emit(false)
		return
	if text == _last_gh_raw:
		github_contributors_check_finished.emit(true)
		return
	var parsed: Variant = JSON.parse_string(text)
	if parsed is Array:
		_last_gh_raw = text
		github_contributors = parsed
		github_contributors_loaded.emit(github_contributors)
		if not current_github_login.is_empty():
			_sync_player_profile()
		github_contributors_check_finished.emit(true)
	else:
		github_contributors_check_finished.emit(false)


func _upsert_local_profile(record: Dictionary) -> void:
	var rec_id := str(record.get("id", ""))
	if rec_id.is_empty():
		return
	var found := false
	for i in range(remote_profiles.size()):
		if str(remote_profiles[i].get("id", "")) == rec_id:
			remote_profiles[i] = record
			found = true
			break
	if not found:
		remote_profiles.append(record)
	profiles_loaded.emit(remote_profiles)


func _on_cities_fetched(_result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	_cities_in_flight = false
	if code < 200 or code >= 300 or body.is_empty():
		return
	var text := body.get_string_from_utf8().strip_edges()
	if text.is_empty() or text == _last_cities_raw:
		return
	var parsed: Variant = JSON.parse_string(text)
	if parsed is Array:
		_last_cities_raw = text
		remote_cities = parsed
		cities_loaded.emit(remote_cities)


func _upsert_local_city(record: Dictionary) -> void:
	var rec_id := str(record.get("id", ""))
	if rec_id.is_empty():
		return
	var found := false
	for i in range(remote_cities.size()):
		if str(remote_cities[i].get("id", "")) == rec_id:
			remote_cities[i] = record
			found = true
			break
	if not found:
		remote_cities.append(record)
	cities_loaded.emit(remote_cities)


func _connect_realtime() -> void:
	_ws_joined = false
	_heartbeat_timer = 0.0
	var ws_url := "%s?apikey=%s&vsn=1.0.0" % [SUPABASE_REALTIME_URL, SUPABASE_PUBLISHABLE_KEY]
	var err := _ws.connect_to_url(ws_url)
	_ws_started = (err == OK)
	if not _ws_started:
		_reconnect_timer = 5.0


func _rejoin_realtime() -> void:
	if _ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		_ws.close()
	_ws_joined = false
	_reconnect_timer = 0.5


func _poll_realtime_socket(delta: float) -> void:
	if not _ws_started:
		_reconnect_timer -= delta
		if _reconnect_timer <= 0.0:
			_connect_realtime()
		return

	_ws.poll()
	var state := _ws.get_ready_state()

	if state == WebSocketPeer.STATE_OPEN:
		if not _ws_joined:
			_send_phx_join()
			_ws_joined = true
			realtime_status_changed.emit(true)

		_heartbeat_timer += delta
		if _heartbeat_timer >= 25.0:
			_heartbeat_timer = 0.0
			_send_ws_json({
				"topic": "phoenix",
				"event": "heartbeat",
				"payload": {},
				"ref": _next_ref(),
			})

		while _ws.get_available_packet_count() > 0:
			var pkt := _ws.get_packet().get_string_from_utf8()
			_handle_realtime_packet(pkt)

	elif state == WebSocketPeer.STATE_CLOSED:
		if _ws_joined:
			realtime_status_changed.emit(false)
		_ws_started = false
		_ws_joined = false
		_reconnect_timer = 4.0


func _send_phx_join() -> void:
	var token := str(current_session.get("access_token", SUPABASE_PUBLISHABLE_KEY))
	var ref_id := _next_ref()
	_send_ws_json({
		"topic": "realtime:public:player_profiles",
		"event": "phx_join",
		"payload": {
			"config": {
				"postgres_changes": [
					{
						"event": "*",
						"schema": "public",
						"table": "player_profiles",
					}
				]
			},
			"access_token": token,
		},
		"ref": ref_id,
		"join_ref": ref_id,
	})
	var cities_ref := _next_ref()
	_send_ws_json({
		"topic": "realtime:public:cities",
		"event": "phx_join",
		"payload": {
			"config": {
				"postgres_changes": [
					{
						"event": "*",
						"schema": "public",
						"table": "cities",
					}
				]
			},
			"access_token": token,
		},
		"ref": cities_ref,
		"join_ref": cities_ref,
	})


func _handle_realtime_packet(raw_json: String) -> void:
	var parsed: Variant = JSON.parse_string(raw_json)
	if not (parsed is Dictionary):
		return
	var event_name := str(parsed.get("event", ""))
	if event_name == "postgres_changes":
		var payload: Dictionary = parsed.get("payload", {})
		var data: Dictionary = payload.get("data", {})
		var table := str(data.get("table", ""))
		var record: Variant = data.get("record", null)
		if table == "cities":
			if record is Dictionary and not record.is_empty():
				_upsert_local_city(record)
			else:
				fetch_all_cities()
		else:
			if record is Dictionary and not record.is_empty():
				_upsert_local_profile(record)
			else:
				fetch_all_profiles()


func _send_ws_json(obj: Dictionary) -> void:
	if _ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		_ws.send_text(JSON.stringify(obj))


func _next_ref() -> String:
	_ws_ref += 1
	return str(_ws_ref)


func _poll_oauth_loopback() -> void:
	if _tcp_server == null or not _tcp_server.is_listening():
		return
	if not _tcp_server.is_connection_available():
		return

	var peer := _tcp_server.take_connection()
	if peer == null:
		return

	var raw_req := peer.get_utf8_string(peer.get_available_bytes())
	var code := _extract_query_param_from_http(raw_req, "code")
	var err := _extract_query_param_from_http(raw_req, "error_description")

	var body_html := "<html><body style='font-family:monospace;background:#081524;color:#f8fafc;padding:32px'><h2>Login concluído!</h2><p>Pode fechar esta aba e voltar para o Godot BR Community.</p></body></html>"
	if not err.is_empty():
		body_html = "<html><body style='font-family:monospace;background:#081524;color:#fca5a5;padding:32px'><h2>Falha no login</h2><p>" + err.uri_decode() + "</p></body></html>"

	var resp := "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nConnection: close\r\n\r\n" + body_html
	peer.put_data(resp.to_utf8_buffer())
	peer.disconnect_from_host()
	_stop_local_server()

	if not err.is_empty():
		auth_error.emit(err.uri_decode())
	elif not code.is_empty():
		_exchange_pkce_code(code, _pending_verifier)


func _build_authorize_url(redirect_to: String, code_challenge: String) -> String:
	return "%s/auth/v1/authorize?provider=github&redirect_to=%s&code_challenge=%s&code_challenge_method=s256" % [
		SUPABASE_URL,
		redirect_to.uri_encode(),
		code_challenge.uri_encode(),
	]


func _check_web_oauth_callback() -> void:
	var search := str(JavaScriptBridge.eval("window.location.search", true))
	if search.is_empty() or not search.contains("code="):
		return
	var code := _extract_query_param(search, "code")
	var verifier := str(JavaScriptBridge.eval("window.localStorage.getItem('godot_sb_pkce_verifier') || ''", true))
	JavaScriptBridge.eval("window.localStorage.removeItem('godot_sb_pkce_verifier'); window.history.replaceState({}, '', window.location.pathname);", true)
	if not code.is_empty() and not verifier.is_empty():
		_exchange_pkce_code(code, verifier)


func _exchange_pkce_code(auth_code: String, code_verifier: String) -> void:
	var url := "%s/auth/v1/token?grant_type=pkce" % SUPABASE_URL
	var headers := PackedStringArray([
		"Content-Type: application/json",
		"apikey: " + SUPABASE_PUBLISHABLE_KEY,
	])
	var payload := JSON.stringify({
		"auth_code": auth_code,
		"code_verifier": code_verifier,
	})
	_http_auth.request_completed.connect(_on_token_response, CONNECT_ONE_SHOT)
	var err := _http_auth.request(url, headers, HTTPClient.METHOD_POST, payload)
	if err != OK:
		auth_error.emit("Erro HTTP ao trocar código PKCE.")


func _on_token_response(_result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	var text := body.get_string_from_utf8().strip_edges()
	var parsed: Variant = JSON.parse_string(text) if not text.is_empty() else null
	if response_code < 200 or response_code >= 300 or not (parsed is Dictionary):
		var msg := str(parsed.get("error_description", parsed.get("msg", "Falha na autenticação Supabase."))) if parsed is Dictionary else "Resposta inválida do Supabase."
		auth_error.emit(msg)
		return

	current_session = _normalize_session(parsed)
	_save_session(current_session)
	var user: Dictionary = current_session.get("user", {})
	current_github_login = extract_github_login(user)
	session_changed.emit(current_github_login)
	if not current_github_login.is_empty():
		fresh_login_completed.emit(current_github_login)
	_sync_player_profile()
	_rejoin_realtime()


func _sync_player_profile() -> void:
	var user: Dictionary = current_session.get("user", {})
	var user_id := str(user.get("id", ""))
	if str(current_session.get("access_token", "")).is_empty() or user_id.is_empty() or current_github_login.is_empty():
		return
	if not has_github_commit(current_github_login, base_contributors_ref):
		return

	var meta: Dictionary = user.get("user_metadata", {})
	var avatar_url: Variant = meta.get("avatar_url", null)
	var now_iso := Time.get_datetime_string_from_system(true, true) + "Z"

	var url := "%s/rest/v1/player_profiles?on_conflict=id" % SUPABASE_URL
	var extra_headers := PackedStringArray([
		"Prefer: resolution=merge-duplicates,return=representation",
	])
	var body := JSON.stringify({
		"id": user_id,
		"github_username": current_github_login,
		"avatar_url": avatar_url,
		"last_seen_at": now_iso,
		"updated_at": now_iso,
	})
	_authed_request(
		HTTPClient.METHOD_POST,
		url,
		extra_headers,
		body,
		func(resp_body: PackedByteArray):
			_upsert_profile_from_response(resp_body),
		func(_code: int, _err_msg: String):
			pass
	)


func _upsert_profile_from_response(resp_body: PackedByteArray) -> void:
	var resp_text := resp_body.get_string_from_utf8().strip_edges()
	var parsed: Variant = JSON.parse_string(resp_text) if not resp_text.is_empty() else null
	if parsed is Array and parsed.size() > 0 and parsed[0] is Dictionary:
		_upsert_local_profile(parsed[0])


func _authed_request(
	method: int,
	url: String,
	extra_headers: PackedStringArray,
	body: String,
	on_success: Callable,
	on_failure: Callable,
	allow_retry := true
) -> void:
	if str(current_session.get("access_token", "")).is_empty():
		on_failure.call(401, "Entre com GitHub primeiro.")
		return

	if allow_retry and is_session_expiring(current_session, 30):
		_refresh_session(func(ok: bool):
			if ok:
				_send_authed_http(method, url, extra_headers, body, on_success, on_failure, false)
			elif current_session.is_empty():
				on_failure.call(401, "Sua sessão expirou. Entre com GitHub novamente.")
			else:
				on_failure.call(0, "Não foi possível renovar a sessão.")
		)
		return

	_send_authed_http(method, url, extra_headers, body, on_success, on_failure, allow_retry)


func _send_authed_http(
	method: int,
	url: String,
	extra_headers: PackedStringArray,
	body: String,
	on_success: Callable,
	on_failure: Callable,
	allow_retry: bool
) -> void:
	var access_token := str(current_session.get("access_token", ""))
	if access_token.is_empty():
		on_failure.call(401, "Sua sessão expirou. Entre com GitHub novamente.")
		return

	var headers := PackedStringArray([
		"Content-Type: application/json",
		"apikey: " + SUPABASE_PUBLISHABLE_KEY,
		"Authorization: Bearer " + access_token,
	])
	for h in extra_headers:
		headers.append(h)

	var req := HTTPRequest.new()
	req.accept_gzip = false
	add_child(req)
	req.request_completed.connect(func(_r: int, code: int, _h: PackedStringArray, resp_body: PackedByteArray):
		req.queue_free()
		if code >= 200 and code < 300:
			on_success.call(resp_body)
		elif code == 401 and allow_retry:
			_refresh_session(func(ok: bool):
				if ok:
					_send_authed_http(method, url, extra_headers, body, on_success, on_failure, false)
				elif current_session.is_empty():
					on_failure.call(401, "Sua sessão expirou. Entre com GitHub novamente.")
				else:
					on_failure.call(401, "Sessão expirada (HTTP 401). Entre com GitHub novamente.")
			)
		else:
			on_failure.call(code, "")
	)
	req.request(url, headers, method, body)


func _refresh_session(on_done: Callable = Callable()) -> void:
	if on_done.is_valid():
		_refresh_waiters.append(on_done)
	if _is_refreshing:
		return

	var refresh_token := str(current_session.get("refresh_token", ""))
	if refresh_token.is_empty():
		sign_out()
		_resolve_refresh_waiters(false)
		return

	_is_refreshing = true
	var url := "%s/auth/v1/token?grant_type=refresh_token" % SUPABASE_URL
	var headers := PackedStringArray([
		"Content-Type: application/json",
		"apikey: " + SUPABASE_PUBLISHABLE_KEY,
	])
	var payload := JSON.stringify({"refresh_token": refresh_token})

	var req := HTTPRequest.new()
	req.accept_gzip = false
	add_child(req)
	req.request_completed.connect(func(_r: int, code: int, _h: PackedStringArray, resp_body: PackedByteArray):
		req.queue_free()
		_is_refreshing = false
		var text := resp_body.get_string_from_utf8().strip_edges()
		var parsed: Variant = JSON.parse_string(text) if not text.is_empty() else null
		if code >= 200 and code < 300 and parsed is Dictionary and parsed.has("access_token"):
			if not parsed.has("user") and current_session.has("user"):
				parsed["user"] = current_session["user"]
			current_session = _normalize_session(parsed)
			_save_session(current_session)
			var login := extract_github_login(current_session.get("user", {}))
			if not login.is_empty():
				current_github_login = login
			session_changed.emit(current_github_login)
			_rejoin_realtime()
			_resolve_refresh_waiters(true)
			return

		if code >= 400 and code < 500:
			sign_out()
		_resolve_refresh_waiters(false)
	)
	var err := req.request(url, headers, HTTPClient.METHOD_POST, payload)
	if err != OK:
		req.queue_free()
		_is_refreshing = false
		_resolve_refresh_waiters(false)


func _resolve_refresh_waiters(ok: bool) -> void:
	var waiters := _refresh_waiters.duplicate()
	_refresh_waiters.clear()
	for cb in waiters:
		if cb.is_valid():
			cb.call(ok)


static func extract_jwt_exp(token: String) -> int:
	var parts := token.split(".")
	if parts.size() < 2:
		return 0
	var payload_b64 := parts[1].replace("-", "+").replace("_", "/")
	while payload_b64.length() % 4 != 0:
		payload_b64 += "="
	var raw := Marshalls.base64_to_raw(payload_b64)
	if raw.is_empty():
		return 0
	var parsed: Variant = JSON.parse_string(raw.get_string_from_utf8())
	if parsed is Dictionary:
		return int(parsed.get("exp", 0))
	return 0


static func is_session_expiring(session: Dictionary, leeway_sec := 60, now_unix := -1.0) -> bool:
	var access_token := str(session.get("access_token", ""))
	if access_token.is_empty():
		return false
	var exp_unix := int(session.get("expires_at", 0))
	if exp_unix <= 0:
		exp_unix = extract_jwt_exp(access_token)
	if exp_unix <= 0:
		return true
	var cur := Time.get_unix_time_from_system() if now_unix < 0.0 else now_unix
	return cur >= float(exp_unix - leeway_sec)


static func _normalize_session(session: Dictionary) -> Dictionary:
	var copy := session.duplicate(true)
	if int(copy.get("expires_at", 0)) <= 0:
		var jwt_exp := extract_jwt_exp(str(copy.get("access_token", "")))
		if jwt_exp > 0:
			copy["expires_at"] = jwt_exp
		else:
			copy["expires_at"] = int(Time.get_unix_time_from_system()) + int(copy.get("expires_in", 3600))
	return copy


func _save_session(session: Dictionary) -> void:
	var f := FileAccess.open(SESSION_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(session))


func _load_saved_session() -> void:
	if not FileAccess.file_exists(SESSION_PATH):
		return
	var f := FileAccess.open(SESSION_PATH, FileAccess.READ)
	if not f:
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	if parsed is Dictionary and parsed.has("access_token"):
		current_session = _normalize_session(parsed)
		current_github_login = extract_github_login(current_session.get("user", {}))
		if not current_github_login.is_empty():
			call_deferred("emit_signal", "session_changed", current_github_login)
		if is_session_expiring(current_session, 120):
			call_deferred("_refresh_session", func(ok: bool):
				if ok:
					_sync_player_profile()
			)
		else:
			call_deferred("_sync_player_profile")


func _start_local_server() -> int:
	_stop_local_server()
	for port in LOCAL_PORTS:
		var srv := TCPServer.new()
		if srv.listen(port, "127.0.0.1") == OK:
			_tcp_server = srv
			return port
	return 0


func _stop_local_server() -> void:
	if _tcp_server != null:
		_tcp_server.stop()
		_tcp_server = null


static func _generate_code_verifier() -> String:
	var crypto := Crypto.new()
	return _base64url(crypto.generate_random_bytes(48))


static func _generate_code_challenge(verifier: String) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(verifier.to_utf8_buffer())
	return _base64url(ctx.finish())


static func _base64url(bytes: PackedByteArray) -> String:
	return Marshalls.raw_to_base64(bytes).replace("+", "-").replace("/", "_").replace("=", "")


static func _extract_query_param_from_http(raw_http: String, key: String) -> String:
	var first_line := raw_http.split("\n")[0]
	var parts := first_line.split(" ")
	if parts.size() < 2:
		return ""
	var path := parts[1]
	var q_idx := path.find("?")
	if q_idx == -1:
		return ""
	return _extract_query_param(path.substr(q_idx), key)


static func _extract_query_param(query: String, key: String) -> String:
	var cleaned := query.trim_prefix("?")
	for pair in cleaned.split("&"):
		var kv := pair.split("=")
		if kv.size() >= 2 and kv[0] == key:
			return kv[1]
	return ""
