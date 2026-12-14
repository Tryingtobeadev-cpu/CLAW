class_name GameClient
extends Node
## Client networking. Movement is simulated locally by VRPlayer (so it feels
## right in VR) and streamed to the server ~30x/s. Everything else - roles,
## tags, timers, other players - is whatever the server says.

const SEND_INTERVAL := 1.0 / 30.0
const RETRY_SECONDS := 4.0

var net: Net
var player: VRPlayer
var lobby: Lobby
var puppets_root: Node3D
var puppets: Dictionary = {}     # net_id -> Puppet
var roster: Dictionary = {}      # net_id -> entry
var my_id := -1
var epoch := 0
var welcomed := false

var _send_accum := 0.0
var _retry := 0.0
var _connecting := false
var _server := {}


func setup(p_net: Net, p_player: VRPlayer, p_lobby: Lobby) -> void:
	net = p_net
	player = p_player
	lobby = p_lobby
	puppets_root = Node3D.new()
	puppets_root.name = "Puppets"
	add_child(puppets_root)
	player.menu_pressed.connect(func(): if welcomed: net.c_leave_round.rpc_id(1))
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_failed)
	multiplayer.server_disconnected.connect(_on_dropped)


func connect_to_server() -> void:
	_server = Config.get_server()
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(_server["address"], _server["port"])
	if err != OK:
		_on_failed()
		return
	multiplayer.multiplayer_peer = peer
	_connecting = true
	player.set_hud_text("CONNECTING...\n%s:%d" % [_server["address"], _server["port"]])


func _on_connected() -> void:
	_connecting = false
	net.c_hello.rpc_id(1, Config.PROTOCOL, Config.get_player_name())


func _on_failed() -> void:
	_connecting = false
	player.set_hud_text("COULD NOT CONNECT\n%s:%d\nRetrying..." % [_server.get("address", "?"), _server.get("port", 0)])
	_retry = RETRY_SECONDS


func _on_dropped() -> void:
	welcomed = false
	_clear_puppets()
	player.frozen = false
	player.reset_modifiers()
	player.set_role(Agent.Role.RUNNER)
	player.teleport(lobby.spawn_point)
	player.set_hud_text("DISCONNECTED\nReconnecting...")
	player.announce("Disconnected from server", 3.0)
	_retry = RETRY_SECONDS


func _physics_process(delta: float) -> void:
	if _retry > 0.0:
		_retry -= delta
		if _retry <= 0.0:
			connect_to_server()
	if not welcomed:
		return
	_send_accum += delta
	if _send_accum < SEND_INTERVAL:
		return
	_send_accum = 0.0
	var h := player.camera.global_position
	var q := Quaternion(player.camera.global_basis.orthonormalized())
	var l := player.hands[0].probe.global_position
	var r := player.hands[1].probe.global_position
	net.c_state.rpc_id(1, PackedFloat32Array([epoch, h.x, h.y, h.z, q.x, q.y, q.z, q.w, l.x, l.y, l.z, r.x, r.y, r.z]))


# ------------------------------------------------------------ server -> client

func on_welcome(ok: bool, net_id: int, p_hue: float, message: String) -> void:
	if not ok:
		welcomed = false
		player.set_hud_text("REJECTED\n%s" % message)
		player.announce(message, 5.0)
		return
	my_id = net_id
	welcomed = true
	player.set_hud_text("CONNECTED")


func on_roster(entries: Array) -> void:
	roster.clear()
	for e in entries:
		roster[int(e["id"])] = e
	for id in puppets.keys():
		if not roster.has(id) or id == my_id:
			puppets[id].queue_free()
			puppets.erase(id)


func on_snapshot(data: PackedFloat32Array) -> void:
	var i := 0
	while i + 16 <= data.size():
		var id := int(data[i])
		var role := int(data[i + 1])
		var flags := int(data[i + 2])
		if id == my_id:
			if player.role != role:
				player.set_role(role as Agent.Role)
			player.frozen = (flags & 1) != 0
		elif roster.has(id):
			var pup: Puppet = puppets.get(id)
			if pup == null:
				var e: Dictionary = roster[id]
				pup = Puppet.new()
				puppets_root.add_child(pup)
				pup.setup(int(e["kind"]), str(e["name"]), float(e["hue"]))
				puppets[id] = pup
			pup.apply(role,
				Vector3(data[i + 3], data[i + 4], data[i + 5]),
				Quaternion(data[i + 6], data[i + 7], data[i + 8], data[i + 9]).normalized(),
				Vector3(data[i + 10], data[i + 11], data[i + 12]),
				Vector3(data[i + 13], data[i + 14], data[i + 15]))
		i += 16


func on_teleport(pos: Vector3, ep: int) -> void:
	epoch = ep
	player.teleport(pos)


func on_hud(text: String) -> void:
	player.set_hud_text(text)


func on_announce(text: String, seconds: float) -> void:
	player.announce(text, seconds)


func on_haptic(strength: float, duration: float) -> void:
	player.haptic(strength, duration)


func on_modifiers(launch_mult: float, max_launch: float, hand_scale: float) -> void:
	player.apply_modifiers(launch_mult, max_launch, player.tag_reach, hand_scale)


func _clear_puppets() -> void:
	for p in puppets.values():
		p.queue_free()
	puppets.clear()
	roster.clear()
