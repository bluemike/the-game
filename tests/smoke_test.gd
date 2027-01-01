extends SceneTree
## Loads the real game scene and drives it with keys and the mouse.
##   godot --headless -s tests/smoke_test.gd

const START := Vector3i(4, 8, 4)

var main
var frames := 0
var failures := 0


func check(cond: bool, what: String) -> void:
	if cond:
		print("  ok   ", what)
	else:
		failures += 1
		printerr("  FAIL ", what)


func key(code: Key, shift := false) -> void:
	var e := InputEventKey.new()
	e.keycode = code
	e.pressed = true
	e.shift_pressed = shift
	main._unhandled_input(e)


func mouse(pos: Vector2, pressed: bool, shift := false, double := false) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.position = pos
	e.pressed = pressed
	e.shift_pressed = shift
	e.double_click = double
	main._unhandled_input(e)


func move_mouse(pos: Vector2, rel: Vector2) -> void:
	var e := InputEventMouseMotion.new()
	e.position = pos
	e.relative = rel
	main._unhandled_input(e)


func click(pos: Vector2) -> void:
	mouse(pos, true)
	mouse(pos, false)


func centre() -> Vector2:
	return main.get_viewport().get_visible_rect().size / 2.0


func cubes() -> int:
	return main.state.pieces_placed(main.player)


func owned(cell: Vector3i) -> bool:
	return main.state.grid.owner_of(cell) == 0


func fits() -> bool:
	return main.state.check_placement(main.player, [main.target]) == ""


func test_inside() -> void:
	var cam = main.tunnel_camera
	check(main.inside and cam.current and main._inside_root.visible and not main._outside_root.visible, "the game starts inside the tunnel")
	check(cam.cell == START, "the player stands in the start cell")
	click(centre())
	check(cubes() == 1 and owned(Vector3i(4, 7, 4)), "a click digs towards the goal")
	click(centre())
	check(cubes() == 2 and owned(Vector3i(4, 6, 4)), "the next click reaches the far end of the shaft")
	check(cam.cell == START, "placing does not move the player")
	key(KEY_W)
	key(KEY_W)
	key(KEY_W)
	check(cam.cell == Vector3i(4, 6, 4), "W walks along the view direction and stops at the wall")
	key(KEY_E)
	check(cam.cell == Vector3i(4, 7, 4), "E climbs up")
	cam.enter(cam.cell, Vector3.RIGHT)
	click(centre())
	check(cubes() == 3 and owned(Vector3i(5, 7, 4)), "a cube can go into a side wall in the middle of the tunnel")
	var yaw: float = cam.yaw
	mouse(centre(), true)
	move_mouse(centre() + Vector2(90, 0), Vector2(90, 0))
	mouse(centre() + Vector2(90, 0), false)
	check(cam.yaw != yaw and cubes() == 3, "dragging looks around and places nothing")
	cam.enter(START, Vector3.UP)
	click(centre())
	check(cubes() == 3 and main._wall_mark.material_override == main._ghost_bad, "the edge of the cube is marked red and can't be dug")
	cam.enter(Vector3i(5, 7, 4), Vector3.RIGHT)
	key(KEY_BACKSPACE)
	check(cubes() == 2 and owned(cam.cell), "undo moves the player out of a removed cube")


## Walks, looks and digs at random: the eye must never leave the tunnel.
func test_random_inside() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var ok := true
	for game in 5:
		main.new_game()
		for i in 400:
			if main.player.has_won:
				break
			var dir := Vector3(rng.randfn(), rng.randfn(), rng.randfn()).normalized()
			main.tunnel_camera.enter(main.tunnel_camera.cell, dir)
			key([KEY_W, KEY_A, KEY_S, KEY_D, KEY_E, KEY_Q, KEY_BACKSPACE][rng.randi_range(0, 6)])
			main.tunnel_camera.enter(main.tunnel_camera.cell, dir)
			ok = ok and owned(Vector3i(main.tunnel_camera.position.floor()))
			var before: int = main.state.grid.cells_of(0).size()
			click(Vector2(rng.randf(), rng.randf()) * centre() * 2.0)
			ok = ok and main.state.grid.cells_of(0).size() - before in [0, 1]
	check(ok, "random play inside keeps the player in the tunnel")
	main.new_game()


