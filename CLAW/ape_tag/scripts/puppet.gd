class_name Puppet
extends Node3D
## Client-side visual for another gorilla (a human or a server bot).
## Humans: head + body + arms reaching to the real hand positions.
## Bots: a chunky gorilla that swings its arms while running.

const HUMAN := 0
const BOT := 1

var kind := HUMAN
var display_name := ""
var hue := 0.0
var role: int = Agent.Role.RUNNER
var last_update_ms := 0

var _tgt_head := Vector3.ZERO
var _tgt_quat := Quaternion.IDENTITY
var _tgt_hl := Vector3.ZERO
var _tgt_hr := Vector3.ZERO
var _head := Vector3.ZERO
var _quat := Quaternion.IDENTITY
var _hl := Vector3.ZERO
var _hr := Vector3.ZERO
var _snapped := false
var _swing := 0.0

var _mat := StandardMaterial3D.new()
var _head_n: MeshInstance3D
var _body_n: MeshInstance3D
var _hl_n: MeshInstance3D
var _hr_n: MeshInstance3D
var _arm_l: MeshInstance3D
var _arm_r: MeshInstance3D
var _bot_root: Node3D
var _bot_arm_l: Node3D
var _bot_arm_r: Node3D
var _label: Label3D


func setup(p_kind: int, p_name: String, p_hue: float) -> void:
	kind = p_kind
	display_name = p_name
	hue = p_hue
	_mat.roughness = 1.0
	if kind == HUMAN:
		_build_human()
	else:
		_build_bot()
	set_role(Agent.Role.RUNNER)


func _mesh(parent: Node3D, mesh: Mesh) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = _mat
	parent.add_child(mi)
	return mi


func _sphere(r: float) -> SphereMesh:
	var m := SphereMesh.new()
	m.radius = r
	m.height = r * 2.0
	m.radial_segments = 12
	m.rings = 6
	return m


func _capsule(r: float, h: float) -> CapsuleMesh:
	var m := CapsuleMesh.new()
	m.radius = r
	m.height = h
	m.radial_segments = 10
	m.rings = 3
	return m


func _build_human() -> void:
	_head_n = _mesh(self, _sphere(0.2))
	var eye_mat := Util.mat(Color.WHITE)
	for x in [-0.08, 0.08]:
		var eye := MeshInstance3D.new()
		eye.mesh = _sphere(0.04)
		eye.material_override = eye_mat
		eye.position = Vector3(x, 0.04, -0.17)
		_head_n.add_child(eye)
	_body_n = _mesh(self, _capsule(0.22, 0.75))
	_hl_n = _mesh(self, _sphere(0.09))
	_hr_n = _mesh(self, _sphere(0.09))
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.045
	cyl.bottom_radius = 0.045
	cyl.height = 1.0
	cyl.radial_segments = 8
	cyl.rings = 1
	_arm_l = _mesh(self, cyl)
	_arm_r = _mesh(self, cyl)
	_label = Label3D.new()
	_label.text = display_name
	_label.font_size = 48
	_label.pixel_size = 0.004
	_label.outline_size = 10
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.no_depth_test = true
	add_child(_label)


func _build_bot() -> void:
	_bot_root = Node3D.new()
	add_child(_bot_root)
	_mesh(_bot_root, _capsule(0.3, 1.1))
	var head := _mesh(_bot_root, _sphere(0.22))
	head.position = Vector3(0, 0.45, -0.18)
	var eye_mat := Util.mat(Color.WHITE)
	for x in [-0.08, 0.08]:
		var eye := MeshInstance3D.new()
		eye.mesh = _sphere(0.04)
		eye.material_override = eye_mat
		eye.position = Vector3(x, 0.5, -0.38)
		_bot_root.add_child(eye)
	_bot_arm_l = _make_bot_arm(-0.4)
	_bot_arm_r = _make_bot_arm(0.4)


