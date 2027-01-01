extends Node3D
## Prototype entry point. Builds the whole scene in code (cube, camera, HUD),
## reads the keyboard and mouse, and asks GameState whether moves are allowed.

const GameState := preload("res://scripts/game_state.gd")
const Player := preload("res://scripts/player.gd")
const OrbitCamera := preload("res://scripts/orbit_camera.gd")
const TunnelCamera := preload("res://scripts/tunnel_camera.gd")
const CellMesh := preload("res://scripts/cell_mesh.gd")
const Grid := preload("res://scripts/grid.gd")

## Size of the play cube in cells.
@export var grid_size := Vector3i(24, 24, 24)

const HELP_INSIDE := """IN THE TUNNEL          H hides this
Space         outside view

Drag          look around (or arrows)
Click a wall  place a cube there
Enter         same, at the mouse
W A S D       walk through the tunnel
E / Q         climb up / down
Wheel         zoom

Backspace     undo
R             restart

Gold walls lead to the goal,
green walls back to the start,
dark red is the edge: no digging."""

const HELP_OUTSIDE := """OUTSIDE VIEW           H hides this
Space         back into the tunnel

Drag          orbit camera
Wheel, + / -  zoom
Click cube    pick it up
 then drag    slide it sideways
 Shift+drag   move it up / down
 click again  let go
Double-click  place the cube

W A S D       move the cube
E / Q         up / down
Enter         place
Backspace     undo
R             restart

1 Overview  2 Start  3 Follow
4 Through the start, 45°
V or Tab cycles these views"""

enum Drag { NONE, CUBE, CAMERA }

var state: GameState
var player: Player
## The cell where the next cube would go.
var target := Vector3i.ZERO
## True while the player is in the tunnel (main view), false in the outside view.
var inside := true

var camera: OrbitCamera
var tunnel_camera: TunnelCamera
var _outside_root: Node3D  # everything that is only drawn in the outside view
var _inside_root: Node3D   # everything that is only drawn in the tunnel
var _environment: Environment
var _wall_material: StandardMaterial3D
var _wall_mark: MeshInstance3D
var _wall_mesh: MeshInstance3D
var _wall_mark_mesh := BoxMesh.new()
var _player_marker: MeshInstance3D
var _aim_position := Vector2.ZERO
var _aim_hit := {}
var _help_label: Label
var _view_button: Button
var _place_button: Button
var _button_bar: HBoxContainer
var _tunnel_root: Node3D
var _ghost_root: Node3D
var _shadow_mesh := BoxMesh.new()
var _tunnel_material: StandardMaterial3D
var _ghost_ok: StandardMaterial3D
var _ghost_bad: StandardMaterial3D
var _shadow_material: StandardMaterial3D
var _status: RichTextLabel
var _help_panel: Control
var _banner: Control
var _banner_label: Label
var _face_labels: Array[Label3D] = []

# Mouse handling
var selected := false
var _drag := Drag.NONE
var _drag_plane: Plane
var _drag_vertical := false
var _drag_start_hit := Vector3.ZERO
var _drag_start_origin := Vector3i.ZERO
var _press_position := Vector2.ZERO

# Snapping: the cube only ever sits where it could be placed.
var _tunnel_version := 0
var _valid_version := -1
var _valid_cache: Array[Vector3i] = []
var _tunnel_shadow_material: StandardMaterial3D
var _edge_material: StandardMaterial3D
var _ghost_xray: StandardMaterial3D


func _ready() -> void:
	_outside_root = Node3D.new()
	add_child(_outside_root)
	_inside_root = Node3D.new()
	add_child(_inside_root)
	_build_environment()
	_build_frame()
	_build_inside()
	_tunnel_root = Node3D.new()
	_outside_root.add_child(_tunnel_root)
	_ghost_root = Node3D.new()
	_outside_root.add_child(_ghost_root)
	camera = OrbitCamera.new()
	add_child(camera)
	tunnel_camera = TunnelCamera.new()
	add_child(tunnel_camera)
	_aim_position = get_viewport().get_visible_rect().size / 2.0
	_build_hud()
	new_game()


