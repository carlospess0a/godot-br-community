class_name CityValidator
extends Node

signal validation_finished(ok: bool, candidates: Array, error_msg: String)

const IBGE_MUNICIPIO_URL := "https://servicodados.ibge.gov.br/api/v1/localidades/municipios/"
const OPEN_METEO_GEO_URL := "https://geocoding-api.open-meteo.com/v1/search"

const UF_LIST: Array[String] = [
	"", "AC", "AL", "AM", "AP", "BA", "CE", "DF", "ES", "GO",
	"MA", "MG", "MS", "MT", "PA", "PB", "PE", "PI", "PR", "RJ",
	"RN", "RO", "RR", "RS", "SC", "SE", "SP", "TO",
]

var _http_ibge: HTTPRequest = null
var _http_geo: HTTPRequest = null
var _pending_candidates: Array = []
var _pending_query := ""


func _ready() -> void:
	_http_ibge = HTTPRequest.new()
	_http_ibge.accept_gzip = false
	add_child(_http_ibge)

	_http_geo = HTTPRequest.new()
	_http_geo.accept_gzip = false
	add_child(_http_geo)


func validate_city(city_name: String, uf_filter := "") -> void:
	if _http_ibge == null or _http_geo == null:
		validation_finished.emit(false, [], "Validador não inicializado.")
		return
	if _http_ibge.get_http_client_status() != HTTPClient.STATUS_DISCONNECTED or _http_geo.get_http_client_status() != HTTPClient.STATUS_DISCONNECTED:
		validation_finished.emit(false, [], "Já existe uma validação em andamento. Aguarde...")
		return

	var clean_name := city_name.strip_edges()
	var slug := to_slug(clean_name)
	if slug.length() < 2:
		validation_finished.emit(false, [], "Digite um nome de cidade válido (mínimo 2 letras).")
		return

	_pending_query = clean_name
	_pending_candidates.clear()

	var url := IBGE_MUNICIPIO_URL + slug.uri_encode()
	if not _http_ibge.request_completed.is_connected(_on_ibge_response):
		_http_ibge.request_completed.connect(_on_ibge_response.bind(uf_filter.strip_edges().to_upper()), CONNECT_ONE_SHOT)
	var err := _http_ibge.request(url, PackedStringArray(), HTTPClient.METHOD_GET)
	if err != OK:
		validation_finished.emit(false, [], "Falha ao consultar API do IBGE.")


func _on_ibge_response(_result: int, code: int, _headers: PackedStringArray, body: PackedByteArray, uf_filter: String) -> void:
	if code < 200 or code >= 300:
		validation_finished.emit(false, [], "Erro ao consultar IBGE (HTTP %d)." % code)
		return

	var text := body.get_string_from_utf8().strip_edges()
	var parsed: Variant = JSON.parse_string(text) if not text.is_empty() else null
	var candidates := extract_ibge_candidates(parsed, uf_filter)
	if candidates.is_empty():
		var msg := "Município \"%s\" não encontrado no IBGE." % _pending_query
		if not uf_filter.is_empty():
			msg = "Município \"%s (%s)\" não encontrado no IBGE." % [_pending_query, uf_filter]
		validation_finished.emit(false, [], msg)
		return

	_pending_candidates = candidates
	var official_name := str(candidates[0]["name"])
	var geo_url := "%s?name=%s&count=50&language=pt&format=json&countryCode=BR" % [
		OPEN_METEO_GEO_URL,
		official_name.uri_encode(),
	]
	if not _http_geo.request_completed.is_connected(_on_geo_response):
		_http_geo.request_completed.connect(_on_geo_response, CONNECT_ONE_SHOT)
	var err := _http_geo.request(geo_url, PackedStringArray(), HTTPClient.METHOD_GET)
	if err != OK:
		validation_finished.emit(false, [], "Falha ao consultar coordenadas da cidade.")


