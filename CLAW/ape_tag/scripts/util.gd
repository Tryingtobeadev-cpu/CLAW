class_name Util
extends RefCounted
## Shared helpers for building simple geometry in code (no external assets needed).

enum Mode { REGULAR, MONSTER, HIDE_SEEK }

static var _mats: Dictionary = {}


static func mat(color: Color, emissive: float = 0.0) -> StandardMaterial3D:
	var key := "%s_%s" % [color.to_html(true), emissive]
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 1.0
	if emissive > 0.0:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = emissive
	if color.a < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mats[key] = m
	return m


## Adds a solid box (centered on pos). Collision layer 1 = "world".
static func add_box(parent: Node, pos: Vector3, size: Vector3, color: Color, rot_y: float = 0.0, show_mesh: bool = true) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	body.position = pos
	body.rotation.y = rot_y
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	if show_mesh:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = size
		mi.mesh = bm
		mi.material_override = mat(color)
		body.add_child(mi)
	parent.add_child(body)
	return body


## Adds a solid cylinder whose BOTTOM sits at base_pos.
static func add_cylinder(parent: Node, base_pos: Vector3, radius: float, height: float, color: Color) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	body.position = base_pos + Vector3(0, height * 0.5, 0)
	var shape := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = radius
	cyl.height = height
	shape.shape = cyl
	body.add_child(shape)
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = height
	cm.radial_segments = 16
	cm.rings = 1
	mi.mesh = cm
	mi.material_override = mat(color)
	body.add_child(mi)
	parent.add_child(body)
	return body


static func add_label(parent: Node, text: String, pos: Vector3, font_size: int = 64, color: Color = Color.WHITE, pixel_size: float = 0.01) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.position = pos
	l.font_size = font_size
	l.pixel_size = pixel_size
	l.outline_size = 14
	l.modulate = color
	l.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	parent.add_child(l)
	return l