func new_game() -> void:
	state = GameState.new(grid_size)
	player = Player.new(0, "Player 1", Color(0.25, 0.6, 1.0), grid_size, Vector3.AXIS_Y, true)
	state.add_player(player)
	_build_player_materials()
	if _banner != null:
		_banner.visible = false
	var goal_point := _cell_centre(player.start_cell)
	goal_point[player.goal_axis] = float(grid_size[player.goal_axis]) if player.goal_at_max else 0.0
	camera.setup(Vector3(grid_size) / 2.0, float(grid_size[grid_size.max_axis_index()]),
		_cell_centre(player.start_cell), goal_point)
	_apply_view_style()
	# Look straight at the goal, so the first click digs in the right direction.
	tunnel_camera.enter(player.start_cell, Vector3(player.dig_direction))
	_rebuild_tunnel()
	_next_cube(player.start_cell)
	set_inside(inside)


# --- Game actions -----------------------------------------------------------

## Offers the next cube just beyond the last one, towards the goal.
func _next_cube(last: Vector3i) -> void:
	_snap_near(Vector3(last + player.dig_direction))
	selected = false
	_refresh()


# --- Snapping ---------------------------------------------------------------
# A cube can only be placed touching the tunnel, so it is never shown anywhere
# else: every move or drag jumps to the nearest free neighbour of the tunnel.

## Every cell where a cube would fit.
func valid_cells() -> Array[Vector3i]:
	if _valid_version == _tunnel_version:
		return _valid_cache
	var seen := {}
	for t in state.grid.cells_of(player.id):
		for d in Grid.NEIGHBOURS:
			if state.grid.is_free(t + d):
				seen[t + d] = true
	_valid_cache.assign(seen.keys())
	_valid_version = _tunnel_version
	return _valid_cache


## Moves the cube to the fitting spot closest to wanted. False if none exists.
func _snap_near(wanted: Vector3) -> bool:
	var best := Vector3i.ZERO
	var best_dist := INF
	for o in valid_cells():
		var d := Vector3(o).distance_squared_to(wanted)
		if d < best_dist:
			best_dist = d
			best = o
	if best_dist == INF:
		return false
	target = best
	return true


## Jumps to the next fitting spot in a direction, preferring spots straight
## ahead over spots off to the side. Stays put if there is none.
func _snap_step(dir: Vector3i) -> void:
	var best := target
	var best_score := INF
	for o in valid_cells():
		var delta := o - target
		var along := delta.x * dir.x + delta.y * dir.y + delta.z * dir.z
		if along <= 0:
			continue
		var side := Vector3(delta - dir * along).length()
		var score := along + side * 3.0
		if score < best_score:
			best_score = score
			best = o
	target = best


## Places a cube at the target. In the tunnel that is the wall under the mouse.
func try_place() -> bool:
	if player.has_won:
		return false
	if inside:
		update_aim()
		if _aim_hit.is_empty() or target != _aim_hit["cell"]:
			return false
	var placed := target
	if not state.place(player, [placed]):
		return false
	_rebuild_tunnel()
	if player.has_won:
		_show_win()
		_refresh()
	else:
		_next_cube(placed)
	return true


func undo() -> void:
	if not state.undo_last(player):
		return
	_banner.visible = false
	_rebuild_tunnel()
	if state.grid.owner_of(tunnel_camera.cell) != player.id:
		_walk_to_nearest_cell()
	_snap_near(Vector3(target))
	_refresh()


# --- Inside the tunnel ------------------------------------------------------

func toggle_view() -> void:
	set_inside(not inside)


## Switches between the main view (in the tunnel) and the outside view.
func set_inside(value: bool) -> void:
	inside = value
	selected = false
	_drag = Drag.NONE
	camera.stop_dragging()
	tunnel_camera.stop_looking()
	_outside_root.visible = not inside
	_inside_root.visible = inside
	# In the tunnel the only light is the player's headlamp.
	_environment.ambient_light_energy = 0.35 if inside else 0.6
	if inside:
		tunnel_camera.make_current()
		Input.set_default_cursor_shape(Input.CURSOR_ARROW)
	else:
		camera.make_current()
		if state.check_placement(player, [target]) != "":
			_snap_near(Vector3(target))
	_help_label.text = HELP_INSIDE if inside else HELP_OUTSIDE
	_place_button.visible = not inside  # in the tunnel you click the wall itself
	_view_button.text = "Outside view" if inside else "Into the tunnel"
	# Texts and buttons changed size, so line both up with the screen edge again.
	_help_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 16)
	_button_bar.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE, 20)
	_refresh()


