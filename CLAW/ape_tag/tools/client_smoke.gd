extends SceneTree
## Runs the REAL client code path (VRPlayer, GameClient, Puppets) without a headset.
## godot --headless --xr-mode off --path . --script tools/client_smoke.gd -- --connect=127.0.0.1:7777

func _initialize() -> void:
	var m: Node = load("res://tools/client_smoke_main.gd").new()
	m.name = "Main"
	root.add_child(m)
