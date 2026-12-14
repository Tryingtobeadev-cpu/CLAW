class_name VRPlayer
extends Agent
## VR player with Gorilla Tag style arm locomotion.
##
## How the movement works:
##  * Each hand is a small sphere that collides with the world (layer 1).
##  * When a hand is pushed INTO a surface, the body is moved out by the
##    penetration depth (so you shove yourself away from the surface) and
##    the hand's sliding motion along the surface drags you along.
##  * While any hand touches, your velocity is zero. When the last hand lets
##    go, you're launched with the average hand-push velocity of the last few
##    frames (that's the "jump").
##  * Otherwise you fall under gravity. Your body is a sphere at your head.

signal menu_pressed

const HAND_RADIUS := 0.09
const BODY_RADIUS := 0.2
const GRAVITY := 9.8
const MIN_PEN := 0.0005
const MAX_PUSH := 0.3
const HISTORY_SIZE := 6
const SNAP_DEGREES := 45.0
const HAND_OFFSET := Vector3(0, 0, -0.06)
const MAX_SPEED := 22.0

class Hand:
	var controller: XRController3D
	var probe: Node3D
	var visual: MeshInstance3D
	var mat: StandardMaterial3D
	var prev_local := Vector3.ZERO
	var touching := false

var origin: XROrigin3D
var camera: XRCamera3D
var hands: Array[Hand] = []
var body_shape: CollisionShape3D

var launch_mult := 1.1
var max_launch := 7.0
var hand_scale := 1.0

var _hand_shape := SphereShape3D.new()
var _query := PhysicsShapeQueryParameters3D.new()
var _history: Array[Vector3] = []
var _was_touching := false
var _turn_ready := true
var _menu_down := false
var _hud: Label3D
var _hud_text := ""
var _announce_label: Label3D
var _announce_left := 0.0


func _ready() -> void:
	collision_layer = 2
	collision_mask = 1
	tag_reach = 0.6

	body_shape = CollisionShape3D.new()
	var s := SphereShape3D.new()
	s.radius = BODY_RADIUS
	body_shape.shape = s
	add_child(body_shape)

	origin = XROrigin3D.new()
	add_child(origin)
	camera = XRCamera3D.new()
	origin.add_child(camera)

	_hand_shape.radius = HAND_RADIUS
	_query.shape = _hand_shape
	_query.collision_mask = 1
	_query.collide_with_bodies = true
	_query.collide_with_areas = false

	for tracker_name in [&"left_hand", &"right_hand"]:
		var h := Hand.new()
		h.controller = XRController3D.new()
		h.controller.tracker = tracker_name
		origin.add_child(h.controller)
		h.probe = Node3D.new()
		h.probe.position = HAND_OFFSET
		h.controller.add_child(h.probe)
		h.visual = MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = HAND_RADIUS
		sm.height = HAND_RADIUS * 2.0
		sm.radial_segments = 16
		sm.rings = 8
		h.visual.mesh = sm
		h.mat = StandardMaterial3D.new()
		h.visual.material_override = h.mat
		h.probe.add_child(h.visual)
		hands.append(h)

	_build_hud()
	_on_role_changed()


# ---------------------------------------------------------------- HUD

func _build_hud() -> void:
	# Wrist display on the left controller.
	_hud = Label3D.new()
	_hud.font_size = 48
	_hud.pixel_size = 0.0006
	_hud.outline_size = 10
	_hud.rotation_degrees = Vector3(-90, 0, 0)
	_hud.position = Vector3(0, 0.05, 0.02)
	_hud.no_depth_test = true
	_hud.text = ""
	hands[0].controller.add_child(_hud)

	# Big floating message in front of your face.
	_announce_label = Label3D.new()
	_announce_label.font_size = 72
	_announce_label.pixel_size = 0.0035
	_announce_label.outline_size = 18
	_announce_label.position = Vector3(0, 0.1, -1.8)
	_announce_label.no_depth_test = true
	_announce_label.render_priority = 10
	_announce_label.modulate = Color(1, 0.95, 0.4)
	_announce_label.visible = false
	camera.add_child(_announce_label)