## Walks one cell along the tunnel, in the open direction closest to `wanted`.
func walk(wanted: Vector3) -> void:
	var best := Vector3i.ZERO
	var best_match := 0.5
	for d in Grid.NEIGHBOURS:
		if state.grid.owner_of(tunnel_camera.cell + d) != player.id:
			continue
		var how_close := Vector3(d).dot(wanted)
		if how_close > best_match:
			best_match = how_close
			best = d
	if best != Vector3i.ZERO:
		tunnel_camera.walk_to(tunnel_camera.cell + best)
		_refresh()


## Needed when undo removes the cell the player is standing in.
func _walk_to_nearest_cell() -> void:
	var here := tunnel_camera.cell
	var best := player.start_cell
	for c in state.grid.cells_of(player.id):
		if (c - here).length_squared() < (best - here).length_squared():
			best = c
	tunnel_camera.enter(best, tunnel_camera.look_direction())


func _process(_delta: float) -> void:
	if inside and update_aim():
		_update_hud()


## Finds the wall under the mouse and marks it. True if that changed.
func update_aim() -> bool:
	var hit := {}
	if not player.has_won:
		hit = state.grid.look_at_wall(tunnel_camera.project_ray_origin(_aim_position),
			tunnel_camera.project_ray_normal(_aim_position), player.id)
	var fits: bool = not hit.is_empty() and state.check_placement(player, [hit["cell"]]) == ""
	_wall_mark.visible = not hit.is_empty()
	if hit == _aim_hit:
		return false
	_aim_hit = hit
	if hit.is_empty():
		return true
	if fits:
		target = hit["cell"]
	var step := Vector3(hit["step"])
	_wall_mark_mesh.size = Vector3.ONE * 0.94 - step.abs() * 0.92
	_wall_mark.position = _cell_centre(hit["cell"]) - step * 0.5
	_wall_mark.material_override = _ghost_ok if fits else _ghost_bad
	return true


func _handle_mouse_inside(event: InputEvent) -> void:
	if event is InputEventMouse:
		_aim_position = event.position
	tunnel_camera.handle_input(event)
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_press_position = event.position
			_drag = Drag.CAMERA
		elif _drag == Drag.CAMERA:
			_drag = Drag.NONE
			# A click places a cube, a drag only looks around.
			if event.position.distance_to(_press_position) < 4.0:
				try_place()


func _walk_key(keycode: Key) -> bool:
	var view := tunnel_camera.global_transform.basis
	match keycode:
		KEY_W:
			walk(-view.z)
		KEY_S:
			walk(view.z)
		KEY_A:
			walk(-view.x)
		KEY_D:
			walk(view.x)
		KEY_E, KEY_PAGEUP:
			walk(Vector3.UP)
		KEY_Q, KEY_PAGEDOWN:
			walk(Vector3.DOWN)
		_:
			return false
	return true


# --- Input ------------------------------------------------------------------


## Moves the cube relative to where the camera is looking.
## x is left/right on screen, y is away from/towards the viewer.
func move_relative(screen_x: int, screen_y: int) -> void:
	var fwd := camera.floor_forward()
	var right := Vector3i(-fwd.z, 0, fwd.x)
	_move(right * screen_x + fwd * screen_y)


