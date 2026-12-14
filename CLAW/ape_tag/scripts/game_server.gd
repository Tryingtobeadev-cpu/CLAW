class_name GameServer
extends Node
## Dedicated server. Owns the lobby, voting, rounds, bots and tag decisions.
## Run with:  godot --headless --xr-mode off --path . -- --server [--port=7777]

const VOTE_COUNTDOWN := 15.0
const ALL_VOTED_COUNTDOWN := 5.0
const KICK_SUSPICION := 10.0
const HELLO_TIMEOUT_MS := 8000
const MAX_MSGS_PER_SEC := 150
const MAX_STATE_PER_SEC := 90
const MAX_CONNS_PER_IP := 3
const BAN_SECONDS := 600
const PORTAL_RADIUS := 1.4
const BANS_FILE := "user://bans.cfg"

var net: Net
var lobby: Lobby
var arena: Arena
var players: Dictionary = {}       # peer_id -> NetPlayerAgent
var pending_conn: Dictionary = {}  # peer_id -> connect time (msec), until "hello"
var peer_ips: Dictionary = {}      # peer_id -> ip string
var votes: Dictionary = {}         # peer_id -> Util.Mode
var mode: ModeBase = null
var countdown := -1.0
## false = observe only: log violations but never rubber-band or kick (for tuning).
var enforce := true
var bans: Dictionary = {}          # ip -> unix expiry

var _kicked: Dictionary = {}       # peer_id -> true once we've dropped them
var _next_id := 1
var _roster_dirty := true
var _msg_count: Dictionary = {}
var _msg_timer := 0.0
var _hud_timer := 0.0
var _rng := RandomNumberGenerator.new()


func start(p_net: Net, p_lobby: Lobby, p_arena: Arena, port: int) -> bool:
	net = p_net
	lobby = p_lobby
	arena = p_arena
	_rng.randomize()
	_load_bans()
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(port, 32)
	if err != OK:
		push_error("Could not start server on UDP port %d (error %d). Is it already in use?" % [port, err])
		return false
	multiplayer.multiplayer_peer = peer
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	print("[server] Ape Tag server (protocol %s) listening on UDP %d" % [Config.PROTOCOL, port])
	return true


func alloc_net_id() -> int:
	_next_id += 1
	return _next_id


# ------------------------------------------------------------ connections

func _peer_ip(id: int) -> String:
	var peer := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if peer:
		var pp := peer.get_peer(id)
		if pp:
			return pp.get_remote_address()
	return ""


func _is_loopback(ip: String) -> bool:
	return ip == "127.0.0.1" or ip == "::1" or ip.begins_with("::ffff:127.")


func _kick(id: int, reason: String) -> void:
	if _kicked.has(id):
		return
	_kicked[id] = true
	print("[server] disconnecting peer %d: %s" % [id, reason])
	if players.has(id):
		players[id].connected = false     # stop sending RPCs to a peer that's on its way out
	var peer := multiplayer.multiplayer_peer
	if peer:
		peer.disconnect_peer(id)


func _on_peer_connected(id: int) -> void:
	var ip := _peer_ip(id)
	peer_ips[id] = ip
	if _is_banned(ip):
		_kick(id, "banned ip " + ip)
		return
	if not _is_loopback(ip):
		var same := 0
		for other in peer_ips:
			if other != id and peer_ips[other] == ip:
				same += 1
		if same >= MAX_CONNS_PER_IP:
			_kick(id, "too many connections from " + ip)
			return
	pending_conn[id] = Time.get_ticks_msec()


func _on_peer_disconnected(id: int) -> void:
	_kicked.erase(id)
	pending_conn.erase(id)
	peer_ips.erase(id)
	_msg_count.erase(id)
	votes.erase(id)
	if players.has(id):
		var p: NetPlayerAgent = players[id]
		players.erase(id)
		p.connected = false
		if mode and p.in_round:
			mode.remove_human(p)
		print("[server] %s left (%d players)" % [p.player_name, players.size()])
		p.queue_free()
		_roster_dirty = true


func _is_banned(ip: String) -> bool:
	if ip == "" or not bans.has(ip):
		return false
	if float(bans[ip]) < Time.get_unix_time_from_system():
		bans.erase(ip)
		return false
	return true


