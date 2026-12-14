class_name Lobby
extends Node3D
## The hub: a practice yard plus three portals, one per game mode.

const HALF := 25.0

var spawn_point := Vector3(0, 0, 10)
## Each entry: { "pos": Vector3, "mode": Util.Mode }
var portals: Array[Dictionary] = []


func build() -> void:
	var grass := Color(0.3, 0.55, 0.32)
	Util.add_box(self, Vector3(0, -0.5, 0), Vector3(HALF * 2, 1, HALF * 2), grass)
	var wall := Color(0.4, 0.37, 0.33)
	Util.add_box(self, Vector3(0, 7, -HALF - 0.5), Vector3(HALF * 2 + 2, 14, 1), wall)
	Util.add_box(self, Vector3(0, 7, HALF + 0.5), Vector3(HALF * 2 + 2, 14, 1), wall)
	Util.add_box(self, Vector3(-HALF - 0.5, 7, 0), Vector3(1, 14, HALF * 2 + 2), wall)
	Util.add_box(self, Vector3(HALF + 0.5, 7, 0), Vector3(1, 14, HALF * 2 + 2), wall)
	# Invisible ceiling so nobody can climb out.
	Util.add_box(self, Vector3(0, 16, 0), Vector3(HALF * 2 + 2, 1, HALF * 2 + 2), Color.WHITE, 0.0, false)

	_build_practice_yard()
	_build_portal(-48.0, Util.Mode.REGULAR, "REGULAR", "Classic infection tag", Color(0.3, 0.8, 1.0))
	_build_portal(0.0, Util.Mode.MONSTER, "BE THE MONSTER", "Hunt everyone down", Color(1.0, 0.3, 0.25))
	_build_portal(48.0, Util.Mode.HIDE_SEEK, "HIDE AND SEEK", "Hide... or seek", Color(0.4, 1.0, 0.45))

	Util.add_label(self, "APE TAG", Vector3(0, 7.5, -22), 120, Color(1, 0.9, 0.3), 0.02)
	var help := "HOW TO MOVE\nPush your hands against the ground and walls to shove yourself around.\nSwing your arms to run. Let go to launch!\n\nRight stick: turn   |   Left Y / Menu: back to lobby\nWalk into a glowing portal to play."
	Util.add_label(self, help, Vector3(0, 2.6, 15.5), 40, Color.WHITE, 0.008)


func _build_practice_yard() -> void:
	var stone := Color(0.55, 0.5, 0.45)
	# Stairs of blocks + a few pillars to practice on (east side).
	for i in 4:
		var top := 1.2 * (i + 1)
		Util.add_box(self, Vector3(15 + i * 2.0, top * 0.5, 4), Vector3(2, top, 4), stone)
	Util.add_box(self, Vector3(23, 2.4, 4), Vector3(2, 4.8, 4), stone)
	var heights := [4.0, 6.5, 3.5, 5.5]
	var pillars := [Vector3(-14, 0, 8), Vector3(-17, 0, 3), Vector3(-12, 0, 2), Vector3(-19, 0, 9)]
	for i in pillars.size():
		Util.add_cylinder(self, pillars[i], 0.8, heights[i], Color(0.5, 0.38, 0.26))
	Util.add_box(self, Vector3(-15, 3.5, 5), Vector3(7, 0.6, 7), Color(0.7, 0.6, 0.4))
	# A tree in the middle for decoration (the trunk is solid).
	Util.add_cylinder(self, Vector3(0, 0, 0), 0.7, 5.0, Color(0.4, 0.28, 0.18))
	var crown := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 3.0
	sm.height = 4.5
	sm.radial_segments = 16
	sm.rings = 8
	crown.mesh = sm
	crown.material_override = Util.mat(Color(0.2, 0.5, 0.22))
	crown.position = Vector3(0, 6.5, 0)
	add_child(crown)


func _build_portal(angle_deg: float, mode: Util.Mode, title: String, subtitle: String, color: Color) -> void:
	var a := deg_to_rad(angle_deg)
	var pos := Vector3(sin(a) * 15.0, 0, -cos(a) * 15.0)
	var root := Node3D.new()
	root.position = pos
	root.rotation.y = -a
	add_child(root)

	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 1.3
	tm.outer_radius = 1.6
	tm.rings = 24
	tm.ring_segments = 8
	ring.mesh = tm
	ring.material_override = Util.mat(color, 1.5)
	ring.rotation_degrees = Vector3(90, 0, 0)
	ring.position = Vector3(0, 1.8, 0)
	root.add_child(ring)

	var disc := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 1.3
	cm.bottom_radius = 1.3
	cm.height = 0.04
	cm.radial_segments = 24
	cm.rings = 1
	disc.mesh = cm
	disc.material_override = Util.mat(Color(color.r, color.g, color.b, 0.35), 1.0)
	disc.rotation_degrees = Vector3(90, 0, 0)
	disc.position = Vector3(0, 1.8, 0)
	root.add_child(disc)

	# Pedestals so the ring isn't floating.
	Util.add_box(root, Vector3(-1.45, 0.1, 0), Vector3(0.6, 0.2, 0.6), Color(0.3, 0.3, 0.33))
	Util.add_box(root, Vector3(1.45, 0.1, 0), Vector3(0.6, 0.2, 0.6), Color(0.3, 0.3, 0.33))

	Util.add_label(root, title, Vector3(0, 4.4, 0), 72, color, 0.01)
	Util.add_label(root, subtitle, Vector3(0, 3.7, 0), 44, Color.WHITE, 0.01)

	portals.append({"pos": pos + Vector3(0, 1.8, 0), "mode": mode})