func _move(step: Vector3i) -> void:
	if player.has_won:
		return
	_snap_step(step)
	_refresh()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouse or event is InputEventGesture:
		if inside:
			_handle_mouse_inside(event)
		else:
			_handle_mouse(event)
		return
	if not (event is InputEventKey and event.pressed):
		return
	var key := event as InputEventKey
	if inside and _walk_key(key.keycode):
		get_viewport().set_input_as_handled()
		return
	match key.keycode:
		KEY_W:
			move_relative(0, 1)
		KEY_S:
			move_relative(0, -1)
		KEY_A:
			move_relative(-1, 0)
		KEY_D:
			move_relative(1, 0)
		KEY_E, KEY_PAGEUP:
			_move(Vector3i.UP)
		KEY_Q, KEY_PAGEDOWN:
			_move(Vector3i.DOWN)
		KEY_SPACE:
			if not key.echo:
				toggle_view()
		KEY_ENTER, KEY_KP_ENTER:
			if not key.echo:
				try_place()
		KEY_BACKSPACE:
			if not key.echo:
				undo()
		KEY_R:
			if not key.echo:
				new_game()
		KEY_1:
			_set_view(OrbitCamera.Mode.OVERVIEW)
		KEY_2:
			_set_view(OrbitCamera.Mode.START)
		KEY_3:
			_set_view(OrbitCamera.Mode.FOLLOW)
		KEY_4:
			_set_view(OrbitCamera.Mode.TUNNEL)
		KEY_V, KEY_TAB:
			if not key.echo:
				_set_view((camera.mode + 1) % OrbitCamera.MODE_NAMES.size())
		KEY_H, KEY_F1:
			if not key.echo:
				_help_panel.visible = not _help_panel.visible
		KEY_ESCAPE:
			selected = false
			_refresh()
		_:
			return
	get_viewport().set_input_as_handled()


## Picks one of the outside views, and leaves the tunnel if necessary.
func _set_view(mode: int) -> void:
	if inside:
		set_inside(false)
	camera.set_mode(mode)
	_apply_view_style()
	_update_hud()


## In the 45° view the tunnel is partly see-through, so you can look past it
## towards the goal face and still see the cube you are placing.
func _apply_view_style() -> void:
	var tunnel_view := camera.mode == OrbitCamera.Mode.TUNNEL
	var alpha := 0.6 if tunnel_view else 1.0
	for l in _face_labels:
		l.visible = not tunnel_view  # they would sit right on the line of sight
	_tunnel_material.albedo_color.a = alpha
	# The depth pre-pass draws only the front surface of the tunnel. Plain
	# transparency would show its inner and back faces too, which looks as
	# if cubes were pushed into each other.
	_tunnel_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS if alpha < 1.0 \
		else BaseMaterial3D.TRANSPARENCY_DISABLED


# --- Mouse ------------------------------------------------------------------

func _handle_mouse(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_on_left_press(event)
		else:
			_on_left_release(event)
		get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseMotion:
		if _drag == Drag.CUBE:
			_drag_cube_to(event.position)
		elif _drag == Drag.NONE:
			_update_hover(event.position)
	if _drag != Drag.CUBE:
		camera.handle_input(event)


## The mouse controls the camera until you click the cube. Then it controls
## the cube (drag to move it) until you click again.
func _on_left_press(event: InputEventMouseButton) -> void:
	_press_position = event.position
	_drag = Drag.NONE
	if player.has_won:
		_drag = Drag.CAMERA
		camera.handle_input(event)
		return
	var hit = _cube_hit(event.position)
	if event.double_click and hit != null:
		try_place()
		return
	if not selected:
		_drag = Drag.CAMERA
		camera.handle_input(event)
		return
	# Selected: a drag anywhere moves the cube, measured in a plane through it.
	_drag = Drag.CUBE
	_drag_vertical = event.shift_pressed
	_drag_start_origin = target
	var through: Vector3 = hit if hit != null else _cell_centre(target)
	if _drag_vertical:
		_drag_plane = Plane(camera.flat_forward(), through)
	else:
		_drag_plane = Plane(Vector3.UP, through)
	var start = _drag_plane.intersects_ray(camera.project_ray_origin(event.position),
		camera.project_ray_normal(event.position))
	_drag_start_hit = start if start != null else through


func _on_left_release(event: InputEventMouseButton) -> void:
	var clicked := event.position.distance_to(_press_position) < 4.0
	if _drag == Drag.CAMERA:
		camera.handle_input(event)
		# A click (not a drag) on the cube picks it up.
		if clicked and not player.has_won and _cube_hit(event.position) != null:
			selected = true
	elif _drag == Drag.CUBE and clicked:
		selected = false  # a second click lets go, the mouse controls the camera again
	_drag = Drag.NONE
	_refresh()


func _drag_cube_to(screen_pos: Vector2) -> void:
	var from := camera.project_ray_origin(screen_pos)
	var dir := camera.project_ray_normal(screen_pos)
	var hit = _drag_plane.intersects_ray(from, dir)
	if hit == null:
		return
	var delta: Vector3 = hit - _drag_start_hit
	var step := Vector3i(roundi(delta.x), roundi(delta.y), roundi(delta.z))
	if _drag_vertical:
		step = Vector3i(0, step.y, 0)
	else:
		step.y = 0
	var old := target
	_snap_near(Vector3(_drag_start_origin + step))
	if target != old:
		_refresh(false)


## Point where the mouse ray first hits the cube, or null.
func _cube_hit(screen_pos: Vector2):
	var from := camera.project_ray_origin(screen_pos)
	var dir := camera.project_ray_normal(screen_pos)
	return AABB(Vector3(target), Vector3.ONE).intersects_ray(from, dir)


func _update_hover(screen_pos: Vector2) -> void:
	if not player.has_won and _cube_hit(screen_pos) != null:
		Input.set_default_cursor_shape(Input.CURSOR_MOVE)
	else:
		Input.set_default_cursor_shape(Input.CURSOR_ARROW)


# --- Drawing ----------------------------------------------------------------

func _cell_centre(cell: Vector3i) -> Vector3:
	return Vector3(cell) + Vector3(0.5, 0.5, 0.5)


func _material(color: Color, unshaded := false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	if color.a < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if unshaded:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return m


func _build_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.06, 0.07, 0.1)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.6, 0.65, 0.75)
	env.ambient_light_energy = 0.6
	_environment = env
	var world := WorldEnvironment.new()
	world.environment = env
	add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, 35, 0)
	sun.light_energy = 1.1
	_outside_root.add_child(sun)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-20, -145, 0)
	fill.light_energy = 0.35
	_outside_root.add_child(fill)

	_ghost_ok = _material(Color(0.35, 1.0, 0.45, 0.55))
	_ghost_ok.emission_enabled = true
	_ghost_ok.emission = Color(0.1, 0.5, 0.15)
	_ghost_bad = _material(Color(1.0, 0.3, 0.3, 0.55))
	_ghost_bad.emission_enabled = true
	_ghost_bad.emission = Color(0.5, 0.08, 0.08)
	_shadow_material = _material(Color(1, 1, 1, 0.45), true)
	_ghost_xray = _material(Color(1, 1, 1, 0.18), true)
	_ghost_xray.no_depth_test = true
	_ghost_xray.render_priority = 1


