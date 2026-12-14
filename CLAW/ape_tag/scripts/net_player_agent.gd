class_name NetPlayerAgent
extends Agent
## SERVER-SIDE representation of a connected human. Holds the last position
## that passed anti-cheat validation; game modes only ever trust this.

enum Region { LOBBY, ARENA }

var net: Net
var peer_id := 0
var player_name := "Ape"
var connected := true
var region: Region = Region.LOBBY
var in_round := false
var epoch := 0

# Validated state.
var head := Vector3.ZERO
var head_quat := Quaternion.IDENTITY
var hand_l := Vector3.ZERO
var hand_r := Vector3.ZERO

# Anti-cheat bookkeeping.
var pending := PackedFloat32Array()
var has_pending := false
var has_baseline := false
var expected_pos := Vector3.ZERO
var last_good := Vector3.ZERO
var last_accept := 0.0
var move_budget := 10.0
var suspicion := 0.0
var stale := 0
var inside_time := 0.0
var air_time := 0.0
var air_y0 := 0.0
var air_vy0 := 0.0
var vy_est := 0.0
var vy_peak := 0.0
var pos_hist: Array = []
var state_msgs := 0
var frozen_anchor := Vector3.ZERO
var frozen_ground := Vector3.ZERO
var was_frozen := false
var join_ip := ""

var _last_hud := ""


func _ready() -> void:
	collision_layer = 0
	collision_mask = 0


func _on_role_changed() -> void:
	if role == Role.OUT:
		frozen = true


# ---- commands sent to the client ----

## Moves the player (server authority). Bumps the epoch so stale client packets are ignored.
func teleport(pos: Vector3) -> void:
	epoch += 1
	expected_pos = pos
	last_good = pos
	head = pos + Vector3(0, 0.5, 0)
	hand_l = head
	hand_r = head
	global_position = head
	has_baseline = false
	has_pending = false
	pos_hist.clear()
	move_budget = AntiCheat.BUDGET_CAP
	stale = 0
	inside_time = 0.0
	air_time = 0.0
	air_y0 = head.y
	air_vy0 = 0.0
	vy_est = 0.0
	vy_peak = 0.0
	if connected:
		net.s_teleport.rpc_id(peer_id, pos, epoch)


func announce(text: String, seconds: float = 3.0) -> void:
	if connected:
		net.s_announce.rpc_id(peer_id, text, seconds)


func set_hud_text(text: String) -> void:
	if text == _last_hud:
		return
	_last_hud = text
	if connected:
		net.s_hud.rpc_id(peer_id, text)


func haptic(strength: float = 0.5, duration: float = 0.1) -> void:
	if connected:
		net.s_haptic.rpc_id(peer_id, strength, duration)


func apply_modifiers(p_launch_mult: float, p_max_launch: float, p_reach: float, p_hand_scale: float) -> void:
	tag_reach = p_reach
	if connected:
		net.s_modifiers.rpc_id(peer_id, p_launch_mult, p_max_launch, p_hand_scale)


func reset_modifiers() -> void:
	apply_modifiers(1.1, 7.0, 0.6, 1.0)


# ---- Agent API (all based on VALIDATED positions) ----

func get_tag_points() -> Array[Vector3]:
	return [hand_l, hand_r, head]


func get_hit_points() -> Array[Vector3]:
	return [head, head + Vector3.DOWN * 0.3, hand_l, hand_r]


func get_focus_position() -> Vector3:
	return head
