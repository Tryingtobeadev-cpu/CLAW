extends "res://scripts/main.gd"
## main.gd with the OpenXR requirement removed (for headless testing only).

func _init_xr() -> bool:
	return true

var _t := 0.0
func _physics_process(delta: float) -> void:
	_t += delta
	if client and int(_t) % 5 == 0 and fmod(_t, 1.0) < delta:
		print("[smoke] t=%d welcomed=%s puppets=%d role=%d frozen=%s head=%s" % [int(_t), client.welcomed, client.puppets.size(), player.role, player.frozen, player.get_head_position().snapped(Vector3(0.1,0.1,0.1))])