func _build_player_materials() -> void:
	_tunnel_material = _material(Color.WHITE)
	_tunnel_material.vertex_color_use_as_albedo = true
	_edge_material = _material(Color.WHITE, true)
	_edge_material.vertex_color_use_as_albedo = true
	_tunnel_shadow_material = _material(player.color.darkened(0.2), true)
	_tunnel_shadow_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	var s := Vector3.ONE * 0.9
	s[player.goal_axis] = 0.04
	_shadow_mesh.size = s


## Cube outline, plus a grid drawn on the start face (green) and goal face (gold).
func _build_frame() -> void:
	var lines := ImmediateMesh.new()
	var line_mat := _material(Color.WHITE, true)
	line_mat.vertex_color_use_as_albedo = true
	line_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	lines.surface_begin(Mesh.PRIMITIVE_LINES, line_mat)
	var s := Vector3(grid_size)
	var edge := Color(0.8, 0.85, 1.0, 0.6)
	for a in 3:
		var b := (a + 1) % 3
		var c := (a + 2) % 3
		for i in 2:
			for j in 2:
				var p := Vector3.ZERO
				p[b] = s[b] * i
				p[c] = s[c] * j
				var q := p
				q[a] = s[a]
				_line(lines, p, q, edge)
	# Start face is the top (y = max), goal face is the bottom (y = 0).
	_face_grid(lines, Vector3.AXIS_Y, s.y, Color(0.4, 1.0, 0.5, 0.22))
	_face_grid(lines, Vector3.AXIS_Y, 0.0, Color(1.0, 0.8, 0.3, 0.6))
	lines.surface_end()
	var mi := MeshInstance3D.new()
	mi.mesh = lines
	_outside_root.add_child(mi)

	_face_quad(Vector3.AXIS_Y, s.y + 0.01, Color(0.3, 1.0, 0.45, 0.07))
	_face_quad(Vector3.AXIS_Y, -0.01, Color(1.0, 0.75, 0.2, 0.22))

	_face_labels.append(_label("START", Vector3(s.x / 2.0, s.y + 0.9, s.z / 2.0), Color(0.5, 1.0, 0.6)))
	_face_labels.append(_label("GOAL", Vector3(s.x / 2.0, -0.9, s.z / 2.0), Color(1.0, 0.8, 0.3)))


