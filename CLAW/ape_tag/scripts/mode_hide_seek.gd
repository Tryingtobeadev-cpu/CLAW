class_name HideSeekMode
extends ModeBase
## HIDE AND SEEK: seekers wait on the center pad while everyone else hides.
## Seekers are released after the countdown. Found hiders become seekers.
## Seekers are only told where a hider is when they can actually see them
## (server-side interest management, so a modified client can't wall-hack).

const HIDE_TIME := 25.0
const SEEK_TIME := 120.0
const VISIBLE_NEAR := 9.0
const VISIBLE_FAR := 70.0
enum Phase { HIDE, SEEK }

var phase := Phase.HIDE
var timer := HIDE_TIME
var _hide_spot: Dictionary = {}      # Bot -> Vector3
var _visited: Dictionary = {}        # spot index -> true
var _seeker_goal: Dictionary = {}    # Bot -> spot index
var _seen_until: Dictionary = {}     # "viewer:subject" -> msec


func _init() -> void:
	mode_name = "Hide and Seek"


func start() -> void:
	for a in agents:
		a.set_role(Agent.Role.RUNNER)
	var pool := agents.duplicate()
	pool.shuffle()
	var seeker_count := maxi(1, agents.size() / 4)
	for i in seeker_count:
		(pool[i] as Agent).set_role(Agent.Role.TAGGER)

	var spots := arena.hide_spots.duplicate()
	spots.shuffle()
	var spot_i := 0
	for a in agents:
		if a.role == Agent.Role.TAGGER:
			a.frozen = true
			var offset := arena.center + Vector3(rng.randf_range(-1.5, 1.5), 0, rng.randf_range(-1.5, 1.5))
			if a is NetPlayerAgent:
				(a as NetPlayerAgent).teleport(offset)
			else:
				(a as Bot).teleport(offset + Vector3(0, 1.0, 0))
		elif a is Bot:
			var s: Vector3 = spots[spot_i % spots.size()]
			spot_i += 1
			_hide_spot[a] = s
			(a as Bot).set_goal(s)

	for h in humans:
		if h.role == Agent.Role.TAGGER:
			h.announce("YOU ARE A SEEKER\nWait for the countdown...", 4.0)
		else:
			h.announce("HIDE!\nSeekers are released in %d s" % int(HIDE_TIME), 4.0)


func is_visible_to(viewer: Agent, subject: Agent) -> bool:
	if viewer.role != Agent.Role.TAGGER or subject.role != Agent.Role.RUNNER:
		return true
	var a := viewer.get_focus_position()
	var b := subject.get_focus_position()
	var d := a.distance_to(b)
	if d > VISIBLE_FAR:
		return false
	var key := "%d:%d" % [viewer.net_id, subject.net_id]
	var now := Time.get_ticks_msec()
	if d < VISIBLE_NEAR or can_see(a, b):
		_seen_until[key] = now + 800    # short grace so players don't pop in and out
		return true
	return _seen_until.get(key, 0) > now


func _update(delta: float) -> void:
	timer -= delta
	match phase:
		Phase.HIDE:
			for h in humans:
				h.set_hud_text("HIDE & SEEK\nYou: %s\nSeekers go in %d" % [_role_name(h), ceili(timer)])
			if timer <= 0.0:
				phase = Phase.SEEK
				timer = SEEK_TIME
				tagging_enabled = true
				for a in agents:
					if a.role == Agent.Role.TAGGER:
						a.frozen = false
				for h in humans:
					h.announce("GO FIND THEM!" if h.role == Agent.Role.TAGGER else "SEEKERS RELEASED!", 2.5)
		Phase.SEEK:
			var hiders := count_role(Agent.Role.RUNNER)
			for h in humans:
				h.set_hud_text("HIDE & SEEK\nYou: %s\nTime  %d\nHiders left  %d" % [_role_name(h), ceili(timer), hiders])
			if hiders == 0:
				end_round("Everyone was found!", "Seekers win.")
			elif timer <= 0.0:
				end_round("Time's up!", "You hid successfully!", "Hiders win.")


func _role_name(h: Agent) -> String:
	return "SEEKER" if h.role == Agent.Role.TAGGER else "HIDER"


func _on_tag(_tagger: Agent, victim: Agent) -> void:
	victim.set_role(Agent.Role.TAGGER)
	if victim is NetPlayerAgent:
		(victim as NetPlayerAgent).announce("FOUND!\nYou're a seeker now.", 2.5)


func _on_agent_removed(_a: Agent) -> void:
	if count_role(Agent.Role.TAGGER) == 0:
		var r := random_agent_with_role(Agent.Role.RUNNER)
		if r:
			r.set_role(Agent.Role.TAGGER)
			r.frozen = phase == Phase.HIDE


func _think_bot(b: Bot) -> void:
	if b.role == Agent.Role.RUNNER:
		_think_hider(b)
	else:
		_think_seeker(b)


func _think_hider(b: Bot) -> void:
	b.speed_mult = 1.0
	if phase == Phase.SEEK:
		var seeker := nearest(b.global_position, Agent.Role.TAGGER, b)
		if seeker:
			var sp := seeker.get_focus_position()
			if b.global_position.distance_to(sp) < 8.0 and can_see(b.global_position, sp):
				var far: Array[Vector3] = []
				for s in arena.hide_spots:
					if s.distance_to(sp) > 14.0:
						far.append(s)
				if not far.is_empty() and (not _hide_spot.has(b) or _hide_spot[b].distance_to(sp) < 14.0 or b.move_mode == Bot.Move.STOP):
					_hide_spot[b] = far[rng.randi() % far.size()]
					b.speed_mult = 1.05
	var spot: Vector3 = _hide_spot.get(b, b.global_position)
	if b.at_target(1.0) and phase == Phase.SEEK:
		b.stop()
	else:
		b.seek(spot)


func _think_seeker(b: Bot) -> void:
	if phase == Phase.HIDE:
		b.stop()
		return
	b.speed_mult = 1.05
	var prey := nearest(b.global_position, Agent.Role.RUNNER, b)
	if prey:
		var pp := prey.get_focus_position()
		if b.global_position.distance_to(pp) < 35.0 and can_see(b.global_position, pp):
			b.seek(pp)
			return
	var spots := arena.hide_spots
	if spots.is_empty():
		wander(b)
		return
	var idx: int = _seeker_goal.get(b, -1)
	if idx >= 0 and not b.at_target(2.5) and b.goal_age < 12.0:
		b.seek(spots[idx])
		return
	if idx >= 0:
		_visited[idx] = true
	var best := -1
	var best_d := INF
	for i in spots.size():
		if _visited.has(i):
			continue
		var d := b.global_position.distance_to(spots[i])
		if d < best_d:
			best_d = d
			best = i
	if best == -1:
		_visited.clear()
		best = rng.randi() % spots.size()
	_seeker_goal[b] = best
	b.set_goal(spots[best])
