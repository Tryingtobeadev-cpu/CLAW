extends SceneTree
## Headless fake player for testing the server (no VR needed).
##
##   godot --headless --xr-mode off --path . --script tools/test_client.gd -- \
##       --connect=127.0.0.1:7777 --behavior=walker --portal=0
##
## behaviors: walker | cheat_speed | cheat_fly | cheat_reach | cheat_wall | cheat_nan | flood
## portal:    0 = Regular, 1 = Be The Monster, 2 = Hide and Seek (walker only)
## It builds the same world geometry as the game so the "walker" can avoid walls.

class Stub:
	var net: Net
	var welcomed := false
	var my_id := -1
	var epoch := 0
	var ground := Vector3.ZERO
	var head := Vector3.ZERO
	var tele_count := 0
	var role := 0
	var frozen := false
	var roster := {}
	var ents := {}      # id -> [role, pos]
	var hud := ""
	var kicked := ""
	var msgs: Array = []

	func on_welcome(ok: bool, id: int, _hue: float, message: String) -> void:
		if ok:
			welcomed = true
			my_id = id
			print("[client] welcomed as #%d" % id)
		else:
			kicked = message
			print("[client] rejected/kicked: ", message)

	func on_roster(entries: Array) -> void:
		roster.clear()
		for e in entries:
			roster[int(e["id"])] = e

	func on_snapshot(d: PackedFloat32Array) -> void:
		ents.clear()
		var i := 0
		while i + 16 <= d.size():
			var id := int(d[i])
			var pos := Vector3(d[i + 3], d[i + 4], d[i + 5])
			if id == my_id:
				if int(d[i + 1]) != role:
					print("[client] my role -> ", int(d[i + 1]))
				role = int(d[i + 1])
				frozen = (int(d[i + 2]) & 1) != 0
			else:
				ents[id] = [int(d[i + 1]), pos]
			i += 16

	func on_teleport(pos: Vector3, ep: int) -> void:
		epoch = ep
		ground = pos
		head = Vector3(pos.x, 0.9, pos.z)   # settle: hands on the ground, head ~0.9 above it
		tele_count += 1

	func on_hud(t: String) -> void:
		if t != hud:
			hud = t
			print("[client] HUD: ", t.replace("\n", " | "))

	func on_announce(t: String, _s: float) -> void:
		if t != "":
			print("[client] ANNOUNCE: ", t.replace("\n", " | "))

	func on_haptic(_a: float, _b: float) -> void:
		pass

	func on_modifiers(l: float, m: float, h: float) -> void:
		print("[client] modifiers launch=%.2f max=%.1f hand=%.1f" % [l, m, h])


var stub := Stub.new()
var behavior := "walker"
var portal := 0
var t := 0.0
var send_accum := 0.0
var heading := Vector3.FORWARD
var rounds_seen := 0
var last_region_arena := false
var _in_round_prev := false
var quit_after := 200.0
var start_ms := 0
var _hist_regions := 0


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--behavior="): behavior = a.substr(11)
		if a.begins_with("--portal="): portal = int(a.substr(9))
		if a.begins_with("--quit-after="): quit_after = float(a.substr(13))
	var addr := Config.get_server()
	var main := Node.new()
	main.name = "Main"
	root.add_child(main)
	# Same geometry as the real game (so the walker can raycast against it).
	var world := Node3D.new()
	main.add_child(world)
	var lobby := Lobby.new(); world.add_child(lobby); lobby.build()
	var arena := Arena.new(); arena.position = Config.ARENA_ORIGIN; world.add_child(arena); arena.build()
	var net := Net.new()
	net.name = "Net"
	main.add_child(net)
	net.client = stub
	stub.net = net
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(addr["address"], addr["port"])
	print("[client:%s] connecting to %s:%d -> %d" % [behavior, addr["address"], addr["port"], err])
	var mp := get_multiplayer()
	mp.multiplayer_peer = peer
	mp.connected_to_server.connect(func():
		net.c_hello.rpc_id(1, Config.PROTOCOL, "Test_" + behavior))
	mp.server_disconnected.connect(func():
		print("[client] SERVER DISCONNECTED us (kick or shutdown). teleports received: %d" % stub.tele_count)
		quit())
	start_ms = Time.get_ticks_msec()


func _hands(h: Vector3, ground_y: float) -> Array:
	return [Vector3(h.x - 0.25, ground_y + 0.1, h.z - 0.2), Vector3(h.x + 0.25, ground_y + 0.1, h.z - 0.2)]


