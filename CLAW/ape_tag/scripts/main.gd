extends Node3D
## Entry point.
##   Client (default): VR only. If OpenXR can't start, the game quits.
##   Server:           godot --headless --xr-mode off --path . -- --server [--port=7777]
## The lobby and the arena both exist in the same world, far apart, on the
## server AND every client, so everyone has identical collision geometry.

var net: Net
var lobby: Lobby
var arena: Arena
var player: VRPlayer
var client: GameClient
var server: GameServer


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var as_server := "--server" in args or OS.has_feature("dedicated_server")
	var xr_ok := true
	if not as_server:
		xr_ok = _init_xr()
		if not xr_ok:
			return
	_build_world(not as_server)
	net = Net.new()
	net.name = "Net"      # must be the same path on server and client for RPCs
	add_child(net)
	if as_server:
		_start_server(args)
	else:
		_start_client()


# ------------------------------------------------------------------ server

func _start_server(args: PackedStringArray) -> void:
	Engine.physics_ticks_per_second = Config.SERVER_TICK
	Engine.max_fps = 60
	var port := Config.SERVER_PORT
	var enforce := true
	for a in args:
		if a.begins_with("--port="):
			port = int(a.substr(7))
		elif a == "--ac=log":
			enforce = false
			print("[server] anti-cheat in LOG-ONLY mode: violations are logged, nobody is punished")
	server = GameServer.new()
	server.enforce = enforce
	server.name = "GameServer"
	add_child(server)
	net.server = server
	if not server.start(net, lobby, arena, port):
		get_tree().quit(1)


# ------------------------------------------------------------------ client

func _start_client() -> void:
	_build_environment()
	player = VRPlayer.new()
	add_child(player)
	player.camera.far = 150.0       # the other region is ~300 m away; don't render it
	client = GameClient.new()       # added after the player so it runs after player physics
	add_child(client)
	client.setup(net, player, lobby)
	net.client = client
	player.teleport(lobby.spawn_point)
	client.connect_to_server()


func _init_xr() -> bool:
	var xr_interface := XRServer.find_interface("OpenXR")
	if xr_interface and xr_interface.is_initialized():
		print("OpenXR initialized")
		get_viewport().use_xr = true
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		var oxr := xr_interface as OpenXRInterface
		if oxr:
			var hz := oxr.get_display_refresh_rate()
			if hz > 0.0:
				Engine.physics_ticks_per_second = int(round(hz))
		return true
	push_error("OpenXR failed to initialize. This game is VR only - put on your headset / start your OpenXR runtime.")
	get_tree().quit(1)
	return false


func _build_world(_visual: bool) -> void:
	var world := Node3D.new()
	world.name = "World"
	add_child(world)
	lobby = Lobby.new()
	world.add_child(lobby)
	lobby.build()
	arena = Arena.new()
	arena.position = Config.ARENA_ORIGIN
	world.add_child(arena)
	arena.build()


func _build_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.3, 0.55, 0.9)
	sm.sky_horizon_color = Color(0.75, 0.85, 0.95)
	sm.ground_horizon_color = Color(0.75, 0.85, 0.95)
	sm.ground_bottom_color = Color(0.3, 0.4, 0.3)
	sky.sky_material = sm
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 1.0
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, 35, 0)
	sun.shadow_enabled = false
	sun.light_energy = 0.9
	add_child(sun)
