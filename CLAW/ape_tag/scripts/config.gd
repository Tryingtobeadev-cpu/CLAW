class_name Config
extends RefCounted
## Network + game settings shared by server and client.

## Bump this whenever the network protocol changes. Mismatched clients are rejected.
const PROTOCOL := "ape-tag-2"

## >>> EDIT THESE before exporting to your headset <<<
const SERVER_ADDRESS := "127.0.0.1"   # your server's IP or domain name
const SERVER_PORT := 7777

const MAX_PLAYERS := 10               # humans per server
const TARGET_AGENTS := 8              # bots fill empty slots up to this many gorillas per round
const SERVER_TICK := 30               # server simulation rate (Hz)
const ARENA_ORIGIN := Vector3(300, 0, 0)   # arena lives far from the lobby in the same world
const STATE_LEN := 14                 # floats in a client state packet


## Address resolution order: command line (--connect=host:port) > user://server_config.cfg > constants above.
static func get_server() -> Dictionary:
	var res := {"address": SERVER_ADDRESS, "port": SERVER_PORT}
	var cfg := ConfigFile.new()
	if cfg.load("user://server_config.cfg") == OK:
		res["address"] = str(cfg.get_value("server", "address", res["address"]))
		res["port"] = int(cfg.get_value("server", "port", res["port"]))
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--connect="):
			var parts := arg.substr(10).split(":")
			res["address"] = parts[0]
			if parts.size() > 1:
				res["port"] = int(parts[1])
	return res


static func get_player_name() -> String:
	var cfg := ConfigFile.new()
	if cfg.load("user://server_config.cfg") == OK:
		var n := str(cfg.get_value("player", "name", ""))
		if n != "":
			return n
	return "Ape%d" % (randi() % 9000 + 1000)
