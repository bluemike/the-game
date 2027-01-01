extends Camera3D
## First-person view: the player stands in one tunnel cell and looks around.
## The main script decides which cell that is (see walk_to).

const MAX_PITCH := deg_to_rad(89.0)
## How far the eye backs away from the cell centre, against the view
## direction. It gives a wider view but never leaves the cell.
const BACK_OFF := 0.42

var yaw := 0.0
var pitch := 0.0
var cell := Vector3i.ZERO

var _centre := Vector3.ZERO
var _looking := false


func _init() -> void:
	near = 0.02
	far = 200.0
	fov = 80.0
	# A headlamp: nearby walls are bright and the far end of the tunnel is dark.
	var lamp := OmniLight3D.new()
	lamp.omni_range = 16.0
	lamp.omni_attenuation = 0.8
	lamp.light_energy = 1.3
	lamp.light_specular = 0.1
	add_child(lamp)


## Jumps to a cell and looks along a direction, without the smooth walk.
func enter(p_cell: Vector3i, direction: Vector3) -> void:
	cell = p_cell
	_centre = Vector3(cell) + Vector3.ONE * 0.5
	pitch = clampf(asin(clampf(direction.y, -1.0, 1.0)), -MAX_PITCH, MAX_PITCH)
	if Vector2(direction.x, direction.z).length() > 0.01:
		yaw = atan2(-direction.x, -direction.z)
	_apply()


func walk_to(p_cell: Vector3i) -> void:
	cell = p_cell


func look_direction() -> Vector3:
	return -global_transform.basis.z


func stop_looking() -> void:
	_looking = false


## Dragging pulls the view along, like in a street-level map.
func handle_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		match event.button_index:
			MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE:
				_looking = event.pressed
			MOUSE_BUTTON_WHEEL_UP:
				if event.pressed:
					fov -= 4.0
			MOUSE_BUTTON_WHEEL_DOWN:
				if event.pressed:
					fov += 4.0
	elif event is InputEventMouseMotion and _looking:
		yaw += event.relative.x * 0.005
		pitch += event.relative.y * 0.005
	elif event is InputEventPanGesture:  # two-finger scroll on a trackpad
		yaw -= event.delta.x * 0.05
		pitch -= event.delta.y * 0.05
	elif event is InputEventMagnifyGesture:  # pinch on a trackpad
		fov /= event.factor
	_apply()


func _process(delta: float) -> void:
	if not current:
		return
	var turn := 1.8 * delta
	if Input.is_key_pressed(KEY_LEFT):
		yaw += turn
	if Input.is_key_pressed(KEY_RIGHT):
		yaw -= turn
	if Input.is_key_pressed(KEY_UP):
		pitch += turn
	if Input.is_key_pressed(KEY_DOWN):
		pitch -= turn
	var goal := Vector3(cell) + Vector3.ONE * 0.5
	_centre = _centre.lerp(goal, 1.0 - exp(-14.0 * delta))
	_apply()


func _apply() -> void:
	pitch = clampf(pitch, -MAX_PITCH, MAX_PITCH)
	fov = clampf(fov, 35.0, 100.0)
	rotation = Vector3(pitch, yaw, 0)
	var back := basis.z
	position = _centre + back / maxf(absf(back.x), maxf(absf(back.y), absf(back.z))) * BACK_OFF
