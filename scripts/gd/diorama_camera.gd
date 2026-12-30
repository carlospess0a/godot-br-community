class_name DioramaCamera
extends Camera2D

signal world_tapped(world_pos: Vector2)

@export var world_size := Vector2(2560.0, 2560.0)
@export var min_zoom := 0.12
@export var max_zoom := 8.0

var _is_flying := false
var _flight_start_pos := Vector2.ZERO
var _flight_start_zoom := 1.0
var _flight_target_pos := Vector2.ZERO
var _flight_target_zoom := 1.0
var _flight_elapsed := 0.0
var _flight_duration := 0.65

var _mouse_dragging := false
var _mouse_drag_distance := 0.0
var _active_touches := {}
var _touch_drag_distance := 0.0
var _had_multi_touch := false
var _last_pinch_distance := 0.0
var _last_pinch_center := Vector2.ZERO


func _ready() -> void:
	enabled = true
	fit_to_viewport(get_viewport_rect().size)


func _process(delta: float) -> void:
	if _is_flying:
		_flight_elapsed += maxf(0.0, delta)
		var raw_t := minf(1.0, _flight_elapsed / _flight_duration)
		var eased := 1.0 - pow(1.0 - raw_t, 3.0)
		position = _flight_start_pos.lerp(_flight_target_pos, eased)
		var z := lerpf(_flight_start_zoom, _flight_target_zoom, eased)
		zoom = Vector2(z, z)
		_clamp_position()
		if raw_t >= 1.0:
			_is_flying = false

	# Keyboard navigation (skip when typing in LineEdit)
	var focus_owner := get_viewport().gui_get_focus_owner()
	if focus_owner is LineEdit or focus_owner is TextEdit:
		return

	var move_dir := Vector2.ZERO
	if Input.is_key_pressed(KEY_LEFT) or Input.is_key_pressed(KEY_A):
		move_dir.x -= 1.0
	if Input.is_key_pressed(KEY_RIGHT) or Input.is_key_pressed(KEY_D):
		move_dir.x += 1.0
	if Input.is_key_pressed(KEY_UP) or Input.is_key_pressed(KEY_W):
		move_dir.y -= 1.0
	if Input.is_key_pressed(KEY_DOWN) or Input.is_key_pressed(KEY_S):
		move_dir.y += 1.0

	if move_dir != Vector2.ZERO:
		_is_flying = false
		position += move_dir.normalized() * (420.0 / zoom.x) * delta
		_clamp_position()


func _unhandled_input(event: InputEvent) -> void:
	var vp_size := get_viewport_rect().size

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_mouse_dragging = true
				_mouse_drag_distance = 0.0
			else:
				var was_tap := _mouse_dragging and _mouse_drag_distance < 8.0
				_mouse_dragging = false
				if was_tap:
					world_tapped.emit(screen_to_world(mb.position, vp_size))
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			zoom_at_screen_point(1.16, mb.position, vp_size)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			zoom_at_screen_point(0.86, mb.position, vp_size)

	elif event is InputEventMouseMotion and _mouse_dragging:
		var mm := event as InputEventMouseMotion
		_mouse_drag_distance += mm.relative.length()
		pan_by_screen_delta(mm.relative)

	elif event is InputEventMagnifyGesture:
		var mg := event as InputEventMagnifyGesture
		zoom_at_screen_point(mg.factor, mg.position, vp_size)

	elif event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed:
			_active_touches[st.index] = st.position
			if _active_touches.size() == 1:
				_touch_drag_distance = 0.0
				_had_multi_touch = false
				_last_pinch_distance = 0.0
			elif _active_touches.size() >= 2:
				_had_multi_touch = true
				var pts := _active_touches.values()
				_last_pinch_distance = pts[0].distance_to(pts[1])
				_last_pinch_center = (pts[0] + pts[1]) * 0.5
		else:
			if _active_touches.has(st.index):
				_active_touches.erase(st.index)
			if _active_touches.size() == 0:
				if not _had_multi_touch and _touch_drag_distance < 10.0:
					world_tapped.emit(screen_to_world(st.position, vp_size))
				_had_multi_touch = false
				_last_pinch_distance = 0.0
			elif _active_touches.size() == 1:
				_last_pinch_distance = 0.0

	elif event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		_active_touches[sd.index] = sd.position
		if _active_touches.size() == 1 and not _had_multi_touch:
			_touch_drag_distance += sd.relative.length()
			pan_by_screen_delta(sd.relative)
		elif _active_touches.size() >= 2:
			var pts := _active_touches.values()
			var center: Vector2 = (pts[0] + pts[1]) * 0.5
			var dist: float = pts[0].distance_to(pts[1])
			if _last_pinch_distance > 8.0 and dist > 8.0:
				pan_by_screen_delta(center - _last_pinch_center)
				zoom_at_screen_point(dist / _last_pinch_distance, center, vp_size)
			_last_pinch_distance = dist
			_last_pinch_center = center


func get_fit_view(view_size: Vector2) -> Dictionary:
	if view_size.x <= 0.0 or view_size.y <= 0.0:
		return {"pos": world_size * 0.5, "zoom": 1.0}
	var pad := 0.80 if view_size.x < 768.0 else 0.86
	var z := minf((view_size.x * pad) / world_size.x, (view_size.y * pad) / world_size.y)
	return {"pos": world_size * 0.5, "zoom": clampf(z, min_zoom, max_zoom)}


func fit_to_viewport(view_size: Vector2) -> void:
	_is_flying = false
	var fit := get_fit_view(view_size)
	position = fit["pos"]
	var z := float(fit["zoom"])
	zoom = Vector2(z, z)


func fly_to_viewport_fit(view_size: Vector2, duration := 0.55) -> void:
	var fit := get_fit_view(view_size)
	fly_to_world_point(fit["pos"], float(fit["zoom"]), duration)


func fly_to_world_point(target_pos: Vector2, target_zoom := -1.0, duration := 0.65) -> void:
	var desired_zoom := zoom.x if target_zoom < 0.0 else clampf(target_zoom, min_zoom, max_zoom)
	_flight_start_pos = position
	_flight_start_zoom = zoom.x
	_flight_target_pos = target_pos
	_flight_target_zoom = desired_zoom
	_flight_elapsed = 0.0
	_flight_duration = maxf(0.05, duration)
	_is_flying = true


func pan_by_screen_delta(delta_screen: Vector2) -> void:
	_is_flying = false
	position -= delta_screen / zoom.x
	_clamp_position()


func zoom_at_screen_point(factor: float, screen_pos: Vector2, view_size: Vector2) -> void:
	_is_flying = false
	var before := screen_to_world(screen_pos, view_size)
	var next_z := clampf(zoom.x * factor, min_zoom, max_zoom)
	zoom = Vector2(next_z, next_z)
	var after := screen_to_world(screen_pos, view_size)
	position += before - after
	_clamp_position()


func screen_to_world(screen_pos: Vector2, view_size: Vector2) -> Vector2:
	return (screen_pos - view_size * 0.5) / zoom.x + position


func is_flying() -> bool:
	return _is_flying


func _clamp_position() -> void:
	var margin := 180.0
	position.x = clampf(position.x, -margin, world_size.x + margin)
	position.y = clampf(position.y, -margin, world_size.y + margin)
