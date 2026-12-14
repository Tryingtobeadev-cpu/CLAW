class_name AntiCheat
extends RefCounted
## Server-side validation of client movement packets.
##
## Movement is simulated on the client (that's what makes VR locomotion feel
## good), so the server can't trust it blindly. Every packet is checked
## against what's physically possible in this game, using the server's own
## copy of the world geometry:
##   * packet shape / NaN / range checks           * speed budget (token bucket)
##   * sustained horizontal speed                  * wall tunnelling (ray between samples)
##   * noclip (head inside solid)                  * flight (ballistic height bound)
##   * arm reach (hands clamped to a human arm)    * frozen players held in place
## Violations rubber-band the player to their last good position and add to a
## "suspicion" score that decays over time; too much = kick + temporary ban.
## Tagging itself is never decided by clients at all.

enum Result { ACCEPT, DROP, REJECT }

const MAX_COORD := 1500.0
const BUDGET_CAP := 10.0          # meters of movement we'll "bank" (covers lag bursts)
const MAX_SPEED := 24.0           # m/s hard cap (game's own cap is 22)
const MAX_AVG_HSPEED := 13.0      # m/s horizontal, averaged over AVG_WINDOW
const AVG_WINDOW := 1.5
const REACH_MAX := 1.5            # hand may be this far from head
const REACH_HARD := 2.2
const NOCLIP_SECONDS := 0.4
const FLY_GRAVITY := 8.5          # deliberately a bit below 9.8 so legit play never trips it
const HEAD_SUPPORT_RADIUS := 0.4
const HAND_SUPPORT_RADIUS := 0.22


static func add(p: NetPlayerAgent, amount: float, reason: String) -> void:
	p.suspicion += amount
	print("[AC] %s (#%d) %s -> suspicion %.1f" % [p.player_name, p.net_id, reason, p.suspicion])


static func _near_solid(space: PhysicsDirectSpaceState3D, pos: Vector3, radius: float) -> bool:
	var shape := SphereShape3D.new()
	shape.radius = radius
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = shape
	q.transform = Transform3D(Basis.IDENTITY, pos)
	q.collision_mask = 1
	return not space.intersect_shape(q, 1).is_empty()


static func _inside_solid(space: PhysicsDirectSpaceState3D, pos: Vector3) -> bool:
	var q := PhysicsPointQueryParameters3D.new()
	q.position = pos
	q.collision_mask = 1
	return not space.intersect_point(q, 1).is_empty()


static func _clamp_hand(p: NetPlayerAgent, head: Vector3, hand: Vector3) -> Vector3:
	var off := hand - head
	var l := off.length()
	if l <= REACH_MAX:
		return hand
	add(p, 1.0 if l > REACH_HARD else 0.2, "arm reach %.2f m" % l)
	return head + off / l * REACH_MAX


static func _commit(p: NetPlayerAgent, head: Vector3, q: Quaternion, hl: Vector3, hr: Vector3) -> void:
	p.head = head
	p.head_quat = q
	p.hand_l = _clamp_hand(p, head, hl)
	p.hand_r = _clamp_hand(p, head, hr)
	p.global_position = head


