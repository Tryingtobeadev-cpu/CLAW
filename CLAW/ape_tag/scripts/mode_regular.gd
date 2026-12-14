class_name RegularMode
extends ModeBase
## Classic infection tag. One gorilla is IT (red). Anyone IT tags becomes IT.
## Survive until the timer runs out.

const INTRO_TIME := 8.0
const ROUND_TIME := 120.0
enum Phase { INTRO, PLAY }

var phase := Phase.INTRO
var timer := INTRO_TIME


func _init() -> void:
	mode_name = "Regular"


func start() -> void:
	for a in agents:
		a.set_role(Agent.Role.RUNNER)
	announce_all("REGULAR\nOne gorilla gets infected.\nDon't get tagged!", 4.0)


func _update(delta: float) -> void:
	timer -= delta
	match phase:
		Phase.INTRO:
			hud_all("REGULAR\nIT picked in %d" % ceili(timer))
			if timer <= 0.0:
				var it: Agent = agents[rng.randi() % agents.size()]
				it.set_role(Agent.Role.TAGGER)
				phase = Phase.PLAY
				timer = ROUND_TIME
				tagging_enabled = true
				for h in humans:
					h.announce("YOU ARE IT!\nTag everyone!" if h == it else "RUN!", 3.0)
		Phase.PLAY:
			var survivors := count_role(Agent.Role.RUNNER)
			hud_all("REGULAR\nTime  %d\nSurvivors  %d / %d" % [ceili(timer), survivors, agents.size()])
			if survivors == 0:
				end_round("Everyone was infected!", "Infected win.")
			elif timer <= 0.0:
				end_round("Time's up!", "You survived!", "You got infected.")


func _on_tag(_tagger: Agent, victim: Agent) -> void:
	victim.set_role(Agent.Role.TAGGER)
	if victim is NetPlayerAgent:
		(victim as NetPlayerAgent).announce("INFECTED!", 2.0)


func _on_agent_removed(_a: Agent) -> void:
	# The only infected player left? Pick a new one.
	if phase == Phase.PLAY and count_role(Agent.Role.TAGGER) == 0:
		var r := random_agent_with_role(Agent.Role.RUNNER)
		if r:
			r.set_role(Agent.Role.TAGGER)


func _think_bot(b: Bot) -> void:
	if b.role == Agent.Role.TAGGER:
		b.speed_mult = 1.12
		var prey := nearest(b.global_position, Agent.Role.RUNNER, b)
		if prey:
			b.seek(prey.get_focus_position())
		else:
			b.stop()
		return
	b.speed_mult = 1.0
	var threat := nearest(b.global_position, Agent.Role.TAGGER, b)
	if phase == Phase.PLAY and threat and b.global_position.distance_to(threat.get_focus_position()) < 16.0:
		b.flee_from(threat.get_focus_position())
	else:
		wander(b)
