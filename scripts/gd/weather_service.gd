class_name WeatherService
extends Node

signal weather_updated(weather_by_city: Dictionary)

const OPEN_METEO_URL := "https://api.open-meteo.com/v1/forecast"
const REFRESH_INTERVAL_SEC := 600.0
const RETRY_ON_EMPTY_SEC := 45.0

var weather_by_city := {}

var _cities: Array = []
var _http: HTTPRequest = null
var _timer := 0.0
var _in_flight := false
var _pending_refetch := false


func _ready() -> void:
	_http = HTTPRequest.new()
	_http.accept_gzip = false
	add_child(_http)


func _process(delta: float) -> void:
	if _cities.is_empty():
		return
	_timer += delta
	var interval := RETRY_ON_EMPTY_SEC if weather_by_city.is_empty() else REFRESH_INTERVAL_SEC
	if _timer >= interval:
		_timer = 0.0
		fetch_weather()


func setup_cities(cities: Array) -> void:
	_cities = cities.duplicate()
	_timer = 0.0
	if _cities.is_empty():
		return
	if _in_flight:
		_pending_refetch = true
	else:
		fetch_weather()


func fetch_weather() -> void:
	if _http == null or _cities.is_empty() or _in_flight:
		return
	if _http.get_http_client_status() != HTTPClient.STATUS_DISCONNECTED:
		_pending_refetch = true
		return

	var url := build_forecast_url(_cities)
	if url.is_empty():
		return
	_in_flight = true
	_pending_refetch = false
	if not _http.request_completed.is_connected(_on_weather_response):
		_http.request_completed.connect(_on_weather_response, CONNECT_ONE_SHOT)
	if _http.request(url, PackedStringArray(), HTTPClient.METHOD_GET) != OK:
		_in_flight = false


static func build_forecast_url(cities: Array) -> String:
	var lats: Array[String] = []
	var lons: Array[String] = []
	for city in cities:
		if not (city is Dictionary):
			continue
		lats.append("%.4f" % float(city.get("lat", 0.0)))
		lons.append("%.4f" % float(city.get("lon", 0.0)))
	if lats.is_empty():
		return ""
	return "%s?latitude=%s&longitude=%s&current=temperature_2m,apparent_temperature,weather_code,is_day,precipitation,wind_speed_10m&timezone=America%%2FSao_Paulo" % [
		OPEN_METEO_URL,
		",".join(lats),
		",".join(lons),
	]


static func classify_wmo(wmo_code: int, is_day: int) -> Dictionary:
	if wmo_code >= 95:
		return {"kind": "storm", "label": "Tempestade", "short": "Temp."}
	if wmo_code in [51, 53, 55, 56, 57]:
		return {"kind": "rain", "label": "Garoa", "short": "Garoa"}
	if wmo_code in [61, 80]:
		return {"kind": "rain", "label": "Chuva leve", "short": "Chuva"}
	if wmo_code in [63, 65, 66, 67, 81, 82]:
		return {"kind": "rain", "label": "Chuva forte", "short": "Chuva"}
	if wmo_code in [45, 48]:
		return {"kind": "fog", "label": "Neblina", "short": "Nebl."}
	if wmo_code == 2:
		return {"kind": "cloudy", "label": "Parc. nublado", "short": "Nubl."}
	if wmo_code == 3:
		return {"kind": "cloudy", "label": "Nublado", "short": "Nubl."}
	if wmo_code == 1:
		return {
			"kind": "clear",
			"label": "Sol com nuvens" if is_day == 1 else "Noite c/ nuvens",
			"short": "Sol" if is_day == 1 else "Noite",
		}
	return {
		"kind": "clear",
		"label": "Ensolarado" if is_day == 1 else "Noite limpa",
		"short": "Sol" if is_day == 1 else "Noite",
	}


static func parse_open_meteo_response(cities: Array, parsed: Variant) -> Dictionary:
	var entries: Array = []
	if parsed is Array:
		entries = parsed
	elif parsed is Dictionary and parsed.has("current"):
		entries = [parsed]
	else:
		return {}

	var result := {}
	var count := mini(cities.size(), entries.size())
	for i in range(count):
		var city = cities[i]
		var entry = entries[i]
		if not (city is Dictionary) or not (entry is Dictionary):
			continue
		var current = entry.get("current", {})
		if not (current is Dictionary) or current.is_empty():
			continue
		var cid := str(city.get("id", ""))
		if cid.is_empty():
			continue
		var wmo := int(current.get("weather_code", 0))
		var is_day := int(current.get("is_day", 1))
		var info := classify_wmo(wmo, is_day)
		result[cid] = {
			"kind": str(info["kind"]),
			"label": str(info["label"]),
			"short": str(info["short"]),
			"wmo": wmo,
			"temp_c": float(current.get("temperature_2m", 0.0)),
			"feels_c": float(current.get("apparent_temperature", current.get("temperature_2m", 0.0))),
			"precip_mm": float(current.get("precipitation", 0.0)),
			"wind_kmh": float(current.get("wind_speed_10m", 0.0)),
			"is_day": is_day,
			"updated_at": str(current.get("time", "")),
		}
	return result


func _on_weather_response(_result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	_in_flight = false
	if code >= 200 and code < 300 and not body.is_empty():
		var text := body.get_string_from_utf8().strip_edges()
		if not text.is_empty():
			var parsed: Variant = JSON.parse_string(text)
			var next := parse_open_meteo_response(_cities, parsed)
			if not next.is_empty():
				weather_by_city = next
				weather_updated.emit(weather_by_city)
	if _pending_refetch:
		_pending_refetch = false
		call_deferred("fetch_weather")