func _line(im: ImmediateMesh, a: Vector3, b: Vector3, color: Color) -> void:
	im.surface_set_color(color)
	im.surface_add_vertex(a)
	im.surface_set_color(color)
	im.surface_add_vertex(b)


func _face_grid(im: ImmediateMesh, axis: int, value: float, color: Color) -> void:
	var u := (axis + 1) % 3
	var v := (axis + 2) % 3
	var s := Vector3(grid_size)
	for i in grid_size[u] + 1:
		var a := Vector3.ZERO
		a[axis] = value
		a[u] = i
		var b := a
		b[v] = s[v]
		_line(im, a, b, color)
	for j in grid_size[v] + 1:
		var a := Vector3.ZERO
		a[axis] = value
		a[v] = j
		var b := a
		b[u] = s[u]
		_line(im, a, b, color)


func _face_quad(axis: int, value: float, color: Color) -> void:
	var u := (axis + 1) % 3
	var v := (axis + 2) % 3
	var corners: Array[Vector3] = []
	for p in [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]:
		var c := Vector3.ZERO
		c[axis] = value
		c[u] = p.x * grid_size[u]
		c[v] = p.y * grid_size[v]
		corners.append(c)
	var im := ImmediateMesh.new()
	var mat := _material(color, true)
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	im.surface_begin(Mesh.PRIMITIVE_TRIANGLES, mat)
	for idx in [0, 1, 2, 0, 2, 3]:
		im.surface_add_vertex(corners[idx])
	im.surface_end()
	var mi := MeshInstance3D.new()
	mi.mesh = im
	_outside_root.add_child(mi)


func _label(text: String, pos: Vector3, color: Color) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.position = pos
	l.modulate = color
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.font_size = 64
	l.pixel_size = 0.01
	l.outline_size = 12
	_outside_root.add_child(l)
	return l


## What is only seen from within: the wall look, the mark on the wall under the
## mouse, and (outside) a dot that shows where the player is.
func _build_inside() -> void:
	_wall_material = _material(Color.WHITE)
	_wall_material.vertex_color_use_as_albedo = true
	_wall_material.roughness = 0.95
	_wall_material.albedo_texture = _wall_texture()
	_wall_material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_wall_mark = MeshInstance3D.new()
	_wall_mark.mesh = _wall_mark_mesh
	_inside_root.add_child(_wall_mark)
	_wall_mesh = MeshInstance3D.new()
	_wall_mesh.material_override = _wall_material
	_inside_root.add_child(_wall_mesh)

	var ball := SphereMesh.new()
	ball.radius = 0.38
	ball.height = 0.76
	var mat := _material(Color(1.0, 0.55, 0.15), true)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.no_depth_test = true
	mat.render_priority = 2
	_player_marker = MeshInstance3D.new()
	_player_marker.mesh = ball
	_player_marker.material_override = mat
	_outside_root.add_child(_player_marker)


## Rough stone with a dark seam around the edge, so single cells can be told apart.
func _wall_texture() -> ImageTexture:
	var size := 128
	var noise := FastNoiseLite.new()
	noise.seed = 5
	noise.frequency = 0.045
	var img := Image.create(size, size, true, Image.FORMAT_RGB8)
	for y in size:
		for x in size:
			var edge := mini(mini(x, y), mini(size - 1 - x, size - 1 - y))
			var v := 0.86 + noise.get_noise_2d(x, y) * 0.22
			v *= lerpf(0.3, 1.0, smoothstep(1.0, 7.0, edge))
			img.set_pixel(x, y, Color(v, v, v))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


## Gold leads to the goal, green back to the start. The sides get darker with
## depth, and the two side directions differ a little to help with orientation.
func _wall_color(cell: Vector3i, dir: Vector3i) -> Color:
	if not state.grid.in_bounds(cell + dir):
		return Color(0.38, 0.14, 0.14)
	if dir == player.dig_direction:
		return Color(1.0, 0.78, 0.3)
	if dir == -player.dig_direction:
		return Color(0.4, 0.85, 0.5)
	var depth := float(player.progress_of(cell)) / maxi(1, grid_size[player.goal_axis] - 1)
	var base := player.color.lightened(0.3) if dir.x != 0 else player.color.lerp(Color(0.6, 0.45, 1.0), 0.5)
	return base.lerp(base.darkened(0.35), depth)


