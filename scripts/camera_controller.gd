extends Camera3D
class_name CameraController

## Standard pan + zoom navigation for the main view.
##
## Mouse:
##   - Middle mouse drag: pan (screen-space, parallel to camera plane).
##   - Scroll wheel: zoom (dolly in perspective, resize in orthographic).
##
## Keyboard:
##   - Arrow keys / WASD: pan.
##   - + / =  and  - / _ : zoom in / out.
##   - PageUp / PageDown : zoom in / out.

@export var pan_speed_keyboard: float = 3.0    # world units per second
@export var pan_speed_mouse: float = 0.0035    # world units per pixel * distance factor
@export var zoom_step: float = 0.9             # multiplier per scroll tick (in)
@export var zoom_speed_keyboard: float = 2.0   # exp factor per second
@export var min_distance: float = 0.5
@export var max_distance: float = 50.0
@export var default_focus_distance: float = 5.0
@export var min_orthographic_size: float = 0.1
@export var max_orthographic_size: float = 50.0

var _panning: bool = false
var _focus_position: Vector3 = Vector3.ZERO
var _focus_tween: Tween

func _ready() -> void:
	_focus_position = Vector3.ZERO

func focus_node(target: Node3D, zoom: float = -1.0, duration: float = 0.0, interpolation_curve: String = "smooth") -> bool:
	if target == null:
		return false
	return focus_position(target.global_position, zoom, duration, interpolation_curve)

func focus_position(target_position: Vector3, zoom: float = -1.0, duration: float = 0.0, interpolation_curve: String = "smooth") -> bool:
	if duration < 0.0 or not is_interpolation_curve_supported(interpolation_curve):
		return false

	var target := _focus_target(target_position, zoom)
	var target_camera_position: Vector3 = target["camera_position"]
	var target_size: float = target["size"]

	_cancel_focus_tween()
	if duration <= 0.0:
		_focus_position = target_position
		global_position = target_camera_position
		if target_size > 0.0:
			size = target_size
		return true

	var settings := _interpolation_settings(interpolation_curve)
	var tween := create_tween()
	_focus_tween = tween
	tween.set_parallel(true)
	tween.set_trans(int(settings["transition"]))
	tween.set_ease(int(settings["ease"]))
	tween.tween_property(self, "_focus_position", target_position, duration)
	tween.tween_property(self, "global_position", target_camera_position, duration)
	if target_size > 0.0:
		tween.tween_property(self, "size", target_size, duration)
	tween.finished.connect(func() -> void:
		if _focus_tween == tween:
			_focus_tween = null
	)
	return true

func _focus_target(target_position: Vector3, zoom: float = -1.0) -> Dictionary:
	var forward: Vector3 = -global_transform.basis.z.normalized()
	if _uses_size_zoom():
		var target_size: float = -1.0
		if zoom > 0.0:
			target_size = clamp(zoom, min_orthographic_size, max_orthographic_size)
		var current_distance := get_focus_distance()
		if current_distance <= 0.0:
			current_distance = default_focus_distance
		current_distance = clamp(current_distance, min_distance, max_distance)
		return {
			"camera_position": target_position - forward * current_distance,
			"size": target_size
		}

	var resolved_distance := zoom
	if resolved_distance <= 0.0:
		resolved_distance = get_focus_distance()
	if resolved_distance <= 0.0:
		resolved_distance = default_focus_distance
	resolved_distance = clamp(resolved_distance, min_distance, max_distance)

	return {
		"camera_position": target_position - forward * resolved_distance,
		"size": -1.0
	}

func get_focus_position() -> Vector3:
	return _focus_position

func get_focus_distance() -> float:
	var forward: Vector3 = -global_transform.basis.z.normalized()
	var dist: float = (_focus_position - global_position).dot(forward)
	if dist <= 0.0:
		dist = global_position.distance_to(_focus_position)
	return dist

func get_projection_name() -> String:
	match projection:
		PROJECTION_PERSPECTIVE:
			return "perspective"
		PROJECTION_ORTHOGONAL:
			return "orthogonal"
		PROJECTION_FRUSTUM:
			return "frustum"
		_:
			return "unknown"

func normalize_interpolation_curve(curve: String) -> String:
	var normalized := curve.strip_edges().to_lower().replace("-", "_").replace(" ", "_")
	if normalized == "":
		return "smooth"
	return normalized

func is_interpolation_curve_supported(curve: String) -> bool:
	return not _interpolation_settings(curve).is_empty()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		match mb.button_index:
			MOUSE_BUTTON_MIDDLE:
				_panning = mb.pressed
				get_viewport().set_input_as_handled()
			MOUSE_BUTTON_WHEEL_UP:
				if mb.pressed:
					_zoom(zoom_step)
					get_viewport().set_input_as_handled()
			MOUSE_BUTTON_WHEEL_DOWN:
				if mb.pressed:
					_zoom(1.0 / zoom_step)
					get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and _panning:
		var mm: InputEventMouseMotion = event
		_pan_screen(-mm.relative.x, mm.relative.y, pan_speed_mouse)
		get_viewport().set_input_as_handled()