func set_hud_text(text: String) -> void:
	if text == _hud_text:
		return
	_hud_text = text
	_hud.text = text


func announce(text: String, seconds: float = 3.0) -> void:
	_announce_label.text = text
	_announce_label.visible = true
	_announce_left = seconds


func _process(delta: float) -> void:
	if _announce_left > 0.0:
		_announce_left -= delta
		if _announce_left <= 0.0:
			_announce_label.visible = false


# ---------------------------------------------------------------- Agent API

func _on_role_changed() -> void:
	if hands.is_empty():
		return
	var c := Color(0.35, 0.6, 1.0)
	match role:
		Role.TAGGER:
			c = Color(1.0, 0.2, 0.15)
		Role.OUT:
			c = Color(0.4, 0.4, 0.4)
	for h in hands:
		h.mat.albedo_color = c
		h.mat.emission_enabled = true
		h.mat.emission = c
		h.mat.emission_energy_multiplier = 0.6


func get_head_position() -> Vector3:
	return camera.global_position


func get_focus_position() -> Vector3:
	return camera.global_position


func get_tag_points() -> Array[Vector3]:
	return [hands[0].probe.global_position, hands[1].probe.global_position, camera.global_position]


func get_hit_points() -> Array[Vector3]:
	var head := camera.global_position
	return [head, head + Vector3.DOWN * 0.3, hands[0].probe.global_position, hands[1].probe.global_position]


func apply_modifiers(p_launch_mult: float, p_max_launch: float, p_reach: float, p_hand_scale: float) -> void:
	launch_mult = p_launch_mult
	max_launch = p_max_launch
	tag_reach = p_reach
	hand_scale = p_hand_scale
	_hand_shape.radius = HAND_RADIUS * hand_scale
	for h in hands:
		h.visual.scale = Vector3.ONE * hand_scale


func reset_modifiers() -> void:
	apply_modifiers(1.1, 7.0, 0.6, 1.0)


func haptic(strength: float = 0.5, duration: float = 0.1) -> void:
	for h in hands:
		h.controller.trigger_haptic_pulse("haptic", 0.0, strength, duration, 0.0)


## Puts the player's feet-ish origin so the head hovers just above `pos`.
func teleport(pos: Vector3) -> void:
	var lowest := minf(camera.position.y, minf(hands[0].probe.position.y + hands[0].controller.position.y, hands[1].probe.position.y + hands[1].controller.position.y))
	lowest = maxf(lowest, 0.0)
	global_position = pos - Vector3(0, lowest - 0.3, 0)
	velocity = Vector3.ZERO
	_history.clear()
	_was_touching = false
	_update_body_shape()
	for h in hands:
		h.prev_local = origin.to_local(h.probe.global_position)


func snap_turn(degrees: float) -> void:
	var cam_pos := camera.global_position
	var rot := Transform3D(Basis(Vector3.UP, deg_to_rad(degrees)), Vector3.ZERO)
	var pivot := Transform3D(Basis.IDENTITY, cam_pos)
	origin.global_transform = pivot * rot * pivot.affine_inverse() * origin.global_transform


# ---------------------------------------------------------------- locomotion

func _update_body_shape() -> void:
	body_shape.global_position = camera.global_position


func _handle_input() -> void:
	var x := hands[1].controller.get_vector2("primary").x
	if _turn_ready and absf(x) > 0.7:
		snap_turn(-signf(x) * SNAP_DEGREES)
		_turn_ready = false
	elif absf(x) < 0.3:
		_turn_ready = true

	var left := hands[0].controller
	var menu := left.is_button_pressed("menu_button") or left.is_button_pressed("by_button")
	if menu and not _menu_down:
		menu_pressed.emit()
	_menu_down = menu