func _make_bot_arm(x: float) -> Node3D:
	var pivot := Node3D.new()
	pivot.position = Vector3(x, 0.3, 0)
	var mi := _mesh(pivot, _capsule(0.09, 0.8))
	mi.position = Vector3(0, -0.3, 0)
	_bot_root.add_child(pivot)
	return pivot


func set_role(r: int) -> void:
	role = r
	var c := Color.from_hsv(hue, 0.5, 0.95)
	var glow := 0.0
	if r == Agent.Role.TAGGER:
		c = Color(1.0, 0.2, 0.15)
		glow = 0.7
	elif r == Agent.Role.OUT:
		c = Color(0.35, 0.35, 0.35)
	_mat.albedo_color = c
	_mat.emission_enabled = glow > 0.0
	_mat.emission = c
	_mat.emission_energy_multiplier = glow
	if _label:
		_label.modulate = Color(1, 0.4, 0.35) if r == Agent.Role.TAGGER else Color.WHITE


func apply(p_role: int, head: Vector3, quat: Quaternion, hl: Vector3, hr: Vector3) -> void:
	if p_role != role:
		set_role(p_role)
	_tgt_head = head
	_tgt_quat = quat
	_tgt_hl = hl
	_tgt_hr = hr
	last_update_ms = Time.get_ticks_msec()
	visible = true
	if not _snapped:
		_snapped = true
		_head = head
		_quat = quat
		_hl = hl
		_hr = hr


func _process(delta: float) -> void:
	if Time.get_ticks_msec() - last_update_ms > 700:
		visible = false    # server stopped telling us about this one (out of sight / region)
		return
	var k := 1.0 - exp(-22.0 * delta)
	var prev := _head
	_head = _head.lerp(_tgt_head, k)
	_quat = _quat.slerp(_tgt_quat, k)
	_hl = _hl.lerp(_tgt_hl, k)
	_hr = _hr.lerp(_tgt_hr, k)
	if kind == HUMAN:
		_update_human()
	else:
		_update_bot(delta, prev)


func _update_human() -> void:
	_head_n.global_transform = Transform3D(Basis(_quat), _head)
	var yaw := Basis(Vector3.UP, Basis(_quat).get_euler().y)
	_body_n.global_transform = Transform3D(yaw, _head + Vector3(0, -0.6, 0))
	_hl_n.global_position = _hl
	_hr_n.global_position = _hr
	_place_arm(_arm_l, _head + yaw * Vector3(-0.24, -0.3, 0), _hl)
	_place_arm(_arm_r, _head + yaw * Vector3(0.24, -0.3, 0), _hr)
	_label.global_position = _head + Vector3(0, 0.5, 0)


func _place_arm(mi: MeshInstance3D, a: Vector3, b: Vector3) -> void:
	var d := b - a
	var l := d.length()
	if l < 0.01:
		mi.visible = false
		return
	mi.visible = true
	var y := d / l
	var ref := Vector3.RIGHT if absf(y.dot(Vector3.RIGHT)) < 0.9 else Vector3.FORWARD
	var x := ref.cross(y).normalized()
	var z := x.cross(y).normalized()
	mi.global_transform = Transform3D(Basis(x, y * l, z), (a + b) * 0.5)


func _update_bot(delta: float, prev: Vector3) -> void:
	_bot_root.global_position = _head
	_bot_root.rotation.y = Basis(_quat).get_euler().y
	_bot_root.rotation.z = PI * 0.5 if role == Agent.Role.OUT else 0.0
	var hspeed := Vector2(_head.x - prev.x, _head.z - prev.z).length() / maxf(delta, 0.0001)
	if hspeed > 0.5 and role != Agent.Role.OUT:
		_swing += delta * hspeed * 2.0
		_bot_arm_l.rotation.x = sin(_swing) * 0.9
		_bot_arm_r.rotation.x = -sin(_swing) * 0.9
	else:
		_bot_arm_l.rotation.x = move_toward(_bot_arm_l.rotation.x, 0.0, 4.0 * delta)
		_bot_arm_r.rotation.x = move_toward(_bot_arm_r.rotation.x, 0.0, 4.0 * delta)
