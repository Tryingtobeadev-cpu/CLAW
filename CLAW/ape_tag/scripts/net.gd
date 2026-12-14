class_name Net
extends Node
## All RPCs live here so server and client share one node path (/root/Main/Net).
## "c_*" = client -> server (never trusted), "s_*" = server -> client.

var server   # GameServer on the dedicated server, null on clients
var client   # GameClient on clients, null on the server


# ------------------------------------------------------------ client -> server

@rpc("any_peer", "call_remote", "reliable")
func c_hello(version: String, player_name: String) -> void:
	if server:
		server.on_hello(multiplayer.get_remote_sender_id(), version, player_name)


## [epoch, head xyz, head quat xyzw, left hand xyz, right hand xyz]
@rpc("any_peer", "call_remote", "unreliable_ordered")
func c_state(data: PackedFloat32Array) -> void:
	if server:
		server.on_state(multiplayer.get_remote_sender_id(), data)


@rpc("any_peer", "call_remote", "reliable")
func c_leave_round() -> void:
	if server:
		server.on_leave_round(multiplayer.get_remote_sender_id())


# ------------------------------------------------------------ server -> client

@rpc("authority", "call_remote", "reliable")
func s_welcome(ok: bool, net_id: int, hue: float, message: String) -> void:
	if client:
		client.on_welcome(ok, net_id, hue, message)


## Array of { id, kind (0 human / 1 bot), name, hue }
@rpc("authority", "call_remote", "reliable")
func s_roster(entries: Array) -> void:
	if client:
		client.on_roster(entries)


## Stride-16 records: id, role, flags, head xyz, head quat xyzw, left xyz, right xyz
@rpc("authority", "call_remote", "unreliable_ordered")
func s_snapshot(data: PackedFloat32Array) -> void:
	if client:
		client.on_snapshot(data)


@rpc("authority", "call_remote", "reliable")
func s_teleport(pos: Vector3, epoch: int) -> void:
	if client:
		client.on_teleport(pos, epoch)


@rpc("authority", "call_remote", "reliable")
func s_hud(text: String) -> void:
	if client:
		client.on_hud(text)


@rpc("authority", "call_remote", "reliable")
func s_announce(text: String, seconds: float) -> void:
	if client:
		client.on_announce(text, seconds)


@rpc("authority", "call_remote", "reliable")
func s_haptic(strength: float, duration: float) -> void:
	if client:
		client.on_haptic(strength, duration)


@rpc("authority", "call_remote", "reliable")
func s_modifiers(launch_mult: float, max_launch: float, hand_scale: float) -> void:
	if client:
		client.on_modifiers(launch_mult, max_launch, hand_scale)