func _ban(ip: String) -> void:
	if ip == "" or _is_loopback(ip):
		return
	bans[ip] = Time.get_unix_time_from_system() + BAN_SECONDS
	var cfg := ConfigFile.new()
	for k in bans:
		cfg.set_value("bans", str(k).replace(".", "_").replace(":", "-"), [k, bans[k]])
	cfg.save(BANS_FILE)


func _load_bans() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(BANS_FILE) != OK:
		return
	for key in cfg.get_section_keys("bans"):
		var v: Array = cfg.get_value("bans", key)
		if v.size() == 2 and float(v[1]) > Time.get_unix_time_from_system():
			bans[str(v[0])] = float(v[1])


func _kick_cheater(p: NetPlayerAgent, why: String) -> void:
	if _kicked.has(p.peer_id):
		return
	print("[AC] KICK %s (#%d): %s" % [p.player_name, p.net_id, why])
	_ban(peer_ips.get(p.peer_id, ""))
	if p.connected:
		net.s_welcome.rpc_id(p.peer_id, false, 0, 0.0, "Disconnected by anti-cheat.")
	_kick(p.peer_id, "anti-cheat")


## Cheap flood protection on everything a client can send.
func _count_msg(id: int) -> bool:
	if _kicked.has(id):
		return false
	_msg_count[id] = _msg_count.get(id, 0) + 1
	if _msg_count[id] > MAX_MSGS_PER_SEC:
		if players.has(id):
			_kick_cheater(players[id], "message flood")
		else:
			_kick(id, "message flood")
		return false
	return true


# ------------------------------------------------------------ client -> server

func _sanitize_name(raw: String) -> String:
	var out := ""
	for c in raw.strip_edges():
		if (c >= "a" and c <= "z") or (c >= "A" and c <= "Z") or (c >= "0" and c <= "9") or c == "_" or c == "-" or c == " ":
			out += c
	out = out.substr(0, 14).strip_edges()
	if out == "":
		out = "Ape%d" % (_rng.randi() % 9000 + 1000)
	var base := out
	var n := 2
	var taken := true
	while taken:
		taken = false
		for p in players.values():
			if p.player_name == out:
				taken = true
				out = "%s%d" % [base, n]
				n += 1
				break
	return out


func on_hello(id: int, version: String, raw_name: String) -> void:
	if not _count_msg(id) or players.has(id) or not pending_conn.has(id):
		return
	if version != Config.PROTOCOL:
		net.s_welcome.rpc_id(id, false, 0, 0.0, "Version mismatch. Server is %s - update the game." % Config.PROTOCOL)
		_kick(id, "protocol mismatch (%s)" % version)
		return
	if players.size() >= Config.MAX_PLAYERS:
		net.s_welcome.rpc_id(id, false, 0, 0.0, "Server is full.")
		_kick(id, "server full")
		return
	var p := NetPlayerAgent.new()
	p.net = net
	p.peer_id = id
	p.net_id = alloc_net_id()
	p.player_name = _sanitize_name(raw_name)
	p.display_name = p.player_name
	p.hue = _rng.randf()
	p.join_ip = peer_ips.get(id, "")
	add_child(p)
	players[id] = p
	pending_conn.erase(id)
	net.s_welcome.rpc_id(id, true, p.net_id, p.hue, "")
	p.teleport(lobby.spawn_point + Vector3(_rng.randf_range(-2, 2), 0, _rng.randf_range(-1, 1)))
	_roster_dirty = true
	print("[server] %s joined (%d players)" % [p.player_name, players.size()])


func on_state(id: int, data: PackedFloat32Array) -> void:
	if not _count_msg(id):
		return
	var p: NetPlayerAgent = players.get(id)
	if p == null:
		return
	p.state_msgs += 1
	if p.state_msgs > MAX_STATE_PER_SEC:
		return    # silently drop excess; _tick_counters adds suspicion
	p.pending = data      # only the newest packet is validated each tick
	p.has_pending = true


func on_leave_round(id: int) -> void:
	if not _count_msg(id):
		return
	var p: NetPlayerAgent = players.get(id)
	if p == null or not p.in_round or mode == null:
		return
	mode.remove_human(p)
	p.teleport(lobby.spawn_point)


# ------------------------------------------------------------ main loop

