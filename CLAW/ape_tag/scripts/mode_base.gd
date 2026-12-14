class_name ModeBase
extends Node
## Server-side round logic shared by all modes: spawning bots, tag detection,
## per-player messages, round end. Humans are NetPlayerAgents (validated
## positions only); clients never decide who got tagged.

signal finished

var server: GameServer
var arena: Arena
var humans: Array[NetPlayerAgent] = []
var bots: Array[Bot] = []
var agents: Array[Agent] = []
var rng := RandomNumberGenerator.new()
var tagging_enabled := false
var ended := false
var mode_name := ""

var _think_accum := 0.0
const THINK_INTERVAL := 0.25


# ---- override these ----
func target_agents() -> int:
	return Config.TARGET_AGENTS

func start() -> void:
	pass

func _update(_delta: float) -> void:
	pass

func _think_bot(_bot: Bot) -> void:
	pass

func _on_tag(_tagger: Agent, victim: Agent) -> void:
	victim.set_role(Agent.Role.TAGGER)

## Called after an agent left mid-round (so modes can fix up roles).
func _on_agent_removed(_a: Agent) -> void:
	pass

## Interest management: can `viewer` be told where `subject` is? (anti wall-hack)
func is_visible_to(_viewer: Agent, _subject: Agent) -> bool:
	return true
# ------------------------


func setup(p_server: GameServer, p_arena: Arena, p_humans: Array[NetPlayerAgent]) -> void:
	rng.randomize()
	server = p_server
	arena = p_arena
	for h in p_humans:
		humans.append(h)
		agents.append(h)
		h.in_round = true
		h.region = NetPlayerAgent.Region.ARENA
		h.frozen = false
		h.set_role(Agent.Role.RUNNER)
		h.reset_modifiers()
	var bot_total := maxi(0, target_agents() - humans.size())
	for i in bot_total:
		var b := Bot.new()
		b.net_id = server.alloc_net_id()
		b.display_name = "Bot"
		b.hue = rng.randf()
		b.speed = rng.randf_range(4.4, 5.6)
		b.arena_center = arena.center
		b.arena_half = Arena.HALF
		add_child(b)
		b.global_position = arena.get_spawn_point(humans.size() + i) + Vector3(0, 1.0, 0)
		bots.append(b)
		agents.append(b)
	for i in humans.size():
		humans[i].teleport(arena.get_spawn_point(i))


func _exit_tree() -> void:
	for h in humans:
		if is_instance_valid(h) and h.connected:
			h.reset_modifiers()
			h.frozen = false
			h.set_role(Agent.Role.RUNNER)
			h.announce("", 0.01)


func _physics_process(delta: float) -> void:
	if ended:
		return
	_update(delta)
	if tagging_enabled:
		_check_tags()
	_think_accum += delta
	if _think_accum >= THINK_INTERVAL:
		_think_accum = 0.0
		for b in bots:
			_think_bot(b)
	_check_void()


## Called when a human leaves (disconnect or "back to lobby").
func remove_human(h: NetPlayerAgent) -> void:
	humans.erase(h)
	agents.erase(h)
	h.in_round = false
	h.region = NetPlayerAgent.Region.LOBBY
	h.frozen = false
	h.set_role(Agent.Role.RUNNER)
	h.reset_modifiers()
	h.announce("", 0.01)
	if ended:
		return
	if humans.is_empty():
		abort()
	else:
		_on_agent_removed(h)


func abort() -> void:
	if ended:
		return
	ended = true
	finished.emit.call_deferred()


func _check_void() -> void:
	for a in agents:
		if a.global_position.y < -15.0:
			var spawn := arena.get_spawn_point(rng.randi() % 12)
			if a is NetPlayerAgent:
				(a as NetPlayerAgent).teleport(spawn)
			else:
				(a as Bot).teleport(spawn + Vector3(0, 1.0, 0))


func _check_tags() -> void:
	var pairs: Array = []
	for t in agents:
		if t.role != Agent.Role.TAGGER or t.frozen:
			continue
		for r in agents:
			if r.role != Agent.Role.RUNNER:
				continue
			if _in_reach(t, r):
				pairs.append([t, r])
	var done: Array = []
	for pair in pairs:
		var victim: Agent = pair[1]
		if victim in done:
			continue
		done.append(victim)
		_on_tag(pair[0], victim)
		if victim is NetPlayerAgent:
			(victim as NetPlayerAgent).haptic(1.0, 0.4)
		if pair[0] is NetPlayerAgent:
			(pair[0] as NetPlayerAgent).haptic(0.8, 0.2)


func _in_reach(t: Agent, r: Agent) -> bool:
	for p in t.get_tag_points():
		for q in r.get_hit_points():
			if p.distance_to(q) < t.tag_reach:
				return true
	return false


# ---- helpers for subclasses ----

func hud_all(text: String) -> void:
	for h in humans:
		h.set_hud_text(text)


func announce_all(text: String, secs: float = 3.0) -> void:
	for h in humans:
		h.announce(text, secs)


func count_role(role: Agent.Role) -> int:
	var n := 0
	for a in agents:
		if a.role == role:
			n += 1
	return n


func random_agent_with_role(role: Agent.Role) -> Agent:
	var pool: Array[Agent] = []
	for a in agents:
		if a.role == role:
			pool.append(a)
	if pool.is_empty():
		return null
	return pool[rng.randi() % pool.size()]


func nearest(from: Vector3, role: Agent.Role, exclude: Agent = null) -> Agent:
	var best: Agent = null
	var best_d := INF
	for a in agents:
		if a == exclude or a.role != role:
			continue
		var d := from.distance_to(a.get_focus_position())
		if d < best_d:
			best_d = d
			best = a
	return best


func can_see(a: Vector3, b: Vector3) -> bool:
	var q := PhysicsRayQueryParameters3D.create(a, b, 1)
	return arena.get_world_3d().direct_space_state.intersect_ray(q).is_empty()


func wander(b: Bot) -> void:
	if b.move_mode != Bot.Move.SEEK or b.at_target(2.0) or b.goal_age > 7.0:
		b.set_goal(arena.random_point(rng))


## Ends the round. Each human gets the subtitle matching their current role.
func end_round(title: String, sub_runner: String, sub_tagger: String = "", sub_out: String = "") -> void:
	if ended:
		return
	ended = true
	tagging_enabled = false
	if sub_tagger == "":
		sub_tagger = sub_runner
	if sub_out == "":
		sub_out = sub_runner
	for h in humans:
		var sub := sub_runner
		if h.role == Agent.Role.TAGGER:
			sub = sub_tagger
		elif h.role == Agent.Role.OUT:
			sub = sub_out
		h.announce("%s\n%s" % [title, sub], 6.5)
		h.set_hud_text("ROUND OVER\n%s" % title)
	for b in bots:
		b.stop()
	var t := Timer.new()
	t.one_shot = true
	t.wait_time = 7.0
	t.timeout.connect(func(): finished.emit())
	add_child(t)
	t.start()
