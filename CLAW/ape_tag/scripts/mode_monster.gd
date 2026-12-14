class_name MonsterMode
extends ModeBase
## BE THE MONSTER: one player is the huge, fast, red monster and hunts everyone
## else. Survivors get a head start while the monster "wakes up".

const HEAD_START := 10.0
const ROUND_TIME := 100.0
enum Phase { HEAD_START, HUNT }

var phase := Phase.HEAD_START
var timer := HEAD_START
var monster: NetPlayerAgent
var _hide_target: Dictionary = {}


func _init() -> void:
	mode_name = "Be The Monster"


func target_agents() -> int:
	return Config.TARGET_AGENTS - 1   # the monster plays "extra" strong, so one fewer survivor


func start() -> void:
	monster = humans[rng.randi() % humans.size()]
	for a in agents:
		a.set_role(Agent.Role.RUNNER)
	monster.set_role(Agent.Role.TAGGER)
	monster.apply_modifiers(1.35, 9.0, 1.2, 1.8)
	monster.frozen = true
	var spots := arena.hide_spots.duplicate()
	spots.shuffle()
	for i in bots.size():
		var spot: Vector3 = spots[i % spots.size()]
		_hide_target[bots[i]] = spot
		bots[i].set_goal(spot)
	for h in humans:
		if h == monster:
			h.announce("YOU ARE THE MONSTER\nSurvivors are scattering...", 4.0)
		else:
			h.announce("%s is THE MONSTER!\nRUN AND HIDE!" % monster.player_name, 4.0)


func _update(delta: float) -> void:
	timer -= delta
	match phase:
		Phase.HEAD_START:
			for h in humans:
				h.set_hud_text(("MONSTER\nAwake in %d" if h == monster else "SURVIVE\nMonster wakes in %d") % ceili(timer))
			if timer <= 0.0:
				phase = Phase.HUNT
				timer = ROUND_TIME
				monster.frozen = false
				tagging_enabled = true
				monster.announce("HUNT THEM DOWN!", 2.5)
				for h in humans:
					if h != monster:
						h.announce("THE MONSTER IS LOOSE!", 2.5)
		Phase.HUNT:
			var left := count_role(Agent.Role.RUNNER)
			hud_all("MONSTER\nTime  %d\nSurvivors left  %d" % [ceili(timer), left])
			if left == 0:
				end_round("All survivors caught!", "The monster got you.", "You win!")
			elif timer <= 0.0:
				end_round("Time's up!", "You escaped!", "%d survivors escaped." % left, "You were caught.")


func _on_tag(_tagger: Agent, victim: Agent) -> void:
	victim.set_role(Agent.Role.OUT)
	if victim is NetPlayerAgent:
		(victim as NetPlayerAgent).announce("CAUGHT!", 2.5)


func _on_agent_removed(a: Agent) -> void:
	if a == monster:
		end_round("The monster left!", "Survivors win.")


func _think_bot(b: Bot) -> void:
	if b.role != Agent.Role.RUNNER:
		return
	var head := monster.get_focus_position()
	var d := b.global_position.distance_to(head)
	if phase == Phase.HUNT and d < 18.0:
		b.flee_from(head)
	elif phase == Phase.HEAD_START:
		b.seek(_hide_target.get(b, b.global_position))
	else:
		wander(b)
