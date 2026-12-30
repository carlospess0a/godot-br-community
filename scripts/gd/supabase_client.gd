class_name SupabaseClient
extends Node

signal session_changed(github_login: String)
signal auth_error(message: String)

const SUPABASE_URL := "https://ynyyusjtacnhfumknrmu.supabase.co"
const SUPABASE_PUBLISHABLE_KEY := "sb_publishable_tTEepjmMiSHeDgLfiMTxlg_SK6DTiO9"
const SESSION_PATH := "user://supabase_session.json"
const LOCAL_PORTS: Array[int] = [54329, 54330, 54331, 54332]

var current_session := {}
var current_github_login := ""

var _pending_verifier := ""
var _tcp_server: TCPServer = null
var _callback_port := 0
var _http: HTTPRequest = null


func _ready() -> void:
	_http = HTTPRequest.new()
	add_child(_http)
	_load_saved_session()
	if OS.has_feature("web"):
		_check_web_oauth_callback()


func _process(_delta: float) -> void:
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

	var body_html := "<html><body style='font-family:monospace;background:#081524;color:#f8fafc;padding:32px'><h2>Login concluido!</h2><p>Pode fechar esta aba e voltar para o Godot BR Community.</p></body></html>"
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


func start_github_login() -> void:
	var verifier := _generate_code_verifier()
	var challenge := _generate_code_challenge(verifier)
	_pending_verifier = verifier

	var redirect_to := ""
	if OS.has_feature("web"):
		var base_url := str(JavaScriptBridge.eval("window.location.origin + window.location.pathname", true))
		JavaScriptBridge.eval("window.localStorage.setItem('godot_sb_pkce_verifier', '%s')" % verifier, true)
		redirect_to = base_url
		var auth_url := _build_authorize_url(redirect_to, challenge)
		JavaScriptBridge.eval("window.location.href = '%s'" % auth_url.replace("'", "%27"), true)
		return

	_callback_port = _start_local_server()
	if _callback_port <= 0:
		auth_error.emit("Nao foi possivel abrir porta local para callback OAuth.")
		return

	redirect_to = "http://127.0.0.1:%d/callback" % _callback_port
	var desktop_auth_url := _build_authorize_url(redirect_to, challenge)
	OS.shell_open(desktop_auth_url)


func sign_out() -> void:
	current_session = {}
	current_github_login = ""
	if FileAccess.file_exists(SESSION_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SESSION_PATH))
	session_changed.emit("")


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
	var fallback := str(meta.get("user_name", meta.get("preferred_username", ""))).strip_edges()
	return fallback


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
	_http.request_completed.connect(_on_token_response, CONNECT_ONE_SHOT)
	var err := _http.request(url, headers, HTTPClient.METHOD_POST, payload)
	if err != OK:
		auth_error.emit("Erro HTTP ao trocar codigo PKCE.")


func _on_token_response(_result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	var text := body.get_string_from_utf8()
	var parsed = JSON.parse_string(text)
	if response_code < 200 or response_code >= 300 or not (parsed is Dictionary):
		var msg := str(parsed.get("error_description", parsed.get("msg", "Falha na autenticacao Supabase."))) if parsed is Dictionary else "Resposta invalida do Supabase."
		auth_error.emit(msg)
		return

	current_session = parsed
	_save_session(current_session)
	var user: Dictionary = current_session.get("user", {})
	current_github_login = extract_github_login(user)
	session_changed.emit(current_github_login)
	_sync_player_profile()


func _sync_player_profile() -> void:
	var access_token := str(current_session.get("access_token", ""))
	var user: Dictionary = current_session.get("user", {})
	var user_id := str(user.get("id", ""))
	if access_token.is_empty() or user_id.is_empty() or current_github_login.is_empty():
		return

	var meta: Dictionary = user.get("user_metadata", {})
	var avatar_url: Variant = meta.get("avatar_url", null)
	var now_iso := Time.get_datetime_string_from_system(true, true) + "Z"

	var url := "%s/rest/v1/player_profiles?on_conflict=id" % SUPABASE_URL
	var headers := PackedStringArray([
		"Content-Type: application/json",
		"apikey: " + SUPABASE_PUBLISHABLE_KEY,
		"Authorization: Bearer " + access_token,
		"Prefer: resolution=merge-duplicates",
	])
	var body := JSON.stringify({
		"id": user_id,
		"github_username": current_github_login,
		"avatar_url": avatar_url,
		"last_seen_at": now_iso,
		"updated_at": now_iso,
	})
	var upsert_req := HTTPRequest.new()
	add_child(upsert_req)
	upsert_req.request_completed.connect(func(_r, _c, _h, _b): upsert_req.queue_free())
	upsert_req.request(url, headers, HTTPClient.METHOD_POST, body)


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
	var parsed = JSON.parse_string(f.get_as_text())
	if parsed is Dictionary and parsed.has("access_token"):
		current_session = parsed
		current_github_login = extract_github_login(parsed.get("user", {}))
		if not current_github_login.is_empty():
			call_deferred("emit_signal", "session_changed", current_github_login)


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