func _on_geo_response(_result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if code < 200 or code >= 300 or body.is_empty():
		validation_finished.emit(false, [], "Erro ao obter coordenadas (HTTP %d)." % code)
		return

	var text := body.get_string_from_utf8().strip_edges()
	var parsed: Variant = JSON.parse_string(text) if not text.is_empty() else null
	var results: Array = parsed.get("results", []) if parsed is Dictionary else []
	var matched := match_geocoding_for_candidates(_pending_candidates, results)
	if matched.is_empty():
		validation_finished.emit(false, [], "Cidade encontrada no IBGE, mas sem coordenadas válidas no mapa do Brasil.")
		return

	validation_finished.emit(true, matched, "")


static func extract_ibge_candidates(parsed: Variant, uf_filter := "") -> Array:
	var raw_list: Array = []
	if parsed is Array:
		raw_list = parsed
	elif parsed is Dictionary and parsed.has("id") and parsed.has("nome"):
		raw_list = [parsed]
	else:
		return []

	var uf_clean := uf_filter.strip_edges().to_upper()
	var out: Array = []
	for item in raw_list:
		if not (item is Dictionary):
			continue
		var ibge_id := int(item.get("id", 0))
		var nome := str(item.get("nome", "")).strip_edges()
		if ibge_id <= 0 or nome.is_empty():
			continue

		var uf_dict := _extract_uf_dict(item)
		var uf_sigla := str(uf_dict.get("sigla", "")).strip_edges().to_upper()
		var uf_nome := str(uf_dict.get("nome", "")).strip_edges()
		var regiao_dict: Dictionary = uf_dict.get("regiao", {}) if uf_dict.get("regiao", null) is Dictionary else {}
		var region := str(regiao_dict.get("nome", "")).strip_edges()
		if uf_sigla.length() != 2 or region.is_empty():
			continue
		if not uf_clean.is_empty() and uf_sigla != uf_clean:
			continue

		out.append({
			"ibge_id": ibge_id,
			"name": nome,
			"state": uf_sigla,
			"state_name": uf_nome,
			"region": region,
		})
	return out


static func _extract_uf_dict(item: Dictionary) -> Dictionary:
	var micro = item.get("microrregiao", null)
	if micro is Dictionary:
		var meso = micro.get("mesorregiao", null)
		if meso is Dictionary and meso.get("UF", null) is Dictionary:
			return meso["UF"]
	var imediata = item.get("regiao-imediata", null)
	if imediata is Dictionary:
		var interm = imediata.get("regiao-intermediaria", null)
		if interm is Dictionary and interm.get("UF", null) is Dictionary:
			return interm["UF"]
	return {}


static func match_geocoding_for_candidates(ibge_candidates: Array, geo_results: Array) -> Array:
	var validated: Array = []
	for cand in ibge_candidates:
		if not (cand is Dictionary):
			continue
		var target_name := normalize_text(str(cand.get("name", "")))
		var target_state := normalize_text(str(cand.get("state_name", "")))

		var best_geo := {}
		var best_score := -1
		for g in geo_results:
			if not (g is Dictionary):
				continue
			if str(g.get("country_code", "")).to_upper() != "BR":
				continue
			var g_admin1 := normalize_text(str(g.get("admin1", "")))
			if not target_state.is_empty() and g_admin1 != target_state:
				continue

			var g_name := normalize_text(str(g.get("name", "")))
			var g_admin2 := normalize_text(str(g.get("admin2", "")))
			var lat := float(g.get("latitude", 999.0))
			var lon := float(g.get("longitude", 999.0))
			if not is_valid_brazil_coord(lon, lat):
				continue

			var score := 0
			if g_name == target_name:
				score += 100
			elif g_admin2 == target_name:
				score += 40
			else:
				continue

			var fcode := str(g.get("feature_code", ""))
			if fcode.begins_with("PPL"):
				score += 30
			if fcode == "PPLA" or fcode == "PPLA2" or fcode == "PPLC":
				score += 20
			var pop := int(g.get("population", 0))
			if pop > 0:
				score += mini(25, int(log(float(pop)) * 2.0))

			if score > best_score:
				best_score = score
				best_geo = g

		if best_geo.is_empty():
			continue

		var final_lat := float(best_geo["latitude"])
		var final_lon := float(best_geo["longitude"])
		var cid := build_city_id(str(cand["name"]), str(cand["state"]))
		validated.append({
			"id": cid,
			"name": str(cand["name"]),
			"state": str(cand["state"]),
			"region": str(cand["region"]),
			"lat": final_lat,
			"lon": final_lon,
			"ibge_id": int(cand["ibge_id"]),
			"isCapital": false,
			"population": int(best_geo.get("population", 0)),
		})
	return validated


static func is_valid_brazil_coord(lon: float, lat: float) -> bool:
	if lon < BrazilGeo.MIN_LON or lon > BrazilGeo.MAX_LON or lat < BrazilGeo.MIN_LAT or lat > BrazilGeo.MAX_LAT:
		return false
	if BrazilGeo.point_in_polygon(lon, lat):
		return true
	# Allow coastal/island municipalities near simplified polygon boundary
	const OFFSETS: Array[Vector2] = [
		Vector2(0.45, 0.0), Vector2(-0.45, 0.0),
		Vector2(0.0, 0.45), Vector2(0.0, -0.45),
	]
	for off in OFFSETS:
		if BrazilGeo.point_in_polygon(lon + off.x, lat + off.y):
			return true
	return false


static func normalize_text(text: String) -> String:
	var s := text.strip_edges().to_lower()
	const MAP := {
		"á": "a", "à": "a", "â": "a", "ã": "a", "ä": "a",
		"é": "e", "è": "e", "ê": "e", "ë": "e",
		"í": "i", "ì": "i", "î": "i", "ï": "i",
		"ó": "o", "ò": "o", "ô": "o", "õ": "o", "ö": "o",
		"ú": "u", "ù": "u", "û": "u", "ü": "u",
		"ç": "c", "ñ": "n",
	}
	var out := ""
	for i in range(s.length()):
		var ch := s[i]
		out += str(MAP.get(ch, ch))
	return out


static func to_slug(text: String) -> String:
	var norm := normalize_text(text)
	var out := ""
	var prev_dash := false
	for i in range(norm.length()):
		var code := norm.unicode_at(i)
		var is_alnum := (code >= 97 and code <= 122) or (code >= 48 and code <= 57)
		if is_alnum:
			out += norm[i]
			prev_dash = false
		elif not prev_dash and not out.is_empty():
			out += "-"
			prev_dash = true
	return out.trim_suffix("-")


static func build_city_id(city_name: String, state_uf: String) -> String:
	var base := to_slug(city_name)
	var uf := to_slug(state_uf)
	if uf.is_empty():
		return base
	return "%s-%s" % [base, uf]