func _physics_process(delta: float) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	var space := lobby.get_world_3d().direct_space_state

	# one-second counters
	_msg_timer += delta
	if _msg_timer >= 1.0:
		_msg_timer = 0.0
		_msg_count.clear()
		for p in players.values():
			if p.state_msgs > MAX_STATE_PER_SEC:
				AntiCheat.add(p, 3.0, "state packet flood (%d/s)" % p.state_msgs)
			p.state_msgs = 0

	# peers that never said hello
	for id in pending_conn.keys():
		if Time.get_ticks_msec() - int(pending_conn[id]) > HELLO_TIMEOUT_MS:
			_kick(id, "no hello")
			pending_conn.erase(id)

	for p in players.values():
		_process_player(p, now, delta, space)

	_lobby_tick(delta)
	if _roster_dirty:
		_send_roster()
	_send_snapshots()


func _process_player(p: NetPlayerAgent, now: float, delta: float, space: PhysicsDirectSpaceState3D) -> void:
	if not p.connected:
		return
	p.suspicion = maxf(0.0, p.suspicion - 0.6 * delta)
	if p.has_pending:
		p.has_pending = false
		var res := AntiCheat.validate(p, p.pending, now, space)
		if res == AntiCheat.Result.REJECT:
			if enforce:
				p.teleport(p.last_good)   # rubber-band
			else:
				AntiCheat.commit_raw(p, p.pending)
	# Clients that ignore teleports keep sending stale packets.
	if p.stale == 90:
		p.teleport(p.last_good)
	elif p.stale > 300:
		AntiCheat.add(p, 10.0, "ignoring server teleports")
		p.stale = 0

	# Frozen players (countdowns, knocked out) may not leave their spot.
	if p.frozen:
		if not p.was_frozen:
			p.was_frozen = true
			p.frozen_anchor = p.head
			p.frozen_ground = p.last_good
		elif p.has_baseline and p.head.distance_to(p.frozen_anchor) > 1.5:
			AntiCheat.add(p, 0.5, "moved while frozen")
			p.teleport(p.frozen_ground)
			p.was_frozen = false   # re-anchor after the teleport
	else:
		p.was_frozen = false

	if p.region == NetPlayerAgent.Region.LOBBY and p.head.y < -15.0:
		p.teleport(lobby.spawn_point)

	if p.suspicion >= KICK_SUSPICION:
		if not enforce:
			p.suspicion = 0.0
			print("[AC] (log-only mode) %s would have been kicked" % p.player_name)
			return
		_kick_cheater(p, "suspicion %.1f" % p.suspicion)


# ------------------------------------------------------------ lobby / rounds

func _lobby_humans() -> Array[NetPlayerAgent]:
	var out: Array[NetPlayerAgent] = []
	for p in players.values():
		if not p.in_round:
			out.append(p)
	return out


func _lobby_tick(delta: float) -> void:
	var waiting := _lobby_humans()
	# Walking into a portal = voting for that mode.
	for p in waiting:
		if not p.has_baseline:
			continue
		for portal in lobby.portals:
			var pos: Vector3 = portal["pos"]
			var flat := Vector2(p.head.x - pos.x, p.head.z - pos.z).length()
			if flat < PORTAL_RADIUS and p.head.y < pos.y + 2.5:
				if votes.get(p.peer_id, -1) != portal["mode"]:
					votes[p.peer_id] = portal["mode"]
					p.announce("Voted: %s" % _mode_label(portal["mode"]), 1.5)

	if mode == null:
		var live_votes := 0
		for p in waiting:
			if votes.has(p.peer_id):
				live_votes += 1
		if live_votes > 0:
			if countdown < 0.0:
				countdown = VOTE_COUNTDOWN
			if live_votes == waiting.size():
				countdown = minf(countdown, ALL_VOTED_COUNTDOWN)
			countdown -= delta
			if countdown <= 0.0:
				_start_round(waiting)
				waiting = _lobby_humans()
		else:
			countdown = -1.0

	_hud_timer += delta
	if _hud_timer >= 0.25:
		_hud_timer = 0.0
		_update_lobby_hud(waiting)


func _mode_label(m: int) -> String:
	match m:
		Util.Mode.REGULAR: return "Regular"
		Util.Mode.MONSTER: return "Be The Monster"
		_: return "Hide and Seek"


