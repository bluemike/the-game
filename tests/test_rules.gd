extends SceneTree
## Rule tests. Run from the project folder:
##   godot --headless -s tests/test_rules.gd

const GameState := preload("res://scripts/game_state.gd")
const Player := preload("res://scripts/player.gd")

var failures := 0


func check(cond: bool, what: String) -> void:
	if cond:
		print("  ok   ", what)
	else:
		failures += 1
		printerr("  FAIL ", what)


func bar(x: int, y_top: int, z: int) -> Array:
	return [Vector3i(x, y_top, z), Vector3i(x, y_top - 1, z), Vector3i(x, y_top - 2, z)]


func _initialize() -> void:
	var size := Vector3i(9, 9, 9)

	print("Player")
	var p := Player.new(0, "P1", Color.BLUE, size, Vector3.AXIS_Y, true)
	check(p.start_cell == Vector3i(4, 8, 4), "starts in the centre of the top face")
	check(p.dig_direction == Vector3i(0, -1, 0), "digs downwards")
	check(p.is_goal_cell(Vector3i(0, 0, 8)) and not p.is_goal_cell(Vector3i(4, 1, 4)), "goal is the bottom face")

	print("Placement")
	var s := GameState.new(size)
	s.add_player(p)
	check(s.check_placement(p, [Vector3i(4, 8, 4)]) == "Overlaps your tunnel", "cannot overlap the start")
	check(s.check_placement(p, bar(4, 4, 4)) == "Must touch your tunnel", "floating piece is refused")
	check(s.check_placement(p, bar(4, 9, 3)) == "Outside the cube", "out of bounds is refused")
	check(s.check_placement(p, bar(4, 7, 4)) == "", "piece below the start fits")
	check(s.check_placement(p, bar(4, 8, 3)) == "", "piece beside the start fits")
	check(s.place(p, bar(4, 7, 4)), "place first bar")
	check(s.check_placement(p, bar(5, 8, 4)) == "", "may touch any part of the tunnel, not only the last piece")
	check(s.place(p, bar(4, 4, 4)), "place second bar")
	check(not p.has_won, "not won yet")
	check(s.best_progress(p) == 6, "depth reached is 6")
	check(s.place(p, bar(5, 2, 4)), "place third bar touching the side")
	check(p.has_won, "reaching the bottom face wins")
	check(s.check_placement(p, bar(3, 8, 4)) == "Tunnel already complete", "no moves after winning")
	check(s.undo_last(p) and not p.has_won and s.pieces_placed(p) == 2, "undo removes the winning piece")

	print("Line of sight")
	var q := Player.new(0, "P1", Color.BLUE, size, Vector3.AXIS_Y, true)
	var g := GameState.new(size)
	g.add_player(q)
	g.place(q, [Vector3i(4, 7, 4)])
	g.place(q, [Vector3i(4, 6, 4)])
	g.place(q, [Vector3i(5, 6, 4)])
	var eye := Vector3(4.5, 8.5, 4.5)
	check(g.grid.look_at_wall(eye, Vector3.DOWN, 0) == {"cell": Vector3i(4, 5, 4), "step": Vector3i.DOWN}, "looking down the shaft hits its floor")
	check(g.grid.look_at_wall(eye, Vector3.RIGHT, 0) == {"cell": Vector3i(5, 8, 4), "step": Vector3i.RIGHT}, "looking sideways hits the next wall")
	check(g.grid.look_at_wall(eye, Vector3.UP, 0)["cell"] == Vector3i(4, 9, 4), "looking up hits the edge of the cube")
	check(g.grid.look_at_wall(Vector3(4.5, 6.5, 4.5), Vector3(1, 0.1, 0), 0)["cell"] == Vector3i(6, 6, 4), "sight goes around into a side branch")
	check(g.grid.look_at_wall(Vector3(0.5, 0.5, 0.5), Vector3.DOWN, 0).is_empty(), "no wall when standing outside the tunnel")

	print("Multiplayer groundwork")
	var p2 := Player.new(1, "P2", Color.RED, size, Vector3.AXIS_X, false)
	s.add_player(p2)
	check(p2.start_cell == Vector3i(0, 4, 4), "second player starts on the left face")
	check(s.check_placement(p2, [Vector3i(1, 4, 4), Vector3i(2, 4, 4), Vector3i(3, 4, 4), Vector3i(4, 4, 4)]) == "Blocked by another tunnel", "tunnels block each other")

	print("\n%s" % ("ALL PASSED" if failures == 0 else "%d FAILED" % failures))
	quit(failures)