## The tunnel is drawn as one solid shape, coloured lighter near the start
## and darker towards the goal.
func _rebuild_tunnel() -> void:
	for child in _tunnel_root.get_children():
		child.queue_free()
	var depth := maxi(1, grid_size[player.goal_axis] - 1)
	var near := player.color.lightened(0.35)
	var far := player.color.darkened(0.35)
	var mesh := CellMesh.build(state.grid.cells_of(player.id), func(cell: Vector3i) -> Color:
		if cell == player.start_cell:
			return Color(0.3, 1.0, 0.45)
		return near.lerp(far, float(player.progress_of(cell)) / depth))
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = _tunnel_material
	_tunnel_root.add_child(mi)
	var edges := MeshInstance3D.new()
	edges.mesh = CellMesh.build_edges(state.grid.cells_of(player.id), Color(0.03, 0.06, 0.15))
	edges.material_override = _edge_material
	_tunnel_root.add_child(edges)
	_wall_mesh.mesh = CellMesh.build_inside(state.grid.cells_of(player.id), _wall_color)
	_tunnel_version += 1
	_build_tunnel_shadow()


## Where the tunnel already is, tinted onto the goal face like a shadow.
func _build_tunnel_shadow() -> void:
	var axis := player.goal_axis
	var u := (axis + 1) % 3
	var v := (axis + 2) % 3
	var face := _goal_face_coordinate(0.005)
	var spots := {}
	for c in state.grid.cells_of(player.id):
		var key := c
		key[axis] = 0
		spots[key] = true
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for key in spots:
		var corners: Array[Vector3] = []
		for q in [Vector2(0.05, 0.05), Vector2(0.95, 0.05), Vector2(0.95, 0.95), Vector2(0.05, 0.95)]:
			var p := Vector3(key)
			p[axis] = face
			p[u] += q.x
			p[v] += q.y
			corners.append(p)
		for i in [0, 1, 2, 0, 2, 3]:
			st.add_vertex(corners[i])
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = _tunnel_shadow_material
	_tunnel_root.add_child(mi)


## Coordinate on the goal axis just inside the goal face, lifted by `lift`.
func _goal_face_coordinate(lift: float) -> float:
	if player.goal_at_max:
		return float(grid_size[player.goal_axis]) - lift
	return lift


## Redraws the ghost cube, its shadow on the goal face and the HUD.
## follow: whether the follow camera should chase the cube (not while dragging).
func _refresh(follow := true) -> void:
	for child in _ghost_root.get_children():
		child.queue_free()
	_player_marker.position = _cell_centre(tunnel_camera.cell)
	if not player.has_won:
		var ghost := MeshInstance3D.new()
		ghost.mesh = CellMesh.build([target], func(_c: Vector3i) -> Color: return Color.WHITE)
		ghost.material_override = _ghost_ok if state.check_placement(player, [target]) == "" else _ghost_bad
		_ghost_root.add_child(ghost)
		# A faint copy drawn on top of everything, so the cube stays visible
		# when it is behind the tunnel.
		var xray := MeshInstance3D.new()
		xray.mesh = ghost.mesh
		_ghost_xray.albedo_color = Color(ghost.material_override.albedo_color, 0.18)
		xray.material_override = _ghost_xray
		_ghost_root.add_child(xray)
		if selected:  # a white outline shows that the mouse now moves the cube
			var outline := MeshInstance3D.new()
			outline.mesh = CellMesh.build_edges([target], Color.WHITE)
			outline.material_override = _edge_material
			_ghost_root.add_child(outline)
		var shadow := MeshInstance3D.new()
		shadow.mesh = _shadow_mesh
		shadow.material_override = _shadow_material
		var p := _cell_centre(target)
		p[player.goal_axis] = _goal_face_coordinate(0.03)  # sits on top of the tunnel's shadow
		shadow.position = p
		_ghost_root.add_child(shadow)
		if follow and _drag != Drag.CUBE:
			camera.follow_point = _cell_centre(target)
	_update_hud()


# --- HUD --------------------------------------------------------------------