## Returns the vector needed to push the hand sphere out of the world.
## `prev_pos` is where the hand was last frame (relative to the body), used to
## work out which surface a fast hand passed through.
func _probe_hand(pos: Vector3, prev_pos: Vector3) -> Vector3:
	var space := get_world_3d().direct_space_state

	# Hand centre inside a solid? Contact points are unreliable there, so find
	# the surface the hand entered through and push out of that.
	var pp := PhysicsPointQueryParameters3D.new()
	pp.position = pos
	pp.collision_mask = 1
	if not space.intersect_point(pp, 1).is_empty():
		var rq := PhysicsRayQueryParameters3D.create(prev_pos, pos, 1)
		var hit := space.intersect_ray(rq)
		if not hit.is_empty():
			var n: Vector3 = hit.normal
			var surface_pos: Vector3 = hit.position + n * (_hand_shape.radius + 0.002)
			return surface_pos - pos
		return Vector3.UP * MAX_PUSH   # no idea how we got here: pop upwards

	_query.transform = Transform3D(Basis.IDENTITY, pos)
	var contacts := space.collide_shape(_query, 8)
	var best := Vector3.ZERO
	var i := 0
	while i + 1 < contacts.size():
		var on_hand: Vector3 = contacts[i]
		var on_world: Vector3 = contacts[i + 1]
		var v := on_world - on_hand
		if v.length_squared() > best.length_squared():
			best = v
		i += 2
	return best


func _move_body(motion: Vector3) -> Vector3:
	if motion.length_squared() < 1e-10:
		return Vector3.ZERO
	var before := global_position
	move_and_collide(motion)
	return global_position - before


func _physics_process(delta: float) -> void:
	if delta <= 0.0:
		return
	_update_body_shape()
	_handle_input()

	# Hand motion in tracking space, rotated into world space. Negated:
	# pushing a hand one way moves the body the other way.
	var hand_deltas: Array[Vector3] = []
	var prev_world: Array[Vector3] = []
	for h in hands:
		var cur := origin.to_local(h.probe.global_position)
		hand_deltas.append(origin.global_basis * (h.prev_local - cur))
		prev_world.append(origin.to_global(h.prev_local))
		h.prev_local = cur

	if frozen:
		velocity = Vector3.ZERO
		_history.clear()
		_was_touching = false
		return

	var touch_count := 0
	var tangent_sum := Vector3.ZERO
	var delta_sum := Vector3.ZERO
	for i in hands.size():
		var h := hands[i]
		var pen := _probe_hand(h.probe.global_position, prev_world[i])
		var touching := pen.length() > MIN_PEN
		if touching:
			pen = pen.limit_length(MAX_PUSH)
			_move_body(pen)
			var n := pen.normalized()
			var d := hand_deltas[i]
			tangent_sum += d - n * d.dot(n)
			delta_sum += d
			touch_count += 1
			if not h.touching:
				haptic_hand(i, 0.35, 0.05)
		h.touching = touching

	if touch_count > 0:
		_move_body(tangent_sum / touch_count)
		_history.push_back(delta_sum / touch_count / delta)
		if _history.size() > HISTORY_SIZE:
			_history.pop_front()
		velocity = Vector3.ZERO
		_was_touching = true
	else:
		if _was_touching:
			var avg := Vector3.ZERO
			for v in _history:
				avg += v
			if not _history.is_empty():
				avg /= _history.size()
			velocity = (avg * launch_mult * speed_mult).limit_length(max_launch)
			_history.clear()
			_was_touching = false
		velocity.y -= GRAVITY * delta
		velocity = velocity.limit_length(MAX_SPEED)
		var col := move_and_collide(velocity * delta)
		if col:
			var n := col.get_normal()
			velocity = velocity.slide(n)
			if n.y > 0.7:
				velocity.x *= 0.85
				velocity.z *= 0.85


func haptic_hand(index: int, strength: float, duration: float) -> void:
	hands[index].controller.trigger_haptic_pulse("haptic", 0.0, strength, duration, 0.0)
