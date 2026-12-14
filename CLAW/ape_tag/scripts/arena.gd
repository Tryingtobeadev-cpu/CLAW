class_name Arena
extends Node3D
## Procedurally built jungle-gym arena (same layout every time).
## Pillars, blocks, stair-platforms and walled "huts" for hiding.

const HALF := 30.0

## World-space center of the arena (set via `position` BEFORE calling build()).
var center := Vector3.ZERO
var spawn_points: Array[Vector3] = []
var hide_spots: Array[Vector3] = []

# Occupied circles as (x, z, radius) so props don't overlap.
var _occupied: Array[Vector3] = [Vector3(0, 0, 9.0)]


func build(seed_value: int = 1234) -> void:
	center = position
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value

	Util.add_box(self, Vector3(0, -0.5, 0), Vector3(HALF * 2, 1, HALF * 2), Color(0.26, 0.5, 0.27))
	var wall := Color(0.36, 0.33, 0.3)
	Util.add_box(self, Vector3(0, 7, -HALF - 0.5), Vector3(HALF * 2 + 2, 14, 1), wall)
	Util.add_box(self, Vector3(0, 7, HALF + 0.5), Vector3(HALF * 2 + 2, 14, 1), wall)
	Util.add_box(self, Vector3(-HALF - 0.5, 7, 0), Vector3(1, 14, HALF * 2 + 2), wall)
	Util.add_box(self, Vector3(HALF + 0.5, 7, 0), Vector3(1, 14, HALF * 2 + 2), wall)
	Util.add_box(self, Vector3(0, 16, 0), Vector3(HALF * 2 + 2, 1, HALF * 2 + 2), Color.WHITE, 0.0, false)

	# Center pad (where Hide and Seek seekers wait).
	var pad := MeshInstance3D.new()
	var pm := CylinderMesh.new()
	pm.top_radius = 3.5
	pm.bottom_radius = 3.5
	pm.height = 0.04
	pm.radial_segments = 24
	pm.rings = 1
	pad.mesh = pm
	pad.material_override = Util.mat(Color(0.8, 0.7, 0.35))
	pad.position = Vector3(0, 0.02, 0)
	add_child(pad)

	for i in 12:
		var a := TAU * i / 12.0
		spawn_points.append(center + Vector3(cos(a) * 7.0, 0, sin(a) * 7.0))

	_scatter_platforms(rng, 3)
	_scatter_huts(rng, 5)
	_scatter_pillars(rng, 16)
	_scatter_blocks(rng, 10)


func get_spawn_point(i: int) -> Vector3:
	return spawn_points[i % spawn_points.size()]


func random_point(rng: RandomNumberGenerator) -> Vector3:
	var m := HALF - 3.0
	return center + Vector3(rng.randf_range(-m, m), 0, rng.randf_range(-m, m))


func _free(x: float, z: float, r: float) -> bool:
	if absf(x) > HALF - r - 1.0 or absf(z) > HALF - r - 1.0:
		return false
	for o in _occupied:
		if Vector2(x, z).distance_to(Vector2(o.x, o.y)) < r + o.z + 1.5:
			return false
	return true


func _find_spot(rng: RandomNumberGenerator, r: float) -> Variant:
	for attempt in 40:
		var x := rng.randf_range(-HALF + r + 2, HALF - r - 2)
		var z := rng.randf_range(-HALF + r + 2, HALF - r - 2)
		if _free(x, z, r):
			return Vector2(x, z)
	return null


func _add_spots_around(x: float, z: float, r: float, rng: RandomNumberGenerator, count: int) -> void:
	for i in count:
		var a := rng.randf() * TAU
		hide_spots.append(center + Vector3(x + cos(a) * (r + 1.3), 0, z + sin(a) * (r + 1.3)))


func _scatter_pillars(rng: RandomNumberGenerator, count: int) -> void:
	for i in count:
		var r := rng.randf_range(0.5, 1.2)
		var p: Variant = _find_spot(rng, r)
		if p == null:
			continue
		var h := rng.randf_range(3.0, 9.0)
		var col := Color(0.45, 0.33, 0.22).lerp(Color(0.3, 0.45, 0.25), rng.randf())
		Util.add_cylinder(self, Vector3(p.x, 0, p.y), r, h, col)
		_occupied.append(Vector3(p.x, p.y, r))
		_add_spots_around(p.x, p.y, r, rng, 2)


func _scatter_blocks(rng: RandomNumberGenerator, count: int) -> void:
	for i in count:
		var size := Vector3(rng.randf_range(2.0, 5.0), rng.randf_range(1.0, 4.0), rng.randf_range(2.0, 5.0))
		var r := maxf(size.x, size.z) * 0.75
		var p: Variant = _find_spot(rng, r)
		if p == null:
			continue
		var col := Color(0.5, 0.52, 0.58).lerp(Color(0.6, 0.45, 0.4), rng.randf())
		var rot := rng.randf() * PI
		Util.add_box(self, Vector3(p.x, size.y * 0.5, p.y), size, col, rot)
		_occupied.append(Vector3(p.x, p.y, r))
		_add_spots_around(p.x, p.y, r, rng, 2)


func _scatter_platforms(rng: RandomNumberGenerator, count: int) -> void:
	for i in count:
		var r := 8.0
		var p: Variant = _find_spot(rng, r)
		if p == null or p.x + 11.0 > HALF - 1.0:
			continue
		var top := 4.8
		Util.add_box(self, Vector3(p.x, top - 0.3, p.y), Vector3(8, 0.6, 8), Color(0.72, 0.62, 0.42))
		for s in 3:
			var step_top := 3.6 - 1.2 * s
			Util.add_box(self, Vector3(p.x + 5.0 + s * 2.0, step_top * 0.5, p.y), Vector3(2, step_top, 3), Color(0.6, 0.55, 0.5))
		_occupied.append(Vector3(p.x + 3.0, p.y, r + 3.0))
		# A spot to crouch beneath the platform.
		hide_spots.append(center + Vector3(p.x - 1.0, 0, p.y))
		hide_spots.append(center + Vector3(p.x + 1.5, 0, p.y + 2.0))


func _scatter_huts(rng: RandomNumberGenerator, count: int) -> void:
	for i in count:
		var p: Variant = _find_spot(rng, 5.0)
		if p == null:
			continue
		var s := 6.0
		var h := 2.8
		var t := 0.4
		var col := Color(0.55, 0.4, 0.3)
		var x: float = p.x
		var z: float = p.y
		Util.add_box(self, Vector3(x, h * 0.5, z - s * 0.5), Vector3(s, h, t), col)                # back
		Util.add_box(self, Vector3(x - s * 0.5, h * 0.5, z), Vector3(t, h, s), col)                # left
		Util.add_box(self, Vector3(x + s * 0.5, h * 0.5, z), Vector3(t, h, s), col)                # right
		var door := 1.8
		var seg := (s - door) * 0.5
		Util.add_box(self, Vector3(x - (door + seg) * 0.5, h * 0.5, z + s * 0.5), Vector3(seg, h, t), col)  # front L
		Util.add_box(self, Vector3(x + (door + seg) * 0.5, h * 0.5, z + s * 0.5), Vector3(seg, h, t), col)  # front R
		_occupied.append(Vector3(x, z, 5.0))
		hide_spots.append(center + Vector3(x - 1.5, 0, z - 1.5))
		hide_spots.append(center + Vector3(x + 1.5, 0, z - 1.0))