func test_switching() -> void:
	key(KEY_SPACE)
	check(not main.inside and main.camera.current and main._outside_root.visible and not main._inside_root.visible, "Space switches to the outside view")
	check(cubes() == 0, "Space does not place anything")
	key(KEY_SPACE)
	check(main.inside and main.tunnel_camera.current, "Space switches back into the tunnel")
	key(KEY_2)
	check(not main.inside and main.camera.mode == 1, "1-4 go straight to an outside view")
	check(main._tunnel_material.albedo_color.a == 1.0, "the tunnel is solid there")
	key(KEY_4)
	check(main.camera.mode == 3 and main._tunnel_material.albedo_color.a < 1.0, "4 shows the 45° view with a see-through tunnel")


func test_outside() -> void:
	main.new_game()
	check(not main.inside and fits(), "restarting keeps the view, and the cube touches the tunnel")
	key(KEY_ENTER)
	check(owned(Vector3i(4, 7, 4)) and main.target == Vector3i(4, 6, 4), "Enter places the cube and offers the next one below")
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var ok := true
	for i in 300:
		key([KEY_W, KEY_A, KEY_S, KEY_D, KEY_E, KEY_Q][rng.randi_range(0, 5)])
		ok = ok and fits()
		if rng.randf() < 0.1 and not main.player.has_won:
			var before: int = main.state.grid.cells_of(0).size()
			key(KEY_ENTER)
			ok = ok and main.state.grid.cells_of(0).size() == before + 1
		if main.player.has_won:
			main.new_game()
	check(ok, "moving with keys keeps the cube stuck to the tunnel, never inside it")

	main.new_game()
	key(KEY_ENTER)
	key(KEY_1)
	main.camera.snap_to_mode()
	var start: Vector3i = main.target
	var p: Vector2 = main.camera.unproject_position(main._cell_centre(start))
	var yaw: float = main.camera.yaw
	mouse(p, true)
	move_mouse(p + Vector2(60, 0), Vector2(60, 0))
	mouse(p + Vector2(60, 0), false)
	check(main.camera.yaw != yaw and main.target == start and not main.selected, "dragging orbits the camera, the cube stays")
	main.camera.snap_to_mode()
	p = main.camera.unproject_position(main._cell_centre(start))
	click(p)
	check(main.selected, "clicking the cube picks it up")
	yaw = main.camera.yaw
	mouse(p, true)
	move_mouse(p + Vector2(150, 0), Vector2(150, 0))
	mouse(p + Vector2(150, 0), false)
	check(main.target != start and fits() and main.camera.yaw == yaw, "dragging a picked-up cube moves it along the tunnel")
	click(p)
	check(not main.selected, "clicking again lets go")
	p = main.camera.unproject_position(main._cell_centre(main.target))
	var before := cubes()
	mouse(p, true, false, true)
	mouse(p, false)
	check(cubes() == before + 1, "a double-click places the cube")


func test_win() -> void:
	main.set_inside(true)
	main.new_game()
	for i in 8:
		click(centre())
	check(main.player.has_won and main._banner.visible, "digging straight down from inside wins")
	click(centre())
	check(cubes() == 8, "nothing can be placed after winning")
	key(KEY_BACKSPACE)
	check(not main.player.has_won and not main._banner.visible, "undo takes the win back")
	click(centre())
	key(KEY_R)
	check(not main.player.has_won and cubes() == 0 and not main._banner.visible, "R restarts")


func _initialize() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	main.grid_size = Vector3i(9, 9, 9)  # the positions here assume a 9-cell cube
	root.add_child(main)


func _process(_delta: float) -> bool:
	frames += 1
	if frames < 3:
		return false
	test_inside()
	test_random_inside()
	test_switching()
	test_outside()
	test_win()
	print("\n%s" % ("ALL PASSED" if failures == 0 else "%d FAILED" % failures))
	quit(failures)
	return true
