extends RefCounted
## Builds a single mesh for a group of cells. Only the outside faces are drawn,
## so a tunnel looks like one continuous solid instead of a stack of boxes.

const DIRECTIONS := [
	Vector3i(1, 0, 0), Vector3i(-1, 0, 0),
	Vector3i(0, 1, 0), Vector3i(0, -1, 0),
	Vector3i(0, 0, 1), Vector3i(0, 0, -1),
]


## color_of(cell) gives each cell's vertex colour. Returns null for no cells.
static func build(cells: Array, color_of: Callable) -> ArrayMesh:
	if cells.is_empty():
		return null
	var filled := {}
	for c in cells:
		filled[c] = true
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for c in cells:
		var color: Color = color_of.call(c)
		for dir in DIRECTIONS:
			if not filled.has(c + dir):
				_add_face(st, c, dir, color)
	return st.commit()


## The same shape seen from within: the walls face inwards, one textured square
## per cell side. color_of(cell, dir) gives the colour of each wall.
static func build_inside(cells: Array, color_of: Callable) -> ArrayMesh:
	var filled := {}
	for c in cells:
		filled[c] = true
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for c in cells:
		for dir in DIRECTIONS:
			if not filled.has(c + dir):
				_add_face(st, c, dir, color_of.call(c, dir), true)
	return st.commit()


static func _add_face(st: SurfaceTool, cell: Vector3i, dir: Vector3i, color: Color, inside := false) -> void:
	var a := 0 if dir.x != 0 else (1 if dir.y != 0 else 2)
	var positive: bool = dir[a] > 0
	var u := (a + 1) % 3
	var v := (a + 2) % 3
	var corners: Array[Vector3] = []
	for p in [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]:
		var q := Vector3(cell)
		q[a] += 1.0 if positive else 0.0
		q[u] += p.x
		q[v] += p.y
		corners.append(q)
	# Godot treats clockwise triangles (as seen from outside) as the front.
	var order := [0, 2, 1, 0, 3, 2] if positive != inside else [0, 1, 2, 0, 2, 3]
	var uvs := [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]
	st.set_normal(Vector3(-dir if inside else dir))
	st.set_color(color)
	for i in order:
		st.set_uv(uvs[i])
		st.add_vertex(corners[i])


## Lines along the outline of the shape: where it turns a corner or bends
## inwards. Flat stretches stay unbroken, so cells don't look separated.
static func build_edges(cells: Array, color: Color) -> ImmediateMesh:
	var filled := {}
	for c in cells:
		filled[c] = true
	var im := ImmediateMesh.new()
	im.surface_begin(Mesh.PRIMITIVE_LINES)
	var count := 0
	for c in cells:
		for d in DIRECTIONS:
			if filled.has(c + d):
				continue  # no face here
			for e in DIRECTIONS:
				if e == d or e == -d:
					continue
				var n: Vector3i = c + e
				# The face continues flat into the neighbour: no line.
				if filled.has(n) and not filled.has(n + d):
					continue
				_add_edge(im, c, d, e, color)
				count += 1
	if count == 0:
		im.surface_add_vertex(Vector3.ZERO)
		im.surface_add_vertex(Vector3.ZERO)
	im.surface_end()
	return im


static func _add_edge(im: ImmediateMesh, c: Vector3i, d: Vector3i, e: Vector3i, color: Color) -> void:
	var a := _axis(d)
	var b := _axis(e)
	var w := 3 - a - b
	var p := Vector3(c)
	p[a] += 1.0 if d[a] > 0 else 0.0
	p[b] += 1.0 if e[b] > 0 else 0.0
	# Nudge the line just outside the surface so it isn't hidden by it.
	p += (Vector3(d) + Vector3(e)) * 0.006
	var q := p
	q[w] += 1.0
	im.surface_set_color(color)
	im.surface_add_vertex(p)
	im.surface_set_color(color)
	im.surface_add_vertex(q)


static func _axis(v: Vector3i) -> int:
	return 0 if v.x != 0 else (1 if v.y != 0 else 2)