func _process(delta: float) -> void:
	# Keyboard pan: arrows + WASD.
	var pan_x: float = 0.0
	var pan_y: float = 0.0
	if Input.is_key_pressed(KEY_LEFT) or Input.is_key_pressed(KEY_A):
		pan_x -= 1.0
	if Input.is_key_pressed(KEY_RIGHT) or Input.is_key_pressed(KEY_D):
		pan_x += 1.0
	if Input.is_key_pressed(KEY_UP) or Input.is_key_pressed(KEY_W):
		pan_y += 1.0
	if Input.is_key_pressed(KEY_DOWN) or Input.is_key_pressed(KEY_S):
		pan_y -= 1.0
	if pan_x != 0.0 or pan_y != 0.0:
		var step: float = pan_speed_keyboard * delta
		_pan_world(pan_x * step, pan_y * step)

	# Keyboard zoom: + / - / PgUp / PgDn.
	var zoom_dir: float = 0.0
	if Input.is_key_pressed(KEY_EQUAL) or Input.is_key_pressed(KEY_PLUS) or Input.is_key_pressed(KEY_PAGEUP):
		zoom_dir -= 1.0
	if Input.is_key_pressed(KEY_MINUS) or Input.is_key_pressed(KEY_PAGEDOWN):
		zoom_dir += 1.0
	if zoom_dir != 0.0:
		_zoom(exp(zoom_dir * zoom_speed_keyboard * delta))

# ---- Internals ------------------------------------------------------------

func _pan_screen(dx_pixels: float, dy_pixels: float, speed: float) -> void:
	_cancel_focus_tween()
	# Scale by active zoom so panning feels consistent in perspective and orthographic modes.
	var distance: float = _screen_pan_scale()
	var t: Transform3D = global_transform
	var right: Vector3 = t.basis.x
	var up: Vector3 = t.basis.y
	var offset: Vector3 = right * (dx_pixels * speed * distance) + up * (dy_pixels * speed * distance)
	global_position += offset
	_focus_position += offset

func _pan_world(x: float, y: float) -> void:
	_cancel_focus_tween()
	var t: Transform3D = global_transform
	var right: Vector3 = t.basis.x
	var up: Vector3 = t.basis.y
	var offset: Vector3 = right * x + up * y
	global_position += offset
	_focus_position += offset

func _zoom(factor: float) -> void:
	_cancel_focus_tween()
	if _uses_size_zoom():
		size = clamp(size * factor, min_orthographic_size, max_orthographic_size)
		return

	# Dolly along the camera's forward axis, keeping aim direction.
	var forward: Vector3 = -global_transform.basis.z.normalized()
	var to_focus: Vector3 = _focus_position - global_position
	# Project current distance onto forward to get a focus point along the view ray.
	var dist: float = to_focus.dot(forward)
	if dist <= 0.0:
		dist = global_position.distance_to(_focus_position)
	var new_dist: float = clamp(dist * factor, min_distance, max_distance)
	global_position += forward * (dist - new_dist)

func _screen_pan_scale() -> float:
	if _uses_size_zoom():
		return max(size, min_orthographic_size)
	return max(get_focus_distance(), 1.0)

func _uses_size_zoom() -> bool:
	return projection == PROJECTION_ORTHOGONAL or projection == PROJECTION_FRUSTUM

func _cancel_focus_tween() -> void:
	if _focus_tween != null and is_instance_valid(_focus_tween):
		_focus_tween.kill()
	_focus_tween = null

func _interpolation_settings(curve: String) -> Dictionary:
	var key := normalize_interpolation_curve(curve)
	if key == "linear":
		return { "transition": Tween.TRANS_LINEAR, "ease": Tween.EASE_IN_OUT }
	if key == "smooth" or key == "ease_in_out" or key == "sine_in_out":
		return { "transition": Tween.TRANS_SINE, "ease": Tween.EASE_IN_OUT }
	if key == "ease_in" or key == "sine_in":
		return { "transition": Tween.TRANS_SINE, "ease": Tween.EASE_IN }
	if key == "ease_out" or key == "sine_out":
		return { "transition": Tween.TRANS_SINE, "ease": Tween.EASE_OUT }
	if key == "quad_in":
		return { "transition": Tween.TRANS_QUAD, "ease": Tween.EASE_IN }
	if key == "quad_out":
		return { "transition": Tween.TRANS_QUAD, "ease": Tween.EASE_OUT }
	if key == "quad_in_out":
		return { "transition": Tween.TRANS_QUAD, "ease": Tween.EASE_IN_OUT }
	if key == "cubic_in":
		return { "transition": Tween.TRANS_CUBIC, "ease": Tween.EASE_IN }
	if key == "cubic_out":
		return { "transition": Tween.TRANS_CUBIC, "ease": Tween.EASE_OUT }
	if key == "cubic_in_out":
		return { "transition": Tween.TRANS_CUBIC, "ease": Tween.EASE_IN_OUT }
	return {}