func _blocked(from: Vector3, to: Vector3) -> bool:
	var q := PhysicsRayQueryParameters3D.create(from, to, 1)
	return not root.get_world_3d().direct_space_state.intersect_ray(q).is_empty()


func _walk(delta: float, speed: float, target: Variant) -> void:
	var dir := heading
	if target != null:
		dir = (target - stub.head)
		dir.y = 0
		dir = dir.normalized() if dir.length() > 0.5 else Vector3.ZERO
	if dir == Vector3.ZERO:
		return
	var step := dir * speed * delta
	var from := stub.head + Vector3(0, -0.5, 0)
	var chest := stub.head
	if _blocked(from, from + dir * 1.0) or _blocked(chest, chest + dir * 1.0):
		heading = dir.rotated(Vector3.UP, randf_range(1.2, 2.2))
		return
	stub.head += step
	heading = dir


func _physics_process(delta: float) -> bool:
	t += delta
	if t > quit_after:
		print("[client:%s] time limit reached. teleports=%d" % [behavior, stub.tele_count])
		quit()
		return false
	if not stub.welcomed:
		return false

	var ground_y := stub.ground.y
	match behavior:
		"walker":
			_run_walker(delta)
		"cheat_speed":
			if t > 4.0 and fmod(t, 1.5) < delta:
				stub.head += Vector3(60, 0, 0)       # 60 m in one tick
				print("[client] cheating: instant +60 m")
		"cheat_fly":
			if t > 4.0:
				stub.head.y = minf(stub.head.y + 8.0 * delta, 14.0)   # rise and hover with no support
		"cheat_wall":
			if t > 3.0:
				stub.head += Vector3(0, 0, 14.0) * delta    # plow straight through the lobby wall
		_:
			pass

	# send state ~30 Hz
	send_accum += delta
	if send_accum >= 1.0 / 30.0:
		send_accum = 0.0
		var h := stub.head
		var gy := h.y - 0.9
		var hands := _hands(h, gy)
		if behavior == "cheat_fly" and t > 4.0:
			hands = [h + Vector3(-0.25, -0.5, 0), h + Vector3(0.25, -0.5, 0)]
		if behavior == "cheat_reach" and t > 3.0:
			hands = [h + Vector3(-6, -0.5, 0), h + Vector3(6, -0.5, 0)]
		var hl: Vector3 = hands[0]
		var hr: Vector3 = hands[1]
		var data := PackedFloat32Array([stub.epoch, h.x, h.y, h.z, 0, 0, 0, 1, hl.x, hl.y, hl.z, hr.x, hr.y, hr.z])
		if behavior == "cheat_nan" and t > 3.0:
			data[2] = NAN
		var count := 1
		if behavior == "flood" and t > 3.0:
			count = 12
		for i in count:
			stub.net.c_state.rpc_id(1, data)
	return false


var _round_logged := false

func _run_walker(delta: float) -> void:
	var in_arena := stub.head.x > 200.0
	if in_arena and not last_region_arena:
		print("[client] entered ARENA (round started)")
	if (not in_arena) and last_region_arena:
		rounds_seen += 1
		print("[client] back in LOBBY after round %d" % rounds_seen)
		quit_after = t + 6.0      # one full round is enough
	last_region_arena = in_arena
	if stub.frozen:
		return
	if not in_arena:
		var a := deg_to_rad([-48.0, 0.0, 48.0][portal])
		var target := Vector3(sin(a) * 15.0, 0.9, -cos(a) * 15.0)
		_walk(delta, 5.0, target)
		return
	# in the arena: taggers chase the nearest runner, runners run away from taggers
	var best: Variant = null
	var bd := INF
	var want_role := 0 if stub.role == 1 else 1   # tagger(1) chases runner(0); runner flees tagger(1)
	for id in stub.ents:
		var e: Array = stub.ents[id]
		if e[0] == want_role:
			var d: float = (e[1] as Vector3).distance_to(stub.head)
			if d < bd:
				bd = d
				best = e[1]
	if best != null and stub.role == 1:
		_walk(delta, 5.5, best)
	elif best != null and bd < 14.0:
		var away: Vector3 = stub.head - (best as Vector3)
		_walk(delta, 5.5, stub.head + away)
	else:
		_walk(delta, 4.0, null)
