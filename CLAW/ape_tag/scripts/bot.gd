class_name Bot
extends Agent
## Server-side AI gorilla (no visuals here; clients draw it as a Puppet).
## The active game mode tells it what to do (seek / flee / stop); the bot
## handles steering, jumping over obstacles and getting unstuck.

enum Move { STOP, SEEK, FLEE }

const GRAVITY := 12.0
const JUMP_SPEED := 9.0

var move_mode: Move = Move.STOP
var target := Vector3.ZERO
var threat := Vector3.ZERO
var speed := 5.0
var arena_center := Vector3.ZERO
var arena_half := 30.0
var arrive_dist := 1.2
var goal_age := 0.0
var facing_yaw := 0.0

var _stuck := 0.0
var _avoid_dir := Vector3.ZERO
var _avoid_time := 0.0
var _jump_cd := 0.0


func _ready() -> void:
	collision_layer = 2
	collision_mask = 1
	tag_reach = 0.9
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.3
	cap.height = 1.1
	cs.shape = cap
	add_child(cs)


func _on_role_changed() -> void:
	if role == Role.OUT:
		frozen = true


# ---------------------------------------------------------------- commands

func seek(pos: Vector3) -> void:
	move_mode = Move.SEEK
	target = pos


func flee_from(pos: Vector3) -> void:
	move_mode = Move.FLEE
	threat = pos


func stop() -> void:
	move_mode = Move.STOP


func set_goal(pos: Vector3) -> void:
	seek(pos)
	goal_age = 0.0


func at_target(dist: float = 1.5) -> bool:
	return Vector2(global_position.x - target.x, global_position.z - target.z).length() < dist


func teleport(pos: Vector3) -> void:
	global_position = pos
	velocity = Vector3.ZERO


# ---------------------------------------------------------------- movement

func _physics_process(delta: float) -> void:
	goal_age += delta
	_jump_cd = maxf(0.0, _jump_cd - delta)

	var desired := Vector3.ZERO
	if not frozen:
		match move_mode:
			Move.SEEK:
				desired = target - global_position
				desired.y = 0.0
				if desired.length() < arrive_dist:
					desired = Vector3.ZERO
			Move.FLEE:
				desired = global_position - threat
				desired.y = 0.0
				desired = desired.normalized()
				var rel := global_position - arena_center
				if maxf(absf(rel.x), absf(rel.z)) > arena_half * 0.7:
					desired += Vector3(-rel.x, 0, -rel.z).normalized() * 1.2
		desired = desired.normalized()
		if _avoid_time > 0.0:
			_avoid_time -= delta
			desired = _avoid_dir

	var wanted := desired * speed * speed_mult
	var accel := 30.0 if is_on_floor() else 8.0
	velocity.x = move_toward(velocity.x, wanted.x, accel * delta)
	velocity.z = move_toward(velocity.z, wanted.z, accel * delta)
	velocity.y -= GRAVITY * delta

	if desired != Vector3.ZERO and is_on_floor():
		_check_obstacle(desired)

	move_and_slide()

	var hspeed := Vector2(velocity.x, velocity.z).length()
	if desired != Vector3.ZERO and hspeed < 0.8:
		_stuck += delta
	else:
		_stuck = 0.0
	if _stuck > 0.45:
		_stuck = 0.0
		var sign := 1.0 if randf() < 0.5 else -1.0
		_avoid_dir = desired.rotated(Vector3.UP, sign * (PI * 0.5 + randf() * PI * 0.3))
		_avoid_time = 0.9
		if is_on_floor():
			velocity.y = JUMP_SPEED

	if hspeed > 0.4 and not frozen:
		facing_yaw = lerp_angle(facing_yaw, atan2(-velocity.x, -velocity.z), minf(1.0, 10.0 * delta))


func _check_obstacle(dir: Vector3) -> void:
	if _jump_cd > 0.0:
		return
	var from := global_position + Vector3(0, -0.3, 0)
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * 1.2, 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty() and hit.normal.y < 0.6:
		velocity.y = JUMP_SPEED
		_jump_cd = 0.8


func get_tag_points() -> Array[Vector3]:
	return [global_position]


func get_hit_points() -> Array[Vector3]:
	return [global_position, global_position + Vector3(0, 0.4, 0)]