static func validate(p: NetPlayerAgent, d: PackedFloat32Array, now: float, space: PhysicsDirectSpaceState3D) -> Result:
	# ---- 1. shape / sanity ----
	if d.size() != Config.STATE_LEN:
		add(p, 3.0, "bad packet length %d" % d.size())
		return Result.DROP
	for v in d:
		if not is_finite(v) or absf(v) > MAX_COORD:
			add(p, 5.0, "non-finite or out-of-range value")
			return Result.DROP
	if int(d[0]) != p.epoch:
		p.stale += 1                    # client hasn't applied our teleport yet
		return Result.DROP
	p.stale = 0

	var head := Vector3(d[1], d[2], d[3])
	var q := Quaternion(d[4], d[5], d[6], d[7])
	q = Quaternion.IDENTITY if q.length() < 0.5 else q.normalized()
	var hl := Vector3(d[8], d[9], d[10])
	var hr := Vector3(d[11], d[12], d[13])
	if head.y < -40.0 or head.y > 80.0:
		add(p, 3.0, "head height %.1f out of world" % head.y)
		return Result.REJECT

	# ---- 2. first packet after a teleport: just confirm it's where we sent them ----
	if not p.has_baseline:
		if Vector2(head.x - p.expected_pos.x, head.z - p.expected_pos.z).length() > 6.0:
			return Result.DROP
		_commit(p, head, q, hl, hr)
		p.has_baseline = true
		p.last_accept = now
		p.move_budget = BUDGET_CAP
		p.pos_hist.clear()
		p.pos_hist.append([now, head])
		return Result.ACCEPT

	var dt := clampf(now - p.last_accept, 0.005, 0.5)
	p.last_accept = now
	var old := p.head
	var dist := old.distance_to(head)

	# ---- 3. speed budget (token bucket: tolerates lag bursts, not teleports) ----
	p.move_budget = minf(p.move_budget + MAX_SPEED * dt, BUDGET_CAP) - dist
	if p.move_budget < 0.0:
		add(p, 2.0, "speed: moved %.1f m in %.2f s" % [dist, dt])
		p.move_budget = BUDGET_CAP * 0.5
		return Result.REJECT

	# ---- 4. wall tunnelling ----
	if dist > 0.03:
		var rq := PhysicsRayQueryParameters3D.create(old, head, 1)
		if not space.intersect_ray(rq).is_empty():
			add(p, 3.0, "passed through geometry")
			return Result.REJECT

	# ---- 5. noclip (head stuck inside a solid) ----
	if _inside_solid(space, head):
		p.inside_time += dt
		if p.inside_time > NOCLIP_SECONDS:
			add(p, 3.0, "noclip")
			p.inside_time = 0.0
			return Result.REJECT
	else:
		p.inside_time = 0.0

	# ---- 6. sustained horizontal speed ----
	p.pos_hist.append([now, head])
	while p.pos_hist.size() > 1 and now - float(p.pos_hist[0][0]) > AVG_WINDOW:
		p.pos_hist.pop_front()
	var span := now - float(p.pos_hist[0][0])
	if span > AVG_WINDOW * 0.8:
		var first: Vector3 = p.pos_hist[0][1]
		var hspeed := Vector2(head.x - first.x, head.z - first.z).length() / span
		if hspeed > MAX_AVG_HSPEED:
			add(p, 1.5, "sustained speed %.1f m/s" % hspeed)
			p.pos_hist.clear()
			return Result.REJECT

	# ---- 7. flight: when nothing is touching you, you must follow gravity ----
	var vy := clampf((head.y - old.y) / dt, -40.0, 40.0)
	p.vy_est = lerpf(p.vy_est, vy, 0.5)
	var supported: bool = p.frozen   # frozen players hover legitimately; skip the check
	if not p.frozen:
		supported = _near_solid(space, head, HEAD_SUPPORT_RADIUS) \
			or _near_solid(space, hl, HAND_SUPPORT_RADIUS) \
			or _near_solid(space, hr, HAND_SUPPORT_RADIUS)
	if supported:
		p.air_time = 0.0
		p.air_y0 = head.y
		p.vy_peak = maxf(p.vy_est, p.vy_peak - 20.0 * dt)
		p.air_vy0 = maxf(p.vy_peak, 0.0)
	else:
		p.air_time += dt
		var t := p.air_time
		var vy0 := minf(p.air_vy0 * 1.25 + 1.0, 16.0)
		var bound := p.air_y0 + vy0 * t - 0.5 * FLY_GRAVITY * t * t + 1.0
		if t > 0.1 and head.y > bound:
			add(p, 2.0, "flight: y=%.1f, max possible %.1f after %.2f s airborne" % [head.y, bound, t])
			p.air_time = 0.0
			return Result.REJECT

	# ---- accepted ----
	_commit(p, head, q, hl, hr)
	if p.inside_time == 0.0:
		# Ground reference = lowest tracked point; that's what the client's teleport() expects.
		p.last_good = Vector3(head.x, minf(head.y, minf(p.hand_l.y, p.hand_r.y)), head.z)
	return Result.ACCEPT


## Log-only mode: accept the packet anyway (violations were already logged).
static func commit_raw(p: NetPlayerAgent, d: PackedFloat32Array) -> void:
	if d.size() != Config.STATE_LEN:
		return
	for v in d:
		if not is_finite(v) or absf(v) > MAX_COORD:
			return
	var q := Quaternion(d[4], d[5], d[6], d[7])
	q = Quaternion.IDENTITY if q.length() < 0.5 else q.normalized()
	_commit(p, Vector3(d[1], d[2], d[3]), q, Vector3(d[8], d[9], d[10]), Vector3(d[11], d[12], d[13]))
	p.last_good = Vector3(p.head.x, minf(p.head.y, minf(p.hand_l.y, p.hand_r.y)), p.head.z)