func _panel(parent: Node, preset: int) -> PanelContainer:
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.02, 0.03, 0.06, 0.72)
	style.set_corner_radius_all(8)
	style.set_content_margin_all(12)
	panel.add_theme_stylebox_override("panel", style)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(panel)
	panel.set_anchors_and_offsets_preset(preset, Control.PRESET_MODE_MINSIZE, 16)
	return panel


func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var mono := SystemFont.new()
	mono.font_names = PackedStringArray(["Menlo", "Consolas", "DejaVu Sans Mono", "Liberation Mono", "monospace"])

	var status_panel := _panel(layer, Control.PRESET_TOP_LEFT)
	_status = RichTextLabel.new()
	_status.bbcode_enabled = true
	_status.fit_content = true
	_status.scroll_active = false
	_status.custom_minimum_size = Vector2(360, 0)
	_status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_status.add_theme_font_override("normal_font", mono)
	_status.add_theme_font_override("bold_font", mono)
	_status.add_theme_font_size_override("normal_font_size", 15)
	_status.add_theme_font_size_override("bold_font_size", 15)
	status_panel.add_child(_status)

	_help_panel = _panel(layer, Control.PRESET_TOP_RIGHT)
	_help_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	var help := Label.new()
	_help_label = help
	help.add_theme_font_override("font", mono)
	help.add_theme_font_size_override("font_size", 14)
	_help_panel.add_child(help)

	var centre := CenterContainer.new()
	centre.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(centre)
	centre.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_banner = _panel(centre, Control.PRESET_CENTER)
	_banner_label = Label.new()
	_banner_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_label.add_theme_font_size_override("font_size", 30)
	_banner_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.35))
	_banner.add_child(_banner_label)
	_banner.visible = false

	# Buttons along the bottom, so the game can be played with the mouse only.
	var bar := HBoxContainer.new()
	_button_bar = bar
	bar.add_theme_constant_override("separation", 10)
	layer.add_child(bar)
	for spec in [["Place", try_place], ["Undo", undo], ["Outside view", toggle_view],
			["Restart", new_game]]:
		var b := Button.new()
		b.text = spec[0]
		b.focus_mode = Control.FOCUS_NONE  # keep Space for switching views
		b.custom_minimum_size = Vector2(110, 40)
		b.pressed.connect(spec[1])
		bar.add_child(b)
		if b.text == "Outside view":
			_view_button = b
			b.custom_minimum_size.x = 150
		elif b.text == "Place":
			_place_button = b
	bar.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE, 20)
	bar.grow_horizontal = Control.GROW_DIRECTION_BOTH
	bar.grow_vertical = Control.GROW_DIRECTION_BEGIN


func _show_win() -> void:
	_banner_label.text = "Tunnel complete!\n%d cubes\n\nR to play again, Backspace to undo" \
		% state.pieces_placed(player)
	_banner.visible = true


func _update_hud() -> void:
	if _status == null:
		return
	var t := "[b]THE-GAME[/b]  tunnel prototype\n\n"
	t += "Cubes placed   %d\n" % state.pieces_placed(player)
	t += "Depth reached  %d / %d\n" % [state.best_progress(player), grid_size[player.goal_axis] - 1]
	t += "You are at     depth %d\n\n" % player.progress_of(tunnel_camera.cell)
	if player.has_won:
		t += "[color=#ffd75a]Goal reached![/color]\n"
	elif inside:
		var cell: Vector3i = _aim_hit.get("cell", target)
		var reason := state.check_placement(player, [cell])
		if reason == "":
			t += "[color=#6dff7a]Click the marked wall to place a cube.[/color]\n"
		elif reason == "Outside the cube":
			t += "[color=#ff6b6b]Edge of the cube, no digging here.[/color]\n"
		else:
			t += "[color=#ff6b6b]%s[/color]\n" % reason
	else:
		t += "Cube at  x %d  y %d  z %d\n" % [target.x, target.y, target.z]
		t += "[color=#6dff7a]Enter or double-click to place.[/color]\n"
		if selected:
			t += "[color=#9fd0ff]Mouse moves the cube. Click to let go.[/color]\n"
		else:
			t += "Click the cube to move it.\n"
	t += "View  %s" % ("In the tunnel" if inside else "Outside: " + camera.mode_name())
	_status.text = t