func _update_lobby_hud(waiting: Array[NetPlayerAgent]) -> void:
	var counts := [0, 0, 0]
	for id in votes:
		counts[votes[id]] += 1
	for p in waiting:
		var text := ""
		if mode != null:
			text = "LOBBY  (%d online)\nRound in progress:\n%s\nNext round after it ends" % [players.size(), mode.mode_name]
		elif countdown >= 0.0:
			text = "LOBBY  (%d online)\nVotes  R:%d  M:%d  H:%d\nStarting in %d" % [players.size(), counts[0], counts[1], counts[2], ceili(countdown)]
		else:
			text = "LOBBY  (%d online)\nWalk into a portal\nto vote for a game" % players.size()
		p.set_hud_text(text)


func _start_round(participants: Array[NetPlayerAgent]) -> void:
	var counts := [0, 0, 0]
	for id in votes:
		counts[votes[id]] += 1
	var best := 0
	for c in counts:
		best = maxi(best, c)
	var top: Array[int] = []
	for i in 3:
		if counts[i] == best:
			top.append(i)
	var chosen: int = top[_rng.randi() % top.size()]
	votes.clear()
	countdown = -1.0
	if participants.is_empty():
		return
	match chosen:
		Util.Mode.REGULAR: mode = RegularMode.new()
		Util.Mode.MONSTER: mode = MonsterMode.new()
		_: mode = HideSeekMode.new()
	add_child(mode)
	mode.setup(self, arena, participants)
	mode.finished.connect(_on_round_finished, CONNECT_ONE_SHOT)
	mode.start()
	_roster_dirty = true
	print("[server] round started: %s with %d humans + %d bots" % [mode.mode_name, mode.humans.size(), mode.bots.size()])


func _on_round_finished() -> void:
	if mode == null:
		return
	print("[server] round finished: %s" % mode.mode_name)
	for h in mode.humans:
		if is_instance_valid(h) and h.connected:
			h.in_round = false
			h.region = NetPlayerAgent.Region.LOBBY
			h.teleport(lobby.spawn_point + Vector3(_rng.randf_range(-2, 2), 0, _rng.randf_range(-1, 1)))
	mode.queue_free()
	mode = null
	votes.clear()
	countdown = -1.0
	_roster_dirty = true


# ------------------------------------------------------------ outgoing state

func _send_roster() -> void:
	_roster_dirty = false
	var entries: Array = []
	for p in players.values():
		entries.append({"id": p.net_id, "kind": 0, "name": p.player_name, "hue": p.hue})
	if mode:
		for b in mode.bots:
			entries.append({"id": b.net_id, "kind": 1, "name": b.display_name, "hue": b.hue})
	for p in players.values():
		if p.connected:
			net.s_roster.rpc_id(p.peer_id, entries)


func _record(id: int, role: int, flags: int, head: Vector3, q: Quaternion, hl: Vector3, hr: Vector3) -> PackedFloat32Array:
	return PackedFloat32Array([id, role, flags, head.x, head.y, head.z, q.x, q.y, q.z, q.w, hl.x, hl.y, hl.z, hr.x, hr.y, hr.z])


func _send_snapshots() -> void:
	if players.is_empty():
		return
	var subjects: Array[Agent] = []
	for p in players.values():
		subjects.append(p)
	if mode:
		for b in mode.bots:
			subjects.append(b)
	var records: Dictionary = {}
	for a in subjects:
		var flags := 1 if a.frozen else 0
		if a is NetPlayerAgent:
			var p := a as NetPlayerAgent
			records[a] = _record(p.net_id, p.role, flags, p.head, p.head_quat, p.hand_l, p.hand_r)
		else:
			var b := a as Bot
			records[a] = _record(b.net_id, b.role, flags, b.global_position, Quaternion(Vector3.UP, b.facing_yaw), Vector3.ZERO, Vector3.ZERO)
	for viewer in players.values():
		if not viewer.connected:
			continue
		var out := PackedFloat32Array()
		for a in subjects:
			if a != viewer:
				if a is NetPlayerAgent:
					if (a as NetPlayerAgent).region != viewer.region:
						continue
				elif viewer.region != NetPlayerAgent.Region.ARENA:
					continue
				if mode and viewer.in_round and not mode.is_visible_to(viewer, a):
					continue
			out.append_array(records[a])
		net.s_snapshot.rpc_id(viewer.peer_id, out)
